#!/usr/bin/env bash
# LIGA A ROTA DE CONTRATOS DO SAP no receptor de um ambiente de qualidade.
#
# POR QUE ESTE SCRIPT EXISTE. O callback.env de um ambiente novo nasce das CHAVES do DEV110 com os
# valores efetivos dele - e o DEV e LoopbackOnly, que nao publica a rota produtiva. Alem disso,
# tres chaves do ingresso privado (Environment, ListenerPort, ApprovalReference) NAO existem no DEV,
# entao nao ha de onde herda-las: nenhum instalador as escreve. No QAS120 e no QAS130 alguem as pos
# a mao, e isso nao ficou registrado em lugar nenhum.
#
# O SINTOMA, encontrado no QAS110 em 27/11/2026: o SAP posta, o nginx traduz, a requisicao CHEGA ao
# receptor - e ele responde 404 com "Request reached the end of the middleware pipeline without
# being handled by application code". A rota nao existe porque o portao que a publica
# (SapContractInboundProductiveComposition + SapCorporatePrivateIngress) nao fechou. 404 nao diz
# qual das sete condicoes faltou, e e por isso que este script confere uma a uma.
#
# O QUE O PORTAO EXIGE (SapCorporatePrivateIngress.TryBinding):
#   SapContractInbound__SecurityMode .............. CorporatePrivateIngress
#   SapContractInbound__ProductiveEnabled ......... true
#   SapInbound__PrivateIngress__Environment ....... o NOME do ambiente
#   SapInbound__PrivateIngress__ListenerPort ...... a porta do receptor daquele ambiente
#   SapInbound__PrivateIngress__ApprovalReference . sua, nao vazia e sem "PREENCHER"
#   SapInbound__PrivateIngress__AllowedSourceAddresses__N .. pelo menos um (o liberar-ip escreve)
#   e DESLIGADAS: OfflineEnabled, AutomaticProcessingEnabled, AcmInboundWindow__Enabled,
#                 FUGATES_INTEGRATION_WORKER_ENABLED, INC005_WORKER_ENABLED, AcmR57__Enabled,
#                 AcmR57__Normal__Enabled
#
# A ultima lista e o que separa RECEBER de PROCESSAR: o receptor aceita e persiste; quem processa
# e o motor de ACM, noutra unidade, com outro arquivo. Ligar um worker aqui faria os dois
# disputarem a mesma fila.
#
# Uso:  sudo ./ligar-ingresso-sap-qas.sh {conferir|aplicar} AMB=QAS110
#       APROVACAO_SAP=<sua referencia>   padrao: OPERATOR_<AMB>_<data UTC>

set -euo pipefail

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
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente." >&2; exit 1; }
. "$TABELA"

ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
ARQ="$ENV_QAS/callback.env"
UNIDADE="${UNIDADE:-$UNIDADE_CB}"
APROVACAO_SAP="${APROVACAO_SAP:-OPERATOR_${NOME}_$(date -u +%Y%m%d)}"

[ -f "$ARQ" ] || { echo "Nao existe $ARQ. Rode antes o instalar-servicos-qas.sh preparar." >&2; exit 1; }

valor() { v="$(grep -m1 "^$1=" "$ARQ" | cut -d= -f2- || true)"; printf '%s' "${v//\"/}"; }

# As que serao escritas: chave|valor
LIGAR=(
  "SapContractInbound__SecurityMode|CorporatePrivateIngress"
  "SapContractInbound__ProductiveEnabled|true"
  "SapInbound__PrivateIngress__Environment|$NOME"
  "SapInbound__PrivateIngress__ListenerPort|$PORTA_RECEPTOR"
  "SapInbound__PrivateIngress__ApprovalReference|$APROVACAO_SAP"
)
# As que TEM de estar desligadas (ausente tambem vale).
DESLIGAR=(
  SapContractInbound__OfflineEnabled
  SapContractInbound__AutomaticProcessingEnabled
  MotorIntegracao__AcmInboundWindow__Enabled
  FUGATES_INTEGRATION_WORKER_ENABLED
  INC005_WORKER_ENABLED
  AcmR57__Enabled
  AcmR57__Normal__Enabled
)

diagnostico() {
  echo "arquivo ..... $ARQ"
  echo "ambiente .... $NOME   receptor na porta $PORTA_RECEPTOR"
  echo
  echo "o que sera escrito:"
  for l in "${LIGAR[@]}"; do
    IFS='|' read -r k v <<< "$l"
    atual="$(valor "$k")"
    [ "$atual" = "$v" ] && estado="ja esta" || estado="de \"${atual:-(ausente)}\" para"
    printf '   %-54s %s %s\n' "$k" "$estado" "$v"
  done
  echo
  echo "o que tem de estar desligado:"
  falta=0
  for k in "${DESLIGAR[@]}"; do
    atual="$(valor "$k")"
    case "${atual,,}" in
      ""|false) printf '   %-54s %s\n' "$k" "${atual:-(ausente)}  ok" ;;
      *) printf '   %-54s %s  LIGADO - o portao nao fecha\n' "$k" "$atual"; falta=1 ;;
    esac
  done
  ips="$(grep -c "^SapInbound__PrivateIngress__AllowedSourceAddresses__" "$ARQ" || true)"
  echo
  echo "IPs permitidos na aplicacao: $ips"
  [ "$ips" -gt 0 ] || { echo "   NENHUM: a rota existiria e recusaria todos. Rode antes o liberar-ip-qas.sh."; falta=1; }
  return $falta
}

# O teste que distingue "rota publicada" de "rota inexistente", sem depender do SAP.
#
# De dentro da VM a origem e 127.0.0.1, que NAO esta na lista de permitidos - entao a resposta
# esperada e 403 (a guarda do ingresso), e nao 200. O que importa aqui e so uma coisa: qualquer
# coisa DIFERENTE de 404 prova que a rota passou a existir.
sondar() {
  code="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
    -H 'Content-Type: application/json' -d '{}' \
    "http://127.0.0.1:$PORTA_RECEPTOR/api/v1/integracoes/sap/contratos" || echo 000)"
  case "$code" in
    404) echo "   404 - a rota AINDA nao existe" ;;
    000) echo "   sem resposta - o receptor esta no ar?" ;;
    *)   echo "   $code - a rota existe (403 daqui e o esperado: 127.0.0.1 nao esta na lista)" ;;
  esac
}

case "${1:-conferir}" in

conferir)
  diagnostico || true
  echo
  echo "a rota responde hoje?"
  sondar
  echo
  echo "Nada foi alterado."
  ;;

aplicar)
  if ! diagnostico; then
    echo
    echo "PAREI: resolva o que esta marcado acima antes - escrever as cinco chaves com uma delas"
    echo "pendente deixaria o portao fechado do mesmo jeito, e com cara de aplicado."
    exit 1
  fi
  COPIA="$ARQ.bak-$(date -u +%Y%m%dT%H%M%SZ)"
  cp -a "$ARQ" "$COPIA"
  echo
  echo "== copia de seguranca: $COPIA"
  for l in "${LIGAR[@]}"; do
    IFS='|' read -r k v <<< "$l"
    if grep -qE "^$k=" "$ARQ"; then
      sed -i "s|^$k=.*|$k=$v|" "$ARQ"
    else
      printf '%s=%s\n' "$k" "$v" >> "$ARQ"
    fi
  done
  echo "== cinco chaves escritas"
  echo "== reiniciando $UNIDADE"
  systemctl restart "$UNIDADE"
  sleep 3
  echo "   estado: $(systemctl is-active "$UNIDADE")"
  echo
  echo "a rota responde agora?"
  sondar
  echo
  echo "Se continuar 404, o journal do receptor diz qual condicao faltou:"
  echo "   sudo journalctl -u $UNIDADE -n 40 --no-pager"
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar} AMB=$NOME" >&2; exit 1 ;;

esac
