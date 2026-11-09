# ACM QAS120 — processamento automático Guardian

## Decisões do operador
Reutilizar o fluxo automático DEV no QAS120. Incluir os testes QAS já recebidos e os novos. Centros 3011 e 3008. Preparar a liberação; a ativação real será apresentada com pacote, hashes, preflight e rollback. Sem commit/push, POST empresarial de teste ou alterações DEV/SD/MM.

## Evidência atual
DEV: fugates-acm-motor-dev.service ativo; polling 5s; lease 3min renovada em 20s; validação dinâmica de emissor/material; SOAP e REST habilitados; retorno DEV homologado. QAS: receptor 18087 ativo, SAP origem vhfufqs4ci:44300/client120, banco fugates_qas/role fugates_qas_acm_app/5433/schemafugates. Não existe fugates-acm-motor-qas.service. API privada QAS consultada em 07/11/2026 14:15:15Z: zero contratos nos centros autorizados. O receptor QAS não tem credencial Guardian; o DEV tem provider protegido em arquivo de ambiente existente. Nenhum segredo exportado.

## Abordagens
Usar uma instância QAS do mesmo HostIntegracao do DEV é a abordagem escolhida pela instrução “igual ao DEV”. Embutir worker no receptor contrariaria sua guarda receive-only e misturaria funções; usar motor DEV cruzaria bancos. Não criar motor, serviço de comando ou integração Guardian alternativos. O novo serviço é somente outra instância isolada do motor existente.

## Configuração candidata
Unidade fugates-acm-motor-qas.service; runtime versionado próprio e perfil /etc/fugates/qas120/acm-motor.env. Não copiar os perfis completos do DEV: usar somente parâmetros operacionais permitidos e referência ao provider Guardian existente, sem exportar valores. Origem SAP/client120 determina banco QAS/papel ACM como pares indivisíveis. Conservar loopback/5433/schema/passfile/Enlistfalse e verificação física por conexão.

Modo PostgreSql/Guardian; único worker ACM QAS; R57 normal autorizado somente na ativação final. Receptor permanece sem worker. Polling/lease/timeouts herdados dos valores comprovados do DEV. Guardian HML é o destino externo já usado pelo DEV: antes de criar, o pipeline consulta existência e recusa adoção silenciosa ou possível duplicidade. Retorno exato QAS: http://192.168.17.40/api/guardian/set26/callback/recebimento-qas; conferir binding efetivo e ACL antes da ativação. Não herdar a URL DEV.

## Lote e segurança empresarial
Inventariar novamente toda a fila ACM QAS em READ ONLY antes da ativação, identificar IntegrationId/contrato/item/versão/estado/tentativas/correlações. Incluir testes QAS existentes comprovadamente elegíveis e novos desde a primeira habilitação de recepção em 07/11/2026 14:09:10Z. Não usar o corte histórico DEV. Ausência de registros hoje não dispensa esse inventário final.

Preservar regras existentes de versão1, item, tipo de contrato/pesagem e statusT; cada alvo que não passar terá motivo explícito. Não relaxar regras para versões posteriores ou itens diferentes: apresentar ajuste separado se for necessário. Preservar JSON, fingerprint, claim/lease/fencing, journal e anti-replay. Sucesso, indeterminado, envio ativo, falta de correlação, recusa empresarial ou HTTP400 sem causa corrigida não recebem retry cego. Validar cadastros dinamicamente; ausência bloqueia antes da escrita externa. Guardar confirmação SOAP antes de iniciar REST.

## Verificação e promoção
Testes offline da composição QAS e pares cruzados, seleção e bloqueios; gateways simulados, nenhum POST externo. Usar binários de origem estável, preservar SD concorrente e gerar manifesto. Preflight físico READ ONLY: identidade, tabelas, ACLs e journal; autenticação PostgreSQL pelo passfile já existente. Não executar migration/GRANT; qualquer falta bloqueia a liberação e é apresentada com evidência.

Preparar backup protegido QAS/configuração, unidade inerte validada e rollback. Depois de autorização operacional do pacote concreto: instalar/iniciar somente motor ACM QAS e validar saúde, identidade, ausência de concorrência e resultado do lote autorizado. Nada de POST sintético ou replay manual. Rollback drena/para somente motor QAS; preserva efeitos externos e registros duráveis para reconciliação, nunca restaura banco sobre dados novos. DEV, receptorQAS, Nginx, leitor, SD/MM e bancos5432/5434 permanecem preservados.

## Descoberta física e condição de promoção
O preflight de07/11 comprovou banco/role/ACLs/provedor; inventário vazio. O retorno aprovado no código não tem location: Nginx expõe /recebimento-qas120 para18087, mas o pipeline exige /api/guardian/set26/callback/recebimento-qas. Preparar alias exato clonando a rota atual, sem alterar a existente. Isso acrescenta um delta Nginx ao plano de promoção: requer autorização operacional e exclusividade após o Claude concluir. O operador informou que Claude está trabalhando no Nginx; nenhuma publicação agora.

Antes de ativar, revisar/hash do bloco-fonte e configuração completa, rejeitar ACL ausente/aberta e destino diferente. release_checks.py valida artefatos: não é guarda do serviço e seu retorno não autoriza instalação. Revalidar identidade/ACLs/ambiente e overlay efetivos na promoção. Inventário final deve incluir latest_version e interromper a liberação se houver contratos com múltiplas versões, indeterminado, envio ativo ou correlação externa não reconciliada; nunca enviar V1 desatualizada silenciosamente. Esse gate deve ser repetido antes da ativação.
