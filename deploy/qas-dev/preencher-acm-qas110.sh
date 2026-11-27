#!/usr/bin/env bash
# Preenche os 42 marcadores do /etc/fugates/qas110/acm-motor.env.
#
# POR QUE UM SCRIPT, E NAO O NANO. Sao 42 linhas, e cada uma e uma DECLARACAO - a diferenca entre
# "true" e "false" aqui e a diferenca entre afirmar que alguem aprovou algo e dizer que ninguem
# aprovou. Editar a mao 42 vezes e onde se erra uma. Aqui cada valor esta junto do motivo, o script
# nao toca em nenhuma chave fora da lista, e no fim ele conta quantos marcadores sobraram.
#
# O QUE ELE NAO FAZ: nao toca nas tres credenciais do Guardian (Email, Password, Signature), que
# foram herdadas de disco para disco pela declaracao do operador, nem em qualquer chave que o
# instalador ja tenha resolvido. Ele so troca linhas que ainda estao com o marcador.
#
# A DECISAO MAIS IMPORTANTE ESTA NAS 15 EvidenceReference DOS MAPEAMENTOS: elas ficam
# NOT_APPROVED, de proposito.
#
#   O instalador HERDOU do DEV110 a tabela de parceiros e materiais - centro, SapPartnerId,
#   SapMaterial e GuardianCode -, e avisou que ela "diz em que centro, material e parceiro o motor
#   opera, e o do QAS pode nao ser o do DEV". O Proven() do codigo NAO recusa o texto do marcador:
#   ele recusa vazio e quatro literais, entre eles NOT_APPROVED. Entao preencher essas quinze com
#   uma referencia de evidencia ATIVARIA a tabela do DEV110 dentro do QAS110, e o motor passaria a
#   mandar ao Guardian codigos de emissor de outro ambiente, com aprovacao que ninguem deu.
#
#   Com NOT_APPROVED, os mapeamentos existem na lista (o motor segue o mesmo caminho de codigo do
#   DEV e do QAS130) e nenhum casa. Cada contrato para em R170_PARTNER_MAPPING_REQUIRED dizendo
#   QUAL parceiro falta, e cada um entra depois pelo mapear-parceiro-acm-qas.sh, que le o emissor
#   do Guardian em vez de deriva-lo do padrao dos outros - o FU000004 da lista do QAS130 ja prova
#   que o padrao nao e universal.
#
# Uso:  sudo ./preencher-acm-qas110.sh {conferir|aplicar}
#       EVID=<sua referencia>  muda a referencia de evidencia (padrao: QAS110-ACM-<data UTC>)
#       AUTORIZACAO=<sua ref>  muda a referencia de autorizacao do despacho (padrao: a mesma)

set -euo pipefail

ARQ="${ARQ:-/etc/fugates/qas110/acm-motor.env}"
MARCADOR="PREENCHA_COM_O_VALOR_DO_QAS110"
EVID="${EVID:-QAS110-ACM-$(date -u +%Y%m%d)}"
AUTORIZACAO="${AUTORIZACAO:-$EVID}"
# O corte do recorte automatico: a partir de AGORA. Nada anterior a hoje existe neste ambiente.
CORTE="${CORTE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
ROTA='http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110'
CIDR='192.168.17.91/32'

[ -f "$ARQ" ] || { echo "Nao existe $ARQ. Rode antes o instalar-acm-qas.sh preparar." >&2; exit 1; }

# chave|valor|motivo
VALORES=(
  # --- o recorte -------------------------------------------------------------------------------
  "MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc|$CORTE|a partir de agora: nada anterior existe neste ambiente"
  "MotorIntegracao__AcmAutomatico__AuthorizationReference|$AUTORIZACAO|quem autorizou o despacho automatico AQUI"

  # --- os mapeamentos herdados do DEV: presentes, nenhum aprovado -------------------------------
  "AcmR57__Normal__ApprovedMaterialMappings__0__EvidenceReference|NOT_APPROVED|mapeamento do DEV; aprovar aqui seria afirmar o que ninguem verificou"
  "AcmR57__Normal__ApprovedMaterialMappings__1__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedMaterialMappings__2__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedMaterialMappings__3__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__0__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__1__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__2__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__3__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__4__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__5__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__6__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__7__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__8__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__9__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__ApprovedPartnerMappings__10__EvidenceReference|NOT_APPROVED|idem"
  "AcmR57__Normal__IdentifierMappingEvidence|NOT_APPROVED|mesma razao; e o valor que o QAS130 usa hoje"

  # --- a rota de retorno do ACM: a forma LONGA, combinada com o Guardian ------------------------
  "AcmR57__Normal__CallbackUrl|$ROTA|a URL combinada em 26/11/2026; esta em AcmR104Bindings.InternalHmlUrlQas110"
  "AcmR57__Normal__CallbackBinding__Url|$ROTA|a mesma: as duas sao comparadas byte a byte"
  "AcmR57__Normal__CallbackBinding__Environment|HML|o Guardian e uma instancia so, em HML"
  "AcmR57__Normal__CallbackBinding__SourceCidr|$CIDR|a origem do Guardian, a mesma dos outros ambientes"
  "AcmR57__Normal__CallbackBinding__SourceAllowlistVerified|true|conferido em 27/11: o IP esta nas 12 listas do nginx e na aplicacao"
  "AcmR57__Normal__CallbackBinding__PreCadastroReturnRouteBindingVerified|true|a rota existe e responde; conferido pelo instalar-rotas"
  "AcmR57__Normal__CallbackApproved|true|a rota de callback deste ambiente esta aprovada"
  "AcmR57__Normal__CallbackEvidence|$EVID|a evidencia e deste ambiente, nao do DEV"
  "AcmR57__Normal__CallbackBinding__EvidenceReference|$EVID|a do binding, irma da de cima - o QAS130 tem as duas"

  # --- a autorizacao do pipeline R57, que e diferente da do despacho automatico -----------------
  # Sao DUAS AuthorizationReference e elas nao sao a mesma coisa: esta registra quem autorizou o
  # pipeline AcmR57:Normal neste ambiente; a MotorIntegracao__AcmAutomatico__AuthorizationReference
  # registra quem autorizou o recorte automatico. Preencher uma e esquecer a outra deixa metade da
  # declaracao sem dono.
  "AcmR57__Normal__AuthorizationReference|$AUTORIZACAO|quem autorizou o pipeline R57 AQUI"

  # --- o que foi verificado hoje, neste ambiente ------------------------------------------------
  "AcmR57__Normal__PostgreSqlIdentityEvidence|$EVID|banco e papel proprios, validados em 27/11 nos dois sentidos"
  "AcmR57__Normal__GuardianIdentityEvidence|$EVID|conta declarada pelo operador no preparar"
  "AcmR57__Normal__JournalEvidence|$EVID|journal do ambiente, criado com a estrutura do QAS130"
  "AcmR57__Normal__ProximityValueEvidence|$EVID|valor de proximidade herdado da estrutura"
  "AcmR57__Normal__ExecutionAuthorized|true|o motor deste ambiente esta autorizado a despachar"

  # --- validacoes que este ambiente NAO usa: false, e nao o valor do DEV ------------------------
  "AcmR57__Normal__DynamicEmitterValidationEnabled|false|validacao dinamica de emissor nao foi habilitada aqui"
  "AcmR57__Normal__DynamicMaterialValidationEnabled|false|idem para material"
  "AcmR57__Normal__DynamicEmitterSignatureId|0|sem validacao dinamica, nao ha assinatura a declarar"
  "AcmR57__Normal__SapIdentifiersCopiedVerbatimApproved|false|copia literal de identificadores do SAP nao foi aprovada aqui"
  "AcmR57__Normal__SapContractCopiedVerbatimApproved|false|idem"
  "AcmR57__Normal__SapContractAndMaterialCopiedVerbatimApproved|false|idem"
  "AcmR57__Normal__ExistingContractAdoptionApproved|false|adocao de contrato existente e ato proprio, por contrato"
  "AcmR57__Normal__ExistingContractAdoptionEvidence|NOT_APPROVED|sem adocao aprovada, nao ha evidencia a afirmar"

  # --- o SOAP interno ---------------------------------------------------------------------------
  "Guardian__ContratoSoapInternalHmlHttpApproved|true|o endpoint SOAP interno da VM nao tem TLS; o QAS130 declara o mesmo"
)

listar() {
  printf '%-62s %s\n' "CHAVE" "VALOR"
  for linha in "${VALORES[@]}"; do
    IFS='|' read -r k v _ <<< "$linha"
    printf '%-62s %s\n' "$k" "$v"
  done
}

case "${1:-conferir}" in

conferir)
  echo "arquivo ..... $ARQ"
  echo "marcadores .. $(grep -c "=$MARCADOR\$" "$ARQ" || true)"
  echo "evidencia ... $EVID"
  echo "autorizacao . $AUTORIZACAO"
  echo "corte ....... $CORTE"
  echo
  echo "o que o aplicar escreveria (nada foi alterado):"
  listar
  echo
  echo "chaves da lista que NAO estao marcadas no arquivo (serao ignoradas):"
  for linha in "${VALORES[@]}"; do
    IFS='|' read -r k _ _ <<< "$linha"
    grep -qE "^$k=$MARCADOR\$" "$ARQ" || echo "   $k"
  done
  ;;

aplicar)
  COPIA="$ARQ.bak-$(date -u +%Y%m%dT%H%M%SZ)"
  cp -a "$ARQ" "$COPIA"
  echo "== copia de seguranca: $COPIA"
  n=0
  for linha in "${VALORES[@]}"; do
    IFS='|' read -r k v _ <<< "$linha"
    # So troca o que AINDA esta marcado: valor ja decidido por alguem nao e sobrescrito por mim.
    if grep -qE "^$k=$MARCADOR\$" "$ARQ"; then
      v_escapado="$(printf '%s' "$v" | sed 's/[&|]/\\&/g')"
      sed -i "s|^$k=$MARCADOR\$|$k=$v_escapado|" "$ARQ"
      n=$((n+1))
    fi
  done
  echo "== $n linha(s) preenchida(s)"
  restantes="$(grep -c "=$MARCADOR\$" "$ARQ" || true)"
  echo "== marcadores restantes: $restantes"
  if [ "$restantes" != 0 ]; then
    echo
    echo "AINDA FALTAM - estas nao estavam na minha lista, e sao suas:"
    grep -n "=$MARCADOR\$" "$ARQ" | sed 's/^/   /'
    exit 1
  fi
  echo
  echo "Pronto. O motor ainda nao foi criado; a linha e:"
  echo "   sudo REL_QAS=<o caminho que o instalar-release imprimiu> ~/instalar-acm-qas.sh aplicar AMB=QAS110"
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar}" >&2; exit 1 ;;

esac
