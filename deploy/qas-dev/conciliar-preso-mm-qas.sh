#!/usr/bin/env bash
# GRAVA NUMA LINHA DE MM PRESA O PROTOCOLO QUE JA EXISTE NO GUARDIAN. Uma linha por execucao.
#
# QUANDO USAR. A linha esta em INDETERMINADO com a mensagem da RESERVA ("Reservado antes do POST"),
# o varrer-protocolos-guardian.sh encontrou protocolo para ela, e o operador decidiu conciliar.
# Reenviar nessa situacao cria um SEGUNDO protocolo; conciliar grava o que existe.
#
# O QUE ESTE SCRIPT AFIRMA, E O QUE ELE NAO AFIRMA. A MIGRATION_007M1 exige, para estado CRIADO:
#
#   CHECK(estado<>'CRIADO' OR (protocolo_id IS NOT NULL AND http_status BETWEEN 200 AND 299))
#
# Ou seja: marcar CRIADO obriga a gravar um http_status 2xx. E NAO HOUVE RESPOSTA HTTP OBSERVADA -
# o POST saiu, o protocolo nasceu, e o status se perdeu junto com o 42501 que impediu o
# FecharAsync. O 200 gravado aqui e INFERENCIA: protocolo nao nasce de resposta de erro, entao
# houve um 2xx, mas qual deles ninguem sabe.
#
# Por isso a mensagem_segura diz de onde veio cada campo. Quem ler a linha meses depois precisa
# saber que o protocolo veio de LEITURA do Guardian e que o HTTP nao foi medido - e nao concluir
# que o motor fechou aquilo normalmente. A alternativa, deixar a linha como estava, manteria no
# banco uma afirmacao FALSA: "aguarda resultado comprovado", quando o resultado existe.
#
# O ID NAO E ACEITO NA PALAVRA. Antes de escrever, o script le o protocolo no Guardian e exige que
# numeroReferencia, o campo adicional 1006 (ambiente) e o 1009 (item) correspondam a esta linha.
# Um id trocado na lista - ou copiado da linha de cima - nao vira protocolo errado gravado. Os
# ambientes compartilham o Guardian e os numeros de pedido colidem entre eles; em 30/11/2026,
# QAS120 e QAS130 tinham ambos o pedido 4500000050 preso.
#
# UMA LINHA POR EXECUCAO, de proposito. Onze UPDATE que afirmam resultado externo nao se fazem de
# uma vez: um erro de triagem em lote vira onze registros errados, e nenhum deles avisa.
#
# As QUATRO conferencias antes de gravar: referencia, ambiente (1006), item (1009) e
# estadoProtocolo=843 - este ultimo e o mesmo criterio do AcmGuardianReconciliation.
#
# Uso:  sudo ./conciliar-preso-mm-qas.sh conferir AMB=QAS130 PEDIDO=4500000014 ITEM=10 PROTOCOLO=143
#       sudo ./conciliar-preso-mm-qas.sh gravar   AMB=QAS130 PEDIDO=4500000014 ITEM=10 PROTOCOLO=143
set -uo pipefail

AMB="${AMB:-}"; ACAO=""; PEDIDO="${PEDIDO:-}"; ITEM="${ITEM:-}"; PROTOCOLO="${PROTOCOLO:-}"
for _a in "$@"; do case "$_a" in
  AMB=*)       AMB="${_a#AMB=}" ;;
  PEDIDO=*)    PEDIDO="${_a#PEDIDO=}" ;;
  ITEM=*)      ITEM="${_a#ITEM=}" ;;
  PROTOCOLO=*) PROTOCOLO="${_a#PROTOCOLO=}" ;;
  conferir|gravar) ACAO="$_a" ;;
esac; done
[ -n "$ACAO" ] || { echo "Uso: sudo $0 {conferir|gravar} AMB=QAS130 PEDIDO=... ITEM=... PROTOCOLO=..."; exit 1; }
for par in "AMB:$AMB" "PEDIDO:$PEDIDO" "ITEM:$ITEM" "PROTOCOLO:$PROTOCOLO"; do
  [ -n "${par#*:}" ] || { echo "Falta ${par%%:*}. Nenhum destes tem padrao."; exit 1; }
done
case "$PROTOCOLO" in ''|*[!0-9]*) echo "PROTOCOLO e um numero."; exit 1 ;; esac
[ "$PROTOCOLO" -gt 0 ] || { echo "PROTOCOLO tem de ser > 0 (o CHECK do banco exige)."; exit 1; }

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA."; exit 1; }
. "$TABELA"

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo."; exit 1; }
command -v curl >/dev/null || { echo "BLOCKED: preciso de curl."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }

SEGREDOS="${SEGREDOS:-/etc/fugates/sd-guardian}"
BASE="${BASE:-https://guardian.cloudprix.com.br}"
TRAB="$(mktemp -d)"; chmod 0700 "$TRAB"
trap 'rm -rf "$TRAB"' EXIT

pgq() { sudo -u postgres psql -p 5433 -d "$BANCO" -At -F'|' -X -v ON_ERROR_STOP=1 -c "$1"; }

echo "=============================================================="
echo " CONCILIAR UMA LINHA DE MM - $NOME"
echo "=============================================================="
echo " pedido $PEDIDO  item $ITEM  ->  protocolo $PROTOCOLO"
echo

# ---------------------------------------------------------------- 1) a linha
# A ASSINATURA INTEIRA, e nao so a chave: se a linha mudou de estado desde a triagem, este
# comando nao deve atingi-la. Zero linhas aqui e resposta, nao erro.
LINHA="$(pgq "select chave_natural||'|'||coalesce(protocolo_id::text,'')||'|'||coalesce(http_status::text,'')
               from fugates.protocolo_mm_pedido_compra
              where pedido='$PEDIDO' and item='$ITEM' and estado='INDETERMINADO'
                and http_status is null and protocolo_id is null
                and mensagem_segura like 'Reservado antes do POST%'")"
if [ -z "$LINHA" ]; then
  echo "NAO ACHEI a linha com a assinatura de 'reservou e nao gravou'. Como ela esta hoje:"
  pgq "select 'estado='||estado||' http='||coalesce(http_status::text,'-')||' protocolo='||coalesce(protocolo_id::text,'-')||' msg='||left(mensagem_segura,50)
         from fugates.protocolo_mm_pedido_compra where pedido='$PEDIDO' and item='$ITEM'" | sed 's/^/   /'
  echo
  echo "Se ela ja foi conciliada ou fechada, nada a fazer. Nada foi alterado."
  exit 1
fi
CHAVE="${LINHA%%|*}"
echo "== a linha existe e esta intacta: chave $CHAVE"

# ---------------------------------------------------------------- 2) o id nao pode estar em uso
# O protocolo_id e UNIQUE. Sem esta conferencia o erro apareceria como violacao de constraint, que
# fala de indice e nao diz que o id pertence a OUTRO pedido.
EMUSO="$(pgq "select pedido||'/'||item from fugates.protocolo_mm_pedido_compra where protocolo_id=$PROTOCOLO")"
if [ -n "$EMUSO" ]; then
  echo "BLOCKED: o protocolo $PROTOCOLO ja esta gravado em $EMUSO."
  echo "         O protocolo_id e UNIQUE. Se $EMUSO estiver errado, resolva aquela linha primeiro."
  exit 1
fi
echo "== o protocolo $PROTOCOLO nao esta gravado em nenhuma linha"

# ---------------------------------------------------------------- 3) o token
for f in carrier-hml-guardian-email carrier-hml-guardian-password carrier-hml-guardian-signature; do
  [ -r "$SEGREDOS/$f" ] || { echo "BLOCKED: nao consigo ler $SEGREDOS/$f"; exit 1; }
done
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
[ "$H" = 200 ] || { echo "BLOCKED: Guardian recusou o token (HTTP $H). Sem conferir o protocolo eu nao gravo."; exit 1; }
python3 -c "
import json,sys
t=json.load(open(sys.argv[1],encoding='utf-8')).get('token')
open(sys.argv[2],'w',encoding='utf-8').write('header = \"Authorization: Bearer '+t+'\"\n')
" "$TRAB/tokres.json" "$TRAB/curl.cfg" || { echo "BLOCKED: resposta de token sem campo 'token'."; exit 1; }
chmod 0600 "$TRAB/curl.cfg"; rm -f "$TRAB/tokres.json"

# ---------------------------------------------------------------- 4) o protocolo e desta linha?
HP="$(curl -s -K "$TRAB/curl.cfg" -o "$TRAB/p.json" -w '%{http_code}' -H 'Accept: application/json' \
      --get "$BASE/api/v1/Guardian/ProtocoloPreCadastro/$PROTOCOLO" --data-urlencode "idAssinatura=$ASSINATURA" || echo 000)"
case "$HP" in
  200) ;;
  404) echo "BLOCKED: o Guardian nao tem protocolo $PROTOCOLO (HTTP 404). Nada foi alterado."; exit 1 ;;
  *)   echo "BLOCKED: leitura do protocolo $PROTOCOLO nao conclusiva (HTTP $HP). NAO gravo sobre consulta falha."; exit 1 ;;
esac

LIDO="$(python3 -c "
import json,sys
d=json.load(open(sys.argv[1],encoding='utf-8'))
amb=item=''
for c in (d.get('camposAdicionais') or []):
    n=str(c.get('numero'))
    if n=='1006': amb=str(c.get('valor') or '')
    if n=='1009': item=str(c.get('valor') or '')
print('|'.join([str(d.get('numeroReferencia') or ''), amb, item, str(d.get('estadoProtocolo'))]))
" "$TRAB/p.json")" || { echo "BLOCKED: corpo do protocolo ilegivel."; exit 1; }

IFS='|' read -r REF AMB_P ITEM_P EST_P <<EOF
$LIDO
EOF
echo
echo "O QUE O GUARDIAN DIZ DO PROTOCOLO $PROTOCOLO:"
printf '   numeroReferencia ... %s   (esperado OC%s)\n' "$REF" "$PEDIDO"
printf '   ambiente (1006) .... %s   (esperado %s)\n' "${AMB_P:-<vazio>}" "$NOME"
printf '   item (1009) ........ %s   (esperado %s)\n' "${ITEM_P:-<vazio>}" "$ITEM"
printf '   estadoProtocolo .... %s\n' "$EST_P"
echo

FALHOU=0
[ "$REF" = "OC$PEDIDO" ] || { echo "   RECUSADO: a referencia nao e deste pedido."; FALHOU=1; }
[ "$AMB_P" = "$NOME" ]   || { echo "   RECUSADO: o ambiente do protocolo nao e o $NOME - os pedidos colidem entre ambientes."; FALHOU=1; }
[ "$ITEM_P" = "$ITEM" ]  || { echo "   RECUSADO: o item do protocolo nao e o $ITEM - um pedido tem um protocolo por item."; FALHOU=1; }
# O 843 NAO E NUMERO MEU: e o criterio que o AcmGuardianReconciliation ja usa.
#
# Aquele caso de uso recusa a conciliacao do ACM quando protocol.State!=843
# (AcmGuardianReconciliation.cs, a condicao que barra junto com a referencia e o hash). Ou seja,
# 843 e o estado em que um pre-cadastro pode ser conciliado; qualquer outro significa que o
# protocolo seguiu a vida - foi cancelado, encerrado, consumido - e gravar CRIADO em cima disso
# afirmaria sobre um protocolo que nao esta mais onde o registro vai dizer que esta.
#
# Na primeira conferencia real, em 30/11/2026, o protocolo 143 veio 843 e eu quase deixei o campo
# apenas impresso, sem guarda. Imprimir um numero e nao conferi-lo e pior que nao mostra-lo: da
# a impressao de que foi verificado.
[ "$EST_P" = 843 ] || { echo "   RECUSADO: estadoProtocolo=$EST_P, e a conciliacao exige 843 - o mesmo criterio do AcmGuardianReconciliation."; FALHOU=1; }
[ "$FALHOU" = 0 ] || { echo; echo "Nada foi alterado."; exit 1; }
echo "== os quatro conferem: este protocolo e desta linha, e esta em estado conciliavel (843)"

MSG="Conciliado pela leitura do protocolo $PROTOCOLO no Guardian em $(date -u +%Y-%m-%d); HTTP nao observado - o desfecho original foi perdido com 42501 no FecharAsync."
echo
echo "O QUE SERA GRAVADO:"
echo "   estado ........... CRIADO"
echo "   protocolo_id ..... $PROTOCOLO   (lido do Guardian, conferido acima)"
echo "   http_status ...... 200          INFERIDO: o CHECK exige 2xx, e protocolo nao nasce de erro"
echo "   mensagem_segura .. $MSG"
echo

if [ "$ACAO" = conferir ]; then
  echo "Nada foi alterado. Para gravar, repita com 'gravar'."
  exit 0
fi

AFETADAS="$(sudo -u postgres psql -p 5433 -d "$BANCO" -At -X -v ON_ERROR_STOP=1 -c \
  "with alvo as (
     update fugates.protocolo_mm_pedido_compra
        set estado='CRIADO', protocolo_id=$PROTOCOLO, http_status=200,
            mensagem_segura='$MSG', atualizado_em=now()
      where chave_natural='$CHAVE' and estado='INDETERMINADO'
        and http_status is null and protocolo_id is null
        and mensagem_segura like 'Reservado antes do POST%'
      returning 1)
   select count(*) from alvo")" || { echo "O banco recusou. Nada foi alterado."; exit 1; }

echo "== linhas gravadas: $AFETADAS"
[ "$AFETADAS" = 1 ] || { echo "ESPERAVA EXATAMENTE 1. Confira a linha antes de seguir."; exit 1; }
echo
echo "COMO A LINHA FICOU:"
pgq "select 'estado='||estado||' http='||http_status||' protocolo='||protocolo_id||E'\n   msg='||mensagem_segura
       from fugates.protocolo_mm_pedido_compra where chave_natural='$CHAVE'" | sed 's/^/   /'
echo
echo "Uma linha conciliada. As outras exigem uma execucao cada."
