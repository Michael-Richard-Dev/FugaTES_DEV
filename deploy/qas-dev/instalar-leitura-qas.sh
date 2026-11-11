#!/usr/bin/env bash
# A API privada de leitura de UM ambiente de qualidade, como SERVICO.
#
# E ela que as telas de Inicio e de Pedidos de Compra MM do desktop leem. Sem ela, as duas dizem
# "API privada indisponivel" por mais correto que esteja o resto.
#
# POR QUE COMO SERVICO. A do DEV110 (porta 18762) e um processo iniciado a mao dentro de uma
# sessao de login - conferido em 06/11/2026: PID sob session-198.scope, rodando de
# /home/michael/.fugates-unified-dev-read/. Ela morre quando aquela sessao terminar e nao volta
# num reboot, e a tela de Inicio do DEV depende dela. Este script NAO toca nela; o operador
# decidiu tratar o DEV separadamente. O QAS nasce certo.
#
# A PORTA E ESCOLHIDA OLHANDO, E VEM DA TABELA. Para o QAS120 a primeira escolha foi 18763, que ja
# e do servico fugates-acm-manual-retry - so o inventario mostrou, e a porta virou 18764. A do
# QAS130 e a seguinte livre. Os numeros estao em ambiente-qas.sh, que tem de concordar com
# LeituraPrivadaIngressos no codigo: a porta e a IDENTIDADE do canal, e e por ela que o tunel do
# desktop chega. Este script confere a porta antes de criar, de qualquer forma.
#
# A CHAVE E GERADA AQUI E NUNCA IMPRESSA. 64 bytes aleatorios, modo 0400, dono do servico. O
# desktop precisa da MESMA chave: o script diz como copia-la, e a copia e sua.
#
# A FRASE DE APROVACAO TAMBEM VEM DA TABELA. Ela e o que o perfil do desktop declara, e o par
# (ambiente, frase) e conferido no codigo: a frase de um ambiente num canal do outro nao abre
# nada. Por isso ela nao e digitada aqui.
#
# Uso:  sudo ./instalar-leitura-qas.sh {conferir|aplicar|reverter}
#       sudo AMB=QAS130 ./instalar-leitura-qas.sh conferir
set -euo pipefail

# O AMBIENTE PODE VIR COMO ARGUMENTO, e nao so como variavel.
#
# "sudo AMB=QAS130 ./script" depende da politica de ambiente do sudo, que com env_reset - o
# padrao - descarta o que nao estiver permitido. Nao vou apostar nisso: se a variavel nao
# atravessar, o script instala o QAS120 em SILENCIO, que e o pior desfecho possivel aqui.
#
# Entao "AMB=QAS130" tambem vale como argumento, em qualquer posicao, e ele e retirado da lista
# antes de o script ler $1 e $2. E a mesma decisao que o tratamento da MARCA tomou: discutir com
# o operador sobre sintaxe de shell nao e o trabalho.
AMB="${AMB:-}"
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*) AMB="${_a#AMB=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || {
  echo "Falta o $TABELA, que define o ambiente." >&2
  echo "Ele e enviado junto com os instaladores pelo Enviar-Servicos.ps1 - copie-o para a mesma" >&2
  echo "pasta deste script. Sem ele eu nao sei qual ambiente instalar, e adivinhar seria o erro" >&2
  echo "mais caro possivel aqui." >&2
  exit 1
}
. "$TABELA"

PORTA_QAS="${PORTA_LEITURA_QAS:-$PORTA_LEITURA}"
PORTA_DEV=18762
APROVACAO="$APROVACAO_LEITURA"
REL_CB="${REL_CB:-/opt/fugates/releases/FugaTES.Callback.Http}"
ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
UNIDADE="$UNIDADE_LEITURA"
DEV_CB="${DEV_CB:-fugates-toledo-callback}"
QAS_CB="${QAS_CB:-$UNIDADE_CB}"

SAP_QAS_URL="$SAP_URL"
SAP_QAS_CLI="$SAP_CLI"
PASSFILE="${PASSFILE:-$ENV_QAS/pg.pass}"
CHAVE="$ENV_QAS/leitura.key"
MM_DIR="${MM_DIR:-$MM_DIR_PADRAO}"   # sobreponivel para o ensaio, como ENV_QAS e UNIDADES

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

ativo() { systemctl is-active "$1" 2>/dev/null || true; }
porta_livre() { ! ss -lnt 2>/dev/null | grep -q ":$1 "; }

# O release do receptor que o QAS ja usa: a API de leitura e o MESMO binario, com outro argumento.
release_do_qas() {
  systemctl show "$QAS_CB" -p ExecStart --value 2>/dev/null \
    | sed -n "s#.*\($REL_CB/[^/ ]*\)/FugaTES.Callback.Http.dll.*#\1#p" | head -1
}

# DE ONDE A LEITURA ESTA RODANDO AGORA - o PROCESSO, e nao o arquivo da unidade.
#
# O QUE ISSO CONSERTA. Em 11/11/2026 o conferir imprimiu "o release do receptor:
# QAS120_20261111_143348Z" e nada mais, enquanto a leitura rodava de
# QAS120_TOLEDO_ALPHA_20261108T... - tres dias atras, e de uma subpasta "reader" que versao
# nenhuma deste script escreve mais. Ele mostrava o DESTINO do aplicar e nunca o ESTADO, entao
# leitura atrasada era INVISIVEL aqui: as duas estavam, e o conferir passou limpo nas duas.
#
# Nem o aviso de release mais novo pegava: aquele compara o disco com o ExecStart do RECEPTOR, que
# ja estava no mais novo. A defasagem que importa - leitura contra receptor - nao era medida por
# ninguem.
#
# E O PROCESSO, e nao "systemctl show -p WorkingDirectory": o arquivo da unidade pode ter sido
# reescrito sem a unidade reiniciar, e ai o show devolve o caminho novo de um processo que nasceu
# com o antigo - verdadeiro e irrelevante. Custou uma hora em 08/11/2026. /proc/<pid>/cwd e o
# diretorio com que o processo REALMENTE nasceu.
release_em_uso() {
  local pid cwd
  pid="$(systemctl show "$UNIDADE" -p MainPID --value 2>/dev/null || true)"
  [ -n "$pid" ] && [ "$pid" != 0 ] || return 0
  cwd="$(readlink "/proc/$pid/cwd" 2>/dev/null || true)"
  printf '%s\n' "$cwd"
}

# AVISO QUANDO JA EXISTE RELEASE MAIS NOVO NO DISCO.
#
# Em 09/11/2026 este script usou o release ANTERIOR sem dizer nada. O "preparar" dos servicos
# tinha acabado de extrair um release novo - com a correcao que a propria API de leitura
# precisava - mas o "aplicar" dos servicos nao tinha rodado ainda, e e dele que o ExecStart do
# receptor muda. O script acertou em seguir o receptor: os dois tem de rodar o MESMO binario, e
# escolher o mais novo por conta propria poria a leitura num binario diferente do receptor. O que
# faltou foi DIZER que havia um mais novo. Custou um ciclo inteiro.
#
# Avisa, nao recusa: voltar para um release anterior de proposito e legitimo, e uma guarda que
# recusasse isso atrapalharia o rollback - que e exatamente quando ninguem quer discutir com o
# script.
avisa_release_mais_novo() {
  local atual="$1" novo
  [ -d "$REL_CB" ] || return 0
  # SO AS MARCAS COM DATA E HORA ENTRAM NA COMPARACAO.
  #
  # O padrao era "^${NOME}_", e isso estava ERRADO: sob FugaTES.Callback.Http existem marcas
  # feitas a mao, como QAS120_TOLEDO_ALPHA_20261108T..., e elas ordenam DEPOIS das datadas porque
  # "T" vem depois de "2". Em 10/11/2026 este aviso chamou de "mais novo" um release de 08/11 -
  # aviso que afirma o contrario do que e e pior do que aviso nenhum.
  #
  # A forma que o preparar escreve e NOME_AAAAMMDD_HHMMSSZ, e so ela e comparavel por ordem.
  novo="$(ls -1 "$REL_CB" 2>/dev/null | grep -E "^${NOME}_[0-9]{8}_[0-9]{6}Z$" | sort | tail -1 || true)"
  [ -n "$novo" ] || return 0
  [ "$REL_CB/$novo" != "$atual" ] || return 0
  echo "AVISO: ha release mais novo extraido para o $NOME, e NAO e o que este script vai usar."
  echo "   vai usar ..... $atual"
  echo "                  (vem do ExecStart do $QAS_CB - a leitura segue o receptor)"
  echo "   mais novo .... $REL_CB/$novo"
  echo "   Se voce acabou de publicar, o receptor e que ainda nao trocou. Rode primeiro:"
  echo "     sudo $(dirname "$0")/instalar-servicos-qas.sh aplicar MARCA=$novo AMB=$NOME"
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  echo
  echo "portas de leitura:"
  for p in "$PORTA_DEV" "$PORTA_QAS"; do
    if porta_livre "$p"; then printf '   %-6s livre\n' "$p"
    else printf '   %-6s ocupada por: %s\n' "$p" "$(ss -lntp 2>/dev/null | awk -v P=":$p$" '$4 ~ P {print $NF}' | head -1)"; fi
  done
  echo
  echo "o release do receptor do QAS (a API de leitura usa o MESMO binario):"
  r="$(release_do_qas)"
  if [ -n "$r" ]; then echo "   $r"; avisa_release_mais_novo "$r"; else echo "   NAO ACHEI - o $QAS_CB esta no ar?"; fi
  echo
  # O ESTADO, e nao so o destino. Ver o comentario de release_em_uso.
  echo "de onde a leitura esta rodando AGORA (lido do processo):"
  u="$(release_em_uso)"
  if [ -z "$u" ]; then
    echo "   nao esta no ar"
  elif [ -n "$r" ] && [ "$u" = "$r" ]; then
    echo "   $u"
    echo "   em dia: o mesmo binario do receptor, que e a condicao deste servico."
  else
    echo "   $u"
    if [ -n "$r" ]; then
      echo "   ATRASADA em relacao ao receptor, que esta em:"
      echo "      $r"
      echo "   O aplicar move a leitura para o release do receptor. Enquanto nao mover, ela serve"
      echo "   dados por um binario diferente do que recebe os do Guardian."
    fi
  fi
  echo
  echo "o que falta:"
  [ -f "$PASSFILE" ] && echo "   passfile do QAS ... presente" || echo "   passfile do QAS ... AUSENTE ($PASSFILE)"
  [ -f "$CHAVE" ] && echo "   chave de leitura .. ja existe (nao sera regerada)" || echo "   chave de leitura .. sera gerada pelo aplicar"
  [ -d "$MM_DIR" ] && echo "   diretorio MM ...... presente" || echo "   diretorio MM ...... sera criado ($MM_DIR, vazio ate existir motor MM do QAS)"
  CONCLUIDO=1
  ;;

aplicar)
  REL="$(release_do_qas)"
  [ -n "$REL" ] || { echo "Nao achei o release do $QAS_CB. Ele esta no ar?"; CONCLUIDO=1; exit 1; }
  [ -f "$REL/FugaTES.Callback.Http.dll" ] || { echo "Binario ausente: $REL/FugaTES.Callback.Http.dll"; CONCLUIDO=1; exit 1; }
  echo "== binario: $REL/FugaTES.Callback.Http.dll"
  avisa_release_mais_novo "$REL"

  # A PORTA, CONFERIDA ANTES. 18763 parecia livre e e do fugates-acm-manual-retry; sem esta
  # conferencia a unidade subiria e morreria em "address already in use", que ninguem le como
  # "escolhi a porta de outro servico".
  #
  # MAS O PROPRIO SERVICO DESTE SCRIPT NAO CONTA. Em 06/11/2026 esta guarda tornou o aplicar
  # IMPOSSIVEL DE REPETIR: a porta estava ocupada pela unidade que ele mesmo gerencia, e ele
  # recusava mandando escolher outra porta. Pior momento possivel - a chave tinha acabado de ser
  # apagada para ser trocada, e o script nao conseguia gerar a nova.
  #
  # Guarda que impede o conserto nao esta protegendo nada; esta travando a porta pelo lado de
  # dentro. Entao o servico e parado primeiro, e so DEPOIS a porta e conferida: o que sobrar
  # ocupando ela e de outro, que e exatamente o que a conferencia existe para achar.
  if [ "$(ativo "$UNIDADE")" = active ]; then
    echo "== parando $UNIDADE antes de conferir a porta (ele a ocupa legitimamente)"
    systemctl stop "$UNIDADE" || true
    sleep 2
  fi
  if ! porta_livre "$PORTA_QAS"; then
    echo "A porta $PORTA_QAS esta ocupada por OUTRO processo:"
    ss -lntp 2>/dev/null | awk -v P=":$PORTA_QAS$" '$4 ~ P' | sed 's/^/   /'
    echo "Escolha outra com PORTA_LEITURA_QAS=... e me avise, porque a lista no CODIGO"
    echo "(LeituraPrivadaIngresso e LocalReadTunnel) tambem precisa mudar. Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== porta $PORTA_QAS livre"

  [ -f "$PASSFILE" ] || { echo "Falta o passfile do QAS: $PASSFILE"; CONCLUIDO=1; exit 1; }
  U="$(systemctl show "$QAS_CB" -p User --value 2>/dev/null)"; [ -n "$U" ] || U=fugates-http

  # O PAPEL DE LEITURA precisa estar no passfile. A API usa a identidade GET-only quando
  # declarada; sem a linha dela no passfile, a conexao falha com "autenticacao" e manda procurar
  # senha errada em vez de linha faltando.
  if ! grep -qE "^127\.0\.0\.1:5433:${BANCO}:${PAPEL_LEITURA}:" "$PASSFILE"; then
    echo "O $PASSFILE nao tem linha para $PAPEL_LEITURA."
    echo "Acrescente, com a senha que voce definiu com \\password:"
    echo "   127.0.0.1:5433:$BANCO:$PAPEL_LEITURA:<a senha>"
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== passfile tem a linha do papel de leitura do QAS"

  install -d -m 0750 "$ENV_QAS"
  chown root:"$U" "$ENV_QAS" 2>/dev/null || true
  install -d -m 0755 "$MM_DIR"
  chown "$U":"$U" "$MM_DIR" 2>/dev/null || true

  # A CHAVE. 64 bytes exatos, sem quebra de linha: a API confere o TAMANHO do arquivo, e um
  # "\n" no fim faria 65. Gerada aqui, nunca impressa, e preservada se ja existir - regerar
  # quebraria o desktop que ja a tenha.
  if [ -f "$CHAVE" ]; then
    echo "== $CHAVE ja existe, preservada"
  else
    # \r TAMBEM: no ensaio em Git Bash a chave saiu com 65 bytes, e o byte a mais era um CR que
    # o "tr -d '\n'" nao tirava. No Linux o openssl nao poe CR, entao isto nunca morderia aqui -
    # mas um byte invisivel a mais faz a API recusar com "chave rejeitada", e o conferidor de
    # tamanho logo abaixo e que salvou. Tirar os dois custa um caractere.
    openssl rand -hex 32 | tr -d '\r\n' > "$CHAVE"
    chmod 0400 "$CHAVE"; chown "$U":"$U" "$CHAVE"
    echo "== $CHAVE gerada ($(stat -c '%s' "$CHAVE") bytes, modo 0400, dono $U)"
  fi
  [ "$(stat -c '%s' "$CHAVE")" = 64 ] || {
    echo "A chave nao tem 64 bytes ($(stat -c '%s' "$CHAVE")). A API recusaria."
    CONCLUIDO=1; exit 1; }

  cat > "$UNIDADES/$UNIDADE.service" <<EOF
[Unit]
Description=FugaTES - API privada de leitura, ambiente $NOME (porta $PORTA_QAS)
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
User=$U
Group=$U
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=$MM_DIR
UMask=0077
StandardOutput=journal
StandardError=journal
Environment=Sap__BaseUrl=$SAP_QAS_URL
Environment=Sap__SapClient=$SAP_QAS_CLI
Environment=FUGATES_DEV_READ_APPROVAL=$APROVACAO
Environment=FUGATES_DEV_READ_KEY_FILE=$CHAVE
Environment=R165AL_APPROVED_PASSFILE=$PASSFILE
Environment=FUGATES_DEV_READ_ROLE=$PAPEL_LEITURA
Environment=FUGATES_DEV_MM_SNAPSHOT_DIRECTORY=$MM_DIR
WorkingDirectory=$REL
ExecStart=/usr/bin/dotnet $REL/FugaTES.Callback.Http.dll --dev-unified-read-only
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
  chmod 0644 "$UNIDADES/$UNIDADE.service"
  echo "== unidade escrita, para voce conferir:"
  sed 's/^/      /' "$UNIDADES/$UNIDADE.service"

  systemctl daemon-reload
  systemctl enable "$UNIDADE" >/dev/null 2>&1 || true
  systemctl restart "$UNIDADE" || echo "   o systemd recusou subir $UNIDADE"
  sleep 4

  echo
  echo "== estado"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  echo "== a porta $PORTA_QAS esta servida?"
  if porta_livre "$PORTA_QAS"; then
    echo "   NAO. Veja o porque:  sudo journalctl -u $UNIDADE -n 40 --no-pager"
    CONCLUIDO=1; exit 1
  fi
  ss -lntp 2>/dev/null | awk -v P=":$PORTA_QAS$" '$4 ~ P' | sed 's/^/   /'
  echo
  echo "== a leitura do DEV continua intocada?"
  if porta_livre "$PORTA_DEV"; then echo "   a $PORTA_DEV nao esta servida (ela ja estava assim?)"
  else echo "   $PORTA_DEV continua servida"; fi

  echo
  echo "=============================================================="
  echo " FALTA VOCE - a chave tem de existir dos DOIS lados"
  echo "=============================================================="
  echo "  A chave precisa existir no Windows tambem. NAO a imprima na tela: um \"cat\" poe o"
  echo "  segredo no terminal, no scrollback e em qualquer lugar para onde a saida for colada."
  echo "  Transfira o ARQUIVO:"
  echo ""
  # O NOME DO USUARIO VAI RESOLVIDO, E NAO COMO "$SUDO_USER".
  #
  # Em 10/11/2026 estas duas linhas saiam com o literal "$SUDO_USER" para o operador colar - e
  # elas sao coladas no shell DELE, onde essa variavel nao existe: ela existe dentro do sudo, que
  # e onde ESTE script roda. O "install" entao lia o "-g" como nome de usuario e recusava com
  # "invalid user '-g'", erro que nao fala de variavel nenhuma. Linha para colar nao pode conter
  # variavel do ambiente de quem a imprimiu.
  #
  # O fallback existe para quando o script e chamado como root direto (sem sudo), em que
  # SUDO_USER nao esta definido: ai nao ha "usuario que chamou" e o dono do release serve, porque
  # e quem precisa ler o arquivo.
  DONO_COPIA="${SUDO_USER:-$(stat -c '%U' "$REL" 2>/dev/null || echo root)}"
  echo "     # aqui, uma copia legivel por voce, temporaria:"
  echo "     sudo install -m 0400 -o $DONO_COPIA -g $DONO_COPIA $CHAVE ~/leitura.key"
  echo ""
  echo "     # NO POWERSHELL DO WINDOWS, nao aqui - colada nesta maquina, o \"C:\" vira nome de"
  echo "     # host e o ssh responde \"Could not resolve hostname c\". A PASTA PRIMEIRO: o scp"
  echo "     # nao cria diretorio, e sem ele a falha e \"open local ...: No such file or"
  echo "     # directory\" - que parece ser do ARQUIVO remoto, e nao da pasta local."
  echo "     New-Item -ItemType Directory -Force 'C:\\Users\\TI\\AppData\\Local\\FugaTES\\$NOME' | Out-Null"
  echo "     scp $DONO_COPIA@192.168.17.40:~/leitura.key 'C:\\Users\\TI\\AppData\\Local\\FugaTES\\$NOME\\READ_API_KEY'"
  echo ""
  echo "     # SO DEPOIS DE O scp DIZER 100%, de volta aqui, para nao deixar copia. Apagar antes"
  echo "     # da chave chegar ao Windows obriga a refazer a copia - e e o que acontece se o"
  echo "     # scp falhar por falta da pasta acima."
  echo "     #"
  echo "     # COM sudo: a copia nasce 0400, e o shred"
  echo "     # precisa ESCREVER no arquivo antes de apaga-lo - sem sudo ele para em"
  echo "     # \"Permission denied\" e a copia da chave FICA no disco."
  echo "     sudo shred -u ~/leitura.key"
  echo ""
  echo "  O arquivo tem 64 bytes SEM quebra de linha - a API confere o tamanho, e um \\n faria 65."
  echo "  O scp preserva isso; copiar e colar nao necessariamente."
  echo ""
  echo "  Depois, no FugaTES.unified.json de C:\\FugaTES_$NOME:"
  echo "     \"ReadKeyFile\": o arquivo que voce acabou de criar"
  echo "     \"ApprovalReference\": \"$APROVACAO\""
  echo "     \"Tunnel\": { \"RemoteReadPort\": $PORTA_QAS }"
  CONCLUIDO=1
  ;;

reverter)
  printf 'Isto para e remove a API de leitura do %s. Escreva: REVERTER LEITURA\n> ' "$NOME"
  read -r r
  [ "$r" = "REVERTER LEITURA" ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }
  systemctl disable --now "$UNIDADE" >/dev/null 2>&1 || true
  rm -f "$UNIDADES/$UNIDADE.service"
  systemctl daemon-reload
  echo "Unidade removida. A chave em $CHAVE ficou - apague a mao se quiser."
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar|reverter}"
  CONCLUIDO=1; exit 1
  ;;
esac
