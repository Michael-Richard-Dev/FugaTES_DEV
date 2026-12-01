-- FugaTES Incremento 009 Gate 009-M1 - VALIDACAO
-- So le. Roda em qualquer um dos quatro bancos.
--
-- ANTES DA MIGRACAO, AS SECOES 4 A 7 DAO ERRO, e isso e esperado: elas citam a coluna
-- conciliado_em, que ainda nao existe. O cabecalho dizia "roda antes e depois", o que era falso -
-- e um erro previsto apresentado sem aviso se le como problema. Para a linha de base, valem as
-- secoes 1 a 3: coluna f, os dois CHECK f, e UM check anonimo restante (o da 007M1, que a
-- migracao substitui). Depois da migracao as sete rodam.
--
-- COMO LER: toda coluna de resultado e um booleano que TEM de vir t depois da migracao. A ultima
-- consulta e a que mais importa - ela procura linha que CONTRADIGA o modelo, e tem de vir vazia.
--
-- APLICADA EM 01/12/2026 nos quatro bancos, nesta ordem e de proposito: fugates_qas primeiro,
-- porque o QAS120 esta aposentado e com o banco parado - era o unico lugar onde um defeito na
-- migracao nao quebraria nada. Depois fugates_qas130, fugates_qas110 e fugates_dev. Os quatro
-- vereditos sairam iguais, e em cada um o grant foi para o papel MM DAQUELE banco.

\echo '--- 1) a coluna existe?'
SELECT EXISTS(
  SELECT 1 FROM information_schema.columns
   WHERE table_schema='fugates' AND table_name='protocolo_mm_pedido_compra'
     AND column_name='conciliado_em' AND data_type='timestamp with time zone'
     AND is_nullable='YES') AS coluna_conciliado_em;

\echo '--- 2) os dois CHECK novos existem, com nome?'
SELECT
  EXISTS(SELECT 1 FROM pg_constraint WHERE conname='protocolo_mm_criado_comprovado')   AS check_criado_comprovado,
  EXISTS(SELECT 1 FROM pg_constraint WHERE conname='protocolo_mm_conciliacao_coerente') AS check_conciliacao_coerente;

\echo '--- 3) o CHECK ANONIMO da 007M1 saiu? (tem de vir 0)'
SELECT count(*) AS checks_anonimos_restantes
  FROM pg_constraint con
  JOIN pg_class rel ON rel.oid=con.conrelid
  JOIN pg_namespace nsp ON nsp.oid=rel.relnamespace
 WHERE nsp.nspname='fugates' AND rel.relname='protocolo_mm_pedido_compra'
   AND con.contype='c'
   AND con.conname NOT IN ('protocolo_mm_criado_comprovado','protocolo_mm_conciliacao_coerente')
   AND pg_get_constraintdef(con.oid) LIKE '%http_status >= 200%';

\echo '--- 4) o papel MM deste banco pode gravar a coluna nova?'
-- O NOME DO PAPEL E PROPRIO DE CADA AMBIENTE, entao a conferencia nao pode cita-lo: ela procura
-- quem tem USAGE no esquema fugates deste banco. Esquecer o grant desta coluna reproduziria o
-- defeito de 30/11/2026 - conciliacao recusada com 42501 dentro de um catch.
SELECT r.rolname AS papel_mm,
       has_column_privilege(r.rolname,'fugates.protocolo_mm_pedido_compra','conciliado_em','UPDATE') AS pode_conciliar,
       has_column_privilege(r.rolname,'fugates.protocolo_mm_pedido_compra','estado','UPDATE')        AS pode_estado,
       has_column_privilege(r.rolname,'fugates.protocolo_mm_pedido_compra','protocolo_id','UPDATE')  AS pode_protocolo
  FROM pg_roles r
 WHERE r.rolname LIKE '%\_mm\_app' ESCAPE '\'
   AND has_schema_privilege(r.rolname,'fugates','USAGE');

\echo '--- 5) o caminho NORMAL continua exigindo 2xx? (CRIADO sem conciliacao e sem 2xx tem de ser 0)'
SELECT count(*) AS criadas_sem_prova
  FROM fugates.protocolo_mm_pedido_compra
 WHERE estado='CRIADO'
   AND conciliado_em IS NULL
   AND (http_status IS NULL OR http_status NOT BETWEEN 200 AND 299);

\echo '--- 6) como as linhas estao distribuidas hoje'
SELECT estado,
       count(*)                                        AS linhas,
       count(*) FILTER (WHERE conciliado_em IS NOT NULL) AS conciliadas,
       count(*) FILTER (WHERE http_status BETWEEN 200 AND 299) AS com_2xx_observado
  FROM fugates.protocolo_mm_pedido_compra
 GROUP BY estado ORDER BY estado;

\echo '--- 7) LINHAS QUE CONTRADIZEM O MODELO - tem de vir VAZIO'
-- Cada linha aqui e uma combinacao que os dois CHECK deveriam impedir. Vir vazio e o resultado;
-- vir qualquer coisa significa que um CHECK nao esta valendo, e nao que o dado e exotico.
SELECT chave_natural, estado, http_status, protocolo_id, conciliado_em,
       CASE
         WHEN conciliado_em IS NOT NULL AND http_status IS NOT NULL THEN 'conciliada E com http - qual e a verdade?'
         WHEN conciliado_em IS NOT NULL AND estado<>'CRIADO'        THEN 'conciliada mas nao CRIADO'
         WHEN conciliado_em IS NOT NULL AND protocolo_id IS NULL    THEN 'conciliada sem protocolo'
         WHEN estado='CRIADO' AND protocolo_id IS NULL              THEN 'CRIADO sem protocolo'
         WHEN estado='CRIADO' AND conciliado_em IS NULL
              AND (http_status IS NULL OR http_status NOT BETWEEN 200 AND 299)
                                                                    THEN 'CRIADO sem 2xx e sem conciliacao'
       END AS contradicao
  FROM fugates.protocolo_mm_pedido_compra
 WHERE (conciliado_em IS NOT NULL AND (http_status IS NOT NULL OR estado<>'CRIADO' OR protocolo_id IS NULL))
    OR (estado='CRIADO' AND (protocolo_id IS NULL
        OR (conciliado_em IS NULL AND (http_status IS NULL OR http_status NOT BETWEEN 200 AND 299))))
 ORDER BY chave_natural;
