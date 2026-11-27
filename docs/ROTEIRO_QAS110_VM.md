# Roteiro do QAS110 na VM — ordem de execução

Companheiro do [AMBIENTE_QAS110.md](AMBIENTE_QAS110.md), que explica o **porquê** de cada valor.
Aqui está só a sequência, com o que cada passo espera de você.

Tudo o que é `conferir`, `ensaio` e `validar` **não altera nada**. Rode o `conferir` de cada script
antes do `aplicar` correspondente; se a saída não falar do QAS110, pare.

---

## Os binários precisam conhecer o QAS110 — e os da VM já conhecem

Esta é a parte que não aparece em nenhum `conferir`, e é a que travaria o roteiro se fosse
esquecida. O QAS110 existe nas **tabelas do código** — `AmbientesSap`, `AmbientesBanco`,
`IngressosPrivadosReceptor` e as outras —, então um serviço dele subindo com binário antigo recusa
toda requisição: para aquele binário este ambiente não existe.

**Feito em 26/11/2026**, com o conteúdo conferido dentro dos `.dll`:

| pacote | SHA256 | estado |
|---|---|---|
| `fugates-callback.tgz` | `32a4cb89…f50a4fa5` | reconstruído, 31 entradas, mesma lista do anterior |
| `fugates-motor.tgz` | `e189a325…4af6e344` | reconstruído, 26 entradas, mesma lista do anterior |

Os dois `SHA_CB`/`SHA_MT` do `instalar-servicos-qas.sh` foram atualizados junto, e o
`Enviar-Servicos.ps1` — que lê o esperado **do instalador**, não de uma cópia própria — aceita os
dois. Era essa a guarda que faltava em 06/11/2026, quando um pacote velho foi instalado duas vezes
dizendo sucesso. Os pacotes de 10/11 (`2431dd34…`, `03982bc2…`) ficaram guardados fora do
repositório.

**Conferência que vale a pena repetir se desconfiar de um pacote:** o marcador do ambiente é
literal de string, e literal de string em assembly .NET está em **UTF-16**. Procurar o texto em
ASCII dá "ausente" num binário que o tem — foi o que aconteceu na primeira tentativa aqui. Com a
busca certa, `fugates_qas110_acm_app` aparece no binário novo e não aparece no de 10/11, e
`fugates_qas130_acm_app` aparece nos dois (o controle que prova que a busca funciona).

### O desktop

Também recompilado e conferido: os três marcadores novos do QAS110 estão dentro do
`FugaTES.Aplicacao.dll`, e o conjunto de binários bate com o da pasta instalada — nenhuma
dependência nova, que é o que faria o `Publicar-Desktop.ps1` parar.

As três instalações atuais (`DEV110`, `QAS120`, `QAS130`) seguem com o desktop de antes: acusam
exatamente **3 marcadores ausentes**, os do QAS110, e nada mais. Elas só mudam se você publicar
nelas — veja a Fase 5, que faz o caminho de menor alcance.

**O que continua valendo:** qualquer publicação sai da árvore como ela está, e hoje ela tem a
frente do painel/login e o trabalho do Codex sem commit. Isso não é consequência do QAS110; é o
estado da árvore.

---

## Fase 1 — o banco (não depende de binário novo)

No Windows, na pasta `deploy/qas-dev`:

```powershell
.\Enviar-Banco.ps1
```

Na VM:

```bash
chmod +x ~/criar-banco-qas110.sh
sudo ~/criar-banco-qas110.sh conferir
sudo ~/criar-banco-qas110.sh ensaio
sudo ~/criar-banco-qas110.sh aplicar
```

O `aplicar` cria `fugates_qas110` a partir da **estrutura** do `fugates_qas130` (só lido), cria os
seis papéis `fugates_qas110_*` **sem senha** e revoga o `CONNECT` do `PUBLIC`. Ele termina
imprimindo a lista de `\password` — as senhas são suas, uma por papel, e sem elas nenhum papel
autentica:

```bash
sudo -u postgres psql -p 5433
```

Depois:

```bash
sudo ~/criar-banco-qas110.sh validar
```

O `validar` do QAS110 confere o cruzamento de credencial **nos dois sentidos contra três vizinhos**
(DEV110, QAS120, QAS130). Ele tem de terminar em `VALIDADO: 0 pendencia(s)`.

### Alinhar os privilégios à origem — o passo que faltava no procedimento

O `criar-banco-qas*.sh` concede privilégio com `GRANT <privs> ON ALL TABLES`, o que reproduz o
privilégio **geral** de cada papel e **achata toda exceção por tabela** que exista na origem.
Descoberto em 26/11/2026, depois de três ambientes criados assim: o QAS110 nasceu com **450**
concessões contra **383** da origem.

```bash
sudo -u postgres /tmp/008/alinhar-privilegios-qas110.sh conferir
sudo -u postgres /tmp/008/alinhar-privilegios-qas110.sh ensaio
sudo -u postgres /tmp/008/alinhar-privilegios-qas110.sh aplicar
```

A referência é a própria origem: ele lê as duas matrizes e revoga só a diferença. O que **falta**
em relação à origem é relatado e **não** concedido — conceder é outro ato. O papel `owner` fica
fora: privilégio de dono é intrínseco, ele se reconcede no próximo DDL.

**Feito no QAS110**: 43 revogações, em quatro tabelas — `fugates.usuario` (a de login) e as três de
cadastros (`carrier_initial_update_journal`, `carrier_single_create_journal`,
`emitter_catalog_journal`), fluxo que este ambiente não roda. Nada faltava. A matriz do QAS110 é
agora a do QAS130.

### A tabela de login (incremento 008)

A cópia é de estrutura, então `fugates.usuario` chega no QAS110 existindo e **vazia**. O
`fugates_qas110` já está na lista dos dois roteiros:

```bash
scp deploy/usuarios-login/aplicar-008A1.sh deploy/usuarios-login/aplicar-008A3.sh docs/Incrementos/008/*.sql michael@192.168.17.40:~/
```

Na VM — o `sed` é obrigatório, o postgres não lê arquivo com CRLF:

```bash
sed -i 's/\r$//' ~/*.sql ~/aplicar-008A*.sh && chmod +r ~/*.sql && chmod +x ~/aplicar-008A*.sh
sudo -u postgres ~/aplicar-008A1.sh
sudo -u postgres ~/aplicar-008A3.sh
```

---

## Fase 2 — as rotas do nginx (não depende de binário novo)

As rotas são tradução do nginx; elas podem entrar antes dos serviços. O instalador cria as **duas**
formas de cada uma — a curta na raiz e a longa canônica.

```bash
sudo ~/instalar-rotas-qas.sh conferir AMB=QAS110
sudo ~/instalar-rotas-qas.sh aplicar  AMB=QAS110
sudo ~/liberar-ip-qas.sh    conferir AMB=QAS110
```

O `liberar-ip-qas.sh` é o que põe os IPs do Guardian e do SAP na lista da porta **18089**. Sem ele
a rota existe e responde 404 para quem não está na lista — e 404, não 403, de propósito.

Para desfazer: `sudo ~/instalar-rotas-qas.sh reverter AMB=QAS110`.

---

## Fase 3 — os serviços (depende dos pacotes novos)

```powershell
.\Enviar-Servicos.ps1
```

Na VM, nesta ordem:

```bash
sudo ~/instalar-servicos-qas.sh conferir AMB=QAS110
sudo ~/instalar-servicos-qas.sh preparar AMB=QAS110
sudo nano /etc/fugates/qas110/callback.env
sudo nano /etc/fugates/qas110/motor.env
# o preparar imprime o comando de aplicar JA COM A MARCA; use aquele
```

Nos dois `.env` a cadeia de conexão e a senha são suas. **As rotas de callback vão na forma
LONGA** — é o que você combinou com o SAP e com o Guardian, e as guardas comparam byte a byte:

```
http://192.168.17.40/api/v1/integracoes/sap/contratos-qas110
http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110
http://192.168.17.40/api/guardian/set26/callback/venda-qas110
```

Depois, a API privada de leitura (porta 18768) e o serviço de comandos (18769):

```bash
sudo ~/instalar-leitura-qas.sh conferir AMB=QAS110
sudo ~/instalar-leitura-qas.sh aplicar  AMB=QAS110
sudo ~/instalar-comando-qas.sh conferir AMB=QAS110
# o aplicar do comando pede o SID do operador Windows: whoami /user no PowerShell
```

O serviço de comandos sobe com as aprovações em `[]` de propósito: o botão **Reenviar** passa a
receber resposta de verdade em vez de silêncio, e autorizar cada reenvio é outro ato.

---

## Fase 4 — motor ACM e motor MM (os dois exigem atestados seus)

```bash
sudo ~/instalar-release-acm-qas.sh conferir AMB=QAS110
sudo ~/instalar-release-acm-qas.sh aplicar  AMB=QAS110   # imprime a linha do REL_QAS
sudo ~/instalar-acm-qas.sh conferir AMB=QAS110
sudo ~/instalar-mm-qas.sh   conferir AMB=QAS110
```

O motor de ACM **não** vem no `instalar-servicos-qas.sh`: ele é a unidade
`fugates-acm-motor-qas110`, roda de outro caminho, e é por isso que tem instalador de release
próprio.

Os dois `aplicar` **recusam** sem os atestados deste ambiente, e isso é proposital — os do QAS120 e
do QAS130 não afirmam nada sobre o QAS110:

- **MM**: `ATIVACAO=` e `CORTE_WINDOWS=`, suas referências, no formato das outras
  (`OPERATOR_QAS120_MM_ATIVACAO_20261106` foi a do QAS120).
- **ACM**: o arquivo que o motor lê é `/etc/fugates/qas110/acm-motor.env`, e quem o monta é o
  `instalar-acm-qas.sh preparar` — a partir das **chaves** que o motor do DEV usa hoje, com os
  valores efetivos, deixando `PREENCHA_COM_O_VALOR_DO_QAS110` onde a decisão é sua. É nele que
  você edita.

  O `deploy/qas-dev/atestados-acm-qas110.env` é **inventário**, não entrada: nenhum script o lê
  (nem o do QAS130). Ele serve para saber de antemão quais valores serão pedidos e qual é a rota
  de callback deste ambiente, na forma longa.

### Os mapeamentos de parceiro do ACM

O QAS130 tem dez. São o par parceiro SAP ↔ emissor Guardian por centro, e **não** derivam do padrão
dos outros — o `FU000004` da lista do QAS130 já prova isso. Um por um:

```bash
sudo bash ~/mapear-parceiro-acm-qas.sh conferir AMB=QAS110 \
     PARCEIRO=<id do SAP> EMISSOR=<codigo no Guardian> CENTRO=3011 \
     EVIDENCIA=QAS110-ACM-2026-11-26
sudo bash ~/mapear-parceiro-acm-qas.sh instalar  AMB=QAS110 ...as mesmas...
```

O sintoma de mapeamento faltando: o contrato chega e é entendido, mas nada é criado no Guardian e a
projeção grava `R170_PARTNER_MAPPING_REQUIRED` em `R165U_PRE_SEND_BLOCKED`, com
`erro_reprocessavel=f`. Reenviar não resolve — o POST nem sai.

---

## Fase 5 — o desktop

**Nesta ordem**, que é a de menor alcance: criar a pasta do QAS110 a partir do QAS130 e publicar
**só dentro dela**. Assim `DEV110`, `QAS120` e `QAS130` não são tocados.

```powershell
cd deploy\desktop-dev
.\Criar-Desktop-QAS.ps1 conferir -Ambiente QAS110
.\Criar-Desktop-QAS.ps1 aplicar  -Ambiente QAS110
```

A cópia leva os binários do QAS130, que ainda não conhecem o QAS110 — então, em seguida, publique
dentro da pasta nova:

```powershell
.\Publicar-Desktop.ps1 -Conferir -Destino C:\FugaTES_QAS110
.\Publicar-Desktop.ps1 -Destino C:\FugaTES_QAS110
```

O `-Conferir` vai acusar os três marcadores do QAS110; a publicação os confere **dentro** dos
binários que ficaram na pasta e desfaz sozinha se algum faltar. Ela também guarda um
`C:\FugaTES_QAS110.bak-<data>` e não toca em nenhum `.json`.

Se e quando quiser alinhar as outras três instalações, é o mesmo comando com o `-Destino` de cada
uma — e aí sim cada uma delas recebe também a frente do painel/login e o trabalho do Codex.

Ele copia `C:\FugaTES_QAS130` para `C:\FugaTES_QAS110` e reescreve o que **tem** de diferir:
`carrier.json` (origem e client 110, e a rota de retorno longa), `sd.json` e `mm.json` (banco,
papel, alvo de credencial, porta local 15437) e `unified.json` (chave, frase e porta 18768). O
`retry-command.json` é **removido** na cópia, de propósito.

Ficam para você:

- a chave de leitura em `C:\Users\TI\AppData\Local\FugaTES\QAS110\READ_API_KEY` (a mesma que o
  `instalar-leitura-qas.sh` imprime na VM), com ACL só para você e o SYSTEM;
- as senhas no Gerenciador de Credenciais: `FugaTES/QAS110/PostgreSQL/SD` e `.../MM` — o script
  imprime os `cmdkey` no fim.

Conferência: abra `C:\FugaTES_QAS110\FugaTES.exe` e veja o título. Tem de dizer **QAS110**. Se
disser "ambiente não identificado", o `carrier.json` não foi lido (BOM, ou par SAP que não fecha) —
e nesse estado nenhuma tela fala com o SAP, o que é o comportamento certo.

---

## O que não existe até alguém fazer

Nenhum dos passos acima foi executado. Hoje, no QAS110: não há banco, papel, unidade systemd, rota
no nginx, pasta de desktop nem chave de leitura.

---

## Os pacotes antigos, e um pino que já estava divergente

Os de 10/11/2026 ficaram ao lado dos novos, com data no nome (fora do git, como todo `.tgz`):

```
deploy/qas-dev/publicacao/fugates-callback-20261110.tgz   2431dd34…
deploy/qas-dev/publicacao/fugates-motor-20261110.tgz      03982bc2…
```

Eles importam por causa de um achado de 26/11/2026: **`deploy/acm-dev/publicar-release-acm-dev.sh`,
que publica o release do motor de ACM do DEV110, fixa `SHA_PKG=03982bc2…`** — o pacote antigo.
Esse pino **não** foi mexido, de propósito: atualizá-lo é autorizar um binário novo no motor de ACM
do **DEV110**, e aí sim o trabalho não commitado entra naquele ambiente. É decisão sua, não ajuste.
Se precisar publicar o ACM do DEV110 como está hoje, use o arquivo com data no nome.

No mesmo achado, o `instalar-release-acm-qas.sh` tinha `SHA_MT=e067f95f…` enquanto o
`instalar-servicos-qas.sh` tinha `03982bc2…`. O próprio comentário daquele arquivo diz "se os dois
divergirem, um dos dois está velho" — e estavam: o primeiro recusaria o pacote enviado pelo
`Enviar-Servicos.ps1` dizendo "o pacote NAO e o que este script espera", a frase certa sobre o
arquivo errado. Os dois agora valem o pacote de 26/11.

---

## O que foi executado em 27/11/2026

Tudo abaixo está feito e conferido. Os números são os que os próprios scripts imprimiram.

**Banco** — `conferir`, `ensaio`, `aplicar`, as seis senhas com `\password`, `validar` fechando em
`VALIDADO: 0 pendencia(s)`. Depois `aplicar-008A1.sh` (os quatro logins, nos quatro bancos) e
`aplicar-008A3.sh`, que estava pendente também nos três ambientes antigos.

**Privilégios** — o gate `008-A4` tirou escrita em `fugates.usuario` de seis papéis do QAS110, e o
`alinhar-privilegios-qas110.sh` revogou outras 43 concessões, em quatro tabelas. `FALTA: 0` nas
duas direções: o alinhamento foi subtração pura.

**Rotas** — `instalar-rotas-qas.sh aplicar AMB=QAS110`: seis rotas, nenhuma do DEV mudou de
resposta, as `-qas110` saíram de 404 para 403 (403 a partir da própria VM é o esperado: 127.0.0.1
não é origem do Guardian; o controle de acesso roda antes do `proxy_pass`).

**IPs** — `192.168.254.118` e `10.200.2.19`, que o QAS120 e o QAS130 já tinham e o QAS110 não.
Firewall já os tinha; nginx e aplicação receberam agora.

**Serviços** — `instalar-servicos-qas.sh` (receptor 18089 + motor SD), `instalar-leitura-qas.sh`
(18768) e `instalar-comando-qas.sh` (18769, aprovações em `[]`). Em todos, o DEV110 ficou intocado,
conferido pelo próprio instalador.

**Desktop** — `Criar-Desktop-QAS.ps1 aplicar -Ambiente QAS110` (99 arquivos, perfis reescritos,
`retry-command.json` removido) e `Publicar-Desktop.ps1 -Destino C:\FugaTES_QAS110` (24 binários,
três marcadores do QAS110 de AUSENTE para OK, cópia em `C:\FugaTES_QAS110.bak-20261127_104040`).
Depois a chave de leitura, a credencial de comando e o `FugaTES.retry-command.json` deste ambiente.

### Duas armadilhas de terminal que custaram tempo

- **Vários `read -rs` colados juntos** não esperam o teclado: o primeiro consome a linha seguinte
  do que foi colado. O `pg.pass` ficou com seis linhas de lixo antes de alguém olhar. Comando com
  `read` vai **um por vez**.
- **`<placeholder>` em bloco de comando** abre redirecionamento no bash, e o erro não fala do
  placeholder. O repositório já avisava disso em outro script; a lição vale para o chat também.

### O tamanho das duas chaves é diferente, e está certo

A chave de **leitura** tem 64 bytes exatos — a API confere o tamanho, e por isso o instalador dela
faz `tr -d '\r\n'`. A credencial de **comando** tem 65, com a quebra de linha do `openssl`: os dois
consumidores a aparam (`.Trim()` no desktop, `.TrimEnd('\r','\n')` no servidor, que lê até 66
bytes). Não é descuido de um dos dois; são contratos diferentes.

---

## O ACM, e o que esperar quando o primeiro contrato chegar

Em 27/11/2026 o ACM do QAS110 ficou pronto para receber. A ordem foi: release próprio
(`instalar-release-acm-qas.sh`), `preparar` do motor com `ESCOPO=automatico R57=1` e a conta do
Guardian declarada, o `preencher-acm-qas110.sh` nos 42 marcadores, e o `aplicar` do motor — que
conferiu o par (banco, papel), o par SAP `(QAS110, client 110)`, **exatamente um recorte ativo** e o
release próprio antes de subir. O journal cicla com `DB_AVAILABLE` e `NO_WORK` a cada 5 segundos.

### O 404 que o SAP levou, e por quê

O SAP postou às 15:05 e às 15:11 e levou **404** — e o log mostrava o caminho **canônico**, sem o
sufixo, porque é o nginx que traduz `/contratos-qas110` antes de entregar na 18089. Isso provou de
saída que IP, firewall, nginx e tradução estavam certos: o que faltava era o receptor **publicar a
rota**.

Faltavam cinco chaves, por dois motivos diferentes:

| chave | o que havia | por quê |
|---|---|---|
| `SapContractInbound__SecurityMode` | `LoopbackOnly` | herdada do DEV110, que não publica a rota produtiva |
| `SapContractInbound__ProductiveEnabled` | `false` | idem |
| `SapInbound__PrivateIngress__Environment` | ausente | **não existe no DEV** — não há de onde herdar |
| `SapInbound__PrivateIngress__ListenerPort` | ausente | idem |
| `SapInbound__PrivateIngress__ApprovalReference` | ausente | idem |

As três últimas nunca foram escritas por instalador nenhum: no QAS120 e no QAS130 alguém as digitou
à mão, sem registro. O `ligar-ingresso-sap-qas.sh` resolve o ambiente que já existe, conferindo as
doze condições do portão e **sondando a rota** antes e depois — de dentro da VM o esperado é sair de
`404` para `403`, porque `127.0.0.1` não está na lista de permitidos. E o `instalar-servicos-qas.sh`
passou a escrever as cinco no `preparar`, com a referência de aprovação como marcador: **o quinto
ambiente não vai descobrir isso com um 404.**

### Quando o contrato vier

```bash
sudo ~/diagnosticar-contrato-qas.sh AMB=QAS110
```

Só lê. Responde, em seis passos, onde a requisição parou — nginx, receptor, banco, projeção, motor —
e no fim monta a linha do `mapear-parceiro-acm-qas.sh` já com `PARCEIRO` e `CENTRO` preenchidos.

O desfecho **esperado** no primeiro contrato é `R170_PARTNER_MAPPING_REQUIRED` na etapa
`R165U_PRE_SEND_BLOCKED`, com `erro_reprocessavel=f`. Isso não é falha: é o motor dizendo qual
parceiro falta aprovar, porque as 15 `EvidenceReference` dos mapeamentos herdados do DEV110 ficaram
`NOT_APPROVED` de propósito. Reenviar não resolve — o POST nem sai.

Uma diferença que vale conhecer antes: **o nginx e a aplicação têm listas de IP diferentes.** A do
nginx tem sete endereços; a da aplicação tem os dois que o `liberar-ip-qas.sh` escreveu. Se o SAP
sair de um dos outros cinco, ele passa pelo nginx e toma **403 JSON** da nossa guarda. O endereço de
origem real está em `/var/log/nginx/fugates-toledo-route-qas110.log`, e o primeiro passo do
diagnóstico o mostra.

### As rotas de contrato não registram acesso — e isso é esperado

Procurar os POSTs do SAP em `/var/log/nginx/fugates-toledo-route-qas110.log` não acha nada, e **não
é sinal de que não chegaram**. Os blocos de `/venda` e `/recebimento` têm `access_log` próprio; os
três de contrato não têm:

```
/api/v1/integracoes/sap/contratos          -> 127.0.0.1:8080        (outro serviço, não o QAS110)
/api/v1/integracoes/sap/contratos-qas110   -> 127.0.0.1:18089/api/v1/integracoes/sap/contratos
/contratos-sap-qas110                      -> 127.0.0.1:18089/api/v1/integracoes/sap/contratos
```

Conferido em 27/11/2026, depois de os POSTs do SAP (15:05 e 15:11) aparecerem no journal do receptor
e em nenhum log de acesso. Vale notar que a forma **canônica**, sem sufixo, vai para outro serviço —
então um SAP mal configurado não cai no QAS110 por engano.

**Decisão do operador: fica assim.** Acrescentar `access_log` aos blocos de contrato mostraria o
endereço de origem do SAP de antemão; sem ele, quem prova que a requisição chegou é o journal do
receptor (passo 2 do `diagnosticar-contrato-qas.sh`, que já avisa disso).

Consequência prática a conhecer: **o endereço de origem do SAP é desconhecido**, e a lista da
aplicação tem dois endereços contra os sete do nginx. Se ele sair de outro, o primeiro contrato
recebe `403 application/json` — a guarda do ingresso privado, não o nginx. Resolve-se com um
`liberar-ip-qas.sh` e uma segunda tentativa.
