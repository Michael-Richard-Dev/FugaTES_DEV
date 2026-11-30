#!/usr/bin/env bash
# LIGA O RECEPTOR DA DEVOLUTIVA DE SD de um ambiente de qualidade.
#
# So LE no modo conferir. No aplicar, escreve UMA chave no callback.env, guarda copia datada antes
# e reinicia o receptor. Nenhuma senha e lida, escrita ou impressa em modo nenhum.
#
# POR QUE ESTE SCRIPT EXISTE. A rota /api/guardian/set26/callback/venda nao e publicada por
# configuracao de rota: o Program.cs so a mapeia se o repositorio da devolutiva existir no
# container, e o DevolutivaSdComposition so o registra quando SdInbound__DevolutivaEnabled=true.
# Sem a chave a rota NAO EXISTE, e o Guardian recebe 404 - nao 503. O proprio Program.cs explica a
# escolha: condicionar a PRESENCA DO SERVICO evita o caso em que a rota existe e responde 503 por
# nao ter onde gravar. O efeito colateral e que a falta da chave se disfarca de rota ausente.
#
# E A CHAVE NAO TEM DE ONDE SER HERDADA. O callback.env de um ambiente novo nasce das chaves do
# DEV110 com os valores efetivos dele - e no DEV a devolutiva de SD NAO roda no receptor: ela tem
# unidade propria, na porta 18086, com /etc/fugates/sd-devolutiva.env (ver
# deploy/sd-dev/instalar-devolutiva-sd.sh). Entao a chave nao existe no DEV, nenhum instalador a
# escreve, e no QAS120/QAS130 alguem a pos a mao sem que isso ficasse registrado em lugar nenhum.
# E o mesmo defeito do ingresso privado do SAP, pela mesma causa, e a quinta vez que ele aparece:
# chave de adocao, referencia do retorno Toledo, bloco de ingresso privado, rota longa do SAP, e
# agora esta.
#
# O QUE O PORTAO EXIGE
#   SdInbound__DevolutivaEnabled ... true. Valor ambiguo e ERRO, nao "desligado por via das
#                                   duvidas": um "sim" ou "1" aqui derruba a partida do receptor
#                                   com excecao, em vez de passar por desligado.
#   vinculo dedicado ao 5433 ....... ConnectionStrings__SdDevolutiva, ou o ConnectionStrings__
#                                   Toledo como reserva - o codigo cai nele quando o primeiro
#                                   esta ausente.
#
# O VINCULO USA O PAPEL DE ACM, NAO O DE SD. Parece errado e nao e: ValidateDedicatedBinding exige
# Username == PapelAcm do ambiente. O papel ...sd_app e do MOTOR de SD, que roda noutra unidade com
# o motor.env. Escrever o papel de SD aqui faria o receptor recusar a partida inteira com
# TOLEDO_DEDICATED_5433_BINDING_REQUIRED - e nao so a devolutiva: o mesmo vinculo serve o callback
# do ACM. Ver ToledoCallbackComposition.ValidateDedicatedBinding.
#
# AS SETE CONDICOES DO VINCULO, conferidas uma a uma porque a excecao e UMA para todas elas:
#   host 127.0.0.1 ou localhost ... fora disso o vinculo nao e local
#   porta 5433 .................... o cluster do FugaTES; 5432 e outro
#   Search Path = fugates ......... sem ele o CriarAcm recusa
#   par (banco, papel) aprovado ... conferido JUNTO: papel no PostgreSQL e do CLUSTER, nao do
#                                   banco, entao "banco certo" e "papel certo" em separado
#                                   deixariam passar o banco de um ambiente com o papel de outro
#   Username = papel de ACM ....... ver acima
#   Enlist = false ................ o padrao do Npgsql e TRUE, entao a ausencia reprova
#   Passfile explicito ............ caminho absoluto, sem "\" nem ";", e Password AUSENTE
#
# E AINDA UMA CONDICAO QUE NAO ESTA NO CODIGO: o papel de ACM precisa de escrita nas duas tabelas
# da devolutiva. Isso virou conferencia de primeira linha depois do alinhamento de privilegios de
# 27/11/2026, que revogou 43 concessoes cruzadas neste banco. Uma revogacao a mais aqui nao da erro
# de partida: da erro na primeira pesagem que o Guardian mandar, horas depois, com o Guardian
# marcando falha e reenviando.
#
# Uso:  sudo ./ligar-devolutiva-sd-qas.sh {conferir|aplicar} AMB=QAS110

set -uo pipefail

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
CHAVE=SdInbound__DevolutivaEnabled
ROTA_CANONICA=/api/guardian/set26/callback/venda

# As duas tabelas que o receptor da devolutiva escreve. Ver DevolutivasSdPostgreSql.
TABELAS=(devolutiva_sd_pesagem protocolo_sd_ordem_venda)

[ -f "$ARQ" ] || { echo "Nao existe $ARQ. Rode antes o instalar-servicos-qas.sh preparar." >&2; exit 1; }

valor() { v="$(grep -m1 "^$1=" "$ARQ" 2>/dev/null | cut -d= -f2- || true)"; printf '%s' "${v//\"/}"; }

# A MESMA CHAVE PODE ESTAR EM DOIS LUGARES, e isto nao e detalhe: o .NET le configuracao do
# arquivo de ambiente E da linha de comando, e a linha de comando GANHA. No DEV varias chaves vao
# por argumento (os drop-ins do receptor fazem isso), entao um conferir que olhasse so o
# callback.env diria "ausente" sobre um ambiente onde a devolutiva esta ligada - e o aplicar
# escreveria uma linha redundante que fica mentindo no arquivo se alguem mudar o argumento depois.
#
# Na linha de comando a chave vai com DOIS PONTOS (SdInbound:DevolutivaEnabled), e no arquivo com
# DOIS SUBLINHADOS (SdInbound__DevolutivaEnabled): e a mesma chave nas duas notacoes do .NET.
CHAVE_ARG="${CHAVE//__/:}"
valor_na_unidade() {
  local linha
  linha="$(systemctl show "$UNIDADE" -p ExecStart --value 2>/dev/null || true)"
  printf '%s' "$linha" | tr ' ' '\n' \
    | grep -iE -- "^--?$CHAVE_ARG=" | head -1 | cut -d= -f2- || true
}

# Um campo de dentro da cadeia de conexao. Npgsql aceita "Search Path" com espaco, entao o
# casamento e por chave inteira ate o "=", sem supor que nao ha espacos.
cs_campo() {
  printf '%s' "$1" | tr ';' '\n' \
    | grep -iE "^[[:space:]]*$2[[:space:]]*=" | head -1 | cut -d= -f2- \
    | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' || true
}

pg() {
  sudo -u postgres psql -h /var/run/postgresql -p 5433 -d "$BANCO" -X -At -F'|' -w \
    -v ON_ERROR_STOP=1 -c "$1" 2>/dev/null || true
}

# A cadeia que o receptor vai usar: a propria da devolutiva quando existe, o Toledo quando nao.
# Imprime QUAL das duas, porque "esta certo no Toledo" e "esta certo no SdDevolutiva" levam a
# correcoes diferentes se algo precisar mudar depois.
qual_cadeia() {
  if [ -n "$(valor ConnectionStrings__SdDevolutiva)" ]; then echo ConnectionStrings__SdDevolutiva
  else echo ConnectionStrings__Toledo; fi
}

diagnostico() {
  local falta=0
  local chave_cs; chave_cs="$(qual_cadeia)"
  local cs; cs="$(valor "$chave_cs")"

  echo "arquivo ..... $ARQ"
  echo "ambiente .... $NOME   receptor $UNIDADE na porta $PORTA_RECEPTOR"
  echo "banco ....... $BANCO   papel de ACM esperado: $PAPEL_ACM"
  echo

  echo "1) A CHAVE QUE PUBLICA A ROTA, NOS DOIS LUGARES ONDE ELA VALE"
  local no_arquivo na_unidade efetivo onde
  no_arquivo="$(valor "$CHAVE")"
  na_unidade="$(valor_na_unidade)"
  printf '   %-30s %s\n' "no callback.env" "${no_arquivo:-(ausente)}"
  printf '   %-30s %s\n' "na linha da unidade" "${na_unidade:-(ausente)}"
  # A linha de comando ganha do arquivo, entao o efetivo e ela quando existe.
  if [ -n "$na_unidade" ]; then efetivo="$na_unidade"; onde="linha da unidade"
  else efetivo="$no_arquivo"; onde="callback.env"; fi
  case "${efetivo,,}" in
    true)  printf '   %-30s %s\n' "EFETIVO" "true, pela $onde  ok" ;;
    "")    printf '   %-30s %s\n' "EFETIVO" "ausente nos dois - a rota nao e publicada, 404 no Guardian"; falta=1 ;;
    false) printf '   %-30s %s\n' "EFETIVO" "false, pela $onde - a rota nao e publicada, 404 no Guardian"; falta=1 ;;
    *)     printf '   %-30s %s\n' "EFETIVO" "\"$efetivo\" na $onde - AMBIGUO, derruba a partida do receptor"; falta=1 ;;
  esac
  # Divergencia entre os dois nao reprova, mas e o tipo de coisa que faz o proximo diagnostico
  # mentir: o arquivo diz uma coisa e o processo faz outra.
  if [ -n "$na_unidade" ] && [ -n "$no_arquivo" ] && [ "${na_unidade,,}" != "${no_arquivo,,}" ]; then
    echo "   ATENCAO: os dois estao preenchidos e DIFERENTES. Vale a linha da unidade; o arquivo"
    echo "   fica dizendo o contrario para quem o ler depois."
  fi

  echo
  echo "2) O VINCULO DEDICADO ($chave_cs)"
  if [ -z "$cs" ]; then
    echo "   NAO HA CADEIA: nem SdDevolutiva nem Toledo. O receptor nao sobe."
    falta=1
  else
    local host porta banco papel caminho senha enlist
    host="$(cs_campo "$cs" Host)"
    porta="$(cs_campo "$cs" Port)"
    banco="$(cs_campo "$cs" Database)"
    papel="$(cs_campo "$cs" Username)"
    caminho="$(cs_campo "$cs" 'Search Path')"
    senha="$(cs_campo "$cs" Password)"
    enlist="$(cs_campo "$cs" Enlist)"
    local passfile; passfile="$(cs_campo "$cs" Passfile)"

    conferir_campo() { # rotulo|valor|esperado|observacao
      local ok=nao
      [ "$2" = "$3" ] && ok=sim
      if [ "$ok" = sim ]; then printf '   %-18s %-34s ok\n' "$1" "${2:-(vazio)}"
      else printf '   %-18s %-34s ESPERADO: %s\n' "$1" "${2:-(ausente)}" "$3"; falta=1; fi
    }
    # Host aceita duas formas, entao fica fora do conferir_campo.
    case "$host" in
      127.0.0.1|localhost) printf '   %-18s %-34s ok\n' host "$host" ;;
      *) printf '   %-18s %-34s ESPERADO: 127.0.0.1 ou localhost\n' host "${host:-(ausente)}"; falta=1 ;;
    esac
    conferir_campo porta "$porta" 5433
    conferir_campo banco "$banco" "$BANCO"
    conferir_campo papel "$papel" "$PAPEL_ACM"
    conferir_campo 'search path' "$caminho" fugates
    # Enlist: o padrao do Npgsql e true, entao AUSENTE reprova. Dizer isso na linha, porque
    # "ausente" parece inofensivo e aqui nao e.
    case "${enlist,,}" in
      false) printf '   %-18s %-34s ok\n' enlist false ;;
      "")    printf '   %-18s %-34s ESPERADO: false (ausente vale TRUE no Npgsql)\n' enlist '(ausente)'; falta=1 ;;
      *)     printf '   %-18s %-34s ESPERADO: false\n' enlist "$enlist"; falta=1 ;;
    esac
    # Passfile: so a FORMA e conferida. O conteudo nao e aberto por este script.
    if [ -n "$senha" ]; then
      printf '   %-18s %-34s Password na cadeia reprova o vinculo\n' passfile '(com Password)'; falta=1
    elif [ -z "$passfile" ]; then
      printf '   %-18s %-34s ESPERADO: caminho absoluto\n' passfile '(ausente)'; falta=1
    else
      case "$passfile" in
        //*) printf '   %-18s %-34s comeca com // e e recusado\n' passfile "$passfile"; falta=1 ;;
        /*)  if printf '%s' "$passfile" | grep -q '[\\;]'; then
               printf '   %-18s %-34s tem \\ ou ; e e recusado\n' passfile "$passfile"; falta=1
             elif [ -f "$passfile" ]; then
               printf '   %-18s %-34s ok (existe, modo %s)\n' passfile "$passfile" "$(stat -c %a "$passfile" 2>/dev/null || echo '?')"
             else
               printf '   %-18s %-34s o arquivo NAO existe\n' passfile "$passfile"; falta=1
             fi ;;
        *)   printf '   %-18s %-34s ESPERADO: caminho absoluto\n' passfile "$passfile"; falta=1 ;;
      esac
    fi
  fi

  echo
  echo "3) O PAPEL DE ACM ESCREVE NAS TABELAS DA DEVOLUTIVA?"
  echo "   (conferencia nova: o alinhamento de privilegios de 27/11/2026 revogou 43 concessoes"
  echo "   cruzadas neste banco, e uma a mais aqui nao apareceria na partida)"
  for t in "${TABELAS[@]}"; do
    local privs
    privs="$(pg "select string_agg(distinct privilege_type,',' order by privilege_type)
                 from information_schema.table_privileges
                 where table_schema='fugates' and table_name='$t' and grantee='$PAPEL_ACM';")"
    case "$privs" in
      *INSERT*SELECT*|*SELECT*INSERT*) printf '   %-28s %s  ok\n' "$t" "$privs" ;;
      "") printf '   %-28s %s\n' "$t" "SEM CONCESSAO NENHUMA"; falta=1 ;;
      *)  printf '   %-28s %s  falta INSERT ou SELECT\n' "$t" "$privs"; falta=1 ;;
    esac
  done

  return $falta
}

# O teste que distingue "rota publicada" de "rota inexistente", sem depender do Guardian.
#
# A rota responde a GET e HEAD de proposito, com RECEIVER_READY, para quem precisa so confirmar
# que ela existe sem gravar nada. Entao aqui 200 e a prova direta, e nao um 403 a interpretar como
# no ingresso do SAP: este endpoint nao tem lista de IP propria.
sondar() {
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' \
    "http://127.0.0.1:$PORTA_RECEPTOR$ROTA_CANONICA" || echo 000)"
  case "$code" in
    200) echo "   200 - a rota existe e o receptor esta montado" ;;
    404) echo "   404 - a rota AINDA nao existe (a chave nao esta ligada, ou o receptor nao releu)" ;;
    000) echo "   sem resposta - o receptor esta no ar?" ;;
    *)   echo "   $code - a rota existe, mas respondeu diferente do esperado para um GET" ;;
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
    echo "PAREI: resolva o que esta marcado acima antes."
    echo
    echo "Ligar a chave com o vinculo reprovado nao deixa a devolutiva meio pronta: o MESMO vinculo"
    echo "serve o callback do ACM, e o receptor inteiro passa a recusar a partida. Trocaria uma rota"
    echo "ausente por um receptor fora do ar."
    echo
    echo "Falta de concessao nas tabelas e diferente: o receptor sobe, a rota existe, e a primeira"
    echo "pesagem do Guardian falha. Resolva com o alinhar-privilegios-qas110.sh."
    exit 1
  fi

  # Se a linha da unidade ja diz true, escrever no arquivo nao muda nada em execucao - a linha de
  # comando ganha - e deixa duas fontes para a mesma chave. Entao nao escreve.
  if [ "$(valor_na_unidade | tr 'A-Z' 'a-z')" = true ]; then
    echo
    echo "== a chave ja esta true na linha da unidade; nao escrevo no callback.env para nao criar"
    echo "   duas fontes para a mesma chave (a linha de comando ganha do arquivo)"
  elif [ "$(valor "$CHAVE" | tr 'A-Z' 'a-z')" = true ]; then
    echo
    echo "== a chave ja esta true no callback.env; nada a escrever"
  else
    COPIA="$ARQ.bak-$(date -u +%Y%m%dT%H%M%SZ)"
    cp -a "$ARQ" "$COPIA"
    echo
    echo "== copia de seguranca: $COPIA"
    if grep -qE "^$CHAVE=" "$ARQ"; then
      sed -i "s|^$CHAVE=.*|$CHAVE=true|" "$ARQ"
    else
      printf '%s=true\n' "$CHAVE" >> "$ARQ"
    fi
    echo "== $CHAVE=true escrita"
  fi

  echo "== reiniciando $UNIDADE"
  systemctl restart "$UNIDADE"
  sleep 3
  echo "   estado: $(systemctl is-active "$UNIDADE")"
  echo
  echo "a rota responde agora?"
  sondar
  echo
  echo "Se continuar 404, o journal do receptor diz o que faltou:"
  echo "   sudo journalctl -u $UNIDADE -n 40 --no-pager"
  echo
  echo "A rota que o Guardian chama neste ambiente e a de fora, traduzida pelo nginx:"
  echo "   http://192.168.17.40$ROTA_RETORNO_SD"
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar} AMB=$NOME" >&2; exit 1 ;;

esac
