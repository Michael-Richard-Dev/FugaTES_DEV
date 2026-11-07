#!/usr/bin/env bash
#
# LIBERA UM ENDERECO PARA A ROTA DE CONTRATO DO QAS120. Nas TRES listas, que e o ponto:
#
#   1. firewall (cadeia FUGATES_HTTP80) - sem ele o pacote e DESCARTADO e o cliente ve TIMEOUT,
#      nao 403. Foi o que aconteceu com o Postman em 07/11/2026.
#   2. nginx, nos blocos do QAS - e em DOIS lugares dentro de cada bloco: a lista do location e a
#      lista de dentro do "limit_except GET". Liberar so a primeira deixa o GET passar e devolve
#      403 no POST, que e justamente o metodo que interessa.
#   3. aplicacao do QAS (SapInbound__PrivateIngress__AllowedSourceAddresses) - a guarda
#      CorporatePrivateIngress tem lista propria e responde 403 mesmo com o nginx deixando passar.
#
# O DEV110 NAO E TOCADO. So blocos cujo location termina em -qas120 sao alterados, e o bloco do
# DEV (/api/v1/integracoes/sap/contratos, sem sufixo) e deixado como esta.
#
# Uso:  sudo IP=192.168.254.118 ./liberar-ip-qas.sh {conferir|aplicar|reverter}

set -euo pipefail

ENV_QAS="${ENV_QAS:-/etc/fugates/qas120}"
CALLBACK_ENV="$ENV_QAS/callback.env"
UNIDADE_QAS="${UNIDADE_QAS:-fugates-callback-qas}"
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
  done < <(grep -rl 'contratos-qas120\|contratos-sap-qas120' /etc/nginx/sites-enabled 2>/dev/null)

  if [ "${#candidatos[@]}" -eq 0 ]; then
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      eh_backup "$f" && continue
      candidatos+=("$(readlink -f "$f")")
    done < <(grep -rl 'contratos-qas120\|contratos-sap-qas120' /etc/nginx 2>/dev/null)
  fi

  # Mesmo alvo por caminhos diferentes (link simbolico) nao e ambiguidade.
  local unicos; unicos="$(printf '%s\n' "${candidatos[@]+"${candidatos[@]}"}" | sort -u)"
  local quantos; quantos="$(printf '%s' "$unicos" | grep -c . || true)"
  [ "$quantos" != 0 ] || return 0
  if [ "$quantos" -gt 1 ]; then
    echo "AMBIGUO: mais de um arquivo ativo define a rota do QAS. Escolher um seria sorteio:" >&2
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
  awk '
    /location *= *[^ ]*-qas120 *\{/ { dentro=1; prof=0 }
    dentro {
      prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
      if ($0 ~ /^[[:space:]]*allow +10\.30\.3\.2;[[:space:]]*$/) n++
      if (prof<=0) dentro=0
    }
    END { print n+0 }' "$f"
}

no_nginx() {
  local f; f="$(arquivo_nginx)"; [ -n "$f" ] || { echo 0; return; }
  awk -v ip="$IP" '
    /location *= *[^ ]*-qas120 *\{/ { dentro=1; prof=0 }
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
  printf '  %-46s %s\n' "nginx, blocos do QAS (esperado $(contar_listas))" "$(no_nginx) ocorrencia(s)  [${f:-arquivo nao encontrado}]"
  printf '  %-46s %s\n' "aplicacao do QAS (AllowedSourceAddresses)" "$(no_app && echo PRESENTE || echo FALTA)"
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
  [ -n "$f" ] || { echo "Nao achei o arquivo do nginx com os blocos do QAS em /etc/nginx. Nada foi alterado."; CONCLUIDO=1; exit 1; }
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
  [ "$esperado" -gt 0 ] || { echo "Nao achei a ancora nos blocos do QAS em $f. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  if [ "$(no_nginx)" -ge "$esperado" ]; then
    echo "== nginx: $IP ja estava nos blocos do QAS"
  else
    copia="$(copiar_para_backup "$f")"
    # Ancora: a linha "allow 10.30.3.2;" aparece uma vez em cada lista, e so dentro dos blocos.
    # Inserir depois dela acerta o location E o limit_except, sem contar chaves a mao.
    awk -v ip="$IP" '
      /location *= *[^ ]*-qas120 *\{/ { dentro=1; prof=0 }
      {
        print
        if (dentro && $0 ~ /^[[:space:]]*allow +10\.30\.3\.2;[[:space:]]*$/) {
          indent=$0; sub(/allow.*/,"",indent); print indent "allow " ip ";"
        }
      }
      dentro {
        prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
        if (prof<=0) dentro=0
      }' "$f" > "$TMP_EDICAO/saida"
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
    echo "== nginx: $IP acrescentado em $obtido lista(s) dos blocos do QAS"
  fi

  # --- 3) aplicacao do QAS: proximo indice livre.
  if no_app; then
    echo "== aplicacao: $IP ja estava na lista"
  else
    proximo="$(grep -oE '^SapInbound__PrivateIngress__AllowedSourceAddresses__([0-9]+)=' "$CALLBACK_ENV" \
      | sed 's/.*__\([0-9]*\)=$/\1/' | sort -n | tail -1)"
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
  echo "   http://$DESTINO/api/v1/integracoes/sap/contratos-qas120"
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
    awk -v ip="$IP" '
      /location *= *[^ ]*-qas120 *\{/ { dentro=1; prof=0 }
      { pular=0
        if (dentro && $0 ~ "^[[:space:]]*allow +" ip ";[[:space:]]*$") pular=1
        if (!pular) print
      }
      dentro {
        prof += gsub(/\{/,"{"); prof -= gsub(/\}/,"}")
        if (prof<=0) dentro=0
      }' "$f" > "$TMP_EDICAO/saida"
    cat "$TMP_EDICAO/saida" > "$f"; rm -f "$TMP_EDICAO/saida"
    if nginx -t >/dev/null 2>&1; then systemctl reload nginx; echo "== nginx: $IP removido dos blocos do QAS"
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
