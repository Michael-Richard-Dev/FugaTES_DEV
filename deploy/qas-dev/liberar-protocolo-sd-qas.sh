#!/usr/bin/env bash
# LIBERA UMA LINHA DE ORDEM DE VENDA PARA O MOTOR DE SD TENTAR DE NOVO.
#
# POR QUE ELE EXISTE. O motor de SD pula toda chave que ja esteja na tabela de protocolos:
# RegistroProtocolosSdPostgreSql.LerAsync le a tabela INTEIRA, sem filtrar estado, e o worker
# descarta a linha logo no inicio da volta. Entao uma recusa e TERMINAL: corrigir o cadastro no
# Guardian nao faz a ordem voltar a ser tentada.
#
# Em 30/11/2026, no QAS110, a ordem 216/10 foi recusada com
#   {"CodigoItem":["O Item informado nao existe ou nao foi sincronizado com o Guardian Cloud"]}
# O item foi cadastrado no Guardian minutos depois, e o motor continuou pulando a linha. O unico
# jeito de destravar era um "delete" a mao no banco - que funciona e nao deixa rastro nenhum.
#
# ESTA OPERACAO O DESENHO JA PREVIA. A mensagem do proprio CriadorProtocoloSd, quando o envio nao
# conclui, diz: "A linha ficou bloqueada. Confira no Guardian antes de LIBERAR." A liberacao nunca
# tinha sido escrita; este script e ela.
#
# POR QUE NAO FAZER O MOTOR REPROCESSAR SOZINHO. Recusa quase sempre pede correcao humana - item
# ausente, emissor ausente, campo invalido. Repetir a cada 3 minutos geraria ruido no Guardian e no
# journal sem resolver nada, e esconderia o fato de que alguem precisa agir. A liberacao explicita
# mantem o ato visivel e datado.
#
# O QUE E SEGURO LIBERAR, e esta distincao e a razao de o script existir em vez de um "delete":
#
#   CRIADO ....................... NUNCA. Ha protocolo no Guardian; liberar criaria o segundo.
#   RECUSADO + 4xx + sem id ...... seguro. O Guardian respondeu e recusou: nada foi criado.
#   RECUSADO + 5xx ............... exige conferencia. 5xx nao prova que nada foi criado.
#   DESFECHO_DESCONHECIDO ........ exige conferencia. A linha foi RESERVADA antes do envio e o
#                                  desfecho nunca chegou: o protocolo PODE existir la.
#
# O registro da linha vai para o JOURNAL antes de ela sair da tabela, com "logger". Assim a
# liberacao fica onde o operador ja olha, e nao so no terminal de quem a rodou.
#
# Uso:  sudo ./liberar-protocolo-sd-qas.sh {conferir|liberar} AMB=QAS110 CHAVE=216/10 \
#            MOTIVO='item 4000313 cadastrado no Guardian'
#       CONFERIDO_NO_GUARDIAN=1   exigido para 5xx e para DESFECHO_DESCONHECIDO

set -uo pipefail

AMB="${AMB:-}"; CHAVE=""; MOTIVO=""
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*)    AMB="${_a#AMB=}" ;;
    CHAVE=*)  CHAVE="${_a#CHAVE=}" ;;
    MOTIVO=*) MOTIVO="${_a#MOTIVO=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}
MODO=${1:-conferir}
CONFERIDO="${CONFERIDO_NO_GUARDIAN:-0}"

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110." >&2; exit 1; }
. "$TABELA"
test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo."; exit 1; }
case "$MODO" in conferir|liberar) ;; *) echo "Uso: sudo $0 {conferir|liberar} AMB=$NOME CHAVE=216/10 MOTIVO=..." >&2; exit 1 ;; esac
[ -n "$CHAVE" ] || { echo "BLOCKED: falta CHAVE=216/10 (ordem/linha, como no journal)." >&2; exit 1; }
case "$CHAVE" in
  *[!0-9/]*|*/*/*|/*|*/) echo "BLOCKED: CHAVE fora de forma. Esperado ordem/linha, ex.: 216/10." >&2; exit 1 ;;
  */*) ;;
  *) echo "BLOCKED: CHAVE sem a barra. Esperado ordem/linha, ex.: 216/10." >&2; exit 1 ;;
esac

pg() {
  sudo -u postgres psql -h /var/run/postgresql -p 5433 -d "$BANCO" -X -At -F'|' -w \
    -v ON_ERROR_STOP=1 -c "$1" 2>/dev/null || true
}
# Aspas simples dobradas: a chave ja foi validada como digitos e uma barra, entao nao ha injecao
# possivel aqui - mas a forma correta fica escrita de qualquer modo.
Q="${CHAVE//\'/\'\'}"

echo "=============================================================="
echo " LIBERAR LINHA DE SD - $NOME"
echo "=============================================================="
echo "   banco ...... $BANCO"
echo "   unidade .... $UNIDADE_SD   ($(systemctl is-active "$UNIDADE_SD" 2>/dev/null || true))"
echo "   chave ...... $CHAVE"
echo

LINHA="$(pg "select estado, http_status, coalesce(protocolo_id::text,''), codigo_item_guardian,
  codigo_emissor_guardian, coalesce(mensagem_recusa,''), criado_em, atualizado_em, centro
  from fugates.protocolo_sd_ordem_venda where chave_natural='$Q';")"

if [ -z "$LINHA" ]; then
  echo "   Nao ha linha para $CHAVE nesta tabela."
  echo "   Isso quer dizer que o motor NAO esta pulando esta ordem: se ela nao vira protocolo, a"
  echo "   causa e outra - recorte, bloqueio do mapeador, ou a ordem nao vem do SAP. Veja o"
  echo "   SD_MOTOR_VOLTA no journal, que separa as quatro causas."
  exit 0
fi

IFS='|' read -r ESTADO HTTP PROTO ITEM EMISSOR MSG CRIADO ATUALIZADO CENTRO <<< "$LINHA"
echo "   estado ............. $ESTADO"
echo "   http_status ........ $HTTP"
echo "   protocolo_id ....... ${PROTO:-(nulo)}"
echo "   item / emissor ..... $ITEM / $EMISSOR     centro $CENTRO"
echo "   criado / atualizado  $CRIADO / $ATUALIZADO"
[ -n "$MSG" ] && { echo "   mensagem do Guardian:"; printf '      %s\n' "$MSG"; }
echo

# ---------------------------------------------------------------- a decisao
exige_conferencia=0
case "$ESTADO" in
  CRIADO)
    echo "   BLOQUEADO: esta linha tem protocolo ${PROTO:-?} no Guardian."
    echo "   Liberar faria o motor criar um SEGUNDO protocolo para a mesma ordem. Nao ha caso em"
    echo "   que isso seja o certo; se o protocolo de la estiver errado, cancele-o no Guardian."
    exit 1 ;;
  RECUSADO)
    case "$HTTP" in
      4??) echo "   SEGURO: o Guardian respondeu $HTTP e recusou. Nada foi criado la, e o"
           echo "   protocolo_id esta nulo - a reserva local foi feita, o envio foi recusado." ;;
      *)   echo "   EXIGE CONFERENCIA: recusa com HTTP $HTTP. Fora da faixa 4xx nao se pode afirmar"
           echo "   que nada foi criado no Guardian."
           exige_conferencia=1 ;;
    esac ;;
  DESFECHO_DESCONHECIDO)
    echo "   EXIGE CONFERENCIA: a linha foi RESERVADA antes do envio e o desfecho nunca chegou."
    echo "   O protocolo PODE existir no Guardian. Procure por ele antes de liberar - pela"
    echo "   referencia da ordem - e so libere se nao houver."
    exige_conferencia=1 ;;
  *)
    echo "   BLOQUEADO: estado \"$ESTADO\" nao previsto por este script."
    exit 1 ;;
esac

if [ -n "$PROTO" ]; then
  echo
  echo "   BLOQUEADO: ha protocolo_id ($PROTO) gravado, qualquer que seja o estado."
  exit 1
fi

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado."
  [ "$exige_conferencia" = 1 ] \
    && echo "Para liberar: repita com 'liberar', MOTIVO=... e CONFERIDO_NO_GUARDIAN=1 na frente." \
    || echo "Para liberar: repita com 'liberar' e MOTIVO='...'."
  exit 0
fi

# ---------------------------------------------------------------- liberar
[ -n "$MOTIVO" ] || { echo "BLOCKED: falta MOTIVO='...'. A liberacao e um ato seu e fica registrada com a razao."; exit 1; }
[ "${#MOTIVO}" -le 200 ] || { echo "BLOCKED: MOTIVO com mais de 200 caracteres."; exit 1; }
if [ "$exige_conferencia" = 1 ] && [ "$CONFERIDO" != 1 ]; then
  echo "BLOCKED: este caso exige CONFERIDO_NO_GUARDIAN=1."
  echo "         Passar isso e afirmar que voce procurou o protocolo no Guardian e nao o achou."
  echo "         Nao e uma formalidade: se ele existir, liberar cria o segundo."
  exit 1
fi

# O REGISTRO VAI PARA O JOURNAL ANTES DE A LINHA SAIR. Sem isto, a liberacao desaparece junto com
# o terminal de quem a rodou - e o proximo a investigar veria uma ordem recriada sem explicacao.
logger -t fugates-liberar-sd -p user.notice \
  "SD_LINHA_LIBERADA $NOME chave=$CHAVE estado=$ESTADO http=$HTTP item=$ITEM emissor=$EMISSOR centro=$CENTRO conferido_no_guardian=$CONFERIDO motivo=$MOTIVO" \
  2>/dev/null || true
echo "   registrado no journal (tag fugates-liberar-sd)"

APAGADAS="$(pg "with removida as (
    delete from fugates.protocolo_sd_ordem_venda
     where chave_natural='$Q' and protocolo_id is null and estado <> 'CRIADO'
    returning 1)
  select count(*) from removida;")"
if [ "${APAGADAS:-0}" != 1 ]; then
  echo "   BLOCKED: nenhuma linha foi removida (contagem: ${APAGADAS:-0})."
  echo "   O estado mudou entre a conferencia e agora? Rode o 'conferir' outra vez."
  exit 1
fi
echo "   linha removida: a chave $CHAVE voltou a ser elegivel"

echo
echo "=============================================================="
echo " O QUE ACONTECE AGORA"
echo "=============================================================="
echo "  O motor varre a cada 3 minutos. Na proxima volta ele le a ordem, monta o protocolo e"
echo "  envia. Acompanhe:"
echo
echo "     sudo journalctl -u $UNIDADE_SD -n 20 --no-pager | grep -E 'SD_MOTOR_VOLTA|SD_MOTOR_PROTOCOLO'"
echo
echo "  Se recusar de novo, a linha volta para a tabela com a nova mensagem - e este script"
echo "  precisa ser repetido. Enquanto o motor nao reprocessar sozinho, e assim que funciona."
