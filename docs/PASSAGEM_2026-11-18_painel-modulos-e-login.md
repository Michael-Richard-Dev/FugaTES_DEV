# FugaTES — passagem de bastão (17–18/11/2026)

Documento para o agente que assumir este trabalho. Cobre **só** o que foi feito nesta frente:
reorganização da navegação do painel inicial, a tabela de usuários e a tela de login.
Tudo está **sem commit** na árvore de trabalho, por instrução expressa do usuário.

> **Aviso de contexto, leia antes de tocar em qualquer coisa:** a árvore de trabalho mistura
> estas alterações com trabalho **não commitado do Codex** (catálogo de transportadoras,
> reconciliação Guardian, manual retry, scripts de deploy MM/callback). A seção
> "Inventário de arquivos" separa um do outro. Não commite `git add -A`.

---

## 1. Topologia do projeto (o que torna este repo diferente)

- **Uma árvore de código**: `C:\Visual Studio 2026\Projetos\Fuga\FugaTES\FugaTES`.
- **Três instalações** que saem do MESMO build, diferindo só por arquivos de configuração:
  `C:\FugaTES_DEV110`, `C:\FugaTES_QAS120`, `C:\FugaTES_QAS130`.
- Portanto **publicar já é replicar**. Não existe porte de arquivo entre árvores (o FugaPET,
  projeto irmão, funciona de outro jeito — não confunda).
- **Nunca sobrescrever** estes arquivos nas instalações; eles são por ambiente e o publish
  não os gera: `FugaTES.carrier.json`, `.mm.json`, `.mm-guardian.json`, `.mm-host.json`,
  `.retry-command.json`, `.runtime.json`, `.sd.json`, `.sd-guardian.json`, `.unified.json`.
  Procedimento usado: hash dos nove antes e depois da cópia, e conferência de que bateram.
  Os que o publish gera (`AcmMonitor.R165M.json`, `appsettings*.json`) foram comparados antes
  de copiar e eram idênticos nos três.
- O desktop **nunca escreve no banco**: lê por uma API privada somente leitura, por túnel SSH,
  com chave por ambiente (`FugaTES.unified.json` → RemoteReadPort 18762/18764/18765).

### Bancos (VM 192.168.17.40, PostgreSQL 18, porta 5433, schema `fugates`)

| ambiente | banco | papel de leitura | mandante SAP |
|---|---|---|---|
| DEV110 | `fugates_dev` | `fugates_dev_read_app` | — |
| QAS120 | `fugates_qas` | `fugates_qas_read_app` | 120 |
| QAS130 | `fugates_qas130` | `fugates_qas130_read_app` | 130 |

O papel é sempre `current_database() || '_read_app'`, o que permite um script único para os três.

---

## 2. O que foi feito

### 2.1 Navegação do painel inicial

Antes, o painel tinha botões Integrações e Monitoramento, e a tela de Integrações concentrava
nove entradas. Agora:

```
Painel Inicial
├── Cadastro   → FrmCadastros (mesma tela de antes)
├── Módulo     → FrmModulos
│                ├── ACM → FrmModuloAcm → Contrato | Protocolo | Pesagem
│                ├── MM  → Pedidos de Compra (direto)
│                └── SD  → FrmModuloSd → Ordem de Venda | Pesagem
└── Sair
```

- Botões **Integrações** e **Monitoramento** foram removidos do painel, junto com a abertura
  automática do monitor no `OnShown`.
- O painel agora abre **maximizado** (`WindowState` no Designer e reafirmado em
  `ConfigureUnifiedHome`, porque o modo unificado reconfigura a janela).
- Posições dos botões: 74 / 114 / 154 / 194, com Sair em 505.

As telas de destino **são as mesmas** que estavam dentro de Integrações — foram religadas, não
reescritas. `FrmIntegracoes` perdeu as cinco entradas correspondentes (contratos, contratosJson,
protocolosPreCadastro, toledoRecebimentos, pedidosCompraMm) e teve `RowCount` de 9 para 4.

Dois pontos de projeto que valem ser preservados:

- `FrmCadastros.CriarMenu(lifecycle, demo, carriersRead, somenteLeitura)` foi extraído para que
  o painel e Integrações compartilhem **uma** construção, em vez de duplicar o código.
- `FrmIntegracoes.CriarTelaContratosLocal(demo)` idem, preservando as variantes de demo
  R57/R55/R53 e o blocker. Se você mexer nisso, teste o modo demo — ele tem caminhos próprios.
- No SD, a Pesagem é assíncrona (`Sd.DevolutivasSdComposition.CriarAsync`); o botão fica
  desabilitado durante a carga, e os dois botões SD ficam desabilitados em modo demo.

`UnifiedDesktopVisualCheck` dependia de clicar o botão `protocolosPreCadastro` dentro do menu.
Como o botão saiu dali, a verificação agora chama `session.CreateProtocols()` direto.

### 2.2 Tabela de usuários (incremento 008)

`fugates.usuario`, com quatro logins: `admin`, `k.queiroz`, `a.vicenzi`, `f.chiot`.
**Aplicada e validada nos três bancos.**

Arquivos em `docs/Incrementos/008/` (trio MIGRATION / ROLLBACK / VALIDATION):

- `MIGRATION_008A1_USUARIO_LOGIN.sql` — cria a tabela e insere os quatro (`on conflict do nothing`).
- `MIGRATION_008A2_USUARIO_LOGIN_GRANTS.sql` — concede leitura ao papel do próprio banco.
  Existe porque objeto criado por `postgres` nasce sem privilégio para os papéis de aplicação:
  o `read_app` respondia "permission denied". **Toda tabela nova precisa deste passo.**
- `deploy/usuarios-login/aplicar-008A1.sh` — roteiro de aplicação.

> **Dívida consciente, decisão explícita do usuário:** a senha está em **texto puro**, na coluna
> `senha_texto`, todas `123456`, para trocar depois. Somada ao GRANT de leitura, isso significa
> que **quem lê pela API privada lê as senhas**. Quando a coluna virar hash, a verificação muda
> num único lugar (ver 2.3) — a tela não sabe como a senha é guardada.

#### Como aplicar DDL nesta VM (duas armadilhas que custaram tentativas)

1. `scp` do SQL para `/tmp/`, com a chave
   `C:\ProgramData\FugaTES\agentic\ssh\fugates-agentic-nt-ti-256` (usuário `michael`).
2. Converter CRLF (`sed -i 's/\r$//'`) e dar permissão de leitura — o `postgres` precisa ler.
3. `sudo -u postgres psql -h /var/run/postgresql -p 5433 -d <banco> -f <script>`.

- **`-h 127.0.0.1` falha** como postgres ("fe_sendauth: no password supplied"). Use o **socket**.
- O usuário `michael` é recusado pelo pg_hba no socket; para ler use TCP com
  `PGPASSFILE=/home/michael/.fugates-dev-read/pgpass -U fugates_dev_read_app`.
- `sudo -u postgres` é **bloqueado pela proteção do ambiente do agente**: prepare o script e
  entregue o comando pronto para o usuário rodar no terminal dele.

### 2.3 Tela de login

Três arquivos novos, nenhum deles ligado ao fluxo de partida (ver "Pendências"):

- **`src/FugaTES.WinForms/FrmLogin.cs`** — `public sealed class FrmLogin : Form`,
  construtor `FrmLogin(IAutenticadorUsuario? autenticador = null)`, propriedade
  `UsuarioAutenticado`. Largura do cartão **derivada do texto medido**
  (`LarguraDoTextoMaisLargo`), não cravada em pixels.
- **`src/FugaTES.WinForms/Autenticacao/AutenticacaoUsuario.cs`** — `ResultadoLogin` (record),
  `IAutenticadorUsuario`, `AutenticadorUsuarioPostgreSql`. Duas decisões a preservar:
  usuário inexistente e senha errada devolvem a **mesma** mensagem (distinguir entrega quais
  logins existem a quem tenta adivinhar); falha de infraestrutura devolve mensagem **distinta**,
  senão quem opera fica tentando de novo sem chance de acertar.
- **`src/FugaTES.WinForms/IdentidadeVisualFugaTes.cs`** — cores e fundo da marca.
  Verde `#869A5F`, VerdeEscuro `#3F4B2B`, Âmbar `#E8A33C`, ÂmbarProfundo `#B47B2A`,
  Carvão `#3C3C3B`. `PintarFundo` desenha 64 anéis retangulares concêntricos (efeito bisado),
  com o âmbar entrando só nos 38% finais — um gradiente de uma cor só ficava chapado.

O logotipo está em `src/FugaTES.WinForms/Recursos/fuga-energias-renovaveis.png` (900×318), e o
`.csproj` ganhou `<None Update="Recursos\**\*" CopyToOutputDirectory/CopyToPublishDirectory>`.
O original veio em **webp**, que `.NET`/GDI+ não decodifica e para o qual esta máquina não tem
codec WIC; a conversão foi feita por canvas num navegador. Se precisar trocar o logo, peça o
arquivo em **PNG** em vez de tentar converter.

`CarregarLogo()` devolve `null` quando o arquivo não existe, e a tela desenha uma marca
aproximada no lugar (`DesenharMarcaAproximada`). Isso é proposital: uma tela de login sem marca
é feia, uma que não abre por falta de imagem é um chamado. Com o PNG distribuído, essa função
deixou de ser usada e pode ser removida quando alguém tiver certeza de que o arquivo sempre vai.

`Program.cs` ganhou a flag `--login-preview`, que abre **só** a tela, sem autenticador e sem
painel, para conferência visual.

### 2.4 Publicação

Build Release publicado nas três instalações. Conferido: DLL e logo com hash idêntico ao build
nos três, e as nove configs por ambiente intactas (hash antes/depois). Fumaça feita abrindo o
DEV110 instalado com `--login-preview`.

---

## 3. Inventário de arquivos

### Desta frente — modificados

```
src/FugaTES.WinForms/PainelInicialForm.cs
src/FugaTES.WinForms/PainelInicialForm.Designer.cs
src/FugaTES.WinForms/FrmIntegracoes.cs
src/FugaTES.WinForms/FrmIntegracoes.Designer.cs
src/FugaTES.WinForms/FrmCadastros.cs
src/FugaTES.WinForms/UnifiedDesktopVisualCheck.cs
src/FugaTES.WinForms/Program.cs
src/FugaTES.WinForms/FugaTES.WinForms.csproj
```

### Desta frente — novos

```
src/FugaTES.WinForms/FrmModulos.cs            + .Designer.cs
src/FugaTES.WinForms/FrmModuloAcm.cs          + .Designer.cs
src/FugaTES.WinForms/FrmModuloSd.cs           + .Designer.cs
src/FugaTES.WinForms/FrmLogin.cs
src/FugaTES.WinForms/IdentidadeVisualFugaTes.cs
src/FugaTES.WinForms/Autenticacao/
src/FugaTES.WinForms/Recursos/
docs/Incrementos/008/
deploy/usuarios-login/
```

### NÃO é desta frente (trabalho não commitado do Codex)

Catálogo de transportadoras, reconciliação Guardian, manual retry, Toledo, e os deploys
`mm-dev`, `mm-linux`, `callback`, `qas-dev`. Em especial, estes dois modificados **não são meus**,
apesar de estarem em arquivos de nome parecido:

```
src/FugaTES.WinForms/UnifiedDesktopStartup.cs      (CarrierCatalogReadClientFactory)
src/FugaTES.WinForms/Monitor/UnifiedDesktopSession.cs (GetCarrierCatalogReader)
```

Também dele: `src/FugaTES.Aplicacao/Transportadoras/**`, `src/FugaTES.Infraestrutura/**`,
`src/FugaTES.Callback.Http/**`, `src/FugaTES.Persistencia/**`,
`src/FugaTES.Integracao.Guardian/**`, `.artifacts/codex-*`, e os testes
`CarrierCatalog*`, `AcmGuardian*`, `Toledo*`.

Branch no momento da passagem: `codex/unified-dev110-20261027`, HEAD `523e686`.

---

## 4. Pendências e riscos

1. **O login não está no caminho de entrada.** `FrmLogin` só abre por `--login-preview`.
   Para ligá-lo antes do painel falta um caminho de consulta aos usuários no modo unificado:
   hoje o desktop só lê pela API privada somente leitura, que **não expõe** `fugates.usuario`,
   e a estação de desenvolvimento não tem credencial de banco. Decida entre (a) expor o usuário
   na API de leitura, (b) dar ao desktop uma conexão de leitura direta, ou (c) manter o login
   local. Não escolha por mim — isso muda a postura de segurança do produto.
2. **Senha em texto puro** com GRANT de leitura (ver 2.2). Some junto com a coluna `senha_texto`.
3. **Nada commitado.** E, importante: as ~13 publicações feitas nesta frente **levaram junto o
   trabalho não commitado do Codex** para as três instalações, porque sai tudo do mesmo build.
   Ele precisa saber disso antes de concluir qualquer coisa a partir do que está instalado.
4. **Pasta a remover**: `C:\FugaTES_DEV110_BOTOES`, criada por engano numa publicação de teste.
   A remoção foi bloqueada pela proteção do ambiente; o usuário remove.
5. `DesenharMarcaAproximada` virou código morto assim que o PNG passou a ser distribuído.

---

## 5. Convenções que este código segue

- Comentários em português, **sem acento**, explicando o *porquê* e não o *o quê*.
  Onde há decisão não óbvia (fail-closed, mensagem igual para dois casos, ordem de construção),
  o motivo está escrito no código. Mantenha isso: foi pedido explicitamente.
- Nomes de tipos, métodos e campos em português.
- Arquivos do repositório estão em **CRLF**. Ao editar por ferramenta POSIX, cuidado com o
  `git status` falseado por conversão de fim de linha.

---

## Atualização — 18/11/2026

**Pendência 1 resolvida.** O login entra pelo banco de cada ambiente, via API privada de leitura
(incremento 008-A4). Decisão, desenho e passos de deploy em
`docs/Incrementos/008/LOGIN_PELA_API_PRIVADA.md`.

**Testes que a reorganização do painel havia quebrado, e a passagem não registrava.** Eram sete, em
duas suítes, todos cobrando botões do `FrmIntegracoes` que a frente removeu. Foram religados ao menu
novo, preservando a garantia de cada um em vez de o apagar:

| Era | Virou |
|---|---|
| `ToledoReceiptsFormTests.Integrations_contains_a_read_only_Toledo_receipts_entry...` | `Acm_module_offers_the_receipts_entry_next_to_contract_and_protocol` |
| `ToledoReceiptsFormTests.Menu_is_enabled_only_when_the_existing_reader_is_injected` | `Receipts_entry_has_a_destination_only_when_the_unified_reader_exists` |
| `ConsolidatedProtocolTests.Integrations_keeps_contract_json_and_adds_protocol_menu` | `Acm_module_keeps_contract_and_protocol_side_by_side` |
| `ConsolidatedProtocolTests.Protocol_menu_requires_the_injected_unified_reader` | `Protocol_entry_has_a_destination_only_when_the_unified_reader_exists` |
| — | `Contract_entry_opens_the_contracts_screen_in_unified_mode` (novo) |
| `ContratoJsonSapDocumentoTests.EntradaDaTelaDeContratosAcompanhaOModoUnificado` | `ModuloAcmTemUmaUnicaEntradaParaATelaDeContratos` |
| `CarrierSyncWinFormsTests.Forms_construct_with_navigation...` | perdeu só a asserção do botão "Contratos ACM" |

O que mudou de forma, e por quê: "entrada desabilitada" virou "entrada sem destino" (`null` do
delegate do painel), porque é assim que o menu novo expressa a mesma coisa. Onde isso é privado
(`PainelInicialForm.AbrirEntradaAcm`), os testes chegam por reflexão — o delegate deve continuar
privado, e o helper `PainelModuloAcm` explica isso no lugar.

Não há clique nos testes de menu: sem destino o `FrmModuloAcm` abre `MessageBox`, e com destino abre
modal; as duas coisas travariam um teste sem laço de mensagens.

**Duas falhas continuam de pé, de propósito**, porque as duas autorizam trabalho que não é desta
frente:

- `Inc005MotorIntegracaoOfflineTests.SegurancaInc005_...` fixa o SHA256 de
  `src/FugaTES.HostIntegracao/Program.cs`, alterado pelo Codex. Atualizar o hash é abençoar a
  mudança dele num portão que existe justamente para obrigar alguém a olhar.
- `SapBusinessPartnerReadOnlyTests.Seguranca_CodigoProdutivo_...` acusa `HttpMethod.Post` em
  `src/FugaTES.Integracao.SAP/Http/DocumentoToledoSapGateway.cs`, também do Codex. "Corrigir" seria
  incluir o arquivo na lista de escrita SAP autorizada — decisão de capacidade, não de teste.

Estado depois disso: `FugaTES.Testes` 2134 aprovados / 2 falhas (as duas acima);
`FugaTES.WinForms.Monitor.R165M.Tests` 393 aprovados / 0 falhas.
