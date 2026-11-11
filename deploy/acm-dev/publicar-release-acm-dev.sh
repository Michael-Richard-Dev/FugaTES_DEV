#!/usr/bin/env bash
# PUBLICA UM RELEASE DO MOTOR DE ACM NO DEV110 - e so o release, nada de ambiente.
#
# POR QUE ELE EXISTE. Os publicadores de ACM do DEV110 eram scripts de OCASIAO: um por mudanca
# (centros-20261104, corte-20261105, protocolo-20261105), cada um com o nome do release, a lista de
# marcas e a chave daquela mudanca cravados dentro. Publicar o release de 11/11/2026 exigiria um
# quarto script quase igual - e nenhum deles servia, porque cada um tambem ESCREVE a chave da sua
# propria mudanca.
#
# Este faz UMA coisa: troca o binario. O ambiente (chaves novas) e outro passo, com outro arquivo.
# Separar as duas coisas foi decisao do operador em 11/11/2026, e a razao e boa: binario novo nao
# alarga nada por si, e chave nova sem binario que a conheca nao faz nada. Juntos, uma falha teria
# duas causas possiveis.
#
# O QUE ELE TOCA, E SO ISSO:
#   o drop-in de MAIOR precedencia que define ExecStart - o binding canonico, qualquer que seja o
#   nome dele -, trocando APENAS o caminho do release em WorkingDirectory e ExecStart. O resto da
#   linha, o resto do arquivo e todos os EnvironmentFile ja declarados ficam como estao.
#
# NAO cria drop-in novo. Esta unit tem tres (o principal mais dois) e o que vence chama-se
# "zzzzzzzzzz-DYNAMIC_MATERIAL_BF2D5358B21F.conf" apontando para R173_CORTE_20261105: o nome
# MENTE sobre o conteudo, porque nasceu de uma corrida de precedencia por nome. Acrescentar mais um
# "z" seria continuar a corrida.
#
# A CONFERENCIA E DO EFEITO, NAO DO ARQUIVO. Ja aconteceu neste servico: um script editou o arquivo
# principal da unit e anunciou sucesso, enquanto o drop-in redefinia ExecStart e o systemd usava
# outro release. O anuncio estava certo sobre o arquivo e errado sobre a realidade. Aqui, depois de
# subir, o script le o ExecStart EFETIVO e as marcas do binario que o processo esta usando - e
# reverte sozinho se qualquer um dos dois discordar.
#
# ISTO E PRODUCAO. O "conferir" nao altera nada e deve ser lido antes. O "instalar" para o motor,
# e o "reverter" devolve o binding anterior a partir do backup que o proprio instalar deixou.
#
# Uso:  sudo bash publicar-release-acm-dev.sh conferir
#       sudo bash publicar-release-acm-dev.sh instalar [PACOTE=/caminho/fugates-acm-dev.tgz]
#       sudo bash publicar-release-acm-dev.sh reverter
set -euo pipefail

MODO=${1:-}
shift || true

PACOTE=/home/michael/fugates-acm-dev.tgz
for _a in "$@"; do
  case "$_a" in
    PACOTE=*) PACOTE="${_a#PACOTE=}" ;;
    NOME=*)   NOME_FORCADO="${_a#NOME=}" ;;
    *) echo "argumento desconhecido: $_a"; exit 1 ;;
  esac
done

SERVICO=fugates-acm-motor-dev
RELEASES=/opt/fugates/releases/FugaTES.ACM
DROPDIR=/etc/systemd/system/$SERVICO.service.d
SELO=$(date -u +%Y%m%d_%H%M%SZ)
NOME=${NOME_FORCADO:-DEV110_$SELO}

# O SHA DO PACOTE, e e daqui que o remetente o LE.
#
# Em 06/11/2026 o remetente tinha a propria copia do SHA esperado, o pacote foi reconstruido, os
# dois numeros divergiram e a publicacao instalou o PACOTE ANTIGO duas vezes, anunciando sucesso
# nas duas. Uma copia so, e ela mora no instalador.
SHA_PKG='03982bc2f1e6de33a8ab72ae726dc5d61c0c8ce5dcc234de9a96694f81b28a2b'

# AS MARCAS, E EM QUAL ASSEMBLY CADA UMA MORA - medido, nao suposto.
#
# As quatro primeiras nao existem no release em uso (R173_CORTE_20261105, de 05/11): sao a guarda de
# adocao de contrato existente, a nomeacao dos campos divergentes, o invariante de etapa e o codigo
# de partida. As duas ultimas o publicador de 04/11 ja conferia, e ficam para provar que o release
# novo nao REGREDIU o que aquele passo trouxe.
#
# UMA RESSALVA HONESTA: a correcao do "segundo ciclo" (o digest de protocolo que sobrevivia a uma
# etapa que afirma nao haver protocolo) nao deixou literal novo no binario, entao NENHUMA marca
# aqui a prova. O que a prova e o teste ContratoNaoVisivelDoisCiclosTests, no repositorio. Marca
# prova que o pacote e este build; nao prova cada correcao dele.
#
# Literal de .NET esta em UTF-16 no assembly: o "tr -d '\0'" antes do grep e obrigatorio, e sem ele
# a guarda recusaria um binario correto. Inteiro e constante no IL e nunca aparece como string.
MARCAS=(ExistingContractAdoptionApproved CONTRATO_DIVERGE_EM_ R165U_MAPPING_OR_STAGE_CONFLICT CodigoDePartida CentrosEfetivos EhPermitido)
DLLS=(FugaTES.Aplicacao.dll FugaTES.HostIntegracao.dll)

test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter [PACOTE=...]"; exit 1 ;; esac

efetivo() { systemctl show -p "$1" --value "$SERVICO" 2>/dev/null; }
contar()  { tr -d '\000' < "$1" 2>/dev/null | grep -c "$2" || true; }

# Procura a marca nos DOIS assemblies e aceita se achar em qualquer um.
#
# O laco de marcas do instalar-servicos-qas.sh olhava dois dlls e a marca nova morava num terceiro:
# ele recusaria um pacote CORRETO. Aqui as marcas estao repartidas entre Aplicacao (as de regra) e
# HostIntegracao (a de partida), entao procurar nos dois nao e zelo, e requisito.
tem_marca() {
  local dir="$1" m="$2" d
  for d in "${DLLS[@]}"; do
    [ -f "$dir/$d" ] || continue
    [ "$(contar "$dir/$d" "$m")" != 0 ] && return 0
  done
  return 1
}

# O binding canonico e o drop-in de maior precedencia que define ExecStart. Ordem lexical: o ultimo
# vence. DESCOBRIR em vez de fixar o nome - o nome atual e historico e mente.
binding() {
  local f ultimo=
  for f in "$DROPDIR"/*.conf; do
    [ -f "$f" ] || continue
    grep -qE '^[[:space:]]*ExecStart=[^[:space:]]' "$f" && ultimo=$f
  done
  echo "$ultimo"
}
BINDING=$(binding)

# ---------------------------------------------------------------- reverter
if [ "$MODO" = reverter ]; then
  ALVO=${BINDING:-}
  test -n "$ALVO" || { echo "BLOCKED: nenhum drop-in com ExecStart em $DROPDIR"; exit 1; }
  ULTIMO=$(ls -1t "$ALVO".bak.release.* 2>/dev/null | head -1 || true)
  test -n "$ULTIMO" || { echo "BLOCKED: nenhum backup .bak.release.* de $ALVO. Este script so reverte o que ele mesmo publicou."; exit 1; }
  cp "$ULTIMO" "$ALVO"
  systemctl daemon-reload
  systemctl restart "$SERVICO"
  sleep 6
  echo "-- drop-in restaurado de $ULTIMO"
  echo "-- ExecStart efetivo: $(efetivo ExecStart | sed 's/.*argv\[\]=//; s/ ;.*//')"
  echo "-- WorkingDirectory : $(efetivo WorkingDirectory)"
  if systemctl is-active --quiet "$SERVICO"; then echo "-- motor ATIVO"; else
    echo "   BLOCKED: o motor nao subiu apos reverter. Ultimas linhas:"
    journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null | tail -10 | sed 's/^/     /'
    exit 1
  fi
  exit 0
fi

# ---------------------------------------------------------------- o estado real
echo "=============================================================="
echo " ESTADO EFETIVO DO $SERVICO   (producao)"
echo "=============================================================="
EXEC_ATUAL=$(efetivo ExecStart | sed 's/.*argv\[\]=//; s/ ;.*//')
WD_ATUAL=$(efetivo WorkingDirectory)
PID_ATUAL=$(efetivo MainPID)
echo "   estado ............. $(systemctl is-active "$SERVICO" 2>/dev/null || true)"
echo "   unit principal ..... $(efetivo FragmentPath)"
echo "   drop-ins ........... $(efetivo DropInPaths | tr ' ' '\n' | sed 's|.*/||' | paste -sd' ')"
echo "   binding canonico ... ${BINDING:-(nenhum)}"
echo "   WorkingDirectory ... ${WD_ATUAL:-(vazio)}"
echo "   ExecStart .......... ${EXEC_ATUAL:-(vazio)}"
test -n "$BINDING" || { echo "BLOCKED: nenhum drop-in define ExecStart; este script nao sabe onde escrever"; exit 1; }
test -n "$WD_ATUAL" || { echo "BLOCKED: nao consegui ler o WorkingDirectory efetivo"; exit 1; }

# O PROCESSO, e nao o arquivo. O arquivo da unit pode ter sido reescrito sem reinicio, e ai o show
# devolve o caminho novo de um processo que nasceu com o antigo - verdadeiro e irrelevante.
if [ -n "$PID_ATUAL" ] && [ "$PID_ATUAL" != 0 ]; then
  echo "   processo (pid $PID_ATUAL) nasceu de:"
  echo "      $(readlink "/proc/$PID_ATUAL/cwd" 2>/dev/null || echo '(nao consegui ler)')"
fi

echo
echo "=== EnvironmentFile na ordem em que o systemd carrega (o ultimo vence por chave) ==="
efetivo EnvironmentFiles | tr ' ' '\n' | grep -v '^$' | sed 's/^/   /' || true
echo "   ESTE SCRIPT NAO TOCA NENHUM DELES."

echo
echo "=== marcas no binario EM USO ==="
for M in "${MARCAS[@]}"; do
  if tem_marca "$WD_ATUAL" "$M"; then printf '   %-36s presente\n' "$M"; else printf '   %-36s AUSENTE\n' "$M"; fi
done

# ---------------------------------------------------------------- o pacote
echo
echo "=== pacote a instalar ==="
test -f "$PACOTE" || { echo "   BLOCKED: pacote ausente: $PACOTE"; exit 1; }
SHA_REAL=$(sha256sum "$PACOTE" | cut -d' ' -f1)
echo "   arquivo ............ $PACOTE"
echo "   sha256 ............. $SHA_REAL"
if [ "$SHA_REAL" != "$SHA_PKG" ]; then
  echo "   BLOCKED: o pacote NAO e o que este script espera."
  echo "            esperado: $SHA_PKG"
  echo "            no disco: $SHA_REAL"
  echo "            Um dos dois esta velho. Reenvie o pacote, ou corrija SHA_PKG neste script."
  exit 1
fi
echo "   sha confere com o SHA_PKG deste script  OK"

TMPEXT=$(mktemp -d); chmod 700 "$TMPEXT"
limpar_tmp() { [ -n "${TMPEXT:-}" ] && rm -rf "${TMPEXT:?}"; }
trap limpar_tmp EXIT
tar xzf "$PACOTE" -C "$TMPEXT"
# O tar e PLANO; quem cria o par runtime/host e este script, como no QAS.
FONTE=$TMPEXT
test -f "$FONTE/FugaTES.Aplicacao.dll" || { echo "   BLOCKED: o pacote nao tem FugaTES.Aplicacao.dll na raiz"; exit 1; }
echo "   itens .............. $(ls -1 "$FONTE" | wc -l)"

for M in "${MARCAS[@]}"; do
  if tem_marca "$FONTE" "$M"; then printf '   %-36s presente no pacote\n' "$M"
  else echo "   BLOCKED: o pacote nao contem a marca '$M'. Nao e o build esperado."; exit 1; fi
done

# NADA QUE O LINUX CARREGUE PODE FALTAR NO PACOTE.
#
# A primeira versao desta guarda comparava so os nomes de PRIMEIRO NIVEL e recusava qualquer
# ausencia. Em 11/11/2026 ela recusou - corretamente - o pacote de hoje, e ao investigar o motivo
# apareceu um fato que eu nao sabia: o release do ACM do DEV110 foi publicado PORTAVEL, do Windows
# e sem RID, enquanto o do QAS e "-r linux-x64". As duas formas carregam o MESMO codigo gerenciado
# e diferem em tres itens:
#
#   release portavel (DEV110)  tem  FugaTES.HostIntegracao.exe   <- apphost de WINDOWS
#                              tem  runtimes/win/lib/net10.0/System.ServiceProcess...dll
#   pacote linux-x64           tem  FugaTES.HostIntegracao       <- apphost de LINUX
#
# Nenhum dos dois primeiros e carregado neste servico: o ExecStart e "/usr/bin/dotnet <dll>", que
# nao usa apphost nenhum, e o grafo de RID num processo Linux nunca seleciona "win". Conferido na
# VM em 11/11/2026: o runtimes do release em uso tem UM arquivo, de RID "win", e NAO HA .so em
# lugar nenhum - este aplicativo nao tem dependencia nativa.
#
# ENTAO A GUARDA FICOU PRECISA, E NAO FROUXA. Ela compara a arvore INTEIRA de arquivos, classifica
# cada ausencia e aceita apenas duas classes, nomeando-as na tela:
#   - executavel de Windows (.exe), que o Linux nao executa;
#   - caminho sob runtimes/<rid>/ cujo RID nao e de Linux.
# Qualquer outra ausencia - um .dll gerenciado, um .so, um RID linux/unix - continua BLOQUEANDO.
# Relaxar para "aceita qualquer ausencia" transformaria esta conferencia em decoracao, e ela e a
# unica que impede um arquivo de desaparecer do release novo em silencio.
lista_arquivos() { ( cd "$1" && find . -type f 2>/dev/null | sed 's|^\./||' | sort ); }
FALTANDO=$(comm -13 <(lista_arquivos "$FONTE") <(lista_arquivos "$WD_ATUAL") || true)
SOBRANDO=$(comm -23 <(lista_arquivos "$FONTE") <(lista_arquivos "$WD_ATUAL") || true)
declare -a DISPENSAVEIS=() BLOQUEIOS=()
if [ -n "$FALTANDO" ]; then
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    case "$item" in
      *.exe)                       DISPENSAVEIS+=("$item   (apphost de Windows; o ExecStart usa /usr/bin/dotnet)") ;;
      runtimes/linux*/*|runtimes/unix*/*) BLOQUEIOS+=("$item   (RID de Linux - ESTE o processo carrega)") ;;
      runtimes/*/*)                DISPENSAVEIS+=("$item   (RID de Windows; nao selecionado em Linux)") ;;
      *)                           BLOQUEIOS+=("$item") ;;
    esac
  done <<< "$FALTANDO"
fi
if [ "${#BLOQUEIOS[@]}" -gt 0 ]; then
  echo "   BLOCKED: itens do release EM USO que o pacote nao tem e que o Linux CARREGA:"
  printf '     %s\n' "${BLOQUEIOS[@]}"
  exit 1
fi
if [ "${#DISPENSAVEIS[@]}" -gt 0 ]; then
  echo "   ausencias aceitas, por classe (nenhuma e carregada em Linux):"
  printf '     %s\n' "${DISPENSAVEIS[@]}"
fi
if [ -n "$SOBRANDO" ]; then
  echo "   itens que o pacote TRAZ e o release em uso nao tem:"
  printf '%s\n' "$SOBRANDO" | sed 's/^/     /'
fi
echo "   nada que o Linux carregue ficou de fora  OK"

echo
echo "=== o que o instalar fara ==="
echo "   release novo ....... $RELEASES/$NOME/runtime/host"
echo "   binding editado .... $BINDING   (so o caminho do release)"
echo "   backup do binding .. $BINDING.bak.release.$SELO"
echo "   nenhum EnvironmentFile e criado ou alterado neste passo"

if [ "$MODO" = conferir ]; then
  echo
  echo "Nada foi alterado. Se o acima estiver certo:"
  echo "   sudo bash $0 instalar PACOTE=$PACOTE"
  exit 0
fi

# ---------------------------------------------------------------- instalar
DESTINO=$RELEASES/$NOME/runtime/host
echo
echo "=== instalando ==="
systemctl is-active --quiet "$SERVICO" && { echo "-- parando o motor"; systemctl stop "$SERVICO"; }

# ${:?} de proposito: rm -rf com variavel vazia e a remocao que apaga a raiz.
[ -d "$DESTINO" ] && rm -rf "${DESTINO:?}"
install -d -o root -g root -m 755 "$DESTINO"
cp -a "$FONTE/." "$DESTINO/"
chown -R root:root "$RELEASES/$NOME"
echo "-- release em disco: $DESTINO ($(ls -1 "$DESTINO" | wc -l) itens)"

cp "$BINDING" "$BINDING.bak.release.$SELO"
echo "-- backup do binding: $BINDING.bak.release.$SELO"

# Troca SO o caminho do release, onde quer que ele apareca. O resto do arquivo fica como estava.
sed -i "s|${WD_ATUAL}|${DESTINO}|g" "$BINDING"
grep -q "$DESTINO" "$BINDING" || { echo "BLOCKED: o drop-in nao foi reapontado"; cp "$BINDING.bak.release.$SELO" "$BINDING"; exit 1; }
echo "-- binding reapontado"

restaurar() {
  cp "$BINDING.bak.release.$SELO" "$BINDING"
  systemctl daemon-reload
  systemctl start "$SERVICO" || true
  echo "   Revertido: binding restaurado e motor reiniciado no release anterior."
}

systemctl daemon-reload
systemctl start "$SERVICO"
sleep 6

# ---------------------------------------------------------------- o EFEITO
EXEC_NOVO=$(efetivo ExecStart | sed 's/.*argv\[\]=//; s/ ;.*//')
WD_NOVO=$(efetivo WorkingDirectory)
echo
echo "-- ExecStart efetivo: $EXEC_NOVO"
case "$EXEC_NOVO" in
  *"$DESTINO"*) echo "-- o systemd resolveu para o release novo  OK" ;;
  *) echo "   BLOCKED: o ExecStart efetivo NAO e o release novo. Outra coisa tem precedencia."
     restaurar; exit 1 ;;
esac

for M in "${MARCAS[@]}"; do
  tem_marca "$WD_NOVO" "$M" || { echo "   BLOCKED: o binario em execucao nao contem '$M'."; restaurar; exit 1; }
done
echo "-- o binario em execucao tem as $((${#MARCAS[@]})) marcas  OK"

if ! systemctl is-active --quiet "$SERVICO"; then
  echo "   BLOCKED: o motor nao subiu. Ultimas linhas:"
  journalctl -u "$SERVICO" --since "-2 min" --no-pager -q 2>/dev/null \
    | grep -iE "exception|fail|erro|invalid|required|scope|blocked" | tail -12 | sed 's/^/     /'
  restaurar
  exit 1
fi
echo "-- motor ATIVO"

PID_NOVO=$(efetivo MainPID)
[ -n "$PID_NOVO" ] && [ "$PID_NOVO" != 0 ] && \
  echo "-- processo (pid $PID_NOVO) nasceu de: $(readlink "/proc/$PID_NOVO/cwd" 2>/dev/null || echo '?')"

echo
echo "=============================================================="
echo " PUBLICADO. O AMBIENTE NAO MUDOU."
echo "=============================================================="
echo "  Nenhuma chave nova entrou: a adocao de contrato existente e os mapeamentos que faltam"
echo "  continuam ausentes, e o motor se comporta como antes - com as correcoes de 06 a 11/11."
echo
echo "  Antes do segundo passo, confira um ciclo limpo:"
echo "     journalctl -u $SERVICO --since '-5 min' --no-pager | tail -30"
echo
echo "  Para desfazer:  sudo bash $0 reverter"
