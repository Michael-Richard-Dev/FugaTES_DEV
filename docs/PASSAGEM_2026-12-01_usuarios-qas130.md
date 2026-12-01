# QAS130: falta um recurso de leitura, e só você consegue gerar a release

Nota para quem cuida de transportadoras, emissores e Toledo. Escrita em 01/12/2026.
Nada seu foi alterado — nem no servidor, nem no repositório.

## O que eu precisava, e por que parei

O desktop ganhou uma tela de cadastro de usuários (Segurança → Usuários). Ela lê a lista
pelo recurso `usuarios` da API privada de leitura, que é GET e cabe na postura
somente-leitura daquela identidade.

Já está no ar em **DEV110** e **QAS110** — `GET /dev/read/usuarios` responde 200 com os
quatro usuários. No **QAS130** não, e eu não consigo colocar sem desfazer o seu trabalho.

## Por que não consigo

A unidade `fugates-leitura-qas130` tem cinco drop-ins, e o de nome maior vence a
unidade-base: `zzzzzzzzz-TOLEDO_PLACA_UF_..._R1`, apontando para
`QAS130_TOLEDO_PLACA_UF_READ_20261119_R1`. Rodar o `instalar-leitura-qas.sh aplicar` ali
não troca nada — foi o que aconteceu em 01/12, com mensagem de sucesso. Para a minha
release entrar, eu teria de criar um drop-in que vencesse os seus, ou remover os seus.

E há o motivo mais forte: **procurei em todas as branches deste repositório e não há
nenhum commit com esse trabalho Toledo.** A branch mais recente sua aqui é de 12/11; as
releases que o QAS130 executa são de 19/11 e saíram da sua árvore de staging. Então
apontar o QAS130 para a minha release não seria uma troca reversível por `git`: seria
tirar do ar um código que, neste repositório, não existe para ser reconstruído.

Por isso parei e estou pedindo.

## O que peço

Aplicar na sua árvore um patch de **47 linhas em 3 arquivos**, e gerar uma release do
QAS130 com ele. O patch está ao lado deste arquivo:

```
docs/PASSAGEM_2026-12-01_usuarios-qas130.patch
```

**O patch é uma CÓPIA; quem manda é o commit.** Ele sai de `ac654f4`, na branch
`claude/ambiente-qas110-20261127`, já no `origin`. Se os dois divergirem, o commit está
certo e o arquivo está velho — foi uma cópia de SHA divergindo do arquivo que fez uma
publicação instalar o pacote antigo duas vezes, dizendo sucesso, em 06/11/2026. Para não
depender do arquivo:

```
git fetch origin claude/ambiente-qas110-20261127
git cherry-pick -n ac654f4   # ou: git show ac654f4 -- <os tres arquivos> | git apply
```
São três mudanças, todas isoladas do que você mexe:

| arquivo | o que muda |
|---|---|
| `FugaTES.Aplicacao/Consultas/Seguranca/UsuarioSistema.cs` | novo: dois records (`UsuarioSistema`, `UsuariosSnapshot`) |
| `FugaTES.Persistencia/.../DevUnifiedReadStore.cs` | novo `case "usuarios"` e o método `UsuariosAsync` |
| `FugaTES.Callback.Http/DevUnifiedReadApi.cs` | **uma palavra** na lista branca de recursos |

Aplicando com `git apply` ou `git am`, nada que você tenha encosta nisso: o único ponto de
contato é a linha da lista branca, e lá eu acrescentei `or "usuarios"` entre `masterdata` e
`toledo`.

## Duas coisas sobre o conteúdo, para você conferir antes de assinar embaixo

**A senha não atravessa.** O `select` nomeia três colunas — `login_usuario`,
`nome_usuario`, `ativo` — e `senha_texto` não está entre elas, de propósito. Quem confere
senha é o `DevUnifiedLoginStore`, no servidor, e o que volta é um veredito. Listar senha
ali a poria na memória de toda estação que abrisse a tela.

**A consulta segue o molde das outras.** Transação `read only`, `statement_timeout` de 5s,
`lock_timeout` de 1s, e a mesma `Guard()` de identidade que as demais — sem ela, um
processo apontado para o banco errado listaria os usuários de outro ambiente sem erro
nenhum.

## O que acontece depois

Com a release gerada, o `instalar-leitura-qas.sh aplicar AMB=QAS130` passa a fazer sentido
— mas ele continua perdendo para os seus drop-ins. Então ou um drop-in novo aponta para
ela, ou vale consolidar, que é a decisão que ficou com você em 01/12.

Se preferir não aplicar, está tudo bem: o QAS130 segue com a tela abrindo e mostrando o
código da falha, que é o comportamento desenhado e não um defeito. DEV110 e QAS110 já
servem a lista real.

## Pendências suas que continuam de pé

As mesmas da passagem de 01/12, nenhuma tocada: `fugates-emissores-qas130` em `failed`,
os três `fugates-qas130-toledo-active-bp-r*` em `failed` com `SERVICE_ARGV_REJECTED`, e os
cinco hashes fixados do catálogo de transportadoras que deixam a suíte em 2 falhas.

E uma informação nova que pode te poupar tempo: o `DevUnifiedReadApi.cs`,
`PhysicalMonitorClient.cs` e `UnifiedDesktopSession.cs` têm trabalho seu **não commitado**
na árvore compartilhada — catálogo de transportadoras e de emissores. Quando commitei a
tela de usuários, apliquei só as minhas linhas sobre a versão do `HEAD` para não levar o
seu junto. Ele continua lá, intacto.
