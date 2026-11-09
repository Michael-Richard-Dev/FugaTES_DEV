# QAS120 — recepção SAP com o contrato operacional do DEV110

Decisão do operador em 07/11/2026: manter SAP/CPI sem Authorization e usar como referência a entrada DEV existente. Claude pausado no Nginx/receptor QAS18087. Preparar/liberar recepção e H4; workers e Guardian continuam desligados.

## Evidência e fronteira
O DEV8080 executa o R159B preservado; SHA da DLL coincide com a evidência R159B. Seu HandleDurableAsync não exige Basic: usa a rede corporativa, ACL Nginx e backend loopback. O runtime atual QAS tem Basic adicional e ProductiveEnabled=false. A URL pública solicitada já foi acrescentada como alias exato para18087, preservando todos os bytes anteriores do Nginx.

Reutilizar essa fronteira em modo explicitamente selecionado CorporatePrivateIngress, somente para QAS120/18087. Não é assinatura/atestação criptográfica da identidade SAP. Processos locais confiáveis/administrativos da VM fazem parte da fronteira, como no DEV; os headers sozinhos nunca são prova contra um processo local comprometido. Nenhum header de cliente permite entrar pela rede externa: Nginx deve impor a ACL SAP e substituir X-Real-IP/X-Forwarded-For. Não há proxy genérico para a porta privada. Não declarar origem empresarial atestada no monitor.

## Delta
Guarda focal valida par SAP por AmbientesSap/AcmEnvironmentBinding e deriva banco por AmbientesBanco.PorNome; exige par QAS/banco-papel correto, roleACM ouSAP,5433,loopback,schemafugates,Enlistfalse,Passfile explícito, ausência de senha direta. Modo requer referência nominal do operador e allowlist SAP. Conferência por requisição de IP local/remoto, porta REAL18087, método/caminho/rawtarget, ausência de query/Authorization e headers únicos reescritos. Somente centros3011/3008.

Basic permanece para modos existentes. Novo modo recebe somente: AutomaticProcessing, janela, worker global, INC005 e R57 desligados. Reutiliza DTO, canonicalizer e storePostgreSQL existentes; versão/H4/idempotência e ACK201 após commit intactos. Nenhum novo motor/provider, njs, certificado ou segredo. Sem migrations/GRANT, replay, POST empresarial de teste ou mudançasDEV/5432/5434/SD/MM.

## Promoção
Testes offline positivos/negativos e ACK bloqueado até commit. Publicação versionada QAS, conjunto exato17 arquivos, fonte congelada e SHA. Preflight de metadados/ACLs em sessãoREADONLY e teste de autenticação app somente leitura. Backup protegido do perfil/release e bancoQAS; restart somente callbackQAS após conferir ausência de conexões ativas e sem worker empresarial. Configuração só habilita recepção. PostchecksGET405+AllowPOST da rota privada e saúde dos endpoints preservados; não fazer POST para simular sucesso. Rollback restaura unidade/perfil/release, nunca dados empresariais.
