# Ambiente PRD — roteiro de instalação

Máquina: `vmfugatesprodfbc` / `192.168.17.237`, Ubuntu 24.04.4 LTS. Criada em 07/12/2026.

**É outra máquina.** Os quatro ambientes anteriores (DEV110, QAS120, QAS130, QAS110) dividem a
`vm-fugatesbio` e nasceram um do outro no mesmo cluster PostgreSQL. Esse é o único fato que muda
tudo o que está aqui: não existe `fugates_qas130` nesta máquina para copiar, e os scripts dos
irmãos não rodam.

## O que já existe no código, e o que não existe

O ambiente PRD foi acrescentado ao código em `462e42f`, **menos o par SAP**, por decisão do
operador em 07/12/2026: *"não vamos implementar agora as URLs de APIs… quando for disponibilizado
pelo SAP nós só configuramos."*

| Peça | Estado |
|---|---|
| Banco `fugates_prd` e os 7 papéis | `AmbientesBanco.Prd` |
| Máquina (host + IP) | `MaquinasAprovadas.Prd` |
| Porta do receptor (18090) | `IngressosPrivadosReceptor.Prd` |
| Porta de leitura (18770) | `LeituraPrivadaIngressos.Prd` |
| Porta de comando (18771) | `ComandoRetryIngressos.Prd` |
| 3 unidades systemd | `UnidadesSystemd.Prd` |
| Rota de retorno do Guardian | `RotasRetornoSd.Prd` |
| Caminhos do MM | `MmRetryPolicyFile.Caminhos` |
| Campo 1006 do Guardian | sai da tabela de **banco**, já aceita `PRD` |
| **Par SAP (origem + client)** | **NÃO EXISTE**, de propósito — `AmbientesSap.AguardandoPar` |
| URL do Guardian, credenciais, centros do ACM | ainda não |

O par SAP está ausente porque **um par provisório seria um par aprovado**: passaria o
`AmbientesSap.EhAprovado` e o processo gravaria no endereço errado com toda a confiança. Quando ele
entrar, o nome `PRD` tem de sair de `AguardandoPar` na mesma mudança — o teste
`AmbientePrdTests.Nenhum_ambiente_aguardando_ja_tem_par` reprova se ficar nos dois lugares.

## A ordem

### 1. O cluster PostgreSQL (nesta máquina, ainda não instalado)

O `postgresql-18` **não existe nos repositórios do Ubuntu 24.04** — medido na
`vmfugatesprodfbc` em 07/12/2026: `apt-cache policy postgresql-18` não devolve candidato
nenhum. Instalar direto dá um `Unable to locate package`, que se lê como erro de digitação
e é falta de repositório. O PGDG tem de entrar antes, e é dele que vem o 18.6 que a
`vm-fugatesbio` roda hoje.

```
sudo apt-get update
sudo apt-get install -y postgresql-common
sudo /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y
sudo apt-get install -y postgresql-18
sudo -u postgres psql -c 'show server_version'
sudo -u postgres pg_lsclusters
```

### 1-A. O runtime do .NET (nesta máquina, ainda não instalado)

Vem do próprio Ubuntu, do `noble-updates` — **não precisa do repositório da Microsoft**.
O `aspnetcore-runtime-10.0` arrasta o `dotnet-runtime-10.0` e o `dotnet-host-10.0`, que é
quem põe o `/usr/bin/dotnet` que a unidade do receptor chama pelo caminho absoluto.

```
sudo apt-get install -y aspnetcore-runtime-10.0
dotnet --list-runtimes
```

A `vm-fugatesbio` roda `10.0.15-0ubuntu1~24.04.1` nos dois runtimes. Confira que a versão
daqui é a mesma antes de seguir: os binários são *framework-dependent*, logo é o runtime
da máquina que decide, e não o pacote.

Os scripts **não fixam a porta**: eles procuram cluster na 5433 e na 5432, e se houver dúvida param
pedindo `PORTA=`. Os quatro ambientes de homologação moram na 5433; o `apt` instala na 5432. Repetir
"5433" aqui daria um `could not connect` que parece de rede e é de parâmetro.

### 2. O retrato da estrutura — **na `vm-fugatesbio`**

```
sudo ./exportar-estrutura-prd.sh conferir
sudo ./exportar-estrutura-prd.sh gerar
```

Lê o `fugates_qas130` (o ambiente de homologação principal hoje) e escreve um diretório com quatro
peças: `estrutura.sql` (`--schema-only`, nenhuma linha de dado), `retrato.env` (encoding, collate,
ctype, contagem de tabelas), `privilegios.tsv` (a matriz de privilégios da origem) e
`MANIFESTO.sha256`. Só leitura — e confere que a origem continua intocada depois.

### 3. A travessia

```
scp -r /tmp/retrato-prd-<marca> michael@192.168.17.237:~/
```

**Nenhuma das duas máquinas abre conexão para a outra.** A alternativa era um `pg_dump` daqui para
lá, e ela foi recusada: exigiria credencial de homologação na máquina de produção, ou confiança de
rede entre as duas, e isso é uma ponte que não se desfaz depois. O retrato atravessa como arquivo,
conferido por sha256; um par descasado (`estrutura.sql` de hoje com `retrato.env` de ontem) é
recusado, porque criaria o banco com o encoding de um e as tabelas do outro sem nada reclamar.

### 4. O banco — **na máquina de produção**

```
sudo ./criar-banco-prd.sh conferir RETRATO=~/retrato-prd-<marca>
sudo ./criar-banco-prd.sh ensaio   RETRATO=~/retrato-prd-<marca>
sudo ./criar-banco-prd.sh aplicar  RETRATO=~/retrato-prd-<marca>
```

Cria `fugates_prd` com o encoding da origem, os sete papéis **com LOGIN e sem senha**, revoga
`CONNECT` do `PUBLIC`, carrega a estrutura, concede os privilégios — e **alinha a matriz no mesmo
ato**.

Esse alinhamento é a diferença mais importante contra os três irmãos. O
`GRANT <privs> ON ALL TABLES` aplica o privilégio **geral** do papel a **toda** tabela, e portanto
achata as exceções por tabela da origem. Nos três QAS isso deu 450 concessões contra 383 da origem,
incluindo seis papéis com escrita em `fugates.usuario` — a tabela de login, com senha em texto puro
(incremento 008-A1) — que a origem não concede a nenhum. Lá a correção era um script separado, que
o cabeçalho avisava ter de ser copiado junto; aqui ela é um modo deste mesmo arquivo e o `aplicar` a
executa sozinho, porque **um passo que se perde quando alguém esquece de copiar um arquivo não é um
passo: é uma armadilha**.

### 5. As senhas — são suas

```
sudo -u postgres psql -p <porta>
  \password fugates_prd_app
  … (os sete)
  \q
```

Nenhuma senha é criada, lida ou impressa por script nenhum. Com `scram-sha-256`, papel sem senha
não autentica. O `fugates_prd_owner` fica **de propósito** sem senha: o DDL vai por
`sudo -u postgres` com `set role`, e sem senha ele não autentica de lugar nenhum — o estado mais
estreito possível para um papel que só precisa ser dono, e nunca cliente.

### 6. Conferir

```
sudo ./criar-banco-prd.sh validar RETRATO=~/retrato-prd-<marca>
```

Confere tabelas contra o retrato, que o banco está vazio de dados, que o `PUBLIC` foi revogado, que
**não há papel nem banco de outro ambiente neste cluster**, que a matriz de privilégios é a da
origem, que os grants de **coluna** existem (eles não aparecem em `table_privileges`, só em
`column_privileges` — foi essa invisibilidade que deixou o defeito do motor MM dormir semanas nos
três QAS) e que cada papel tem senha.

### 7. Depois, e ainda não

Publicação do FugaTES, unidades systemd, nginx e a rota de retorno — e, quando o SAP produtivo for
liberado: par SAP, URL do Guardian, credenciais e os centros do ACM.
