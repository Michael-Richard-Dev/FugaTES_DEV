#!/usr/bin/env bash
# REMOVE AS ROTAS NGINX DE UM AMBIENTE APOSENTADO - e SO as dele.
#
# POR QUE ELE EXISTE, e por que NAO se usa o "instalar-rotas-qas.sh reverter" para isto.
#
# O reverter faz `cat "$ULTIMA" > "$A"`: devolve o ARQUIVO INTEIRO a uma copia anterior. Ele
# mesmo avisa isso na tela. Em 30/11/2026, ao aposentar o QAS120, medimos o que aquilo custaria:
# a copia mais recente tinha 6 rotas curtas e o arquivo no ar tinha 9 - tres por ambiente. As tres
# que faltavam eram as do QAS110, criadas em 26/11. O reverter apagaria as rotas do ambiente que
# acabara de subir, mais as liberacoes de IP feitas desde a copia (o proprio script cita o
# 10.200.2.19, do servidor de aplicacao do SAP, que em 07/11 quase foi embora assim).
#
# Aposentar um ambiente e o OPOSTO de reverter: queremos tirar sete blocos de um arquivo de 864
# linhas e NAO TOCAR em mais nada. Dai este script, que remove por bloco e prova o resto intacto.
#
# COMO ELE DECIDE QUE UM BLOCO E DO AMBIENTE. Por tres sinais, em UNIAO, e nao so pelo nome:
#
#   1. o location termina em "-$SUF_ROTA"
#   2. o access_log do bloco nomeia "-$SUF_ROTA.log"
#   3. o proxy_pass aponta para a porta do receptor daquele ambiente
#
# O (1) SOZINHO NAO BASTA, e isso foi medido. O QAS120 tinha uma rota
# "/api/guardian/set26/callback/recebimento-qas" - sufixo "-qas", sem numero -, sobrevivente de
# antes de a convencao "-qas120" se firmar. Pelo nome ela parecia de ninguem; pelo access_log
# (-qas120.log) e pelo proxy_pass (127.0.0.1:18087, o receptor do QAS120) ela e dele, e o
# comentario dentro dela ainda diz "o location (sufixo -qas120)". Sao SETE rotas, nao seis.
#
# E O INVERSO TAMBEM IMPORTA: um bloco reconhecido so pelo log ou so pela porta sai no relatorio
# com o motivo nomeado, para voce olhar antes de remover. O "conferir" existe para isso.
#
# Uso:  sudo ./aposentar-rotas-qas.sh conferir AMB=QAS120    # nao altera nada
#       sudo ./aposentar-rotas-qas.sh remover  AMB=QAS120
set -uo pipefail

AMB="${AMB:-}"; ACAO=""
for _a in "$@"; do
  case "$_a" in
    AMB=*) AMB="${_a#AMB=}" ;;
    conferir|remover) ACAO="$_a" ;;
  esac
done
[ -n "$ACAO" ] || { echo "Uso: sudo $0 {conferir|remover} AMB=QAS120"; exit 1; }
# AMBIENTE NAO TEM PADRAO AQUI, de proposito: o errado some com as rotas de outro ambiente.
[ -n "$AMB" ] || { echo "Falta AMB. Aposentar ambiente nao tem padrao."; exit 1; }

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA."; exit 1; }
. "$TABELA"

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo."; exit 1; }
CONF="${CONF:-/etc/nginx/sites-enabled/fugates-hml-http.conf}"
GUARDA="${GUARDA:-/var/backups/fugates/nginx}"
NGINX="${NGINX:-/usr/sbin/nginx}"
[ -f "$CONF" ] || { echo "Nao achei $CONF."; exit 1; }
[ -x "$NGINX" ] || { echo "Nao achei o nginx executavel em $NGINX."; exit 1; }

# ---------------------------------------------------------------- o retrato, que e a prova
# Lista os locations do arquivo, um por linha. Tirado ANTES e DEPOIS: a diferenca entre os dois
# tem de ser exatamente os blocos deste ambiente, e nada mais.
retratar() { grep -oE 'location[[:space:]]*=?[[:space:]]*/[^ {]*' "$1" | awk '{print $NF}' | sort; }

# ---------------------------------------------------------------- achar os blocos
# Varre CONTANDO CHAVES para achar o fim real de cada location, e nao a primeira "}" que aparecer
# - que estaria dentro do limit_except, no meio do bloco. Emite: inicio:fim:location:motivos
achar() {
  awk -v suf="$SUF_ROTA" -v porta="$PORTA_RECEPTOR" '
    function fechar() {
      motivo=""
      if (rota ~ ("-" suf "$"))       motivo = motivo "nome,"
      if (corpo ~ ("-" suf "[.]log")) motivo = motivo "log,"
      if (corpo ~ (":" porta))        motivo = motivo "porta,"
      if (motivo != "") { sub(/,$/, "", motivo); print ini ":" NR ":" rota ":" motivo }
      dentro=0; corpo=""
    }
    {
      if (!dentro && $0 ~ /^[[:space:]]*location[[:space:]]*=?[[:space:]]*\/[^ {]*[[:space:]]*\{/) {
        dentro=1; ini=NR; corpo=$0
        rota=$0
        sub(/^[[:space:]]*location[[:space:]]*=?[[:space:]]*/, "", rota)
        sub(/[[:space:]]*\{.*$/, "", rota)
        prof = gsub(/\{/, "{") - gsub(/\}/, "}")
        if (prof <= 0) fechar()
        next
      }
      if (dentro) {
        corpo = corpo "\n" $0
        prof += gsub(/\{/, "{") - gsub(/\}/, "}")
        if (prof <= 0) fechar()
      }
    }' "$1"
}

BLOCOS="$(achar "$CONF")"

echo "=============================================================="
echo " APOSENTAR AS ROTAS DO $NOME"
echo "=============================================================="
echo " arquivo .......... $CONF"
echo " sufixo de rota ... -$SUF_ROTA"
echo " porta receptor ... $PORTA_RECEPTOR"
echo

if [ -z "$BLOCOS" ]; then
  echo "Nenhum bloco do $NOME neste arquivo. Nada a fazer."
  exit 0
fi

QUANTOS="$(printf '%s\n' "$BLOCOS" | wc -l | tr -d ' ')"

echo "OS BLOCOS DO $NOME (motivo = por qual sinal cada um foi reconhecido):"
echo
printf '   %-9s %-52s %s\n' LINHAS LOCATION MOTIVO
while IFS=: read -r ini fim rota motivo; do
  printf '   %-9s %-52s %s\n' "$ini-$fim" "$rota" "$motivo"
done <<EOF
$BLOCOS
EOF
echo
echo "   total: $QUANTOS bloco(s)"
echo
echo " BLOCO RECONHECIDO SO PELO LOG OU SO PELA PORTA merece a sua atencao: o NOME dele nao diz"
echo " que e deste ambiente. Foi assim que a rota recebimento-qas do QAS120 apareceu - pelo nome"
echo " ela parecia de ninguem."
echo

TOTAL_ANTES="$(retratar "$CONF" | wc -l | tr -d ' ')"
echo " AS ROTAS QUE FICAM ($((TOTAL_ANTES - QUANTOS)) de $TOTAL_ANTES):"
comm -23 <(retratar "$CONF") <(printf '%s\n' "$BLOCOS" | cut -d: -f3 | sort) | sed 's/^/   /'
echo

if [ "$ACAO" = conferir ]; then
  echo "Nada foi alterado. Para remover:  sudo $0 remover AMB=$NOME"
  exit 0
fi

# ---------------------------------------------------------------- remover
install -d -m 0750 "$GUARDA"
COPIA="$GUARDA/$(basename "$CONF").antes-aposentar-$NOME-$(date -u +%Y%m%dT%H%M%SZ)"
cp -p "$CONF" "$COPIA"
echo "== copia de seguranca: $COPIA"

ANTES="$(retratar "$CONF")"

# REMOVE DE BAIXO PARA CIMA, para um range nao deslocar os seguintes.
#
# As linhas de comentario imediatamente acima do location vao junto: comentario que descreve um
# bloco removido passa a afirmar coisa que nao existe, e instrucao desatualizada e lida como
# verdade - o mesmo motivo pelo qual o Enviar-Servicos.ps1 deixou de nomear datas a mao.
NOVO="$(mktemp)"
cp -p "$CONF" "$NOVO"
while IFS=: read -r ini fim rota motivo; do
  c="$ini"
  while [ "$c" -gt 1 ] && sed -n "$((c-1))p" "$NOVO" | grep -qE '^[[:space:]]*#'; do
    c=$((c-1))
  done
  sed -i "${c},${fim}d" "$NOVO"
done <<EOF
$(printf '%s\n' "$BLOCOS" | sort -t: -k1,1nr)
EOF

cat "$NOVO" > "$CONF"
rm -f "$NOVO"

if ! "$NGINX" -t >/dev/null 2>&1; then
  echo
  echo "O NGINX RECUSOU A CONFIGURACAO. Devolvendo a copia e recarregando."
  cat "$COPIA" > "$CONF"
  "$NGINX" -s reload >/dev/null 2>&1 || systemctl reload nginx
  echo "Devolvido. Nada mudou. Veja o motivo com: $NGINX -t"
  exit 1
fi
echo "== nginx -t aceitou"
"$NGINX" -s reload >/dev/null 2>&1 || systemctl reload nginx
sleep 1

# ---------------------------------------------------------------- a prova
DEPOIS="$(retratar "$CONF")"
echo
echo "O QUE SAIU, pela diferenca entre o retrato de antes e o de depois:"
comm -23 <(printf '%s\n' "$ANTES") <(printf '%s\n' "$DEPOIS") | sed 's/^/   - /'

ENTROU="$(comm -13 <(printf '%s\n' "$ANTES") <(printf '%s\n' "$DEPOIS"))"
if [ -n "$ENTROU" ]; then
  echo
  echo "ENTROU ALGUMA COISA, e isto NAO deveria acontecer:"
  printf '%s\n' "$ENTROU" | sed 's/^/   + /'
  echo "   A copia de seguranca esta em $COPIA"
fi

echo
echo "AS ROTAS QUE FICARAM, uma a uma:"
printf '%s\n' "$DEPOIS" | sed 's/^/   /'
echo
echo "=============================================================="
echo " Pronto. As unidades do $NOME ja estavam paradas; agora as rotas"
echo " dele tambem sairam, e o retrato acima prova que o resto ficou."
echo "=============================================================="
