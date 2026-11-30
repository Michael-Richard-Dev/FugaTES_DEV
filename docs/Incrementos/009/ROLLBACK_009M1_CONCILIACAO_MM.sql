-- FugaTES Incremento 009 Gate 009-M1 - ROLLBACK
-- Devolve a tabela ao estado da 007M1: sem a coluna conciliado_em e com o CHECK que exige 2xx.
--
-- ELE RECUSA SE HOUVER LINHA CONCILIADA, E ISSO E O PONTO. Uma linha com conciliado_em esta
-- CRIADA com protocolo e SEM http_status, porque nao houve status medido. Tirar a coluna e
-- restaurar o CHECK antigo faria uma de duas coisas, e as duas sao perda:
--
--   se o CHECK voltar antes, ele RECUSA aquelas linhas e a transacao morre no meio;
--   se a coluna sair antes, as linhas perdem a unica marca de que o resultado delas veio de
--   leitura, e passam a parecer fechadas normalmente - afirmando uma medicao que nao houve.
--
-- Entao o rollback para e diz o que fazer. Desfazer uma conciliacao e decisao de operacao, nao
-- efeito colateral de um rollback de esquema: ou se aceita voltar aquelas linhas para
-- INDETERMINADO (perdendo o vinculo com o protocolo que existe no Guardian), ou nao se reverte.
--
-- NAO TOCA: nenhuma outra coluna, nenhum outro CHECK, nenhum privilegio alem do UPDATE da
-- coluna que esta sendo removida.

BEGIN;

DO $$
DECLARE conciliadas bigint;
BEGIN
  SELECT count(*) INTO conciliadas
    FROM fugates.protocolo_mm_pedido_compra WHERE conciliado_em IS NOT NULL;
  IF conciliadas > 0 THEN
    RAISE EXCEPTION
      'Ha % linha(s) conciliada(s). O rollback NAO as desfaz em silencio. Decida antes: (a) devolver cada uma a INDETERMINADO, perdendo o vinculo com o protocolo que existe no Guardian, e rodar isto de novo; ou (b) nao reverter. Para ve-las: select chave_natural, protocolo_id, conciliado_em from fugates.protocolo_mm_pedido_compra where conciliado_em is not null;',
      conciliadas;
  END IF;
END $$;

ALTER TABLE fugates.protocolo_mm_pedido_compra
  DROP CONSTRAINT IF EXISTS protocolo_mm_conciliacao_coerente;
ALTER TABLE fugates.protocolo_mm_pedido_compra
  DROP CONSTRAINT IF EXISTS protocolo_mm_criado_comprovado;

-- O CHECK VOLTA COM NOME, e nao anonimo como na 007M1. Reverter o esquema nao e motivo para
-- devolver tambem a dificuldade de achar a restricao pela definicao.
ALTER TABLE fugates.protocolo_mm_pedido_compra
  ADD CONSTRAINT protocolo_mm_criado_comprovado
  CHECK(estado<>'CRIADO' OR (protocolo_id IS NOT NULL AND http_status BETWEEN 200 AND 299));

-- O privilegio sai junto com a coluna; o REVOKE e explicito para o caso de a coluna ser
-- recriada depois sem passar pela migracao.
DO $$
DECLARE papel text;
BEGIN
  FOR papel IN
    SELECT rolname FROM pg_roles
     WHERE rolname LIKE '%\_mm\_app' ESCAPE '\'
       AND has_schema_privilege(rolname,'fugates','USAGE')
  LOOP
    EXECUTE format('REVOKE UPDATE(conciliado_em) ON fugates.protocolo_mm_pedido_compra FROM %I',papel);
  END LOOP;
END $$;

ALTER TABLE fugates.protocolo_mm_pedido_compra DROP COLUMN IF EXISTS conciliado_em;

COMMIT;
