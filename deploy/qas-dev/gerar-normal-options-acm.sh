#!/usr/bin/env bash
# GERA O ARQUIVO DE OPCOES DO AcmR57Normal de um ambiente, a partir do acm-motor.env dele.
#
# E INSUMO DE DOIS: o autorizar-reenvio-acm-qas.sh (normalConfigurationFile do perfil) e o
# conciliar-acm-qas.sh (bloco "normal" da conciliacao). Ate 30/11/2026 o bloco vivia DENTRO do
# autorizador, e a conciliacao dependia de o autorizador ter rodado antes - acoplamento que
# quebrou na primeira vez que o "reverter" daquele apagou o arquivo. Agora quem precisa, gera.
#
# POR QUE A CONVERSAO E DELICADA, e por que ela esta aqui e nao repetida nos dois:
#
#   camelCase obrigatorio ..... o arquivo e lido com JsonSerializerDefaults.Web e
#                               PropertyNameCaseInsensitive=false. "AuthorizationReference" nao
#                               casa com "authorizationReference", e com UnmappedMemberHandling.
#                               Disallow UMA propriedade errada recusa o arquivo inteiro - a
#                               unidade cai em core-dump na partida.
#   tipos ..................... bool e int vao SEM aspas. O .env e todo texto, entao a tabela
#                               abaixo e que decide; errar um faz a desserializacao falhar.
#   lista branca .............. chave AcmR57__Normal__* que nao seja propriedade do record
#                               derruba o servico. Sai do arquivo e aparece na saida.
#
# O QUE E OMITIDO DE PROPOSITO, porque o ApproveNormal substitui ou recusa:
#   AcmAutomatico, AcmInboundWindow ... trocados por new() no estagio SoapOnly
#   ManualRecoveryScope .............. preenchido pelo proprio ApproveNormal; vir pronto RECUSA
#   ApprovedWindow*Mappings .......... RECUSA se nao estiverem vazios
#   ApprovedPartnerMapping/MaterialMapping (SINGULARES) ... herdados do DEV com OUTRO contrato;
#       o ApproveNormal exige que casem com o contrato do perfil, entao copia-los recusaria.
#
# O "ambiente" E INJETADO, e isso nao e detalhe: a chave AcmR57__Normal__Ambiente nao existe no
# acm-motor.env. Sem ela, a conciliacao recusa o arquivo (exige normal.ambiente == environment) E
# o reenvio quebraria mais adiante, em CamposAdicionaisAcm.Montar, que resolve o campo 1006 pelo
# nome do ambiente e lanca ACM_CAMPO_1006_AMBIENTE_NAO_APROVADO com nulo.
#
# Uso:  gerar-normal-options-acm.sh AMB=QAS110 ASSINATURA=133289 SAIDA=/caminho/normal-options.json

set -uo pipefail

AMB="${AMB:-}"; ASSINATURA=""; SAIDA=""
for _a in "$@"; do
  case "$_a" in
    AMB=*)        AMB="${_a#AMB=}" ;;
    ASSINATURA=*) ASSINATURA="${_a#ASSINATURA=}" ;;
    SAIDA=*)      SAIDA="${_a#SAIDA=}" ;;
  esac
done

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110." >&2; exit 1; }
[ -n "$SAIDA" ] || { echo "Informe SAIDA=/caminho/arquivo.json." >&2; exit 1; }
[ -n "$ASSINATURA" ] && [ -z "${ASSINATURA//[0-9]/}" ] && [ "$ASSINATURA" -gt 0 ] 2>/dev/null || {
  echo "Informe ASSINATURA=<inteiro maior que zero>, a assinatura do Guardian." >&2; exit 1; }
. "$TABELA"
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3." >&2; exit 1; }

MOTOR_ENV="$DIR_PADRAO/acm-motor.env"
[ -f "$MOTOR_ENV" ] || { echo "BLOCKED: falta o $MOTOR_ENV." >&2; exit 1; }

rm -f "$SAIDA"
python3 - "$MOTOR_ENV" "$ASSINATURA" "$SAIDA" "$NOME" <<'PY'
import json,sys
env,assinatura,saida,ambiente=sys.argv[1],int(sys.argv[2]),sys.argv[3],sys.argv[4]
P="AcmR57__Normal__"
BOOL={"DynamicMaterialValidationEnabled","DynamicEmitterValidationEnabled","Enabled",
      "ExecutionAuthorized","ExistingContractAdoptionApproved","SapIdentifiersCopiedVerbatimApproved",
      "SapContractAndMaterialCopiedVerbatimApproved","SapContractCopiedVerbatimApproved","CallbackApproved",
      "SourceAllowlistVerified","PreCadastroReturnRouteBindingVerified"}
INT={"DynamicEmitterSignatureId","IdAgenda"}
DEC={"ValorProximidadeFimContrato"}
PULAR=("AcmAutomatico","AcmInboundWindow","ManualRecoveryScope","ApprovedWindowPartnerMappings",
       "ApprovedWindowMaterialMappings")
SINGULAR=("ApprovedPartnerMapping","ApprovedMaterialMapping")
CONHECIDAS={"manualRecoveryScope","dynamicMaterialValidationEnabled","dynamicMaterialValidationFromUtc",
 "dynamicEmitterValidationEnabled","dynamicEmitterSignatureId","dynamicEmitterValidationFromUtc",
 "acmInboundWindow","acmAutomatico","ambiente","approvedPartnerMappings","approvedMaterialMappings",
 "approvedWindowPartnerMappings","approvedWindowMaterialMappings","enabled","executionAuthorized",
 "authorizationReference","guardianEnvironment","guardianIdentityEvidence","postgreSqlIdentityEvidence",
 "journalEvidence","existingContractAdoptionApproved","existingContractAdoptionEvidence",
 "sapIdentifiersCopiedVerbatimApproved","sapContractAndMaterialCopiedVerbatimApproved",
 "sapContractCopiedVerbatimApproved","approvedPartnerMapping","approvedMaterialMapping",
 "identifierMappingEvidence","valorProximidadeFimContrato","proximityValueEvidence","callbackUrl",
 "callbackApproved","callbackEvidence","callbackBinding","idAgenda"}
def cc(nome):
    return nome[:1].lower()+nome[1:] if nome else nome
def tipo(nome,valor):
    if nome in BOOL: return valor.strip().lower()=="true"
    if nome in INT:
        try: return int(valor)
        except ValueError: return 0
    if nome in DEC:
        try: return float(valor)
        except ValueError: return None
    return valor
raiz={}; arrays={}
for linha in open(env,encoding="utf-8",errors="replace"):
    linha=linha.rstrip("\n").rstrip("\r")
    if not linha or linha.startswith("#") or not linha.startswith(P) or "=" not in linha: continue
    chave,valor=linha.split("=",1); chave=chave[len(P):]
    partes=chave.split("__")
    if partes[0] in PULAR: continue
    if partes[0] in SINGULAR and (len(partes)<2 or not partes[1].isdigit()): continue
    if len(partes)>=3 and partes[1].isdigit():
        arrays.setdefault(partes[0],{}).setdefault(int(partes[1]),{})[cc(partes[2])]=tipo(partes[2],valor)
    elif len(partes)==2:
        raiz.setdefault(cc(partes[0]),{})[cc(partes[1])]=tipo(partes[1],valor)
    else:
        raiz[cc(partes[0])]=tipo(partes[0],valor)
for nome,itens in arrays.items():
    raiz[cc(nome)]=[itens[i] for i in sorted(itens)]
raiz["dynamicEmitterSignatureId"]=assinatura
raiz["ambiente"]=ambiente
if raiz.get("valorProximidadeFimContrato") is None:
    raiz.pop("valorProximidadeFimContrato",None)
ruins=[k for k in raiz if k[:1].isupper()]
if ruins:
    sys.exit("   BLOCKED: propriedades fora de camelCase: "+", ".join(ruins))
fora=sorted(k for k in raiz if k not in CONHECIDAS)
for k in fora: raiz.pop(k)
if fora:
    print("   DEIXADAS DE FORA (nao sao propriedades do AcmR57NormalOptions): "+", ".join(fora))
json.dump(raiz,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
print("   %s: %d propriedades, %d parceiro(s), %d material(is), ambiente=%s, assinatura=%d"%(
    saida,len(raiz),len(raiz.get("approvedPartnerMappings",[])),
    len(raiz.get("approvedMaterialMappings",[])),ambiente,assinatura))
PY
rc=$?
[ "$rc" = 0 ] && [ -f "$SAIDA" ] || { echo "BLOCKED: o $SAIDA nao foi gerado." >&2; rm -f "$SAIDA"; exit 1; }
