#!/usr/bin/env bash
# LIGA NO DEV110 A ADOCAO DE CONTRATO EXISTENTE E OS DEZ MAPEAMENTOS QUE FALTAM.
#
# Este e o SEGUNDO passo. O primeiro (publicar-release-acm-dev.sh) trocou o binario e nao alargou
# nada. Este nao toca binario e ALARGA - e por isso esta separado, por decisao do operador em
# 11/11/2026: binario novo nao muda escopo, e chave nova sem binario que a conheca nao faz nada.
# Juntos, uma falha teria duas causas possiveis.
#
# O QUE ELE ALARGA, EM UMA FRASE CADA:
#   - adocao: contrato que JA EXISTE no Guardian deixa de ser bloqueado e passa a ser adotado,
#     seguindo para o protocolo. Antes ele parava.
#   - mapeamentos: oito parceiros e dois materiais que hoje param em
#     R170_PARTNER_MAPPING_REQUIRED passam a ser criados no Guardian automaticamente.
# O motor do DEV110 roda com FUGATES_INTEGRATION_WORKER_ENABLED=true e modo automatico, entao isso
# vale para dado real a partir do primeiro ciclo.
#
# DE ONDE VEM O QUE VAI SER ESCRITO. Do QAS120, que o operador definiu como base. Conferido em
# 11/11/2026 que os tres parceiros e dois materiais que o DEV110 JA TEM sao, valor por valor, os
# indices 0,1,2 e 0,1 do QAS120 - mesmo id de SAP, mesmo codigo do Guardian, mesmo centro. Entao
# estes dez sao ADICAO, e nenhum mapeamento existente muda. Os indices seguem os do QAS120 (3..10 e
# 2..3) para as duas listas ficarem alinhadas entre os ambientes.
#
# A EVIDENCIA E OBRIGATORIA E NAO TEM PADRAO. Ela e atestado do operador, e copiar a do QAS120
# poria "QAS120-ACM-..." dentro do DEV110 - atestado nomeando outro ambiente, que e exatamente o
# defeito encontrado no QAS130 em 11/11/2026 (a referencia do retorno Toledo havia sido herdada do
# DEV110 pelo instalador). Sem EVIDENCIA=, este script recusa.
#
# COMO ELE ESCREVE, E POR QUE ASSIM. Um arquivo NOVO, entrando como o ULTIMO EnvironmentFile do
# drop-in canonico. EnvironmentFile acumula e o ULTIMO vence por chave: escrever num dos nove
# arquivos existentes deixaria a escrita a merce dos que carregam depois, e editar arquivo alheio
# em producao e risco sem ganho. Nenhum dos nove e tocado.
#
# E ELE SE RECUSA A SER INUTIL: se o binario em uso nao conhecer a chave de adocao, escrever o
# arquivo nao faria NADA - a chave seria ignorada em silencio. Entao a primeira guarda confere a
# marca no binario que o processo esta usando e manda publicar o release antes.
#
# Uso:  sudo bash ligar-adocao-mapeamentos-dev.sh conferir  EVIDENCIA=DEV110-ACM-2026-11-11
#       sudo bash ligar-adocao-mapeamentos-dev.sh instalar  EVIDENCIA=DEV110-ACM-2026-11-11
#       sudo bash ligar-adocao-mapeamentos-dev.sh reverter
set -euo pipefail

MODO=${1:-}
shift || true
EVIDENCIA=""
for _a in "$@"; do
  case "$_a" in
    EVIDENCIA=*) EVIDENCIA="${_a#EVIDENCIA=}" ;;
    *) echo "argumento desconhecido: $_a"; exit 1 ;;
  esac
done

SERVICO=fugates-acm-motor-dev
DROPDIR=/etc/systemd/system/$SERVICO.service.d
ENVDIR=/etc/fugates/motor-dev
ENVNOVO=$ENVDIR/adocao-mapeamentos.env
SELO=$(date -u +%Y%m%d_%H%M%SZ)
MARCA_ADOCAO=ExistingContractAdoptionApproved
DLLS=(FugaTES.Aplicacao.dll FugaTES.HostIntegracao.dll)

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter [EVIDENCIA=...]"; exit 1 ;; esac

efetivo() { systemctl show -p "$1" --value "$SERVICO" 2>/dev/null; }
contar()  { tr -d '\000' < "$1" 2>/dev/null | grep -c "$2" || true; }
tem_marca() {
  local dir="$1" m="$2" d
  for d in "${DLLS[@]}"; do
    [ -f "$dir/$d" ] || continue
    [ "$(contar "$dir/$d" "$m")" != 0 ] && return 0
  done
  return 1
}
binding() {
  local f ultimo=
  for f in "$DROPDIR"/*.conf; do
    [ -f "$f" ] || continue
    grep -qE '^[[:space:]]*ExecStart=[^[:space:]]' "$f" && ultimo=$f
  done
  echo "$ultimo"
}
BINDING=$(binding)
test -n "$BINDING" || { echo "BLOCKED: nenhum drop-in define ExecStart em $DROPDIR"; exit 1; }

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO=$(ls -1t "$BINDING".bak.adocao.* 2>/dev/null | head -1 || true)
  test -n "$ULTIMO" || { echo "BLOCKED: nenhum backup .bak.adocao.* de $BINDING. Este script so reverte o que ele mesmo escreveu."; exit 1; }
  cp "$ULTIMO" "$BINDING"
  rm -f "$ENVNOVO"
  systemctl daemon-reload
  systemctl restart "$SERVICO"
  sleep 6
  echo "-- drop-in restaurado de $ULTIMO"
  echo "-- $ENVNOVO removido"
  PID=$(efetivo MainPID)
  if systemctl is-active --quiet "$SERVICO"; then
    N=$( [ -n "$PID" ] && [ "$PID" != 0 ] && tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null | grep -c '^AcmR57__Normal__ExistingContractAdoption' || echo 0 )
    echo "-- motor ATIVO; chaves de adocao no processo: $N  (0 = revertido de fato)"
  else
    echo "   BLOCKED: o motor nao subiu apos reverter. Ultimas linhas:"
    journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | tail -10 | sed 's/^/     /'
    exit 1
  fi
  exit 0
fi

test -n "$EVIDENCIA" || {
  echo "BLOCKED: informe a evidencia. Ela e atestado seu, e nao tem padrao:"
  echo "   sudo bash $0 $MODO EVIDENCIA=DEV110-ACM-2026-11-11"
  echo
  echo "Por que nao ha padrao: copiar a do QAS120 poria 'QAS120-ACM-...' dentro do DEV110, que e"
  echo "atestado nomeando outro ambiente - o mesmo defeito achado no QAS130 em 11/11/2026."
  exit 1; }
case "$EVIDENCIA" in
  *PREENCH*|*preench*) echo "BLOCKED: a evidencia ainda e um marcador de preenchimento."; exit 1 ;;
  *[!A-Za-z0-9_.:-]*)  echo "BLOCKED: a evidencia tem caractere fora de [A-Za-z0-9_.:-]; o codigo recusaria."; exit 1 ;;
esac
[ "${#EVIDENCIA}" -le 160 ] || { echo "BLOCKED: a evidencia passa de 160 caracteres; o codigo recusaria."; exit 1; }

# ---------------------------------------------------------------- estado
echo "=============================================================="
echo " ESTADO DO $SERVICO   (producao)"
echo "=============================================================="
WD=$(efetivo WorkingDirectory)
PID=$(efetivo MainPID)
echo "   estado ............. $(systemctl is-active "$SERVICO" 2>/dev/null || true)"
echo "   binding canonico ... $BINDING"
echo "   WorkingDirectory ... ${WD:-(vazio)}"
[ -n "$PID" ] && [ "$PID" != 0 ] && echo "   processo nasceu de . $(readlink "/proc/$PID/cwd" 2>/dev/null || echo '?')"

# A GUARDA DE ORDEM: sem esta marca no binario EM USO, este arquivo nao faria nada.
if ! tem_marca "$WD" "$MARCA_ADOCAO"; then
  echo
  echo "BLOCKED: o binario em uso NAO conhece a chave de adocao ($MARCA_ADOCAO)."
  echo "         Escrever o arquivo agora seria inutil - a chave seria ignorada em silencio."
  echo "         Publique o release primeiro:"
  echo "            sudo bash $(dirname "$0")/publicar-release-acm-dev.sh conferir"
  exit 1
fi
echo "   binario conhece a adocao  OK"

# O ambiente efetivo de hoje, lido dos EnvironmentFile na ordem de carga (o ultimo vence).
declare -A ATUAL=()
while IFS= read -r linha; do
  f="${linha%% (ignore_errors=*}"
  case "$f" in /*) ;; *) continue ;; esac
  [ -f "$f" ] || continue
  while IFS= read -r l; do
    case "$l" in ''|'#'*) continue ;; esac
    ATUAL["${l%%=*}"]="${l#*=}"
  done < "$f"
done < <(efetivo EnvironmentFiles | tr ' ' '\n' | grep -v '^$')
echo "   chaves de ambiente efetivas hoje: ${#ATUAL[@]}"

# ---------------------------------------------------------------- o que sera escrito
# Os dez que faltam, copiados do QAS120. Formato: indice|idSap|codigoGuardian|centro
PARCEIROS=(
  "3|0020000091|20000091|3008"
  "4|FU000004|FU000004|3011"
  "5|0020000104|20000104|3011"
  "6|0020000101|20000101|3011"
  "7|0020000154|20000154|3011"
  "8|0020000154|20000154|3008"
  "9|0020000162|20000162|3011"
  "10|0020000161|20000161|3011"
)
MATERIAIS=(
  "2|000000000007000001|7000001|3008"
  "3|000000000007000001|7000001|3011"
)

# COLISAO E MOTIVO DE PARAR, nao de sobrescrever. O ultimo EnvironmentFile vence por chave, entao
# se um destes indices JA estiver definido em outro arquivo este file o substituiria em silencio -
# e mapeamento alheio trocado sem aviso e o estrago que esta guarda existe para impedir.
COLISOES=()
for e in "${PARCEIROS[@]}"; do i="${e%%|*}"
  for c in SapPartnerId GuardianCode Centro EvidenceReference; do
    k="AcmR57__Normal__ApprovedPartnerMappings__${i}__${c}"
    [ -n "${ATUAL[$k]:-}" ] && COLISOES+=("$k=${ATUAL[$k]}")
  done
done
for e in "${MATERIAIS[@]}"; do i="${e%%|*}"
  for c in SapMaterial GuardianCode Centro EvidenceReference; do
    k="AcmR57__Normal__ApprovedMaterialMappings__${i}__${c}"
    [ -n "${ATUAL[$k]:-}" ] && COLISOES+=("$k=${ATUAL[$k]}")
  done
done
for k in AcmR57__Normal__ExistingContractAdoptionApproved AcmR57__Normal__ExistingContractAdoptionEvidence; do
  [ -n "${ATUAL[$k]:-}" ] && COLISOES+=("$k=${ATUAL[$k]}")
done
if [ "${#COLISOES[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: estas chaves JA estao definidas hoje, e este arquivo as substituiria em silencio:"
  printf '     %s\n' "${COLISOES[@]}"
  echo "         Pare e decida uma a uma. Nada foi alterado."
  exit 1
fi
echo "   nenhum dos indices a escrever colide com o que ja existe  OK"

# A COPIA E CONFERIDA CONTRA A BASE, NA MAQUINA QUE TEM AS DUAS.
#
# As dez tuplas acima estao escritas a mao neste script, copiadas do QAS120. Um digito errado em
# SapPartnerId mapearia um parceiro para o emissor de OUTRO - e o Guardian aceitaria, porque os
# dois codigos existem. Nenhuma revisao minha pega isso: eu conferiria o que eu mesmo digitei.
#
# Esta VM tem o acm-motor.env do QAS120, que E a base definida pelo operador. Entao a conferencia
# e MECANICA: cada tupla contra a origem. A EvidenceReference e deliberadamente diferente e nao
# entra na comparacao - ela e o atestado deste ambiente.
#
# Se o arquivo do QAS120 nao existir, o script segue e DIZ que seguiu sem conferir - em vez de
# calar, que foi o que fez a leitura do QAS130 subir com o binario anterior em 09/11/2026.
QAS120_ENV=${QAS120_ENV:-/etc/fugates/qas120/acm-motor.env}
if [ -f "$QAS120_ENV" ]; then
  declare -A Q=()
  while IFS= read -r l; do
    case "$l" in ''|'#'*) continue ;; esac
    Q["${l%%=*}"]="${l#*=}"
  done < "$QAS120_ENV"
  DIVERG=()
  confere() { # chave_completa valor_esperado rotulo
    local atual="${Q[$1]:-(ausente no QAS120)}"
    [ "$atual" = "$2" ] || DIVERG+=("$3: QAS120='$atual'  neste script='$2'")
  }
  for e in "${PARCEIROS[@]}"; do
    IFS='|' read -r i s g c <<< "$e"
    confere "AcmR57__Normal__ApprovedPartnerMappings__${i}__SapPartnerId" "$s" "parceiro $i SapPartnerId"
    confere "AcmR57__Normal__ApprovedPartnerMappings__${i}__GuardianCode" "$g" "parceiro $i GuardianCode"
    confere "AcmR57__Normal__ApprovedPartnerMappings__${i}__Centro"       "$c" "parceiro $i Centro"
  done
  for e in "${MATERIAIS[@]}"; do
    IFS='|' read -r i s g c <<< "$e"
    confere "AcmR57__Normal__ApprovedMaterialMappings__${i}__SapMaterial" "$s" "material $i SapMaterial"
    confere "AcmR57__Normal__ApprovedMaterialMappings__${i}__GuardianCode" "$g" "material $i GuardianCode"
    confere "AcmR57__Normal__ApprovedMaterialMappings__${i}__Centro"       "$c" "material $i Centro"
  done
  if [ "${#DIVERG[@]}" -gt 0 ]; then
    echo
    echo "BLOCKED: o que este script copiou NAO e o que o QAS120 tem hoje:"
    printf '     %s\n' "${DIVERG[@]}"
    echo "         A base e o QAS120. Corrija as tuplas no script, ou diga qual dos dois esta certo."
    exit 1
  fi
  echo "   as 10 tuplas conferem com o QAS120, valor por valor ($QAS120_ENV)  OK"
else
  echo "   AVISO: nao achei $QAS120_ENV, entao NAO conferi as tuplas contra a base."
  echo "          Elas foram copiadas a mao do QAS120 em 11/11/2026 e podem ter divergido."
fi

gerar_env() {
  echo "# Adocao de contrato existente e os dez mapeamentos que faltavam no DEV110."
  echo "# Escrito por ligar-adocao-mapeamentos-dev.sh em $SELO."
  echo "#"
  echo "# Carregado como ULTIMO EnvironmentFile do drop-in canonico, de proposito: EnvironmentFile"
  echo "# acumula e o ultimo vence por chave. Nenhum dos outros arquivos foi tocado."
  echo "#"
  echo "# Os valores vem do QAS120, que o operador definiu como base em 11/11/2026. Os tres"
  echo "# parceiros e dois materiais que o DEV110 ja tinha sao, valor por valor, os indices 0,1,2 e"
  echo "# 0,1 de la - entao estes dez sao ADICAO, e nada existente mudou. Os indices seguem os do"
  echo "# QAS120 para as listas ficarem alinhadas entre os ambientes."
  echo "#"
  echo "# A evidencia foi informada pelo operador nesta execucao; ela NAO tem padrao no script."
  echo "AcmR57__Normal__ExistingContractAdoptionApproved=true"
  echo "AcmR57__Normal__ExistingContractAdoptionEvidence=$EVIDENCIA"
  local e i s g c
  for e in "${PARCEIROS[@]}"; do
    IFS='|' read -r i s g c <<< "$e"
    echo "AcmR57__Normal__ApprovedPartnerMappings__${i}__SapPartnerId=$s"
    echo "AcmR57__Normal__ApprovedPartnerMappings__${i}__GuardianCode=$g"
    echo "AcmR57__Normal__ApprovedPartnerMappings__${i}__Centro=$c"
    echo "AcmR57__Normal__ApprovedPartnerMappings__${i}__EvidenceReference=$EVIDENCIA"
  done
  for e in "${MATERIAIS[@]}"; do
    IFS='|' read -r i s g c <<< "$e"
    echo "AcmR57__Normal__ApprovedMaterialMappings__${i}__SapMaterial=$s"
    echo "AcmR57__Normal__ApprovedMaterialMappings__${i}__GuardianCode=$g"
    echo "AcmR57__Normal__ApprovedMaterialMappings__${i}__Centro=$c"
    echo "AcmR57__Normal__ApprovedMaterialMappings__${i}__EvidenceReference=$EVIDENCIA"
  done
}

echo
echo "=== o que sera escrito em $ENVNOVO ==="
gerar_env | grep -v '^#' | sed 's/^/   /'
TOTAL=$(gerar_env | grep -vc '^#')
echo "   total de chaves: $TOTAL   (2 de adocao + 8 parceiros x4 + 2 materiais x4)"
echo
echo "=== o que sera alterado fora dele ==="
if grep -qF "EnvironmentFile=$ENVNOVO" "$BINDING"; then
  echo "   $BINDING ja aponta para o arquivo; nada muda nele"
else
  echo "   $BINDING   <- ganha UMA linha: EnvironmentFile=$ENVNOVO"
  echo "   backup ..... $BINDING.bak.adocao.$SELO"
fi
echo "   nenhum dos outros EnvironmentFile e tocado"

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado. ISTO ALARGA O QUE O MOTOR DESPACHA. Se o acima estiver certo:"
  echo "   sudo bash $0 instalar EVIDENCIA=$EVIDENCIA"
  exit 0
fi

# ---------------------------------------------------------------- instalar
echo
echo "=== instalando ==="
cp "$BINDING" "$BINDING.bak.adocao.$SELO"
echo "-- backup do binding: $BINDING.bak.adocao.$SELO"

gerar_env > "$ENVNOVO"
chown root:michael "$ENVNOVO"; chmod 640 "$ENVNOVO"
echo "-- $ENVNOVO escrito ($(grep -vc '^#' "$ENVNOVO") chaves, modo 640, dono root:michael)"

grep -qF "EnvironmentFile=$ENVNOVO" "$BINDING" || printf 'EnvironmentFile=%s\n' "$ENVNOVO" >> "$BINDING"
echo "-- $BINDING aponta para o arquivo"

restaurar() {
  cp "$BINDING.bak.adocao.$SELO" "$BINDING"
  rm -f "$ENVNOVO"
  systemctl daemon-reload
  systemctl restart "$SERVICO" || true
  echo "   Revertido: binding restaurado, arquivo removido, motor reiniciado."
}

systemctl daemon-reload
systemctl restart "$SERVICO"
sleep 6

# ---------------------------------------------------------------- o EFEITO, no PROCESSO
if ! systemctl is-active --quiet "$SERVICO"; then
  echo "   BLOCKED: o motor nao subiu. Ultimas linhas:"
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null \
    | grep -iE "exception|fail|erro|invalid|required|scope|blocked" | tail -12 | sed 's/^/     /'
  restaurar
  exit 1
fi

PID=$(efetivo MainPID)
[ -n "$PID" ] && [ "$PID" != 0 ] || { echo "   BLOCKED: nao consegui ler o MainPID."; restaurar; exit 1; }

# As chaves tem de estar no AMBIENTE DO PROCESSO, e nao so no arquivo: /proc/<pid>/environ e o
# ambiente com que ele NASCEU, entao ele responde "o systemd carregou mesmo o arquivo novo?".
AMBIENTE=$(tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null || true)
FALHAS=()
while IFS= read -r par; do
  [ -n "$par" ] || continue
  printf '%s\n' "$AMBIENTE" | grep -qxF "$par" || FALHAS+=("$par")
done < <(gerar_env | grep -v '^#')
if [ "${#FALHAS[@]}" -gt 0 ]; then
  echo "   BLOCKED: estas chaves NAO chegaram ao ambiente do processo:"
  printf '     %s\n' "${FALHAS[@]}"
  echo "         Outro EnvironmentFile carrega depois e venceu, ou o arquivo nao foi lido."
  restaurar
  exit 1
fi
echo "-- as $TOTAL chaves estao no ambiente do processo (pid $PID)  OK"
echo "-- motor ATIVO, nascido de $(readlink "/proc/$PID/cwd" 2>/dev/null || echo '?')"

echo
echo "=============================================================="
echo " LIGADO. ISTO ALARGOU O QUE O MOTOR DESPACHA."
echo "=============================================================="
echo "  Contrato que ja existe no Guardian passa a ser ADOTADO em vez de bloqueado, e os oito"
echo "  parceiros e dois materiais novos passam a ser criados automaticamente."
echo
echo "  Acompanhe o primeiro ciclo com trabalho real:"
echo "     journalctl -u $SERVICO --since '-5 min' --no-pager | tail -40"
echo
echo "  Para desfazer:  sudo bash $0 reverter"
