#!/usr/bin/env bash
# ACRESCENTA UM MAPEAMENTO DE PARCEIRO APROVADO AO MOTOR DE ACM DE UM AMBIENTE DE QUALIDADE.
#
# PARA QUE SERVE. Um contrato do SAP so sai para o Guardian se o parceiro dele tiver, no ambiente,
# UMA entrada aprovada casando centro + identificador do SAP. Zero entradas barram por falta de
# aprovacao; DUAS barram por ambiguidade. Nos dois casos nada e enviado, e o erro gravado e
# R170_PARTNER_MAPPING_REQUIRED na etapa R165U_PRE_SEND_BLOCKED. Ver
# AcmR57NormalPreparation.ResolverScopeMappings.
#
# POR QUE ELE EXISTE EM VEZ DE UM "nano no acm-motor.env". Porque o que e feito a mao num ambiente
# nao se replica: o instalador nao sabe que existe, e o proximo ambiente nasce sem aquilo. Isso ja
# nos custou a chave de adocao, a referencia do retorno Toledo, o bloco de ingresso privado e a
# rota longa do SAP - quatro vezes o mesmo defeito. Aqui, o mesmo script serve os dois QAS; o
# DEV110 tem o ligar-adocao-mapeamentos-dev.sh, que e a fonte de onde um ambiente novo herda os
# mapeamentos pelo instalar-acm-qas.sh.
#
# O QUE ESTE SCRIPT NAO PODE CONFERIR, E E HONESTO DIZER. O codigo de emissor vem do Guardian e
# NAO existe em nenhum outro ambiente para comparar. Um digito errado mapeia o parceiro para o
# emissor de OUTRO, e o Guardian aceita, porque os dois codigos existem - o estrago aparece
# semanas depois, num contrato lancado no fornecedor errado. Entao o valor e atestado do operador,
# lido do Guardian, e as guardas abaixo cobrem tudo o MENOS isso.
#
# Uso:  sudo bash mapear-parceiro-acm-qas.sh conferir AMB=QAS130 \
#            PARCEIRO=0020009136 EMISSOR=20009136 CENTRO=3011 EVIDENCIA=QAS130-ACM-2026-11-12
#       sudo bash mapear-parceiro-acm-qas.sh instalar  AMB=QAS130 ...as mesmas...
#       sudo bash mapear-parceiro-acm-qas.sh reverter  AMB=QAS130
set -euo pipefail

# AMB como ARGUMENTO tambem, pela mesma razao dos outros instaladores: com env_reset o sudo
# descarta variavel nao permitida, e se ela nao atravessar o script trabalha no QAS120 em SILENCIO.
AMB="${AMB:-}"
PARCEIRO=""; EMISSOR=""; CENTRO=""; EVIDENCIA=""
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*)       AMB="${_a#AMB=}" ;;
    PARCEIRO=*)  PARCEIRO="${_a#PARCEIRO=}" ;;
    EMISSOR=*)   EMISSOR="${_a#EMISSOR=}" ;;
    CENTRO=*)    CENTRO="${_a#CENTRO=}" ;;
    EVIDENCIA=*) EVIDENCIA="${_a#EVIDENCIA=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}
MODO=${1:-}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente. Sem ele eu nao sei em qual motor escrever." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS120 ou AMB=QAS130. Sem isso eu nao adivinho o ambiente." >&2; exit 1; }
. "$TABELA"

SERVICO="$UNIDADE_ACM"
SELO=$(date -u +%Y%m%d_%H%M%SZ)
PREFIXO=AcmR57__Normal__ApprovedPartnerMappings
# Fonte da verdade: CentrosAcm.Permitidos, em src/FugaTES.Aplicacao/Configuracao/CentrosAcm.cs.
# Se aquela lista mudar e esta nao, o script recusa um centro valido - falha RUIDOSA, que e o lado
# certo de errar. O inverso (aceitar centro que o codigo recusa) daria R170_SCOPE_INVALID no motor.
CENTROS_OK=(3011 3008)

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter AMB=... [PARCEIRO=... EMISSOR=... CENTRO=... EVIDENCIA=...]"; exit 1 ;; esac

efetivo() { systemctl show -p "$1" --value "$SERVICO" 2>/dev/null; }

echo "=============================================================="
echo " MAPEAMENTO DE PARCEIRO - MOTOR DE ACM DO $NOME"
echo "=============================================================="
echo "   servico ............ $SERVICO   ($(systemctl is-active "$SERVICO" 2>/dev/null || true))"

# ONDE A LISTA MORA HOJE. Percorre os EnvironmentFile na ordem de carga e coleta TODOS os arquivos
# que declaram o indice 0 da lista - nao o primeiro nem o ultimo. Se mais de um declarar, o ultimo
# venceria por chave e escrever em qualquer um deles seria sorteio.
ARQUIVOS=(); ORDEM=()
while IFS= read -r linha; do
  f="${linha%% (ignore_errors=*}"
  case "$f" in /*) ;; *) continue ;; esac
  [ -f "$f" ] || continue
  ORDEM+=("$f")
  grep -qE "^${PREFIXO}__0__SapPartnerId=" "$f" && ARQUIVOS+=("$f")
done < <(efetivo EnvironmentFiles | tr ' ' '\n' | grep -v '^$')

if [ "${#ARQUIVOS[@]}" -eq 0 ]; then
  echo "BLOCKED: nenhum EnvironmentFile do $SERVICO declara ${PREFIXO}__0__SapPartnerId."
  echo "         Eu esperava a lista existente para acrescentar ao lado dela. Arquivos lidos:"
  printf '     %s\n' ${ORDEM[@]+"${ORDEM[@]}"}
  exit 1
fi
if [ "${#ARQUIVOS[@]}" -gt 1 ]; then
  echo "BLOCKED: a lista de parceiros e declarada em MAIS DE UM arquivo, e o ultimo vence:"
  printf '     %s\n' "${ARQUIVOS[@]}"
  echo "         Escolher um seria sorteio. Resolva a duplicata antes - ela ja e um defeito por si."
  exit 1
fi
ARQ="${ARQUIVOS[0]}"
echo "   lista mora em ...... $ARQ   (o unico arquivo que a declara)"

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO=$(ls -1t "$ARQ".bak.parceiro.* 2>/dev/null | head -1 || true)
  test -n "$ULTIMO" || { echo "BLOCKED: nenhum backup .bak.parceiro.* de $ARQ. Este script so reverte o que ele mesmo escreveu."; exit 1; }
  cat "$ULTIMO" > "$ARQ"
  systemctl restart "$SERVICO"
  sleep 8
  echo "-- restaurado de $ULTIMO"
  echo "-- parceiros agora: $(grep -cE "^${PREFIXO}__[0-9]+__SapPartnerId=" "$ARQ" || true)"
  systemctl is-active --quiet "$SERVICO" && echo "-- motor ATIVO" || { echo "   BLOCKED: o motor nao subiu apos reverter."; exit 1; }
  exit 0
fi

# ---------------------------------------------------------------- os quatro valores
for par in PARCEIRO EMISSOR CENTRO EVIDENCIA; do
  [ -n "${!par}" ] || { echo "BLOCKED: falta $par=. Os quatro sao obrigatorios e nenhum tem padrao."; exit 1; }
done

# As MESMAS recusas de Proven(): vazio, espaco nas pontas, controle, e os marcadores de pendencia.
# Sem isto a chave entra no arquivo, o motor a descarta em silencio, e o sintoma e identico a
# "parceiro nao mapeado" - uma tarde perdida procurando no lugar errado.
proven() {
  local v="$1"
  [ -n "$v" ] || return 1
  [ "$v" = "$(printf "%s" "$v" | tr -d "[:cntrl:]")" ] || return 1
  [ "$v" = "$(printf "%s" "$v" | sed -e "s/^[[:space:]]*//" -e "s/[[:space:]]*$//")" ] || return 1
  case "${v^^}" in PENDENTE|NOT_APPROVED|"NAO VALIDADO") return 1 ;; esac
  return 0
}
for par in PARCEIRO EMISSOR CENTRO EVIDENCIA; do
  proven "${!par}" || { echo "BLOCKED: $par=${!par} nao passaria no Proven() do motor (vazio, espaco nas pontas, controle ou marcador de pendencia)."; exit 1; }
done
# GuardianCode tem limite de 20 para parceiro - o motor compara code!.Length <= 20.
[ "${#EMISSOR}" -le 20 ] || { echo "BLOCKED: EMISSOR tem ${#EMISSOR} caracteres; o motor so aceita ate 20."; exit 1; }

ok=0; for c in "${CENTROS_OK[@]}"; do [ "$CENTRO" = "$c" ] && ok=1; done
[ "$ok" = 1 ] || {
  echo "BLOCKED: CENTRO=$CENTRO nao esta em CentrosAcm.Permitidos (${CENTROS_OK[*]})."
  echo "         Com centro fora da lista o motor barra em R170_SCOPE_INVALID, antes do parceiro."
  exit 1
}

# A EVIDENCIA TEM DE NOMEAR ESTE AMBIENTE. Ela e atestado de quem aprovou e contra o que a prova
# foi feita; uma que diga QAS120 dentro do QAS130 afirma aprovacao que ninguem deu ao QAS130.
# Foi exatamente o defeito achado em 11/11/2026 na referencia do retorno Toledo, herdada do DEV110.
case "$EVIDENCIA" in
  *"$NOME"*) ;;
  *) echo "BLOCKED: a EVIDENCIA ($EVIDENCIA) nao nomeia o $NOME."
     echo "         Atestado que nomeia outro ambiente afirma aprovacao que este nao recebeu."
     exit 1 ;;
esac

# ---------------------------------------------------------------- o que ja existe
# O ambiente EFETIVO, e nao so este arquivo: a conferencia de duplicata tem de ver a lista como o
# motor a ve, somando todos os EnvironmentFile na ordem de carga (o ultimo vence por chave).
declare -A ATUAL=()
for f in ${ORDEM[@]+"${ORDEM[@]}"}; do
  while IFS= read -r l; do
    case "$l" in ""|"#"*) continue ;; esac
    ATUAL["${l%%=*}"]="${l#*=}"
  done < "$f"
done

INDICES=()
for k in "${!ATUAL[@]}"; do
  case "$k" in
    ${PREFIXO}__*__SapPartnerId) i="${k#${PREFIXO}__}"; INDICES+=("${i%%__*}") ;;
  esac
done
MAIOR=-1
for i in ${INDICES[@]+"${INDICES[@]}"}; do [ "$i" -gt "$MAIOR" ] && MAIOR="$i"; done
NOVO=$((MAIOR + 1))
echo "   parceiros hoje ..... ${#INDICES[@]}   (indices 0..$MAIOR)"

# GUARDA 1: NENHUMA ENTRADA DEFINE Item HOJE, E A NOVA TAMBEM NAO VAI DEFINIR.
#
# O motor exige mapeamento.Item == snapshot.Item. O snapshot do contrato NAO TRAZ Item (o campo e
# opcional e sai do JSON quando nulo), e nenhuma entrada dos tres ambientes define Item - entao o
# casamento hoje e null==null e funciona. Se alguem passar a definir Item, omiti-lo aqui faz a
# entrada nova NUNCA casar, com sintoma identico a "nao mapeado". Entao: se existir Item na lista,
# este script para, porque a convencao mudou e a decisao nao e dele.
COM_ITEM=()
for k in "${!ATUAL[@]}"; do
  case "$k" in ${PREFIXO}__*__Item) COM_ITEM+=("$k=${ATUAL[$k]}") ;; esac
done
if [ "${#COM_ITEM[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: ha entradas que definem Item, e eu nao gravo Item:"
  printf '     %s\n' "${COM_ITEM[@]}"
  echo "         A convencao mudou desde que este script foi escrito. Decida o Item da entrada nova."
  exit 1
fi

# GUARDA 2: O PAR (parceiro, centro) NAO PODE JA EXISTIR. Duas entradas casando barram tanto
# quanto zero - e com uma mensagem que parece a de falta de cadastro, que e o pior dos mundos.
DUP=()
for i in ${INDICES[@]+"${INDICES[@]}"}; do
  [ "${ATUAL[${PREFIXO}__${i}__SapPartnerId]:-}" = "$PARCEIRO" ] || continue
  if [ "${ATUAL[${PREFIXO}__${i}__Centro]:-}" = "$CENTRO" ]; then
    DUP+=("indice $i: parceiro $PARCEIRO no centro $CENTRO -> emissor ${ATUAL[${PREFIXO}__${i}__GuardianCode]:-}")
  else
    echo "   NOTA: o parceiro $PARCEIRO ja existe no indice $i, mas no centro ${ATUAL[${PREFIXO}__${i}__Centro]:-}."
    echo "         Isso e normal e nao conflita: o casamento e por centro + parceiro."
  fi
done
if [ "${#DUP[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: este par parceiro+centro JA esta mapeado:"
  printf '     %s\n' "${DUP[@]}"
  echo "         Acrescentar criaria DUAS entradas casando, e duas barram igual a zero."
  exit 1
fi

# GUARDA 3: O CODIGO DE EMISSOR NAO PODE PERTENCER A OUTRO PARCEIRO. E a unica forma mecanica de
# pegar o digito errado: se o numero digitado ja e de outro parceiro, isto nao e cadastro novo, e
# um parceiro apontado para o emissor alheio - o estrago que nenhuma revisao minha pega.
ALHEIO=()
for i in ${INDICES[@]+"${INDICES[@]}"}; do
  [ "${ATUAL[${PREFIXO}__${i}__GuardianCode]:-}" = "$EMISSOR" ] || continue
  [ "${ATUAL[${PREFIXO}__${i}__SapPartnerId]:-}" = "$PARCEIRO" ] && continue
  ALHEIO+=("indice $i: emissor $EMISSOR ja e do parceiro ${ATUAL[${PREFIXO}__${i}__SapPartnerId]:-}, centro ${ATUAL[${PREFIXO}__${i}__Centro]:-}")
done
if [ "${#ALHEIO[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: o emissor informado JA pertence a outro parceiro:"
  printf '     %s\n' "${ALHEIO[@]}"
  echo "         Confira o codigo no Guardian. Nada foi alterado."
  exit 1
fi

# GUARDA 4: O INDICE ESCOLHIDO TEM DE ESTAR LIVRE EM TODOS OS ARQUIVOS. Se qualquer um dos cinco
# campos ja estiver definido, acrescentar substituiria mapeamento alheio em silencio.
OCUPADO=()
for c in SapPartnerId GuardianCode Centro EvidenceReference Item; do
  k="${PREFIXO}__${NOVO}__${c}"
  [ -n "${ATUAL[$k]:-}" ] && OCUPADO+=("$k=${ATUAL[$k]}")
done
if [ "${#OCUPADO[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: o indice $NOVO nao esta livre:"
  printf '     %s\n' "${OCUPADO[@]}"
  exit 1
fi

echo "   todas as guardas passaram  OK"

echo
echo "=== o que sera acrescentado ao fim de $ARQ ==="
LINHAS=(
  "${PREFIXO}__${NOVO}__SapPartnerId=$PARCEIRO"
  "${PREFIXO}__${NOVO}__GuardianCode=$EMISSOR"
  "${PREFIXO}__${NOVO}__Centro=$CENTRO"
  "${PREFIXO}__${NOVO}__EvidenceReference=$EVIDENCIA"
)
printf '   %s\n' "${LINHAS[@]}"
echo "   (sem Item, de proposito - ver a guarda 1 acima)"
echo
echo "=== o PROXIMO obstaculo deste ambiente, para voce nao ler como falha nova ==="
ADOCAO="${ATUAL[AcmR57__Normal__ExistingContractAdoptionApproved]:-(nao definida)}"
echo "   ExistingContractAdoptionApproved = $ADOCAO"
if [ "$ADOCAO" != true ]; then
  echo "   Com ela diferente de true, contrato que JA EXISTE no Guardian para em"
  echo "   R165U_EXISTING_CONTRACT_RECONCILIATION_REQUIRED depois que o parceiro destravar."
  echo "   Isso e a guarda funcionando, nao defeito - e decisao separada, nao entra aqui."
fi

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado. Se o acima estiver certo, repita a linha trocando conferir por instalar."
  exit 0
fi

# ---------------------------------------------------------------- instalar
echo
echo "=== instalando ==="
cp -a "$ARQ" "$ARQ.bak.parceiro.$SELO"
echo "-- backup: $ARQ.bak.parceiro.$SELO"

# Acrescenta com ">>", e nao com mktemp+mv: o append nao troca o inode, entao dono e modo do
# arquivo ficam como estao. Garante nova linha antes, caso o arquivo nao termine com uma.
[ -z "$(tail -c 1 "$ARQ")" ] || printf '\n' >> "$ARQ"
{
  echo "# Mapeamento de parceiro acrescentado por mapear-parceiro-acm-qas.sh em $SELO ($NOME)."
  printf '%s\n' "${LINHAS[@]}"
} >> "$ARQ"
echo "-- 4 chaves acrescentadas; dono e modo preservados: $(stat -c '%U:%G %a' "$ARQ")"

restaurar() {
  cat "$ARQ.bak.parceiro.$SELO" > "$ARQ"
  systemctl restart "$SERVICO" || true
  echo "   Revertido: arquivo restaurado e motor reiniciado."
}

systemctl restart "$SERVICO"
sleep 8

if ! systemctl is-active --quiet "$SERVICO"; then
  echo "   BLOCKED: o motor nao subiu. Ultimas linhas:"
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | tail -12 | sed 's/^/     /' || true
  restaurar; exit 1
fi

# A CONFERENCIA E NO AMBIENTE DO PROCESSO, e nao no arquivo: o arquivo pode estar certo e outro
# EnvironmentFile vencer por chave. /proc/<pid>/environ e o que o processo recebeu ao nascer.
PID=$(efetivo MainPID)
if [ -z "$PID" ] || [ "$PID" = 0 ]; then
  echo "   BLOCKED: nao consegui o MainPID para conferir o ambiente do processo."
  restaurar; exit 1
fi
AMBIENTE=$(tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null || true)
FALTOU=()
for l in "${LINHAS[@]}"; do
  case "$AMBIENTE" in *"$l"*) ;; *) FALTOU+=("$l") ;; esac
done
if [ "${#FALTOU[@]}" -gt 0 ]; then
  echo "   BLOCKED: estas chaves NAO chegaram ao processo (pid $PID) - outro arquivo venceu por chave:"
  printf '     %s\n' "${FALTOU[@]}"
  restaurar; exit 1
fi
echo "-- as 4 chaves estao no ambiente do processo (pid $PID)  OK"

# UM CICLO COMPLETO, e nao "esta ativo": chave malformada nao derruba a partida, derruba o ciclo.
#
# SEM PIPE NA CONDICAO, de proposito. Em 12/11/2026 um journalctl com pipe para grep -q CYCLE_END,
# com pipefail ligado, deu FALSO NEGATIVO: o grep fecha o pipe ao achar a primeira linha, o
# journalctl morre de SIGPIPE, e o pipefail reprova a condicao mesmo com o texto encontrado. O
# script reverteu um passo que tinha dado certo. Aqui o journal vai para uma variavel e o teste
# e um case, que nao tem pipe.
echo "-- esperando um ciclo completo (ate 40s)..."
OK=0
for _ in 1 2 3 4 5 6 7 8; do
  DIARIO=$(journalctl -u "$SERVICO" --since "-1 min" --no-pager -q 2>/dev/null || true)
  case "$DIARIO" in *CYCLE_END*) OK=1; break ;; esac
  sleep 5
done
if [ "$OK" != 1 ]; then
  echo "   BLOCKED: nenhum CYCLE_END no journal depois do reinicio."
  # "|| true" no fim da cadeia INTEIRA: sem ele, um grep sem casamento aborta o script aqui, com
  # errexit, ANTES do restaurar - foi o que deixou o DEV110 alterado e sem reverter em 12/11/2026.
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | grep -iE "exception|fail|erro|refused|timeout" | tail -10 | sed 's/^/     /' || true
  restaurar; exit 1
fi
echo "-- ciclo completo no journal  OK"

echo
echo "=============================================================="
echo " PRONTO. O $NOME passa a aceitar o parceiro $PARCEIRO no centro $CENTRO."
echo "=============================================================="
echo "  O motor so para de barrar POR ISSO. O contrato segue para o obstaculo seguinte, que pode"
echo "  ser adocao de contrato preexistente - veja a linha ExistingContractAdoptionApproved acima."
echo
echo "  O que medir agora nao e o journal, e o EFEITO no contrato:"
echo "     sudo -u postgres psql -p 5433 -d $BANCO -x -c \"select status_funcional, etapa_funcional, erro_codigo, protocolo_guardian, numero_ticket_guardian, atualizado_em from fugates.projecao_resultado_fluxo_mvp order by atualizado_em desc limit 1;\""
echo
echo "  Para desfazer:  sudo bash $0 reverter AMB=$NOME"
