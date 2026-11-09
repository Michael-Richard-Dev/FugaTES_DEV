# QAS SAP DEV parity — plano focal

> Execução inline por tarefa, com testes e revisão antes da promoção.

**Objetivo:** receber contratos SAP/CPI no QAS sem mudar o contrato semAuthorization já operacional noDEV, persistindo H4 com ACK após commit e sem despachar Guardian.
**Spec:** docs/superpowers/specs/2026-11-07-qas-sap-inbound-dev-parity-design.md

1. [x] Conferir runtimeDEV por hash, configuração/rede QAS e ausência da rota interna.
2. [x] RED real antes do patch: modo recusado e401 em envio headerless simulado.
3. [x] Implementar somente guarda nova, endpoint e composição produtiva; manter Basic nos modos anteriores.
4. [x] Testar pares cruzados, porta real, headers/origem, centros, rollback/commit e idempotência.
5. [ ] Revisão focal independente, regressão e buildRelease.
6. [ ] Congelar fonte/release17 arquivos, SHA e código do instalador; não modificar deploy/ do Claude.
7. [ ] PreflightREADONLY/ACLs/backup e promoção sóQAS conforme autorização do operador; sem migration/GRANT ouPOST.
8. [ ] GET de rota/saúde, identidade física READONLY e preservação de outros serviços; liberar pausa após conclusão.
