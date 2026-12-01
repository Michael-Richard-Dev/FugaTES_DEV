-- 010M2 - perfil de acesso do usuario
--
-- Acrescenta fugates.usuario.perfil: qual dos quatro perfis o usuario tem. Rode nos quatro
-- bancos - fugates_dev, fugates_qas, fugates_qas130, fugates_qas110.
--
-- O QUE O BANCO GUARDA, E O QUE ELE NAO GUARDA. Guarda QUAL perfil cada usuario tem. NAO guarda
-- o que cada perfil pode: isso vive em PerfisAcesso, no codigo, porque a lista de areas e a do
-- MENU e o menu vem do codigo. Se as duas vivessem separadas, acrescentar uma entrada no painel
-- deixaria uma permissao sem dono, e ninguem descobriria ate alguem reclamar de nao ver a tela.
--
-- ADMIN PARA QUEM JA EXISTIA, e nao o perfil mais restrito. Os usuarios de antes viam tudo;
-- rebaixa-los numa migracao trancaria gente para fora sem aviso, de madrugada, sem ninguem para
-- destrancar. Quem deve ser rebaixado, rebaixa-se pela tela, um a um, com alguem olhando.

\set ON_ERROR_STOP on

do $$
declare
  v_banco text := current_database();
  v_papel text;
begin
  if v_banco not in ('fugates_dev','fugates_qas','fugates_qas130','fugates_qas110') then
    raise exception 'Banco % nao esta na lista da 010M2.', v_banco;
  end if;
  if to_regclass('fugates.usuario') is null then
    raise exception 'fugates.usuario nao existe em %.', v_banco;
  end if;

  if exists (select 1 from information_schema.columns
             where table_schema='fugates' and table_name='usuario' and column_name='perfil') then
    raise notice 'coluna perfil ja existia em %, preservada', v_banco;
  else
    -- NOT NULL com default na MESMA instrucao: em duas, as linhas existentes ficariam nulas por
    -- um instante e o NOT NULL falharia. Com o default, o PostgreSQL preenche todas.
    execute 'alter table fugates.usuario add column perfil text not null default ''ADMIN''';
    raise notice 'coluna perfil criada em %, com ADMIN para quem ja existia', v_banco;
  end if;

  -- A RESTRICAO E NOMEADA. A anonima de um "check" inline recebe nome gerado, e em 007M1 isso
  -- custou tempo: achar a restricao para altera-la exigiu procurar pela DEFINICAO, e nao pelo
  -- nome. Nomear agora e o que evita repetir aquilo.
  if not exists (select 1 from pg_constraint where conname = 'usuario_perfil_conhecido') then
    execute $sql$
      alter table fugates.usuario
        add constraint usuario_perfil_conhecido
        check (perfil in ('ADMIN','ACM','MM','SD'))
    $sql$;
    raise notice 'restricao usuario_perfil_conhecido criada em %', v_banco;
  else
    raise notice 'restricao usuario_perfil_conhecido ja existia em %', v_banco;
  end if;

  -- O papel do cadastro precisa enxergar e gravar a coluna NOVA. Grant de tabela ja cobre
  -- colunas futuras quando foi dado na tabela inteira, mas se alguem tiver concedido por COLUNA
  -- - como aconteceu com protocolo_mm_pedido_compra em 26/11 - a coluna nova fica de fora e o
  -- UPDATE falha com 42501 sem dizer qual coluna. Reafirmar aqui custa nada.
  v_papel := case v_banco
    when 'fugates_dev'    then 'fugates_usuario_app'
    when 'fugates_qas'    then 'fugates_qas_usuario_app'
    when 'fugates_qas130' then 'fugates_qas130_usuario_app'
    when 'fugates_qas110' then 'fugates_qas110_usuario_app'
  end;
  if exists (select 1 from pg_roles where rolname = v_papel) then
    execute format('grant select, insert, update on fugates.usuario to %I', v_papel);
    raise notice 'grants reafirmados para % em %', v_papel, v_banco;
  else
    raise warning 'papel % nao existe em % - rode a 010M1 antes', v_papel, v_banco;
  end if;

  raise notice 'OK: fugates.usuario.perfil pronta em %', v_banco;
end $$;
