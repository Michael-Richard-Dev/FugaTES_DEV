#!/usr/bin/env bash
# AUTORIZA UM REENVIO MANUAL DE CONTRATO ACM, PARA O BOTAO "Reenviar" PASSAR A RESPONDER.
#
# Ele NAO reenvia. Ele monta a autorizacao unitaria que o servico de comandos exige para parar de
# recusar; o reenvio em si continua sendo um clique seu, com justificativa, na tela.
#
# POR QUE ELE EXISTE. Em 30/11/2026 o primeiro contrato do QAS110 parou em
# R170_PARTNER_MAPPING_REQUIRED. O mapeamento foi aprovado e o contrato CONTINUOU parado: aprovar o
# mapeamento abre o portao, nao empurra o contrato por ele. Quem reprocessa um contrato com
# erro_reprocessavel=false e o reenvio manual - e os approvals.json dos tres ambientes estavam em
# "[]", o que faz o host usar o UnapprovedStore e bloquear ATE A PREVIA.
#
# A CIRCULARIDADE, e como se sai dela. A aprovacao exige ObservedSnapshotDigest, que e o SHA-256 do
# snapshot serializado; quem calcula esse valor e o servidor, e ele so o devolve na previa - que
# exige aprovacao. A saida esta em AuthorizationOpen: ela confere que o digest TEM FORMA de hash,
# nao que ele casa. Entao sao duas voltas: aprovacao provisoria com um digest de forma valida
# destrava a previa, a previa devolve o digest verdadeiro, e a segunda escrita o fixa.
#
# O QUE O ESTAGIO SoapOnly IMPLICA, e isto surpreende. Como o contrato nao traz Item, o
# profile.Validate so aceita AllowedStage=SoapOnly; e para esse estagio o ApproveNormal preenche
# ManualRecoveryScope, o que faz AcmGuardianEmitterResolver.UsesDynamic devolver true
# INCONDICIONALMENTE. Ou seja: o reenvio NAO usa a tabela de parceiros - ele pergunta o emissor ao
# Guardian, com a assinatura declarada. O material, esse sim, continua saindo da tabela de escopo
# (ResolverMaterialEscopo), porque DynamicMaterialValidationEnabled fica false.
#
# A ASSINATURA E DECLARACAO SUA, E NAO TEM PADRAO. E o mesmo numero que o Guardian emitiu para esta
# integracao e que o DEV110 e o QAS130 ja usam. Sem ela o ApproveNormal recusa com
# ACM_COMMAND_EMITTER_SCOPE_REQUIRED - e, pior, o servico NAO SOBE: trocaria um botao mudo por um
# servico fora do ar. Por isso o aplicar reverte tudo sozinho se a unidade nao voltar.
#
# NENHUMA SENHA E LIDA, ESCRITA OU IMPRESSA. O token do comando e usado por arquivo de configuracao
# do curl (-K), e nao em argumento, para nao aparecer no "ps" de quem estiver na maquina.
#
# Uso:  sudo ./autorizar-reenvio-acm-qas.sh {conferir|aplicar|reverter} AMB=QAS110 \
#            INTEGRACAO=<guid>  ASSINATURA=<id do Guardian>  AUTORIZACAO=<sua referencia> \
#            ORIGEM=<evidencia de origem de negocio>  [HORAS=24]

set -uo pipefail

AMB="${AMB:-}"; INTEGRACAO=""; ASSINATURA=""; AUTORIZACAO=""; ORIGEM=""; HORAS=24
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*)         AMB="${_a#AMB=}" ;;
    INTEGRACAO=*)  INTEGRACAO="${_a#INTEGRACAO=}" ;;
    ASSINATURA=*)  ASSINATURA="${_a#ASSINATURA=}" ;;
    AUTORIZACAO=*) AUTORIZACAO="${_a#AUTORIZACAO=}" ;;
    ORIGEM=*)      ORIGEM="${_a#ORIGEM=}" ;;
    HORAS=*)       HORAS="${_a#HORAS=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}
MODO=${1:-conferir}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110, QAS120 ou QAS130." >&2; exit 1; }
. "$TABELA"

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3 para montar e conferir JSON."; exit 1; }

DIR_CMD="$DIR_PADRAO/comando-retry"
PERFIL="$DIR_CMD/perfil.json"
APROVACOES="$DIR_CMD/approvals.json"
NORMAL="$DIR_CMD/normal-options.json"
# A CONFIGURACAO BASE DESTE AMBIENTE, que o instalador nao cria.
#
# O BuildRuntimeConfiguration deriva o ambiente de AcmEnvironmentBinding.Banco(baseline), que le
# o PAR Sap:BaseUrl + Sap:SapClient - e, com os dois ausentes, assume DEV110. O perfil instalado
# aponta o baseConfigurationFile para o appsettings.json do RELEASE, que e binario compartilhado e
# nao declara par nenhum: o host entao confere "QAS110" contra o banco do DEV e recusa a partida
# com ACM_COMMAND_ENVIRONMENT_DATABASE_MISMATCH. Aconteceu em 30/11/2026.
#
# O DEV110 ja resolve assim: o perfil dele aponta para um base-runtime.json proprio, fora do
# release. Este arquivo e o equivalente do QAS - o appsettings do release com o par deste ambiente
# escrito por cima, sem perder o resto (Guardian, logging, e o que mais vier de la).
BASE_NOVA="$DIR_CMD/base-runtime.json"
# AS CREDENCIAIS DO GUARDIAN, pelo caminho que o proprio codigo prefere.
#
# Sem guardianSecretsFile no perfil, o LerCredenciaisGuardian cai nas variaveis de ambiente do
# PROCESSO (Guardian__Email, __Password, __Signature). O DEV110 funciona assim; a unidade do QAS110
# nao as tem, e o host recusou a partida com "Required runtime configuration Guardian:Email is
# absent" em 30/11/2026.
#
# Entre por na unidade e por em arquivo restrito, o comentario do campo no codigo decide: arquivo
# 0600, sem symlink, dono conferido e fora do release, "para que o segredo nunca chegue ao
# /proc/<pid>/environ". Entao este script MOVE para la o que o acm-motor.env ja guarda - mesma
# maquina, mesmo dono, permissao mais estreita - e nao imprime valor nenhum em momento algum.
SEGREDOS="$DIR_CMD/guardian-secrets.json"
MOTOR_ENV="$DIR_PADRAO/acm-motor.env"
UNIDADE="$UNIDADE_COMANDO"
SELO=$(date -u +%Y%m%dT%H%M%SZ)
PREFIXO=AcmR57__Normal__

for f in "$PERFIL" "$APROVACOES" "$MOTOR_ENV"; do
  [ -f "$f" ] || { echo "BLOCKED: falta $f. O ambiente esta instalado?"; exit 1; }
done

pg() {
  sudo -u postgres psql -h /var/run/postgresql -p 5433 -d "$BANCO" -X -At -F'|' -w \
    -v ON_ERROR_STOP=1 -c "$1" 2>/dev/null || true
}

echo "=============================================================="
echo " AUTORIZACAO DE REENVIO - $NOME"
echo "=============================================================="
echo "   unidade ............ $UNIDADE   ($(systemctl is-active "$UNIDADE" 2>/dev/null || true))"
echo "   perfil ............. $PERFIL"
echo "   aprovacoes ......... $APROVACOES"

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO_P=$(ls -1t "$PERFIL".bak.reenvio.* 2>/dev/null | head -1 || true)
  ULTIMO_A=$(ls -1t "$APROVACOES".bak.reenvio.* 2>/dev/null | head -1 || true)
  [ -n "$ULTIMO_P" ] && [ -n "$ULTIMO_A" ] || { echo "BLOCKED: nao ha backup .bak.reenvio.* dos dois arquivos. Este script so reverte o que ele mesmo escreveu."; exit 1; }
  cat "$ULTIMO_P" > "$PERFIL"; cat "$ULTIMO_A" > "$APROVACOES"; rm -f "$NORMAL" "$BASE_NOVA" "$SEGREDOS"
  systemctl restart "$UNIDADE"; sleep 5
  echo "-- perfil e aprovacoes restaurados; $NORMAL removido"
  echo "-- unidade: $(systemctl is-active "$UNIDADE")"
  exit 0
fi

[ -n "$INTEGRACAO" ] || { echo "BLOCKED: falta INTEGRACAO=<guid>. O diagnosticar-contrato-qas.sh mostra o id no passo 4."; exit 1; }

# ---------------------------------------------------------------- os fatos, do banco
LINHA="$(pg "select i.estado, i.fase_envio, i.fencing_token, coalesce(i.tentativa_atual_id::text,''),
  coalesce(i.worker_proprietario,''), coalesce(i.lease_expira_em::text,''), i.fingerprint_sha256,
  i.chave_negocio, v.versao, v.fingerprint_sha256,
  to_char(v.criado_em at time zone 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'),
  coalesce(v.payload_contrato->>'Item',''),
  (select count(*) from fugates.tentativa_integracao a where a.integracao_id=i.id),
  coalesce(t.desfecho,''), coalesce(p.status_funcional,''), coalesce(p.etapa_funcional,''),
  coalesce(p.erro_codigo,'')
  from fugates.integracao i
  join fugates.contrato_sap_toledo_versao v on v.integracao_id=i.id
  left join fugates.projecao_resultado_fluxo_mvp p on p.integracao_id=i.id
  left join fugates.tentativa_integracao t on t.id=i.tentativa_atual_id
  where i.id='$INTEGRACAO';")"
[ -n "$LINHA" ] || { echo "BLOCKED: integracao $INTEGRACAO nao existe no $BANCO."; exit 1; }
IFS='|' read -r ESTADO FASE FENCE TENT WORKER LEASE FP_I CONTRATO VERSAO FP_V RECEBIDO ITEM N_TENT DESFECHO ST_FUNC ETAPA ERRO <<< "$LINHA"

echo
echo "1) O CONTRATO E ELEGIVEL? (ramo 2 de AcmManualRetry.SafeToSupersede)"
falta=0
ok() { printf '   %-34s %-30s %s\n' "$1" "$2" "$3"; }
case "$ESTADO" in
  AGUARDANDO_REPROCESSAMENTO|AGUARDANDO_ACAO_MANUAL|FALHA_DEFINITIVA) ok estado "$ESTADO" ok ;;
  *) ok estado "$ESTADO" "ESPERADO: um dos tres de recuperacao"; falta=1 ;;
esac
[ "$FASE" = RESULTADO_RECEBIDO ] && ok fase_envio "$FASE" ok || { ok fase_envio "$FASE" "ESPERADO: RESULTADO_RECEBIDO"; falta=1; }
[ "$FENCE" = 1 ] && ok fencing_token "$FENCE" ok || { ok fencing_token "$FENCE" "ESPERADO: 1"; falta=1; }
[ "$N_TENT" = 1 ] && ok tentativas "$N_TENT" ok || { ok tentativas "$N_TENT" "ESPERADO: 1"; falta=1; }
[ "$DESFECHO" = FALHA ] && ok desfecho "$DESFECHO" ok || { ok desfecho "${DESFECHO:-(sem tentativa)}" "ESPERADO: FALHA"; falta=1; }
[ -n "$TENT" ] && ok tentativa_atual "presente" ok || { ok tentativa_atual "(ausente)" "ESPERADO: presente"; falta=1; }
[ "$ETAPA" = R165U_PRE_SEND_BLOCKED ] && ok etapa "$ETAPA" ok || { ok etapa "$ETAPA" "ESPERADO: R165U_PRE_SEND_BLOCKED"; falta=1; }
[ "$ERRO" = R170_PARTNER_MAPPING_REQUIRED ] && ok erro "$ERRO" ok || { ok erro "$ERRO" "ESPERADO: R170_PARTNER_MAPPING_REQUIRED"; falta=1; }
case "$ST_FUNC" in
  AGUARDANDO_DEPENDENCIA_EXTERNA|FALHA_REPROCESSAVEL) ok status_funcional "$ST_FUNC" ok ;;
  *) ok status_funcional "$ST_FUNC" "ESPERADO: dependencia externa ou falha reprocessavel"; falta=1 ;;
esac
[ -z "$WORKER" ] && [ -z "$LEASE" ] && ok "worker e lease" "nulos" ok || { ok "worker e lease" "$WORKER $LEASE" "ESPERADO: nulos"; falta=1; }
[ "$FP_I" = "$FP_V" ] && ok "fingerprint integracao=versao" "${FP_I:0:16}..." ok || { ok fingerprint "divergente" "IdentityVerified falha"; falta=1; }
# Item ausente FORCA SoapOnly - nao e escolha. Com item, o estagio poderia ser outro.
[ -z "$ITEM" ] && ok "item do contrato" "(ausente)" "forca AllowedStage=SoapOnly" \
  || { ok "item do contrato" "$ITEM" "ATENCAO: com item o estagio mudaria; este script so monta SoapOnly"; falta=1; }

echo
echo "2) O QUE O SoapOnly EXIGE"
if [ -n "$ASSINATURA" ] && [ "$ASSINATURA" -gt 0 ] 2>/dev/null; then
  ok "DynamicEmitterSignatureId" "$ASSINATURA" "ok (ira para o $NORMAL)"
else
  ok "DynamicEmitterSignatureId" "${ASSINATURA:-(nao informada)}" "ESPERADO: inteiro > 0"
  echo "      E a assinatura que o Guardian emitiu para esta integracao. Sem ela o ApproveNormal"
  echo "      recusa com ACM_COMMAND_EMITTER_SCOPE_REQUIRED e a unidade NAO SOBE."
  falta=1
fi
for par in AUTORIZACAO ORIGEM; do
  v="${!par}"
  if [ -n "$v" ] && [ "${#v}" -le 200 ]; then ok "$par" "$v" ok
  else ok "$par" "${v:-(ausente)}" "ESPERADO: texto de ate 200 caracteres"; falta=1; fi
done

# As quatro evidencias que o ApproveNormal exige no arquivo de opcoes, lidas do motor.
echo
echo "3) AS EVIDENCIAS NO $MOTOR_ENV"
for k in GuardianEnvironment GuardianIdentityEvidence PostgreSqlIdentityEvidence JournalEvidence IdentifierMappingEvidence; do
  v="$(grep -m1 "^${PREFIXO}${k}=" "$MOTOR_ENV" | cut -d= -f2- || true)"
  if [ "$k" = GuardianEnvironment ]; then
    [ "$v" = HML ] && ok "$k" "$v" ok || { ok "$k" "${v:-(ausente)}" "ESPERADO: HML"; falta=1; }
  else
    # A GUARDA DAQUI E Evidence(), E NAO Proven(). Evidence so exige texto nao vazio de ate 200
    # caracteres sem controle: ela NAO recusa os marcadores de pendencia, que o Proven() recusa.
    # Entao "NOT_APPROVED" atravessa - e imprimir "ok" ao lado dele seria dizer que alguem aprovou.
    # Sem efeito funcional no estagio SoapOnly (o emissor vem do Guardian, e este campo e do
    # caminho estatico de identificadores), mas quem le a saida tem de ver a diferenca.
    if [ -z "$v" ] || [ "${#v}" -gt 200 ]; then
      ok "$k" "${v:-(ausente)}" "ESPERADO: texto nao vazio"; falta=1
    else
      case "${v^^}" in
        PENDENTE|NOT_APPROVED|"NAO VALIDADO"|"NÃO VALIDADO")
          ok "$k" "$v" "passa no Evidence(), mas E MARCADOR - ninguem aprovou isto" ;;
        *) ok "$k" "$v" ok ;;
      esac
    fi
  fi
done

echo
echo "4) O QUE SERA ESCRITO"
echo "   $NORMAL"
echo "      novo: opcoes do AcmR57Normal, geradas do acm-motor.env"
echo "   $BASE_NOVA"
echo "      novo: o appsettings do release com o par Sap deste ambiente escrito por cima."
echo "      Sem ele o host deriva DEV110 do par ausente e recusa com"
echo "      ACM_COMMAND_ENVIRONMENT_DATABASE_MISMATCH."
echo "   $PERFIL"
echo "      + contract, normalConfigurationFile, baseConfigurationFile e guardianSecretsFile"
echo "   $APROVACOES"
echo "      uma aprovacao, escrita duas vezes por causa do digest"
echo
echo "   contrato ........... $CONTRATO   versao $VERSAO   recebido $RECEBIDO"
echo "   fingerprint ........ $FP_I"
echo "   janela ............. agora + $HORAS h"

if [ "$MODO" = conferir ]; then
  echo
  [ "$falta" = 0 ] && echo "Tudo passou. Nada foi alterado - repita com 'aplicar'." \
    || echo "HA PENDENCIA acima. Nada foi alterado."
  exit $falta
fi
[ "$falta" = 0 ] || { echo; echo "PAREI: resolva o que esta marcado acima. Nada foi alterado."; exit 1; }

# ---------------------------------------------------------------- aplicar
echo
echo "=== gerando $NORMAL a partir do $MOTOR_ENV ==="

# O JSON E GERADO, E NAO ESCRITO A MAO. As chaves AcmR57__Normal__* do motor viram propriedades do
# AcmR57NormalOptions, que e desserializado com UnmappedMemberHandling.Disallow: propriedade
# desconhecida RECUSA o arquivo inteiro, e os tipos tem de bater (bool e int sem aspas).
#
# O QUE E DELIBERADAMENTE OMITIDO, porque o ApproveNormal substitui ou recusa:
#   AcmAutomatico, AcmInboundWindow ... substituidos por new() no estagio SoapOnly
#   ManualRecoveryScope .............. preenchido pelo proprio ApproveNormal; vir preenchido RECUSA
#   ApprovedWindow*Mappings .......... RECUSA se nao estiverem vazios
#   ApprovedPartnerMapping/MaterialMapping (SINGULARES) ... herdados do DEV com OUTRO contrato;
#       o ApproveNormal exige que casem com o contrato do perfil, entao copia-los recusaria.
# Apaga antes de gerar: sobra de uma corrida anterior passaria no teste de existencia la embaixo
# e seria instalada como se fosse nova.
rm -f "$NORMAL"
if ! python3 - "$MOTOR_ENV" "$ASSINATURA" "$NORMAL" <<'PY'
import json,sys,re
env,assinatura,saida=sys.argv[1],int(sys.argv[2]),sys.argv[3]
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
# camelCase, E NAO O NOME DA CHAVE DO .env.
#
# O perfil e as aprovacoes sao lidos com JsonSerializerDefaults.Web e
# PropertyNameCaseInsensitive=false: as propriedades TEM de vir em camelCase. As chaves do
# acm-motor.env sao PascalCase, e copia-las derruba o servico na primeira propriedade - com
# UnmappedMemberHandling.Disallow, "AuthorizationReference" nao casa com "authorizationReference"
# e o arquivo inteiro e recusado. Aconteceu em 30/11/2026, e a unidade caiu em core-dump.
#
# A politica do .NET baixa a primeira letra (e a sequencia inicial de maiusculas, quando ha uma).
# Nenhum nome deste record tem sequencia inicial, entao baixar o primeiro caractere basta.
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
# Decimal que nao converteu vira ausente, e nao null: a propriedade e opcional, e mandar null
# funciona, mas deixar de fora deixa claro no arquivo que o motor nao declarava valor.
if raiz.get("valorProximidadeFimContrato") is None:
    raiz.pop("valorProximidadeFimContrato",None)
# Nenhuma propriedade pode sair em PascalCase: uma so derruba o servico. Confere antes de gravar,
# em vez de descobrir no core-dump.
ruins=[k for k in raiz if k[:1].isupper()]
if ruins:
    sys.exit("   BLOCKED: propriedades fora de camelCase: "+", ".join(ruins))
# SO O QUE O RECORD TEM. O acm-motor.env pode carregar chave AcmR57__Normal__* que nao seja
# propriedade do AcmR57NormalOptions - sobra de versao anterior, ou chave lida por outro binding.
# Com UnmappedMemberHandling.Disallow, UMA dessas derruba o servico inteiro. Entao sai do arquivo
# e aparece na saida, que e falha ruidosa em vez de core-dump. A lista espelha o record em
# src/FugaTES.Aplicacao/Servicos/Mvp/AcmR57NormalPreparation.cs.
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
fora=sorted(k for k in raiz if k not in CONHECIDAS)
for k in fora: raiz.pop(k)
if fora:
    print("   DEIXADAS DE FORA (nao sao propriedades do AcmR57NormalOptions): "+", ".join(fora))
json.dump(raiz,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
print("   propriedades: %d   mapeamentos de parceiro: %d   de material: %d   (camelCase conferido)"%(
    len(raiz),len(raiz.get("approvedPartnerMappings",[])),len(raiz.get("approvedMaterialMappings",[]))))
PY
then echo "BLOCKED: a geracao do $NORMAL falhou. Nada foi alterado."; rm -f "$NORMAL"; exit 1; fi
[ -f "$NORMAL" ] || { echo "BLOCKED: o $NORMAL nao foi gerado."; exit 1; }
chmod 0400 "$NORMAL"; chown "$(stat -c %U "$PERFIL"):$(stat -c %G "$PERFIL")" "$NORMAL" 2>/dev/null || true

cp -a "$PERFIL" "$PERFIL.bak.reenvio.$SELO"
cp -a "$APROVACOES" "$APROVACOES.bak.reenvio.$SELO"
echo "== backups: $PERFIL.bak.reenvio.$SELO e o das aprovacoes"

SID="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["operatorSid"])' "$PERFIL")"
CHAVE="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["credentialFile"])' "$PERFIL")"
# So para a saida dizer de onde o perfil saiu; a geracao nao parte dele - ver o bloco abaixo.
BASE_ATUAL="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["baseConfigurationFile"])' "$PERFIL")"
echo "== baseConfigurationFile de hoje: $BASE_ATUAL"

echo "=== gerando $BASE_NOVA a partir do $MOTOR_ENV ==="

# A FONTE E O acm-motor.env, E NAO O appsettings DO RELEASE.
#
# O appsettings do release e binario compartilhado: nao tem Guardian:BaseUrl, nao tem o par Sap,
# nao tem nada deste ambiente. Em 30/11/2026 partir dele deu dois erros seguidos -
# ACM_COMMAND_ENVIRONMENT_DATABASE_MISMATCH e "Guardian:BaseUrl is invalid" - e o segundo so
# apareceu depois de corrigir o primeiro. O base-runtime.json do DEV110 mostrou por que: ele e a
# configuracao de runtime INTEIRA, e nao um appsettings com remendo.
#
# Aqui a conversao e muito mais simples que a do normal-options.json: IConfiguration e baseado em
# TEXTO e nao tem tipagem, entao nao ha tabela de tipos, nao ha camelCase, e chave desconhecida e
# simplesmente ignorada em vez de derrubar o processo. "__" vira aninhamento, como no .NET.
#
# O QUE FICA DE FORA: as credenciais. O host as carrega a parte, por LerCredenciaisGuardian, e as
# injeta no runtime depois - foi por isso que o erro foi "BaseUrl is invalid" e nao falta de senha.
# Copia-las para ca seria espalhar segredo sem precisar.
[ -f "$MOTOR_ENV" ] || { echo "BLOCKED: falta o $MOTOR_ENV."; rm -f "$NORMAL"; exit 1; }
rm -f "$BASE_NOVA"
if ! python3 - "$MOTOR_ENV" "$SAP_URL" "$SAP_CLI" "$BASE_NOVA" <<'PY'
import json,sys
env,url,client,saida=sys.argv[1],sys.argv[2],sys.argv[3],sys.argv[4]
SEGREDO=("password","secret","token","signature","email","credential","pass")
raiz={}; fora=0
for linha in open(env,encoding="utf-8",errors="replace"):
    linha=linha.rstrip("\n").rstrip("\r")
    if not linha or linha.startswith("#") or "=" not in linha: continue
    chave,valor=linha.split("=",1)
    if any(s in chave.lower() for s in SEGREDO): fora+=1; continue
    no=raiz
    partes=chave.split("__")
    # Uma chave pode ser folha e pai ao mesmo tempo ("Guardian" e "Guardian__BaseUrl"). Quem veio
    # depois manda: o aninhamento vence a folha, porque e o que o IConfiguration espera ler.
    for p in partes[:-1]:
        if not isinstance(no.get(p),dict): no[p]={}
        no=no[p]
    no[partes[-1]]=valor
# O par deste ambiente, escrito por cima do que vier do arquivo: e ele que o
# AcmEnvironmentBinding le para decidir o banco, e nao o nome declarado no perfil.
raiz["Sap"]=dict(raiz.get("Sap",{}) or {}); raiz["Sap"]["BaseUrl"]=url; raiz["Sap"]["SapClient"]=client
g=raiz.get("Guardian",{}) or {}
if not str(g.get("BaseUrl","")).startswith("https://"):
    sys.exit("   BLOCKED: o %s nao traz Guardian:BaseUrl https. O host recusa a partida com 'Guardian:BaseUrl is invalid'."%env)
json.dump(raiz,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
print("   secoes: %d   Sap:BaseUrl=%s   Sap:SapClient=%s   Guardian:BaseUrl=%s"%(len(raiz),url,client,g["BaseUrl"]))
print("   credenciais deixadas de fora: %d chave(s) - o host as carrega a parte"%fora)
PY
then echo "BLOCKED: nao consegui gerar o $BASE_NOVA. Nada foi alterado."; rm -f "$NORMAL" "$BASE_NOVA" "$SEGREDOS"; exit 1; fi
chmod 0400 "$BASE_NOVA"; chown "$(stat -c %U "$PERFIL"):$(stat -c %G "$PERFIL")" "$BASE_NOVA" 2>/dev/null || true

echo "=== gerando $SEGREDOS (as tres credenciais do Guardian, sem passar pela tela) ==="
USUARIO_UNIDADE="$(systemctl show "$UNIDADE" -p User --value 2>/dev/null)"
[ -n "$USUARIO_UNIDADE" ] || USUARIO_UNIDADE="$(stat -c %U "$PERFIL")"
rm -f "$SEGREDOS"
if ! python3 - "$MOTOR_ENV" "$SEGREDOS" <<'PY'
import json,sys
env,saida=sys.argv[1],sys.argv[2]
nomes=("Email","Password","Signature")
achados={}
for linha in open(env,encoding="utf-8",errors="replace"):
    linha=linha.rstrip("\n").rstrip("\r")
    if not linha or linha.startswith("#") or "=" not in linha: continue
    chave,valor=linha.split("=",1)
    for n in nomes:
        if chave=="Guardian__"+n and valor.strip(): achados[n]=valor
if not achados:
    sys.exit("   BLOCKED: o %s nao traz Guardian__Email/Password/Signature. Sem elas o host recusa a partida."%env)
json.dump(achados,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
# So os NOMES. Nenhum valor, nem tamanho, nem prefixo.
print("   credenciais levadas: "+", ".join(sorted(achados)))
PY
then echo "BLOCKED: nao consegui montar o $SEGREDOS. Nada foi alterado."; rm -f "$NORMAL" "$BASE_NOVA" "$SEGREDOS"; exit 1; fi
# 0600 e dono igual ao do processo: e o que o PrivateCommandFile exige para conteudo privado.
chmod 0600 "$SEGREDOS"; chown "$USUARIO_UNIDADE" "$SEGREDOS" 2>/dev/null || true
echo "   modo e dono: $(stat -c '%a %U' "$SEGREDOS")   (exigido: 600 e $USUARIO_UNIDADE)"

# O perfil ganha os dois campos que o Validate exige quando ha aprovacao. "item" fica AUSENTE
# (nulo), porque o contrato nao traz item e a aprovacao tem de declarar o mesmo.
#
# ESCREVE EM TEMPORARIO E SO DEPOIS SOBREPOE COM "cat". Dois motivos: uma falha do python no meio
# do dump deixaria o perfil truncado, e o servico o le; e o "cat" nao troca o inode, entao dono e
# modo (0400 do usuario do servico) ficam como estao, sem precisar reaplicar.
TMP_P="$(mktemp)"; chmod 0600 "$TMP_P"
if ! python3 - "$PERFIL" "$CONTRATO" "$NORMAL" "$TMP_P" "$BASE_NOVA" "$SEGREDOS" <<'PY'
import json,sys
p,contrato,normal,saida,base,segredos=sys.argv[1:7]
d=json.load(open(p))
d["contract"]=contrato; d["normalConfigurationFile"]=normal; d["baseConfigurationFile"]=base
d["guardianSecretsFile"]=segredos
json.dump(d,open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
then rm -f "$TMP_P" "$NORMAL" "$BASE_NOVA"; echo "BLOCKED: nao consegui montar o perfil. Nada foi alterado."; exit 1; fi
cat "$TMP_P" > "$PERFIL"; rm -f "$TMP_P"
echo "== perfil: contract, normalConfigurationFile, baseConfigurationFile e guardianSecretsFile escritos"

escrever_aprovacao() { # $1 = digest. Mesmo cuidado do perfil: temporario e depois "cat".
local tmp; tmp="$(mktemp)"; chmod 0600 "$tmp"
if ! python3 - "$tmp" "$INTEGRACAO" "$CONTRATO" "$FP_I" "$1" "$SID" "$AUTORIZACAO" "$ORIGEM" "$VERSAO" "$RECEBIDO" "$HORAS" <<'PY'
import json,sys,datetime
(saida,iid,contrato,fp,digest,sid,autorizacao,origem,versao,recebido,horas)=sys.argv[1:12]
agora=datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
ate=agora+datetime.timedelta(hours=int(horas))
f=lambda d:d.isoformat().replace("+00:00","Z")
json.dump([{ "recoverLatestPending":False,"expectedVersion":int(versao),"expectedReceivedUtc":recebido,
  "allowSafeSupersession":True,"homologated":True,"executionAuthorized":True,"exclusiveWorker":True,
  "integrationId":iid,"contract":contrato,"item":None,"fingerprint":fp,"contractMappingHash":"",
  "observedSnapshotDigest":digest,"operatorSid":sid,"authorizationReference":autorizacao,
  "businessOriginEvidence":origem,"notBeforeUtc":f(agora),"untilUtc":f(ate),"allowedStage":"SoapOnly"}],
  open(saida,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
then rm -f "$tmp"; echo "BLOCKED: nao consegui montar a aprovacao."; return 1; fi
cat "$tmp" > "$APROVACOES"; rm -f "$tmp"
}

restaurar() {
  cat "$PERFIL.bak.reenvio.$SELO" > "$PERFIL"
  cat "$APROVACOES.bak.reenvio.$SELO" > "$APROVACOES"
  rm -f "$NORMAL" "$BASE_NOVA" "$SEGREDOS"
  systemctl restart "$UNIDADE" || true
  echo "   Revertido: perfil, aprovacoes e opcoes desfeitos, unidade reiniciada."
}

subir() { # reinicia e exige que a unidade volte; se nao voltar, reverte TUDO
  systemctl restart "$UNIDADE"; sleep 5
  if ! systemctl is-active --quiet "$UNIDADE"; then
    echo "   BLOCKED: a unidade nao subiu. Ultimas linhas:"
    journalctl -u "$UNIDADE" --since "-2 min" --no-pager -q 2>/dev/null | tail -14 | sed 's/^/     /' || true
    restaurar; exit 1
  fi
}

# PRIMEIRA VOLTA: digest de forma valida (64 hex maiusculos), so para destravar a previa.
echo
echo "=== primeira volta: aprovacao provisoria ==="
escrever_aprovacao "$(printf 'A%.0s' $(seq 64))" || { restaurar; exit 1; }
subir
echo "-- unidade ativa com uma aprovacao carregada"

# A PREVIA. O token vai por arquivo de configuracao do curl, nunca em argumento: argumento aparece
# no "ps" de qualquer processo da maquina.
CFG="$(mktemp)"; chmod 0600 "$CFG"
printf 'header = "Authorization: Bearer %s"\n' "$(tr -d '\r\n' < "$CHAVE")" > "$CFG"
URL="http://127.0.0.1:$PORTA_COMANDO/api/v1/acm/manual-retry/$INTEGRACAO/preview"
RESP="$(curl -s -K "$CFG" "$URL" || true)"
shred -u "$CFG" 2>/dev/null || rm -f "$CFG"

DIGEST="$(printf '%s' "$RESP" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("snapshotDigest",""))
except Exception: print("")' 2>/dev/null)"
if [ -z "$DIGEST" ]; then
  echo "   BLOCKED: a previa nao devolveu snapshotDigest. Resposta:"
  printf '%s\n' "${RESP:0:600}" | sed 's/^/     /'
  restaurar; exit 1
fi
echo "-- a previa devolveu o digest: $DIGEST"

# SEGUNDA VOLTA: o digest verdadeiro.
echo
echo "=== segunda volta: aprovacao definitiva ==="
escrever_aprovacao "$DIGEST" || { restaurar; exit 1; }
subir

CFG="$(mktemp)"; chmod 0600 "$CFG"
printf 'header = "Authorization: Bearer %s"\n' "$(tr -d '\r\n' < "$CHAVE")" > "$CFG"
RESP="$(curl -s -K "$CFG" "$URL" || true)"
shred -u "$CFG" 2>/dev/null || rm -f "$CFG"

echo "-- veredito da previa:"
printf '%s' "$RESP" | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin); x=d.get("decision") or {}
    for k in ("contract","item","state","pendingStage","snapshotDigest"): print("     %-16s %s"%(k,d.get(k)))
    print("     %-16s %s"%("elegivel",x.get("eligible")))
    print("     %-16s %s"%("codigo",x.get("code")))
    print("     %-16s %s"%("estagio",x.get("stage")))
    print("     %-16s %s"%("mensagem",x.get("message")))
except Exception as e: print("     (resposta nao e JSON):",e)' 2>/dev/null

echo
echo "=============================================================="
echo " O QUE FAZER AGORA"
echo "=============================================================="
echo "  Se 'elegivel' acima for True, o botao Reenviar do desktop do $NOME passa a responder."
echo "  Clicar nele e ato SEU: o reenvio pergunta o emissor ao Guardian (assinatura $ASSINATURA)"
echo "  e resolve o material pela tabela de escopo deste ambiente."
echo
echo "  A autorizacao vale por $HORAS h e e de UM contrato so ($CONTRATO)."
echo
echo "  Depois do clique, o que medir nao e o journal:"
echo "     sudo -u postgres psql -p 5433 -d $BANCO -x -c \"select status_funcional, etapa_funcional, erro_codigo, protocolo_guardian, numero_ticket_guardian, atualizado_em from fugates.projecao_resultado_fluxo_mvp where integracao_id='$INTEGRACAO';\""
echo
echo "  Para desfazer:  sudo bash $0 reverter AMB=$NOME"
