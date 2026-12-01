# Ambiente QAS110 — o quarto

Criado em 26/11/2026, a pedido do operador, espelhando o **QAS130** (o mais atualizado).
Sem motores de cadastros: nada de catálogo de transportadoras nem de emissores.

## O risco novo, antes de tudo

O QAS110 é o primeiro ambiente em que **nenhum dos dois campos do par SAP separa sozinho**:

| contra | o que é igual | o que separa |
|---|---|---|
| QAS120 e QAS130 | a origem, byte a byte | só o `sap-client` (110 / 120 / 130) |
| **DEV110** | o `sap-client`, **"110" nos dois** | só a origem, e ela difere por **uma letra**: `vhfufds4ci` (DEV) e `vhfufqs4ci` (QAS) |

Entre DEV110 e QAS120 havia duas defesas. Aqui há uma: trocar a origem **não dá recusa**, dá o
outro ambiente aprovado — e grava no SAP errado sem nada reclamar. É por isso que

- o par SAP continua conferido **inteiro** em cada chamada (`AmbientesSap.Por`);
- o banco e os papéis do QAS110 são **próprios** (`fugates_qas110`, `fugates_qas110_*`), o que faz
  o par (banco, papel) recusar a partida quando o par SAP fechou como o do vizinho;
- `criar-banco-qas110.sh validar` confere o cruzamento de credencial **nos dois sentidos**, agora
  contra três vizinhos (DEV110, QAS120, QAS130).

Está dito em voz alta em `AmbientesSap.Qas110`, `AmbientesBanco.Qas110`, `ambiente-qas.sh` e no
cabeçalho da tabela `PAPEIS` do `criar-banco-qas110.sh`.

## A tabela do ambiente

| | valor | onde |
|---|---|---|
| SAP | `https://vhfufqs4ci.sap.fugacouros.com.br:44300`, client `110` | `AmbientesSap.Qas110` |
| serviço de pesagem | `/sap/opu/odata/sap/ZUI_ACM_RECPESAGEM/ReceberPesagem?sap-client=110` | informado pelo operador |
| banco | `fugates_qas110`, papéis `fugates_qas110_*` | `AmbientesBanco.Qas110` |
| receptor (Guardian e SAP) | porta **18089** | `IngressosPrivadosReceptor.Qas110` |
| API privada de leitura | porta **18768**, frase `FUGATES-UNIFIED-POSTGRESQL-QAS110` | `LeituraPrivadaIngressos.Qas110` |
| comandos de reenvio | porta **18769** | `ComandoRetryIngressos.Qas110` |
| túnel SD do desktop | porta local **15437** | `Criar-Desktop-QAS.ps1` |
| unidades systemd | `fugates-callback-qas110`, `fugates-sd-protocolo-qas110`, `fugates-acm-manual-retry-qas110`, `fugates-leitura-qas110`, `fugates-mm-qas110-purchase-orders`, `fugates-acm-motor-qas110` | `UnidadesSystemd.Qas110` e `ambiente-qas.sh` |
| diretório de estado do MM | `/var/lib/fugates-mm-qas110` | `MmRetryPolicyFile` |
| configuração na VM | `/etc/fugates/qas110` | `ambiente-qas.sh` |

Portas escolhidas na sequência das livres (18086–18088 receptores; 18762–18767 leitura e comandos),
aprovadas pelo operador em 26/11/2026. Os instaladores conferem na VM antes de criar a unidade:
tabela que afirma porta livre não prova nada sobre a máquina.

## As rotas: forma LONGA, e por quê

O operador já combinou estas três URLs com o SAP e com o Guardian em 26/11/2026:

```
SAP ACM     http://192.168.17.40/api/v1/integracoes/sap/contratos-qas110
TOLEDO ACM  http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110
TOLEDO SD   http://192.168.17.40/api/guardian/set26/callback/venda-qas110
```

O `instalar-rotas-qas.sh` cria **as duas formas** de cada rota — a curta, na raiz
(`/recebimento-qas110`), e a longa, sob o caminho canônico — e as duas chegam ao mesmo receptor.
Mas as guardas comparam o caminho **byte a byte**, e por isso o que vale nelas é a forma que o
mundo de fora vai chamar:

- `RotasRetornoSd.Qas110` = `/api/guardian/set26/callback/venda-qas110`
- `AcmR104Bindings.InternalHmlUrlQas110` = `http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110`

Isso é **assimétrico** com o QAS120 e o QAS130, que usam a forma curta nos perfis. A assimetria é
deliberada: registrar a curta enquanto o Guardian chama a longa faria todo protocolo do QAS110
nascer bloqueado com `SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE` — um código que fala de "outro ambiente"
sobre uma rota que é deste.

## O que já está no código

Sete tabelas, uma entrada cada: `AmbientesBanco`, `AmbientesSap`, `LeituraPrivadaIngressos`,
`ComandoRetryIngressos`, `IngressosPrivadosReceptor`, `RotasRetornoSd`, `UnidadesSystemd`.

Mais as listas de **quem aceita o que**, que são decisão de cada fluxo e não derivam das tabelas:

| fluxo | arquivo |
|---|---|
| devolutiva de SD | `DevolutivaSdComposition` |
| comando Toledo→SAP | `ToledoSapCommandComposition` |
| envio Toledo→SAP autorizado | `ToledoSapReturnComposition` |
| ingresso privado de contratos do SAP | `SapCorporatePrivateIngress` |
| papel ACM exige R57 | `HostIntegracaoComposition` |
| caminhos do motor MM | `MmRetryPolicyFile` (e `MmLinuxOptions`, que lê dele) |
| rota de callback do ACM | `AcmR104Bindings` |

Scripts: `deploy/qas-dev/ambiente-qas.sh` (caso `QAS110`), `deploy/qas-dev/criar-banco-qas110.sh`,
`deploy/desktop-dev/Criar-Desktop-QAS.ps1` (`-Ambiente QAS110`),
`deploy/qas-dev/atestados-acm-qas110.env` (**inventário**, com `PREENCHER_*`: diz quais valores o
motor de ACM vai pedir e qual é a rota de callback deste ambiente — **nenhum script o lê**, assim
como o do QAS130. O arquivo que o motor usa é `/etc/fugates/qas110/acm-motor.env`, montado pelo
`instalar-acm-qas.sh preparar` com marcadores para o operador preencher).

Testes: `AmbientesBancoTests` passou a cobrar **quatro** ambientes e a provar banco e papéis
próprios do QAS110; os casos de "par cruzado" que usavam (host do QAS, client 110) foram
reescritos, porque aquele par deixou de ser cruzamento e passou a ser este ambiente.

## Estado em 27/11/2026 — o ambiente está no ar

| camada | estado |
|---|---|
| banco `fugates_qas110` | criado do QAS130, `VALIDADO: 0 pendencia(s)`, 4 logins, privilégios alinhados |
| rotas no nginx | 6 (as três curtas e as três longas), nenhuma rota do DEV alterada |
| IPs `192.168.254.118` e `10.200.2.19` | nas três camadas: firewall, nginx e aplicação |
| receptor `fugates-callback-qas110` | ativo, porta **18089**, `GET /venda = 200` |
| motor SD `fugates-sd-protocolo-qas110` | ativo, varredura a cada 3 min, corte 01/11/2026 |
| API de leitura `fugates-leitura-qas110` | ativa, porta **18768**, chave nos dois lados |
| comandos `fugates-acm-manual-retry-qas110` | ativo, porta **18769**, aprovações em `[]` |
| desktop `C:\FugaTES_QAS110` | binários com QAS110, login autenticando, túnel de leitura de pé |
| motor ACM `fugates-acm-motor-qas110` | ativo, recorte automático desde `2026-11-27T16:31:26Z`, `DB_AVAILABLE` a cada ciclo |
| motor MM `fugates-mm-qas110-purchase-orders` | ativo desde 30/11/2026, `snapshot.json` no primeiro ciclo, masterdata desligada |

### O SD, conferido em 30/11/2026

O fluxo de SD está pronto de ponta a ponta — mais pronto que o de ACM, porque **não tem tabela de
mapeamento para aprovar**. As guardas do `MapeadorProtocoloSd` conferem a linha da ordem (item,
recebedor, centro, referência) e a rota de retorno byte a byte; quando a lista de cadastro do
Guardian está vazia, a decisão fica com o Guardian, nunca liberada por falta de informação.

| peça | estado |
|---|---|
| rota da devolutiva | `GET /api/guardian/set26/callback/venda` = **200** no receptor |
| `SdInbound:DevolutivaEnabled` | **`true`, na linha da unidade** — não no `callback.env` |
| vínculo da devolutiva | `ConnectionStrings__Toledo`, papel de **ACM**, `pg.pass` modo 600 |
| concessões do papel de ACM | `INSERT,SELECT,UPDATE` em `devolutiva_sd_pesagem` e `protocolo_sd_ordem_venda` |
| motor `SdProtocolo:Enabled` | `true`, varredura a cada 3 min, `0 linha(s) lidas` (sem ordem no SAP) |
| `SdProtocolo:RemessaAutomatica` | **`true`** — herdado do DEV110 e **mantido por decisão do operador em 30/11/2026** |
| `SdProtocolo:SaidaAutomatica` | ausente, logo **`false`** — o passo que não se desfaz exige clique |
| protocolos e devolutivas no banco | `0` e `0` |

**A `RemessaAutomatica` ligada é escolha, não descuido.** No código ela nasce desligada, porque
escreve documento no SAP; aqui ela veio `true` do DEV110 pela herança de valores efetivos — a
mesma herança que trouxe o `LoopbackOnly` e causou o 404 do SAP. Em 30/11/2026 o operador foi
avisado e decidiu **mantê-la ligada**, para exercitar o automático de ponta a ponta neste
ambiente. Então: na primeira pesagem que o Guardian devolver, o motor cria a remessa, ajusta e
grava o texto da NF-e sozinho. A `SaidaAutomatica`, que é o passo que não se desfaz, continua
desligada e exige clique. Quem for "corrigir" esta linha para `false` depois, leia isto primeiro.

**A chave da devolutiva estar na linha da unidade, e não no arquivo, custou uma conclusão errada
em 29/11/2026**: um `grep` no `callback.env` não a encontra, e eu afirmei que a rota não estava
publicada quando ela estava. O `.NET` lê as duas fontes e a linha de comando ganha. Por isso o
`ligar-devolutiva-sd-qas.sh` confere **os dois lugares** e imprime qual é o efetivo, e o
`instalar-servicos-qas.sh preparar` passou a escrever a chave como `false` no arquivo — para ela
existir, visível, em vez de ser invisível como foi aqui.

### 30/11/2026 — o primeiro contrato e a primeira ordem de venda

O SAP postou o contrato `0000000049` às 11:59 e o Guardian recebeu a ordem de venda `216/10`.
Nenhum dos dois atravessou de primeira, e as paredes foram **todas diferentes** — vale a lista,
porque cada uma tinha sintoma parecido e causa distinta.

| o que parou | causa real |
|---|---|
| contrato em `R170_PARTNER_MAPPING_REQUIRED` | faltavam **dois** mapeamentos, parceiro e material |
| contrato seguia parado após aprová-los | o motor não reprocessa erro com `erro_reprocessavel=false` |
| reenvio manual recusado com `BUSY` | `AGUARDANDO_REPROCESSAMENTO` bloqueia por si só; a recuperação exige versão **imaculada** |
| ordem de venda recusada com HTTP 400 | **o Guardian não tinha o item `4000313`** |
| ordem seguia parada após cadastrar o item | a linha `RECUSADO` faz o motor pular a chave para sempre |

**Desfecho.** Contrato e protocolo do ACM foram criados **à mão** no Guardian (contrato sequencial
`1671`, protocolo `197`), porque o reenvio manual não alcança uma integração que já tem journal.
A ordem de venda virou o protocolo `198` **sozinha**, depois de o item ser cadastrado e a chave
liberada — e isso prova o fluxo de SD de ponta a ponta.

**Duas lacunas de desenho ficaram expostas, e nenhuma é do QAS110:**

1. **recusa do Guardian é terminal no SD.** `RegistroProtocolosSdPostgreSql.LerAsync` lê a tabela
   inteira, sem filtrar estado, e o worker pula toda chave conhecida. Uma recusa por cadastro
   faltante — o caso mais comum e o mais fácil de corrigir — só voltava a ser tentada com `delete`
   no banco. **Resolvido pelo `liberar-protocolo-sd-qas.sh`**, que é a operação que a própria
   mensagem do `CriadorProtocoloSd` já nomeava ("confira no Guardian antes de *liberar*") e que
   nunca tinha sido escrita. Ele distingue o que é seguro do que não é: `CRIADO` nunca libera;
   `RECUSADO` com 4xx e sem `protocolo_id` é seguro, porque o Guardian respondeu e recusou;
   `DESFECHO_DESCONHECIDO` e recusa fora de 4xx exigem `CONFERIDO_NO_GUARDIAN=1`, porque aí não se
   pode afirmar que nada foi criado. A liberação vai para o journal antes de a linha sair da
   tabela. **Não** foi feito reprocessamento automático de propósito: recusa quase sempre pede
   correção humana, e repetir a cada 3 minutos esconderia que alguém precisa agir;
2. **a conciliação não fecha, e a causa está escondida.** O `conciliar-acm-qas.sh` monta tudo e a
   prévia responde `GUARDIAN_RECONCILIATION_LOOKUP_UNAVAILABLE`. Descartado o que dava para
   descartar de fora: a consulta do contrato por SOAP responde `Erro 0` com o contrato completo
   (sequencial 1671), e as três credenciais do Guardian no `acm-motor.env` são **idênticas** às
   que o motor de SD recebe por `LoadCredential` — e essas criaram o protocolo 198. Logo, **o
   motor de ACM vai autenticar normalmente**; o defeito latente que se suspeitou não existe.
   Sobra a leitura REST do protocolo, e a causa está num `catch` sem filtro nem log
   (`AcmGuardianReconciliation`, última linha do `Inspect`), que transforma qualquer exceção —
   rede, autenticação, formato, nulo — num único código que não diz nada. **Para avançar é
   preciso registrar a exceção ali e reconstruir o pacote do callback**, que é o release do
   receptor. Não se fez por isso: mexer no serviço que está no ar para acertar o registro local
   de um contrato de teste não se paga;

   Uma armadilha achada no caminho e que vale para qualquer script futuro: o
   `Guardian__Signature` do `acm-motor.env` está **entre aspas literais**. O systemd as remove ao
   ler um `EnvironmentFile`, então o processo vê o valor limpo; qualquer ferramenta que leia o
   arquivo cru precisa removê-las, ou manda `"133289"` onde o Guardian espera um inteiro e recebe
   HTTP 400.

3. **o reenvio manual nunca foi exercitado.** Os três `approvals.json` estão vazios, não existe
   `normalConfigurationFile` em ambiente nenhum, e montar a autorização exigiu vencer quatro
   portões não documentados: camelCase no JSON das opções, o par SAP na configuração base, a URL
   do Guardian e as credenciais por arquivo restrito. O `autorizar-reenvio-acm-qas.sh` faz isso
   hoje, mas o alvo precisa ser uma versão nova do contrato, não a travada.

**E um defeito real foi corrigido**: a chave da NF-e viajava ao SAP numa pesagem de saída. Ver
`ToledoSapODataPayload` e o teste `Exit_clears_the_nfe_key_instead_of_forwarding_what_Guardian_sent`.

### O reenvio manual, e por que ele não recupera o primeiro contrato

Levantado em 30/11/2026, com o contrato `0000000049` parado em
`R170_PARTNER_MAPPING_REQUIRED`. O mapeamento de parceiro foi aprovado e **o contrato continuou
parado**: aprovar o mapeamento abre o portão, não empurra o contrato por ele. Quem reprocessa um
contrato com `erro_reprocessavel=false` é o reenvio manual, e o motor automático nunca volta nele
— `NO_WORK` a cada volta, com a projeção intacta em `11:59`.

**O contrato É elegível.** Todas as condições do segundo ramo de `AcmManualRetry.SafeToSupersede()`
fecham: `estado=AGUARDANDO_REPROCESSAMENTO`, `fencing_token=1`, uma tentativa com `desfecho=FALHA`,
`fase_envio=RESULTADO_RECEBIDO`, etapa e erro exatos, `worker` e `lease` nulos, e o fingerprint da
integração igual ao da versão.

**O que falta é um número que o ambiente não tem.** Como o contrato não traz `Item`, o
`profile.Validate` força `AllowedStage=SoapOnly`; e para esse estágio o `ApproveNormal` preenche
`ManualRecoveryScope`, o que faz `AcmGuardianEmitterResolver.UsesDynamic` devolver **true
incondicionalmente** e exige `DynamicEmitterSignatureId > 0`. No QAS110 ele é `0`.

Daí a consequência que surpreende: **o reenvio manual não usa a tabela de mapeamentos.** Ele
resolve o emissor consultando o Guardian na hora, com a assinatura declarada — por desenho, a
recuperação manual não confia na tabela estática, ela relê a fonte. O mapeamento aprovado vale para
o **motor**, nos contratos novos.

**E isto NÃO é defeito de replicação do QAS110.** Conferido em 30/11/2026: o QAS120 e o QAS130
também têm `DynamicEmitterSignatureId=0`, e os três `approvals.json` estão em `[]`. O reenvio
manual nunca foi exercitado em ambiente nenhum — não é peça que o QAS110 perdeu ao ser replicado,
é peça que ninguém montou ainda. A consequência vale para produção: **hoje não há caminho
exercitado para recuperar um contrato barrado por falta de cadastro**, e um dia vai haver um.

Para destravar é preciso **uma assinatura do Guardian** — o mesmo artefato que o
`instalar-mm-qas.sh` pede ao falar de `MASTERDATA=1`. Com ela, o resto está mapeado e é construível:

| peça | estado |
|---|---|
| `approvals.json` dos três ambientes | `[]` — **nenhum reenvio jamais foi autorizado em lugar nenhum** |
| `normalConfigurationFile` | não existe em nenhum ambiente; seria o primeiro |
| campos que faltam no perfil | `contract` e `normalConfigurationFile` (o instalador escreve só sete chaves) |
| `GuardianEnvironment` / as três evidências | já corretos no `acm-motor.env` (`HML`, `QAS110-ACM-20261127`) |
| digest da aprovação | obtido em **duas voltas**: aprovação provisória com digest de forma válida destrava a prévia, que devolve o `snapshot.Digest()` real |
| prévia | `GET 127.0.0.1:18769/api/v1/acm/manual-retry/<id>/preview`, `Authorization: Bearer` com o `command.key` |
| formato dos hashes | 64 hex **MAIÚSCULOS** (`Hash()` recusa minúsculas) |

### O MM, instalado em 30/11/2026

| peça | estado |
|---|---|
| unidade `fugates-mm-qas110-purchase-orders` | **ativa**, `snapshot.json` escrito no primeiro ciclo |
| `mm-runtime.json` | `/etc/fugates/qas110/`, `Enabled: true`, intervalo 180 s, corte 01/11/2026 |
| par SAP na unidade | origem do QAS, `Sap__SapClient=110` |
| banco e papel | `fugates_qas110` + `fugates_qas110_mm_app` |
| diretório de estado | `/var/lib/fugates-mm-qas110` (quinta coluna de `MmRetryPolicyFile`) |
| credencial do banco | `~/.fugates-mm-qas110/config/database.credential.json`, `-r--------` de `fugates-http` |
| `MasterdataValidationEnabled` | `false` — exige assinatura Guardian **deste** ambiente |
| `CallbackUrl` | `https://webhook.site/4b09…`, **o mesmo do QAS120 e do QAS130** |

**O `CallbackUrl` compartilhado é escolha consciente, e contraria o cabeçalho do próprio
instalador**, que diz que ele é de cada ambiente "de propósito: dois ambientes devolvendo no mesmo
endereço misturariam as devolutivas, e separar não custa nada". O QAS120 e o QAS130 já usavam o
mesmo UUID — o QAS130 nasceu copiando o do QAS120 —, e em 30/11/2026 o operador foi informado e
optou por repetir o valor no QAS110 em vez de separar. Consequência registrada: a devolutiva de
pesagem do MM dos três QAS cai no mesmo balde público, e nenhuma delas volta para o FugaTES.
Separar é trocar uma linha no `mm-runtime.json`.

**Dois defeitos de instalador corrigidos no mesmo dia, achados aqui.** O `chmod 0400` impresso pelo
script falhava com `cannot access '*.json'`: o glob é expandido pelo shell de quem chama, antes do
`sudo`, e o diretório nasce `0700` de `fugates-http`, que o operador não lista — agora vai dentro de
um `bash -c`. E a saída terminava com "Nada foi alterado" duas linhas depois de "`mm-runtime.json`
criado"; isso importava porque o `aplicar` seguinte **preserva** o runtime existente, e quem lesse a
frase e voltasse com `MASTERDATA=1` seria recusado por um arquivo que acreditava não existir.

### O ACM, e o que ficou deliberadamente sem aprovação

O `acm-motor.env` nasceu com 74 chaves herdadas do DEV, 3 do ambiente, as 3 credenciais do Guardian
herdadas **por declaração do operador** (a conta é a mesma; a `AuthorizationReference` nunca é
herdada) e 42 marcadores preenchidos pelo `preencher-acm-qas110.sh`, que registra o valor **e o
motivo** de cada um.

A decisão que importa está nas **15 `EvidenceReference` dos mapeamentos**, que ficaram
`NOT_APPROVED`. O instalador herda do DEV110 a tabela de parceiros e materiais — centro,
`SapPartnerId`, `SapMaterial`, `GuardianCode` — e avisa que ela diz *em que centro, material e
parceiro o motor opera*. E o `Proven()` do código **não recusa o texto do marcador**: ele recusa
vazio e quatro literais, entre eles `NOT_APPROVED`. Preencher aquelas quinze com uma referência de
evidência ativaria a tabela do DEV110 dentro do QAS110, e o motor mandaria ao Guardian códigos de
emissor de outro ambiente com aprovação que ninguém deu.

Com `NOT_APPROVED` os mapeamentos existem na lista — o motor segue o mesmo caminho de código do DEV
e do QAS130 — e nenhum casa. Cada contrato para em `R170_PARTNER_MAPPING_REQUIRED` **dizendo qual
parceiro falta**, e cada um entra pelo `mapear-parceiro-acm-qas.sh`, que lê o emissor do Guardian
em vez de derivá-lo do padrão dos outros.

O desktop conectou como `fugates_qas110_read_app` no `fugates_qas110` — e a tela de login
autenticou, o que faz do QAS110 o **primeiro** ambiente onde o incremento 008 funciona de ponta a
ponta: os outros três ainda rodam a API de leitura sem a rota `POST /dev/read/login`.

Falta: **os mapeamentos de parceiro e material do QAS110**, que serão descobertos um a um pelo que
o motor acusar no primeiro contrato, e o **motor MM** (atestados `ATIVACAO` e `CORTE_WINDOWS`, que
recusam o `aplicar` sem as declarações do operador — proposital).

## O que a criação revelou, e que vale para o próximo ambiente

Quatro defeitos reais apareceram por ser este o **quarto** ambiente — nenhum deles tinha como
aparecer com três:

1. **`GRANT ON ALL TABLES` achata exceções por tabela.** O QAS110 nasceu com 450 concessões contra
   383 da origem: seis papéis com escrita e quatro com leitura em `fugates.usuario`, mais as três
   tabelas de cadastros. Fechado pelo gate **008-A4** e pelo `alinhar-privilegios-qas110.sh`.
2. **O gate 008-A3 nunca tinha sido aplicado** nos três ambientes antigos — o `acm_app` de todos
   estava sem `SELECT` na tabela de login. Aplicado nos quatro em 27/11.
3. **`liberar-ip-qas.sh` pressupunha ambiente instalado.** Num ambiente novo ele editava o nginx,
   morria no `callback.env` ausente e nunca chegava ao `nginx -t` nem ao reload. Ganhou guarda que
   para antes de tocar em nada.
4. **`grep` sem casamento sob `pipefail`.** O mesmo script abortava ao procurar a chave
   `AllowedSourceAddresses__N`, que não existe em ambiente novo — o caso vazio estava previsto, o
   comando falhando não.

E uma decisão de desenho: a **forma da rota de retorno do SD** saiu do sufixo e foi para a tabela
`ambiente-qas.sh` (`ROTA_RETORNO_SD`), porque ela não é derivável — o QAS110 usa a longa e os
outros dois a curta.

## O que falta, e é seu

1. ~~**Banco.**~~ **Feito.** `fugates_qas110` criado a partir da estrutura do `fugates_qas130`, 22
   tabelas idênticas, sem dado, `PUBLIC` revogado, seis papéis com senha e o `owner` sem — e o
   cruzamento de credencial conferido nos dois sentidos contra os três vizinhos: nenhum papel
   atravessa. Os quatro logins do incremento 008 entraram, e o gate 008-A3 foi aplicado nos
   **quatro** bancos (nos três antigos ele estava pendente desde 17/11, o que teria dado
   `UNIFIED_DEV_READ_PRIVILEGE_REQUIRED` na tela de login do DEV110).

   Dois gates nasceram do que a criação revelou, e os dois estão em `docs/Incrementos/008/`:
   **008-A4** tirou a escrita em `fugates.usuario` de seis papéis do QAS110, e o
   `alinhar-privilegios-qas110.sh` revogou outras 43 concessões que o `GRANT ON ALL TABLES` havia
   achatado. Ver o cabeçalho do `criar-banco-qas110.sh`: quem criar o quinto ambiente precisa do
   mesmo passo.
2. **Tabela de usuários (incremento 008).** O `fugates_qas110` já entrou nas listas do
   `aplicar-008A1.sh` e do `aplicar-008A3.sh`, e o `case` do gate 008-A3 já conhece o papel ACM
   deste ambiente. Rode os dois **depois** do banco existir: a cópia é de estrutura, então a
   `fugates.usuario` chega lá vazia e a tela de login não encontraria ninguém.
3. **Serviços e rotas na VM**, com o ambiente como **argumento** (`AMB=QAS110`, nunca variável):
   `instalar-servicos-qas.sh`, `instalar-rotas-qas.sh`, `instalar-leitura-qas.sh`,
   `instalar-comando-qas.sh`, `instalar-release-acm-qas.sh`, `instalar-acm-qas.sh`,
   `instalar-mm-qas.sh`, `liberar-ip-qas.sh` — cada um em `conferir` antes de `aplicar`.
4. **Atestados.** O `instalar-mm-qas.sh` recusa o `aplicar` sem `ATIVACAO` e `CORTE_WINDOWS` do
   QAS110 — ambiente sem padrão **falha fechado**, de propósito, e os do QAS120/QAS130 não servem.
   O mesmo vale para os `PREENCHER_*` do `atestados-acm-qas110.env`.
5. **Mapeamentos do ACM.** O QAS130 tem dez (`mapeamentos-acm-qas130.env`): par SAP↔Guardian por
   centro, com referência de evidência. São dados de negócio deste ambiente e eu não os inventei —
   levante-os com `mapear-parceiro-acm-qas.sh AMB=QAS110` e as consultas do `tools/`.
6. **Desktop.** `.\Criar-Desktop-QAS.ps1 conferir -Ambiente QAS110` e depois `aplicar`: ele copia
   `C:\FugaTES_QAS130` para `C:\FugaTES_QAS110` e reescreve carrier/sd/mm/unified. A chave de
   leitura (`...\FugaTES\QAS110\READ_API_KEY`) e as senhas do Gerenciador de Credenciais são suas.
7. **IP do Guardian e do SAP** na lista do nginx, para a porta 18089 (`liberar-ip-qas.sh`).

## Nota sobre publicar

Os três ambientes atuais saem do **mesmo build**, e o QAS110 também vai sair. A árvore de trabalho
hoje mistura frentes não commitadas (painel/login e o trabalho do Codex), então qualquer publicação
para a VM ou para uma pasta de desktop leva tudo junto. Isso não é consequência do QAS110 — é o
estado da árvore, e continua valendo.

## 30/11/2026 — o MM: um grant de coluna que apagava a prova

O envio automático do MM nunca funcionou em **nenhum** dos três QAS. Vinte pedidos, semanas, sem
um único erro visível. A causa não estava no fluxo: estava num `GRANT`.

A `MIGRATION_007M1` dá ao papel MM apenas `SELECT,INSERT` na tabela e `UPDATE` em **cinco
colunas** — privilégio mínimo de propósito. Os `criar-banco-qas*.sh` espelham privilégio por uma
lista *plana* (`INSERT,SELECT`), que não tem como expressar coluna. O QAS120 nasceu do DEV e
perdeu o grant, o QAS130 nasceu do QAS120, o QAS110 do QAS130. Herança, sem erro de instalação.

O efeito era pior que uma falha:

1. a reserva era inserida (`INSERT`, permitido);
2. o POST era tentado;
3. o `UPDATE` do `FecharAsync` era recusado com **42501**, dentro de um `catch`;
4. a linha ficava para sempre em `INDETERMINADO` com a mensagem da **reserva** —
   *"Reservado antes do POST"* —, que afirma **o oposto** do que aconteceu.

Quem olhasse a tela concluía que nada havia sido enviado. O grant ausente não causava a falha de
envio: **apagava a prova dela**.

E nada disso aparece em `information_schema.table_privileges`, que é onde se olha. Grant de coluna
só aparece em `column_privileges`. Por isso o `conferir-paridade-ambientes.sh` ganhou a seção 3,
que compara grants de coluna contra o DEV110 — a referência, por ter recebido as migrações.

### O que fazer num ambiente novo

```
GRANT UPDATE(estado,http_status,protocolo_id,mensagem_segura,atualizado_em)
  ON fugates.protocolo_mm_pedido_compra TO <papel_mm>;
GRANT UPDATE(estado,claim_token,envio_iniciado_em,resultado_json,atualizado_em)
  ON fugates.protocolo_mm_reenvio_comando TO <papel_mm>;
```

Já está na tabela `GRANTS_COLUNA` dos três `criar-banco-qas*.sh`.

### A validação de masterdata, e por que ela importa

Corrigido o grant, o desfecho passou a ser gravado — e apareceu `RECUSADO / HTTP 400`, que não diz
**qual** cadastro falta. O DEV110 não tem esse problema porque roda com
`MasterdataValidationEnabled: true`: ele confere emissor e material no Guardian **antes** de postar.
Os três QAS rodavam com `false` e postavam às cegas.

Ligado no QAS110 em 30/11/2026, a mesma situação passou a gravar `MM_PRECHECK_MATERIAL_MISSING`,
com `http_status` **vazio** — não postou. O material é nomeado; o emissor seria também.

Para ligar: um `retry-policy.json` em `/home/michael/.fugates-mm-<amb>/config/`, modo `0400` e dono
igual ao do `database.credential.json`, e então `MASTERDATA=1` no `instalar-mm-qas.sh`.

**A assinatura Guardian é uma só para todos os ambientes: `133289`**, confirmado pelo operador em
30/11/2026. O instalador recusava, até esse dia, um arquivo idêntico ao do DEV alegando que o QAS
"assinaria com a assinatura do DEV" — premissa falsa, e o guarda recusava justamente o arquivo
certo. Hoje ele confere o que é risco de verdade numa cópia crua: `"enabled":true` (que exige
`operatorSid` e `authorizationReference`, atestados do operador) e `legacyEvidence` preenchido.

O conteúdo correto, e suficiente, é:

```
{"enabled":false,"guardianSignatureId":133289}
```

### Resultado

Protocolo **199** criado automaticamente pelo ciclo do motor no QAS110 — o primeiro protocolo MM de
um ambiente de qualidade.

### Ainda pendente

- **QAS120 e QAS130** têm 18 linhas presas com a mensagem enganosa. O grant já foi aplicado nos
  dois, mas cada linha precisa de conferência no Guardian antes de qualquer reenvio: a mensagem
  gravada não diz se o POST saiu.
- O `RetryCommandsEnabled` continua **falso** nos QAS (fixo no instalador), então o botão de
  reenvio da tela segue indisponível. Ligá-lo exige os atestados do operador.

### O que a paridade encontrou, rodada em 30/11/2026

A seção 3 do `conferir-paridade-ambientes.sh` engana à primeira vista: as dezenas de linhas
"falta em: DEV110" **não** significam que o DEV tenha menos privilégio. É o contrário — os papéis
`acm` e `sd` dos QAS recebem `GRANT ... UPDATE ON ALL TABLES` pela lista plana, o que aparece em
`column_privileges` como *todas* as colunas; o DEV tem o desenho de privilégio mínimo das
migrações. Ou seja: **os QAS não implementam esse desenho**. Estão sobre-privilegiados em
`acm`/`sd` e estavam sub-privilegiados em `mm`. Uma causa só, dois sinais opostos.

Alinhar `acm`/`sd` ao desenho mínimo é trabalho deliberado e com risco real de quebra — exige
replicar o conjunto exato de colunas de cada migração, tabela por tabela. Fica registrado como
decisão, não como pendência de correr.

**O achado acionável** foi a mesma falha do MM, intacta, em outro papel: o `sap_inbound` dos três
QAS não tinha `UPDATE(ultima_versao)` em `contrato_sap_toledo_identidade`, que o do DEV tem.

Ele estava **dormente**: nada se conecta como `sap_inbound` hoje — nem nos QAS, nem no DEV — e a
ingestão de contratos roda com o papel `acm`, que nos QAS tem UPDATE de tabela inteira. Mas o
desenho tem papel próprio para ela (`PapelSapInbound`, e o par banco+papel é verificado), e o
`update ... set ultima_versao` roda em **toda** registração, inclusive a primeira, dentro de uma
transação com `rollback`. No dia em que o receptor fosse ligado ao papel próprio, nenhum contrato
seria armazenado, com 42501 e sem mensagem útil. Concedido nos três e gravado em `GRANTS_COLUNA`.

**Divergência de configuração real:** o QAS110 tem **dois** endereços em
`SapInbound__PrivateIngress__AllowedSourceAddresses`; QAS120 e QAS130 têm **seis**. Se o SAP ou o
Guardian chamarem de um endereço fora dos dois, o receptor devolve 404 — e esse 404 não diz qual
das sete condições do portão falhou.

**Chaves só no QAS120** (`INC005_WORKER_ENABLED`, `MotorIntegracao__AcmInboundWindow__Enabled`,
`ToledoSapReturn__GuardianAckMode`) são o padrão inverso: configuração antiga que não foi
propagada porque não devia ser.

**Unidades em falha, e a quem pertencem.** `fugates-mm-qas.service` é duplicata do
`fugates-mm-qas-purchase-orders`: o nome não bate com o diretório de credenciais que o código
deriva, então ela nunca pôde funcionar — 67.701 reinícios. As outras três são da frente do Codex,
por árvores de build distintas (`FugaTES_DEV` e `C:\Users\TI\Documents\ChatGPT\...\staging\`):
`fugates-emissores-qas130`, os `fugates-qas130-toledo-active-bp-r*` (que recusaram com
`SERVICE_ARGV_REJECTED` e `Rollback: NOT_REQUIRED`) e o `fugates-callback-qas130`, parado de
propósito. Com o callback do QAS130 fora do ar, aquele ambiente não recebe nada — motores rodam,
nada chega.

### QAS120 desativado em 30/11/2026

O operador aposentou o ambiente. As seis unidades foram paradas e desabilitadas —
`fugates-callback-qas`, `fugates-sd-protocolo-qas`, `fugates-acm-motor-qas`,
`fugates-leitura-qas`, `fugates-mm-qas-purchase-orders`, `fugates-acm-manual-retry-qas` —
mais a `fugates-mm-qas.service`, duplicata que nunca pôde funcionar.

**O banco `fugates_qas` e os papéis ficaram.** Desativar serviço é reversível; derrubar banco
não é, e o ambiente continua recebendo as melhorias baratas que valem para os três.

Ao mexer nessas unidades por nome, **nunca** usar glob do tipo `fugates-*-qas*`: o QAS120 é o
único sem número, então o glob pega QAS110 e QAS130 também. Nomear uma a uma, como foi feito.

As rotas nginx do QAS120 seguem publicadas e agora respondem 502. Removê-las é
`instalar-rotas-qas.sh reverter AMB=QAS120`, e não foi feito.

### As rotas do QAS120, e por que o reverter não serve para tirá-las

O `instalar-rotas-qas.sh reverter` **não é um desfazer de rotas**: ele faz `cat` da cópia por cima
do arquivo **inteiro**, e leva embora tudo o que entrou depois dela. Medido em 30/11/2026, antes de
usá-lo: a cópia mais recente tinha 6 rotas curtas e o arquivo no ar tinha 9 — três por ambiente. As
três que faltavam eram as do **QAS110**. Ele apagaria as rotas do ambiente que acabara de subir,
mais as liberações de IP feitas desde a cópia — o próprio script cita o `10.200.2.19`, do servidor
de aplicação do SAP, que em 07/11 quase foi embora assim.

Para isso existe o `aposentar-rotas-qas.sh`. Ele acha os blocos de um ambiente por **três sinais em
união**, e não só pelo nome: sufixo do `location`, `access_log` com `-<suf>.log`, e `proxy_pass`
para a porta do receptor. O nome sozinho não basta, e isso foi medido: o QAS120 tinha uma rota
`/api/guardian/set26/callback/recebimento-qas` — sufixo `-qas`, sem número, sobrevivente de antes
de a convenção se firmar. Pelo nome parecia de ninguém; pelo log (`-qas120.log`) e pela porta
(`18087`) era dele. **Sete rotas, não seis.**

Ele conta chaves em vez de parar na primeira `}`, porque cada bloco tem um `limit_except` dentro;
leva as linhas de comentário imediatamente acima junto, para não sobrar comentário descrevendo
bloco que não existe; valida com `nginx -t` e devolve a cópia sozinho se o nginx recusar; e imprime
o retrato de antes e depois, que é a prova.

Executado em 30/11/2026: saíram as 7 do QAS120, ficaram 18 — as 6 base/DEV110, as 6 do QAS110 e as
6 do QAS130 —, e o relatório não registrou nada entrando. Cópia em
`/var/backups/fugates/nginx/fugates-hml-http.conf.antes-aposentar-QAS120-20261130T220339Z`.

### As 13 linhas presas do QAS130, e as quatro ferramentas que resolveram

Corrigido o grant, sobraram no QAS130 treze linhas em `INDETERMINADO` com a mensagem da reserva.
O risco de apagá-las era assimétrico: apagar devolve o pedido ao ciclo, e se o POST original tinha
criado protocolo, o segundo ciclo cria um **segundo** protocolo no Guardian — irreversível daqui.

No QAS110 apagar foi seguro porque o operador **verificou** que o Guardian estava vazio para
aqueles dois pedidos. Aquela verificação não era formalidade: era o que separava os dois casos.

**1. `triar-presos-mm-qas.sh`** — pergunta ao Guardian se emissor e material existem, pelos mesmos
endpoints do `MmMasterdataGate`. Quando falta cadastro, o Guardian recusa o pré-cadastro (medido:
pedido 4500001674, material 1000080 ausente, HTTP 400, nada criado), logo a linha é seguramente
liberável. `401`, `403` ou qualquer não-200 vira `NAO_DECIDO` — consulta falha não é ausência.

Resultado no QAS130: **zero liberáveis.** Todas as treze com emissor e material confirmados. A
previsão contrária estava errada, e apagá-las teria arriscado treze protocolos duplicados.

**2. `varrer-protocolos-guardian.sh`** — o Guardian lê protocolo por **id**
(`GET /api/v1/Guardian/ProtocoloPreCadastro/{id}`), não por referência, e o id é o que falta. A
varredura percorre a faixa de ids e monta o índice reverso. Duas lições ficaram no código:

- **o `numeroReferencia` não identifica uma linha.** É `OC` + pedido: não tem ambiente nem item.
  Sem o campo adicional **1006** o protocolo de um ambiente seria atribuído ao outro — QAS120 e
  QAS130 tinham ambos o pedido 4500000050 preso. Sem o campo **1009** o protocolo 145 foi
  devolvido para o item 10 *e* para o item 20 do pedido 4500000013, na primeira corrida real.
- **o 1009 ausente é um terceiro estado.** Exigir o item sem tratar isso trocaria a ambiguidade
  por um falso negativo — "nenhuma tem protocolo" tem cara de resposta e autorizaria os reenvios.

Resultado: **11 com protocolo identificado, 2 comprovadamente sem** — com as três condições de
conclusividade satisfeitas (nenhuma leitura falhou, nenhuma linha ambígua, maior id abaixo do teto).

**3. `conciliar-preso-mm-qas.sh`** — uma linha por execução. Quatro conferências antes de escrever:
referência, ambiente (1006), item (1009) e **`estadoProtocolo = 843`**. Esse último número não é
invenção: é o critério que o `AcmGuardianReconciliation` já usa para aceitar uma conciliação do
ACM. Na primeira conferência real o campo apareceu impresso e **sem guarda** — imprimir um valor
externo sem conferi-lo é pior que omiti-lo, porque sugere que foi verificado.

Sobre o que o registro afirma: o `CHECK` da M1 exige `http_status` 2xx para `CRIADO`, e nenhuma
resposta HTTP foi observada — ela se perdeu com o 42501. O `200` é **inferência** (protocolo não
nasce de erro), e a `mensagem_segura` diz isso em cada linha. A alternativa, deixar como estava,
manteria no banco a afirmação **falsa** de que o resultado não existe.

**4. A liberação das duas** ficou com a varredura, não com a triagem: a triagem classifica por
cadastro, e aquelas duas tinham cadastro completo — ela as mandaria para conferência manual. Quem
provou a ausência foi a varredura. O ponteiro errado estava no meu próprio script e foi corrigido.

### O buraco de desenho que isso expôs

**O MM não tem caminho de conciliação no produto.** O único escritor de desfecho é o `FecharAsync`
do motor, que depende de uma resposta HTTP que, nesses casos, não existe mais. O ACM ganhou o seu
(`AcmGuardianReconciliation`); o MM não. Enquanto não houver, toda perda de desfecho no MM exige
intervenção manual como esta — e é esse o problema, não as treze linhas.

## 01/12/2026 — a conciliação do MM, e por que o comando dele não existe nos QAS

A migração **009M1** foi aplicada nos quatro bancos. A ordem foi deliberada: `fugates_qas` primeiro,
porque o QAS120 está aposentado e com o banco parado — o único lugar onde um defeito na migração
não quebraria nada. Depois QAS130, QAS110 e DEV. Os quatro veredictos saíram iguais.

Duas coisas se provaram no caminho e não eram dedutíveis:

- o `CHECK` anônimo da 007M1 se chama **`protocolo_mm_pedido_compra_check1`** nos quatro bancos.
  Nome gerado pelo PostgreSQL — se a migração o procurasse pelo nome, falharia em todos. Ela o
  procura pela **definição**.
- a seleção do papel por `has_schema_privilege` discriminou corretamente o papel MM de cada banco
  entre os quatro que existem no cluster. Conceder ao papel errado é o mesmo que não conceder.

As 11 linhas que o QAS130 teve conciliadas à mão em 30/11 continuam válidas pelo primeiro ramo do
`CHECK` novo, e seguem distinguíveis das futuras: elas têm `http_status=200` **inferido** e
`conciliado_em` nulo; as próximas terão `conciliado_em` e `http_status` nulo.

### O caminho está no produto, e não está alcançável

Por decisão do operador, a conciliação ficou **junto do reenvio**: rota
`/api/v1/mm/manual-retry/{pedido}/{item}/guardian`, mesma política, `GET` confere e `POST` grava.
A prévia e a gravação correm **um caminho só** — prévia que aprova o que a gravação recusa é pior
que não ter prévia, porque o operador decide com base nela.

### POR QUE O COMANDO MM NUNCA EXISTIU NOS QAS, e não era o que eu disse

Em 30/11 eu atribuí o "Comando MM não configurado" da tela ao `RetryCommandsEnabled` falso. Era
**uma** das razões. A outra, anterior e decisiva:

```
FUGATES_MM_RETRY_POLICY_FILE  →  ausente na unidade de comando dos QAS
```

E é o **primeiro** teste do `MmRetryCommandComposition.Configure`: sem ela, retorna `false` antes
de olhar a política. Nenhum script de deploy e nenhum documento mencionavam essa variável.

O DEV110 a tem, e ali o caminho **já rodou** — há 2 linhas em `protocolo_mm_reenvio_comando`. Ele
funciona por um motivo que não se replica:

| | DEV110 | QAS110 |
|---|---|---|
| usuário da unidade de comando | `michael` | `fugates-http` |
| `FUGATES_MM_RETRY_POLICY_FILE` | `/home/michael/.fugates-mm/config/retry-policy.json` | ausente |
| `/home/michael` | `750 michael` → atravessa | **`fugates-http` não atravessa** |

O `MmRetryPolicyFile.ReadPolicy` aceita **só dois** caminhos, e nenhum serve ao comando de um QAS:

1. `PolicyPathFor(ambiente)`, em `/home/michael/...` — inalcançável pelo `fugates-http`, barrado
   pelo diretório pai `750`, não pelo modo do arquivo (que é `400 fugates-http`);
2. `RuntimeDirectoryFor(ambiente)+"/mm-retry-policy"` — a credencial do **motor** MM. O
   `ApprovedRuntimeScope` compara o `CREDENTIALS_DIRECTORY` do processo, e o do comando é outro:
   recusaria com `MM_RETRY_RUNTIME_SCOPE_REJECTED`.

Ou seja: o `MmRetryPolicyFile` previu o motor e previu a unidade do DEV feita à mão. **Não previu o
serviço de comandos de um ambiente QAS.** Não é configuração faltando — é escopo que não existe.

Para ligar, quando houver decisão: um terceiro escopo aceito, nomeado por ambiente, exigindo que o
`CREDENTIALS_DIRECTORY` seja exatamente o da unidade de comando daquele ambiente; `LoadCredential`
do mesmo arquivo na unidade (o systemd lê como root e materializa `400` para o usuário dela); o
`Environment` apontando para a credencial; os atestados do operador; e republicar. **Não foi feito**,
por decisão de 01/12/2026 — e ligar isso habilita o botão de **reenvio** junto, que no QAS130
encontraria 11 linhas com protocolo já existente.

Enquanto isso, conciliar segue possível pelo `conciliar-preso-mm-qas.sh`, que faz as mesmas quatro
conferências por fora. O endpoint acrescenta tela e auditoria, não capacidade.

### O fim do dia: zero status inferido no banco

**QAS110 fechado.** Cadastrado o material `1000080`, a linha `RECUSADO /
MM_PRECHECK_MATERIAL_MISSING` do pedido 4500001638 foi liberada e o ciclo criou o protocolo **201**,
com `http_status` **observado**. Com o 4500001674 (protocolo 199), o ambiente tem duas linhas
`CRIADO`, as duas medidas, e **nenhuma presa**.

Apagar aquela linha era seguro por evidência, não por fé: `MM_PRECHECK_MATERIAL_MISSING` com
`http_status` nulo significa que o portão barrou **antes** do POST, logo nada foi criado no
Guardian — a mesma assinatura do 4500001674 no dia anterior, que depois do cadastro criou protocolo
sem duplicar nada.

**E as 11 linhas conciliadas do QAS130 deixaram de carregar um `200` inventado.** Elas foram
gravadas em 30/11 com `http_status=200` **inferido**, porque o `CHECK` de então exigia um 2xx para
marcar `CRIADO` e não havia resposta observada. Era o melhor possível naquele esquema; a alternativa
era deixar 11 linhas afirmando que o resultado não existia.

Com a `009M1` existe a forma correta, e as 11 foram migradas para ela: `http_status` **nulo** e
`conciliado_em` preenchida. O `UPDATE` exigiu as cinco condições da assinatura — `CRIADO`,
`http_status=200`, com protocolo, sem `conciliado_em`, e a mensagem que só as conciliações à mão
têm —, então a linha que o motor criou (protocolo 200, mensagem "Protocolo Guardian confirmado")
não foi tocada. Alvo esperado 11, afetadas 11.

O resultado no QAS130: `CRIADO=12`, `conciliadas=11`, `com_2xx_observado=1`. A seção 7 da validação
veio vazia.

**Por que isso importa mais do que parece.** Antes da troca, a diferença entre "o motor mediu" e
"eu li e gravei" existia apenas na `mensagem_segura` — texto. Qualquer consulta por `http_status`
trataria as 11 como se tivessem resposta medida, e é exatamente essa forma de erro, o dado que
afirma mais do que se sabe, que custou os dois dias.

Sobram cinco linhas `INDETERMINADO` no `fugates_qas`, do QAS120 aposentado. Com as unidades
desligadas nada as processa. Se aquele ambiente voltar, o `triar-presos-mm-qas.sh`, o
`varrer-protocolos-guardian.sh` e o `conciliar-preso-mm-qas.sh` resolvem as cinco pelo mesmo
caminho que resolveu as treze.

## 01/12/2026 — tela de usuários, e o QAS110 inteiro numa release só

A tela de cadastro de usuários (Segurança → Usuários) precisa de um recurso novo na API
privada de leitura, `usuarios`, que é GET e cabe na postura somente-leitura. Para ele
existir no ar, o QAS110 foi para a release `QAS110_20261201_172811Z`.

**O alcance foi maior do que "publicar a API de leitura", e isso é do desenho.** A unidade
de leitura deriva a release do receptor — de propósito, para os dois nunca rodarem
binários diferentes —, então trocar a leitura obriga a trocar o receptor, e o instalador
que faz isso governa também o motor. Três serviços, não um.

Os pacotes foram montados à mão, porque não há script que os gere:

```
fugates-callback.tgz  495bbc90…  2.209.273 bytes  30 arquivos
fugates-motor.tgz     cf61ea53…  2.004.615 bytes  25 arquivos
```

As duas listas foram comparadas com as dos pacotes anteriores antes do envio, e a
comparação pegou duas coisas que a leitura do código não pegaria: o build trazia um
`appsettings.Development.json` que o pacote do callback nunca teve (removido), e o pacote
do **motor** sempre teve esse arquivo (reposto). A inconsistência entre os dois é do
empacotamento anterior; num envio de risco, "corrigi-la" seria variável solta.

O motor foi reconstruído junto, e não só o callback: deixá-lo no pacote anterior poria os
dois serviços do QAS110 em binários de árvores diferentes.

**Antes de enviar, uma conferência que quase barrou tudo.** O pacote carrega código não
commitado da frente de transportadoras e emissores, que lança exceção na partida se
`FUGATES_CARRIER_SNAPSHOT_DIRECTORY` ou `FUGATES_EMITTER_SNAPSHOT_DIRECTORY` estiverem
definidas fora do QAS130. Nenhuma das seis unidades do QAS110 as tem — conferido antes do
envio, e era o que decidia se a API subiria.

Prova colhida em cada um dos três passos, no `/proc` do `MainPID` e não no texto da unidade:

```
fugates-callback-qas110     QAS110_20261201_172811Z
fugates-sd-protocolo-qas110 QAS110_20261201_172811Z
fugates-leitura-qas110      QAS110_20261201_172811Z   (estava em 20261127_114810Z)
GET /dev/read/usuarios      http 200   "total":4
```

O `instalar-leitura-qas.sh` avisou, antes de aplicar, que a leitura estava atrasada em
relação ao receptor e que até mover "serve dados por um binário diferente do que recebe os
do Guardian". Esse aviso entrou hoje de manhã, junto com a guarda de release — e é a
mesma guarda que, nas três aplicações, impediu qualquer declaração de sucesso sem prova.

Os `.env`, o `pg.pass` e a `leitura.key` foram preservados; o DEV110 não foi tocado.

**O que a tela ainda não faz:** gravar. O desktop lê pela API privada, que é somente
leitura; cadastrar exige o caminho de comando, com papel próprio e autorização unitária.
E há uma decisão pendente antes da primeira gravação: a senha é texto puro na coluna
`senha_texto`, e uma tela de cadastro é o momento em que senhas passam a ser escritas em
volume.
