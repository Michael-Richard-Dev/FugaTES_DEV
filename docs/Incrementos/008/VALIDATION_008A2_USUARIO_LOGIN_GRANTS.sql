-- FugaTES Incremento 008 Gate 008-A2 — VALIDACAO (somente leitura)
-- Esperado: resultado verdadeiro, indicando que o papel de leitura do banco enxerga a tabela.

select 'leitura concedida' as verificacao,
       has_table_privilege(current_database() || '_read_app', 'fugates.usuario', 'SELECT') as resultado;
