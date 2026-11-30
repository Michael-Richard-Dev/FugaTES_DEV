#!/usr/bin/env bash
# PERGUNTA AO GUARDIAN QUAIS DAS LINHAS PRESAS DE MM JA TEM PROTOCOLO - e nao escreve nada.
#
# SO LE. Todas as chamadas sao GET. Nenhuma escrita no banco, nenhum POST, nenhum valor de
# credencial impresso.
#
# POR QUE UMA VARREDURA, e nao uma consulta. O Guardian le protocolo por ID
# (GET /api/v1/Guardian/ProtocoloPreCadastro/{id}) e nao por referencia - e o id e exatamente o
# que falta numa linha presa. Entao o caminho e inverso: varre a faixa de ids, le a referencia de
# cada protocolo e monta o indice reverso. Os ids sao globais e pequenos: o Guardian e UM para
# todos os ambientes, com assinatura unica, e o 199 nasceu em 30/11/2026.
#
# O CAMPO 1006 NAO E DECORACAO, E O QUE IMPEDE A RESPOSTA ERRADA. Os ambientes compartilham o
# Guardian e os numeros de pedido COLIDEM entre eles: em 30/11/2026, QAS120 e QAS130 tinham ambos
# o pedido 4500000050 na lista de presos. Casar so pela referencia apontaria o protocolo de um
# ambiente para a linha do outro - e nada recusaria, porque os dois existem. E o mesmo erro que o
# mapear-parceiro-acm-qas.sh previne no emissor. Por isso o casamento exige referencia E ambiente.
#
# "NAO ACHEI" NAO E "NAO EXISTE". Duas coisas podem fazer um protocolo escapar da varredura: o id
# estar fora da faixa, ou a leitura dele ter falhado com algo que nao e 404. As duas aparecem no
# relatorio, e enquanto houver qualquer uma a ausencia NAO e conclusiva. Tratar "nao achei" como
# "nao existe" e o jeito de autorizar um reenvio que duplica protocolo.
#
# Uso:  sudo ./varrer-protocolos-guardian.sh AMB=QAS130
#       sudo ./varrer-protocolos-guardian.sh AMB=QAS130 ID_ATE=400
set -uo pipefail

AMB="${AMB:-}"; ID_DE="${ID_DE:-1}"; ID_ATE="${ID_ATE:-300}"
for _a in "$@"; do case "$_a" in
  AMB=*)    AMB="${_a#AMB=}" ;;
  ID_DE=*)  ID_DE="${_a#ID_DE=}" ;;
  ID_ATE=*) ID_ATE="${_a#ID_ATE=}" ;;
esac; done
[ -n "$AMB" ] || { echo "Falta AMB. Ex.: sudo $0 AMB=QAS130"; exit 1; }
case "$ID_DE$ID_ATE" in *[!0-9]*) echo "ID_DE e ID_ATE sao numeros."; exit 1 ;; esac
[ "$ID_DE" -ge 1 ] && [ "$ID_ATE" -ge "$ID_DE" ] || { echo "Faixa invalida."; exit 1; }
# TETO, para uma varredura nao virar carga: 2000 ids e muito mais do que o Guardian tem hoje.
[ $((ID_ATE - ID_DE)) -le 2000 ] || { echo "Faixa maior que 2000 ids. Estreite, ou me diga por que precisa."; exit 1; }

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA."; exit 1; }
. "$TABELA"

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo (as credenciais sao restritas)."; exit 1; }
command -v curl >/dev/null || { echo "BLOCKED: preciso de curl."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }

SEGREDOS="${SEGREDOS:-/etc/fugates/sd-guardian}"
BASE="${BASE:-https://guardian.cloudprix.com.br}"
TRAB="$(mktemp -d)"; chmod 0700 "$TRAB"
trap 'rm -rf "$TRAB"' EXIT

echo "=============================================================="
echo " PROTOCOLOS DO GUARDIAN x LINHAS PRESAS DO $NOME"
echo "=============================================================="
echo " banco ..... $BANCO"
echo " faixa ..... ids $ID_DE a $ID_ATE"
echo " SO LE: todas as chamadas sao GET; nada e escrito."
echo

pgq() { sudo -u postgres psql -p 5433 -d "$BANCO" -At -F'|' -X -v ON_ERROR_STOP=1 -c "$1"; }

PRESOS="$(pgq "select pedido||'|'||item||'|'||chave_natural
                 ||'|'||coalesce(payload_json::jsonb->'dadosProtocoloPreCadastro'->>'numeroReferencia','')
               from fugates.protocolo_mm_pedido_compra
              where estado='INDETERMINADO' and http_status is null and protocolo_id is null
                and mensagem_segura like 'Reservado antes do POST%'
              order by criado_em")"
[ -n "$PRESOS" ] || { echo "Nenhuma linha presa. Nada a procurar."; exit 0; }
echo "LINHAS PRESAS: $(printf '%s\n' "$PRESOS" | wc -l | tr -d ' ')"
echo

# ---------------------------------------------------------------- token
for f in carrier-hml-guardian-email carrier-hml-guardian-password carrier-hml-guardian-signature; do
  [ -r "$SEGREDOS/$f" ] || { echo "BLOCKED: nao consigo ler $SEGREDOS/$f"; exit 1; }
done
# As aspas literais do arquivo de assinatura dao HTTP 400 com mensagem que nao fala de aspas.
ASSINATURA="$(tr -d '"'"'"' \t\r\n' < "$SEGREDOS/carrier-hml-guardian-signature")"
case "$ASSINATURA" in ''|*[!0-9]*) echo "BLOCKED: assinatura lida nao e numero (nao imprimo o valor)."; exit 1 ;; esac

python3 - "$SEGREDOS" "$ASSINATURA" > "$TRAB/tok.json" <<'PY'
import json,sys,pathlib
d=pathlib.Path(sys.argv[1])
def ler(n): return d.joinpath(n).read_text(encoding="utf-8").strip().strip('"').strip("'")
print(json.dumps({"email":ler("carrier-hml-guardian-email"),
                  "password":ler("carrier-hml-guardian-password"),
                  "assinatura":sys.argv[2]}))
PY
chmod 0600 "$TRAB/tok.json"
H="$(curl -s -o "$TRAB/tokres.json" -w '%{http_code}' -X POST "$BASE/api/v2/CreateToken" \
      -H 'Content-Type: application/json' --data-binary "@$TRAB/tok.json" || echo 000)"
rm -f "$TRAB/tok.json"
[ "$H" = 200 ] || { echo "BLOCKED: Guardian recusou o token (HTTP $H). Sem token nao varro, e sem varrer nao afirmo ausencia."; exit 1; }
python3 -c "
import json,sys
t=json.load(open(sys.argv[1],encoding='utf-8')).get('token')
open(sys.argv[2],'w',encoding='utf-8').write('header = \"Authorization: Bearer '+t+'\"\n')
" "$TRAB/tokres.json" "$TRAB/curl.cfg" || { echo "BLOCKED: resposta de token sem campo 'token'."; exit 1; }
chmod 0600 "$TRAB/curl.cfg"; rm -f "$TRAB/tokres.json"
echo "== token obtido (nao impresso)"
echo

# ---------------------------------------------------------------- a varredura
INDICE="$TRAB/indice.txt"; : > "$INDICE"
FALHAS="$TRAB/falhas.txt"; : > "$FALHAS"
ACHADOS=0; MAIOR=0
printf ' varrendo'
for id in $(seq "$ID_DE" "$ID_ATE"); do
  http="$(curl -s -K "$TRAB/curl.cfg" -o "$TRAB/p.json" -w '%{http_code}' -H 'Accept: application/json' \
          --get "$BASE/api/v1/Guardian/ProtocoloPreCadastro/$id" --data-urlencode "idAssinatura=$ASSINATURA" || echo 000)"
  case "$http" in
    404) ;;
    200)
      # Emite: id|numeroReferencia|ambiente(campo 1006)|codigoItem|estadoProtocolo
      python3 -c "
import json,sys
try: d=json.load(open(sys.argv[2],encoding='utf-8'))
except Exception: sys.exit(1)
amb=''
for c in (d.get('camposAdicionais') or []):
    if str(c.get('numero'))=='1006': amb=str(c.get('valor') or '')
print('|'.join([sys.argv[1], str(d.get('numeroReferencia') or ''), amb,
                str(d.get('codigoItem') or ''), str(d.get('estadoProtocolo'))]))
" "$id" "$TRAB/p.json" >> "$INDICE" && { ACHADOS=$((ACHADOS+1)); MAIOR="$id"; } \
        || printf '%s|corpo-ilegivel\n' "$id" >> "$FALHAS" ;;
    *) printf '%s|HTTP %s\n' "$id" "$http" >> "$FALHAS" ;;
  esac
  [ $((id % 25)) -eq 0 ] && printf '.'
done
echo
echo "== $ACHADOS protocolo(s) lido(s); maior id com resposta: ${MAIOR:-nenhum}"
QF="$(wc -l < "$FALHAS" | tr -d ' ')"
[ "$QF" = 0 ] || { echo "== $QF leitura(s) NAO conclusiva(s) - e por isso a ausencia nao sera afirmada:"; sed 's/^/     id /' "$FALHAS"; }
echo

# ---------------------------------------------------------------- o casamento
echo "O QUE CADA LINHA PRESA TEM NO GUARDIAN:"
echo
printf '   %-12s %-5s %-14s %-9s %s\n' PEDIDO ITEM REFERENCIA PROTOCOLO OBSERVACAO
COM=0; SEM=0
CONCILIAR="$TRAB/conciliar.txt"; : > "$CONCILIAR"
while IFS='|' read -r pedido item chave ref; do
  [ -n "$pedido" ] || continue
  # Exige referencia E ambiente. Ver o cabecalho: os pedidos colidem entre ambientes.
  achado="$(awk -F'|' -v r="$ref" -v a="$NOME" '$2==r && $3==a {print $1"|"$5; exit}' "$INDICE")"
  if [ -n "$achado" ]; then
    printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "${achado%%|*}" "JA EXISTE - caso de conciliacao, nao de reenvio"
    printf '%s|%s|%s|%s\n' "$pedido" "$item" "$chave" "${achado%%|*}" >> "$CONCILIAR"
    COM=$((COM+1))
  else
    outro="$(awk -F'|' -v r="$ref" '$2==r {print $3; exit}' "$INDICE")"
    if [ -n "$outro" ]; then
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "-" "existe, mas com ambiente $outro - NAO e desta linha"
    else
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "-" "nao achado na faixa varrida"
    fi
    SEM=$((SEM+1))
  fi
done <<EOF
$PRESOS
EOF

echo
echo "=============================================================="
echo " RESUMO: $COM com protocolo, $SEM sem protocolo na faixa varrida"
echo "=============================================================="
echo

if [ "$COM" != 0 ]; then
  echo "AS QUE JA TEM PROTOCOLO nao se resolvem apagando a linha: apagar manda o pedido de novo e"
  echo "cria um SEGUNDO protocolo. Elas sao caso de CONCILIACAO - gravar o id que ja existe:"
  echo
  while IFS='|' read -r pedido item chave proto; do
    echo "   pedido $pedido item $item  ->  protocolo $proto   (chave $chave)"
  done < "$CONCILIAR"
  echo
fi

if [ "$SEM" != 0 ]; then
  echo "AS SEM PROTOCOLO: a ausencia so e conclusiva se as DUAS condicoes abaixo valerem."
  echo
  if [ "$QF" != 0 ]; then
    echo "   [NAO] houve $QF leitura(s) nao conclusiva(s) - algum protocolo pode ter escapado"
  else
    echo "   [ok ] nenhuma leitura falhou"
  fi
  if [ "$MAIOR" = "$ID_ATE" ]; then
    echo "   [NAO] o maior id com resposta e o TETO da faixa ($ID_ATE): pode haver mais acima."
    echo "          Repita com ID_ATE maior, ex.: ID_ATE=$((ID_ATE * 2))"
  else
    echo "   [ok ] o maior id com resposta ($MAIOR) esta abaixo do teto ($ID_ATE): a faixa cobriu tudo"
  fi
  echo
  echo "   Com os dois [ok], essas linhas sao seguramente liberaveis - o triar-presos-mm-qas.sh"
  echo "   imprime o comando de cada uma, um pedido por vez."
  echo
fi
echo "Nada foi alterado."
