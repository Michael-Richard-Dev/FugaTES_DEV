-- FugaTES Incremento 009 Gate 009-M1
-- Permite que uma linha de MM esteja CRIADA por CONCILIACAO, e nao so por resposta observada.
--
-- POR QUE EXISTE. Em 30/11/2026, os tres ambientes de QAS tinham linhas de MM presas em
-- INDETERMINADO com a mensagem da RESERVA - "Reservado antes do POST; aguarda resultado
-- comprovado" -, enquanto o protocolo correspondente EXISTIA no Guardian. A causa foi o
-- UPDATE por coluna que faltava ao papel MM (ver AMBIENTE_QAS110.md): o POST saia, o protocolo
-- nascia, e o UPDATE do FecharAsync morria com 42501 dentro de um catch. Onze linhas no QAS130.
--
-- Para fechar aquelas linhas e preciso gravar o protocolo que existe. E ai se bate no CHECK que
-- esta migracao altera:
--
--   CHECK(estado<>'CRIADO' OR (protocolo_id IS NOT NULL AND http_status BETWEEN 200 AND 299))
--
-- Ele exige um http_status 2xx para marcar CRIADO. Mas nessas linhas NAO HOUVE RESPOSTA HTTP
-- OBSERVADA: ela se perdeu com o 42501. Entao, do jeito que estava, so havia duas saidas, e as
-- duas ruins:
--
--   gravar um 200 INVENTADO, e o banco passaria a afirmar uma medicao que ninguem fez;
--   deixar a linha como estava, e o banco continua afirmando algo FALSO - que o resultado nao
--   existe, quando ele existe e tem numero.
--
-- A saida certa e o esquema DISTINGUIR AS DUAS FORMAS de uma linha estar criada: com resposta
-- observada, ou conciliada por leitura do Guardian. E o que a coluna conciliado_em faz.
--
-- O QUE ELA NAO E. Nao e "mais um campo de data". Ela e a prova de que aquela linha NAO tem
-- status medido - e o segundo CHECK abaixo torna isso impossivel de confundir: linha com
-- conciliado_em tem http_status NULL, obrigatoriamente. Nao existe linha meio conciliada.
--
-- O GRANT DE COLUNA VAI AQUI, E ISSO NAO E DETALHE. O defeito que originou este incremento foi
-- exatamente um GRANT UPDATE por coluna que faltou ao papel MM em tres ambientes, porque os
-- scripts criar-banco-* espelham privilegio por lista plana e lista plana nao expressa coluna.
-- Acrescentar a coluna e esquecer o grant dela reproduziria o mesmo defeito, com o mesmo
-- sintoma: o motor conciliaria, o UPDATE seria recusado com 42501, e a linha ficaria mentindo.
-- Os criar-banco-*.sh tambem foram atualizados (tabela GRANTS_COLUNA).
--
-- E REPETIVEL E VALE NOS QUATRO BANCOS. O nome do CHECK antigo e GERADO pelo PostgreSQL, porque
-- a 007M1 o declarou inline, e pode diferir entre bancos - entao ele e localizado pela
-- DEFINICAO, e nao pelo nome. O papel MM tambem tem nome proprio por ambiente
-- (fugates_mm_app, fugates_qas_mm_app, fugates_qas110_mm_app, fugates_qas130_mm_app), e e
-- encontrado por quem tem USAGE no esquema fugates DESTE banco - os criar-banco revogam o
-- acesso dos papeis alheios, entao a conferencia discrimina.
--
-- NAO TOCA: nenhuma linha existente muda de estado, nenhum SELECT ou INSERT e alterado, e o
-- caminho normal do motor continua exigindo 2xx - quem envia e recebe resposta grava como antes.

BEGIN;

-- ------------------------------------------------------------------ a coluna
ALTER TABLE fugates.protocolo_mm_pedido_compra
  ADD COLUMN IF NOT EXISTS conciliado_em timestamptz NULL;

COMMENT ON COLUMN fugates.protocolo_mm_pedido_compra.conciliado_em IS
  'Quando a linha foi fechada por CONCILIACAO - leitura do protocolo no Guardian - em vez de por resposta observada do POST. Preenchida apenas nesse caso, e nessas linhas http_status e NULL.';

-- ------------------------------------------------------------------ o CHECK antigo, pela definicao
DO $$
DECLARE alvo text;
BEGIN
  FOR alvo IN
    SELECT con.conname
      FROM pg_constraint con
      JOIN pg_class rel ON rel.oid=con.conrelid
      JOIN pg_namespace nsp ON nsp.oid=rel.relnamespace
     WHERE nsp.nspname='fugates' AND rel.relname='protocolo_mm_pedido_compra'
       AND con.contype='c'
       AND pg_get_constraintdef(con.oid) LIKE '%http_status >= 200%'
       AND pg_get_constraintdef(con.oid) LIKE '%CRIADO%'
  LOOP
    EXECUTE format('ALTER TABLE fugates.protocolo_mm_pedido_compra DROP CONSTRAINT %I',alvo);
    RAISE NOTICE 'CHECK antigo removido: %',alvo;
  END LOOP;
END $$;

-- ------------------------------------------------------------------ os dois CHECK novos, com NOME
-- Nomeados de proposito: o anonimo da 007M1 e o motivo de esta migracao ter de procurar por
-- definicao. Quem vier depois acha pelo nome.
ALTER TABLE fugates.protocolo_mm_pedido_compra
  DROP CONSTRAINT IF EXISTS protocolo_mm_criado_comprovado;
ALTER TABLE fugates.protocolo_mm_pedido_compra
  ADD CONSTRAINT protocolo_mm_criado_comprovado
  CHECK(estado<>'CRIADO' OR (protocolo_id IS NOT NULL
        AND (http_status BETWEEN 200 AND 299 OR conciliado_em IS NOT NULL)));

-- NAO EXISTE LINHA MEIO CONCILIADA. Com conciliado_em preenchida, o estado e CRIADO, ha
-- protocolo, e http_status e NULL - porque nao houve status medido. Sem este CHECK, uma linha
-- poderia ter conciliado_em E um http, e ninguem saberia qual dos dois e a verdade.
ALTER TABLE fugates.protocolo_mm_pedido_compra
  DROP CONSTRAINT IF EXISTS protocolo_mm_conciliacao_coerente;
ALTER TABLE fugates.protocolo_mm_pedido_compra
  ADD CONSTRAINT protocolo_mm_conciliacao_coerente
  CHECK(conciliado_em IS NULL
        OR (estado='CRIADO' AND protocolo_id IS NOT NULL AND http_status IS NULL));

-- ------------------------------------------------------------------ o grant da coluna nova
DO $$
DECLARE papel text; achou boolean := false;
BEGIN
  FOR papel IN
    SELECT rolname FROM pg_roles
     WHERE rolname LIKE '%\_mm\_app' ESCAPE '\'
       AND has_schema_privilege(rolname,'fugates','USAGE')
  LOOP
    EXECUTE format('GRANT UPDATE(conciliado_em) ON fugates.protocolo_mm_pedido_compra TO %I',papel);
    RAISE NOTICE 'UPDATE(conciliado_em) concedido a %',papel;
    achou := true;
  END LOOP;
  IF NOT achou THEN
    RAISE EXCEPTION 'Nenhum papel %%_mm_app com USAGE no esquema fugates neste banco. O grant de coluna NAO foi concedido, e sem ele a conciliacao falharia com 42501 dentro de um catch - exatamente o defeito que originou este incremento.';
  END IF;
END $$;

COMMIT;
