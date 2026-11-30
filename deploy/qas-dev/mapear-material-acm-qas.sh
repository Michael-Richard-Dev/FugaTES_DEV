#!/usr/bin/env bash
# ACRESCENTA UM MAPEAMENTO DE MATERIAL APROVADO AO MOTOR DE ACM DE UM AMBIENTE DE QUALIDADE.
#
# GEMEO DO mapear-parceiro-acm-qas.sh, e existe porque aquele NAO cobre material: ele escreve
# ApprovedPartnerMappings e so. O motor exige OS DOIS - parceiro e material -, na mesma volta e
# pela mesma funcao (AcmR57NormalPreparation.ResolverScopeMappings). Descobri a falta em
# 30/11/2026, com o primeiro contrato do QAS110 ja parado na guarda do parceiro: destravar o
# parceiro so troca R170_PARTNER_MAPPING_REQUIRED por R170_MATERIAL_MAPPING_REQUIRED.
#
# PARA QUE SERVE. Um contrato do SAP so sai para o Guardian se o material dele tiver, no ambiente,
# UMA entrada aprovada casando centro + material do SAP. Zero entradas barram por falta de
# aprovacao; DUAS barram por ambiguidade. Nos dois casos nada e enviado.
#
# AS DIFERENCAS EM RELACAO AO DO PARCEIRO, e nenhuma e cosmetica:
#
#   campo do SAP ....... SapMaterial, nao SapPartnerId
#   limite do codigo ... 30 caracteres, nao 20 (o motor compara code!.Length <= 30)
#   codigo repetido .... BLOQUEIA, mas com escape. Ver a guarda 3.
#
# A GUARDA 3 E O UNICO LUGAR ONDE EU DIVIRJO DO SCRIPT DO PARCEIRO, de proposito. La, um codigo de
# emissor que ja pertence a outro parceiro e SEMPRE erro: um emissor e de um parceiro. Aqui, dois
# materiais do SAP podem legitimamente apontar para o MESMO item do Guardian - acontece quando o
# SAP separa o que o Guardian nao separa. Entao o bloqueio continua (e a unica pista mecanica de
# digito errado), mas com saida declarada: CODIGO_REPETIDO_APROVADO=1. Quem passa isso esta
# afirmando que conferiu no Guardian que os dois materiais sao o mesmo item - nao e um "-f".
#
# O QUE ESTE SCRIPT NAO DERIVA: o codigo do material no Guardian. Como o emissor do parceiro, ele
# e LIDO NO GUARDIAN. Deriva-lo do numero do SAP por semelhanca aponta o contrato para o item
# errado, e o Guardian ACEITA, porque os dois codigos existem.
#
# Uso:  sudo bash mapear-material-acm-qas.sh conferir AMB=QAS110 \
#            MATERIAL=000000000007000000 CODIGO=<o do Guardian> CENTRO=3011 EVIDENCIA=QAS110-ACM-20261130
#       sudo bash mapear-material-acm-qas.sh instalar  AMB=QAS110 ...as mesmas...
#       sudo bash mapear-material-acm-qas.sh reverter  AMB=QAS110

set -euo pipefail

# AMB como ARGUMENTO tambem, pela mesma razao dos outros: com env_reset o sudo descarta variavel
# nao permitida, e se ela nao atravessar o script trabalha no ambiente errado em SILENCIO.
AMB="${AMB:-}"
MATERIAL=""; CODIGO=""; CENTRO=""; EVIDENCIA=""
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*)       AMB="${_a#AMB=}" ;;
    MATERIAL=*)  MATERIAL="${_a#MATERIAL=}" ;;
    CODIGO=*)    CODIGO="${_a#CODIGO=}" ;;
    CENTRO=*)    CENTRO="${_a#CENTRO=}" ;;
    EVIDENCIA=*) EVIDENCIA="${_a#EVIDENCIA=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}
MODO=${1:-}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA, que define o ambiente. Sem ele eu nao sei em qual motor escrever." >&2; exit 1; }
[ -n "$AMB" ] || { echo "Informe AMB=QAS110, QAS120 ou QAS130. Sem isso eu nao adivinho o ambiente." >&2; exit 1; }
. "$TABELA"

SERVICO="$UNIDADE_ACM"
SELO=$(date -u +%Y%m%d_%H%M%SZ)
PREFIXO=AcmR57__Normal__ApprovedMaterialMappings
# Fonte da verdade: CentrosAcm.Permitidos, em src/FugaTES.Aplicacao/Configuracao/CentrosAcm.cs.
# Se aquela lista mudar e esta nao, o script recusa um centro valido - falha RUIDOSA, que e o lado
# certo de errar. O inverso daria R170_SCOPE_INVALID no motor.
CENTROS_OK=(3011 3008)
# O motor compara GuardianCode!.Length <= 30 para material. Para parceiro sao 20; sao limites
# diferentes no mesmo arquivo de codigo, e trocar um pelo outro recusa um codigo valido.
LIMITE_CODIGO=30

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter AMB=... [MATERIAL=... CODIGO=... CENTRO=... EVIDENCIA=...]"; exit 1 ;; esac

efetivo() { systemctl show -p "$1" --value "$SERVICO" 2>/dev/null; }

echo "=============================================================="
echo " MAPEAMENTO DE MATERIAL - MOTOR DE ACM DO $NOME"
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
  grep -qE "^${PREFIXO}__0__SapMaterial=" "$f" && ARQUIVOS+=("$f")
done < <(efetivo EnvironmentFiles | tr ' ' '\n' | grep -v '^$')

if [ "${#ARQUIVOS[@]}" -eq 0 ]; then
  echo "BLOCKED: nenhum EnvironmentFile do $SERVICO declara ${PREFIXO}__0__SapMaterial."
  echo "         Eu esperava a lista existente para acrescentar ao lado dela. Arquivos lidos:"
  printf '     %s\n' ${ORDEM[@]+"${ORDEM[@]}"}
  exit 1
fi
if [ "${#ARQUIVOS[@]}" -gt 1 ]; then
  echo "BLOCKED: a lista de materiais e declarada em MAIS DE UM arquivo, e o ultimo vence:"
  printf '     %s\n' "${ARQUIVOS[@]}"
  echo "         Escolher um seria sorteio. Resolva a duplicata antes - ela ja e um defeito por si."
  exit 1
fi
ARQ="${ARQUIVOS[0]}"
echo "   lista mora em ...... $ARQ   (o unico arquivo que a declara)"

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ULTIMO=$(ls -1t "$ARQ".bak.material.* 2>/dev/null | head -1 || true)
  test -n "$ULTIMO" || { echo "BLOCKED: nenhum backup .bak.material.* de $ARQ. Este script so reverte o que ele mesmo escreveu."; exit 1; }
  cat "$ULTIMO" > "$ARQ"
  systemctl restart "$SERVICO"
  sleep 8
  echo "-- restaurado de $ULTIMO"
  echo "-- materiais agora: $(grep -cE "^${PREFIXO}__[0-9]+__SapMaterial=" "$ARQ" || true)"
  systemctl is-active --quiet "$SERVICO" && echo "-- motor ATIVO" || { echo "   BLOCKED: o motor nao subiu apos reverter."; exit 1; }
  exit 0
fi

# ---------------------------------------------------------------- os quatro valores
for par in MATERIAL CODIGO CENTRO EVIDENCIA; do
  [ -n "${!par}" ] || { echo "BLOCKED: falta $par=. Os quatro sao obrigatorios e nenhum tem padrao."; exit 1; }
done

# As MESMAS recusas de Proven(): vazio, espaco nas pontas, controle, e os marcadores de pendencia.
# Sem isto a chave entra no arquivo, o motor a descarta em silencio, e o sintoma e identico a
# "material nao mapeado" - uma tarde perdida procurando no lugar errado.
proven() {
  local v="$1"
  [ -n "$v" ] || return 1
  [ "$v" = "$(printf "%s" "$v" | tr -d "[:cntrl:]")" ] || return 1
  [ "$v" = "$(printf "%s" "$v" | sed -e "s/^[[:space:]]*//" -e "s/[[:space:]]*$//")" ] || return 1
  case "${v^^}" in PENDENTE|NOT_APPROVED|"NAO VALIDADO") return 1 ;; esac
  return 0
}
for par in MATERIAL CODIGO CENTRO EVIDENCIA; do
  proven "${!par}" || { echo "BLOCKED: $par=${!par} nao passaria no Proven() do motor (vazio, espaco nas pontas, controle ou marcador de pendencia)."; exit 1; }
done
[ "${#CODIGO}" -le "$LIMITE_CODIGO" ] || { echo "BLOCKED: CODIGO tem ${#CODIGO} caracteres; o motor so aceita ate $LIMITE_CODIGO para material."; exit 1; }

ok=0; for c in "${CENTROS_OK[@]}"; do [ "$CENTRO" = "$c" ] && ok=1; done
[ "$ok" = 1 ] || {
  echo "BLOCKED: CENTRO=$CENTRO nao esta em CentrosAcm.Permitidos (${CENTROS_OK[*]})."
  echo "         Com centro fora da lista o motor barra em R170_SCOPE_INVALID, antes do material."
  exit 1
}

# A EVIDENCIA TEM DE NOMEAR ESTE AMBIENTE. Ela e atestado de quem aprovou e contra o que a prova
# foi feita; uma que diga QAS120 dentro do QAS110 afirma aprovacao que ninguem deu ao QAS110.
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
    ${PREFIXO}__*__SapMaterial) i="${k#${PREFIXO}__}"; INDICES+=("${i%%__*}") ;;
  esac
done
MAIOR=-1
for i in ${INDICES[@]+"${INDICES[@]}"}; do [ "$i" -gt "$MAIOR" ] && MAIOR="$i"; done
NOVO=$((MAIOR + 1))
echo "   materiais hoje ..... ${#INDICES[@]}   (indices 0..$MAIOR)"

# QUANTOS DELES ESTAO DE FATO VALENDO. Num ambiente novo as entradas herdadas vem com
# EvidenceReference=NOT_APPROVED de proposito: elas existem na lista (o motor segue o mesmo caminho
# de codigo dos outros ambientes) e NENHUMA casa. Dizer isso aqui evita a leitura errada de
# "ja tem quatro materiais mapeados, por que esta barrando?".
VALENDO=0
for i in ${INDICES[@]+"${INDICES[@]}"}; do
  ev="${ATUAL[${PREFIXO}__${i}__EvidenceReference]:-}"
  proven "$ev" && VALENDO=$((VALENDO + 1))
done
echo "   com evidencia valida  $VALENDO   (as outras estao com marcador e nunca casam)"

# GUARDA 1: NENHUMA ENTRADA DEFINE Item HOJE, E A NOVA TAMBEM NAO VAI DEFINIR.
#
# O motor exige mapeamento.Item == snapshot.Item. O snapshot do contrato NAO TRAZ Item (o campo e
# opcional e sai do JSON quando nulo - o contrato 0000000049 do QAS110 chegou assim, com Item "?"
# no diagnostico), e nenhuma entrada dos ambientes define Item - entao o casamento hoje e
# null==null e funciona. Se alguem passar a definir Item, omiti-lo aqui faz a entrada nova NUNCA
# casar, com sintoma identico a "nao mapeado".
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

# GUARDA 2: O PAR (material, centro) NAO PODE JA EXISTIR COM EVIDENCIA VALIDA. Duas entradas
# casando barram tanto quanto zero - e com mensagem que parece a de falta de cadastro.
#
# Entrada com marcador NAO conta como duplicata: ela nunca casa, entao a nova nao cria ambiguidade.
# Mas e avisada, porque deixar as duas no arquivo confunde quem o ler depois.
DUP=(); INERTES=()
for i in ${INDICES[@]+"${INDICES[@]}"}; do
  [ "${ATUAL[${PREFIXO}__${i}__SapMaterial]:-}" = "$MATERIAL" ] || continue
  if [ "${ATUAL[${PREFIXO}__${i}__Centro]:-}" = "$CENTRO" ]; then
    if proven "${ATUAL[${PREFIXO}__${i}__EvidenceReference]:-}"; then
      DUP+=("indice $i: material $MATERIAL no centro $CENTRO -> codigo ${ATUAL[${PREFIXO}__${i}__GuardianCode]:-}")
    else
      INERTES+=("indice $i: mesmo par, mas evidencia ${ATUAL[${PREFIXO}__${i}__EvidenceReference]:-(vazia)} - nao casa")
    fi
  else
    echo "   NOTA: o material $MATERIAL ja existe no indice $i, mas no centro ${ATUAL[${PREFIXO}__${i}__Centro]:-}."
    echo "         Isso e normal e nao conflita: o casamento e por centro + material."
  fi
done
if [ "${#DUP[@]}" -gt 0 ]; then
  echo
  echo "BLOCKED: este par material+centro JA esta mapeado e valendo:"
  printf '     %s\n' "${DUP[@]}"
  echo "         Acrescentar criaria DUAS entradas casando, e duas barram igual a zero."
  exit 1
fi
if [ "${#INERTES[@]}" -gt 0 ]; then
  echo "   NOTA: ha entrada do mesmo par com marcador de pendencia, que nao casa:"
  printf '     %s\n' "${INERTES[@]}"
  echo "         A nova entra ao lado dela e e a que vai valer."
fi

# GUARDA 3: O CODIGO DO GUARDIAN JA PERTENCE A OUTRO MATERIAL?
#
# AQUI EU DIVIRJO DO SCRIPT DO PARCEIRO, e a razao esta no cabecalho: um emissor e de UM parceiro,
# sempre; ja dois materiais do SAP podem legitimamente ser o mesmo item no Guardian. Entao isto
# bloqueia - e a unica pista mecanica de digito errado -, mas com saida declarada.
ALHEIO=()
for i in ${INDICES[@]+"${INDICES[@]}"}; do
  [ "${ATUAL[${PREFIXO}__${i}__GuardianCode]:-}" = "$CODIGO" ] || continue
  [ "${ATUAL[${PREFIXO}__${i}__SapMaterial]:-}" = "$MATERIAL" ] && continue
  ALHEIO+=("indice $i: codigo $CODIGO ja e do material ${ATUAL[${PREFIXO}__${i}__SapMaterial]:-}, centro ${ATUAL[${PREFIXO}__${i}__Centro]:-}, evidencia ${ATUAL[${PREFIXO}__${i}__EvidenceReference]:-(vazia)}")
done
if [ "${#ALHEIO[@]}" -gt 0 ] && [ "${CODIGO_REPETIDO_APROVADO:-0}" != 1 ]; then
  echo
  echo "BLOCKED: o codigo informado JA esta em outro material:"
  printf '     %s\n' "${ALHEIO[@]}"
  echo
  echo "         Se for digito errado, confira no Guardian. Se os dois materiais do SAP forem"
  echo "         MESMO o mesmo item do Guardian - o que acontece quando o SAP separa o que o"
  echo "         Guardian nao separa -, repita a linha com CODIGO_REPETIDO_APROVADO=1 na frente."
  echo "         Passar isso e afirmar que voce conferiu lah, nao silenciar a guarda."
  exit 1
fi
if [ "${#ALHEIO[@]}" -gt 0 ]; then
  echo "   AVISO: codigo repetido ACEITO por CODIGO_REPETIDO_APROVADO=1:"
  printf '     %s\n' "${ALHEIO[@]}"
fi

# GUARDA 4: O INDICE ESCOLHIDO TEM DE ESTAR LIVRE EM TODOS OS ARQUIVOS. Se qualquer um dos cinco
# campos ja estiver definido, acrescentar substituiria mapeamento alheio em silencio.
OCUPADO=()
for c in SapMaterial GuardianCode Centro EvidenceReference Item; do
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
  "${PREFIXO}__${NOVO}__SapMaterial=$MATERIAL"
  "${PREFIXO}__${NOVO}__GuardianCode=$CODIGO"
  "${PREFIXO}__${NOVO}__Centro=$CENTRO"
  "${PREFIXO}__${NOVO}__EvidenceReference=$EVIDENCIA"
)
printf '   %s\n' "${LINHAS[@]}"
echo "   (sem Item, de proposito - ver a guarda 1 acima)"
echo
echo "=== o PROXIMO obstaculo deste ambiente, para voce nao ler como falha nova ==="
echo "   O PARCEIRO do contrato tambem precisa de entrada aprovada, pela MESMA funcao e na MESMA"
echo "   volta. Se ele ainda nao tem, o motor continua barrando - em"
echo "   R170_PARTNER_MAPPING_REQUIRED, que e avaliado ANTES do material:"
echo "      sudo bash $(dirname "$0")/mapear-parceiro-acm-qas.sh conferir AMB=$NOME ..."
ADOCAO="${ATUAL[AcmR57__Normal__ExistingContractAdoptionApproved]:-(nao definida)}"
echo
echo "   ExistingContractAdoptionApproved = $ADOCAO"
if [ "$ADOCAO" != true ]; then
  echo "   Com ela diferente de true, contrato que JA EXISTE no Guardian para em"
  echo "   R165U_EXISTING_CONTRACT_RECONCILIATION_REQUIRED depois que os dois mapeamentos"
  echo "   destravarem. Isso e a guarda funcionando, nao defeito - e decisao separada."
fi

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado. Se o acima estiver certo, repita a linha trocando conferir por instalar."
  exit 0
fi

# ---------------------------------------------------------------- instalar
echo
echo "=== instalando ==="
cp -a "$ARQ" "$ARQ.bak.material.$SELO"
echo "-- backup: $ARQ.bak.material.$SELO"

# Acrescenta com ">>", e nao com mktemp+mv: o append nao troca o inode, entao dono e modo do
# arquivo ficam como estao. Garante nova linha antes, caso o arquivo nao termine com uma.
[ -z "$(tail -c 1 "$ARQ")" ] || printf '\n' >> "$ARQ"
{
  echo "# Mapeamento de material acrescentado por mapear-material-acm-qas.sh em $SELO ($NOME)."
  printf '%s\n' "${LINHAS[@]}"
} >> "$ARQ"
echo "-- 4 chaves acrescentadas; dono e modo preservados: $(stat -c '%U:%G %a' "$ARQ")"

restaurar() {
  cat "$ARQ.bak.material.$SELO" > "$ARQ"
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
# journalctl morre de SIGPIPE, e o pipefail reprova a condicao mesmo com o texto encontrado.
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
  # errexit, ANTES do restaurar.
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | grep -iE "exception|fail|erro|refused|timeout" | tail -10 | sed 's/^/     /' || true
  restaurar; exit 1
fi
echo "-- ciclo completo no journal  OK"

echo
echo "=============================================================="
echo " PRONTO. O $NOME passa a aceitar o material $MATERIAL no centro $CENTRO."
echo "=============================================================="
echo "  O motor so para de barrar POR ISSO. Se o parceiro do contrato ainda nao estiver aprovado,"
echo "  a proxima volta barra nele - e o erro MUDA de codigo, nao desaparece."
echo
echo "  O que medir agora nao e o journal, e o EFEITO no contrato:"
echo "     sudo -u postgres psql -p 5433 -d $BANCO -x -c \"select status_funcional, etapa_funcional, erro_codigo, protocolo_guardian, numero_ticket_guardian, atualizado_em from fugates.projecao_resultado_fluxo_mvp order by atualizado_em desc limit 1;\""
echo
echo "  Para desfazer:  sudo bash $0 reverter AMB=$NOME"
