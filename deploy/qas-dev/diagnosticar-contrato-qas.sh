#!/usr/bin/env bash
# QUANDO UM CONTRATO DO SAP CHEGAR: chegou? onde parou? o que falta?
#
# So LE. Nenhuma linha deste script altera nginx, servico, banco ou arquivo.
#
# POR QUE ELE EXISTE. A cadeia tem cinco paradas - nginx, receptor, banco, motor, Guardian - e cada
# uma falha com um sintoma diferente que se parece com o da outra:
#
#   nada no log do nginx ....... o SAP nao chegou a postar, ou postou noutra URL
#   403 no log do nginx ........ o IP de origem nao esta na lista DO NGINX
#   404 no receptor ............ a rota nao esta publicada (ver ligar-ingresso-sap-qas.sh)
#   403 JSON no receptor ....... o IP nao esta na lista DA APLICACAO, que e outra lista
#   contrato no banco e nada ... o motor nao acordou, ou o recorte nao o alcanca
#   R170_..._MAPPING_REQUIRED .. chegou inteiro e parou na guarda de mapeamento - o caso esperado
#
# O ultimo nao e falha: e o motor dizendo QUAL parceiro falta aprovar, antes de mandar ao Guardian
# um codigo de emissor que ninguem aprovou para este ambiente.
#
# Uso:  sudo ./diagnosticar-contrato-qas.sh AMB=QAS110  [N=10]

set -uo pipefail

AMB="${AMB:-}"
N="${N:-10}"
for _a in "$@"; do
  case "$_a" in
    AMB=*) AMB="${_a#AMB=}" ;;
    N=*)   N="${_a#N=}" ;;
  esac
done

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente." >&2; exit 1; }
. "$TABELA"

LOG_NGINX="/var/log/nginx/fugates-toledo-route-$SUF_ROTA.log"
pg() { sudo -u postgres psql -h /var/run/postgresql -p 5433 -d "$BANCO" -X -At -F'|' -w -v ON_ERROR_STOP=1 -c "$1" 2>/dev/null; }

echo "=============================================================="
echo " $NOME - receptor $UNIDADE_CB (porta $PORTA_RECEPTOR), banco $BANCO"
echo "=============================================================="

echo
echo "1) O NGINX VIU CHEGAR?"
echo
echo "   ATENCAO AO QUE ESTE PASSO NAO VE. Os blocos de CONTRATO do SAP nao tem access_log"
echo "   proprio - diferente dos de /venda e /recebimento, que tem. Conferido em 27/11/2026:"
echo "   o SAP postou duas vezes, a requisicao CHEGOU ao receptor, e nao ha uma linha dela em"
echo "   log de acesso nenhum. Entao, para contrato, a ausencia aqui NAO prova que nao chegou:"
echo "   quem prova e o passo 2, que le o journal do receptor."
echo
if [ -f "$LOG_NGINX" ]; then
  echo "   ultimas linhas de $(basename "$LOG_NGINX")  (venda e recebimento, nao contrato):"
  tail -n 4 "$LOG_NGINX" | sed 's/^/      /'
  [ -s "$LOG_NGINX" ] || echo "      (vazio)"
else
  echo "   $LOG_NGINX nao existe - a rota foi instalada? (instalar-rotas-qas.sh)"
fi
echo
echo "   recusas do nginx por lista de IP (error.log), que valem para QUALQUER rota:"
grep -h "access forbidden by rule" /var/log/nginx/error.log 2>/dev/null \
  | grep -E "contratos-$SUF_ROTA|contratos " | tail -n 3 | sed 's/^/      /' \
  || echo "      (nenhuma recusa recente)"

echo
echo "2) O RECEPTOR RESPONDEU O QUE? (ultimas respostas da rota de contratos)"
journalctl -u "$UNIDADE_CB" -n 200 --no-pager 2>/dev/null \
  | grep -E "integracoes/sap/contratos" | tail -n 6 | sed 's/^/   /' \
  || echo "   (nenhuma requisicao de contrato no journal recente)"

echo
echo "3) O CONTRATO ENTROU NO BANCO? (os $N mais recentes)"
printf '   %-14s %-5s %-6s %-6s %-14s %-12s %s\n' CONTRATO VERS CENTRO ITEM PARCEIRO MATERIAL RECEBIDO
pg "select v.numero_contrato, v.versao,
           coalesce(v.payload_contrato->>'Centro','?'),
           coalesce(v.payload_contrato->>'Item','?'),
           coalesce(v.payload_contrato->>'IdParceiro','?'),
           coalesce(v.payload_contrato->>'Material','?'),
           to_char(v.criado_em,'DD/MM HH24:MI')
    from fugates.contrato_sap_toledo_versao v
    order by v.criado_em desc limit $N;" \
  | while IFS='|' read -r c vr ce it pa ma qd; do
      [ -n "${c:-}" ] || continue
      printf '   %-14s %-5s %-6s %-6s %-14s %-12s %s\n' "$c" "$vr" "$ce" "$it" "$pa" "$ma" "$qd"
    done

echo
echo "4) ONDE O MOTOR PAROU? (projecao funcional)"
printf '   %-38s %-28s %-34s %s\n' INTEGRACAO ETAPA ERRO REPROC
pg "select p.integracao_id, coalesce(p.etapa_funcional,'-'), coalesce(p.erro_codigo,'-'),
           coalesce(p.erro_reprocessavel::text,'-')
    from fugates.projecao_resultado_fluxo_mvp p
    order by p.atualizado_em desc limit $N;" \
  | while IFS='|' read -r id et er rp; do
      [ -n "${id:-}" ] || continue
      printf '   %-38s %-28s %-34s %s\n' "$id" "$et" "$er" "$rp"
    done

echo
echo "5) O MOTOR ESTA CICLANDO?"
printf '   unidade: %s\n' "$(systemctl is-active "$UNIDADE_ACM" 2>/dev/null)"
journalctl -u "$UNIDADE_ACM" -n 6 --no-pager 2>/dev/null | grep -E "CYCLE|NO_WORK|ERRO|erro|Exception" | tail -n 4 | sed 's/^/   /'

echo
echo "6) FALTA APROVAR ALGUM PARCEIRO? (pares parceiro+centro dos contratos recentes)"
echo "   A linha abaixo ja vai com PARCEIRO e CENTRO preenchidos. O EMISSOR e o unico valor"
echo "   que voce tem de buscar NO GUARDIAN - este script nao o deriva do padrao dos outros,"
echo "   e o mapear-parceiro-acm-qas.sh tambem nao: para esse numero nao ha base de comparacao."
echo
pg "select distinct coalesce(v.payload_contrato->>'IdParceiro','?'), coalesce(v.payload_contrato->>'Centro','?')
    from fugates.contrato_sap_toledo_versao v
    where v.criado_em > now() - interval '30 days';" \
  | while IFS='|' read -r pa ce; do
      [ -n "${pa:-}" ] && [ "$pa" != '?' ] || continue
      echo "   sudo bash ~/mapear-parceiro-acm-qas.sh conferir AMB=$NOME PARCEIRO=$pa CENTRO=$ce EVIDENCIA=$NOME-ACM-$(date -u +%Y%m%d) EMISSOR="
    done
echo "   (acrescente o codigo do emissor no fim da linha, depois de EMISSOR=)"
