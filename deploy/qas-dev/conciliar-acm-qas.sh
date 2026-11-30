#!/usr/bin/env bash
# CONCILIA UMA INTEGRACAO DE ACM COM O QUE EXISTE NO GUARDIAN.
#
# Ele NAO cria nada no Guardian. Ele LE de la - o contrato por SOAP, o protocolo por REST - e,
# se o que esta la casar com o que o FugaTES queria enviar, acerta o registro local.
#
# POR QUE ELE EXISTE. Em 30/11/2026 o contrato 0000000049 do QAS110 ficou travado em
# R170_PARTNER_MAPPING_REQUIRED, e o reenvio manual nao o alcanca: o codigo so admite reenviar uma
# versao IMACULADA (ver AcmManualRetry.PendingLatest), e esta ja tem journal, tentativa e etapa.
# Contrato e protocolo foram entao criados A MAO no Guardian - contrato sequencial 1671, protocolo
# 197 - e os dois lados ficaram discordando: no Guardian existe, no FugaTES diz bloqueado.
#
# EDITAR O BANCO PARA "ACERTAR" ISSO SERIA FALSIFICAR. O journal existe justamente para impedir
# envio duplicado; escrever nele que houve envio que o FugaTES nao fez destroi a unica prova que
# ele tem. A superficie de conciliacao faz o oposto: ela PERGUNTA ao Guardian e so escreve o que
# a resposta sustenta.
#
# O QUE ELA EXIGE, e esta e a parte que nao estava escrita em lugar nenhum:
#
#   guardianReconciliationFile no perfil ... o instalador nao o escreve
#   environment ........................... igual ao ambiente declarado no perfil
#   normal.ambiente ....................... igual ao environment. O normal-options.json gerado
#                                           pelo autorizar-reenvio NAO traz "ambiente" (a chave
#                                           nao existe no acm-motor.env), entao ela e injetada
#                                           aqui - sem isso a validacao recusa o arquivo inteiro
#   protocolReadSignatureId ............... inteiro > 0
#   guardian.baseUrl ...................... exatamente https://guardian.cloudprix.com.br/
#   guardian.contratoSoapEndpoint ......... exatamente o .asmx do 192.168.17.91
#   guardian.contratoSoapEnvironment ...... HML, e InternalHmlHttpApproved true
#   guardian.timeout ...................... > 0 e <= 20s
#
# Uso:  sudo ./conciliar-acm-qas.sh {conferir|aplicar|reverter} AMB=QAS110 \
#            INTEGRACAO=<guid> PROTOCOLO=197 ASSINATURA=133289

set -uo pipefail

AMB="${AMB:-}"; INTEGRACAO=""; PROTOCOLO=""; ASSINATURA=""
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*)        AMB="${_a#AMB=}" ;;
    INTEGRACAO=*) INTEGRACAO="${_a#INTEGRACAO=}" ;;
    PROTOCOLO=*)  PROTOCOLO="${_a#PROTOCOLO=}" ;;
    ASSINATURA=*) ASSINATURA="${_a#ASSINATURA=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}
MODO=${1:-conferir}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110." >&2; exit 1; }
. "$TABELA"
test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }
case "$MODO" in conferir|aplicar|reverter) ;; *) echo "Uso: sudo $0 {conferir|aplicar|reverter} AMB=$NOME INTEGRACAO=<guid> PROTOCOLO=197 ASSINATURA=133289" >&2; exit 1 ;; esac

DIR_CMD="$DIR_PADRAO/comando-retry"
PERFIL="$DIR_CMD/perfil.json"
NORMAL="$DIR_CMD/normal-options.json"
RECON="$DIR_CMD/guardian-reconciliation.json"
MOTOR_ENV="$DIR_PADRAO/acm-motor.env"
UNIDADE="$UNIDADE_COMANDO"
SELO=$(date -u +%Y%m%dT%H%M%SZ)

[ -f "$PERFIL" ] || { echo "BLOCKED: falta $PERFIL."; exit 1; }

echo "=============================================================="
echo " CONCILIACAO COM O GUARDIAN - $NOME"
echo "=============================================================="
echo "   unidade .... $UNIDADE   ($(systemctl is-active "$UNIDADE" 2>/dev/null || true))"
echo "   perfil ..... $PERFIL"

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO="$(ls -1t "$PERFIL".bak.concilia.* 2>/dev/null | head -1 || true)"
  [ -n "$ULTIMO" ] || { echo "BLOCKED: nenhum backup .bak.concilia.* de $PERFIL."; exit 1; }
  cat "$ULTIMO" > "$PERFIL"; rm -f "$RECON"
  systemctl restart "$UNIDADE"; sleep 5
  echo "-- perfil restaurado e $RECON removido"
  echo "-- unidade: $(systemctl is-active "$UNIDADE")"
  exit 0
fi

[ -n "$INTEGRACAO" ] || { echo "BLOCKED: falta INTEGRACAO=<guid>." ; exit 1; }
[ -n "$PROTOCOLO" ] && [ -z "${PROTOCOLO//[0-9]/}" ] || { echo "BLOCKED: falta PROTOCOLO=<numero>, o id que o Guardian devolveu."; exit 1; }
[ -n "$ASSINATURA" ] && [ -z "${ASSINATURA//[0-9]/}" ] && [ "$ASSINATURA" -gt 0 ] 2>/dev/null || {
  echo "BLOCKED: falta ASSINATURA=<inteiro>, a assinatura do Guardian para ler o protocolo."
  echo "         A validacao exige EffectiveProtocolReadSignatureId > 0; sem ela o arquivo e recusado."
  exit 1; }

# ESTE SCRIPT GERA O NORMAL, em vez de herda-lo de uma execucao do autorizador.
#
# Ate 30/11/2026 ele exigia que o autorizar-reenvio-acm-qas.sh tivesse rodado antes, porque o
# arquivo nascia la. Quebrou na primeira tentativa: o "reverter" daquele script apaga os arquivos
# que ele criou, e a conciliacao ficou sem insumo. Agora os dois chamam o mesmo gerador.
GERADOR="$(dirname "$0")/gerar-normal-options-acm.sh"
[ -f "$GERADOR" ] || { echo "BLOCKED: falta o $GERADOR."; exit 1; }
echo "=== gerando $NORMAL ==="
bash "$GERADOR" AMB="$NOME" ASSINATURA="$ASSINATURA" SAIDA="$NORMAL" || {
  echo "BLOCKED: nao consegui gerar o $NORMAL."; exit 1; }
chmod 0400 "$NORMAL"; chown "$(stat -c %U "$PERFIL"):$(stat -c %G "$PERFIL")" "$NORMAL" 2>/dev/null || true

echo "   integracao . $INTEGRACAO"
echo "   protocolo .. $PROTOCOLO"
echo

echo "=== montando $RECON ==="
SOAP="$(grep -m1 '^Guardian__ContratoSoapEndpoint=' "$MOTOR_ENV" | cut -d= -f2- || true)"
BASE="$(grep -m1 '^Guardian__BaseUrl=' "$MOTOR_ENV" | cut -d= -f2- || true)"
ROTA="$(grep -m1 '^Guardian__PreCadastroEndpoint=' "$MOTOR_ENV" | cut -d= -f2- || true)"

rm -f "$RECON"
if ! python3 - "$NORMAL" "$NOME" "$BASE" "$SOAP" "$ROTA" "$RECON" <<'PY'
import json,sys
normal_path,ambiente,base,soap,rota,saida=sys.argv[1:7]
normal=json.load(open(normal_path,encoding="utf-8"))
# O "ambiente" NAO vem do acm-motor.env: a chave AcmR57__Normal__Ambiente nao existe la, entao o
# normal-options.json gerado pelo autorizador nasce sem ela. A validacao da conciliacao exige
# normal.ambiente == environment, e sem esta linha o arquivo inteiro e recusado.
# "ambiente" ja vem do gerador compartilhado; aqui so se confere.
assinatura=normal.get("dynamicEmitterSignatureId") or 0
if not isinstance(assinatura,int) or assinatura<=0:
    sys.exit("   BLOCKED: o normal-options.json nao traz dynamicEmitterSignatureId > 0.")
cfg={"environment":ambiente,"protocolReadSignatureId":assinatura,"normal":normal,
     "guardian":{"baseUrl":base,"timeout":"00:00:20","preCadastroEndpoint":rota,
                 "contratoSoapEndpoint":soap,"contratoSoapEnvironment":"HML",
                 "contratoSoapInternalHmlHttpApproved":True}}
json.dump(cfg,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
print("   environment=%s  assinatura=%d"%(ambiente,assinatura))
print("   guardian.baseUrl=%s"%base)
print("   guardian.contratoSoapEndpoint=%s"%soap)
PY
then echo "BLOCKED: nao consegui montar o $RECON. Nada foi alterado."; rm -f "$RECON"; exit 1; fi
chmod 0400 "$RECON"; chown "$(stat -c %U "$PERFIL"):$(stat -c %G "$PERFIL")" "$RECON" 2>/dev/null || true

if [ "$MODO" = conferir ]; then
  echo
  echo "Arquivo montado, mas o perfil NAO foi alterado e a unidade nao foi reiniciada."
  echo "Para seguir: repita com 'aplicar'."
  exit 0
fi

# ---------------------------------------------------------------- aplicar
cp -a "$PERFIL" "$PERFIL.bak.concilia.$SELO"
echo "== backup: $PERFIL.bak.concilia.$SELO"
TMP_P="$(mktemp)"; chmod 0600 "$TMP_P"
CRED="$(mktemp)"; chmod 0600 "$CRED"
CORPO="$(mktemp)"; chmod 0600 "$CORPO"
RESPF="$(mktemp)"; chmod 0600 "$RESPF"
limpar() { rm -f "$TMP_P" "$CRED" "$CORPO" "$RESPF"; }
trap limpar EXIT

if ! python3 - "$PERFIL" "$RECON" "$TMP_P" <<'PY'
import json,sys
p,recon,saida=sys.argv[1],sys.argv[2],sys.argv[3]
d=json.load(open(p)); d["guardianReconciliationFile"]=recon
json.dump(d,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
then echo "BLOCKED: nao consegui montar o perfil."; rm -f "$RECON"; exit 1; fi
cat "$TMP_P" > "$PERFIL"
echo "== perfil: guardianReconciliationFile escrito"

restaurar() {
  cat "$PERFIL.bak.concilia.$SELO" > "$PERFIL"; rm -f "$RECON"
  systemctl restart "$UNIDADE" || true
  echo "   Revertido: perfil e arquivo de conciliacao desfeitos."
}
systemctl restart "$UNIDADE"; sleep 5
if ! systemctl is-active --quiet "$UNIDADE"; then
  echo "   BLOCKED: a unidade nao subiu. Ultimas linhas:"
  journalctl -u "$UNIDADE" --since "-2 min" --no-pager -q 2>/dev/null | tail -14 | sed 's/^/     /' || true
  restaurar; exit 1
fi
echo "== unidade ativa com a conciliacao carregada"

CHAVE="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["credentialFile"])' "$PERFIL")"
printf 'header = "Authorization: Bearer %s"\n' "$(tr -d '\r\n' < "$CHAVE")" > "$CRED"
URL="http://127.0.0.1:$PORTA_COMANDO/api/v1/acm/manual-retry/$INTEGRACAO/guardian"

echo
echo "=== previa: o que o Guardian diz (nada e escrito) ==="
ST="$(curl -s -o "$RESPF" -w '%{http_code}' -K "$CRED" "$URL?protocolId=$PROTOCOLO" || echo 000)"
echo "   HTTP $ST"
# Um python para MOSTRAR, outro para EXTRAIR. Misturar os dois por stderr, como eu tinha feito,
# e o tipo de truque que funciona ate a primeira resposta inesperada - e aqui "inesperada" e
# justamente o caso que interessa.
python3 -c 'import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
    for k in ("contract","code","message","canApply","applied","protocolId","warning"):
        if k in d: print("   %-12s %s"%(k,d[k]))
except Exception as e: print("   (resposta nao e JSON: %s)"%e)' "$RESPF" 2>/dev/null
campo() { python3 -c 'import json,sys
try: print(json.load(open(sys.argv[1],encoding="utf-8")).get(sys.argv[2],"") or "")
except Exception: print("")' "$RESPF" "$1" 2>/dev/null; }
DIGEST="$(campo snapshotDigest)"
PODE=0; [ "$(campo canApply)" = True ] && PODE=1

if [ "$PODE" != 1 ]; then
  echo
  echo "   A conciliacao NAO esta liberada. O codigo acima diz por que, e nenhum deles se resolve"
  echo "   aqui: ou o Guardian nao tem o que o FugaTES esperava, ou o estado local mudou."
  echo "   Nada foi escrito no banco. O perfil fica como esta; para desfazer:"
  echo "      sudo bash $0 reverter AMB=$NOME"
  exit 1
fi

echo
echo "=== aplicando (escreve no FugaTES o que o Guardian confirmou) ==="
OP="$(cat /proc/sys/kernel/random/uuid)"
python3 - "$CORPO" "$OP" "$INTEGRACAO" "$PROTOCOLO" "$DIGEST" <<'PY'
import json,sys
saida,op,iid,proto,digest=sys.argv[1:6]
json.dump({"operationId":op,"integrationId":iid,"protocolId":int(proto),
           "snapshotDigest":digest,"confirm":True},open(saida,"w",encoding="utf-8"))
PY
ST2="$(curl -s -o "$RESPF" -w '%{http_code}' -K "$CRED" -X POST "$URL" \
  -H 'Content-Type: application/json' --data-binary @"$CORPO" || echo 000)"
echo "   HTTP $ST2"
python3 -c 'import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
    for k in ("contract","code","message","applied","protocolId","warning"):
        if k in d: print("   %-12s %s"%(k,d[k]))
except Exception as e: print("   (resposta nao e JSON: %s)"%e)' "$RESPF" 2>/dev/null

echo
echo "=============================================================="
echo " O EFEITO, que nao se mede pelo journal"
echo "=============================================================="
echo "     sudo -u postgres psql -p 5433 -d $BANCO -x -c \"select status_funcional, etapa_funcional, erro_codigo, protocolo_guardian, numero_ticket_guardian, atualizado_em from fugates.projecao_resultado_fluxo_mvp where integracao_id='$INTEGRACAO';\""
echo
echo "  Esperado: protocolo_guardian = $PROTOCOLO e a etapa deixando de ser R165U_PRE_SEND_BLOCKED."
echo
echo "  Para desfazer a configuracao (nao o que foi escrito no banco):"
echo "     sudo bash $0 reverter AMB=$NOME"
