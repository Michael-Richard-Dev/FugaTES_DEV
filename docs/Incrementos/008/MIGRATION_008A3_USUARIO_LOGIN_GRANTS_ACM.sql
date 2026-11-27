-- FugaTES Incremento 008 Gate 008-A3
-- Concede leitura de fugates.usuario tambem ao papel ACM do proprio banco.
--
-- POR QUE EXISTE: o gate 008-A2 concedeu leitura ao papel <banco>_read_app, que e a identidade
-- GET-only da API privada. Mas a API so usa esse papel quando a variavel FUGATES_DEV_READ_ROLE
-- esta definida no servico (ver DevUnifiedReadApi.RoleDeLeitura): sem ela, o padrao e o PAPEL ACM
-- compartilhado do ambiente. Hoje o QAS define a variavel no systemd (instalar-leitura-qas.sh) e
-- o DEV110 sobe a API a mao, sem defini-la.
--
-- Sem esta concessao, a tela de login funcionaria no QAS e responderia, no DEV110, o 503
-- UNIFIED_DEV_READ_PRIVILEGE_REQUIRED que a API devolve para "permission denied" (SQLSTATE 42501)
-- — uma falha que nao fala de privilegio nenhum na tela, so de consulta indisponivel.
--
-- O par banco+papel vem de AmbientesBanco (src/FugaTES.Aplicacao/Configuracao/AmbientesBanco.cs).
-- O nome do papel ACM NAO e derivavel do nome do banco: o do DEV110 e fugates_acm_hml_app, de
-- quando havia um ambiente so. Por isso a lista esta escrita, e banco fora dela nao concede nada.
--
-- ATENCAO: enquanto a senha estiver em texto puro (ver 008-A1), cada papel que ganha leitura desta
-- tabela ganha tambem as senhas. Esta concessao SOME junto com a coluna senha_texto.

do $$
declare
    papel text := case current_database()
                      when 'fugates_dev'     then 'fugates_acm_hml_app'
                      when 'fugates_qas'     then 'fugates_qas_acm_app'
                      when 'fugates_qas130'  then 'fugates_qas130_acm_app'
                      when 'fugates_qas110'  then 'fugates_qas110_acm_app'
                  end;
begin
    if papel is null then
        raise exception 'Banco % nao esta na lista de ambientes aprovados; nada concedido.', current_database();
    end if;

    if not exists (select 1 from pg_roles where rolname = papel) then
        raise notice 'Papel % nao existe neste cluster; nada concedido.', papel;
        return;
    end if;

    execute format('grant usage on schema fugates to %I', papel);
    execute format('grant select on table fugates.usuario to %I', papel);
    raise notice 'Leitura de fugates.usuario concedida a %.', papel;
end
$$;
