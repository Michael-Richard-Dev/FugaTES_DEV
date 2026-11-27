# Incremento 008-A4 — o login entra pelo caminho de leitura do ambiente

Resolve a pendência 1 da passagem de 18/11/2026 (`docs/PASSAGEM_2026-11-18_painel-modulos-e-login.md`):
a tela de login existia mas não estava no caminho de entrada, por falta de uma forma de consultar
os usuários no modo unificado.

## A decisão

O login consulta `fugates.usuario` **no banco da VM, cada instalação no banco do seu ambiente**,
e chega lá do mesmo jeito que todo o resto do desktop: pela API privada somente leitura, pelo
túnel SSH, com a chave e a porta remota do ambiente (`FugaTES.unified.json` → `RemoteReadPort`
18762 / 18764 / 18765).

Das três opções que a passagem deixou abertas, esta é a (a). As outras duas foram recusadas:

- **conexão de banco no desktop** espalharia credencial de PostgreSQL por estação e quebraria a
  regra de que o desktop nunca fala com o banco;
- **login local em arquivo** deixaria usuários e senhas em cada uma das três instalações, sem
  controle central, e tornaria a tabela decorativa.

Consequências de ter escolhido (a):

- **o desktop continua sem credencial de banco.** Ele pergunta; quem consulta a tabela é o
  servidor, com a identidade de leitura do ambiente dele.
- **a senha gravada nunca sai do servidor.** O que atravessa a rede é `{ sucesso, código, nome }`.
  Isso importa hoje mais do que importaria depois: a senha está em texto puro (008-A1), e um
  endpoint que devolvesse a linha da tabela entregaria todas as senhas a quem tem a chave de
  leitura.
- **nenhum arquivo de configuração novo** nas três instalações, e nenhum segredo novo. O login
  herda a porta, a chave e a ACL que a leitura já valida.
- **é fechado por falta:** sem o caminho de leitura, ninguém entra. O desktop é um monitor somente
  leitura — sem esse caminho ele não teria nada para mostrar depois do login, e deixar entrar seria
  abrir uma janela vazia dizendo que a senha foi conferida quando não foi. A tela diz o código do
  problema (`READ_PROFILE_REQUIRED`, `SSH_BINDING_REQUIRED`) em vez de "usuário ou senha inválidos",
  para o operador não ir trocar a senha dele por causa de um túnel.

## O que foi escrito

| Arquivo | Papel |
|---|---|
| `src/FugaTES.Persistencia/Consultas/UnifiedDev/DevUnifiedLoginStore.cs` | **novo.** Confere login e senha em transação READ ONLY, com a guarda de identidade (par banco+papel) antes da consulta. Devolve só `VerificacaoLogin`. |
| `src/FugaTES.Callback.Http/DevUnifiedReadApi.cs` | `POST /dev/read/login`, atrás do mesmo middleware (loopback + chave de 64 hex + `no-store`). Responde com envelope `identity` + veredito. |
| `src/FugaTES.WinForms/Monitor/Physical/PhysicalMonitorClient.cs` | `VerificarLoginAsync`. `ReadUnifiedAsync` passou a aceitar corpo: sem corpo é o GET de sempre, com corpo vira POST. |
| `src/FugaTES.WinForms/Autenticacao/AutenticacaoUsuario.cs` | `AutenticadorUsuarioApiPrivada` e `AutenticadorIndisponivel`. **Saiu** o `AutenticadorUsuarioPostgreSql`. |
| `src/FugaTES.WinForms/Monitor/UnifiedDesktopSession.cs` | `CriarAutenticador()`, em cima do mesmo leitor das outras telas. |
| `src/FugaTES.WinForms/UnifiedDesktopStartup.cs` | O login abre antes do painel; "Sair" encerra. `--validate-ui` não passa pelo login. |
| `tests/FugaTES.Testes/LoginReadApiTests.cs` | **novo.** 13 testes. |
| `docs/Incrementos/008/MIGRATION_008A3_*` + `ROLLBACK` + `VALIDATION` | GRANT de leitura ao papel ACM (ver abaixo). |
| `deploy/usuarios-login/aplicar-008A3.sh` | Roteiro de aplicação nos três bancos. |

### Por que o POST

A senha digitada não pode ir em query string: a rota é o único pedaço do pedido que atravessa log
de proxy, histórico e mensagem de erro. O corpo não atravessa nada disso. Isso **não** afrouxa a
postura do banco — a verificação roda em transação READ ONLY, com a mesma guarda de identidade, e
não grava nem a tentativa. O que o POST muda é onde a credencial viaja, não o que o servidor pode
fazer. `GET /dev/read/login` continua 404.

### Por que a identidade vai na resposta

Pelo mesmo motivo das outras rotas: o cliente confere que quem autenticou foi o banco do ambiente
*dele*. Sem isso, um túnel apontado para outra porta remota autenticaria contra a tabela de outro
ambiente em silêncio — e o operador entraria no desktop certo com o usuário de outro lugar.

### Por que existe o gate 008-A3

O 008-A2 concedeu leitura de `fugates.usuario` ao papel `<banco>_read_app`. Mas a API só usa esse
papel quando `FUGATES_DEV_READ_ROLE` está definida no serviço (`DevUnifiedReadApi.RoleDeLeitura`):
sem ela, o padrão é o **papel ACM** do ambiente. Hoje o QAS define a variável no systemd
(`deploy/qas-dev/instalar-leitura-qas.sh`) e o DEV110 sobe a API à mão, sem definir.

Sem o 008-A3, o login funcionaria no QAS e, no DEV110, responderia
`UNIFIED_DEV_READ_PRIVILEGE_REQUIRED` — que é o que a API devolve para "permission denied"
(SQLSTATE 42501). O nome do papel ACM não é derivável do nome do banco (o do DEV110 é
`fugates_acm_hml_app`, de quando havia um ambiente só), então a lista está escrita no script, e
banco fora dela não concede nada.

## O que falta para o login funcionar de fato

Nesta ordem, e nada disso foi feito:

1. **Aplicar o 008-A3 nos três bancos.** `sudo -u postgres` é bloqueado pela proteção do ambiente
   do agente, então o comando vai pronto para o terminal do operador:
   `sudo -u postgres ./aplicar-008A3.sh` (ou `VALIDAR=1 ...` só para conferir).
2. **Republicar a API de leitura nos três ambientes**, porque o endpoint é do lado servidor. Até
   lá, `POST /dev/read/login` responde 404 e a tela diz que a consulta está indisponível.
3. **Republicar o desktop nas três instalações.**

Antes do passo 2, leia a pendência 3 da passagem: tudo sai do mesmo build, e o que está na árvore
de trabalho inclui trabalho não commitado do Codex. Republicar a API da VM leva junto as mudanças
de servidor dele.

## O que continua pendente

- **Senha em texto puro** (`senha_texto`, todas `123456`), por decisão explícita do usuário em
  17/11/2026, com leitura concedida agora a dois papéis por banco. Quando virar hash, muda uma
  linha: a comparação em `DevUnifiedLoginStore`. A tela, o cliente e a API não sabem como a senha
  é guardada.
- **Nenhum limite de tentativas.** Força bruta aqui exige já ter a chave de leitura e o túnel, mas
  a API não conta tentativas — e não poderia gravá-las sem sair do READ ONLY.
- **O painel não mostra quem entrou.** `FrmLogin.UsuarioAutenticado` tem o nome; ligá-lo ao painel
  mexe em `PainelInicialForm.Designer`, que está no meio do trabalho não commitado do Codex.
- **`DesenharMarcaAproximada`** continua sendo código morto (pendência 5 da passagem).
