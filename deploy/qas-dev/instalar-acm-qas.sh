#!/usr/bin/env bash
#
# O MOTOR ACM DO QAS120. Cria fugates-acm-motor-qas ao lado de fugates-acm-motor-dev, sem tocar
# nele. O binario e o MESMO: o ambiente vem do par SAP, como em HostIntegracaoComposition.cs:95
# (ambientesAceitos: [AcmEnvironmentBinding.Banco(configuration)]).
#
# POR QUE UM ARQUIVO DE AMBIENTE SO. O motor do DEV tem nove EnvironmentFile espalhados em tres
# drop-ins empilhados, e o ultimo vence. Reproduzir essa pilha no QAS seria copiar o historico em
# vez do estado: qualquer chave corrigida num drop-in posterior voltaria ao valor velho. Aqui o
# QAS nasce com UM arquivo, montado a partir das CHAVES que o DEV usa hoje, com os valores
# EFETIVOS - o que o systemd realmente entrega ao processo.
#
# NENHUM SEGREDO E IMPRESSO. Do DEV saem os NOMES das chaves; o valor vai de disco para disco,
# root para root, sem passar pela tela.
#
# A TRAVA DO ESCOPO E DE DESPACHO EXTERNO, NAO DE CONFIGURACAO. O ExecStartPre do DEV existe
# porque, sem contrato no escopo piloto, o motor despacharia QUALQUER integracao pendente ao
# CloudPrix. Copiar o numero de contrato do DEV faria o QAS120 despachar com o escopo do outro
# ambiente - o mesmo erro da assinatura Guardian no MM, e tambem invisivel no journal: a
# integracao SAI. Por isso o numero fica como marcador e o aplicar RECUSA se for igual ao do DEV.
#
# Uso:  sudo ./instalar-acm-qas.sh {conferir|preparar|aplicar|reverter}

set -euo pipefail

ENV_QAS="${ENV_QAS:-/etc/fugates/qas120}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
ENV_ACM="$ENV_QAS/acm-motor.env"
PASSFILE="$ENV_QAS/pg.pass"

DEV_ACM="${DEV_ACM:-fugates-acm-motor-dev}"
UNIDADE="${UNIDADE:-fugates-acm-motor-qas}"
QAS_MT="${QAS_MT:-fugates-sd-protocolo-qas}"

SAP_QAS_URL='https://vhfufqs4ci.sap.fugacouros.com.br:44300'
SAP_QAS_CLI='120'
BANCO_QAS='fugates_qas'
PAPEL_ACM='fugates_qas_acm_app'
MARCADOR='PREENCHA_O_CONTRATO_DO_QAS120'

# MOTOR_MODO_AUTOMATICO=1 satisfaz a trava SEM contrato nenhum: o motor passa a despachar tudo.
# Herdar isso do DEV seria ligar o despacho irrestrito no QAS por omissao.
AUTOMATICO="${AUTOMATICO:-0}"
case "$AUTOMATICO" in 0|1) ;; *) echo "AUTOMATICO aceita 0 ou 1."; exit 1 ;; esac

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

ativo()      { systemctl is-active "$1" 2>/dev/null || true; }
usuario_de() { systemctl show "$1" -p User --value 2>/dev/null; }
tipo_de()    { systemctl show "$1" -p Type --value 2>/dev/null; }
dir_de()     { systemctl show "$1" -p WorkingDirectory --value 2>/dev/null; }

arquivos_de() { systemctl show "$1" -p EnvironmentFiles --value 2>/dev/null | tr ' ' '\n' | grep -E '^/' || true; }

# As CHAVES que o DEV usa hoje, sem nenhum valor.
chaves_de() {
  arquivos_de "$1" | while read -r f; do
    [ -f "$f" ] || continue
    grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$f" 2>/dev/null | tr -d ' =' || true
  done | sort -u
}

# O valor EFETIVO de uma chave: os EnvironmentFile entram em ordem e a ultima definicao vence.
# Ler o primeiro que casa daria o valor velho de qualquer chave corrigida num drop-in posterior.
valor_efetivo() {
  local u="$1" k="$2" achado="" f v
  while read -r f; do
    [ -f "$f" ] || continue
    v="$( { grep -E "^[[:space:]]*${k}=" "$f" 2>/dev/null | tail -1 | cut -d= -f2-; } || true )"
    [ -n "$v" ] && achado="$v"
  done <<< "$(arquivos_de "$u")"
  printf '%s' "$achado"
}

# O ExecStart efetivo, para o QAS nascer com os MESMOS argumentos. Nao adivinhar: o DEV tem tres
# drop-ins que resetam ExecStart, e so o ultimo vale.
argv_de() {
  systemctl show "$1" -p ExecStart --value 2>/dev/null \
    | sed -n 's/.*argv\[\]=\(.*\) ; ignore_errors.*/\1/p' | head -1
}

# As chaves que NAO se herdam: elas dizem qual e o ambiente, e herdar seria dizer DEV.
# As chaves que dizem QUAL E O AMBIENTE. Herdar seria dizer DEV.
proprias() {
  printf '%s\n' ConnectionStrings__FugaTES Sap__BaseUrl Sap__SapClient \
    MotorIntegracao__AcmPilotNumeroContrato MOTOR_MODO_AUTOMATICO
}

# AS CHAVES QUE SAO ATESTADO OU CREDENCIAL, E QUE NAO SE COPIAM.
#
# Em 07/11/2026 eu herdei as 80 chaves do DEV em bloco e entre elas vinham Guardian__Signature,
# AuthorizationReference, ExecutionAuthorized, CallbackUrl e uns vinte campos *Evidence,
# *Approved e *Verified. Duas consequencias, nenhuma visivel no journal:
#
#  - a assinatura do DEV faz o QAS120 ASSINAR COMO O DEV no Guardian - o mesmo erro que a chave
#    MASTERDATA do motor MM existe para evitar, repetido por heranca em bloco;
#  - um campo de atestado AFIRMA que uma aprovacao foi concedida e contra qual ambiente a prova
#    foi feita. Copia-lo para o QAS120 afirma uma autorizacao que ninguem deu ao QAS120. Trocar
#    esse campo muda a EVIDENCIA, nao o fato.
#
# O casamento e por NOME, de proposito: chave nova que termine em Evidence, Approved, Verified,
# Authorized ou AuthorizationReference cai aqui sozinha, sem eu precisar lembrar de inclui-la.
atestado() {
  case "$1" in
    # Evidence casa por CONTER, nao por terminar: AcmR57__Normal__ApprovedPartnerMappings__0__
    # EvidenceReference termina em "Reference", e com o padrao *Evidence ela escapou e foi
    # copiada com o valor do DEV. Sao seis chaves assim no motor do DEV.
    *Evidence*) return 0 ;;
    # Approved, Verified e Authorized casam por TERMINAR, de proposito: assim pegam os booleanos
    # de atestado (SapContractCopiedVerbatimApproved, SourceAllowlistVerified) sem pegar
    # ApprovedPartnerMappings__0__Centro, que e dado de configuracao e nao afirmacao.
    *Approved|*Verified|*Authorized|*AuthorizationReference) return 0 ;;
    *Signature|*SignatureId) return 0 ;;
    Guardian__Email|Guardian__Password) return 0 ;;
    # A rota de retorno e o ambiente do vinculo: o CallbackBinding__Environment DIZ contra qual
    # ambiente o vinculo vale, e o CallbackUrl do DEV faria o Guardian devolver na rota do DEV.
    *CallbackUrl|*CallbackBinding__Url|*SourceCidr|*CallbackBinding__Environment) return 0 ;;
    # Estas LIGAM validacoes que dependem de uma assinatura - e a assinatura do DEV nao vem.
    # Herdar "true" aqui com a assinatura em branco faz o motor recusar a partida, do mesmo jeito
    # que MasterdataValidationEnabled=true fez no motor MM em 06/11/2026.
    *ValidationEnabled) return 0 ;;
    *) return 1 ;;
  esac
}

# Chaves que SE HERDAM mas que voce deve olhar: elas nao afirmam aprovacao, mas dizem em que
# centro, material e parceiro o motor opera - e o do QAS pode nao ser o do DEV.
revisar() {
  case "$1" in
    *__Centro|*__Centros__*|*__SapMaterial|*__SapPartnerId|*__GuardianCode|*__IdAgenda) return 0 ;;
    *) return 1 ;;
  esac
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")  usuario $(usuario_de "$DEV_ACM")  (o do DEV, nao sera tocado)"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE" || echo 'nao existe')"
  echo
  echo "o motor do DEV roda de:"
  echo "   Type=$(tipo_de "$DEV_ACM")   WorkingDirectory=$(dir_de "$DEV_ACM")"
  echo
  echo "os EnvironmentFile do DEV, na ordem que o systemd aplica:"
  arquivos_de "$DEV_ACM" | sed 's/^/   /'
  echo
  n="$(chaves_de "$DEV_ACM" | grep -c . || true)"
  echo "chaves de ambiente que o motor do DEV usa: $n  (NOMES, nunca valores)"
  chaves_de "$DEV_ACM" | sed 's/^/   /'
  echo
  echo "destas, as que o QAS NAO herda (elas dizem qual e o ambiente):"
  proprias | while read -r k; do
    if chaves_de "$DEV_ACM" | grep -qx "$k"; then echo "   $k   (o DEV define; o QAS define a sua)"
    else echo "   $k   (o DEV nao define)"; fi
  done
  echo
  echo "o que o QAS ja tem:"
  echo "   $ENV_ACM ... $([ -f "$ENV_ACM" ] && echo 'ja existe' || echo 'FALTA - rode preparar')"
  echo "   $PASSFILE ... $([ -f "$PASSFILE" ] && echo 'presente' || echo 'FALTA')"
  if [ -f "$PASSFILE" ]; then
    if grep -q ":${PAPEL_ACM}:" "$PASSFILE"; then echo "   linha do $PAPEL_ACM no passfile ... presente"
    else echo "   linha do $PAPEL_ACM no passfile ... FALTA"; fi
  fi
  if [ "$AUTOMATICO" = 1 ]; then
    echo "   AUTOMATICO ........................ 1  (despacho IRRESTRITO, sem escopo de contrato)"
  else
    echo "   AUTOMATICO ........................ 0  (desligado, o padrao)"
  fi
  CONCLUIDO=1
  ;;

preparar)
  [ "$(ativo "$DEV_ACM")" = active ] || { echo "O $DEV_ACM nao esta ativo: nao da para ler o ambiente efetivo dele. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  U="$(usuario_de "$QAS_MT")"; [ -n "$U" ] || U=fugates-http
  install -d -m 0750 "$ENV_QAS"; chown root:"$U" "$ENV_QAS" 2>/dev/null || true

  if [ -f "$ENV_ACM" ]; then
    echo "== $ENV_ACM ja existe, preservado (apague-o para eu remontar)"
  else
    herdadas=0; vazias=""; atestados=0; lista_at=""; lista_rev=""
    umask 027
    {
      echo "# Ambiente do motor ACM do QAS120. Montado a partir das CHAVES do $DEV_ACM, com os"
      echo "# valores EFETIVOS - nao a pilha de drop-ins do DEV."
      echo "#"
      echo "# A linha a preencher e sua: o numero de contrato do escopo piloto do QAS120."
    } > "$ENV_ACM"
    while read -r k; do
      [ -n "$k" ] || continue
      if proprias | grep -qx "$k"; then continue; fi
      if atestado "$k"; then
        printf '%s=%s\n' "$k" "$MARCADOR" >> "$ENV_ACM"
        atestados=$((atestados+1)); lista_at="$lista_at $k"
        continue
      fi
      v="$(valor_efetivo "$DEV_ACM" "$k")"
      if [ -z "$v" ]; then vazias="$vazias $k"; continue; fi
      printf '%s=%s\n' "$k" "$v" >> "$ENV_ACM"
      herdadas=$((herdadas+1))
      revisar "$k" && lista_rev="$lista_rev $k"
    done < <(chaves_de "$DEV_ACM")

    {
      echo ""
      echo "# ---- as do QAS120, trocadas de proposito ----"
      echo "ConnectionStrings__FugaTES=Host=127.0.0.1;Port=5433;Database=$BANCO_QAS;Username=$PAPEL_ACM;Search Path=fugates;Passfile=$PASSFILE;Enlist=false;Include Error Detail=false;Timeout=5;Command Timeout=15;Application Name=FugaTES.ACM.QAS120"
      echo "Sap__BaseUrl=$SAP_QAS_URL"
      echo "Sap__SapClient=$SAP_QAS_CLI"
      echo ""
      echo "# ---- A TRAVA DE DESPACHO: ela e sua ----"
      echo "# Sem contrato aqui, o motor despacharia QUALQUER integracao pendente ao CloudPrix."
      echo "# NAO repita o numero do DEV: o QAS despacharia com o escopo do outro ambiente, e isso"
      echo "# nao aparece no journal - a integracao SAI. O aplicar recusa se for igual ao do DEV."
      echo "MotorIntegracao__AcmPilotNumeroContrato=$MARCADOR"
    } >> "$ENV_ACM"
    if [ "$AUTOMATICO" = 1 ]; then
      echo "MOTOR_MODO_AUTOMATICO=1" >> "$ENV_ACM"
    fi
    chmod 0640 "$ENV_ACM"; chown root:"$U" "$ENV_ACM" 2>/dev/null || true
    echo "== $ENV_ACM criado: $herdadas chaves herdadas do DEV, 3 trocadas do ambiente,"
    echo "   $atestados de atestado ou credencial NAO copiadas, e o contrato do escopo"
    [ -n "$vazias" ] && echo "   chaves que o DEV declara VAZIAS, nao copiadas:$vazias"
    if [ -n "$lista_at" ]; then
      echo
      echo "   NAO COPIEI ESTAS - elas afirmam uma aprovacao, ou sao credencial do Guardian do DEV."
      echo "   Copiar a assinatura faria o QAS120 assinar COMO o DEV; copiar um campo de evidencia"
      echo "   afirmaria uma autorizacao que ninguem deu ao QAS120:"
      for k in $lista_at; do echo "      $k"; done
    fi
    if [ -n "$lista_rev" ]; then
      echo
      echo "   ESTAS EU HERDEI, mas OLHE: elas dizem em que centro, material e parceiro o motor"
      echo "   opera, e o do QAS pode nao ser o do DEV:"
      for k in $lista_rev; do echo "      $k"; done
    fi
  fi

  echo
  echo "=============================================================="
  echo " FALTA VOCE PREENCHER"
  echo "=============================================================="
  echo "  sudo nano $ENV_ACM"
  echo
  pend="$(grep -cE "^[A-Za-z_][A-Za-z0-9_]*=$MARCADOR$" "$ENV_ACM" || true)"
  echo "  Sao $pend linhas marcadas com $MARCADOR."
  echo "  Uma e o contrato do escopo piloto; as outras sao atestado ou credencial, e cada uma"
  echo "  precisa do valor DO QAS120 - nao o do DEV. Para localiza-las:"
  echo "     sudo grep -n $MARCADOR $ENV_ACM"
  echo
  echo "  Uma validacao que voce nao for usar no QAS recebe false, nao o valor do DEV."
  echo
  if ! grep -q ":${PAPEL_ACM}:" "$PASSFILE" 2>/dev/null; then
    echo "  E a senha do $PAPEL_ACM no passfile. Cole SO a linha abaixo, digite a senha, e espere"
    echo "  o prompt voltar antes de colar qualquer outra coisa:"
    echo
    echo "     read -rs -p 'senha: ' S && printf '127.0.0.1:5433:$BANCO_QAS:$PAPEL_ACM:%s\\n' \"\$S\" | sudo tee -a $PASSFILE > /dev/null; unset S"
    echo
  fi
  echo "  Depois:  sudo $0 aplicar"
  CONCLUIDO=1
  ;;

aplicar)
  [ -f "$ENV_ACM" ] || { echo "Rode preparar primeiro. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  U="$(usuario_de "$QAS_MT")"; [ -n "$U" ] || U=fugates-http

  # Marcador apenas em linha de CHAVE: a minha propria explicacao contem a palavra, e em
  # 06/11/2026 uma guarda igual a esta casou com o COMENTARIO e nunca deixava o aplicar passar.
  if grep -E '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$ENV_ACM" | grep -q "$MARCADOR"; then
    echo "Ainda ha marcador de preenchimento em $ENV_ACM, nestas chaves:"
    grep -E '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$ENV_ACM" | grep "$MARCADOR" | cut -d= -f1 | sed 's/^/   /'
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi
  echo "== ambiente preenchido"

  # O par (banco, papel) junto: papel no PostgreSQL e do CLUSTER, nao do banco, entao conferir um
  # sem o outro deixaria passar o banco do QAS com o papel do DEV.
  cs="$(grep -E '^ConnectionStrings__FugaTES=' "$ENV_ACM" | tail -1 | cut -d= -f2-)"
  for exigido in "Database=$BANCO_QAS" "Username=$PAPEL_ACM" "Port=5433" "Search Path=fugates" "Passfile=$PASSFILE" "Enlist=false"; do
    case "$cs" in
      *"$exigido"*) ;;
      *) echo "A cadeia de conexao nao tem: $exigido"; echo "Nada foi alterado."; CONCLUIDO=1; exit 1 ;;
    esac
  done
  echo "== o par (banco, papel), a porta e o passfile sao do QAS120"

  grep -qx "Sap__BaseUrl=$SAP_QAS_URL" "$ENV_ACM" || { echo "Sap__BaseUrl nao e a do QAS120. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  grep -qx "Sap__SapClient=$SAP_QAS_CLI" "$ENV_ACM" || { echo "Sap__SapClient nao e $SAP_QAS_CLI. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== o par SAP e (QAS120, client $SAP_QAS_CLI)"

  # A trava de despacho, conferida contra o DEV.
  contrato="$(grep -E '^MotorIntegracao__AcmPilotNumeroContrato=' "$ENV_ACM" | tail -1 | cut -d= -f2-)"
  case "$contrato" in
    ''|*[!0-9]*) echo "MotorIntegracao__AcmPilotNumeroContrato tem de ser um numero. Nada foi alterado."; CONCLUIDO=1; exit 1 ;;
  esac
  contrato_dev="$(valor_efetivo "$DEV_ACM" MotorIntegracao__AcmPilotNumeroContrato)"
  if [ -n "$contrato_dev" ] && [ "$contrato" = "$contrato_dev" ]; then
    echo "O contrato do escopo piloto e o MESMO do DEV110."
    echo "O QAS120 despacharia ao CloudPrix com o escopo do outro ambiente, e isso nao aparece no"
    echo "journal: a integracao SAI. Peca um contrato piloto do QAS120."
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi
  echo "== o escopo piloto e proprio do QAS120, diferente do DEV"

  if grep -qE '^MOTOR_MODO_AUTOMATICO=1' "$ENV_ACM" && [ "$AUTOMATICO" != 1 ]; then
    echo "$ENV_ACM tem MOTOR_MODO_AUTOMATICO=1, que satisfaz a trava SEM escopo de contrato:"
    echo "o motor passaria a despachar TUDO. Se e o que voce quer, rode com AUTOMATICO=1."
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi

  # O passfile: o libpq IGNORA em silencio se estiver mais aberto que 600, e usa a PRIMEIRA linha
  # que casa - linha repetida para o mesmo papel e ambiguidade, nao redundancia.
  [ -f "$PASSFILE" ] || { echo "$PASSFILE nao existe. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  [ "$(stat -c %a "$PASSFILE")" = 600 ] || { echo "$PASSFILE nao esta em modo 600; o libpq o ignoraria em silencio. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  rep="$(grep -c ":${PAPEL_ACM}:" "$PASSFILE" || true)"
  [ "$rep" = 1 ] || { echo "$PASSFILE tem $rep linhas para $PAPEL_ACM; o libpq usa a primeira. Deixe uma. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  sudo -u "$U" test -r "$PASSFILE" 2>/dev/null || { echo "O usuario $U nao consegue ler $PASSFILE - confira a travessia de $ENV_QAS. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== passfile em modo 600, com uma linha do $PAPEL_ACM, e o servico consegue le-la"

  # O release: o do DEV, lido sem copia. Nao adivinhar o caminho - os tres drop-ins do DEV
  # resetam WorkingDirectory e ExecStart, e so o efetivo vale.
  REL="$(dir_de "$DEV_ACM")"
  { [ -n "$REL" ] && [ -d "$REL" ]; } || { echo "Nao achei o WorkingDirectory efetivo do $DEV_ACM. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  ARGV="$(argv_de "$DEV_ACM")"
  [ -n "$ARGV" ] || { echo "Nao achei o ExecStart efetivo do $DEV_ACM. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  primeiro="$(printf '%s' "$ARGV" | awk '{print $1}')"
  [ -x "$primeiro" ] || { echo "O executavel do ExecStart ($primeiro) nao e executavel. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== release do DEV lido sem copia: $REL"

  # A unidade e montada num rascunho e so entra em /etc/systemd/system depois da guarda abaixo.
  # Nao instalo um segundo trap EXIT aqui: ele SUBSTITUIRIA o que imprime o "INTERROMPIDO", e eu
  # perderia justamente o diagnostico de quando algo falha no meio.
  RASCUNHO="$(mktemp)"

  TIPO="$(tipo_de "$DEV_ACM")"; [ -n "$TIPO" ] || TIPO=simple

  {
    echo "[Unit]"
    echo "Description=FugaTES ACM - motor de integracao, ambiente QAS120"
    echo "After=network-online.target postgresql.service"
    echo "Wants=network-online.target"
    echo ""
    echo "[Service]"
    echo "Type=$TIPO"
    echo "User=$U"
    echo "Group=$U"
    echo "WorkingDirectory=$REL"
    echo "EnvironmentFile=$ENV_ACM"
    echo "Environment=DOTNET_EnableDiagnostics=0"
    echo "Environment=DOTNET_CLI_TELEMETRY_OPTOUT=1"
    echo "Environment=ASPNETCORE_ENVIRONMENT=Production"
    echo "Environment=FUGATES_INTEGRATION_WORKER_ENABLED=true"
    echo "# A MESMA TRAVA DA UNIDADE DO DEV, e aqui ela confere o arquivo do QAS. Sem contrato no"
    echo "# escopo piloto o motor despacharia qualquer integracao pendente ao CloudPrix, inclusive"
    echo "# se alguem der systemctl start direto, sem passar por este script."
    echo "ExecStartPre=/bin/sh -c 'grep -qE \"^MotorIntegracao__AcmPilotNumeroContrato=[0-9]+|^MOTOR_MODO_AUTOMATICO=1\" $ENV_ACM'"
    echo "ExecStart=$ARGV"
    echo "Restart=no"
    echo "TimeoutStopSec=45"
    echo "KillMode=control-group"
    echo "NoNewPrivileges=true"
    echo "PrivateTmp=true"
    echo "ProtectSystem=strict"
    echo "ProtectHome=true"
    echo "UMask=0077"
    echo "SyslogIdentifier=fugates-acm-qas120"
    echo ""
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } > "$RASCUNHO"
  echo "== unidade montada, para voce conferir:"
  sed 's/^/      /' "$RASCUNHO"

  # A GUARDA CORRE ANTES DE A UNIDADE EXISTIR. Ela ja rodou depois de escrever o arquivo, e numa
  # recusa a unidade FICAVA no disco com o caminho do DEV: nao subia por este script, mas um
  # "systemctl start" manual depois passaria pela trava do ExecStartPre e subiria mesmo assim.
  if grep -nE 'fugates_dev|fugates_acm_hml_app|motor-dev|acm-r165' "$RASCUNHO" "$ENV_ACM" | grep -v ':[0-9]*:[[:space:]]*#'; then
    echo
    echo "Acima: o QAS esta citando caminho ou papel do DEV. A unidade nao foi criada."
    CONCLUIDO=1; exit 1
  fi
  install -m 0644 "$RASCUNHO" "${UNIDADES:?}/${UNIDADE:?}.service"
  rm -f "${RASCUNHO:?}"
  echo "== nem a unidade nem o ambiente do QAS citam caminho ou papel do DEV"

  systemctl daemon-reload
  systemctl enable --now "$UNIDADE" || true
  sleep 6
  echo
  echo "== estado"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")   (o do DEV)"
  if [ "$(ativo "$UNIDADE")" != active ]; then
    echo
    echo "O $UNIDADE NAO esta ativo. O journal:"
    echo "   sudo journalctl -u $UNIDADE -n 40 --no-pager"
    CONCLUIDO=1; exit 1
  fi
  echo
  echo "Pronto: o motor ACM do QAS120 esta ativo, no escopo de contrato do QAS120."
  CONCLUIDO=1
  ;;

reverter)
  systemctl disable --now "$UNIDADE" 2>/dev/null || true
  rm -f "${UNIDADES:?}/${UNIDADE:?}.service"
  systemctl daemon-reload
  echo "== $UNIDADE removido. $ENV_ACM foi preservado."
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")   (o do DEV, intocado)"
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|preparar|aplicar|reverter}"
  echo "     AUTOMATICO=1 liga o despacho irrestrito, sem escopo de contrato."
  CONCLUIDO=1; exit 1
  ;;
esac
