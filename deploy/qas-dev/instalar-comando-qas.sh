#!/usr/bin/env bash
# O SERVICO DE COMANDOS DE REENVIO de UM ambiente de qualidade.
#
# E ele que o botao "Reenviar" do desktop procura. Sem ele o botao fica clicavel e inerte: o
# cliente cai em somente-leitura e, ate 10/11/2026, nao dizia nem por que. O operador clicava
# todas as noites e ia criar o protocolo a mao no Postman.
#
# POR QUE ELE NAO EXISTIA NO QAS. A porta 18763 estava cravada em sete lugares do codigo e havia
# um servico so, o do DEV110. O desktop do QAS120 apontava, por construcao, para o servico do DEV:
# se passasse pelas guardas de perfil, reprocessaria contra o BANCO DO DEV110. O perfil do QAS120
# foi removido em 09/11/2026 justamente por isso. Agora a porta vem de ComandoRetryIngressos
# (QAS120 18766, QAS130 18767) e cada ambiente tem o seu servico.
#
# ELE SOBE COM A LISTA DE APROVACOES VAZIA, e isso e deliberado, nao meio caminho. Com "[]" o host
# bloqueia toda previa e todo comando ANTES de tocar o banco: nao compoe Npgsql, nao compoe worker,
# e o health reporta zero aprovacoes. O ganho imediato e o botao passar a conversar com um servico
# de verdade e receber resposta verdadeira, em vez de silencio. Autorizar a EXECUCAO de um reenvio
# e outro ato, com evidencia por integracao, e nao e este script que faz.
#
# O SID DO OPERADOR E PARAMETRO OBRIGATORIO. Ele e a identidade Windows que o servico aceita, e
# nao da para deduzir daqui. Copiar o do DEV seria dizer que a autorizacao de la vale aqui.
#
# NADA DO DEV110 E TOCADO: este script so escreve sob o diretorio do ambiente pedido e cria uma
# unidade com o nome dele.
#
# Uso:  sudo ./instalar-comando-qas.sh {conferir|aplicar|reverter} [AMB=QAS130] [SID=S-1-5-21-...]
set -euo pipefail

# AMB e SID como ARGUMENTO, pela mesma razao dos outros instaladores: com env_reset o sudo descarta
# variavel nao permitida, e se AMB nao atravessar o script trabalha no QAS120 em SILENCIO.
AMB="${AMB:-}"
SID="${SID:-}"
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*) AMB="${_a#AMB=}" ;;
    SID=*) SID="${_a#SID=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || {
  echo "Falta o $TABELA, que define o ambiente." >&2
  echo "Ele e enviado junto com os instaladores pelo Enviar-Servicos.ps1 - copie-o para a mesma" >&2
  echo "pasta deste script. Sem ele eu nao sei de qual ambiente e o servico." >&2
  exit 1
}
. "$TABELA"

REL_CB="${REL_CB:-/opt/fugates/releases/FugaTES.Callback.Http}"
ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
UNIDADE="$UNIDADE_COMANDO"
QAS_CB="${QAS_CB:-$UNIDADE_CB}"
PORTA="${PORTA:-$PORTA_COMANDO}"
DIR_CMD="$ENV_QAS/comando-retry"
PERFIL="$DIR_CMD/perfil.json"
CHAVE="$DIR_CMD/command.key"
APROVACOES="$DIR_CMD/approvals.json"
PASSFILE="${PASSFILE:-$ENV_QAS/pg.pass}"

# A marca que PROVA que o binario tem a porta por ambiente. Sem ela o release e anterior a
# 10/11/2026 e escutaria 18763 - a porta do DEV110 - mesmo com o perfil dizendo QAS120.
MARCA_PORTA='ACM_COMMAND_ENVIRONMENT_DATABASE_MISMATCH'

# O arquivo da unidade, com ":?" nas duas partes: se a tabela falhar em definir qualquer uma
# delas, o shell PARA aqui em vez de montar um caminho de topo e deixar um rm resolver depois.
ARQ_UNIDADE="${UNIDADES:?diretorio de unidades vazio}/${UNIDADE:?nome de unidade vazio}.service"

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

ativo()      { systemctl is-active "$1" 2>/dev/null || true; }
usuario_de() { systemctl show "$1" -p User --value 2>/dev/null; }
grupo_de()   { systemctl show "$1" -p Group --value 2>/dev/null; }

# O release do receptor do ambiente: o servico de comandos e o MESMO binario, com outro argumento.
release_do_qas() {
  systemctl show "$QAS_CB" -p ExecStart --value 2>/dev/null \
    | sed -n "s#.*\($REL_CB/[^/ ]*\)/FugaTES.Callback.Http.dll.*#\1#p" | head -1
}

# A PORTA, IGNORANDO A PROPRIA UNIDADE. Em 06/11/2026 a guarda equivalente do instalador da
# leitura tornou o aplicar impossivel de repetir: a porta estava ocupada pela unidade que ele
# mesmo gerencia, e ele mandava escolher outra porta.
porta_de_terceiro() {
  local dono pid
  dono="$(ss -lntp 2>/dev/null | awk -v P=":$PORTA$" '$4 ~ P {print $NF}' | head -1)"
  [ -n "$dono" ] || return 1
  if [ "$(ativo "$UNIDADE")" = active ]; then
    pid="$(systemctl show "$UNIDADE" -p MainPID --value 2>/dev/null || true)"
    case "$dono" in *"pid=$pid,"*) return 1 ;; esac
  fi
  echo "$dono"
}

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
  echo "AVISO: ha release mais novo extraido para o $NOME, e NAO e o que este servico vai usar."
  echo "   vai usar ..... $atual"
  echo "                  (vem do ExecStart do $QAS_CB - o comando segue o receptor)"
  echo "   mais novo .... $REL_CB/$novo"
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE - $NOME"
  echo "=============================================================="
  printf '  %-34s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  printf '  %-34s %s\n' "porta deste ambiente" "$PORTA"
  dono="$(porta_de_terceiro || true)"
  if [ -n "$dono" ]; then printf '  %-34s OCUPADA por %s\n' "a porta $PORTA" "$dono"
  else printf '  %-34s livre (ou e a propria unidade)\n' "a porta $PORTA"; fi
  echo
  echo "o release do receptor do $NOME (o comando usa o MESMO binario):"
  r="$(release_do_qas)"
  if [ -n "$r" ]; then
    echo "   $r"
    avisa_release_mais_novo "$r"
    if [ -f "$r/FugaTES.Callback.Http.dll" ]; then
      if [ "$(tr -d '\0' < "$r/FugaTES.Callback.Http.dll" | grep -c "$MARCA_PORTA" || true)" != 0 ]; then
        echo "   marca ...... $MARCA_PORTA presente (porta por ambiente)"
      else
        echo "   marca ...... $MARCA_PORTA AUSENTE - release anterior a 10/11/2026."
        echo "                Ele escutaria 18763, a porta do DEV110, mesmo declarando o $NOME."
      fi
    fi
  else
    echo "   NAO ACHEI - o $QAS_CB esta no ar?"
  fi
  echo
  echo "o que falta:"
  if [ -f "$PASSFILE" ]; then echo "   passfile .......... presente"; else echo "   passfile .......... AUSENTE ($PASSFILE)"; fi
  if [ -f "$CHAVE" ]; then echo "   credencial ........ ja existe (nao sera regerada)"; else echo "   credencial ........ sera gerada pelo aplicar"; fi
  if [ -f "$APROVACOES" ]; then echo "   aprovacoes ........ $(tr -d ' \n' < "$APROVACOES")"; else echo "   aprovacoes ........ serao criadas como [] (bloqueia tudo, de proposito)"; fi
  if [ -n "$SID" ]; then echo "   SID do operador ... informado"; else echo "   SID do operador ... FALTA (parametro SID= no aplicar)"; fi
  echo
  echo "Nada foi alterado."
  CONCLUIDO=1
  ;;

aplicar)
  # O SID E SEU, E NAO TEM PADRAO. No Windows, em PowerShell:  whoami /user
  case "$SID" in
    S-1-5-21-*-*-*-*) ;;
    *) echo "Falta o SID do operador Windows, e ele nao tem padrao: copiar o do DEV110 seria"
       echo "dizer que a autorizacao de la vale aqui."
       echo
       echo "No Windows, em PowerShell, o comando que imprime o seu:"
       echo "   whoami /user"
       echo
       echo "Depois, com aquele valor no lugar deste de exemplo:"
       echo "   sudo $0 aplicar AMB=$NOME SID=S-1-5-21-0-0-0-0"
       echo "Nada foi alterado."
       CONCLUIDO=1; exit 1 ;;
  esac

  REL="$(release_do_qas)"
  [ -n "$REL" ] || { echo "Nao achei o release do $QAS_CB. Ele esta no ar? Nada foi alterado."; CONCLUIDO=1; exit 1; }
  DLL="$REL/FugaTES.Callback.Http.dll"
  [ -f "$DLL" ] || { echo "Binario ausente: $DLL. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  BASE="$REL/appsettings.json"
  [ -f "$BASE" ] || { echo "Nao achei o $BASE, que e a configuracao base do host. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== binario: $DLL"
  avisa_release_mais_novo "$REL"

  # A MARCA, ANTES DE CRIAR QUALQUER COISA. Release sem ela escuta 18763 e o servico deste
  # ambiente subiria na porta do DEV110 - ou falharia por ela estar ocupada, dizendo "address
  # already in use", que ninguem le como "este binario nao conhece o meu ambiente".
  if [ "$(tr -d '\0' < "$DLL" | grep -c "$MARCA_PORTA" || true)" = 0 ]; then
    echo "O release em $REL NAO tem a marca $MARCA_PORTA: e anterior a 10/11/2026 e escutaria"
    echo "18763, a porta do DEV110. Publique o pacote novo do receptor primeiro. Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== o release conhece a porta por ambiente"

  dono="$(porta_de_terceiro || true)"
  [ -z "$dono" ] || { echo "A porta $PORTA esta ocupada por $dono, que nao e o $UNIDADE. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== porta $PORTA livre"

  U="$(usuario_de "$QAS_CB")"; [ -n "$U" ] || U=fugates-http
  G="$(grupo_de "$QAS_CB")";   [ -n "$G" ] || G="$U"
  echo "== usuario do servico lido do $QAS_CB: $U:$G"

  [ -f "$PASSFILE" ] || { echo "Passfile ausente: $PASSFILE. Nada foi alterado."; CONCLUIDO=1; exit 1; }

  # Os arquivos privados: 0400 e DONO DO SERVICO.
  #
  # Dono root com 0400 seria ILEGIVEL para o servico - o host exige modo 0600/0400 E dono root ou
  # o UID efetivo, e ele roda como $U. O diretorio e root:$U 0750: o grupo atravessa, e nem grupo
  # nem outros gravam, que e o que a guarda de ancestrais exige.
  install -d -m 0750 -o root -g "$U" "$DIR_CMD"

  if [ -f "$CHAVE" ]; then
    echo "== credencial preservada: $CHAVE"
  else
    # 64 hex MAIUSCULOS: o servidor aceita qualquer caixa, mas a comparacao com o desktop e byte a
    # byte, e a convencao deste repositorio para hash e credencial e maiuscula.
    openssl rand -hex 32 | tr 'a-f' 'A-F' > "$CHAVE"
    chmod 0400 "$CHAVE"; chown "$U:$G" "$CHAVE"
    echo "== credencial gerada: $CHAVE (64 hex, 0400, dono $U)"
  fi

  if [ -f "$APROVACOES" ]; then
    echo "== aprovacoes preservadas: $(tr -d ' \n' < "$APROVACOES")"
  else
    printf '[]\n' > "$APROVACOES"
    chmod 0400 "$APROVACOES"; chown "$U:$G" "$APROVACOES"
    echo "== aprovacoes criadas como [] - o servico sobe e BLOQUEIA tudo antes de tocar o banco"
  fi

  # O perfil. Chaves camelCase, e chave desconhecida e RECUSADA pelo host: nada de campo extra.
  # "ambiente" e o que decide a porta, e o host confere o par contra o banco do runtime.
  {
    printf '{\n'
    printf '  "ambiente": "%s",\n' "$NOME"
    printf '  "baseConfigurationFile": "%s",\n' "$BASE"
    printf '  "credentialFile": "%s",\n' "$CHAVE"
    printf '  "approvalsFile": "%s",\n' "$APROVACOES"
    printf '  "passfile": "%s",\n' "$PASSFILE"
    printf '  "operatorSid": "%s",\n' "$SID"
    printf '  "workerIdentity": "acm-manual-retry-%s-dedicated"\n' "$SUF_ROTA"
    printf '}\n'
  } > "$PERFIL"
  chmod 0400 "$PERFIL"; chown "$U:$G" "$PERFIL"
  echo "== perfil escrito: $PERFIL"

  {
    printf '[Unit]\n'
    printf 'Description=FugaTES - comandos de reenvio ACM, ambiente %s (porta %s)\n' "$NOME" "$PORTA"
    printf 'After=network-online.target postgresql.service\n'
    printf 'Wants=network-online.target\n\n'
    printf '[Service]\n'
    printf 'Type=simple\n'
    printf 'User=%s\n' "$U"
    printf 'Group=%s\n' "$G"
    printf 'NoNewPrivileges=true\n'
    printf 'PrivateTmp=true\n'
    printf 'ProtectHome=true\n'
    printf 'ProtectSystem=strict\n'
    printf 'UMask=0077\n'
    printf 'StandardOutput=journal\n'
    printf 'StandardError=journal\n'
    printf 'Environment=FUGATES_ACM_MANUAL_RETRY_PROFILE=%s\n' "$PERFIL"
    printf 'WorkingDirectory=%s\n' "$REL"
    printf 'ExecStart=/usr/bin/dotnet %s --acm-manual-retry-command\n' "$DLL"
    printf 'Restart=on-failure\n'
    printf 'RestartSec=10\n'
    printf 'SyslogIdentifier=fugates-comando-%s\n\n' "$SUF_ROTA"
    printf '[Install]\n'
    printf 'WantedBy=multi-user.target\n'
  } > "$ARQ_UNIDADE"
  echo "== unidade escrita, para voce conferir:"
  sed 's/^/      /' "$ARQ_UNIDADE"

  systemctl daemon-reload
  systemctl enable "$UNIDADE" >/dev/null 2>&1 || true
  # ENABLE --NOW NAO REINICIA UNIDADE QUE JA ESTA NO AR, e um aplicar repetido deixaria o processo
  # velho rodando com o perfil antigo. Custou um ciclo em 06/11/2026.
  systemctl restart "$UNIDADE"
  sleep 2

  echo
  echo "== estado"
  printf '  %-34s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  echo "== a porta $PORTA esta servida?"
  if ss -lnt 2>/dev/null | grep -q "127.0.0.1:$PORTA "; then
    ss -lntp 2>/dev/null | awk -v P=":$PORTA$" '$4 ~ P {print "   "$0}'
  else
    echo "   NAO. Veja o porque:  sudo journalctl -u $UNIDADE -n 40 --no-pager"
    echo "   (sem filtro de prioridade: o .NET escreve no stdout e o journal registra como info)"
    CONCLUIDO=1; exit 1
  fi
  echo "== o servico de comandos do DEV110 continua intocado?"
  printf '  %-34s %s\n' "fugates-acm-manual-retry" "$(ativo fugates-acm-manual-retry)"
  echo
  echo "NAO CONFERI O /health, e isso e deliberado: ele e autenticado, e passar o Bearer num curl"
  echo "poria a credencial na linha de comando - legivel em /proc por qualquer processo do mesmo"
  echo "usuario. O listener de pe com a unidade ativa e o que este script pode provar sem vazar."

  echo
  echo "=============================================================="
  echo " FALTA VOCE - a credencial tem de existir nos DOIS lados"
  echo "=============================================================="
  echo "  O desktop precisa da MESMA credencial e de um perfil apontando para a porta $PORTA."
  echo "  NAO imprima a credencial na tela: um \"cat\" poe o segredo no terminal, no scrollback e"
  echo "  em qualquer lugar para onde a saida for colada. Transfira o ARQUIVO."
  echo
  echo "     # aqui, uma copia legivel por voce, temporaria:"
  echo "     sudo install -m 0400 -o ${SUDO_USER:-michael} -g ${SUDO_USER:-michael} $CHAVE ~/command.key"
  echo
  echo "     # NO POWERSHELL DO WINDOWS, nao aqui - colada nesta maquina, o \"C:\" vira nome de"
  echo "     # host e o ssh responde \"Could not resolve hostname c\". A PASTA PRIMEIRO: o scp nao"
  echo "     # cria diretorio, e sem ela a falha parece ser do arquivo remoto."
  echo "     New-Item -ItemType Directory -Force 'C:\\Users\\TI\\AppData\\Local\\FugaTES\\$NOME' | Out-Null"
  echo "     scp ${SUDO_USER:-michael}@192.168.17.40:~/command.key 'C:\\Users\\TI\\AppData\\Local\\FugaTES\\$NOME\\COMMAND_KEY'"
  echo
  echo "     # SO DEPOIS DE O scp DIZER 100%, de volta aqui. COM sudo: a copia nasce 0400 e o"
  echo "     # shred precisa ESCREVER antes de apagar - sem sudo ele para em Permission denied e a"
  echo "     # copia da credencial FICA no disco."
  echo "     sudo shred -u ~/command.key"
  echo
  echo "  E o FugaTES.retry-command.json do desktop do $NOME, que este script NAO gera: ele precisa"
  echo "  de RemoteCommandPort=$PORTA, do SID informado aqui e do caminho da credencial no Windows."
  echo "  Me diga quando a credencial estiver la e eu monto esse arquivo com voce."
  echo
  echo "  LEMBRE: as aprovacoes estao em []. O botao vai CONVERSAR com o servico e receber resposta"
  echo "  de verdade, mas nenhum reenvio e autorizado a executar ainda - isso e outro ato, com"
  echo "  evidencia por integracao."
  CONCLUIDO=1
  ;;

reverter)
  if [ -f "$ARQ_UNIDADE" ]; then
    systemctl disable --now "$UNIDADE" >/dev/null 2>&1 || true
    rm -f -- "$ARQ_UNIDADE"
    systemctl daemon-reload
    echo "== unidade $UNIDADE removida"
  else
    echo "== nao havia unidade $UNIDADE"
  fi
  # O DIRETORIO FICA. A credencial e o perfil sao seus, e apagar segredo que pode estar em uso do
  # outro lado nao e coisa que script faz sozinho.
  echo "== $DIR_CMD preservado (credencial, aprovacoes e perfil continuam la)"
  echo "   Para remover a credencial, voce decide:  sudo shred -u $CHAVE"
  echo "== o DEV110 nao foi tocado"
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar|reverter} [AMB=QAS130] [SID=S-1-5-21-...]"
  CONCLUIDO=1; exit 1 ;;

esac
