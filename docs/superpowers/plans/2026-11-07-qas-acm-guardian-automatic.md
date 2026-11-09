# QAS ACM Guardian Automatic Release — Implementation Plan

> For agentic workers: use superpowers:executing-plans to execute inline, one task at a time. No commit without operator authorization.

**Goal:** preparar instância automática QAS do motor ACM existente, incluindo testes QAS elegíveis já recebidos e novos.

**Architecture:** receptor QAS permanece receive-only. Serviço fugates-acm-motor-qas.service separado executa o mesmo HostIntegracao já usado pelo DEV, com banco/papel/origemSAP/clientQAS inseparáveis e callbackQAS. Sem novo motor ou transportes.

**Tech Stack:** .NET10, systemd, Npgsql/PostgreSQL18/5433, adapters Guardian SOAP/REST existentes.

**Spec:** docs/superpowers/specs/2026-11-07-qas-acm-guardian-automatic-design.md, aprovado pelo operador neste chat em07/11/2026.

## Global Constraints
Não editar deploy/, registros de ambientes, factories/guards compartilhados ou arquivos SD. Não publicar/reiniciar agora nem executar POST real, migration, GRANT, DML ou replay. Somente repositório oficial e evidências locais. DEV/SD/MM/Toledo preservados. Ativação final exige autorização nominal do pacote.

## Review Focus
- Callback DEV numa instância QAS deve bloquear a promoção antes de qualquer execução.
- Configuração SAPQAS/clientDEV ou bancoQAS/roleDEV deve ser recusada pela guarda real.
- A lista inicial deve ser inventariada sem excluir silenciosamente testes nem consumir outras operações.
- Indeterminado, confirmação anterior e processamento ativo não recebem retry automático.
- Falha de startup/permissões deve interromper antes de habilitar execução empresarial.

## Task1 — configuração e prova offline
Files: create tests/R158.SapInboundReadiness.Tests/QasAcmAutomaticWorkerTests.cs; evidence/ACM_QAS_GUARDIAN_AUTOMATIC_20261107/candidate/*.
- [ ] Construir candidato sem segredos, com referência ao provider existente, valores DEV comprovados, corte QAS fixo da habilitação do receptor e retornoQAS.
- [ ] Testar composição worker/dataSource real sem abrir conexão; pares corretos e cruzados, únicos hosted workers, recorte, callback e simulação do pipeline existente.
- [ ] Se um defeito exigir delta produtivo, primeiro RED, informar arquivos e corrigir somente o necessário; caso contrário não alterar produção.

## Task2 — preflight e promoção controlada
Files: evidence/ACM_QAS_GUARDIAN_AUTOMATIC_20261107/preflight*.py, candidate/*.service, candidate/*.env.template, release-manifest.json, PROMOTION.md.
- [ ] Preparar inventário READONLY de alvos, estado, tentativas, correlações, tabelas e privilégios QAS.
- [ ] Validar provider apenas por presença e acesso efetivo, sem divulgar/capturar valores.
- [ ] Preparar unidade inerte, paths de configuração protegida, backup e rollback; conferir sintaxe offline.
- [ ] Testar binários exatos e registrar hashes; revisar segurança e preservar fonte estável.
- [ ] Entregar pacote concreto e pedir somente autorização operacional final para instalar/iniciar o motor QAS e despachar o lote nominal elegível.

## Ajuste do plano após o preflight
Banco, role, schema, provider e matriz ACL confirmados; nenhuma migration/GRANT necessária. Retorno QAS exige alias exato no Nginx, somente após Claude terminar e autorização operacional. Helper puro condicionado ao hash revisado do bloco; não aplicar durante concorrência. Inventário final inclui latest_version e bloqueia multiversões/indeterminado/ativo antes de iniciar motor. Preparação REVIEW_ONLY/inerta não declara readiness operacional.
