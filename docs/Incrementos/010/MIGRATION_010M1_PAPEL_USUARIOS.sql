-- 010M1 - papel do cadastro de usuarios do FugaTES
--
-- O QUE FAZ. Cria o papel que a tela Seguranca -> Usuarios usa para LER e GRAVAR em
-- fugates.usuario, e so nela. Rode UMA VEZ EM CADA BANCO: fugates_dev, fugates_qas,
-- fugates_qas130 e fugates_qas110. O nome do papel muda por banco e sai da tabela abaixo,
-- que e a mesma que AmbientesBanco.PapelUsuario declara no codigo.
--
--   fugates_dev     -> fugates_usuario_app
--   fugates_qas     -> fugates_qas_usuario_app
--   fugates_qas130  -> fugates_qas130_usuario_app
--   fugates_qas110  -> fugates_qas110_usuario_app
--
-- POR QUE UM PAPEL PROPRIO, e nao o de leitura nem o do desktop. O de leitura e GET-only por
-- desenho e serve a API privada; o do desktop carrega as outras telas. Misturar faria revogar
-- um revogar o outro, e e a mesma razao pela qual o fluxo SD ganhou o dele em 31/10/2026.
--
-- E O QUE ELE NAO GANHA. Nenhum DELETE: desativar um usuario e marcar ativo=false, que preserva
-- o historico de quem era quem. Apagar a linha deixaria orfao qualquer registro que a referencie
-- depois. Se um dia for preciso apagar, que seja um ato explicito e nao um efeito de tela.
--
-- A SENHA E TEXTO PURO HOJE, na coluna senha_texto. Esta migracao NAO muda isso - trocar por
-- hash e outra decisao, e o lugar dela e o DevUnifiedLoginStore e o AutenticadorUsuarioBanco,
-- que tem a nota apontando a linha exata. Mas vale dizer aqui: com a tela de cadastro no ar,
-- senhas passam a ser escritas em volume, e o momento mais barato de trocar e antes disso.

\set ON_ERROR_STOP on

do $$
declare
  v_banco text := current_database();
  v_papel text;
  v_senha text;
begin
  -- O PAPEL SAI DO BANCO EM QUE A MIGRACAO ESTA RODANDO, e nao de um parametro. Papel no
  -- PostgreSQL e do CLUSTER, e os quatro bancos vivem no mesmo: um parametro errado criaria o
  -- papel do QAS110 enquanto conectado ao fugates_dev, e nada reclamaria.
  v_papel := case v_banco
    when 'fugates_dev'    then 'fugates_usuario_app'
    when 'fugates_qas'    then 'fugates_qas_usuario_app'
    when 'fugates_qas130' then 'fugates_qas130_usuario_app'
    when 'fugates_qas110' then 'fugates_qas110_usuario_app'
    else null
  end;

  if v_papel is null then
    raise exception 'Banco % nao esta na lista da 010M1. Rode nos quatro bancos do FugaTES.', v_banco;
  end if;

  if to_regclass('fugates.usuario') is null then
    raise exception 'fugates.usuario nao existe em %. A tabela vem antes do papel.', v_banco;
  end if;

  -- CRIADO SEM SENHA, de proposito: senha de papel nao entra em arquivo versionado. Quem aplica
  -- define depois, com \password, e guarda no Gerenciador de Credenciais da estacao.
  if not exists (select 1 from pg_roles where rolname = v_papel) then
    execute format('create role %I with login', v_papel);
    raise notice 'papel % criado, SEM SENHA - defina com: \password %', v_papel, v_papel;
  else
    raise notice 'papel % ja existia, preservado', v_papel;
  end if;

  execute format('grant connect on database %I to %I', v_banco, v_papel);
  execute format('grant usage on schema fugates to %I', v_papel);

  -- SELECT, INSERT e UPDATE. Sem DELETE, pelo motivo no cabecalho.
  execute format('grant select, insert, update on fugates.usuario to %I', v_papel);

  -- A sequencia do id, se a tabela tiver uma: sem ela o INSERT falha com "permission denied for
  -- sequence", um erro que fala de sequencia e manda procurar defeito na tabela.
  for v_senha in
    select quote_ident(n.nspname) || '.' || quote_ident(c.relname)
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where c.relkind = 'S' and n.nspname = 'fugates' and c.relname like 'usuario%'
  loop
    execute format('grant usage, select on sequence %s to %I', v_senha, v_papel);
    raise notice 'sequencia % concedida a %', v_senha, v_papel;
  end loop;

  raise notice 'OK: % pode ler e gravar fugates.usuario em %', v_papel, v_banco;
end $$;
