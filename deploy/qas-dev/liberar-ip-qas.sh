#!/usr/bin/env bash
#
# LIBERA UM ENDERECO PARA AS ROTAS DE UM AMBIENTE DE QUALIDADE. Nas TRES listas, que e o ponto:
#
#   1. firewall (cadeia FUGATES_HTTP80) - sem ele o pacote e DESCARTADO e o cliente ve TIMEOUT,
#      nao 403. Foi o que aconteceu com o Postman em 07/11/2026.
#      ESTA CAMADA E COMPARTILHADA entre os ambientes: a regra e "-s IP/32 --dport 80 -j ACCEPT",
#      sem rota nenhuma dentro. Endereco liberado para o QAS120 ja esta liberado para o QAS130.
#   2. nginx, nos blocos do ambiente - e em DOIS lugares dentro de cada bloco: a lista do location
#      e a lista de dentro do "limit_except". Liberar so a primeira deixa o GET passar e devolve
#      403 no POST, que e justamente o metodo que interessa.
#   3. aplicacao do ambiente (SapInbound__PrivateIngress__AllowedSourceAddresses) - a guarda
#      CorporatePrivateIngress tem lista propria e responde 403 mesmo com o nginx deixando passar.
#
# PARAMETRIZADO POR AMB EM 11/11/2026, E ERA O SEXTO - O ULTIMO QUE AINDA NAO ERA.
#
# Os outros cinco instaladores passaram a ler ambiente-qas.sh em 09/11/2026; este ficou com
# "qas120" cravado em NOVE lugares: o caminho do callback.env, a unidade do receptor, as duas
# buscas pelo arquivo do nginx, quatro casadores de "location ... -qas120" e a URL de teste.
#
# O QUE ISSO PROVOCAVA. Invocado com AMB=QAS130 - que ele nao lia -, o argumento caia em "$*",
# usado so na mensagem de uso, e o script agia sobre o QAS120: editava o callback.env DELE e
# reiniciava o receptor DELE, dizendo "aplicado" a cada passo. Nao e recusa nem erro: e o
# ambiente errado com mensagem de sucesso, exatamente o cruzamento silencioso contra o qual os
# outros cinco foram parametrizados.
#
# O DEV110 NAO E TOCADO. So blocos cujo location termina em -$SUF_ROTA sao alterados, e o bloco do
# DEV (/api/v1/integracoes/sap/contratos, sem sufixo) e deixado como esta. SUF_ROTA e a convencao
# COM numero (qas120, qas130) - a de rota publica, e nao a de nome de unidade.
#
# Uso:  sudo IP=192.168.254.118 ./liberar-ip-qas.sh {conferir|aplicar|reverter} [AMB=QAS130]
#       Sem AMB, vale QAS120 - o comportamento de antes desta parametrizacao.

set -euo pipefail

# AMB COMO ARGUMENTO, e nao so como variavel: "sudo AMB=QAS130 ./script" depende da politica de
# ambiente do sudo, que com env_reset descarta o que nao estiver permitido - e se a variavel nao
# atravessar, o script age no QAS120 em silencio, que e o defeito que esta correcao fecha. Como
# argumento ele vale em qualquer posicao e e retirado da lista antes de o script ler a acao.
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
  echo "pasta deste script. Sem ele eu nao sei qual ambiente liberar, e adivinhar aqui mexeria no" >&2
  echo "nginx e no firewall do ambiente errado." >&2
  exit 1
}
. "$TABELA"

ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
CALLBACK_ENV="$ENV_QAS/callback.env"
UNIDADE_QAS="${UNIDADE_QAS:-$UNIDADE_CB}"
CADEIA="${CADEIA:-FUGATES_HTTP80}"
DESTINO="${DESTINO:-192.168.17.40}"

IP="${IP:-}"
case "$IP" in
  *[!0-9.]*|"") echo "Informe o endereco:  sudo IP=192.168.254.118 $0 $*"; exit 1 ;;
esac
# IPv4 pontuada, quatro octetos de 0 a 255. A guarda da aplicacao recusa qualquer outra forma
# (ip.ToString() tem de ser igual ao texto), entao vale conferir aqui e nao descobrir no 403.
printf '%s' "$IP" | awk -F. 'NF!=4{exit 1} {for(i=1;i<=4;i++){if($i=="" || $i+0>255 || $i ~ /^0./ && length($i)>1) exit 1}}' \
  || { echo "\"$IP\" nao e um IPv4 valido na forma que a aplicacao aceita."; exit 1; }

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ -n "${TMP_EDICAO:-}" ] && rm -rf "$TMP_EDICAO"; [ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

# O arquivo do nginx QUE ESTA NO AR, nao qualquer um que mencione a rota.
#
# Em 07/11/2026 isto era "grep -rl ... | head -1" e devolveu o /etc/nginx/sites-available desta
# VM - que esta OBSOLETO desde 28/10 e difere do que roda em 172 linhas. A edicao foi feita no
# arquivo certo e a CONFERENCIA leu o errado, reportando zero insercoes num arquivo bem editado.
#
# sites-enabled e o que o nginx carrega; readlink resolve se for link simbolico, para a edicao
# cair no alvo e nao por cima do link.
#
# E AINDA ASSIM ERROU, no mesmo dia: a COPIA DE SEGURANCA era gravada ao lado do arquivo, isto e,
# DENTRO do sites-enabled - que o nginx inclui com "*". O backup virou configuracao carregada
# (dai os avisos "conflicting server name"), o grep seguinte o achou primeiro, e o IP foi inserido
# no arquivo que o nginx IGNORA, porque em duplicata vale o primeiro e a ordem e alfabetica.
#
# Por isso agora: copia FORA de qualquer diretorio incluido pelo nginx, candidatos de backup
# descartados por nome, e mais de um candidato legitimo ABORTA em vez de escolher por sorteio.
BACKUP_DIR='/var/backups/fugates-nginx'

# Copia de seguranca FORA do sites-enabled, e o caminho dela e impresso para quem precisar voltar.
copiar_para_backup() {
  mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
  local destino="$BACKUP_DIR/${1##*/}.bak-$(date -u +%Y%m%dT%H%M%SZ)"
  cp -a "$1" "$destino"
  printf '%s\n' "$destino"
}

# Arquivo temporario da edicao tambem fica fora: "$f.novo" dentro do sites-enabled e carregado
# pelo "*" se alguem recarregar o nginx na janela entre escrever e substituir.
TMP_EDICAO="$(mktemp -d)"; chmod 700 "$TMP_EDICAO"

# Nome que nao e configuracao ativa: copia nossa, do editor, ou desativada a mao.
eh_backup() {
  case "${1##*/}" in
    *.bak|*.bak-*|*.save|*.orig|*.old|*.disabled|*~|.*) return 0 ;;
    *) return 1 ;;
  esac
}

arquivo_nginx() {
  local candidatos=() f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    eh_backup "$f" && continue
    candidatos+=("$(readlink -f "$f")")
  done < <(grep -rlE "contratos-$SUF_ROTA|contratos-sap-$SUF_ROTA" /etc/nginx/sites-enabled 2>/dev/null)

  if [ "${#candidatos[@]}" -eq 0 ]; then
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      eh_backup "$f" && continue
      candidatos+=("$(readlink -f "$f")")
    done < <(grep -rlE "contratos-$SUF_ROTA|contratos-sap-$SUF_ROTA" /etc/nginx 2>/dev/null)
  fi

  # Mesmo alvo por caminhos diferentes (link simbolico) nao e ambiguidade.
  local unicos; unicos="$(printf '%s\n' "${candidatos[@]+"${candidatos[@]}"}" | sort -u)"
  local quantos; quantos="$(printf '%s' "$unicos" | grep -c . || true)"
  [ "$quantos" != 0 ] || return 0
  if [ "$quantos" -gt 1 ]; then
    echo "AMBIGUO: mais de um arquivo ativo define a rota do $NOME. Escolher um seria sorteio:" >&2
    printf '   %s\n' $unicos >&2
    return 1
  fi
  printf '%s\n' "$unicos"
}

# Arquivo que NAO e configuracao mas esta dentro do sites-enabled. O nginx inclui o diretorio com
# "*", entao ele CARREGA o backup: os server duplicam, vale o primeiro em ordem alfabetica, e
# editar o outro nao tem efeito nenhum - sem erro, sem aviso nosso. Aconteceu em 07/11/2026.
estranhos_no_enabled() {
  local f achados=()
  for f in /etc/nginx/sites-enabled/*; do
    [ -e "$f" ] || continue
    eh_backup "$f" && achados+=("$f")
  done
  printf '%s\n' "${achados[@]+"${achados[@]}"}"
}

no_firewall() { iptables -S "$CADEIA" 2>/dev/null | grep -q -- "-s $IP/32 .*--dport 80 -j ACCEPT"; }
no_app()      { grep -qE "^SapInbound__PrivateIngress__AllowedSourceAddresses__[0-9]+=$IP$" "$CALLBACK_ENV" 2>/dev/null; }

# Quantas vezes o IP aparece DENTRO dos blocos do QAS.
#
# QUANTAS SE ESPERA NAO E CONSTANTE: e uma por lista que tem a ancora, e esta VM tem OITO, nao as
# quatro que eu supus quando escrevi isto. Por isso o numero vem de contar_listas() e o rotulo do
# conferir e derivado - cravar "4" fez o conferir descrever errado um arquivo correto.
# Quantas listas do QAS tem a ancora - ou seja, quantas insercoes o aplicar deve fazer.
contar_listas() {
  local f; f="$(arquivo_nginx)" || return 0; [ -n "$f" ] || { echo 0; return; }
  awk -v suf="$SUF_ROTA" '
    $0 ~ ("location *= *[^ ]*-" suf " *\\{") { dentro=1; prof=0 }
    dentro {
      prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
      if ($0 ~ /^[[:space:]]*allow +10\.30\.3\.2;[[:space:]]*$/) n++
      if (prof<=0) dentro=0
    }
    END { print n+0 }' "$f"
}

no_nginx() {
  local f; f="$(arquivo_nginx)"; [ -n "$f" ] || { echo 0; return; }
  awk -v ip="$IP" -v suf="$SUF_ROTA" '
    $0 ~ ("location *= *[^ ]*-" suf " *\\{") { dentro=1; prof=0 }
    dentro {
      prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
      if ($0 ~ "allow +" ip ";") n++
      if (prof<=0) dentro=0
    }
    END { print n+0 }' "$f"
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " ONDE $IP ESTA, E ONDE NAO ESTA"
  echo "=============================================================="
  f="$(arquivo_nginx)"
  printf '  %-46s %s\n' "firewall (cadeia $CADEIA)" "$(no_firewall && echo PRESENTE || echo FALTA)"
  printf '  %-46s %s\n' "nginx, blocos do $NOME (esperado $(contar_listas))" "$(no_nginx) ocorrencia(s)  [${f:-arquivo nao encontrado}]"
  printf '  %-46s %s\n' "aplicacao do $NOME (AllowedSourceAddresses)" "$(no_app && echo PRESENTE || echo FALTA)"
  echo
  echo "o que cada falta provoca no cliente:"
  echo "   firewall ausente ... TIMEOUT (a regra termina em DROP, que nao responde)"
  echo "   nginx ausente ...... 403 do nginx, pagina HTML"
  echo "   aplicacao ausente .. 403 nosso, JSON com \"mensagem\""
  estranhos="$(estranhos_no_enabled)"
  if [ -n "$estranhos" ]; then
    echo
    echo "ATENCAO: ha arquivo que nao e configuracao dentro de /etc/nginx/sites-enabled, e o nginx"
    echo "carrega tudo que esta ali. Com os server duplicados vale o primeiro, e editar o outro nao"
    echo "tem efeito. O aplicar vai se recusar a rodar ate isto sair de la:"
    printf '   %s\n' $estranhos
  fi
  CONCLUIDO=1
  ;;

aplicar)
  # RECUSA ANTES DE EDITAR SE O AMBIENTE AINDA NAO ESTA INSTALADO.
  #
  # Este script mexe em TRES camadas, e as duas ultimas pressupoem ambiente pronto: o callback.env
  # do ambiente e a unidade do receptor, que ele reinicia no fim. Num ambiente NOVO - antes do
  # "instalar-servicos-qas.sh preparar" - nenhum dos dois existe.
  #
  # O QUE ACONTECIA SEM ESTA GUARDA, encontrado no QAS110 em 27/11/2026: o passo do firewall e o
  # do nginx rodavam, o terceiro morria no primeiro grep do callback.env ausente (set -e), e o
  # "nginx -t" e o reload - que vem DEPOIS dele - nunca eram alcancados. Resultado: o arquivo do
  # nginx editado, sem validacao e sem recarregar, e um script que saiu com erro no meio sem dizer
  # qual camada faltou. O estado nao e perigoso, mas e mentiroso: quem olhasse o arquivo veria o
  # IP la e concluiria que a liberacao estava feita.
  #
  # A ORDEM CERTA para ambiente novo e: instalar-servicos-qas.sh preparar (cria o callback.env e a
  # unidade) e SO DEPOIS este aplicar.
  faltando=""
  [ -f "$CALLBACK_ENV" ] || faltando="$faltando\n   $CALLBACK_ENV (o 'preparar' do instalar-servicos-qas.sh cria)"
  systemctl cat "$UNIDADE_QAS" >/dev/null 2>&1 || faltando="$faltando\n   unidade $UNIDADE_QAS (idem)"
  if [ -n "$faltando" ]; then
    echo "PAREI SEM TOCAR EM NADA: o $NOME ainda nao esta instalado."
    printf 'Falta:%b\n' "$faltando"
    echo
    echo "Rode primeiro, nesta ordem:"
    echo "   sudo ~/instalar-servicos-qas.sh conferir AMB=$NOME"
    echo "   sudo ~/instalar-servicos-qas.sh preparar AMB=$NOME"
    echo "   # preencha $ENV_QAS/callback.env e $ENV_QAS/motor.env"
    echo "   sudo ~/instalar-servicos-qas.sh aplicar  AMB=$NOME MARCA=<a que o preparar imprimiu>"
    echo
    echo "Depois volte a este script. O 'conferir' continua valendo a qualquer momento."
    CONCLUIDO=1; exit 1
  fi

  # RECUSA ANTES DE EDITAR se ha backup dentro do sites-enabled. O nginx inclui o diretorio com
  # "*", entao esses arquivos sao CARREGADOS: os server duplicam, vale o primeiro em ordem
  # alfabetica e os demais sao ignorados com um aviso que ninguem le. Editar nessa situacao ja
  # produziu um aplicar que disse "acrescentado" e nao teve efeito nenhum (07/11/2026).
  # Escolher um dos dois seria sorteio, entao o script para e diz o que fazer.
  estranhos="$(estranhos_no_enabled)"
  if [ -n "$estranhos" ]; then
    echo "PAREI: ha arquivo que NAO e configuracao dentro de /etc/nginx/sites-enabled."
    echo "O nginx carrega tudo que esta ali, entao os blocos estao duplicados e so o primeiro vale."
    printf '   %s\n' $estranhos
    echo
    echo "Tire-os de la, confira e recarregue - depois rode este aplicar de novo:"
    echo "   sudo mkdir -p $BACKUP_DIR && sudo mv $estranhos $BACKUP_DIR/"
    echo "   sudo nginx -t && sudo systemctl reload nginx"
    CONCLUIDO=1; exit 1
  fi

  f="$(arquivo_nginx)"
  [ -n "$f" ] || { echo "Nao achei o arquivo do nginx com os blocos do $NOME em /etc/nginx. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== arquivo do nginx: $f"

  # --- 1) firewall: ANTES do DROP final. Inserir na posicao 1 garante isso.
  if no_firewall; then
    echo "== firewall: $IP ja estava liberado"
  else
    iptables -I "$CADEIA" 1 -s "$IP/32" -d "$DESTINO/32" -p tcp -m tcp --dport 80 -j ACCEPT
    echo "== firewall: $IP liberado (regra em memoria; nao sobrevive a reboot sem persistencia)"
  fi

  # --- 2) nginx: so nos blocos do QAS, em TODAS as listas que tem a ancora.
  # O teto e contado, nao cravado: com oito listas, "-ge 4" daria "ja estava" com metade feita.
  esperado="$(contar_listas)"
  [ "$esperado" -gt 0 ] || { echo "Nao achei a ancora nos blocos do $NOME em $f. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  presentes="$(no_nginx)"
  if [ "$presentes" -ge "$esperado" ]; then
    echo "== nginx: $IP ja estava nas $esperado lista(s) dos blocos do $NOME"
  else
    echo "== nginx: $IP esta em $presentes de $esperado lista(s); faltam $((esperado - presentes))"
    copia="$(copiar_para_backup "$f")"
    # INSERE SO ONDE FALTA, e nao em todas as listas.
    #
    # O QUE ISSO CONSERTA. A versao anterior inseria depois de TODA ancora dos blocos do
    # ambiente. Isso funciona quando o IP nao esta em lugar nenhum - e so nesse caso. Num estado
    # PARCIAL ela era incapaz de concluir: em 12/11/2026 o QAS130 ganhou uma sexta rota (a forma
    # longa do contrato do SAP), e 10.200.2.19 estava em 10 listas e faltava em 2. A insercao em
    # todas daria 10 + 12 = 22 ocorrencias, a conferencia final esperava 12, e o script
    # restaurava o arquivo e saia com erro - corretamente, mas sem nunca conseguir fechar.
    #
    # O atalho seria "reverter e aplicar de novo". NAO SERVE: o reverter tira a regra do
    # FIREWALL, que e camada COMPARTILHADA entre os ambientes (a regra e "-s IP/32 --dport 80
    # ACCEPT", sem rota dentro). Haveria uma janela em que o SAP tambem nao alcanca o QAS120, e
    # se o aplicar falhasse ela nao fecharia. Trocar um problema de um ambiente por um risco no
    # outro nao vale.
    #
    # COMO FUNCIONA. Duas passagens sobre o mesmo arquivo (por isso ele aparece duas vezes na
    # linha do awk). Na primeira, cada RUN - sequencia de linhas "allow" seguidas - e examinada:
    # se ela contem a ancora e NAO contem o IP, a linha da ancora entra em "marcar". Na segunda,
    # a insercao acontece apenas nessas linhas.
    #
    # RUN e a unidade certa porque cada lista do bloco (a do location e a de dentro do
    # limit_except) e uma sequencia contigua de "allow", encerrada por linha em branco, por
    # "deny all;" ou pelo "limit_except ... {". A ancora aparece uma vez em cada.
    #
    # O casamento do IP usa a MESMA forma de no_nginx ("allow +IP;", sem ancorar e sem escapar
    # ponto), de proposito: se a deteccao aqui e a contagem de la divergirem, o script insere e
    # a conferencia final reprova - que foi o modo de falha desta mesma funcao.
    awk -v ip="$IP" -v suf="$SUF_ROTA" '
      function fim_de_run() {
        if (em_run && ancora_ln && !tem_ip) marcar[ancora_ln]=1
        em_run=0; ancora_ln=0; tem_ip=0
      }
      NR==FNR {
        if ($0 ~ ("location *= *[^ ]*-" suf " *\\{")) { dentro=1; prof=0 }
        if (dentro) {
          if ($0 ~ /^[[:space:]]*allow[[:space:]]/) {
            em_run=1
            if ($0 ~ /^[[:space:]]*allow +10\.30\.3\.2;[[:space:]]*$/) ancora_ln=FNR
            if ($0 ~ ("allow +" ip ";")) tem_ip=1
          } else fim_de_run()
          prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
          if (prof<=0) { fim_de_run(); dentro=0 }
        }
        next
      }
      {
        print
        if (FNR in marcar) { indent=$0; sub(/allow.*/,"",indent); print indent "allow " ip ";" }
      }' "$f" "$f" > "$TMP_EDICAO/saida"
    # cat > preserva o arquivo (e o link simbolico, se houver); mv o substituiria.
    cat "$TMP_EDICAO/saida" > "$f"; rm -f "$TMP_EDICAO/saida"
    obtido="$(no_nginx)"
    if [ "$obtido" != "$esperado" ]; then
      # A CONFERENCIA ABORTA. Ate 07/11/2026 ela imprimia o numero errado e seguia recarregando o
      # nginx: a saida inteira parecia sucesso enquanto a propria verificacao dizia que nao era.
      cat "$copia" > "$f"
      echo "Esperava $esperado insercao(oes) e encontrei $obtido. O arquivo foi RESTAURADO de $copia."
      echo "Nada foi recarregado."
      CONCLUIDO=1; exit 1
    fi
    echo "== nginx: $IP acrescentado em $obtido lista(s) dos blocos do $NOME"
  fi

  # --- 3) aplicacao do QAS: proximo indice livre.
  if no_app; then
    echo "== aplicacao: $IP ja estava na lista"
  else
    # O "|| true" NAO E ZELO: sem ele este comando ABORTA quando a chave ainda nao existe.
    #
    # Encontrado no QAS110 em 27/11/2026, o primeiro ambiente a nascer sem nenhuma linha
    # AllowedSourceAddresses__N - o modelo do callback.env e o do DEV110, que nao tem essa chave
    # (ele tem SapContractInbound__*, outra familia). Sem casamento, o grep sai com 1, o pipefail
    # propaga o status do pipeline e o set -e derruba o script AQUI.
    #
    # O caso vazio ja estava previsto na linha de baixo - o "${proximo:-(-1)} + 1" existe para
    # comecar do indice 0 -, mas previsto como "saida vazia", nao como "comando falhou". No QAS120
    # e no QAS130 a chave ja existia, entao a diferenca nunca apareceu.
    #
    # O QUE ISSO CUSTAVA: o firewall e o nginx ja tinham sido escritos, e o "nginx -t", o reload e
    # o restart do receptor vem DEPOIS deste trecho - nenhum dos tres era alcancado. O arquivo do
    # nginx ficava editado, valido mas nao recarregado, e a camada da aplicacao sem o IP.
    proximo="$(grep -oE '^SapInbound__PrivateIngress__AllowedSourceAddresses__([0-9]+)=' "$CALLBACK_ENV" \
      | sed 's/.*__\([0-9]*\)=$/\1/' | sort -n | tail -1 || true)"
    proximo=$(( ${proximo:-(-1)} + 1 ))
    cp -a "$CALLBACK_ENV" "$CALLBACK_ENV.bak-$(date -u +%Y%m%dT%H%M%SZ)"
    printf 'SapInbound__PrivateIngress__AllowedSourceAddresses__%d=%s\n' "$proximo" "$IP" >> "$CALLBACK_ENV"
    echo "== aplicacao: $IP acrescentado no indice $proximo"
  fi

  # --- a porta: nginx so recarrega se a configuracao for valida.
  if ! nginx -t 2>&1 | sed 's/^/   /'; then
    echo
    echo "O nginx RECUSOU a configuracao. Nada foi recarregado; o arquivo anterior esta em $copia"
    CONCLUIDO=1; exit 1
  fi
  systemctl reload nginx
  systemctl restart "$UNIDADE_QAS"
  sleep 3
  echo "== nginx recarregado e $UNIDADE_QAS reiniciado ($(systemctl is-active "$UNIDADE_QAS"))"
  echo
  echo "Teste do seu Postman, POST em:"
  # A ROTA QUE EXISTE, E NAO A QUE EU SUPONHO.
  #
  # O instalar-rotas-qas.sh cria sempre a forma CURTA (/contratos-sap-<suf>). A longa do Guardian
  # ele tambem cria, porque o Guardian CONCATENA "URL" + "WebMetodo"; o SAP nao concatena - ele
  # posta no endereco cadastrado nele.
  #
  # ATE 17/11/2026 A LONGA DO SAP NAO ERA CRIADA por aquele instalador, e este comentario dizia
  # isso: "existe so onde alguem a criou a mao". Em 11/11/2026 o QAS120 tinha as duas e o QAS130 so
  # a curta. O commit 3a88024 passou a criar a longa tambem, e o QAS110 (27/11/2026) nasceu com as
  # duas pelo proprio instalador. O laco abaixo nao mudou porque ja estava certo - ele CONFERE qual
  # existe antes de imprimir, em vez de supor -, mas a frase anterior virou mentira sobre o
  # presente, e frase dessas custa um ciclo de diagnostico a quem confia nela.
  #
  # Esta linha imprimia a longa, cravada. No QAS130 isso mandaria o operador a um 404 DO NGINX, e
  # o diagnostico comecaria pela guarda errada - a lista de IPs, que estaria certa.
  for _r in "/contratos-sap-$SUF_ROTA" "/api/v1/integracoes/sap/contratos-$SUF_ROTA"; do
    grep -qE "location[[:space:]]*=[[:space:]]*$_r[[:space:]]*\{" "$f" && echo "   http://$DESTINO$_r"
  done
  echo
  echo "O que cada resposta significa:"
  echo "   201/200 ......... entrou"
  echo "   timeout ......... firewall (esta regra nao sobreviveu, ou ha outro filtro no caminho)"
  echo "   403 HTML ........ nginx: confira se o IP entrou nas DUAS listas de cada bloco"
  echo "   403 JSON ........ nosso: a guarda do ingresso privado; veja o journal do $UNIDADE_QAS"
  echo "   415 ............. Content-Type precisa ser application/json"
  CONCLUIDO=1
  ;;

reverter)
  f="$(arquivo_nginx)"
  while no_firewall; do iptables -D "$CADEIA" -s "$IP/32" -d "$DESTINO/32" -p tcp -m tcp --dport 80 -j ACCEPT; done
  echo "== firewall: regra de $IP removida"
  if [ -n "$f" ]; then
    copiar_para_backup "$f" >/dev/null
    awk -v ip="$IP" -v suf="$SUF_ROTA" '
      $0 ~ ("location *= *[^ ]*-" suf " *\\{") { dentro=1; prof=0 }
      { pular=0
        if (dentro && $0 ~ "^[[:space:]]*allow +" ip ";[[:space:]]*$") pular=1
        if (!pular) print
      }
      dentro {
        prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
        if (prof<=0) dentro=0
      }' "$f" > "$TMP_EDICAO/saida"
    cat "$TMP_EDICAO/saida" > "$f"; rm -f "$TMP_EDICAO/saida"
    if nginx -t >/dev/null 2>&1; then systemctl reload nginx; echo "== nginx: $IP removido dos blocos do $NOME"
    else echo "== nginx RECUSOU a configuracao apos a remocao; copia anterior em $BACKUP_DIR"; fi
  fi
  sed -i "/^SapInbound__PrivateIngress__AllowedSourceAddresses__[0-9]*=$IP$/d" "$CALLBACK_ENV"
  systemctl restart "$UNIDADE_QAS"
  echo "== aplicacao: $IP removido da lista"
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo IP=192.168.254.118 $0 {conferir|aplicar|reverter}"
  CONCLUIDO=1; exit 1
  ;;
esac
