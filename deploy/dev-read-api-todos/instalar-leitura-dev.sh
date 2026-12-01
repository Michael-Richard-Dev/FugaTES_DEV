#!/usr/bin/env bash
# A API privada de leitura do DEV110 (porta 18762), como SERVICO.
#
# O QUE ELA FAZ. E ela que as telas de Inicio e de Pedidos de Compra MM do desktop leem, e e ela
# que serve o POST /dev/read/login da tela de login. Sem ela as telas dizem "API privada
# indisponivel" e "consulta de usuarios indisponivel" por mais correto que esteja o resto.
#
# POR QUE ESTE SCRIPT EXISTE. Em 01/12/2026 a do DEV110 era um processo iniciado A MAO dentro de
# uma sessao de login: PID 26176, usuario michael, dentro de session-198.scope. Isso quer dizer
# tres coisas, nesta ordem de gravidade:
#   1. ela nao volta num reboot - ninguem a levanta;
#   2. se o processo morrer, ninguem o reinicia;
#   3. ela termina quando aquela sessao de login terminar.
# O instalar-leitura-qas.sh ja dizia isso no cabecalho e deixava o DEV de fora de proposito. Este
# script e a parte que faltava.
#
# O QUE ELE NAO MUDA: A RELEASE. O processo no ar e o de 04/11/2026
# (20261104_MM_RETRY_4000DFD83F4F) e a unidade nasce apontando para ELE. Transformar em servico e
# uma correcao; trocar o binario e outra. Juntas, uma esconde a outra: se a troca der errado nao
# se sabe se foi o servico ou a release. Quem quiser trocar a release depois usa o
# Publicar-ApiLeitura18762.ps1, que ja faz isso de forma controlada, e roda este script em seguida.
#
# A PORTA NAO VEM DE ARQUIVO, VEM DO CODIGO. Em DevUnifiedReadApi.cs o builder limpa as fontes de
# configuracao e chama UseUrls("http://127.0.0.1:18762"). Entao nao existe appsettings.json nem
# ASPNETCORE_URLS que mude a porta - e a pasta da release de fato nao tem appsettings.json, so os
# .deps.json e .runtimeconfig.json do build. A unidade tambem NAO declara --urls: declarar daria a
# impressao de que a porta e configuravel aqui, e nao e. Quem muda a porta muda o codigo, e o
# LeituraPrivadaIngressos exige 18762 para o DEV110.
#
# O USUARIO E michael, DE PROPOSITO. Os tres arquivos de que ela depende vivem sob /home/michael:
# o binario, a chave da API e o pgpass. Passar para fugates-http esbarraria no /home/michael em
# modo 750 - a mesma parede do caso do comando MM do QAS110. Mudar o dono e uma terceira correcao,
# e exige mover os tres arquivos primeiro.
#
# POR ISSO NAO HA ProtectHome. O template do QAS tem ProtectHome=true porque la tudo mora em /opt
# e em /etc. Aqui ProtectHome=true esconderia /home e a unidade nem chegaria a executar o dll:
# falharia em 203/EXEC. O ProtectSystem=strict FICA: ele nao esconde /home, so a deixa
# somente-leitura, que e todo o uso que esta API faz dela. O unico caminho de escrita declarado e
# o diretorio de snapshot.
#
# O CAMINHO SO TEM IDA. Para a unidade subir, o processo da sessao tem de parar - os dois nao
# cabem na mesma porta. E um processo de sessao nao se "restaura": se a unidade nao subir, o jeito
# de voltar e reinicia-lo a mao. Por isso o aplicar exige autorizacao explicita, e por isso o
# conferir testa ANTES tudo o que da para testar sem derrubar nada.
#
# Uso:  sudo ./instalar-leitura-dev.sh conferir
#       sudo ./instalar-leitura-dev.sh aplicar AUTORIZO_INTERRUPCAO=sim
#       sudo ./instalar-leitura-dev.sh reverter
set -euo pipefail

# AUTORIZO_INTERRUPCAO=sim tambem vale como ARGUMENTO, em qualquer posicao, pela mesma razao que o
# AMB= vale nos scripts do QAS: "sudo VAR=x ./script" depende da politica do sudo, que com
# env_reset - o padrao - descarta o que nao estiver permitido. Se a variavel nao atravessar, o
# aplicar recusaria por falta de uma autorizacao que o operador ACHA que deu.
#
# E O MESMO VALE PARA O MARCA, que ficou de fora na primeira versao deste bloco. O descuido era
# pior do que o original: sem a autorizacao o script RECUSA, e quem rodou percebe na hora; sem a
# marca ele SEGUE, caindo no valor padrao - a release de 04/11 - e apontando a unidade para o
# binario velho com todas as mensagens de sucesso no lugar. Exatamente o engano que a guarda de
# release existe para impedir, entrando pela porta dos argumentos.
_ARGS=()
for a in "$@"; do
  case "$a" in
    AUTORIZO_INTERRUPCAO=*) AUTORIZO_INTERRUPCAO="${a#*=}" ;;
    MARCA=*)                MARCA="${a#*=}" ;;
    REL_RAIZ=*)             REL_RAIZ="${a#*=}" ;;
    *) _ARGS+=("$a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}

MODO="${1:-conferir}"
AUTORIZO_INTERRUPCAO="${AUTORIZO_INTERRUPCAO:-nao}"

UNIDADE="${UNIDADE:-fugates-leitura-dev110}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
PORTA=18762
U="${U:-michael}"

# OS CINCO VALORES DE AMBIENTE SAO OS DO PROCESSO NO AR, lidos do /proc em 01/12/2026, e nao
# escolhidos aqui. Nenhum deles e segredo: sao nomes de arquivo, de papel e de diretorio. O
# conteudo da chave e do pgpass nunca e lido nem impresso por este script.
#
# Note que NAO HA Sap__BaseUrl nem Sap__SapClient, diferente das unidades de leitura do QAS. O
# processo do DEV nunca os teve. Acrescenta-los aqui seria mudar as cegas o comportamento de uma
# API que funciona - e a origem SAP e o sap-client sao um par indivisivel que nao se inventa.
MM_DIR="${MM_DIR:-/var/lib/fugates-mm}"
APROVACAO="FUGATES-UNIFIED-POSTGRESQL-DEV"
PAPEL="fugates_dev_read_app"
CHAVE="${CHAVE:-/home/michael/.fugates-r165al-physical-R2/run/READ_API_KEY}"
PASSFILE="${PASSFILE:-/home/michael/.fugates-dev-read/pgpass}"

# A release: raiz e marca separadas, porque o binario_da_release casa pela RAIZ.
#
# E por isso que REL_RAIZ nao fica no default /opt/fugates/releases que os scripts do QAS usam: o
# binario do DEV mora em /home/michael/.fugates-unified-dev-read/, que e onde o
# Publicar-ApiLeitura18762.ps1 publica. Com a raiz errada a guarda nao identificaria release
# nenhuma e recusaria tudo - corretamente, mas pelo motivo errado.
REL_RAIZ="${REL_RAIZ:-/home/michael/.fugates-unified-dev-read}"
MARCA="${MARCA:-20261104_MM_RETRY_4000DFD83F4F}"
REL="$REL_RAIZ/$MARCA"
DLL="$REL/FugaTES.Callback.Http.dll"
ARGV_PRETENDIDO="/usr/bin/dotnet $DLL --dev-unified-read-only"

SELO="$(date -u +%Y%m%d_%H%M%SZ)"
FALHAS=0

# HA O QUE FAZER e DIFERENTE DE HA PENDENCIA, e confundir os dois foi o defeito da primeira
# corrida deste script, em 01/12/2026. O conferir achou o processo de sessao na 18762, disse
# corretamente "e este o problema", contou aquilo como pendencia e fechou com "Nao aplique antes
# de resolve-las" - mandando nao aplicar justamente por causa do que o aplicar resolve. O
# diagnostico estava certo e o veredito dizia o contrario dele.
#
# Entao sao tres marcas, e nao duas:
#   ok   - esta como tem de estar;
#   alvo - e o motivo de este script existir; o aplicar conserta. NAO e pendencia;
#   NAO  - impede aplicar, porque o aplicar nao conserta e pode piorar.
ALVOS=0
ok()     { echo "   [ok]   $*"; }
alvo()   { echo "   [alvo] $*"; ALVOS=$((ALVOS+1)); }
nao()    { echo "   [NAO]  $*"; FALHAS=$((FALHAS+1)); }
nota()   { echo "          $*"; }
titulo() { echo; echo "== $*"; }

# O aplicar derruba a 18762 por alguns segundos? So se houver alguem nela agora. Isto muda o aviso
# que o conferir imprime, e nao a decisao.
INTERROMPE=0

# E o que esta na porta e um processo de SESSAO, que nao se reinicia sozinho, ou a propria
# unidade, que o systemd levanta? A frase sobre a volta depende disso - e depois de 01/12 a
# resposta mudou no DEV110, que deixou de ser sessao.
SESSAO=0

ativo()       { systemctl is-active "$1" 2>/dev/null || true; }
porta_livre() { ! ss -lnt 2>/dev/null | grep -q ":$1 "; }

# Quem ocupa a 18762 hoje, e DE ONDE. Sem isto nao se distingue "o servico ja esta de pe" de "o
# processo de sessao ainda esta de pe", e os dois respondem igual na porta.
quem_na_porta() {
  ss -lntp 2>/dev/null | awk -v p=":$PORTA " 'index($0, p) > 0' \
    | sed -n 's/.*pid=\([0-9]*\).*/\1/p' | head -1
}
escopo_do_pid() {
  [ -r "$PROC_RAIZ/$1/cgroup" ] || { printf ''; return 0; }
  sed -n 's#.*/\([^/]*\.scope\)$#\1#p;s#.*/\([^/]*\.service\)$#\1#p' "$PROC_RAIZ/$1/cgroup" | head -1
}

# >>> GUARDA_RELEASE_INICIO  (o testar-guarda-release.sh extrai deste marcador ao de fim)
# ------------------------------------------------------------------ a release que DE FATO roda
#
# POR QUE ISTO EXISTE. Em 01/12/2026, no QAS130, dois instaladores reescreveram unidades-base,
# reiniciaram os servicos, conferiram que a rota respondia 200 e declararam pronto - e o binario
# no ar continuou o anterior, porque havia quatro drop-ins redefinindo ExecStart e o de nome maior
# em ordem lexicografica vence a unidade-base.
#
# AQUI AINDA NAO HA DROP-IN NENHUM: a unidade esta nascendo agora. A guarda entra junto com ela
# justamente por isso - no dia em que alguem acrescentar um drop-in a esta unidade, a prova de qual
# binario subiu ja estara no lugar, em vez de ser escrita depois do engano.
#
# ESTA DUPLICADO no instalar-servicos-qas.sh e no instalar-leitura-qas.sh, de proposito: cada
# script tem de ser autocontido para poder ser ensaiado sozinho - depender de funcao definida fora
# dos marcadores foi exatamente o defeito que o testar-guarda-release.sh acusou na primeira
# corrida. Enquanto houver TRES copias elas mudam JUNTAS, e o ensaio compara os primitivos byte a
# byte entre os tres arquivos para que divergir deixe de ser possivel em silencio.
REL_RAIZ="${REL_RAIZ:-/opt/fugates/releases}"
# O /proc vai por variavel pelo mesmo motivo que UNIDADES vai: para o ensaio poder apontar para
# uma arvore falsa. Em producao ninguem a define.
PROC_RAIZ="${PROC_RAIZ:-/proc}"

# O caminho que IDENTIFICA a release dentro de uma linha de comando: a primeira palavra sob o
# diretorio de releases. Cobre as duas formas - "dotnet <...>/X.dll --urls ..." do receptor e o
# executavel nativo "<...>/FugaTES.HostIntegracao" do motor.
#
# SO ESTE CAMINHO SAI DAQUI, e nunca a linha inteira: argumento de processo pode levar coisa que
# nao se imprime.
binario_da_release() {
  printf '%s\n' "$1" | tr ' \t' '\n\n' | grep -m1 -E "^$REL_RAIZ/" || true
}

# O ExecStart EFETIVO da unidade - unidade-base MAIS drop-ins, como o systemd a entende.
argv_efetivo() {
  systemctl show "$1" -p ExecStart --value 2>/dev/null \
    | sed -n 's/.*argv\[\]=\(.*\) ; ignore_errors.*/\1/p' | head -1
}

# Qual drop-in manda no ExecStart: o ULTIMO da lista que redefine a diretiva. A ordem que o
# systemd devolve em DropInPaths ja e a de aplicacao.
dropin_que_vence() {
  venc=""
  for f in $(systemctl show "$1" -p DropInPaths --value 2>/dev/null); do
    if grep -qE '^[[:space:]]*ExecStart=' "$f" 2>/dev/null; then venc="$f"; fi
  done
  printf '%s' "$venc"
}

# ANTES de reiniciar: a unidade carregada vai subir a release que este script pretende?
# Exige daemon-reload antes - sem ele o argv_efetivo devolve a definicao velha, que foi metade do
# engano de 01/12.
conferir_release_efetiva() {   # $1=unidade  $2=argv pretendido
  esperado="$(binario_da_release "$2")"
  efetivo="$(binario_da_release "$(argv_efetivo "$1")")"
  if [ -z "$esperado" ]; then
    echo "   $1: nao consegui identificar a release pretendida - nao reinicio sem saber."
    return 1
  fi
  [ "$efetivo" = "$esperado" ] && return 0
  echo "   $1 NAO subiria a release pretendida:"
  echo "      pretendida .. $esperado"
  echo "      efetiva ..... ${efetivo:-<nao identificada>}"
  venceu="$(dropin_que_vence "$1")"
  if [ -n "$venceu" ]; then
    echo "      vence ....... $venceu"
    echo "      Este drop-in redefine o ExecStart e prevalece sobre a unidade-base. Reescrever a"
    echo "      unidade-base NAO troca o binario: quem decide qual release roda e ele."
  else
    echo "      Nenhum drop-in redefine ExecStart - a divergencia vem de outro lugar."
  fi
  return 1
}

# DEPOIS de reiniciar: o processo no ar e a release pretendida? Lido do MainPID, que e o unico
# lugar que nao mente.
provar_release_em_execucao() {   # $1=unidade  $2=argv pretendido
  esperado="$(binario_da_release "$2")"
  pid="$(systemctl show "$1" -p MainPID --value 2>/dev/null)"
  case "${pid:-0}" in ''|0|*[!0-9]*)
    echo "   $1: sem MainPID - nao ha como provar qual release subiu."; return 1 ;;
  esac
  if [ ! -r "$PROC_RAIZ/$pid/cmdline" ]; then
    echo "   $1: nao consigo ler $PROC_RAIZ/$pid/cmdline - sem prova de troca."; return 1
  fi
  rodando="$(binario_da_release "$(tr '\0' ' ' < "$PROC_RAIZ/$pid/cmdline")")"
  if [ "$rodando" != "$esperado" ]; then
    echo "   $1: o processo no ar NAO e a release pretendida."
    echo "      pretendida .. $esperado"
    echo "      em execucao . ${rodando:-<nao identificada>}"
    return 1
  fi
  echo "   $1: em execucao $rodando"
  return 0
}
# <<< GUARDA_RELEASE_FIM

# O texto da unidade fica numa funcao so, para que conferir e aplicar NUNCA mostrem coisa diferente
# do que se escreve. Mesma razao por que a conciliacao MM tem um unico ExecutarAsync para conferir
# e para gravar: duas copias do mesmo texto divergem.
texto_da_unidade() {
cat <<UNIDADE
[Unit]
Description=FugaTES - API privada de leitura, ambiente DEV110 (porta $PORTA)
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
User=$U
Group=$U
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=$MM_DIR
UMask=0077
StandardOutput=journal
StandardError=journal
Environment=FUGATES_DEV_READ_APPROVAL=$APROVACAO
Environment=FUGATES_DEV_READ_KEY_FILE=$CHAVE
Environment=R165AL_APPROVED_PASSFILE=$PASSFILE
Environment=FUGATES_DEV_READ_ROLE=$PAPEL
Environment=FUGATES_DEV_MM_SNAPSHOT_DIRECTORY=$MM_DIR
WorkingDirectory=$REL
ExecStart=/usr/bin/dotnet $DLL --dev-unified-read-only
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIDADE
}

# ---------------------------------------------------------------- o ensaio do sandbox
#
# A duvida que NAO se resolve lendo arquivo: com ProtectSystem=strict e UMask=0077, o processo sob
# User=michael ainda alcanca os tres arquivos em /home/michael? E consegue escrever no diretorio de
# snapshot?
#
# Nao da para ensaiar subindo o app numa porta livre: a porta esta no codigo, UseUrls fixo, e as
# fontes de configuracao sao limpas antes dele. Entao o ensaio testa o SANDBOX, nao o app - roda um
# test com as MESMAS propriedades da unidade e ve se os caminhos sao alcancaveis de dentro dele.
#
# Ele usa test -r, nunca cat: o conteudo da chave e do pgpass nao passa por aqui.
ensaiar_sandbox() {
  command -v systemd-run >/dev/null 2>&1 || { nota "systemd-run ausente - ensaio do sandbox nao roda"; return 0; }
  local nome="fugates-ensaio-sandbox-$SELO"
  local rc=0
  systemd-run --quiet --wait --collect --unit="$nome" \
    --property=User="$U" --property=Group="$U" \
    --property=NoNewPrivileges=true --property=PrivateTmp=true \
    --property=ProtectSystem=strict --property=ReadWritePaths="$MM_DIR" \
    --property=UMask=0077 --property=WorkingDirectory="$REL" \
    /bin/sh -c "test -r '$DLL' && test -r '$CHAVE' && test -r '$PASSFILE' && test -w '$MM_DIR'" \
    >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then
    ok "sandbox: sob as propriedades da unidade, os tres arquivos sao legiveis e o $MM_DIR e gravavel"
  else
    nao "sandbox: com as propriedades da unidade, algum caminho fica inalcancavel (rc=$rc)"
    nota "Repita o ensaio com um test -r por vez para saber qual deles."
    nota "O suspeito principal e o ProtectSystem=strict sobre /home; o segundo, o modo da chave."
  fi
}

# ---------------------------------------------------------------- "volta no reboot" tem de ser provado
#
# SO "enabled" PROVA. A primeira versao desta checagem aceitava enabled-runtime, alias, static e
# indirect tambem, e as quatro sao falso positivo aqui:
#   enabled-runtime - o link vive em /run, que o reboot apaga. Vale ate o proximo boot, que e
#                     exatamente o que esta unidade existe para sobreviver;
#   static          - a unidade nao tem [Install], e por isso nao pode ser habilitada. Se o
#                     is-enabled disser static, a secao [Install] sumiu da unidade;
#   indirect        - quem sobe e outra unidade, por Also=. Nao e o nosso caso;
#   alias           - e nome de outra unidade, e nao esta.
#
# A unidade que este script escreve tem WantedBy=multi-user.target, entao o enable devolve
# "enabled" e nada mais. Aceitar o resto era alargar a prova para caber em respostas que nao
# provam nada - e o unico defeito que esta unidade conserta e o do reboot.
#
# Funcao pura, recebendo a resposta como argumento, para o ensaio offline poder percorrer todos os
# valores que o systemd devolve sem precisar de systemd.
julgar_is_enabled() {   # $1=o que o systemctl is-enabled devolveu
  if [ "$1" = enabled ]; then
    ok "is-enabled = enabled: a unidade sobe no boot"
    return 0
  fi
  nao "is-enabled = ${1:-<vazio>}: ela NAO sobe no boot"
  case "$1" in
    enabled-runtime) nota "enabled-runtime vive em /run e o reboot apaga - vale so ate o proximo boot" ;;
    static)          nota "static quer dizer que a unidade esta sem a secao [Install]" ;;
    indirect)        nota "indirect quer dizer que quem sobe seria outra unidade, por Also=" ;;
    masked|masked-runtime) nota "a unidade esta mascarada - desmascare antes" ;;
    disabled|"")     nota "o enable nao pegou" ;;
  esac
  nota "sem isto a unidade nao resolve o defeito original - era o reboot que a derrubava"
  nota "   sudo systemctl enable $UNIDADE"
  return 1
}

# ---------------------------------------------------------------- o veredito do conferir
#
# POR QUE ISTO E UMA FUNCAO, E TESTADA. Na primeira corrida deste script, em 01/12/2026, o
# conferir achou o processo de sessao na 18762, disse corretamente "e este o problema", e fechou
# com "1 pendencia(s). Nao aplique antes de resolve-las" - mandando nao aplicar por causa
# exatamente do que o aplicar resolve. Nenhuma linha estava errada isoladamente: o diagnostico
# estava certo e o veredito dizia o contrario dele, porque os dois contavam a mesma coisa como se
# fosse a mesma categoria.
#
# Veredito que contradiz o diagnostico e pior do que veredito ausente, porque o operador le a
# ultima linha. Entao ele sai daqui, de uma funcao que nao le nada do sistema - so os tres
# contadores - e que o ensaio offline percorre nas cinco combinacoes possiveis.
veredito_do_conferir() {
  if [ "$FALHAS" != 0 ]; then
    echo "$FALHAS impedimento(s). Nao aplique antes de resolve-los: uma unidade que nao sobe deixa"
    echo "o DEV110 SEM a API, e o processo de sessao nao volta sozinho."
    return 1
  fi
  if [ "$ALVOS" = 0 ]; then
    echo "Nada a fazer: a $PORTA ja e atendida pela unidade $UNIDADE."
    echo "Aplicar de novo so reescreveria a unidade com o mesmo conteudo."
    return 0
  fi
  echo "Sem impedimentos, e ha o que consertar ($ALVOS item marcado [alvo] acima)."
  echo "Para aplicar:"
  # $0 e nao "./instalar-leitura-dev.sh": em 01/12/2026 este script foi rodado por "ssh -t ... sudo
  # ~/instalar-leitura-dev.sh conferir", e o comando que ele imprimia comecava com "./" - que so
  # funciona se o diretorio atual for a home. Comando impresso para ser copiado tem de valer de
  # onde o operador esta, e nao de onde o autor imaginou que ele estivesse.
  # O MARCA VAI NA LINHA IMPRESSA, SEMPRE. Sem ele, colar este comando faz o aplicar cair no
  # valor padrao e reinstalar a release ANTIGA - com a guarda satisfeita, porque ela compara
  # contra a mesma marca padrao, e com todas as mensagens de sucesso no lugar. E o mesmo engano
  # que o bloco de argumentos ja evitava para a autorizacao, reaparecendo na dica: de nada adianta
  # o script aceitar MARCA= se a linha que o operador copia nao o leva.
  echo "   sudo $0 aplicar MARCA=$MARCA AUTORIZO_INTERRUPCAO=sim"
  echo
  if [ "$INTERROMPE" = 1 ]; then
    echo "A $PORTA fica fora do ar por alguns segundos, e nesse intervalo as telas do desktop"
    echo "dizem indisponivel."
    # A FRASE SOBRE A VOLTA DEPENDE DE QUEM ESTA NA PORTA, e deixou de ser uma so em
    # 01/12/2026: ate aquela manha era sempre um processo de sessao, e dizer "nao ha volta
    # automatica" era verdade. Depois que o DEV110 virou servico, repetir aquilo seria
    # assustar o operador com um risco que a propria mudanca tinha acabado de remover.
    if [ "$SESSAO" = 1 ]; then
      echo "Nao ha volta automatica: processo de sessao, uma vez parado, so se reinicia a mao."
    else
      echo "Quem esta na porta e a propria unidade: o aplicar a reinicia, e o systemd a levanta de"
      echo "volta se ela cair. A release anterior continua extraida, entao voltar e apontar para ela."
    fi
  else
    echo "Ninguem esta na $PORTA agora, entao o aplicar nao derruba nada."
  fi
  return 0
}

case "$MODO" in
conferir)
  echo "API privada de leitura do DEV110 - conferencia (nada e alterado)"
  echo "unidade pretendida: $UNIDADES/$UNIDADE.service"

  titulo "1. quem atende a $PORTA hoje"
  if porta_livre "$PORTA"; then
    alvo "ninguem escuta a $PORTA - as telas do desktop estao sem API agora"
    nota "aplicar nao interrompe nada: nao ha o que derrubar"
  else
    INTERROMPE=1
    pid="$(quem_na_porta)"
    if [ -z "$pid" ]; then
      nota "a $PORTA esta ocupada, mas sem permissao para ver o PID (rode com sudo)"
      nota "sem saber de quem e o processo eu nao sei dizer se aplicar e seguro"
      FALHAS=$((FALHAS+1))
    else
      esc="$(escopo_do_pid "$pid")"
      case "$esc" in
        "$UNIDADE.service")
          ok "a $PORTA ja e atendida pela unidade $UNIDADE - nada a instalar" ;;
        *.scope)
          # ESTE E O CASO ESPERADO, e nao uma pendencia: e o defeito que o script conserta.
          SESSAO=1
          alvo "a $PORTA e atendida por processo de SESSAO ($esc)"
          nota "e este o problema: morre no reboot, nao reinicia se cair, e termina com a sessao"
          nota "o aplicar para este processo e sobe a unidade no lugar dele" ;;
        "")
          nota "PID $pid na porta, sem conseguir ler o cgroup dele"
          nota "nao sei de que escopo ele e, e nao derrubo o que nao identifiquei"
          FALHAS=$((FALHAS+1)) ;;
        *)
          nao "a $PORTA e atendida por $esc, que nao e a unidade esperada"
          nota "aplicar derrubaria um servico de dono desconhecido - resolva isto primeiro" ;;
      esac
    fi
  fi

  titulo "2. a release e os arquivos de que ela depende"
  if [ -d "$REL" ]; then ok "pasta da release $REL"; else nao "pasta da release AUSENTE: $REL"; fi
  if [ -r "$DLL" ]; then ok "binario $DLL"; else nao "binario AUSENTE ou ilegivel: $DLL"; fi
  if [ -r "$CHAVE" ]; then ok "chave da API presente (conteudo nao lido)"; else nao "chave AUSENTE: $CHAVE"; fi
  if [ -r "$PASSFILE" ]; then ok "pgpass presente (conteudo nao lido)"; else nao "pgpass AUSENTE: $PASSFILE"; fi
  if [ -d "$MM_DIR" ]; then ok "diretorio de snapshot $MM_DIR"; else nao "snapshot AUSENTE: $MM_DIR"; fi
  if id "$U" >/dev/null 2>&1; then ok "usuario $U existe"; else nao "usuario $U NAO existe"; fi

  titulo "3. a unidade, se ja existir"
  if [ -f "$UNIDADES/$UNIDADE.service" ]; then
    nota "ja existe - o aplicar faz backup antes de reescrever"
    nota "estado atual: $(ativo "$UNIDADE")"

    # QUAL RELEASE ELA RODA, e nao apenas se ela atende a porta.
    #
    # ESTA COMPARACAO FALTAVA, e a falta se viu em 01/12/2026: a unidade existia e servia
    # a 18762, entao a secao 1 dizia [ok] e o veredito fechava com "nada a fazer, aplicar
    # so reescreveria a unidade com o mesmo conteudo" - enquanto a secao 5, logo acima,
    # imprimia uma unidade apontando para OUTRA release. O conferir perguntava quem atende
    # a porta e nunca perguntava o que ela executa.
    #
    # A pergunta certa e a mesma que o instalar-leitura-qas.sh ja fazia contra o receptor.
    # A resposta sai do /proc do MainPID, que e o unico lugar que nao mente.
    rodando=""
    pid_u="$(systemctl show "$UNIDADE" -p MainPID --value 2>/dev/null)"
    case "${pid_u:-0}" in ''|0|*[!0-9]*) ;; *)
      [ -r "$PROC_RAIZ/$pid_u/cmdline" ] &&
        rodando="$(binario_da_release "$(tr '\0' ' ' < "$PROC_RAIZ/$pid_u/cmdline")")" ;;
    esac
    if [ -z "$rodando" ]; then
      nota "nao consegui ler do /proc qual release ela roda"
    elif [ "$rodando" = "$DLL" ]; then
      ok "ela ja roda a release pretendida"
    else
      alvo "ela roda OUTRA release"
      nota "em execucao . $rodando"
      nota "pretendida .. $DLL"
      nota "o aplicar a move para a release pretendida"
    fi
    venceu="$(dropin_que_vence "$UNIDADE")"
    if [ -n "$venceu" ]; then
      nao "ha drop-in redefinindo ExecStart: $venceu"
    else
      ok "nenhum drop-in redefine ExecStart"
    fi
  else
    nota "ainda nao existe - sera criada"
  fi

  titulo "4. ensaio do sandbox"
  ensaiar_sandbox

  titulo "5. a unidade que o aplicar escreveria"
  texto_da_unidade | sed 's/^/   | /'

  echo
  veredito_do_conferir
  ;;

aplicar)
  [ "$(id -u)" = 0 ] || { echo "aplicar precisa de root."; exit 1; }
  if [ "$AUTORIZO_INTERRUPCAO" != "sim" ]; then
    cat <<'AVISO'
Recusado: falta autorizacao explicita.

Aplicar PARA o processo que hoje atende a 18762 e sobe uma unidade no lugar dele. O processo e de
sessao: se a unidade nao subir, voltar ao estado anterior e reinicia-lo A MAO - nao ha rollback
automatico possivel.

Rode o conferir primeiro. Quando estiver pronto:
   sudo ./instalar-leitura-dev.sh aplicar AUTORIZO_INTERRUPCAO=sim
AVISO
    exit 1
  fi
  [ -r "$DLL" ]      || { echo "binario ausente: $DLL - nao aplico.";   exit 1; }
  [ -r "$CHAVE" ]    || { echo "chave ausente: $CHAVE - nao aplico.";   exit 1; }
  [ -r "$PASSFILE" ] || { echo "pgpass ausente: $PASSFILE - nao aplico."; exit 1; }

  titulo "backup da unidade, se houver"
  if [ -f "$UNIDADES/$UNIDADE.service" ]; then
    cp -p "$UNIDADES/$UNIDADE.service" "$UNIDADES/$UNIDADE.service.antes-$SELO"
    ok "guardado $UNIDADE.service.antes-$SELO"
  else
    nota "nao havia unidade anterior"
  fi

  titulo "escrevendo a unidade"
  texto_da_unidade > "$UNIDADES/$UNIDADE.service"
  chmod 0644 "$UNIDADES/$UNIDADE.service"
  systemctl daemon-reload
  ok "escrita e daemon-reload feito"

  # A guarda ANTES de mexer em qualquer processo: se a definicao carregada nao aponta para a
  # release pretendida, paro aqui, com o DEV110 ainda no ar pelo processo de sessao. Esta e a unica
  # janela em que recusar nao custa nada.
  titulo "a unidade carregada subiria a release pretendida?"
  if ! conferir_release_efetiva "$UNIDADE" "$ARGV_PRETENDIDO"; then
    echo
    echo "PARANDO AQUI, e de proposito: o processo de sessao continua no ar e o DEV110 segue"
    echo "respondendo. Nada foi derrubado. Resolva a divergencia acima e rode de novo."
    exit 1
  fi
  ok "sim"

  # QUAL RELEASE ESTAVA NO AR ANTES. Lida agora, enquanto o processo antigo ainda existe, porque
  # depois do restart nao ha mais a quem perguntar - e sem ela o fim do script nao sabe dizer se
  # esta troca mudou alguma coisa.
  ANTES=""
  pid_antes="$(systemctl show "$UNIDADE" -p MainPID --value 2>/dev/null)"
  case "${pid_antes:-0}" in ''|0|*[!0-9]*) ;; *)
    [ -r "$PROC_RAIZ/$pid_antes/cmdline" ] &&
      ANTES="$(binario_da_release "$(tr '\0' ' ' < "$PROC_RAIZ/$pid_antes/cmdline")")" ;;
  esac

  titulo "parando o processo de sessao que ocupa a $PORTA"
  pid="$(quem_na_porta)"
  if [ -n "$pid" ] && [ "$(escopo_do_pid "$pid")" != "$UNIDADE.service" ]; then
    nota "PID $pid em $(escopo_do_pid "$pid")"
    kill "$pid" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      porta_livre "$PORTA" && break
      sleep 1
    done
    porta_livre "$PORTA" || { echo "a $PORTA continua ocupada por $pid - nao subo em cima."; exit 1; }
    ok "porta liberada"
  else
    nota "nenhum processo de sessao na porta"
  fi

  titulo "habilitando e subindo"
  # O enable NAO pode ser silencioso aqui, e esta e a lacuna que a primeira aplicacao real
  # mostrou, em 01/12/2026. Ele estava escrito "enable ... >/dev/null 2>&1 || true", e logo
  # depois o script declarava "volta no reboot" - uma afirmacao que ele nunca conferia. Sobreviver
  # ao reboot e o motivo INTEIRO desta unidade existir: se ha uma coisa que este script tem de
  # provar, e exatamente essa.
  #
  # O || true fica, porque o enable devolve codigo nao-zero em casos inofensivos, mas a prova
  # passou a ser o is-enabled, e nao o codigo de saida do enable.
  systemctl enable "$UNIDADE" >/dev/null 2>&1 || true
  systemctl restart "$UNIDADE"
  sleep 3

  titulo "prova"
  julgar_is_enabled "$(systemctl is-enabled "$UNIDADE" 2>/dev/null || true)"
  if [ "$(ativo "$UNIDADE")" = active ]; then ok "unidade active"; else nao "unidade NAO esta active"; fi
  provar_release_em_execucao "$UNIDADE" "$ARGV_PRETENDIDO" || FALHAS=$((FALHAS+1))
  if ss -lnt 2>/dev/null | grep -q ":$PORTA "; then
    ok "alguem escuta a $PORTA"
  else
    nao "ninguem escuta a $PORTA"
  fi

  echo
  if [ "$FALHAS" = 0 ]; then
    # O FIM DIZ O QUE ACONTECEU, E NAO O QUE ACONTECEU DA PRIMEIRA VEZ.
    #
    # Este texto era fixo e afirmava "a release NAO foi trocada - continua a $MARCA". Fazia
    # sentido na instalacao inicial, em que o ponto era justamente nao mexer no binario. Em
    # 01/12/2026 o mesmo script moveu o DEV110 de 20261104 para 20261201 e imprimiu, logo abaixo
    # da prova de que o binario era outro, que a release nao tinha sido trocada.
    #
    # Dizer o contrario do que a linha de cima acabou de provar e pior do que nao concluir nada:
    # quem le a ultima linha sai com a informacao errada, e ela parece confirmada pelas anteriores.
    echo "Pronto. A API de leitura do DEV110 e um servico: volta no reboot e reinicia se cair."
    if [ -z "$ANTES" ]; then
      echo "Release no ar: $MARCA, conferida no /proc do MainPID, e nao pelo texto da unidade."
    elif [ "$ANTES" = "$DLL" ]; then
      echo "A release NAO mudou - continua a $MARCA, conferida no /proc do MainPID."
    else
      echo "A release MUDOU, e a prova saiu do /proc do MainPID:"
      echo "   antes ... $ANTES"
      echo "   agora ... $DLL"
      echo "A anterior continua extraida; voltar e aplicar de novo com o MARCA dela."
    fi
  else
    echo "$FALHAS falha(s). A unidade esta escrita e o processo de sessao JA FOI PARADO, entao o"
    echo "caminho e para frente: veja o journal e corrija a unidade."
    echo "   journalctl -u $UNIDADE -n 60 --no-pager"
    exit 1
  fi
  ;;

reverter)
  [ "$(id -u)" = 0 ] || { echo "reverter precisa de root."; exit 1; }
  titulo "desabilitando a unidade"
  systemctl disable --now "$UNIDADE" >/dev/null 2>&1 || true
  ok "$UNIDADE: $(ativo "$UNIDADE")"
  echo
  echo "A unidade foi desabilitada e o arquivo continua em $UNIDADES/$UNIDADE.service."
  echo "A $PORTA esta SEM ninguem atendendo. Para voltar ao processo a mao, como $U:"
  echo "   cd $REL && /usr/bin/dotnet $DLL --dev-unified-read-only &"
  echo "Lembrando que esse processo volta a morrer no reboot - era o defeito original."
  ;;

*)
  echo "Uso: sudo ./instalar-leitura-dev.sh {conferir|aplicar|reverter}"
  exit 1
  ;;
esac
