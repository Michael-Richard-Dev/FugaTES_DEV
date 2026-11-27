-- FugaTES Incremento 008 Gate 008-A3 (ROLLBACK)
-- Revoga do papel ACM a leitura de fugates.usuario concedida no gate 008-A3.
--
-- NAO revoga o "usage on schema fugates": o papel ACM precisa dele para o resto do sistema, e foi
-- concedido de forma idempotente, nao criado por este gate. Revogar aqui pararia o motor.
--
-- Depois deste rollback, a tela de login volta a responder 503 UNIFIED_DEV_READ_PRIVILEGE_REQUIRED
-- em qualquer ambiente cuja API de leitura rode com o papel ACM.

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
        raise exception 'Banco % nao esta na lista de ambientes aprovados; nada revogado.', current_database();
    end if;

    if not exists (select 1 from pg_roles where rolname = papel) then
        raise notice 'Papel % nao existe neste cluster; nada revogado.', papel;
        return;
    end if;

    execute format('revoke select on table fugates.usuario from %I', papel);
    raise notice 'Leitura de fugates.usuario revogada de %.', papel;
end
$$;
