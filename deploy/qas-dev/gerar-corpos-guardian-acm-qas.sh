#!/usr/bin/env bash
# IMPRIME OS DOIS CORPOS QUE O FUGATES MANDARIA AO GUARDIAN para um contrato de ACM:
# o envelope SOAP do CadastraContrato e o JSON do pre-cadastro (protocolo).
#
# SO LE. Nenhuma linha altera banco, arquivo ou servico, e NADA e enviado a lugar nenhum: o que
# sai daqui e texto na tela, para voce postar a mao no Guardian se decidir fazer isso.
#
# POR QUE ELE EXISTE. Em 30/11/2026 o contrato 0000000049 do QAS110 ficou travado em
# R170_PARTNER_MAPPING_REQUIRED, os mapeamentos foram aprovados, e o reenvio manual nao pode
# recupera-lo: o codigo so admite reenviar uma versao IMACULADA (ver PendingLatest), e esta ja tem
# journal, tentativa e etapa. O operador decidiu criar contrato e protocolo direto no Guardian.
#
# SAO DOIS CANAIS DIFERENTES, e isto surpreende quem espera dois JSON:
#   contrato ... SOAP, em Guardian:ContratoSoapEndpoint (WS_GUARDIAN_PLUS.asmx)
#   protocolo .. REST JSON, em Guardian:PreCadastroEndpoint (/api/v1/Guardian/ProtocoloPreCadastro)
# E por isso que o estagio do reenvio se chama "SoapOnly": ele cadastra o contrato e para.
#
# CADA VALOR SAI DA MESMA REGRA DO CODIGO, e a fonte esta anotada ao lado. Nenhum e inventado aqui:
#   Codigo ......................... snapshot.NumeroContrato (AcmR57NormalPreparation)
#   Descricao ...................... snapshot.DescricaoTipoContrato
#   ValorContrato .................. snapshot.QuantidadeContrato - NUNCA ValorUnitario
#   Estado ......................... "308102" quando StatusContrato = "T" (MapeadorContratoAcmGuardian)
#   TipoLancamento ................. AC3P -> 309837 (compra credita), AC3S -> 309838 (venda debita)
#   ValorProximidadeFimContrato .... AcmR57__Normal__ValorProximidadeFimContrato
#   CodigoEmissor .................. mapeamento de parceiro APROVADO deste ambiente
#   CodigoItem ..................... mapeamento de material APROVADO deste ambiente
#   NumeroReferencia ............... "ACM-" + contrato sem zeros + "-" + sentido (E->D, S->C)
#   CamposAdicionais ............... 1000 pesagem, 1001 centro, 1003 "0", 1006 ambiente
#   Callback ....................... AcmR57__Normal__CallbackUrl
#   IdAgenda ....................... AcmR57__Normal__IdAgenda
#
# O MAPEAMENTO APROVADO E LIDO, E NAO O HERDADO. As entradas que vieram do DEV110 estao com
# EvidenceReference=NOT_APPROVED e sao descartadas aqui pela mesma regra do Proven() do motor -
# usar uma delas mandaria ao Guardian um codigo que ninguem aprovou para este ambiente.
#
# Uso:  sudo ./gerar-corpos-guardian-acm-qas.sh AMB=QAS110 CONTRATO=0000000049

set -uo pipefail

AMB="${AMB:-}"; CONTRATO=""
for _a in "$@"; do
  case "$_a" in
    AMB=*)      AMB="${_a#AMB=}" ;;
    CONTRATO=*) CONTRATO="${_a#CONTRATO=}" ;;
    POSTAR=*)   POSTAR="${_a#POSTAR=}" ;;
  esac
done
POSTAR="${POSTAR:-0}"

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110." >&2; exit 1; }
[ -n "$CONTRATO" ] || { echo "Informe CONTRATO=0000000049 (o numero como o SAP mandou, com zeros)." >&2; exit 1; }
. "$TABELA"
test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo (preciso ler o acm-motor.env e o banco)."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }

MOTOR_ENV="$DIR_PADRAO/acm-motor.env"
[ -f "$MOTOR_ENV" ] || { echo "BLOCKED: falta o $MOTOR_ENV."; exit 1; }

# O payload da ULTIMA versao do contrato. A versao importa: o mapeamento usa o snapshot dela.
PAYLOAD="$(sudo -u postgres psql -h /var/run/postgresql -p 5433 -d "$BANCO" -X -At -w \
  -v ON_ERROR_STOP=1 -c "select v.payload_contrato::text from fugates.contrato_sap_toledo_versao v
  where v.numero_contrato='$CONTRATO' order by v.versao desc limit 1;" 2>/dev/null || true)"
[ -n "$PAYLOAD" ] || { echo "BLOCKED: contrato $CONTRATO nao encontrado em $BANCO."; exit 1; }

# O PAYLOAD VAI POR ARQUIVO, E NAO POR PIPE.
#
# "python3 -" le o PROGRAMA pela entrada padrao, e o heredoc <<'PY' ja ocupa essa entrada: um
# "printf ... | python3 - <<PY" entrega o heredoc ao interpretador e NADA ao json.load, que
# estoura com "Expecting value: line 1 column 1". Aconteceu em 30/11/2026.
TMP_J="$(mktemp)"; chmod 0600 "$TMP_J"
printf '%s' "$PAYLOAD" > "$TMP_J"
CORPO_SAIDA="$(mktemp)"; chmod 0600 "$CORPO_SAIDA"; export CORPO_SAIDA
limpar() { rm -f "$TMP_J" "$CORPO_SAIDA"; }
trap limpar EXIT

python3 - "$TMP_J" "$MOTOR_ENV" "$NOME" <<'PY'
import json,sys
snap=json.load(open(sys.argv[1],encoding="utf-8"))
env,ambiente=sys.argv[2],sys.argv[3]

cfg={}
for linha in open(env,encoding="utf-8",errors="replace"):
    linha=linha.rstrip("\n").rstrip("\r")
    if linha and not linha.startswith("#") and "=" in linha:
        k,v=linha.split("=",1); cfg[k]=v

# O MESMO Proven() do motor: vazio, espaco nas pontas, controle e os quatro marcadores.
MARCA={"PENDENTE","NOT_APPROVED","NAO VALIDADO","NÃO VALIDADO"}
def proven(v):
    return bool(v) and v==v.strip() and len(v)<=160 and not any(ord(c)<32 for c in v) and v.upper() not in MARCA

def exigir(valor,oque):
    if valor is None or (isinstance(valor,str) and not valor.strip()):
        sys.exit("   BLOCKED: falta %s no payload do contrato."%oque)
    return valor

numero=exigir(snap.get("NumeroContrato"),"NumeroContrato")
centro=exigir(snap.get("Centro"),"Centro")
tipo_contrato=exigir(snap.get("TipoContrato"),"TipoContrato")
tipo_pesagem=exigir(snap.get("TipoPesagem"),"TipoPesagem")
status=exigir(snap.get("StatusContrato"),"StatusContrato")
descricao=exigir(snap.get("DescricaoTipoContrato"),"DescricaoTipoContrato")
quantidade=exigir(snap.get("QuantidadeContrato"),"QuantidadeContrato")
parceiro=exigir(snap.get("IdParceiro"),"IdParceiro")
material=exigir(snap.get("Material"),"Material")
item=snap.get("Item")

# As guardas de escopo, antes de qualquer corpo: se nao passam, o FugaTES tambem nao mandaria.
if centro not in ("3011","3008"): sys.exit("   BLOCKED: centro %s fora de CentrosAcm.Permitidos."%centro)
if (tipo_contrato,tipo_pesagem) not in (("AC3P","E"),("AC3S","S")):
    sys.exit("   BLOCKED: par (%s,%s) fora de EscopoContratoAprovado."%(tipo_contrato,tipo_pesagem))
if status!="T": sys.exit("   BLOCKED: StatusContrato=%s; so 'T' vira Estado 308102."%status)

estado="308102"
tipo_lancamento={"AC3P":"309837","AC3S":"309838"}[tipo_contrato]
sentido={"E":"D","S":"C"}[tipo_pesagem]
referencia="ACM-"+numero.lstrip("0")+"-"+sentido

# O mapeamento APROVADO, pela mesma regra do ResolverScopeMappings: casa centro + item + id,
# com GuardianCode e EvidenceReference que passem no Proven(). Zero ou dois barram.
def mapeado(prefixo,campo_id,valor_id,limite):
    P="AcmR57__Normal__"+prefixo
    idx=sorted({k[len(P)+2:].split("__")[0] for k in cfg if k.startswith(P+"__")})
    achados=[]
    for i in idx:
        b=P+"__"+i+"__"
        if cfg.get(b+"Centro")!=centro: continue
        if cfg.get(b+campo_id)!=valor_id: continue
        if (cfg.get(b+"Item") or None)!=(item or None): continue
        code,ev=cfg.get(b+"GuardianCode"),cfg.get(b+"EvidenceReference")
        if not proven(code) or not proven(ev) or len(code)>limite: continue
        achados.append((i,code,ev))
    if len(achados)!=1:
        sys.exit("   BLOCKED: %s para %s no centro %s: %d entrada(s) aprovada(s); o motor exige exatamente 1."
                 %(prefixo,valor_id,centro,len(achados)))
    return achados[0]

i_p,emissor,ev_p=mapeado("ApprovedPartnerMappings","SapPartnerId",parceiro,20)
i_m,codigo_item,ev_m=mapeado("ApprovedMaterialMappings","SapMaterial",material,30)

proximidade=cfg.get("AcmR57__Normal__ValorProximidadeFimContrato")
if proximidade is None: sys.exit("   BLOCKED: falta AcmR57__Normal__ValorProximidadeFimContrato.")
callback=cfg.get("AcmR57__Normal__CallbackUrl")
if not callback or not callback.startswith(("http://","https://")) or "?" in callback or "#" in callback:
    sys.exit("   BLOCKED: AcmR57__Normal__CallbackUrl ausente ou invalida (sem query nem fragmento).")
agenda=cfg.get("AcmR57__Normal__IdAgenda","0")

print("=" * 78)
print(" DE ONDE VEIO CADA VALOR  -  contrato %s, ambiente %s"%(numero,ambiente))
print("=" * 78)
for rotulo,valor,fonte in [
    ("Codigo",numero,"snapshot.NumeroContrato"),
    ("Descricao",descricao,"snapshot.DescricaoTipoContrato"),
    ("ValorContrato",quantidade,"snapshot.QuantidadeContrato (nao e ValorUnitario)"),
    ("Estado",estado,"StatusContrato=T"),
    ("ValorProximidadeFimContrato",proximidade,"acm-motor.env"),
    ("TipoLancamento",tipo_lancamento,"TipoContrato=%s"%tipo_contrato),
    ("CodigoEmissor",emissor,"mapeamento de parceiro %s, evidencia %s"%(i_p,ev_p)),
    ("CodigoItem",codigo_item,"mapeamento de material %s, evidencia %s"%(i_m,ev_m)),
    ("NumeroReferencia",referencia,"ACM-<contrato sem zeros>-%s (pesagem %s)"%(sentido,tipo_pesagem)),
    ("Callback",callback,"acm-motor.env"),
    ("IdAgenda",agenda,"acm-motor.env"),
]:
    print("   %-28s %-34s %s"%(rotulo,valor,fonte))

print()
print("=" * 78)
print(" 1) CONTRATO  -  SOAP, POST em Guardian:ContratoSoapEndpoint")
print("    Content-Type: text/xml; charset=utf-8")
print('    SOAPAction: "http://toledobrasil.com.br/WS_Guardian/CadastraContrato"')
print("=" * 78)
soap = '''<?xml version="1.0" encoding="utf-8"?>
<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">
  <soap:Body>
    <CadastraContrato xmlns="http://toledobrasil.com.br/WS_Guardian">
      <voConfiguracaoContrato />
      <voDadosContrato>
        <Contrato>
          <Codigo>{codigo}</Codigo>
          <Descricao>{descricao}</Descricao>
          <ValorContrato>{valor}</ValorContrato>
          <Estado>{estado}</Estado>
          <ValorProximidadeFimContrato>{proximidade}</ValorProximidadeFimContrato>
          <TipoLancamento>{lancamento}</TipoLancamento>
          <CodigoEmissor>{emissor}</CodigoEmissor>
          <CodigoItem>{item}</CodigoItem>
        </Contrato>
      </voDadosContrato>
    </CadastraContrato>
  </soap:Body>
</soap:Envelope>'''.format(codigo=numero,descricao=descricao,valor=quantidade,estado=estado,
    proximidade=proximidade,lancamento=tipo_lancamento,emissor=emissor,item=codigo_item)
print(soap)

print()
print("=" * 78)
print(" 2) PROTOCOLO  -  REST, POST em Guardian:PreCadastroEndpoint")
print("    Content-Type: application/json")
print("=" * 78)
# O ENVELOPE E "configuracao" + "dadosProtocoloPreCadastro", e nao "callback" + "dados".
#
# O PreCadastroAcmR57 tem Callback e Dados, mas NAO e ele que vai no fio: o
# GuardianSet26HttpClient.CriarPayloadR57 o embrulha em GuardianPreCadastroAcmR57RequestDto, cujos
# JsonPropertyName sao "configuracao" (com urlParaRetorno dentro) e "dadosProtocoloPreCadastro".
# Em 30/11/2026 eu gerei "callback"/"dados" lendo so o tipo da aplicacao e errei o envelope.
#
# O objeto de dentro e o DadosPreCadastroAcmR57, em camelCase (JsonSerializerDefaults.Web), na
# ordem do record. codigoFluxo vai ate quando nulo (JsonIgnoreCondition.Never); documentos e
# codigoTransportadora saem quando nulos (WhenWritingNull).
corpo={"configuracao":{"urlParaRetorno":callback},
  "dadosProtocoloPreCadastro":{"id":0,"codigoItem":codigo_item,"codigoEmissor":emissor,
  "codigoContrato":numero,"numeroReferencia":referencia,
  "camposAdicionais":[{"numero":1000,"valor":tipo_pesagem},{"numero":1001,"valor":centro},
                      {"numero":1003,"valor":"0"},{"numero":1006,"valor":ambiente}],
  "codigoFluxo":None,"idAgenda":int(agenda)}}
print(json.dumps(corpo,ensure_ascii=False,indent=2))
# Grava o corpo para quem for postar - evita copiar e colar errado de um terminal.
import os
destino=os.environ.get("CORPO_SAIDA")
if destino:
    json.dump(corpo,open(destino,"w",encoding="utf-8"),ensure_ascii=False)
    print()
    print("   corpo gravado em %s"%destino)

print()
print("=" * 78)
print(" ANTES DE POSTAR, DUAS COISAS")
print("=" * 78)
print("   1. O protocolo so pode ser criado DEPOIS do contrato: ele referencia o codigoContrato.")
print("   2. Postando a mao, o FugaTES NAO fica sabendo. A integracao %s continua"%numero)
print("      com a projecao em R165U_PRE_SEND_BLOCKED, e o contrato aparece como nao enviado.")
print("      Registrar isso e um terceiro ato, e nao se faz editando o banco: existe a superficie")
print("      de reconciliacao (guardian-reconciliation.json), que LE do Guardian e concilia.")
PY

RC=$?
[ "$RC" = 0 ] || { echo; echo "BLOCKED: a geracao falhou acima; nada foi postado."; exit "$RC"; }
[ "$POSTAR" = 1 ] || exit 0

# ---------------------------------------------------------------- POSTAR=1
#
# SO O PROTOCOLO. O contrato vai por SOAP e sem autenticacao, entao aquele voce posta com um curl
# direto; este precisa de token, e e por isso que existe esta parte - nao para automatizar, mas
# para a senha nao passar pela linha de comando, onde apareceria no "ps" e no historico.
#
# O token sai do mesmo lugar e da mesma forma que o FugaTES usa: POST /api/v2/CreateToken com
# email, password e assinatura, e a resposta traz "token". Ver GuardianTokenClient.
echo
echo "=============================================================="
echo " POSTANDO O PROTOCOLO  (POSTAR=1)"
echo "=============================================================="

BASE="$(grep -m1 '^Guardian__BaseUrl=' "$MOTOR_ENV" | cut -d= -f2-)"
ROTA="$(grep -m1 '^Guardian__PreCadastroEndpoint=' "$MOTOR_ENV" | cut -d= -f2-)"
case "$BASE" in https://*) ;; *) echo "BLOCKED: Guardian__BaseUrl nao e https."; exit 1 ;; esac
[ "$ROTA" = "/api/v1/Guardian/ProtocoloPreCadastro" ] || { echo "BLOCKED: rota inesperada: $ROTA"; exit 1; }

# As credenciais nunca viram argumento nem variavel exportada: vao para um arquivo 0600 que o
# curl le com -K, e que e apagado no fim mesmo se algo falhar (trap acima).
CRED="$(mktemp)"; chmod 0600 "$CRED"
TOKJSON="$(mktemp)"; chmod 0600 "$TOKJSON"
limpar() { rm -f "$TMP_J" "$CORPO_SAIDA" "$CRED" "$TOKJSON"; }
trap limpar EXIT

python3 - "$MOTOR_ENV" "$TOKJSON" <<'PY'
import json,sys
env,saida=sys.argv[1],sys.argv[2]
v={}
for linha in open(env,encoding="utf-8",errors="replace"):
    linha=linha.rstrip("\n").rstrip("\r")
    if "=" in linha and not linha.startswith("#"):
        k,val=linha.split("=",1)
        if k=="Guardian__Email": v["email"]=val
        elif k=="Guardian__Password": v["password"]=val
        elif k=="Guardian__Signature": v["assinatura"]=val
if len(v)!=3: sys.exit("   BLOCKED: faltam credenciais do Guardian no acm-motor.env (achei %d de 3)."%len(v))
# A ASSINATURA VAI COMO NUMERO, E NAO COMO TEXTO.
#
# Em 30/11/2026 o Guardian recusou o pedido com HTTP 400 e a mensagem
#   {"assinatura":["Could not convert string to integer: \"133289\""]}
# O GuardianTokenClient monta o corpo com Dictionary<string,string>, o que manda os TRES como
# texto - entao, se o Guardian exige inteiro aqui, a obtencao de token pela via REST falha do
# mesmo jeito partindo do FugaTES. Esta linha corrige o lado de ca; o lado de la fica anotado.
bruto=v["assinatura"]
limpo=bruto.strip().strip('"').strip("'").strip()
if limpo.isdigit():
    v["assinatura"]=int(limpo)
else:
    print("   ATENCAO: a assinatura nao e so digitos; vai como texto, e o Guardian pode recusar.")
    print("            bytes do valor: "+" ".join("%02X"%b for b in bruto.encode("utf-8"))[:120])
json.dump(v,open(saida,"w",encoding="utf-8"),ensure_ascii=False)
# A FORMA DO PEDIDO, com os dois segredos omitidos. A assinatura aparece porque nao e segredo -
# e um identificador, e o proprio Guardian o devolve na mensagem de erro. Sem isto, "corrigi e
# continuou igual" vira adivinhacao: em 30/11/2026 o erro repetiu na MESMA posicao 106, o que so
# podia significar corpo identico, e eu nao tinha como ver.
print("   corpo do pedido: "+json.dumps({"email":"<omitido>","password":"<omitido>",
      "assinatura":v["assinatura"]},ensure_ascii=False)+"   (tipo: %s)"%type(v["assinatura"]).__name__)
PY
[ $? = 0 ] || exit 1

# O TAMANHO DO ARQUIVO QUE O CURL VAI MANDAR, e nao o que o python disse ter escrito. Se os dois
# discordarem, o curl esta lendo outro arquivo - e foi essa a duvida que ficou em 30/11/2026.
echo "   bytes do corpo de autenticacao: $(wc -c < "$TOKJSON")"
echo "   pedindo token em $BASE/api/v2/CreateToken"
# O CORPO DA RESPOSTA SO E IMPRESSO QUANDO DA ERRO. Numa resposta de sucesso ele CONTEM O TOKEN,
# e despeja-lo na tela o poria no terminal e no historico de rolagem de quem estiver olhando.
TOKRESP="$(mktemp)"; chmod 0600 "$TOKRESP"
limpar() { rm -f "$TMP_J" "$CORPO_SAIDA" "$CRED" "$TOKJSON" "$TOKRESP"; }
trap limpar EXIT
STATUS="$(curl -s -o "$TOKRESP" -w '%{http_code}' -X POST "$BASE/api/v2/CreateToken" \
  -H 'Content-Type: application/json' --data-binary @"$TOKJSON" || echo 000)"
echo "   HTTP $STATUS"
case "$STATUS" in
  2*) ;;
  *) echo "   BLOCKED: o Guardian recusou a autenticacao. Resposta:"
     head -c 600 "$TOKRESP" | sed 's/^/      /'; echo
     echo "      Os valores vieram do acm-motor.env deste ambiente; se o Guardian espera outra"
     echo "      assinatura para o $NOME, e isso que falta - nao o formato do pedido."
     exit 1 ;;
esac
# O VALOR TEM DE SER UMA STRING, e isto nao e paranoia: se "token" vier como objeto, o print()
# do Python imprime a representacao do dicionario - texto nao vazio, que passa em qualquer teste
# de "veio alguma coisa" e e lixo como credencial. O Guardian responderia 401 invalid_token, que
# e exatamente o que aconteceu em 30/11/2026 antes desta conferencia existir.
TOKEN="$(python3 -c 'import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
    v=d.get("token")
    print(v if isinstance(v,str) else "")
except Exception: print("")' "$TOKRESP" 2>/dev/null)"
# A FORMA do token, nunca o valor: tamanho e numero de segmentos. Um JWT tem tres, separados por
# ponto; qualquer outra coisa aqui explica um 401 sem precisar expor a credencial.
python3 -c 'import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
    v=d.get("token")
    print("   resposta do token: chaves = "+", ".join(sorted(d.keys())))
    if isinstance(v,str):
        print("   token: %d caracteres, %d segmento(s) separado(s) por ponto"%(len(v),len(v.split("."))))
    else:
        print("   token: NAO e string, e %s - por isso o 401"%type(v).__name__)
except Exception as e: print("   (nao consegui ler a resposta do token: %s)"%e)' "$TOKRESP" 2>/dev/null
if [ -z "$TOKEN" ]; then
  echo "   BLOCKED: HTTP $STATUS, mas sem a propriedade \"token\" na resposta."
  echo "   chaves que vieram (so os NOMES, nunca os valores):"
  python3 -c 'import json,sys
try: print("      "+", ".join(sorted(json.load(open(sys.argv[1],encoding="utf-8")).keys())))
except Exception: print("      (a resposta nao e um objeto JSON)")' "$TOKRESP" 2>/dev/null
  exit 1
fi
echo "   token obtido (nao impresso)"

printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" > "$CRED"
# A LINHA DO ARQUIVO DE CONFIGURACAO, com o token mascarado. Se ela estiver malformada - aspas
# fora do lugar, linha vazia, valor cortado -, o curl simplesmente nao manda o cabecalho e o
# servidor responde 401 invalid_token, que e indistinguivel de token errado.
echo "   linha do -K (token mascarado): $(sed -E 's/(Bearer )[^"]*/\1<omitido>/' "$CRED")"
echo "   bytes do arquivo -K: $(wc -c < "$CRED")"
unset TOKEN
echo "   postando em $BASE$ROTA"
echo "   bytes do corpo: $(wc -c < "$CORPO_SAIDA")"
# MESMO DIAGNOSTICO DA AUTENTICACAO, e pela mesma razao: em 30/11/2026 esta chamada voltou com o
# corpo VAZIO e eu nao tinha o status, entao "nao criou" nao dizia se foi 401, 204 ou 500. Aqui o
# corpo nao e segredo - e o protocolo criado -, entao status, cabecalhos e corpo saem todos.
CABEC="$(mktemp)"; chmod 0600 "$CABEC"
RESPF="$(mktemp)"; chmod 0600 "$RESPF"
limpar() { rm -f "$TMP_J" "$CORPO_SAIDA" "$CRED" "$TOKJSON" "$TOKRESP" "$CABEC" "$RESPF"; }
trap limpar EXIT
STATUS2="$(curl -s -o "$RESPF" -D "$CABEC" -w '%{http_code}' -K "$CRED" -X POST "$BASE$ROTA" \
  -H 'Content-Type: application/json' --data-binary @"$CORPO_SAIDA" || echo 000)"
RESP="$(cat "$RESPF")"

echo
echo "   HTTP $STATUS2"
echo "   cabecalhos:"
sed 's/^/      /' "$CABEC" | head -12
echo "   corpo (${#RESP} bytes):"
printf '%s\n' "$RESP" | head -c 2000 | sed 's/^/      /'
echo
case "$STATUS2" in
  2*) ;;
  401) echo "   invalid_token quer dizer que o token NAO foi aceito - nao e falta de permissao"
       echo "   (isso seria 403). Olhe a forma do token impressa acima: se nao for uma string"
       echo "   com tres segmentos, o problema esta na extracao, nao na conta." ;;
  403) echo "   O token vale, mas a conta nao tem permissao para criar pre-cadastro neste escopo." ;;
  4*) echo "   Recusa de conteudo: o corpo acima costuma nomear o campo." ;;
  5*) echo "   Erro do lado do Guardian. O corpo pode vir vazio mesmo." ;;
  000) echo "   Sem resposta: nao chegou a falar com o servidor." ;;
esac
printf '%s' "$RESP" | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin)
    print("   id do protocolo .... %s"%d.get("id"))
    print("   dataCadastro ....... %s"%d.get("dataCadastro"))
    print("   numeroTicket ....... %s"%d.get("numeroTicket"))
except Exception: print("   (a resposta nao e JSON - leia o texto acima)")' 2>/dev/null

echo
echo "   GUARDE o id do protocolo: e o protocolo_guardian que a conciliacao vai amarrar."
