#!/usr/bin/env bash
#
# O MOTOR ACM DO QAS120. Cria fugates-acm-motor-qas ao lado de fugates-acm-motor-dev, sem tocar
# nele. O binario e o MESMO: o ambiente vem do par SAP, como em HostIntegracaoComposition.cs:95
# (ambientesAceitos: [AcmEnvironmentBinding.Banco(configuration)]).
#
# POR QUE UM ARQUIVO DE AMBIENTE SO. O motor do DEV tem nove EnvironmentFile espalhados em tres
# drop-ins empilhados, e o ultimo vence. Reproduzir essa pilha no QAS seria copiar o historico em
# vez do estado: qualquer chave corrigida num drop-in posterior voltaria ao valor velho. Aqui o
# QAS nasce com UM arquivo, montado a partir das CHAVES que o DEV usa hoje, com os valores
# EFETIVOS - o que o systemd realmente entrega ao processo.
#
# NENHUM SEGREDO E IMPRESSO. Do DEV saem os NOMES das chaves; o valor vai de disco para disco,
# root para root, sem passar pela tela.
#
# A TRAVA DO ESCOPO E DE DESPACHO EXTERNO, NAO DE CONFIGURACAO. O ExecStartPre do DEV existe
# porque, sem contrato no escopo piloto, o motor despacharia QUALQUER integracao pendente ao
# CloudPrix. Copiar o numero de contrato do DEV faria o QAS120 despachar com o escopo do outro
# ambiente - o mesmo erro da assinatura Guardian no MM, e tambem invisivel no journal: a
# integracao SAI. Por isso o numero fica como marcador e o aplicar RECUSA se for igual ao do DEV.
#
# Uso:  sudo ./instalar-acm-qas.sh {conferir|preparar|aplicar|reverter}

set -euo pipefail

# O AMBIENTE PODE VIR COMO ARGUMENTO, e nao so como variavel - ver ambiente-qas.sh.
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
[ -f "$TABELA" ] || {
  echo "Falta o $TABELA, que define o ambiente." >&2
  echo "Ele e enviado junto com os instaladores pelo Enviar-Servicos.ps1 - copie-o para a mesma" >&2
  echo "pasta deste script. Sem ele eu nao sei qual ambiente instalar, e adivinhar seria o erro" >&2
  echo "mais caro possivel aqui." >&2
  exit 1
}
. "$TABELA"

ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
ENV_ACM="$ENV_QAS/acm-motor.env"
PASSFILE="$ENV_QAS/pg.pass"

DEV_ACM="${DEV_ACM:-fugates-acm-motor-dev}"
UNIDADE="${UNIDADE:-$UNIDADE_ACM}"

# RELEASE PROPRIO DO QAS, quando o do DEV nao serve.
#
# Ate 07/11/2026 a unidade do QAS apontava para o release do DEV, sem copia - mais simples e sem
# duplicar binario. Mas o release do DEV em uso (R173_CORTE_20261105) e de 05/11, e o suporte ao
# QAS120 no codigo entrou em 06/11: a tabela AmbientesBanco com fugates_qas_acm_app e o
# AcmEnvironmentBinding que deriva o ambiente do par SAP. Para aquele binario o unico ambiente e o
# DEV110, entao a cadeia do QAS era recusada com R165R_ACM_CONNECTION_METADATA_REQUIRED - erro de
# metadado, que nao diz que a causa e a VERSAO. Conferido pelos literais dentro do .dll.
#
# Com REL_QAS a unidade do QAS passa a ter release proprio e o DEV110 continua no dele. E
# deliberadamente um caminho que VOCE informa: apontar para um diretorio errado faria o QAS rodar
# um binario qualquer, e adivinhar isso nao e tarefa de script.
REL_QAS="${REL_QAS:-}"
QAS_MT="${QAS_MT:-$UNIDADE_SD}"

SAP_QAS_URL="$SAP_URL"
SAP_QAS_CLI="$SAP_CLI"
BANCO_QAS="$BANCO"
# PAPEL_ACM ja vem da tabela.
MARCADOR="PREENCHA_COM_O_VALOR_DO_$NOME"

# O RECORTE E O QUE DECIDE O QUE PODE SER DESPACHADO, E O CODIGO ACEITA UM SO.
#
# MotorIntegracaoOptions.EhValida() exige recortes <= 1 entre janela, piloto e automatico:
# combinar dois tornaria indeterminado qual regra decide, e o motor recusa a partida.
#
# E o estado PERIGOSO e nao ter recorte nenhum. Com !UsaEscopoAcm o MotorIntegracaoServico
# recupera leases expiradas e ingere TODOS os candidatos detectados - varre a fila inteira
# (MotorIntegracaoServico.cs:63). O ExecStartPre do DEV existe por isso.
#
# MOTOR_MODO_AUTOMATICO nao e lido por nenhum .cs: e so a variavel que aquele ExecStartPre
# procura. Em 07/11/2026 eu disse ao operador que ela ligava "despacho irrestrito"; e o
# contrario - irrestrito e a ausencia de recorte.
#
# O DEV usa o recorte AUTOMATICO: o conferir mostra que ele nao define AcmPilotNumeroContrato.
ESCOPO="${ESCOPO:-automatico}"
case "$ESCOPO" in
  automatico|piloto) ;;
  *) echo "ESCOPO aceita automatico ou piloto."; exit 1 ;;
esac
CENTROS_OK='3011 3008'   # CentrosAcm.Permitidos; o codigo recusa qualquer outro

# O PIPELINE AcmR57:Normal, que e onde vivem os atestados.
#
# AcmR57:Enabled=true e OBRIGATORIO quando a conexao usa o papel ACM
# (R165R_ACM_ROLE_REQUIRES_R57_ENABLED, HostIntegracaoComposition.cs:64). Mas AcmR57:Normal:Enabled
# e separado: com false, MvpOrchestrationComposition nao le AcmR57NormalOptions e os 28 campos
# AcmR57__Normal__* nao existem para o motor.
#
# Padrao 0 porque o $NOME nao tem os atestados dele: assinatura Guardian, autorizacao, rota de
# callback e evidencias foram concedidas ao DEV. Com R57=1 as chaves voltam, como marcador.
R57="${R57:-0}"
case "$R57" in 0|1) ;; *) echo "R57 aceita 0 ou 1."; exit 1 ;; esac

# A CONTA DO GUARDIAN PODE SER A MESMA NOS DOIS AMBIENTES - mas isso e um FATO que o operador
# conhece, nao uma suposicao minha.
#
# O Guardian e uma instancia so (guardian.cloudprix.com.br, HML). Email, senha e assinatura
# identificam a CONTA da empresa; "DEV110 contra $NOME" e distincao do FugaTES e do SAP, e pode
# nao existir do lado do Guardian. Se a conta e a mesma, reusa-la nao afirma nada de falso.
#
# O que NAO entra aqui em nenhuma hipotese e a AuthorizationReference: ela registra que alguem
# autorizou aquele despacho, naquele ambiente. Essa continua sendo do $NOME, sempre.
#
# Com CONTA_GUARDIAN preenchido com uma referencia sua, as TRES CREDENCIAIS - e so elas - sao
# herdadas do DEV de DISCO PARA DISCO, sem passar pela tela, e o arquivo registra em comentario
# que a declaracao foi sua e qual foi a referencia.
#
# ESTE PARAGRAFO DIZIA "as tres credenciais E o ContratoSoapInternalHmlHttpApproved", e isso era
# FALSO: a funcao conta_guardian_cobre abaixo cobre tres chaves, e o comentario dela explica por
# que aquele atestado ficou fora - ele nao e credencial de conta, e aprovacao de usar HTTP interno
# no endpoint SOAP. Os dois comentarios do mesmo arquivo se contradiziam, e este era o errado.
# Corrigido em 10/11/2026, depois de o operador ver a saida dizer "3 herdadas" com o atestado
# ainda como marcador. Comentario velho afirma o que nao e, com a autoridade de quem explica.
#
# Vazio, o padrao, deixa as tres como marcador para voce digitar.
CONTA_GUARDIAN="${CONTA_GUARDIAN:-}"
case "$CONTA_GUARDIAN" in
  *[!A-Za-z0-9_.-]*) echo "CONTA_GUARDIAN aceita letras, numeros, ponto, hifen e sublinhado."; exit 1 ;;
esac

# AS TRES QUE CONTA_GUARDIAN COBRE, e so elas.
#
# Em 07/11/2026 o operador declarou que Email, Password e Signature sao os mesmos do DEV - a conta
# da empresa no Guardian HML e uma so. Eu havia incluido tambem o
# ContratoSoapInternalHmlHttpApproved no mesmo pacote, e nao devia: aquilo nao e credencial de
# conta, e uma APROVACAO de usar HTTP interno no endpoint SOAP. Ele nao falou dela, e juntar seria
# alargar a frase dele. Fica como marcador.
#
# A AuthorizationReference tambem nao esta aqui, pela razao de sempre: ela registra que alguem
# autorizou aquele despacho, naquele ambiente.
conta_guardian_cobre() {
  case "$1" in
    Guardian__Email|Guardian__Password|Guardian__Signature) return 0 ;;
    *) return 1 ;;
  esac
}

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

ativo()      { systemctl is-active "$1" 2>/dev/null || true; }
usuario_de() { systemctl show "$1" -p User --value 2>/dev/null; }
tipo_de()    { systemctl show "$1" -p Type --value 2>/dev/null; }
dir_de()     { systemctl show "$1" -p WorkingDirectory --value 2>/dev/null; }

arquivos_de() { systemctl show "$1" -p EnvironmentFiles --value 2>/dev/null | tr ' ' '\n' | grep -E '^/' || true; }

# As CHAVES que o DEV usa hoje, sem nenhum valor.
chaves_de() {
  arquivos_de "$1" | while read -r f; do
    [ -f "$f" ] || continue
    grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$f" 2>/dev/null | tr -d ' =' || true
  done | sort -u
}

# O valor EFETIVO de uma chave: os EnvironmentFile entram em ordem e a ultima definicao vence.
# Ler o primeiro que casa daria o valor velho de qualquer chave corrigida num drop-in posterior.
valor_efetivo() {
  local u="$1" k="$2" achado="" f v
  while read -r f; do
    [ -f "$f" ] || continue
    v="$( { grep -E "^[[:space:]]*${k}=" "$f" 2>/dev/null | tail -1 | cut -d= -f2-; } || true )"
    [ -n "$v" ] && achado="$v"
  done <<< "$(arquivos_de "$u")"
  printf '%s' "$achado"
}

# O ExecStart efetivo, para o QAS nascer com os MESMOS argumentos. Nao adivinhar: o DEV tem tres
# drop-ins que resetam ExecStart, e so o ultimo vale.
argv_de() {
  systemctl show "$1" -p ExecStart --value 2>/dev/null \
    | sed -n 's/.*argv\[\]=\(.*\) ; ignore_errors.*/\1/p' | head -1
}

# As chaves que NAO se herdam: elas dizem qual e o ambiente, e herdar seria dizer DEV.
# As chaves que dizem QUAL E O AMBIENTE. Herdar seria dizer DEV.
proprias() {
  printf '%s\n' ConnectionStrings__FugaTES Sap__BaseUrl Sap__SapClient MOTOR_MODO_AUTOMATICO \
    AcmR57__Normal__Enabled \
    MotorIntegracao__AcmPilotNumeroContrato MotorIntegracao__AcmPilotCentro \
    MotorIntegracao__AcmPilotItem \
    MotorIntegracao__AcmAutomatico__Enabled MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc \
    MotorIntegracao__AcmInboundWindow__Enabled
}

# AS CHAVES QUE SAO ATESTADO OU CREDENCIAL, E QUE NAO SE COPIAM.
#
# Em 07/11/2026 eu herdei as 80 chaves do DEV em bloco e entre elas vinham Guardian__Signature,
# AuthorizationReference, ExecutionAuthorized, CallbackUrl e uns vinte campos *Evidence,
# *Approved e *Verified. Duas consequencias, nenhuma visivel no journal:
#
#  - a assinatura do DEV faz o $NOME ASSINAR COMO O DEV no Guardian - o mesmo erro que a chave
#    MASTERDATA do motor MM existe para evitar, repetido por heranca em bloco;
#  - um campo de atestado AFIRMA que uma aprovacao foi concedida e contra qual ambiente a prova
#    foi feita. Copia-lo para o $NOME afirma uma autorizacao que ninguem deu ao $NOME. Trocar
#    esse campo muda a EVIDENCIA, nao o fato.
#
# O casamento e por NOME, de proposito: chave nova que termine em Evidence, Approved, Verified,
# Authorized ou AuthorizationReference cai aqui sozinha, sem eu precisar lembrar de inclui-la.
atestado() {
  case "$1" in
    # Evidence casa por CONTER, nao por terminar: AcmR57__Normal__ApprovedPartnerMappings__0__
    # EvidenceReference termina em "Reference", e com o padrao *Evidence ela escapou e foi
    # copiada com o valor do DEV. Sao seis chaves assim no motor do DEV.
    *Evidence*) return 0 ;;
    # Approved, Verified e Authorized casam por TERMINAR, de proposito: assim pegam os booleanos
    # de atestado (SapContractCopiedVerbatimApproved, SourceAllowlistVerified) sem pegar
    # ApprovedPartnerMappings__0__Centro, que e dado de configuracao e nao afirmacao.
    *Approved|*Verified|*Authorized|*AuthorizationReference) return 0 ;;
    *Signature|*SignatureId) return 0 ;;
    Guardian__Email|Guardian__Password) return 0 ;;
    # A rota de retorno e o ambiente do vinculo: o CallbackBinding__Environment DIZ contra qual
    # ambiente o vinculo vale, e o CallbackUrl do DEV faria o Guardian devolver na rota do DEV.
    *CallbackUrl|*CallbackBinding__Url|*SourceCidr|*CallbackBinding__Environment) return 0 ;;
    # Estas LIGAM validacoes que dependem de uma assinatura - e a assinatura do DEV nao vem.
    # Herdar "true" aqui com a assinatura em branco faz o motor recusar a partida, do mesmo jeito
    # que MasterdataValidationEnabled=true fez no motor MM em 06/11/2026.
    *ValidationEnabled) return 0 ;;
    *) return 1 ;;
  esac
}

# Chaves que SE HERDAM mas que voce deve olhar: elas nao afirmam aprovacao, mas dizem em que
# centro, material e parceiro o motor opera - e o do QAS pode nao ser o do DEV.
revisar() {
  case "$1" in
    *__Centro|*__Centros__*|*__SapMaterial|*__SapPartnerId|*__GuardianCode|*__IdAgenda) return 0 ;;
    *) return 1 ;;
  esac
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")  usuario $(usuario_de "$DEV_ACM")  (o do DEV, nao sera tocado)"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE" || echo 'nao existe')"
  echo
  echo "o motor do DEV roda de:"
  echo "   Type=$(tipo_de "$DEV_ACM")   WorkingDirectory=$(dir_de "$DEV_ACM")"
  echo
  echo "os EnvironmentFile do DEV, na ordem que o systemd aplica:"
  arquivos_de "$DEV_ACM" | sed 's/^/   /'
  echo
  n="$(chaves_de "$DEV_ACM" | grep -c . || true)"
  echo "chaves de ambiente que o motor do DEV usa: $n  (NOMES, nunca valores)"
  chaves_de "$DEV_ACM" | sed 's/^/   /'
  echo
  echo "destas, as que o QAS NAO herda (elas dizem qual e o ambiente):"
  proprias | while read -r k; do
    if chaves_de "$DEV_ACM" | grep -qx "$k"; then echo "   $k   (o DEV define; o QAS define a sua)"
    else echo "   $k   (o DEV nao define)"; fi
  done
  echo
  echo "o que o QAS ja tem:"
  echo "   $ENV_ACM ... $([ -f "$ENV_ACM" ] && echo 'ja existe' || echo 'FALTA - rode preparar')"
  echo "   $PASSFILE ... $([ -f "$PASSFILE" ] && echo 'presente' || echo 'FALTA')"
  if [ -f "$PASSFILE" ]; then
    if grep -q ":${PAPEL_ACM}:" "$PASSFILE"; then echo "   linha do $PAPEL_ACM no passfile ... presente"
    else echo "   linha do $PAPEL_ACM no passfile ... FALTA"; fi
  fi
  echo "   ESCOPO ............................ $ESCOPO"
  if [ "$R57" = 1 ]; then
    echo "   R57 ............................... 1  (pipeline AcmR57:Normal LIGADO - exige os atestados do $NOME)"
  else
    echo "   R57 ............................... 0  (AcmR57:Normal desligado; as 28 chaves dele nao sao lidas)"
  fi
  echo
  echo "o recorte do DEV, para comparar - o codigo aceita UM so:"
  for k in MotorIntegracao__AcmAutomatico__Enabled MotorIntegracao__AcmInboundWindow__Enabled MotorIntegracao__AcmPilotNumeroContrato; do
    if [ -n "$(valor_efetivo "$DEV_ACM" "$k")" ]; then echo "   $k ... definido"; else echo "   $k ... nao definido"; fi
  done
  echo "   (sem recorte nenhum o motor varre a fila inteira - MotorIntegracaoServico.cs:63)"
  CONCLUIDO=1
  ;;

preparar)
  [ "$(ativo "$DEV_ACM")" = active ] || { echo "O $DEV_ACM nao esta ativo: nao da para ler o ambiente efetivo dele. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  U="$(usuario_de "$QAS_MT")"; [ -n "$U" ] || U=fugates-http
  install -d -m 0750 "$ENV_QAS"; chown root:"$U" "$ENV_QAS" 2>/dev/null || true

  if [ -f "$ENV_ACM" ]; then
    echo "== $ENV_ACM ja existe, preservado (apague-o para eu remontar)"
  else
    herdadas=0; vazias=""; atestados=0; lista_at=""; lista_rev=""; naousadas=0; conta=0
    umask 027
    # O cabecalho vai com ">" e TRUNCA: qualquer coisa escrita antes dele seria apagada. A
    # declaracao da conta Guardian vem depois, por isso, e nao antes.
    {
      echo "# Ambiente do motor ACM do $NOME. Montado a partir das CHAVES do $DEV_ACM, com os"
      echo "# valores EFETIVOS - nao a pilha de drop-ins do DEV."
      echo "#"
      echo "# As linhas marcadas com $MARCADOR sao suas."
    } > "$ENV_ACM"
    if [ -n "$CONTA_GUARDIAN" ]; then
      {
        echo "#"
        echo "# A conta do Guardian aqui e a MESMA do $DEV_ACM, por declaracao do operador em"
        echo "# $(date -u +%Y-%m-%dT%H:%M:%SZ), referencia $CONTA_GUARDIAN."
        echo "# A AuthorizationReference do recorte NAO vem dessa declaracao: ela e do $NOME."
      } >> "$ENV_ACM"
    fi
    while read -r k; do
      [ -n "$k" ] || continue
      if proprias | grep -qx "$k"; then continue; fi
      # O BLOCO AcmR57:Normal SO E LIDO SE Normal:Enabled FOR true.
      #
      # MvpOrchestrationComposition.cs:57 entra em AcmR57NormalOptions apenas nesse caso; com
      # false o codigo vai para AcmR57RuntimeDisabled e nao toca em nenhum destes campos.
      #
      # Em 07/11/2026 eu herdei Normal__Enabled=true do DEV, e isso obrigava o operador a
      # preencher 28 atestados que o $NOME ainda nao tem - inventar valor ali seria fabricar o
      # atestado, e deixar em branco faria o motor recusar a partida. Com R57=0 as chaves nem
      # entram no arquivo: ausente e o que "nao usado" significa.
      case "$k" in
        AcmR57__Normal__*)
          if [ "$R57" != 1 ]; then
            naousadas=$((naousadas+1)); continue
          fi
          ;;
      esac
      if atestado "$k"; then
        if [ -n "$CONTA_GUARDIAN" ] && conta_guardian_cobre "$k"; then
          v="$(valor_efetivo "$DEV_ACM" "$k")"
          if [ -n "$v" ]; then
            printf '%s=%s\n' "$k" "$v" >> "$ENV_ACM"
            conta=$((conta+1)); continue
          fi
        fi
        printf '%s=%s\n' "$k" "$MARCADOR" >> "$ENV_ACM"
        atestados=$((atestados+1)); lista_at="$lista_at $k"
        continue
      fi
      v="$(valor_efetivo "$DEV_ACM" "$k")"
      if [ -z "$v" ]; then vazias="$vazias $k"; continue; fi
      printf '%s=%s\n' "$k" "$v" >> "$ENV_ACM"
      herdadas=$((herdadas+1))
      revisar "$k" && lista_rev="$lista_rev $k"
    done < <(chaves_de "$DEV_ACM")

    {
      echo ""
      echo "# ---- as do $NOME, trocadas de proposito ----"
      if [ "$R57" = 1 ]; then
        echo "AcmR57__Normal__Enabled=true"
      else
        echo "# Normal desligado: sem ele os 28 campos AcmR57__Normal__* nao sao lidos"
        echo "# (MvpOrchestrationComposition.cs:57). Ligue com R57=1 quando o $NOME tiver os"
        echo "# atestados dele - assinatura Guardian, autorizacao, rota de callback, evidencias."
        echo "AcmR57__Normal__Enabled=false"
      fi
      echo "ConnectionStrings__FugaTES=Host=127.0.0.1;Port=5433;Database=$BANCO_QAS;Username=$PAPEL_ACM;Search Path=fugates;Passfile=$PASSFILE;Enlist=false;Include Error Detail=false;Timeout=5;Command Timeout=15;Application Name=FugaTES.ACM.$NOME"
      echo "Sap__BaseUrl=$SAP_QAS_URL"
      echo "Sap__SapClient=$SAP_QAS_CLI"
      echo ""
    } >> "$ENV_ACM"
    {
      echo ""
      echo "# ---- O RECORTE: ele decide o que pode ser despachado, e o codigo aceita UM so ----"
      echo "# MotorIntegracaoOptions.EhValida() recusa dois recortes ativos. Sem recorte nenhum o"
      echo "# motor recupera leases e ingere TODOS os candidatos - varre a fila inteira."
      if [ "$ESCOPO" = automatico ]; then
        echo "#"
        echo "# Recorte AUTOMATICO, o mesmo do DEV. AcmAutomaticoOptions.EhValida() exige:"
        echo "#   - AuthorizationReference nao vazia, e o codigo RECUSA PENDENTE, NOT_APPROVED e"
        echo "#     NAO VALIDADO: nao da para satisfazer com texto de espera;"
        echo "#   - ao menos um centro, e so $CENTROS_OK sao permitidos (CentrosAcm.Permitidos);"
        echo "#   - RecebidoDesdeUtc, se usada, em UTC - terminando em Z."
        echo "MotorIntegracao__AcmAutomatico__Enabled=true"
        echo "MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc=$MARCADOR"
        echo "MotorIntegracao__AcmInboundWindow__Enabled=false"
      else
        echo "#"
        echo "# Recorte PILOTO. UsaPilotoAcm so vale com NumeroContrato E Centro: o numero sozinho"
        echo "# deixa EhValida() falso e o motor recusa a partida."
        echo "MotorIntegracao__AcmPilotNumeroContrato=$MARCADOR"
        echo "MotorIntegracao__AcmPilotCentro=$MARCADOR"
        echo "MotorIntegracao__AcmAutomatico__Enabled=false"
        echo "MotorIntegracao__AcmInboundWindow__Enabled=false"
      fi
    } >> "$ENV_ACM"
    chmod 0640 "$ENV_ACM"; chown root:"$U" "$ENV_ACM" 2>/dev/null || true
    echo "== $ENV_ACM criado: $herdadas chaves herdadas do DEV, 3 trocadas do ambiente,"
    echo "   $atestados de atestado ou credencial NAO copiadas, e o recorte"
    if [ "$conta" != 0 ]; then
      echo "   $conta da conta Guardian herdadas por sua declaracao ($CONTA_GUARDIAN), de disco"
      echo "   para disco - nenhuma passou pela tela. A AuthorizationReference nao esta entre elas."
    fi
    if [ "$naousadas" != 0 ]; then
      echo "   $naousadas chaves AcmR57__Normal__* NAO entraram: com AcmR57__Normal__Enabled=false o"
      echo "   motor nao as le (MvpOrchestrationComposition.cs:57). Ligue com R57=1 quando o $NOME"
      echo "   tiver os atestados dele."
    fi
    [ -n "$vazias" ] && echo "   chaves que o DEV declara VAZIAS, nao copiadas:$vazias"
    if [ -n "$lista_at" ]; then
      echo
      echo "   NAO COPIEI ESTAS - elas afirmam uma aprovacao, ou sao credencial do Guardian do DEV."
      echo "   Copiar a assinatura faria o $NOME assinar COMO o DEV; copiar um campo de evidencia"
      echo "   afirmaria uma autorizacao que ninguem deu ao $NOME:"
      for k in $lista_at; do echo "      $k"; done
    fi
    if [ -n "$lista_rev" ]; then
      echo
      echo "   ESTAS EU HERDEI, mas OLHE: elas dizem em que centro, material e parceiro o motor"
      echo "   opera, e o do QAS pode nao ser o do DEV:"
      for k in $lista_rev; do echo "      $k"; done
    fi
  fi

  echo
  echo "=============================================================="
  echo " FALTA VOCE PREENCHER"
  echo "=============================================================="
  echo "  sudo nano $ENV_ACM"
  echo
  pend="$(grep -cE "^[A-Za-z_][A-Za-z0-9_]*=$MARCADOR$" "$ENV_ACM" || true)"
  echo "  Sao $pend linhas marcadas com $MARCADOR."
  if [ "$ESCOPO" = automatico ]; then
    echo "  Uma e o corte RecebidoDesdeUtc do recorte automatico (instante em UTC, terminando em Z);"
  else
    echo "  Duas sao o contrato e o centro do recorte piloto;"
  fi
  echo "  as outras sao atestado ou credencial, e cada uma precisa do valor DO $NOME - nao o do"
  echo "  DEV. Para localiza-las:"
  echo "     sudo grep -n $MARCADOR $ENV_ACM"
  echo
  echo "  Uma validacao que voce nao for usar no QAS recebe false, nao o valor do DEV."
  echo
  if ! grep -q ":${PAPEL_ACM}:" "$PASSFILE" 2>/dev/null; then
    echo "  E a senha do $PAPEL_ACM no passfile. Cole SO a linha abaixo, digite a senha, e espere"
    echo "  o prompt voltar antes de colar qualquer outra coisa:"
    echo
    echo "     read -rs -p 'senha: ' S && printf '127.0.0.1:5433:$BANCO_QAS:$PAPEL_ACM:%s\\n' \"\$S\" | sudo tee -a $PASSFILE > /dev/null; unset S"
    echo
  fi
  # A LINHA IMPRESSA LEVA O AMB, e nao e detalhe: sem ele o script vale QAS120, e "aplicar" sem
  # AMB depois de um "preparar AMB=QAS130" reescreveria a unidade do ambiente ERRADO. Foi o mesmo
  # defeito que o instalar-servicos-qas.sh tinha na linha da marca, corrigido em 09/11/2026.
  #
  # E leva o REL_QAS quando ele esta em uso, porque o "aplicar" sem ele vai ler o release do
  # DEV110 - que nao e o que este ambiente usa.
  if [ -n "$REL_QAS" ]; then
    echo "  Depois:  sudo REL_QAS=$REL_QAS $0 aplicar AMB=$NOME"
  else
    echo "  Depois:  sudo $0 aplicar AMB=$NOME"
    echo "           (com release proprio, ponha REL_QAS=<caminho> antes do $0 - o"
    echo "            instalar-release-acm-qas.sh imprime a linha inteira)"
  fi
  CONCLUIDO=1
  ;;

aplicar)
  [ -f "$ENV_ACM" ] || { echo "Rode preparar primeiro. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  U="$(usuario_de "$QAS_MT")"; [ -n "$U" ] || U=fugates-http

  # Marcador apenas em linha de CHAVE: a minha propria explicacao contem a palavra, e em
  # 06/11/2026 uma guarda igual a esta casou com o COMENTARIO e nunca deixava o aplicar passar.
  if grep -E '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$ENV_ACM" | grep -q "$MARCADOR"; then
    echo "Ainda ha marcador de preenchimento em $ENV_ACM, nestas chaves:"
    grep -E '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$ENV_ACM" | grep "$MARCADOR" | cut -d= -f1 | sed 's/^/   /'
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi
  echo "== ambiente preenchido"

  # O par (banco, papel) junto: papel no PostgreSQL e do CLUSTER, nao do banco, entao conferir um
  # sem o outro deixaria passar o banco do QAS com o papel do DEV.
  cs="$(grep -E '^ConnectionStrings__FugaTES=' "$ENV_ACM" | tail -1 | cut -d= -f2-)"
  for exigido in "Database=$BANCO_QAS" "Username=$PAPEL_ACM" "Port=5433" "Search Path=fugates" "Passfile=$PASSFILE" "Enlist=false"; do
    case "$cs" in
      *"$exigido"*) ;;
      *) echo "A cadeia de conexao nao tem: $exigido"; echo "Nada foi alterado."; CONCLUIDO=1; exit 1 ;;
    esac
  done
  echo "== o par (banco, papel), a porta e o passfile sao do $NOME"

  grep -qx "Sap__BaseUrl=$SAP_QAS_URL" "$ENV_ACM" || { echo "Sap__BaseUrl nao e a do $NOME. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  grep -qx "Sap__SapClient=$SAP_QAS_CLI" "$ENV_ACM" || { echo "Sap__SapClient nao e $SAP_QAS_CLI. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== o par SAP e ($NOME, client $SAP_QAS_CLI)"


  # EXATAMENTE UM RECORTE. Dois fazem EhValida() falso e o motor recusa a partida; zero faz o
  # motor recuperar leases e ingerir TODOS os candidatos, varrendo a fila inteira. Nenhum dos
  # dois se descobre sem olhar o journal.
  n_rec=0
  if grep -qiE '^MotorIntegracao__AcmAutomatico__Enabled=true$' "$ENV_ACM"; then n_rec=$((n_rec+1)); fi
  if grep -qiE '^MotorIntegracao__AcmInboundWindow__Enabled=true$' "$ENV_ACM"; then n_rec=$((n_rec+1)); fi
  if grep -qE '^MotorIntegracao__AcmPilot(NumeroContrato|Centro|Item)=.' "$ENV_ACM"; then n_rec=$((n_rec+1)); fi
  if [ "$n_rec" != 1 ]; then
    echo "Recortes ativos: $n_rec. O codigo aceita exatamente um."
    if [ "$n_rec" = 0 ]; then
      echo "Com zero, o motor recupera leases e ingere TODOS os candidatos - varre a fila inteira."
    else
      echo "Com dois, MotorIntegracaoOptions.EhValida() fica falso e o motor recusa a partida."
    fi
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi
  echo "== exatamente um recorte ativo"

  if grep -qiE '^MotorIntegracao__AcmAutomatico__Enabled=true$' "$ENV_ACM"; then
    ref="$(grep -E '^MotorIntegracao__AcmAutomatico__AuthorizationReference=' "$ENV_ACM" | tail -1 | cut -d= -f2- || true)"
    maiuscula="$(printf '%s' "${ref:-}" | tr 'a-z' 'A-Z')"
    case "$maiuscula" in
      ""|PENDENTE|NOT_APPROVED|"NAO VALIDADO")
        echo "MotorIntegracao__AcmAutomatico__AuthorizationReference esta vazia ou e um texto de"
        echo "espera, e AcmAutomaticoOptions.EhValida() recusa exatamente esses valores. O recorte"
        echo "automatico precisa de uma autorizacao REAL do $NOME."
        echo "Nada foi alterado."; CONCLUIDO=1; exit 1
        ;;
    esac
    ref_dev="$(valor_efetivo "$DEV_ACM" MotorIntegracao__AcmAutomatico__AuthorizationReference)"
    if [ -n "$ref_dev" ] && [ "$ref" = "$ref_dev" ]; then
      echo "A autorizacao do recorte e a MESMA do DEV110: isso afirma para o $NOME uma aprovacao"
      echo "que foi concedida ao DEV. Nada foi alterado."
      CONCLUIDO=1; exit 1
    fi
    # Centro fora de CentrosAcm.Permitidos deixa EhValida() falso, e vazio nunca significa todos.
    centros="$(grep -E '^MotorIntegracao__AcmAutomatico__(Centro|Centros__[0-9]+)=' "$ENV_ACM" | cut -d= -f2- | sort -u || true)"
    if [ -z "$centros" ]; then
      echo "O recorte automatico nao declara centro nenhum, e vazio nao significa todos."
      echo "Nada foi alterado."; CONCLUIDO=1; exit 1
    fi
    for c in $centros; do
      case " $CENTROS_OK " in
        *" $c "*) ;;
        *) echo "Centro $c nao esta em CentrosAcm.Permitidos ($CENTROS_OK). Nada foi alterado."
           CONCLUIDO=1; exit 1 ;;
      esac
    done
    corte="$(grep -E '^MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc=' "$ENV_ACM" | tail -1 | cut -d= -f2- || true)"
    # Tira \r e espaco nas pontas ANTES de conferir. O systemd nao os tira, entao um valor com
    # espaco sobrando chegaria assim ao .NET e o DateTimeOffset recusaria - mas a minha guarda
    # recusava antes sem DIZER o que tinha lido, o que custou uma rodada inteira em 07/11/2026.
    corte="$(printf '%s' "$corte" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    if [ -n "$corte" ]; then
      case "$corte" in
        *Z|*+00:00)
          # Reescreve a linha limpa: se havia espaco sobrando, ele ia junto para o processo.
          perl -i -pe "s/^MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc=.*/MotorIntegracao__AcmAutomatico__RecebidoDesdeUtc=${corte}/" "$ENV_ACM"
          ;;
        *)
          echo "RecebidoDesdeUtc tem de terminar em Z ou +00:00; o codigo recusa fuso local"
          echo "(AcmAutomaticoOptions.EhValida() exige offset zero)."
          echo
          echo "   o arquivo diz: RecebidoDesdeUtc=$corte"
          echo "   a forma que passa: 2026-11-07T00:00:00Z"
          echo
          echo "Nada foi alterado."; CONCLUIDO=1; exit 1
          ;;
      esac
    fi
    # $centros tem uma linha por centro; sem achatar, a mensagem trunca no primeiro.
    echo "== recorte automatico: autorizacao propria, centros permitidos ($(printf '%s' "$centros" | tr '\n' ' ')), corte em UTC"
  else
    pc="$(grep -E '^MotorIntegracao__AcmPilotCentro=' "$ENV_ACM" | tail -1 | cut -d= -f2- || true)"
    pn="$(grep -E '^MotorIntegracao__AcmPilotNumeroContrato=' "$ENV_ACM" | tail -1 | cut -d= -f2- || true)"
    case "$pn" in
      ""|*[!0-9]*) echo "AcmPilotNumeroContrato tem de ser um numero. Nada foi alterado."
                   CONCLUIDO=1; exit 1 ;;
    esac
    if [ -z "$pc" ]; then
      echo "UsaPilotoAcm exige TAMBEM o AcmPilotCentro: o numero sozinho deixa EhValida() falso."
      echo "Nada foi alterado."; CONCLUIDO=1; exit 1
    fi
    case " $CENTROS_OK " in
      *" $pc "*) ;;
      *) echo "Centro $pc nao esta em CentrosAcm.Permitidos ($CENTROS_OK). Nada foi alterado."
         CONCLUIDO=1; exit 1 ;;
    esac
    pn_dev="$(valor_efetivo "$DEV_ACM" MotorIntegracao__AcmPilotNumeroContrato)"
    if [ -n "$pn_dev" ] && [ "$pn" = "$pn_dev" ]; then
      echo "O contrato piloto e o MESMO do DEV110: o QAS despacharia com o escopo do outro ambiente."
      echo "Nada foi alterado."; CONCLUIDO=1; exit 1
    fi
    echo "== recorte piloto: contrato $pn e centro $pc, diferentes do DEV"
  fi

  # O passfile: o libpq IGNORA em silencio se estiver mais aberto que 600, e usa a PRIMEIRA linha
  # que casa - linha repetida para o mesmo papel e ambiguidade, nao redundancia.
  [ -f "$PASSFILE" ] || { echo "$PASSFILE nao existe. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  [ "$(stat -c %a "$PASSFILE")" = 600 ] || { echo "$PASSFILE nao esta em modo 600; o libpq o ignoraria em silencio. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  rep="$(grep -c ":${PAPEL_ACM}:" "$PASSFILE" || true)"
  [ "$rep" = 1 ] || { echo "$PASSFILE tem $rep linhas para $PAPEL_ACM; o libpq usa a primeira. Deixe uma. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  sudo -u "$U" test -r "$PASSFILE" 2>/dev/null || { echo "O usuario $U nao consegue ler $PASSFILE - confira a travessia de $ENV_QAS. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== passfile em modo 600, com uma linha do $PAPEL_ACM, e o servico consegue le-la"

  # O release: o do DEV, lido sem copia. Nao adivinhar o caminho - os tres drop-ins do DEV
  # resetam WorkingDirectory e ExecStart, e so o efetivo vale.
  if [ -n "$REL_QAS" ]; then
    # RELEASE PROPRIO. O do DEV nao e tocado nem lido aqui.
    REL="$REL_QAS"
    [ -d "$REL" ] || { echo "REL_QAS=$REL nao existe. Nada foi alterado."; CONCLUIDO=1; exit 1; }
    DLL="$REL/FugaTES.HostIntegracao.dll"
    [ -f "$DLL" ] || { echo "Nao achei $DLL. O pacote foi extraido ai? Nada foi alterado."; CONCLUIDO=1; exit 1; }
    # O binario TEM de conhecer o $NOME, senao a unidade sobe e morre com
    # R165R_ACM_CONNECTION_METADATA_REQUIRED - que fala de metadado e nao de versao. Literal do
    # .NET e UTF-16 no assembly, por isso o tr antes do grep.
    ALVO="$REL/FugaTES.Aplicacao.dll"
    [ -f "$ALVO" ] || { echo "Nao achei $ALVO. Nada foi alterado."; CONCLUIDO=1; exit 1; }
    if [ "$(tr -d '\0' < "$ALVO" | grep -c "$PAPEL_ACM" || true)" = 0 ]; then
      echo "O release em $REL NAO conhece o $PAPEL_ACM - e anterior ao suporte ao $NOME."
      echo "Subir assim daria R165R_ACM_CONNECTION_METADATA_REQUIRED. Nada foi alterado."
      CONCLUIDO=1; exit 1
    fi
    echo "== release proprio do QAS: $REL (conhece o $PAPEL_ACM)"
    ARGV="/usr/bin/dotnet $DLL"
  else
    REL="$(dir_de "$DEV_ACM")"
    { [ -n "$REL" ] && [ -d "$REL" ]; } || { echo "Nao achei o WorkingDirectory efetivo do $DEV_ACM. Nada foi alterado."; CONCLUIDO=1; exit 1; }
    ARGV="$(argv_de "$DEV_ACM")"
    [ -n "$ARGV" ] || { echo "Nao achei o ExecStart efetivo do $DEV_ACM. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  fi
  primeiro="$(printf '%s' "$ARGV" | awk '{print $1}')"
  [ -x "$primeiro" ] || { echo "O executavel do ExecStart ($primeiro) nao e executavel. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  # A FRASE DEPENDE DE QUAL DOS DOIS CAMINHOS FOI TOMADO.
  #
  # Ela era uma so, "release do DEV lido sem copia: $REL", e com REL_QAS isso era FALSO em dobro:
  # o caminho impresso era o do $NOME, e o release do DEV nao chegava a ser lido. Linha que
  # afirma de onde veio o binario, dizendo o ambiente errado, e a pior especie de ruido numa
  # saida de instalacao - foi exatamente lendo esse tipo de linha que eu perdi ciclos nesta
  # semana acreditando no que o script dizia em vez de no que ele fazia.
  if [ -n "$REL_QAS" ]; then
    echo "== o release do DEV nao foi lido: este ambiente tem release proprio"
  else
    echo "== release do DEV lido sem copia: $REL"
  fi

  # A unidade e montada num rascunho e so entra em /etc/systemd/system depois da guarda abaixo.
  # Nao instalo um segundo trap EXIT aqui: ele SUBSTITUIRIA o que imprime o "INTERROMPIDO", e eu
  # perderia justamente o diagnostico de quando algo falha no meio.
  RASCUNHO="$(mktemp)"

  TIPO="$(tipo_de "$DEV_ACM")"; [ -n "$TIPO" ] || TIPO=simple

  {
    echo "[Unit]"
    echo "Description=FugaTES ACM - motor de integracao, ambiente $NOME"
    echo "After=network-online.target postgresql.service"
    echo "Wants=network-online.target"
    echo ""
    echo "[Service]"
    echo "Type=$TIPO"
    echo "User=$U"
    echo "Group=$U"
    echo "WorkingDirectory=$REL"
    echo "EnvironmentFile=$ENV_ACM"
    echo "Environment=DOTNET_EnableDiagnostics=0"
    echo "Environment=DOTNET_CLI_TELEMETRY_OPTOUT=1"
    echo "Environment=ASPNETCORE_ENVIRONMENT=Production"
    echo "Environment=FUGATES_INTEGRATION_WORKER_ENABLED=true"
    echo "# A MESMA TRAVA DA UNIDADE DO DEV, e aqui ela confere o arquivo do QAS. Sem contrato no"
    echo "# escopo piloto o motor despacharia qualquer integracao pendente ao CloudPrix, inclusive"
    echo "# se alguem der systemctl start direto, sem passar por este script."
    echo "ExecStartPre=/bin/sh -c 'grep -qiE \"^MotorIntegracao__AcmAutomatico__Enabled=true|^MotorIntegracao__AcmInboundWindow__Enabled=true|^MotorIntegracao__AcmPilotNumeroContrato=[0-9]\" $ENV_ACM'"
    echo "ExecStart=$ARGV"
    echo "Restart=no"
    echo "TimeoutStopSec=45"
    echo "KillMode=control-group"
    echo "NoNewPrivileges=true"
    echo "PrivateTmp=true"
    echo "ProtectSystem=strict"
    echo "ProtectHome=true"
    echo "UMask=0077"
    echo "SyslogIdentifier=fugates-acm-$SUF_ROTA"
    echo ""
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } > "$RASCUNHO"
  echo "== unidade montada, para voce conferir:"
  sed 's/^/      /' "$RASCUNHO"

  # A GUARDA CORRE ANTES DE A UNIDADE EXISTIR. Ela ja rodou depois de escrever o arquivo, e numa
  # recusa a unidade FICAVA no disco com o caminho do DEV: nao subia por este script, mas um
  # "systemctl start" manual depois passaria pela trava do ExecStartPre e subiria mesmo assim.
  if grep -nE 'fugates_dev|fugates_acm_hml_app|motor-dev|acm-r165' "$RASCUNHO" "$ENV_ACM" | grep -v ':[0-9]*:[[:space:]]*#'; then
    echo
    echo "Acima: o QAS esta citando caminho ou papel do DEV. A unidade nao foi criada."
    CONCLUIDO=1; exit 1
  fi
  install -m 0644 "$RASCUNHO" "${UNIDADES:?}/${UNIDADE:?}.service"
  rm -f "${RASCUNHO:?}"
  echo "== nem a unidade nem o ambiente do QAS citam caminho ou papel do DEV"

  systemctl daemon-reload
  # RESTART, NAO "enable --now".
  #
  # Em 08/11/2026 este bloco era "systemctl enable --now", e "--now" apenas INICIA quando a
  # unidade esta parada: com ela ja ativa, o processo velho continuou rodando. O script imprimiu
  # o arquivo de unidade novo, o "estado" disse active, e o motor seguiu no release de 07/11 com
  # o ambiente de 16:10 - sem o release novo e sem o mapeamento que acabara de ser acrescentado
  # ao acm-motor.env. Passamos uma hora lendo o resultado desse processo como se fosse do novo.
  #
  # O restart sobe a unidade parada tambem, entao ele cobre os dois casos.
  systemctl restart "$UNIDADE"
  systemctl enable "$UNIDADE" >/dev/null 2>&1 || true
  sleep 6
  echo
  echo "== estado"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")   (o do DEV)"
  if [ "$(ativo "$UNIDADE")" != active ]; then
    echo
    echo "O $UNIDADE NAO esta ativo. O journal:"
    echo "   sudo journalctl -u $UNIDADE -n 40 --no-pager"
    CONCLUIDO=1; exit 1
  fi

  # A CONFERENCIA OLHA O PROCESSO, NAO A UNIDADE.
  #
  # "systemctl show -p WorkingDirectory" devolve o que o ARQUIVO da unidade diz, mesmo que o
  # processo no ar tenha nascido de outro release - foi assim que o caminho novo apareceu numa
  # conferencia enquanto o binario velho rodava. /proc/<pid>/cwd e o diretorio que o processo
  # realmente abriu.
  PID_NO_AR="$(systemctl show "$UNIDADE" -p MainPID --value 2>/dev/null)"
  CWD_NO_AR=""
  # Em "if", e nao "[ ... ] && [ ... ] && VAR=...": com set -e, uma lista && que falha no meio e
  # um pe em falso que eu ja pisei - o aborto cai ANTES da mensagem de erro, e o operador fica
  # com um script que morreu sem dizer nada. Aqui o caminho de "nao deu para ler" tem de chegar
  # ate a recusa com nome.
  if [ -n "$PID_NO_AR" ] && [ "$PID_NO_AR" != 0 ]; then
    CWD_NO_AR="$(readlink "/proc/$PID_NO_AR/cwd" 2>/dev/null || true)"
  fi
  if [ "$CWD_NO_AR" != "$REL" ]; then
    echo
    echo "O processo no ar (pid ${PID_NO_AR:-nenhum}) esta em:"
    echo "   ${CWD_NO_AR:-<nao foi possivel ler>}"
    echo "e a unidade manda rodar de:"
    echo "   $REL"
    echo "Reinicie com 'sudo systemctl restart $UNIDADE' e confira de novo antes de ler qualquer"
    echo "resultado deste motor: o que estiver no ar e o release anterior."
    CONCLUIDO=1; exit 1
  fi
  echo "== o processo no ar (pid $PID_NO_AR) roda de $CWD_NO_AR"
  echo
  echo "Pronto: o motor ACM do $NOME esta ativo, no escopo de contrato do $NOME."
  CONCLUIDO=1
  ;;

reverter)
  systemctl disable --now "$UNIDADE" 2>/dev/null || true
  rm -f "${UNIDADES:?}/${UNIDADE:?}.service"
  systemctl daemon-reload
  echo "== $UNIDADE removido. $ENV_ACM foi preservado."
  printf '  %-30s %s\n' "$DEV_ACM" "$(ativo "$DEV_ACM")   (o do DEV, intocado)"
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|preparar|aplicar|reverter}"
  echo "     ESCOPO=automatico (padrao, o mesmo do DEV) ou ESCOPO=piloto."
  echo "     R57=1 liga o pipeline AcmR57:Normal, que exige os atestados do $NOME."
  echo "     CONTA_GUARDIAN=<sua referencia> declara que a conta Guardian e a mesma do DEV e"
  echo "     herda email, senha e assinatura - nunca a AuthorizationReference nem o"
  echo "     ContratoSoapInternalHmlHttpApproved, que sao decisao do $NOME."
  CONCLUIDO=1; exit 1
  ;;
esac
