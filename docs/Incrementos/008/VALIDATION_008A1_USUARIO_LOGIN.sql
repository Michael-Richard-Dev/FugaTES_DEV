-- FugaTES Incremento 008 Gate 008-A1 — VALIDACAO
-- Somente leitura. Esperado: 4 linhas, os quatro logins pedidos, todos ativos.

select 'tabela existe' as verificacao,
       to_regclass('fugates.usuario') is not null as resultado;

select 'total de usuarios' as verificacao,
       count(*) = 4 as resultado
from fugates.usuario;

select 'logins esperados' as verificacao,
       count(*) = 4 as resultado
from fugates.usuario
where login_usuario in ('admin','k.queiroz','a.vicenzi','f.chiot');

select 'unicidade do login' as verificacao,
       count(*) = 0 as resultado
from (select login_usuario from fugates.usuario group by 1 having count(*) > 1) duplicados;

select codigo_usuario, login_usuario, nome_usuario, ativo, criado_em
from fugates.usuario
order by codigo_usuario;
