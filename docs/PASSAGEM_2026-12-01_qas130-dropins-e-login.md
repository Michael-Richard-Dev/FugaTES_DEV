# QAS130 — os drop-ins vencem o instalador, e nenhum binário tem tudo

Nota para quem cuida da frente de transportadoras, emissores e Toledo. Escrita em 01/12/2026.
Não há decisão tomada aqui: nada seu foi alterado, e a escolha de release é sua.

## O que eu estava fazendo

Replicando a tela de login do QAS110 para DEV110 e QAS130. O desktop é cliente e foi publicado nos
dois (`Publicar-Desktop.ps1`, backups datados, 29 marcadores conferidos dentro dos binários
instalados). A tabela `fugates.usuario` já existia nos quatro bancos com os mesmos quatro usuários
e as mesmas senhas — confirmado por resumo md5 idêntico, nada foi escrito.

Faltava o lado servidor, porque o `POST /dev/read/login` é da API de leitura.

## O que encontrei, e é o motivo desta nota

O `fugates-leitura-qas130` tem **cinco** drop-ins e o `fugates-callback-qas130` tem **quatro**.
Todos limpam e reescrevem o `ExecStart`, cada um apontando para a sua própria release:

```
leitura:  98-carrier-catalog-readiness-r8      -> QAS130_CARRIERS_READ_20261118_R6
          99-initial-put-20261118              -> QAS130_CARRIERS_INITIAL_PUT_READ_20261118_R2
          zz-emitter-catalog-20261119-r5       -> QAS130_EMITTER_CATALOG_READ_20261118_R5
          zzzzzzzz-TOLEDO_ORIGINAL_BP_..._R2   -> QAS130_TOLEDO_ORIGINAL_BP_READ_20261119_R2
          zzzzzzzzz-TOLEDO_PLACA_UF_..._R1     -> QAS130_TOLEDO_PLACA_UF_READ_20261119_R1  <- vence

receptor: ...-TOLEDO_ORIGINAL_BP_20261119_R2, ...-TOLEDO_PLACA_UF_20261119_R1,
          ...-qas130-toledo-observation-r1, ...-qas130-toledo-lacres-r1  <- vence (24/11)
```

Três consequências, todas medidas e não inferidas:

**1. Só um binário roda.** As releases não se somam. O catálogo de emissores
(`EMITTER_CATALOG_READ_20261118_R5`), o de transportadoras (`CARRIERS_READ_..._R6`) e o
`INITIAL_PUT` não estão em execução — só o `TOLEDO_PLACA_UF` de 19/11. As variáveis de ambiente,
sim, se somam (`Environment=` é aditivo), então os diretórios de snapshot continuam valendo. É só o
código que não. **Se a sua última build já contém as funcionalidades anteriores, isso é inofensivo
— e só você sabe disso.**

**2. O `instalar-servicos-qas.sh` e o `instalar-leitura-qas.sh` são inócuos ali, com saída de
sucesso.** Eles escrevem o arquivo principal da unidade, imprimem a unidade nova, reiniciam o
serviço, conferem que a rota responde e declaram pronto — sem consultar `DropInPaths`. Hoje eu
rodei os dois: o `FragmentPath` passou a apontar para `QAS130_20261201_124437Z` e o processo no ar
continuou o de 24/11. Todo `aplicar` naquele ambiente desde 19/11 provavelmente teve o mesmo
destino.

**3. O `instalar-leitura-qas.sh` deriva a release do `ExecStart` *carregado* do receptor** — isto
é, do seu drop-in. Então ele escreveu a unidade de leitura apontando para a release de 24/11 do
receptor, e não para a nova. Isso foi feito hoje, por mim; se incomodar, o arquivo é
`/etc/systemd/system/fugates-leitura-qas130.service` e o drop-in que manda continua sendo o seu.

## O conflito que eu não posso resolver

O endpoint do login (`DevUnifiedLoginStore`) existe apenas em builds da **árvore de trabalho
compartilhada**. As suas releases são compiladas de
`C:\Users\TI\Documents\ChatGPT\FugaTES\staging\...`, que não a contém — confirmei isso pelo caminho
de build no journal do `fugates-callback-qas130`.

Então **nenhum binário tem o login e o seu trabalho Toledo ao mesmo tempo**. Apontar o QAS130 para
a minha release de hoje faria o login funcionar e poderia regredir o que você publicou de lá. Eu
não sei o que existe no seu checkout e não existe no compartilhado, e por isso parei.

## O que eu NÃO fiz

Nenhum drop-in foi criado, editado ou removido. Nenhum arquivo seu foi apagado. O ambiente está
executando os mesmos binários de antes de eu começar.

## O que eu fiz e você precisa saber

- `QAS130_20261201_124437Z` foi extraída em `/opt/fugates/releases/` (receptor e motor). Está lá,
  sem uso, até alguém apontar para ela.
- `fugates-callback-qas130` e `fugates-sd-protocolo-qas130` foram **reiniciados** (estavam
  `inactive` e `active`). Os dois estão `active` e a rota responde 200 na 18088.
- Os `.env` e o `pg.pass` do QAS130 foram preservados (o instalador confere e diz).
- O desktop do QAS130 agora tem a tela de login. Enquanto a API de leitura não servir o endpoint,
  ela diz "consulta de usuários indisponível" — que é o comportamento desenhado, e não um erro.

## Decisões que são suas

1. **Qual release o QAS130 deve executar.** Se a sua mais recente já acumula as anteriores, o
   caminho limpo é um drop-in só, e os quatro/cinco atuais viram ruído.
2. **Se vale consolidar os drop-ins.** A escalada de `z` nos nomes é uma corrida para o fim do
   alfabeto: cada camada nova precisa vencer a anterior pelo nome.
3. **Se a release com o login deve entrar**, e nesse caso de qual árvore sai a build.

## Oferta

Posso fazer os dois instaladores consultarem `DropInPaths` e, achando drop-in que redefina
`ExecStart`, dizerem qual vence e **recusarem** declarar sucesso. São poucas linhas em cada e não
mexem em nada da sua frente — só impedem o ambiente de reportar uma troca de release que não
aconteceu. Se preferir fazer você, não encosto.

## Pendências suas que vi de passagem

- `fugates-emissores-qas130` está `failed`.
- `fugates-qas130-toledo-active-bp-r1`, `-r2` e `-r3` estão `failed`, com
  `"Cause": "SERVICE_ARGV_REJECTED"` e `"Rollback": "NOT_REQUIRED"`.
- Cinco arquivos do catálogo de transportadoras têm hash fixado em
  `Inc005MotorIntegracaoOfflineTests` e `SapBusinessPartnerReadOnlyTests` e mudaram depois:
  `CarrierCatalogComposition`, `CarrierCatalogDatabase`, `CarrierCatalogDispatcher`,
  `CarrierCatalogHttpGuards` e `Catalogo/CarrierCatalogContracts`. A suíte fica em 2 falhas
  enquanto não forem revisados e refixados; não refixei porque refixar é assinar embaixo do
  conteúdo.
