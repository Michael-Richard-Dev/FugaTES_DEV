#!/usr/bin/env bash
# ACRESCENTA "Application Name" A CADEIA DE CONEXAO DO MOTOR DE ACM DO DEV110.
#
# Para que serve: o nome aparece em pg_stat_activity, e com quatro servicos e tres ambientes no
# mesmo cluster, "quem e esta conexao?" hoje se responde por eliminacao. O QAS120 ja declara
# "FugaTES.ACM.QAS120"; o DEV110 nao declara nada. E observabilidade, nao comportamento.
#
# POR QUE ELE EDITA O ARQUIVO ORIGINAL, e nao acrescenta um override no ultimo EnvironmentFile
# como o passo 2 fez. Porque cadeia de conexao NAO PODE EXISTIR EM DUAS COPIAS.
#
# EnvironmentFile acumula e o ultimo vence por chave. Se eu copiasse a cadeia inteira para um
# arquivo que carrega depois, so para acrescentar o nome, qualquer mudanca futura de banco, papel
# ou passfile no arquivo ORIGINAL seria silenciosamente sobrescrita pela copia velha - com
# credencial valida, sem erro nenhum, apontando para o lugar errado. E exatamente o defeito que
# custou mais tempo neste projeto: a mesma regra em duas copias, corrigida numa so.
#
# Entao: UMA linha, no UNICO arquivo que define a chave. E se mais de um arquivo a definir, o
# script PARA - escolher um seria sorteio.
#
# ISTO E PRODUCAO. O conferir nao altera nada. A conferencia do instalar nao e "o motor subiu": e
# um CICLO COMPLETO no journal, porque cadeia de conexao malformada derruba a conexao e nao
# necessariamente a partida.
#
# Uso:  sudo bash nomear-conexao-acm-dev.sh conferir
#       sudo bash nomear-conexao-acm-dev.sh instalar
#       sudo bash nomear-conexao-acm-dev.sh reverter
set -euo pipefail

MODO=${1:-}
SERVICO=fugates-acm-motor-dev
CHAVE=ConnectionStrings__FugaTES
NOME_APP=${NOME_APP:-FugaTES.ACM.DEV110}
SELO=$(date -u +%Y%m%d_%H%M%SZ)

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter"; exit 1 ;; esac

efetivo() { systemctl show -p "$1" --value "$SERVICO" 2>/dev/null; }

# Esconde senha e passfile ao imprimir. A cadeia do DEV110 nao tem senha embutida (usa passfile),
# mas imprimir cadeia de conexao sem mascara e habito ruim e um dia a cadeia muda.
mascarar() { sed -E 's/(Password=)[^;]*/\1OMITIDO/gI'; }

# ONDE A CHAVE E DEFINIDA HOJE. Percorre os EnvironmentFile na ordem de carga e coleta TODOS os
# arquivos que a declaram - nao o primeiro, nem o ultimo.
ARQUIVOS=()
while IFS= read -r linha; do
  f="${linha%% (ignore_errors=*}"
  case "$f" in /*) ;; *) continue ;; esac
  [ -f "$f" ] || continue
  grep -qE "^$CHAVE=" "$f" && ARQUIVOS+=("$f")
done < <(efetivo EnvironmentFiles | tr ' ' '\n' | grep -v '^$')

echo "=============================================================="
echo " CADEIA DE CONEXAO DO $SERVICO   (producao)"
echo "=============================================================="
echo "   estado ............. $(systemctl is-active "$SERVICO" 2>/dev/null || true)"
if [ "${#ARQUIVOS[@]}" -eq 0 ]; then
  echo "BLOCKED: nenhum EnvironmentFile define $CHAVE. Nada a fazer aqui."
  exit 1
fi
if [ "${#ARQUIVOS[@]}" -gt 1 ]; then
  echo "BLOCKED: $CHAVE e definida em MAIS DE UM arquivo, e o ultimo vence:"
  printf '     %s\n' "${ARQUIVOS[@]}"
  echo "         Escolher um seria sorteio. Resolva a duplicata antes - ela ja e um defeito por si."
  exit 1
fi
ARQ="${ARQUIVOS[0]}"
ATUAL=$(grep -E "^$CHAVE=" "$ARQ" | tail -1)
VALOR="${ATUAL#$CHAVE=}"
echo "   definida em ........ $ARQ   (o unico arquivo que a declara)"
echo "   valor hoje ......... $(printf '%s' "$VALOR" | mascarar)"

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO=$(ls -1t "$ARQ".bak.appname.* 2>/dev/null | head -1 || true)
  test -n "$ULTIMO" || { echo "BLOCKED: nenhum backup .bak.appname.* de $ARQ. Este script so reverte o que ele mesmo escreveu."; exit 1; }
  cat "$ULTIMO" > "$ARQ"
  systemctl restart "$SERVICO"
  sleep 10
  echo "-- restaurado de $ULTIMO"
  echo "-- valor agora: $(grep -E "^$CHAVE=" "$ARQ" | tail -1 | mascarar)"
  systemctl is-active --quiet "$SERVICO" && echo "-- motor ATIVO" || { echo "   BLOCKED: o motor nao subiu apos reverter."; exit 1; }
  exit 0
fi

case "$VALOR" in
  *"Application Name"*)
    echo
    echo "A cadeia JA declara Application Name. Nada a fazer."
    exit 0 ;;
esac

# Monta o valor novo em BASH, e nao com sed: a cadeia tem "/", "=" e ";", que viram armadilha de
# quoting em expressao de substituicao. Tira um ";" final para nao gerar ";;".
BASE="${VALOR%;}"
NOVO="$BASE;Application Name=$NOME_APP"

echo
echo "=== o que sera feito ==="
echo "   arquivo ............ $ARQ"
echo "   linha nova ......... $(printf '%s=%s' "$CHAVE" "$NOVO" | mascarar)"
echo "   backup ............. $ARQ.bak.appname.$SELO"
echo "   nenhuma outra chave e tocada, e nenhum outro arquivo e aberto para escrita"

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado. Se o acima estiver certo:  sudo bash $0 instalar"
  exit 0
fi

# ---------------------------------------------------------------- instalar
echo
echo "=== instalando ==="
cp -a "$ARQ" "$ARQ.bak.appname.$SELO"
echo "-- backup: $ARQ.bak.appname.$SELO"

# Reescreve a linha sem sed, preservando todas as outras exatamente como estao. "cat >" no final,
# e nao "mv": mv trocaria o inode e levaria dono e modo do temporario.
TMP=$(mktemp); chmod 600 "$TMP"
TROCAS=0
while IFS= read -r l || [ -n "$l" ]; do
  if [ "${l#$CHAVE=}" != "$l" ]; then
    printf '%s=%s\n' "$CHAVE" "$NOVO"
    TROCAS=$((TROCAS+1))
  else
    printf '%s\n' "$l"
  fi
done < "$ARQ" > "$TMP"
if [ "$TROCAS" != 1 ]; then
  echo "   BLOCKED: esperava trocar 1 linha e troquei $TROCAS. Nada foi gravado."
  rm -f "$TMP"; exit 1
fi
cat "$TMP" > "$ARQ"; rm -f "$TMP"
echo "-- linha reescrita (1 troca); dono e modo preservados: $(stat -c '%U:%G %a' "$ARQ")"

restaurar() {
  cat "$ARQ.bak.appname.$SELO" > "$ARQ"
  systemctl restart "$SERVICO" || true
  echo "   Revertido: cadeia restaurada e motor reiniciado."
}

systemctl restart "$SERVICO"
sleep 10

if ! systemctl is-active --quiet "$SERVICO"; then
  echo "   BLOCKED: o motor nao subiu. Ultimas linhas:"
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | tail -12 | sed 's/^/     /'
  restaurar; exit 1
fi

# A CONFERENCIA E UM CICLO COMPLETO, e nao "esta ativo".
#
# Cadeia de conexao malformada ou apontando para lugar errado nao necessariamente derruba a
# PARTIDA: o motor sobe e falha ao abrir a conexao, ciclo por ciclo. O que prova que a cadeia
# serve e um CYCLE_END no journal depois do reinicio.
echo "-- esperando um ciclo completo (ate 40s)..."
OK=0
for _ in 1 2 3 4 5 6 7 8; do
  if journalctl -u "$SERVICO" --since "-1 min" --no-pager -q 2>/dev/null | grep -q 'CYCLE_END'; then OK=1; break; fi
  sleep 5
done
if [ "$OK" != 1 ]; then
  echo "   BLOCKED: nenhum CYCLE_END no journal depois do reinicio - a conexao pode nao estar abrindo."
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null \
    | grep -iE "exception|fail|erro|refused|authentication|password|timeout" | tail -10 | sed 's/^/     /'
  restaurar; exit 1
fi
echo "-- ciclo completo no journal  OK  (a conexao abre)"

PID=$(efetivo MainPID)
if [ -n "$PID" ] && [ "$PID" != 0 ]; then
  tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null | grep -qF "Application Name=$NOME_APP" \
    && echo "-- o processo (pid $PID) recebeu a cadeia com o nome  OK" \
    || { echo "   BLOCKED: a cadeia do processo nao tem o nome. Outro arquivo venceu por chave."; restaurar; exit 1; }
fi

echo
echo "=============================================================="
echo " PRONTO. SO OBSERVABILIDADE MUDOU."
echo "=============================================================="
echo "  A conexao do motor passa a se identificar como \"$NOME_APP\". Confira no cluster:"
echo "     sudo -u postgres psql -p 5433 -tAc \"select application_name, count(*) from pg_stat_activity where application_name <> '' group by 1 order by 1\""
echo
echo "  Para desfazer:  sudo bash $0 reverter"
