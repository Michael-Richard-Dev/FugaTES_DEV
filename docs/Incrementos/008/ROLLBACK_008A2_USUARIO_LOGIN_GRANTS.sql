-- FugaTES Incremento 008 Gate 008-A2 — ROLLBACK
-- Revoga a leitura de fugates.usuario do papel de leitura do banco corrente.
-- Nao mexe no "grant usage on schema", que e pre-existente e usado por outras tabelas.

do $$
declare
    papel text := current_database() || '_read_app';
begin
    if exists (select 1 from pg_roles where rolname = papel) then
        execute format('revoke select on table fugates.usuario from %I', papel);
        raise notice 'Leitura de fugates.usuario revogada de %.', papel;
    end if;
end
$$;
