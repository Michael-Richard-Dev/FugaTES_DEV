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
