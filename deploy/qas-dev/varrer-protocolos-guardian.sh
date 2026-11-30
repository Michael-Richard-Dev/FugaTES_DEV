#!/usr/bin/env bash
# PERGUNTA AO GUARDIAN QUAIS DAS LINHAS PRESAS DE MM JA TEM PROTOCOLO - e nao escreve nada.
#
# SO LE. Todas as chamadas sao GET. Nenhuma escrita no banco, nenhum POST, nenhum valor de
# credencial impresso.
#
# POR QUE UMA VARREDURA, e nao uma consulta. O Guardian le protocolo por ID
# (GET /api/v1/Guardian/ProtocoloPreCadastro/{id}) e nao por referencia - e o id e exatamente o
# que falta numa linha presa. Entao o caminho e inverso: varre a faixa de ids, le a referencia de
# cada protocolo e monta o indice reverso. Os ids sao globais e pequenos: o Guardian e UM para
# todos os ambientes, com assinatura unica, e o 199 nasceu em 30/11/2026.
#
# A REFERENCIA SOZINHA NAO IDENTIFICA UMA LINHA, e isso custou uma versao deste script.
#
# O numeroReferencia e "OC" + numero do pedido. Nao tem o ambiente, e NAO TEM O ITEM. Faltam os
# dois, e cada um por um motivo diferente:
#
#   AMBIENTE (campo adicional 1006). Os ambientes compartilham o Guardian e os numeros de pedido
#   COLIDEM: em 30/11/2026, QAS120 e QAS130 tinham ambos o pedido 4500000050 entre os presos.
#   Casar so pela referencia apontaria o protocolo de um ambiente para a linha do outro, e nada
#   recusaria, porque os dois existem.
#
#   ITEM (campo adicional 1009). Um pedido tem varios itens, e cada item e uma linha com protocolo
#   PROPRIO. A primeira versao deste script casava so por referencia e ambiente, e na primeira
#   corrida real devolveu o protocolo 145 para o item 10 E para o item 20 do pedido 4500000013 -
#   o mesmo protocolo em duas linhas. Conciliar daquilo gravaria o protocolo de um item no outro.
#
# O banco teria barrado a segunda gravacao, porque protocolo_id e UNIQUE na
# MIGRATION_007M1 - mas como erro de constraint no meio da conciliacao, e nao como aviso antes.
# Por isso o casamento exige referencia E ambiente E item, e ainda ha a conferencia de duplicata
# no fim, para o caso de um protocolo antigo nao trazer o 1009.
#
# "NAO ACHEI" NAO E "NAO EXISTE". Duas coisas podem fazer um protocolo escapar da varredura: o id
# estar fora da faixa, ou a leitura dele ter falhado com algo que nao e 404. As duas aparecem no
# relatorio, e enquanto houver qualquer uma a ausencia NAO e conclusiva. Tratar "nao achei" como
# "nao existe" e o jeito de autorizar um reenvio que duplica protocolo.
#
# Uso:  sudo ./varrer-protocolos-guardian.sh AMB=QAS130
#       sudo ./varrer-protocolos-guardian.sh AMB=QAS130 ID_ATE=400
set -uo pipefail

AMB="${AMB:-}"; ID_DE="${ID_DE:-1}"; ID_ATE="${ID_ATE:-300}"
for _a in "$@"; do case "$_a" in
  AMB=*)    AMB="${_a#AMB=}" ;;
  ID_DE=*)  ID_DE="${_a#ID_DE=}" ;;
  ID_ATE=*) ID_ATE="${_a#ID_ATE=}" ;;
esac; done
[ -n "$AMB" ] || { echo "Falta AMB. Ex.: sudo $0 AMB=QAS130"; exit 1; }
case "$ID_DE$ID_ATE" in *[!0-9]*) echo "ID_DE e ID_ATE sao numeros."; exit 1 ;; esac
[ "$ID_DE" -ge 1 ] && [ "$ID_ATE" -ge "$ID_DE" ] || { echo "Faixa invalida."; exit 1; }
# TETO, para uma varredura nao virar carga: 2000 ids e muito mais do que o Guardian tem hoje.
[ $((ID_ATE - ID_DE)) -le 2000 ] || { echo "Faixa maior que 2000 ids. Estreite, ou me diga por que precisa."; exit 1; }

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA."; exit 1; }
. "$TABELA"

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo (as credenciais sao restritas)."; exit 1; }
command -v curl >/dev/null || { echo "BLOCKED: preciso de curl."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }

SEGREDOS="${SEGREDOS:-/etc/fugates/sd-guardian}"
BASE="${BASE:-https://guardian.cloudprix.com.br}"
TRAB="$(mktemp -d)"; chmod 0700 "$TRAB"
trap 'rm -rf "$TRAB"' EXIT

echo "=============================================================="
echo " PROTOCOLOS DO GUARDIAN x LINHAS PRESAS DO $NOME"
echo "=============================================================="
echo " banco ..... $BANCO"
echo " faixa ..... ids $ID_DE a $ID_ATE"
echo " SO LE: todas as chamadas sao GET; nada e escrito."
echo

pgq() { sudo -u postgres psql -p 5433 -d "$BANCO" -At -F'|' -X -v ON_ERROR_STOP=1 -c "$1"; }

PRESOS="$(pgq "select pedido||'|'||item||'|'||chave_natural
                 ||'|'||coalesce(payload_json::jsonb->'dadosProtocoloPreCadastro'->>'numeroReferencia','')
               from fugates.protocolo_mm_pedido_compra
              where estado='INDETERMINADO' and http_status is null and protocolo_id is null
                and mensagem_segura like 'Reservado antes do POST%'
              order by criado_em")"
[ -n "$PRESOS" ] || { echo "Nenhuma linha presa. Nada a procurar."; exit 0; }
echo "LINHAS PRESAS: $(printf '%s\n' "$PRESOS" | wc -l | tr -d ' ')"
echo

# ---------------------------------------------------------------- token
for f in carrier-hml-guardian-email carrier-hml-guardian-password carrier-hml-guardian-signature; do
  [ -r "$SEGREDOS/$f" ] || { echo "BLOCKED: nao consigo ler $SEGREDOS/$f"; exit 1; }
done
# As aspas literais do arquivo de assinatura dao HTTP 400 com mensagem que nao fala de aspas.
ASSINATURA="$(tr -d '"'"'"' \t\r\n' < "$SEGREDOS/carrier-hml-guardian-signature")"
case "$ASSINATURA" in ''|*[!0-9]*) echo "BLOCKED: assinatura lida nao e numero (nao imprimo o valor)."; exit 1 ;; esac

python3 - "$SEGREDOS" "$ASSINATURA" > "$TRAB/tok.json" <<'PY'
import json,sys,pathlib
d=pathlib.Path(sys.argv[1])
def ler(n): return d.joinpath(n).read_text(encoding="utf-8").strip().strip('"').strip("'")
print(json.dumps({"email":ler("carrier-hml-guardian-email"),
                  "password":ler("carrier-hml-guardian-password"),
                  "assinatura":sys.argv[2]}))
PY
chmod 0600 "$TRAB/tok.json"
H="$(curl -s -o "$TRAB/tokres.json" -w '%{http_code}' -X POST "$BASE/api/v2/CreateToken" \
      -H 'Content-Type: application/json' --data-binary "@$TRAB/tok.json" || echo 000)"
rm -f "$TRAB/tok.json"
[ "$H" = 200 ] || { echo "BLOCKED: Guardian recusou o token (HTTP $H). Sem token nao varro, e sem varrer nao afirmo ausencia."; exit 1; }
python3 -c "
import json,sys
t=json.load(open(sys.argv[1],encoding='utf-8')).get('token')
open(sys.argv[2],'w',encoding='utf-8').write('header = \"Authorization: Bearer '+t+'\"\n')
" "$TRAB/tokres.json" "$TRAB/curl.cfg" || { echo "BLOCKED: resposta de token sem campo 'token'."; exit 1; }
chmod 0600 "$TRAB/curl.cfg"; rm -f "$TRAB/tokres.json"
echo "== token obtido (nao impresso)"
echo

# ---------------------------------------------------------------- a varredura
INDICE="$TRAB/indice.txt"; : > "$INDICE"
FALHAS="$TRAB/falhas.txt"; : > "$FALHAS"
ACHADOS=0; MAIOR=0
printf ' varrendo'
for id in $(seq "$ID_DE" "$ID_ATE"); do
  http="$(curl -s -K "$TRAB/curl.cfg" -o "$TRAB/p.json" -w '%{http_code}' -H 'Accept: application/json' \
          --get "$BASE/api/v1/Guardian/ProtocoloPreCadastro/$id" --data-urlencode "idAssinatura=$ASSINATURA" || echo 000)"
  case "$http" in
    404) ;;
    200)
      # Emite: id|numeroReferencia|ambiente(1006)|item(1009)|codigoItem|estadoProtocolo
      python3 -c "
import json,sys
try: d=json.load(open(sys.argv[2],encoding='utf-8'))
except Exception: sys.exit(1)
amb=item=''
for c in (d.get('camposAdicionais') or []):
    n=str(c.get('numero'))
    if n=='1006': amb=str(c.get('valor') or '')
    if n=='1009': item=str(c.get('valor') or '')
print('|'.join([sys.argv[1], str(d.get('numeroReferencia') or ''), amb, item,
                str(d.get('codigoItem') or ''), str(d.get('estadoProtocolo'))]))
" "$id" "$TRAB/p.json" >> "$INDICE" && { ACHADOS=$((ACHADOS+1)); MAIOR="$id"; } \
        || printf '%s|corpo-ilegivel\n' "$id" >> "$FALHAS" ;;
    *) printf '%s|HTTP %s\n' "$id" "$http" >> "$FALHAS" ;;
  esac
  [ $((id % 25)) -eq 0 ] && printf '.'
done
echo
echo "== $ACHADOS protocolo(s) lido(s); maior id com resposta: ${MAIOR:-nenhum}"
QF="$(wc -l < "$FALHAS" | tr -d ' ')"
[ "$QF" = 0 ] || { echo "== $QF leitura(s) NAO conclusiva(s) - e por isso a ausencia nao sera afirmada:"; sed 's/^/     id /' "$FALHAS"; }
echo

# ---------------------------------------------------------------- o casamento
echo "O QUE CADA LINHA PRESA TEM NO GUARDIAN:"
echo
printf '   %-12s %-5s %-14s %-9s %s\n' PEDIDO ITEM REFERENCIA PROTOCOLO OBSERVACAO
COM=0; SEM=0; AMBIGUOS=0
CONCILIAR="$TRAB/conciliar.txt"; : > "$CONCILIAR"
LIBERAR="$TRAB/liberar.txt"; : > "$LIBERAR"
while IFS='|' read -r pedido item chave ref; do
  [ -n "$pedido" ] || continue
  # Exige referencia E ambiente E item. Ver o cabecalho: a referencia nao tem nem um nem o outro.
  achado="$(awk -F'|' -v r="$ref" -v a="$NOME" -v it="$item" '$2==r && $3==a && $4==it {print $1; exit}' "$INDICE")"
  if [ -n "$achado" ]; then
    printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "$achado" "JA EXISTE - caso de conciliacao, nao de reenvio"
    printf '%s|%s|%s|%s\n' "$pedido" "$item" "$chave" "$achado" >> "$CONCILIAR"
    COM=$((COM+1))
  else
    # NAO ACHOU COM OS TRES, E O MOTIVO MUDA O QUE SE PODE FAZER. Sao tres saidas diferentes, e
    # confundi-las foi o risco que esta versao do script quase introduziu:
    #
    #   1009 VAZIO: existe protocolo do pedido neste ambiente, mas ele NAO DIZ de qual item e.
    #     Isto NAO e ausencia. Contar como "nao achado" seria autorizar um reenvio que duplica -
    #     trocar a ambiguidade antiga por um falso negativo, que e pior, porque o falso negativo
    #     tem cara de resposta. Vai para um balde proprio e sai do calculo de ausencia.
    #   item DIFERENTE e preenchido: o protocolo e de outro item do mesmo pedido. Ausencia real
    #     para esta linha.
    #   ambiente DIFERENTE: de outro ambiente. Ausencia real para esta linha.
    sem_item="$(awk -F'|' -v r="$ref" -v a="$NOME" '$2==r && $3==a && $4=="" {print $1; exit}' "$INDICE")"
    outro_item="$(awk -F'|' -v r="$ref" -v a="$NOME" -v it="$item" '$2==r && $3==a && $4!="" && $4!=it {print "item "$4" (id "$1")"; exit}' "$INDICE")"
    outro_amb="$(awk -F'|' -v r="$ref" -v a="$NOME" '$2==r && $3!=a {print $3; exit}' "$INDICE")"
    if [ -n "$sem_item" ]; then
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "?$sem_item" "EXISTE mas sem o campo 1009 - confira o item no Guardian"
      AMBIGUOS=$((AMBIGUOS+1))
    elif [ -n "$outro_item" ]; then
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "-" "o protocolo do pedido e de $outro_item - nao desta linha"
      printf '%s|%s|%s
' "$pedido" "$item" "$chave" >> "$LIBERAR"; SEM=$((SEM+1))
    elif [ -n "$outro_amb" ]; then
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "-" "existe, mas com ambiente $outro_amb - nao desta linha"
      printf '%s|%s|%s
' "$pedido" "$item" "$chave" >> "$LIBERAR"; SEM=$((SEM+1))
    else
      printf '   %-12s %-5s %-14s %-9s %s\n' "$pedido" "$item" "$ref" "-" "nao achado na faixa varrida"
      printf '%s|%s|%s
' "$pedido" "$item" "$chave" >> "$LIBERAR"; SEM=$((SEM+1))
    fi
  fi
done <<EOF
$PRESOS
EOF

echo
echo "=============================================================="
echo " RESUMO: $COM com protocolo, $SEM sem protocolo, $AMBIGUOS sem o campo do item"
echo "=============================================================="
echo

if [ "$COM" != 0 ]; then
  # SEGUNDA DEFESA: nenhum protocolo pode servir duas linhas.
  #
  # O casamento ja exige item, entao isto nao deveria disparar. Mas um protocolo antigo pode nao
  # trazer o campo 1009, e aí duas linhas do mesmo pedido voltariam a casar com o mesmo id - foi
  # o que aconteceu na primeira corrida, com o 145 no item 10 e no item 20 do 4500000013. O
  # protocolo_id e UNIQUE no banco, logo a segunda gravacao falharia de todo jeito; aqui o aviso
  # vem ANTES, e com o nome das linhas envolvidas.
  DUPLOS="$(cut -d'|' -f4 "$CONCILIAR" | sort | uniq -d)"
  if [ -n "$DUPLOS" ]; then
    echo "PARE. O MESMO PROTOCOLO CASOU COM MAIS DE UMA LINHA, e isso nao pode ser conciliado:"
    echo
    for p in $DUPLOS; do
      echo "   protocolo $p aparece em:"
      awk -F'|' -v p="$p" '$4==p {print "      pedido "$1" item "$2"  (chave "$3")"}' "$CONCILIAR"
    done
    echo
    echo "   Provavel causa: esses protocolos nao trazem o campo adicional 1009 (item), entao o"
    echo "   casamento caiu para pedido+ambiente. Confira no Guardian a qual item cada um pertence"
    echo "   antes de gravar qualquer um deles. O protocolo_id e UNIQUE: gravar o mesmo id em duas"
    echo "   linhas falharia na segunda, no meio da conciliacao."
    echo
  fi
  echo "AS QUE JA TEM PROTOCOLO nao se resolvem apagando a linha: apagar manda o pedido de novo e"
  echo "cria um SEGUNDO protocolo. Elas sao caso de CONCILIACAO - gravar o id que ja existe:"
  echo
  echo "   Uma execucao por linha, e o conciliar CONFERE o protocolo no Guardian antes de gravar -"
  echo "   referencia, ambiente (1006) e item (1009) -, entao um id trocado aqui nao vira registro"
  echo "   errado. Rode primeiro com 'conferir', que nao altera nada."
  echo
  while IFS='|' read -r pedido item chave proto; do
    echo "  sudo bash ~/conciliar-preso-mm-qas.sh conferir AMB=$NOME PEDIDO=$pedido ITEM=$item PROTOCOLO=$proto"
  done < "$CONCILIAR"
  echo
fi

if [ "$SEM" != 0 ]; then
  echo "AS SEM PROTOCOLO: a ausencia so e conclusiva se as TRES condicoes abaixo valerem."
  echo
  if [ "$QF" != 0 ]; then
    echo "   [NAO] houve $QF leitura(s) nao conclusiva(s) - algum protocolo pode ter escapado"
  else
    echo "   [ok ] nenhuma leitura falhou"
  fi
  if [ "$AMBIGUOS" != 0 ]; then
    echo "   [NAO] ha $AMBIGUOS linha(s) com protocolo sem o campo 1009 - resolva-as primeiro"
  else
    echo "   [ok ] nenhuma linha ficou ambigua pelo item"
  fi
  if [ "$MAIOR" = "$ID_ATE" ]; then
    echo "   [NAO] o maior id com resposta e o TETO da faixa ($ID_ATE): pode haver mais acima."
    echo "          Repita com ID_ATE maior, ex.: ID_ATE=$((ID_ATE * 2))"
  else
    echo "   [ok ] o maior id com resposta ($MAIOR) esta abaixo do teto ($ID_ATE): a faixa cobriu tudo"
  fi
  echo
  if [ "$QF" = 0 ] && [ "$AMBIGUOS" = 0 ] && [ "$MAIOR" != "$ID_ATE" ]; then
    # QUEM IMPRIME O COMANDO E QUEM TEM A PROVA, e a prova e desta varredura.
    #
    # O texto daqui mandava usar o triar-presos-mm-qas.sh, e isso estava ERRADO: a triagem
    # classifica por existencia de CADASTRO, e uma linha pode ter emissor e material confirmados
    # (ou seja, cair no balde "conferir no Guardian" dela) e ainda assim nao ter protocolo nenhum.
    # Foi o caso dos pedidos 4500000030 e 4500000031 em 30/11/2026: a triagem nao os listava como
    # liberaveis, e quem provou a ausencia deles foram as tres condicoes acima.
    echo "   Os tres [ok]: a ausencia e conclusiva, e estas linhas sao liberaveis. Apagar devolve o"
    echo "   pedido ao ciclo, e agora o ciclo grava o desfecho. Um comando por pedido - a clausula"
    echo "   repete a assinatura inteira, para nao atingir linha que tenha mudado no meio:"
    echo
    while IFS='|' read -r pedido item chave; do
      echo "  sudo -u postgres psql -p 5433 -d $BANCO -c \"delete from fugates.protocolo_mm_pedido_compra where chave_natural='$chave' and estado='INDETERMINADO' and http_status is null and protocolo_id is null and mensagem_segura like 'Reservado antes do POST%'\""
    done < "$LIBERAR"
    echo
  else
    echo "   Enquanto houver um [NAO] acima, a ausencia NAO e conclusiva e eu nao imprimo comando de"
    echo "   liberacao. Resolva o que esta marcado e rode de novo."
    echo
  fi
fi
echo "Nada foi alterado."
