#!/usr/bin/env bash
# Acrescenta ao nginx as rotas de UM ambiente de qualidade: /venda-<suf>, /recebimento-<suf> e
# /contratos-sap-<suf>.
#
# POR QUE ROTAS COM SUFIXO, E NAO UM SERVER PROPRIO. As rotas do receptor sao CONSTANTES no
# codigo (DevolutivaSdEndpoint.Route e GuardianCallbackEndpoint.Route). O receptor de cada QAS
# serve os mesmos caminhos, na porta dele. Entao quem traduz /venda-qas120 para
# /api/guardian/set26/callback/venda e o nginx - o proxy_pass leva o caminho canonico no fim.
# Mexer na constante criaria duas verdades no codigo, uma por ambiente, e seria a origem do
# proximo cruzamento.
#
# O QUE E DERIVADO, E POR QUE. A lista de origens permitidas NAO e digitada aqui: ela e copiada,
# linha por linha, do bloco /venda que esta no ar hoje. O Guardian e o MESMO nos ambientes,
# entao a lista tem de ser a mesma - e redigitar uma lista de IPs e como se escreve um buraco.
#
# COMO ELE SE PROVA. Retrata a resposta de todas as rotas do DEV antes e depois. Se qualquer uma
# mudar, ou se o nginx -t recusar, o arquivo volta de onde veio e o nginx recarrega. O DEV esta em
# producao: a unica mudanca aceitavel e nenhuma.
#
# Uso:  sudo ./instalar-rotas-qas.sh {conferir|aplicar|reverter}
#       sudo ./instalar-rotas-qas.sh conferir AMB=QAS130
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

DIR="${DIR:-/etc/nginx/sites-enabled}"
GUARDA="${GUARDA:-/var/backups/fugates/nginx}"
PORTA_QAS="${PORTA_QAS:-$PORTA_RECEPTOR}"
NGINX="${NGINX:-nginx}"

CANONICA_VENDA=/api/guardian/set26/callback/venda
CANONICA_RECEB=/api/guardian/set26/callback/recebimento
# A rota de ENTRADA do SAP: e por ela que o SAP manda contrato para o FugaTES. Nao e do Guardian,
# mas o desenho e o mesmo - constante no codigo, sufixo traduzido pelo nginx.
CANONICA_SAP=/api/v1/integracoes/sap/contratos

# UMA LISTA SO, "rota do QAS : caminho canonico do DEV".
#
# Antes eram tres lugares repetindo o mesmo par - a declaracao, a conferencia da copia e a
# montagem. Acrescentar a rota do SAP exigiria lembrar dos tres; esquecer um deixaria a rota
# existir sem ser conferida, ou ser conferida sem existir.
# UMA LISTA SO, "rota do ambiente : caminho canonico do DEV".
#
# Antes eram tres lugares repetindo o mesmo par - a declaracao, a conferencia da copia e a
# montagem. Acrescentar a rota do SAP exigiria lembrar dos tres; esquecer um deixaria a rota
# existir sem ser conferida, ou ser conferida sem existir.
#
# A ORDEM E A ORIGINAL DE PROPOSITO. A correspondencia e EXATA, entao ordem nao muda
# comportamento no nginx - mas muda o DIFF do conferir, e a regra combinada com o operador e que
# qualquer linha diferente no QAS120 significa parar. Uma diferenca cosmetica gastaria aquela
# parada a toa.
PARES=(
  "/venda-$SUF_ROTA:$CANONICA_VENDA"
  "/recebimento-$SUF_ROTA:$CANONICA_RECEB"
  "/contratos-sap-$SUF_ROTA:$CANONICA_SAP"
)

# A ROTA HERDADA E SO DO QAS120, e existe por causa de contratos JA CRIADOS.
#
# Ate 07/11/2026 a constante AcmR104Bindings.InternalHmlUrlQas dizia
# ".../set26/callback/recebimento-qas" - sem numero, caminho que o nginx nunca expos. Os
# contratos criados naquele intervalo (o 0000000003 entre eles) foram gravados NO GUARDIAN com
# essa url dentro, e isso nao se corrige daqui: o Guardian guarda a url do pre-cadastro e a chama
# depois. Sem esta rota, a pesagem deles bate em 404 para sempre.
#
# O QAS130 NAO TEM ESSE PASSADO: nenhum contrato dele nasceu com aquela url, entao cria-la la
# seria expor um caminho que ninguem chama. Rota que existe sem ser chamada e superficie a toa, e
# daqui a um ano ninguem sabe por que ela esta ali.
#
# Ela pode sair do QAS120 quando nenhum daqueles contratos tiver pesagem pendente.
if [ "$NOME" = QAS120 ]; then
  PARES+=("/api/guardian/set26/callback/recebimento-qas:$CANONICA_RECEB")
fi

# A ROTA QUE O GUARDIAN REALMENTE CHAMA, e ela nasce de como ELE monta a chamada.
#
# O cadastro da integracao tem dois campos: "URL" e "WebMetodo / API". O Guardian CONCATENA os
# dois. No DEV110 isso casa por acaso feliz - base ".../set26/callback/" + metodo "recebimento"
# da o caminho canonico, que existe. No QAS o metodo leva o sufixo do ambiente, e a concatenacao
# da ".../set26/callback/recebimento-<suf>", que nao existia: as rotas do QAS foram postas na
# RAIZ (/recebimento-<suf>).
#
# Quem estava fora do padrao era o nosso nginx, nao o cadastro do operador. Em 07/11/2026 a
# pesagem do ticket 0030406 levou 404 por isso, e o diagnostico so fechou quando ele mostrou a
# tela: a concatenacao nao aparece em lugar nenhum dos nossos logs.
#
# As duas formas passam a existir. A da raiz continua valendo para quem a use.
PARES+=(
  "/api/guardian/set26/callback/recebimento-$SUF_ROTA:$CANONICA_RECEB"
  "/api/guardian/set26/callback/venda-$SUF_ROTA:$CANONICA_VENDA"
)

# A FORMA LONGA DA ROTA DO SAP, e ela nasce de um motivo DIFERENTE das duas acima.
#
# As duas do Guardian existem porque o Guardian CONCATENA "URL" + "WebMetodo". O SAP nao
# concatena: ele posta no endereco que esta cadastrado nele, inteiro. E o endereco cadastrado leva
# o sufixo do ambiente, porque e assim que o operador distingue um ambiente do outro no SAP.
#
# O QUE CUSTOU DESCOBRIR ISTO. Em 12/11/2026 o primeiro contrato do QAS130 (0000000001) voltou no
# SAP com "Falha no envio. HTTP 404 - Not Found", e o banco do QAS130 estava VAZIO - nenhuma
# integracao, nunca. A URL cadastrada no client 130 e
# http://192.168.17.40/api/v1/integracoes/sap/contratos-qas130, e essa rota nao existia: o nginx
# nao casava location nenhum e caia no "location /".
#
# O QAS120 tinha a equivalente dele porque alguem a criou A MAO, fora deste instalador - e foi por
# isso que o problema so apareceu no terceiro ambiente. E a mesma familia das outras lacunas deste
# dia: o que foi feito a mao no QAS120 nao se replica, porque o instalador nao sabe que existe.
#
# POR QUE 404 E NAO 403: quando o nginx casa o location e o IP nao esta na lista, a resposta e
# 403. O 404 prova que nenhum bloco casou - e e esse o discriminador entre "rota faltando" e
# "endereco de origem nao liberado".
PARES+=(
  "$CANONICA_SAP-$SUF_ROTA:$CANONICA_SAP"
)

# As rotas do DEV, que NAO podem mudar de resposta.
ROTAS_DEV=(
  /api/guardian/set26/callback/
  "$CANONICA_RECEB"
  "$CANONICA_VENDA"
  "$CANONICA_SAP"
  /api/guardian/masterdata/transportadoras/callback
)
ROTAS_QAS=()
for par in "${PARES[@]}"; do ROTAS_QAS+=("${par%%:*}"); done

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

# O unico arquivo de configuracao corrente em sites-enabled.
#
# Se houver mais de um, PARA. Em 06/11/2026 o nginx estava lendo tres copias do mesmo arquivo e
# qualquer edicao era um tiro no escuro; o limpar-nginx.sh resolveu isso. Se voltou a ter mais de
# um, resolver aquilo vem antes de acrescentar rota.
alvo() {
  local n achados
  achados="$(find "$DIR" -maxdepth 1 \( -type f -o -type l \) 2>/dev/null | sort)"
  n="$(printf '%s\n' "$achados" | grep -c . || true)"
  if [ "$n" != 1 ]; then
    echo "Esperava UM arquivo em $DIR, achei $n:" >&2
    printf '%s\n' "$achados" | sed 's/^/   /' >&2
    echo "Rode o limpar-nginx.sh antes." >&2
    return 1
  fi
  printf '%s' "$achados"
}

retratar() {
  local r
  for r in "${ROTAS_DEV[@]}" "${ROTAS_QAS[@]}"; do
    printf '%-52s %s\n' "$r" "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1$r" || echo ERRO)"
  done
}

# O bloco "location = <rota> { ... }" que esta no ar, pelo fechamento de chaves.
#
# Contar chaves, e nao casar ate o primeiro "}": o bloco tem "if" e "add_header" dentro, e parar
# no primeiro fechamento entregaria meio bloco - que e pior do que nenhum, porque PARECE certo.
bloco_de() {
  awk -v rota="$1" '
    index($0, "location") && index($0, rota) && index($0, "{") && !achou {
      achou=1; prof=0
    }
    achou {
      print
      n=gsub(/\{/,"{"); m=gsub(/\}/,"}")
      prof += n - m
      if (prof <= 0) exit
    }
  ' "$2"
}

# As linhas allow/deny/satisfy/auth do bloco do DEV, que valem igual para o QAS.
origens_de() {
  bloco_de "$1" "$2" | grep -E '^[[:space:]]*(allow|deny|satisfy)[[:space:]]' || true
}

# O bloco do QAS e o bloco do DEV COPIADO, com tres trocas pontuais - e nada mais.
#
# A PRIMEIRA VERSAO MONTAVA UM BLOCO NOVO a partir das linhas allow/deny que ela extraia. O
# conferir na VM, em 06/11/2026, mostrou o que isso perdia no bloco real:
#
#   1. O "limit_except GET POST" INTERNO sumia, e as linhas dele vinham achatadas para o topo.
#      No DEV, 192.168.254.101/32 pode GET e POST mas NAO outros metodos; no meu bloco nao havia
#      restricao de metodo nenhuma. A lista de origens parecia a mesma - e era, para GET e POST -
#      entao a perda nao apareceria em nenhuma conferencia de acesso.
#
#   2. 'proxy_set_header Authorization "";' sumia. O DEV LIMPA o Authorization antes de entregar
#      ao aplicativo, de proposito. O meu repassava.
#
#   3. O DEV usa 'X-Forwarded-For $remote_addr' - o peer real, sem concatenar nada. Eu escrevi
#      '$proxy_add_x_forwarded_for', que APENSA o cabecalho que o cliente mandou. E justamente o
#      vetor de falsificacao que a forma do DEV evita.
#
# Nenhuma das tres daria erro. As tres sao afrouxamento silencioso de um controle que ja estava
# certo. Copiar o bloco inteiro e mais simples e nao tem como esquecer o que eu nao sabia que
# estava la.
montar_rota() {   # $1 rota do QAS, $2 caminho canonico, $3 arquivo
  printf '\n'
  printf '    # '"$NOME"' - acrescentado em %s pelo instalar-rotas-qas.sh\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '    # Este bloco e o de %s COPIADO. Mudam tres coisas:\n' "$2"
  printf '    #   o location (sufixo -'"$SUF_ROTA"'), o proxy_pass (porta %s + caminho canonico, porque a\n' "$PORTA_QAS"
  printf '    #   rota e constante no codigo) e o arquivo de log. O controle de acesso, o\n'
  printf '    #   limit_except e o tratamento de cabecalhos sao os mesmos do DEV, de proposito.\n'
  bloco_de "$2" "$3" \
    | sed -E "1s#location[[:space:]]*=[[:space:]]*[^ {]+#location = $1#" \
    | sed -E "s#proxy_pass[[:space:]]+http://127\.0\.0\.1:[0-9]+[^;]*;#proxy_pass http://127.0.0.1:$PORTA_QAS$2;#" \
    | sed -E "s#(access_log[[:space:]]+[^ ]+)\.log#\1-$SUF_ROTA.log#"
}

# O bloco gerado perdeu alguma diretiva do original?
#
# Conferir o EFEITO, e nao confiar no sed: contar cada diretiva nos dois e exigir igualdade. Se
# um sed falhar calado - como tres falharam hoje - a contagem acusa.
conferir_copia() {   # $1 rota do QAS, $2 caminho canonico, $3 arquivo
  local d orig novo faltou=0
  for d in allow deny limit_except proxy_set_header access_log proxy_http_version client_max_body_size; do
    orig="$(bloco_de "$2" "$3" | grep -cE "^[[:space:]]*$d[[:space:]]" || true)"
    novo="$(montar_rota "$1" "$2" "$3" | grep -cE "^[[:space:]]*$d[[:space:]]" || true)"
    if [ "$orig" != "$novo" ]; then
      printf '   %s: o DEV tem %s, o bloco do QAS ficou com %s\n' "$d" "$orig" "$novo"; faltou=1
    fi
  done
  # O location e o proxy_pass TEM de ter mudado - se nao mudaram, o sed nao casou e o bloco do
  # QAS seria um clone do DEV, servindo a rota do DEV numa porta que nao e a dele.
  montar_rota "$1" "$2" "$3" | grep -qE "location[[:space:]]*=[[:space:]]*$1[[:space:]]*\{" || {
    printf '   o location NAO virou %s: o sed nao casou\n' "$1"; faltou=1; }
  montar_rota "$1" "$2" "$3" | grep -qE "proxy_pass[[:space:]]+http://127\.0\.0\.1:$PORTA_QAS$2;" || {
    printf '   o proxy_pass NAO aponta para %s%s\n' "$PORTA_QAS" "$2"; faltou=1; }
  return $faltou
}

case "${1:-}" in

conferir)
  A="$(alvo)" || { CONCLUIDO=1; exit 1; }
  echo "arquivo de configuracao .... $A"
  echo
  echo "o bloco /venda que esta no ar hoje, que sera COPIADO inteiro:"
  bloco_de "$CANONICA_VENDA" "$A" | sed 's/^/   /'
  echo
  # Esta lista NAO e mais o que se copia - o bloco inteiro e. Ela serve a uma pergunta so:
  # existe controle de acesso ali? Chamar isso de "origens que serao reaproveitadas", como
  # dizia ate 06/11/2026, descrevia a versao ANTERIOR do script, que achatava estas linhas num
  # bloco novo e perdia o limit_except. Rotulo que descreve o que o programa fazia ANTES e pior
  # do que rotulo nenhum: ele e lido como se fosse verdade.
  echo "ele tem controle de acesso proprio?"
  o="$(origens_de "$CANONICA_VENDA" "$A")"
  if [ -z "$o" ]; then
    echo "   NAO: nenhum allow/deny no bloco - as rotas do QAS nasceriam abertas."
    echo "   NAO aplique: confira se o controle de origem esta em outro lugar (nftables, server)."
  else
    echo "   sim, $(printf '%s\n' "$o" | grep -c .) linha(s) de allow/deny/satisfy - e elas vao"
    echo "   junto na copia, com o limit_except e o tratamento de cabecalhos."
  fi
  echo
  echo "as rotas, agora (as -$SUF_ROTA devem dar 404: ainda nao existem):"
  retratar | sed 's/^/   /'
  echo
  echo "como as rotas do QAS ficariam:"
  montar_rota /venda-$SUF_ROTA "$CANONICA_VENDA" "$A" | sed "s/^/   /"
  echo
  echo "o bloco do QAS perdeu alguma diretiva do original?"
  if conferir_copia /venda-$SUF_ROTA "$CANONICA_VENDA" "$A"; then
    echo "   nenhuma: contagem igual em allow, deny, limit_except, proxy_set_header e access_log"
  fi
  CONCLUIDO=1
  ;;

aplicar)
  A="$(alvo)" || { CONCLUIDO=1; exit 1; }

  # ACRESCENTA SO O QUE FALTA, em vez de recusar porque alguma ja existe.
  #
  # Ate 07/11/2026 qualquer rota ja presente abortava o aplicar, e a saida mandava "reverter e
  # aplicar de novo". Isso era PERIGOSO e quase custou caro: o reverter devolve o arquivo ao
  # backup de 06/11, ou seja, leva embora tudo o que entrou depois - inclusive as liberacoes de
  # IP do SAP (10.200.2.19) feitas pelo liberar-ip-qas.sh naquela noite. O operador interrompeu a
  # tempo. Acrescentar uma quinta rota nao pode exigir desfazer as quatro.
  FALTANDO=()
  for par in "${PARES[@]}"; do
    r="${par%%:*}"
    if grep -qE "location[[:space:]]*=[[:space:]]*${r}[[:space:]]*\{" "$A"; then
      echo "== ja existe, nao sera tocada: $r"
    else
      FALTANDO+=("$par")
    fi
  done
  if [ "${#FALTANDO[@]}" = 0 ]; then
    echo "Todas as ${#PARES[@]} rotas do QAS ja estao no ar. Nada a fazer."
    CONCLUIDO=1; exit 0
  fi
  echo "== ${#FALTANDO[@]} rota(s) a acrescentar"

  ORIGENS="$(origens_de "$CANONICA_VENDA" "$A")"
  [ -n "$ORIGENS" ] || {
    echo "O bloco $CANONICA_VENDA nao tem allow/deny: as rotas do QAS nasceriam ABERTAS."
    echo "Isto exige decisao sua, nao um padrao meu. Nada foi alterado."
    CONCLUIDO=1; exit 1; }
  echo "== $(printf '%s
' "$ORIGENS" | grep -c .) linha(s) de controle de acesso no bloco /venda"

  # A COPIA PRESERVOU TUDO? Se um sed falhar calado, o bloco do QAS sai com menos controle do que
  # o do DEV - e um allow a menos nao da erro, so deixa entrar menos; um limit_except a menos
  # deixa entrar MAIS. Conferir antes de escrever no arquivo que esta em producao.
  for par in "${FALTANDO[@]}"; do
    if ! conferir_copia "${par%%:*}" "${par##*:}" "$A"; then
      echo "A copia do bloco ${par##*:} perdeu diretiva. Nada foi alterado."
      CONCLUIDO=1; exit 1
    fi
  done
  echo "== os ${#FALTANDO[@]} bloco(s) a acrescentar tem as mesmas diretivas de controle que os do DEV"

  # O fim do bloco /venda do DEV: e depois dele que as rotas novas entram. Ficar ao lado da rota
  # irma e proposital - quem for ler isto em janeiro acha as quatro juntas.
  # A LINHA FINAL VEM DO ARQUIVO, NAO DE ARITMETICA SOBRE CONTAGEM.
  #
  # A primeira versao fazia FIM = INICIO + (linhas do bloco) - 1, contando as linhas com
  # "grep -c ." - que conta so as NAO VAZIAS. O bloco /venda real tem linhas em branco dentro,
  # entao o FIM saia curto e as rotas do QAS eram inseridas DENTRO do location do DEV. O nginx
  # recusou com "location /venda-<suf> cannot be inside the exact location .../venda", e o desfazer
  # devolveu o arquivo - funcionou, mas e uma falha que nao deveria ter chegado na VM.
  #
  # O ENSAIO NAO TINHA COMO PEGAR: o meu "nginx -t" falso respondia sucesso para qualquer
  # conteudo. Ele provou os caminhos de desfazer e nao provou nada sobre a configuracao gerada -
  # e eu li "nginx -t aceitou" na saida do ensaio como se significasse alguma coisa.
  #
  # Contar chaves ate fechar e dizer em QUE linha fechou nao tem como divergir do arquivo.
  INICIO="$(awk -v rota="$CANONICA_VENDA" 'index($0,"location") && index($0,rota) && index($0,"{"){print NR; exit}' "$A")"
  [ -n "$INICIO" ] || { echo "Nao achei o bloco $CANONICA_VENDA em $A."; CONCLUIDO=1; exit 1; }
  FIM="$(awk -v rota="$CANONICA_VENDA" '
    index($0,"location") && index($0,rota) && index($0,"{") && !achou { achou=1; prof=0 }
    achou { n=gsub(/\{/,"{"); m=gsub(/\}/,"}"); prof += n - m; if (prof <= 0) { print NR; exit } }' "$A")"
  [ -n "$FIM" ] || { echo "O bloco $CANONICA_VENDA nao fecha em $A."; CONCLUIDO=1; exit 1; }
  # A linha do fim TEM de fechar o bloco, e tem de vir depois do inicio.
  if [ "$FIM" -le "$INICIO" ] || ! sed -n "${FIM}p" "$A" | grep -q '}'; then
    echo "Nao consegui achar o fim do bloco $CANONICA_VENDA (inicio $INICIO, fim $FIM)."
    echo "Nada foi alterado."; CONCLUIDO=1; exit 1
  fi
  echo "== o bloco /venda ocupa as linhas $INICIO a $FIM; as rotas do QAS entram depois"

  install -d -m 0750 "$GUARDA"
  COPIA="$GUARDA/$(basename "$A").antes-qas-$(date -u +%Y%m%d%H%M%SZ)"
  cp -p "$A" "$COPIA"
  echo "== copia de seguranca: $COPIA"

  echo "== retrato ANTES"
  ANTES="$(retratar)"
  printf '%s\n' "$ANTES" | sed 's/^/   /'

  NOVO="$(mktemp)"
  {
    sed -n "1,${FIM}p" "$A"
    for par in "${FALTANDO[@]}"; do montar_rota "${par%%:*}" "${par##*:}" "$A"; done
    sed -n "$((FIM+1)),\$p" "$A"
  } > "$NOVO"
  cat "$NOVO" > "$A"
  rm -f "$NOVO"

  voltar() {
    cat "$COPIA" > "$A"
    "$NGINX" -s reload >/dev/null 2>&1 || systemctl reload nginx >/dev/null 2>&1 || true
    echo "O arquivo foi DEVOLVIDO de $COPIA e o nginx recarregado."
  }

  if ! "$NGINX" -t 2>&1 | sed 's/^/   /'; then
    echo "O nginx RECUSOU a configuracao."
    voltar; CONCLUIDO=1; exit 1
  fi
  echo "== nginx -t aceitou"

  "$NGINX" -s reload >/dev/null 2>&1 || systemctl reload nginx
  sleep 2

  echo "== retrato DEPOIS"
  DEPOIS="$(retratar)"
  printf '%s\n' "$DEPOIS" | sed 's/^/   /'

  # As rotas do DEV nao podem mudar; as do QAS TEM de mudar.
  MUDOU_DEV=0
  for r in "${ROTAS_DEV[@]}"; do
    a="$(printf '%s\n' "$ANTES"  | awk -v r="$r" '$1==r{print $2}')"
    d="$(printf '%s\n' "$DEPOIS" | awk -v r="$r" '$1==r{print $2}')"
    if [ "$a" != "$d" ]; then echo "   MUDOU no DEV: $r era $a, virou $d"; MUDOU_DEV=1; fi
  done
  if [ "$MUDOU_DEV" != 0 ]; then
    echo "Uma rota do DEV mudou de resposta. Isso basta para desfazer."
    voltar; CONCLUIDO=1; exit 1
  fi
  echo "== nenhuma rota do DEV mudou de resposta"

  AINDA_404=0
  for r in "${ROTAS_QAS[@]}"; do
    d="$(printf '%s\n' "$DEPOIS" | awk -v r="$r" '$1==r{print $2}')"
    if [ "$d" = "404" ]; then echo "   $r continua 404: o bloco nao entrou onde deveria"; AINDA_404=1
    else echo "   $r responde $d (403 daqui e o esperado: 127.0.0.1 nao e origem do Guardian)"; fi
  done
  if [ "$AINDA_404" != 0 ]; then
    echo "As rotas do QAS nao passaram a existir. Desfazendo para nao deixar meia mudanca."
    voltar; CONCLUIDO=1; exit 1
  fi

  echo
  echo "Pronto. O Guardian do QAS pode apontar para:"
  echo "   http://<este-host>/venda-$SUF_ROTA           (devolutiva de SD - Guardian)"
  echo "   http://<este-host>/contratos-sap-$SUF_ROTA   (contrato - SAP)"
  echo "   http://<este-host>/recebimento-$SUF_ROTA     (pesagem de recebimento - Guardian)"
  echo
  echo "  SOBRE O /recebimento-$SUF_ROTA: a rota existe, o nginx a entrega, e a admissao do"
  echo "  receptor reconhece o par (ambiente, porta) deste ambiente desde 09/11/2026."
  echo ""
  echo "  ATE AQUELE DIA NAO ERA ASSIM. A porta estava ESCRITA no codigo em tres lugares, e a"
  echo "  admissao so aprovava (DEV,18086) e (QAS120,18087): em qualquer outra porta ela recusava"
  echo "  com TOLEDO_SOURCE_NOT_ALLOWED - sem erro na subida e sem linha no journal, a requisicao"
  echo "  simplesmente nao entrava. Agora o par vem de IngressosPrivadosReceptor, uma lista so."
  echo ""
  echo "  O QUE ISSO EXIGE: o pacote do receptor TEM de conhecer essa lista. O preparar recusa"
  echo "  pacote sem a marca IngressosPrivadosReceptor, justamente para o recebimento nao subir"
  echo "  parecendo pronto e recusando tudo em silencio."
  CONCLUIDO=1
  ;;

reverter)
  A="$(alvo)" || { CONCLUIDO=1; exit 1; }
  ULTIMA="$(ls -1t "$GUARDA"/*.antes-qas-* 2>/dev/null | head -1 || true)"
  [ -n "$ULTIMA" ] || { echo "Nao achei copia .antes-qas-* em $GUARDA."; CONCLUIDO=1; exit 1; }
  echo "Isto devolve $A ao estado de:"
  echo "   $ULTIMA"
  echo
  echo "ATENCAO: isto NAO desfaz apenas as rotas. Devolve o ARQUIVO INTEIRO aquele instante,"
  echo "entao some tudo o que entrou nele depois - em especial as liberacoes de IP feitas pelo"
  echo "liberar-ip-qas.sh. Em 07/11/2026 isto teria levado embora o 10.200.2.19, do servidor de"
  echo "aplicacao do SAP, e os contratos parariam de chegar."
  echo
  echo "O que mudou desde aquela copia, nas linhas de allow:"
  diff <(grep -nE '^[[:space:]]*allow ' "$ULTIMA" | sed -E 's/^[0-9]+://') \
       <(grep -nE '^[[:space:]]*allow ' "$A" | sed -E 's/^[0-9]+://') \
    | grep -E '^[<>]' | sed 's/^/   /' || echo "   (nenhuma diferenca)"
  echo
  echo "Para ACRESCENTAR uma rota nova nao e preciso reverter: o aplicar acrescenta so o que falta."
  echo
  printf 'Para confirmar, escreva exatamente: REVERTER ROTAS\n> '
  read -r r
  [ "$r" = "REVERTER ROTAS" ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }
  cat "$ULTIMA" > "$A"
  if ! "$NGINX" -t >/dev/null 2>&1; then
    echo "O nginx recusou a configuracao ANTIGA - isto nao deveria acontecer. Veja: $NGINX -t"
    CONCLUIDO=1; exit 1
  fi
  "$NGINX" -s reload >/dev/null 2>&1 || systemctl reload nginx
  sleep 2
  echo "Devolvido. As rotas agora:"
  retratar | sed 's/^/   /'
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar|reverter}"
  CONCLUIDO=1; exit 1
  ;;
esac
