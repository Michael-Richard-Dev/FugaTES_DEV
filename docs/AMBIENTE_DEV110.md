# DEV110 — a API privada de leitura virou serviço

Registro de 01/12/2026.

## O que havia

A API privada de leitura do DEV110 (porta 18762) era um processo iniciado à mão dentro de uma
sessão de login: PID 26176, usuário `michael`, dentro de `session-198.scope`. Três consequências,
em ordem de gravidade:

1. não voltava num reboot — ninguém a levantava;
2. se o processo morresse, ninguém o reiniciava;
3. terminaria quando aquela sessão de login terminasse.

O cabeçalho do `instalar-leitura-qas.sh` já descrevia esse estado desde 06/11 e deixava o DEV de
fora de propósito ("o QAS nasce certo"). Era essa a parte que faltava.

## O que foi feito

`deploy/dev-read-api-todos/instalar-leitura-dev.sh`, com `conferir` / `aplicar` / `reverter`.
Aplicado em 01/12/2026. Prova colhida na própria máquina:

```
is-enabled = enabled      (volta no boot)
is-active  = active
em execucao /home/michael/.fugates-unified-dev-read/20261104_MM_RETRY_4000DFD83F4F/FugaTES.Callback.Http.dll
```

A release **não** foi trocada: continua a de 04/11, e a prova veio do `/proc` do `MainPID`, não do
texto da unidade. Virar serviço é uma correção; trocar o binário é outra, e juntas uma esconde a
outra.

## As decisões que os fatos tomaram

**Sem `--urls` na unidade.** Em `DevUnifiedReadApi.cs:93` o builder limpa as fontes de configuração
e chama `UseUrls("http://127.0.0.1:18762")`. Não existe `appsettings.json` nem `ASPNETCORE_URLS`
que mude a porta — e a pasta da release de fato não tem `appsettings.json`, só os `.deps.json` e
`.runtimeconfig.json` do build. Declarar a porta na unidade sugeriria que ela é configurável ali.
Quem muda a porta muda o código, e `LeituraPrivadaIngressos:32` exige 18762 para o DEV110.

**`User=michael`.** O binário, a chave (`~/.fugates-r165al-physical-R2/run/READ_API_KEY`) e o
pgpass (`~/.fugates-dev-read/pgpass`) moram todos sob `/home/michael`. Passar para `fugates-http`
esbarraria no `/home/michael` em modo 750 — a mesma parede do comando MM do QAS110.

**Sem `ProtectHome`.** O template do QAS tem `ProtectHome=true` porque lá tudo mora em `/opt` e
`/etc`. Aqui ele esconderia `/home` do próprio `ExecStart`, e a unidade falharia em 203/EXEC. O
`ProtectSystem=strict` ficou: ele não esconde `/home`, só a deixa somente-leitura, que é todo o uso
desta API. O `conferir` mediu isso antes de aplicar, com um `systemd-run` usando as mesmas
propriedades da unidade e `test -r` nos três caminhos — nunca `cat`, para o conteúdo não passar por
ali.

**Sem `Sap__BaseUrl` nem `Sap__SapClient`**, diferente das unidades de leitura do QAS. O processo
do DEV nunca os teve. Acrescentá-los seria mudar às cegas o comportamento de uma API que funciona,
e origem SAP com sap-client é um par indivisível que não se inventa.

## Dois defeitos meus que a aplicação real revelou

**O veredito contradizia o diagnóstico.** Na primeira corrida, o `conferir` achou o processo de
sessão na 18762, disse corretamente "é este o problema", contou aquilo como pendência e fechou com
"Não aplique antes de resolvê-las" — mandando não aplicar por causa exatamente do que o `aplicar`
resolve. Nenhuma linha estava errada sozinha; "há o que fazer" e "há impedimento" estavam sendo
contados no mesmo lugar, e o operador lê a última linha. Agora há três marcas: `[ok]`, `[alvo]`
(o motivo de o script existir) e `[NAO]` (impedimento de verdade).

**"Volta no reboot" era declarado sem ser provado.** O `systemctl enable` era chamado com
`>/dev/null 2>&1 || true` e o script declarava logo depois que a unidade voltava no boot — a única
coisa que ela existe para garantir. A prova passou a ser o `is-enabled`. A primeira correção errou
para o outro lado, aceitando `enabled-runtime`, `static`, `indirect` e `alias`: o primeiro vive em
`/run` e o reboot o apaga, e os outros três dizem que quem sobe é outra coisa, ou que não há
`[Install]`. Só `enabled` prova.

Os dois estão cobertos por casos no `deploy/qas-dev/testar-guarda-release.sh`, que foi a 63 casos,
com a guarda de release agora em três cópias cujos primitivos o próprio ensaio compara byte a byte.

## O login: a release de 04/11 não o serve

Medido, não inferido. Um `POST /dev/read/login` **com** a chave e corpo `{}` devolveu **405**, e
405 é mais informativo que o 404 que eu esperava:

- se o `MapPost("/dev/read/login")` existisse e `logins` fosse nula, a resposta seria **404**, pelo
  desenho descrito em `DevUnifiedReadApi.cs:124` — "um 404 diz que a API é velha";
- se existisse e `logins` não fosse nula, o corpo `{}` daria **400**;
- **405** quer dizer que o caminho casa com alguma rota mas não com POST. E casa: existe
  `MapGet("/dev/read/{resource}")`, um GET coringa que pega `/dev/read/login`.

Logo o `MapPost` não está nesse binário, e a release de 04/11 é anterior ao endpoint.

(Antes disso, um `POST` **sem** a chave devolveu 401: a checagem da chave responde antes do
roteamento, então ela não diz nada sobre quais rotas existem. Foi preciso repetir com a chave,
mandada por `stdin` para não passar pela linha de comando, e com corpo `{}` para não enviar
credencial de usuário nenhuma.)

Consequência: a tela de login do desktop do DEV110 continua dizendo "consulta de usuários
indisponível" — que é o comportamento desenhado, e não um erro. Trocar a release é decisão
separada; o caminho controlado é o `Publicar-ApiLeitura18762.ps1` seguido deste instalador, que
prova no `/proc` qual binário subiu.

## O que continua aberto

A unidade ainda não foi vista sobrevivendo a um reboot de verdade — o `is-enabled = enabled` é a
prova de que ela está no alvo do boot, não de que subiu depois de um. A VM acusa
"*** É necessário reiniciar o sistema ***", então a oportunidade existe sem precisar de uma parada
só para isso. Depois do reboot, o que confirma é `systemctl is-active fugates-leitura-dev110`
voltando `active` sem ninguém ter tocado em nada.
