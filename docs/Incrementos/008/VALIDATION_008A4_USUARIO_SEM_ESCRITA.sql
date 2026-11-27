-- FugaTES Incremento 008 Gate 008-A4 (VALIDACAO)
-- Nenhum papel de aplicacao escreve em fugates.usuario, e quem lia continua lendo.
--
-- Rodar nos quatro bancos. Esperado em cada um: as tres colunas de escrita em FALSE para TODOS os
-- papeis, e select_ok verdadeiro para o papel de leitura do banco (e para o papel ACM, onde o
-- gate 008-A3 ja passou).

select rolname as papel,
       has_table_privilege(rolname,'fugates.usuario','select') as select_ok,
       has_table_privilege(rolname,'fugates.usuario','insert') as insert_nao_esperado,
       has_table_privilege(rolname,'fugates.usuario','update') as update_nao_esperado,
       has_table_privilege(rolname,'fugates.usuario','delete') as delete_nao_esperado
from pg_roles
where rolcanlogin
  and rolname like 'fugates%'
  and has_database_privilege(rolname, current_database(), 'connect')
order by 1;
