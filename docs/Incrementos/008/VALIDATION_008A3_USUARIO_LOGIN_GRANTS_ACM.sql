-- FugaTES Incremento 008 Gate 008-A3 (VALIDACAO)
-- Confere que os DOIS papeis de leitura do ambiente leem fugates.usuario, e que nenhum escreve.
--
-- Rodar nos tres bancos. Esperado em cada um: duas linhas com select_ok = true e as tres colunas
-- de escrita em false. Qualquer select_ok falso explica, sozinho, um login que nao entra.

select
    papel,
    has_table_privilege(papel, 'fugates.usuario', 'select') as select_ok,
    has_table_privilege(papel, 'fugates.usuario', 'insert') as insert_nao_esperado,
    has_table_privilege(papel, 'fugates.usuario', 'update') as update_nao_esperado,
    has_table_privilege(papel, 'fugates.usuario', 'delete') as delete_nao_esperado
from (
    select unnest(array[
        current_database() || '_read_app',
        case current_database()
            when 'fugates_dev'    then 'fugates_acm_hml_app'
            when 'fugates_qas'    then 'fugates_qas_acm_app'
            when 'fugates_qas130' then 'fugates_qas130_acm_app'
            when 'fugates_qas110' then 'fugates_qas110_acm_app'
        end
    ]) as papel
) papeis
where papel is not null and exists (select 1 from pg_roles where rolname = papel)
order by papel;
