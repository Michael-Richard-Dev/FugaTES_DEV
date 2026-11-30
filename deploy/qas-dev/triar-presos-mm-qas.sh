#!/usr/bin/env bash
# CLASSIFICA AS LINHAS DE MM PRESAS EM "Reservado antes do POST", e NAO libera nenhuma.
#
# SO LE. Nenhuma linha deste script escreve no banco, e nenhuma faz POST no Guardian: as duas
# consultas sao GET. Nenhum valor de credencial e impresso.
#
# O PROBLEMA QUE ELE RESOLVE. Uma linha com estado INDETERMINADO e a mensagem da RESERVA
# ("Reservado antes do POST; aguarda resultado comprovado") nao diz se o POST saiu. Ela e o que
# sobra quando o motor reservou e nao conseguiu gravar o desfecho - e ate 30/11/2026 isso
# acontecia em TODO envio nos tres QAS, porque o papel MM nao tinha o UPDATE por coluna que a
# MIGRATION_007M1 da ao do DEV110. Ver AMBIENTE_QAS110.md.
#
# E O RISCO E ASSIMETRICO. Apagar a linha faz o pedido ser tratado como novo no proximo ciclo
# (o EnvioAutomaticoMm pula toda chave ja reservada, entao enquanto ela existe nada acontece).
# Se o POST original TIVER saido e criado protocolo, apagar duplica o protocolo no Guardian.
# Nao ha como desfazer isso do lado de ca.
#
# O QUE DA PROVA, E O QUE NAO DA. Quando falta cadastro, o Guardian RECUSA o pre-cadastro - foi
# medido no QAS110 em 30/11/2026, com o pedido 4500001674: HTTP 400 e nada criado, confirmado
# pelo operador olhando o Guardian. Entao:
#
#   emissor ou material AUSENTE (404) ou INATIVO  -> o POST nao poderia ter criado nada.
#                                                     A linha e seguramente liberavel.
#   os dois CONFIRMADOS                           -> o POST pode ter passado. SO O OPERADOR
#                                                     olhando o Guardian decide.
#   consulta nao conclusiva (401, 403, outro)     -> NAO DECIDE NADA. Vai para o balde manual.
#
# A terceira linha e a que importa: 401 e 403 nao sao "nao existe". Tratar consulta falha como
# ausencia e o jeito de duplicar protocolo achando que se estava sendo cuidadoso.
#
# DUAS ESCOLHAS DELIBERADAS, escritas porque implicitas elas viram armadilha:
#
# 1. CONSULTA NAO CONCLUSIVA VENCE AUSENCIA PROVADA. Se o material e ausente mas a consulta do
#    emissor falhou com 403, o veredito e NAO_DECIDO - mesmo que a ausencia do material, por si,
#    ja garanta que o Guardian recusaria. E conservador de proposito: o ganho de ser esperto aqui
#    e poupar algumas conferencias manuais, e o custo de errar e um protocolo duplicado que nao
#    se desfaz. Se um dia houver motivo, basta inverter a ordem dos casos do "case".
#
# 2. "EMISSOR AUSENTE => O GUARDIAN RECUSA" E EXTRAPOLACAO, nao medicao. O que foi medido em
#    30/11/2026 e o MATERIAL: pedido 4500001674, material 1000080 ausente, HTTP 400, nada criado.
#    Que um emissor ausente produza o mesmo 400 e o comportamento esperado do pre-cadastro, mas
#    nao foi observado. Na primeira linha classificada por emissor ausente, vale conferir no
#    Guardian uma vez e, confirmada, apagar esta ressalva.
#
# Uso:  sudo ./triar-presos-mm-qas.sh AMB=QAS130
set -uo pipefail

AMB="${AMB:-}"
for _a in "$@"; do case "$_a" in AMB=*) AMB="${_a#AMB=}" ;; esac; done
[ -n "$AMB" ] || { echo "Falta AMB. Ex.: sudo $0 AMB=QAS130"; exit 1; }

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
echo " LINHAS DE MM PRESAS NO $NOME"
echo "=============================================================="
echo " banco ..... $BANCO"
echo " papel ..... $PAPEL_MM"
echo " SO LE: nenhuma escrita no banco, nenhum POST no Guardian."
echo

pgq() { sudo -u postgres psql -p 5433 -d "$BANCO" -At -F'|' -X -v ON_ERROR_STOP=1 -c "$1"; }

# ---------------------------------------------------------------- o retrato do banco
echo "COMO ESTAO AS LINHAS HOJE:"
pgq "select estado||' | http='||coalesce(http_status::text,'-')||' | '||count(*)||' linha(s) | '||left(min(mensagem_segura),44)
       from fugates.protocolo_mm_pedido_compra group by estado, http_status, left(mensagem_segura,44) order by 1" \
  | sed 's/^/   /'
echo

# A ASSINATURA EXATA DE "RESERVOU E NAO GRAVOU": estado INDETERMINADO, sem http, sem protocolo, e
# a mensagem da reserva. Qualquer uma dessas tres ausencias ja mudaria o caso, por isso as tres
# entram na clausula - e nao so o estado.
PRESOS="$(pgq "select pedido||'|'||item||'|'||chave_natural
                 ||'|'||coalesce(payload_json::jsonb->'dadosProtocoloPreCadastro'->>'codigoEmissor','')
                 ||'|'||coalesce(payload_json::jsonb->'dadosProtocoloPreCadastro'->>'codigoItem','')
               from fugates.protocolo_mm_pedido_compra
              where estado='INDETERMINADO' and http_status is null and protocolo_id is null
                and mensagem_segura like 'Reservado antes do POST%'
              order by criado_em")"

if [ -z "$PRESOS" ]; then
  echo "Nenhuma linha com a assinatura de 'reservou e nao gravou'. Nada a triar."
  exit 0
fi
QUANTOS="$(printf '%s\n' "$PRESOS" | wc -l | tr -d ' ')"
echo "A TRIAR: $QUANTOS linha(s)."
echo

# ---------------------------------------------------------------- o token
# A SENHA E O TOKEN NUNCA VAO EM ARGUMENTO. O corpo vai por arquivo 0600 e o cabecalho
# Authorization vai por arquivo de configuracao do curl (-K), que tambem e 0600. Argumento de
# processo e legivel por qualquer um na maquina pelo /proc.
for f in carrier-hml-guardian-email carrier-hml-guardian-password carrier-hml-guardian-signature; do
  [ -r "$SEGREDOS/$f" ] || { echo "BLOCKED: nao consigo ler $SEGREDOS/$f"; exit 1; }
done

# AS ASPAS LITERAIS SAO O DETALHE QUE CUSTOU TEMPO em 30/11/2026. O valor da assinatura esta
# gravado COM aspas em alguns arquivos de ambiente; o systemd as remove ao montar o Environment,
# mas quem le o arquivo cru nao. Mandar "\"133289\"" ao Guardian da HTTP 400, e a mensagem nao diz
# que o problema sao as aspas. Por isso aqui se remove aspas e espaco, e se exige digitos.
ASSINATURA="$(tr -d '"'"'"' \t\r\n' < "$SEGREDOS/carrier-hml-guardian-signature")"
case "$ASSINATURA" in
  ''|*[!0-9]*) echo "BLOCKED: a assinatura lida nao e um numero (nao imprimo o valor). Confira $SEGREDOS/carrier-hml-guardian-signature."; exit 1 ;;
esac

python3 - "$SEGREDOS" "$ASSINATURA" > "$TRAB/token-req.json" <<'PY'
import json,sys,pathlib
d=pathlib.Path(sys.argv[1])
def ler(n): return d.joinpath(n).read_text(encoding="utf-8").strip().strip('"').strip("'")
print(json.dumps({"email":ler("carrier-hml-guardian-email"),
                  "password":ler("carrier-hml-guardian-password"),
                  "assinatura":sys.argv[2]}))
PY
chmod 0600 "$TRAB/token-req.json"

HTTP_TOKEN="$(curl -s -o "$TRAB/token-res.json" -w '%{http_code}' \
  -X POST "$BASE/api/v2/CreateToken" -H 'Content-Type: application/json' \
  --data-binary "@$TRAB/token-req.json" || echo 000)"
rm -f "$TRAB/token-req.json"

if [ "$HTTP_TOKEN" != 200 ]; then
  echo "BLOCKED: o Guardian recusou o token (HTTP $HTTP_TOKEN). Sem token nao consulto nada, e"
  echo "         SEM CONSULTA NAO CLASSIFICO: chamar tudo de 'liberavel' aqui seria o erro grave."
  exit 1
fi
python3 -c "
import json,sys
t=json.load(open(sys.argv[1],encoding='utf-8')).get('token')
open(sys.argv[2],'w',encoding='utf-8').write('header = \"Authorization: Bearer '+t+'\"\n')
" "$TRAB/token-res.json" "$TRAB/curl.cfg" || { echo "BLOCKED: resposta de token sem campo 'token'."; exit 1; }
chmod 0600 "$TRAB/curl.cfg"
rm -f "$TRAB/token-res.json"
echo "== token obtido (nao impresso)"
echo

# ---------------------------------------------------------------- as consultas
# Devolve: CONFIRMADO | AUSENTE | INATIVO | NAO_CONCLUSIVO:<http>
consultar() { # $1=Emissor|Item  $2=codigo
  local caminho="$1" codigo="$2" http corpo
  [ -n "$codigo" ] && [ "$codigo" != null ] || { echo "NAO_CONCLUSIVO:sem-codigo"; return; }
  corpo="$TRAB/res.json"
  http="$(curl -s -K "$TRAB/curl.cfg" -o "$corpo" -w '%{http_code}' -H 'Accept: application/json' \
          --get "$BASE/api/v0/Guardian/$caminho/$codigo" --data-urlencode "idAssinatura=$ASSINATURA" || echo 000)"
  case "$http" in
    404) echo "AUSENTE"; return ;;
    200) ;;
    *)   echo "NAO_CONCLUSIVO:$http"; return ;;
  esac
  # "estado" 1 e ativo. O portao do motor recusa inativo do mesmo jeito que recusa ausente, e o
  # POST tambem nao sairia - por isso inativo tambem e prova.
  python3 -c "
import json,sys
try: d=json.load(open(sys.argv[1],encoding='utf-8'))
except Exception: print('NAO_CONCLUSIVO:corpo'); sys.exit()
print('CONFIRMADO' if d.get('estado')==1 else ('INATIVO' if d.get('estado') in (0,1) else 'NAO_CONCLUSIVO:estado'))
" "$corpo"
}

printf '   %-12s %-5s %-12s %-12s %s\n' PEDIDO ITEM EMISSOR MATERIAL VEREDITO
LIBERAVEIS="$TRAB/liberaveis.txt"; : > "$LIBERAVEIS"
MANUAIS=0; INCERTOS=0
while IFS='|' read -r pedido item chave emissor material; do
  [ -n "$pedido" ] || continue
  ve="$(consultar Emissor "$emissor")"
  vm="$(consultar Item "$material")"
  case "$ve:$vm" in
    *NAO_CONCLUSIVO*) veredito="NAO_DECIDO - consulta nao conclusiva"; INCERTOS=$((INCERTOS+1)) ;;
    AUSENTE:*|INATIVO:*|*:AUSENTE|*:INATIVO)
      veredito="LIBERAVEL - o portao barraria o POST"
      printf '%s|%s|%s\n' "$pedido" "$item" "$chave" >> "$LIBERAVEIS" ;;
    CONFIRMADO:CONFIRMADO) veredito="CONFERIR NO GUARDIAN - o POST pode ter passado"; MANUAIS=$((MANUAIS+1)) ;;
    *) veredito="NAO_DECIDO - combinacao inesperada ($ve:$vm)"; INCERTOS=$((INCERTOS+1)) ;;
  esac
  printf '   %-12s %-5s %-12s %-12s %s\n' "$pedido" "$item" "$ve" "$vm" "$veredito"
done <<EOF
$PRESOS
EOF

QL="$(wc -l < "$LIBERAVEIS" | tr -d ' ')"
echo
echo "=============================================================="
echo " RESUMO: $QL liberavel(is), $MANUAIS para conferir no Guardian, $INCERTOS sem veredito"
echo "=============================================================="
echo

if [ "$QL" != 0 ]; then
  echo "AS LIBERAVEIS, uma linha de comando por pedido - DE PROPOSITO."
  echo
  echo "Nao ha um comando que apague todas: cada apagamento devolve UM pedido ao ciclo, e um"
  echo "comando em lote transforma um erro de triagem em varios protocolos duplicados. A clausula"
  echo "repete a assinatura inteira, para nao atingir linha que tenha mudado de estado no meio."
  echo
  while IFS='|' read -r pedido item chave; do
    echo "  sudo -u postgres psql -p 5433 -d $BANCO -c \"delete from fugates.protocolo_mm_pedido_compra where chave_natural='$chave' and estado='INDETERMINADO' and http_status is null and protocolo_id is null and mensagem_segura like 'Reservado antes do POST%'\""
  done < "$LIBERAVEIS"
  echo
fi

if [ "$MANUAIS" != 0 ] || [ "$INCERTOS" != 0 ]; then
  echo "AS OUTRAS NAO SE LIBERAM POR AQUI. Para cada uma, procure no Guardian se ja existe"
  echo "protocolo do pedido. Se existir, a linha e caso de CONCILIACAO - gravar o protocolo que"
  echo "existe -, e nao de reenvio. Se nao existir, ela volta a ser liberavel."
  echo
fi
echo "Nada foi alterado."
