-- 007S8 - volta: a rota de retorno do SD exige https outra vez.
--
-- ATENCAO, e isto nao e formalidade: se houver QUALQUER linha gravada com url http, o Postgres
-- RECUSA esta volta, porque a restricao e validada contra o que ja existe. E assim que tem de ser
-- - uma linha gravada nao passa a mentir porque a regra mudou de ideia.
--
-- Nesse caso a decisao e administrativa, nao tecnica: ou a rota volta a ser https de verdade (e as
-- linhas antigas sao corrigidas por quem responde por elas), ou a volta nao acontece.
--
-- Reverter isto sem reverter o codigo deixa o motor SD reservando e falhando com 23514 em silencio
-- - exatamente o estado de 07/11/2026. Se reverter aqui, reverta tambem
-- RotasRetornoSd.EhHttpDaRedeInterna e o MapeadorProtocoloSd.
begin;

set role fugates_qas_owner;  -- fugates_dev_owner no DEV110

alter table fugates.protocolo_sd_ordem_venda
  drop constraint if exists ck_protocolo_sd_ordem_venda_url_retorno;

alter table fugates.protocolo_sd_ordem_venda
  add constraint ck_protocolo_sd_ordem_venda_url_https
  check (url_retorno like 'https://%');

reset role;

commit;
