#!/usr/bin/env bash
#
# O RELEASE DO MOTOR DE ACM DO QAS120. Extrai o pacote num release NOVO sob
# /opt/fugates/releases/FugaTES.ACM e imprime o comando que repõe a unidade nele.
#
# POR QUE ESTE SCRIPT EXISTE. O instalar-servicos-qas.sh cuida de fugates-callback-qas e
# fugates-sd-protocolo-qas, e extrai em /opt/fugates/releases/FugaTES.HostIntegracao. O motor de
# ACM e a unidade fugates-acm-motor-qas, que roda de /opt/fugates/releases/FugaTES.ACM/<marca>/
# runtime/host - outro lugar. Publicar com aquele instalador deixava o motor de ACM no binario
# VELHO, e nos dois leriamos o resultado do release anterior achando que era o novo. Isso
# aconteceu tres vezes em 07/11/2026 por outro caminho.
#
# O PACOTE E O MESMO fugates-motor.tgz. Os bytes sao o publish do FugaTES.HostIntegracao; o que
# difere entre as duas unidades e o DIRETORIO e o ambiente, nao o binario. Por isso o SHA abaixo
# e o mesmo SHA_MT do instalar-servicos-qas.sh.
#
# O "runtime/host" NAO vem no tar: o tar e plano. Quem cria esse par de diretorios e este script,
# porque a unidade de hoje aponta para dentro dele e trocar o formato do caminho obrigaria a
# reescrever o ExecStart sem necessidade.
#
# O DONO SAI DO RELEASE QUE ESTA NO AR, nao de um palpite. Chutar fugates-http aqui daria um
# release ilegivel para o servico, e o sintoma seria 203/EXEC ou UnauthorizedAccessException -
# nenhum dos dois fala de dono.
#
# NADA DO DEV110 E TOCADO: este script so escreve sob FugaTES.ACM/<marca nova>.
#
# O AMBIENTE VEM DA TABELA, e nao mais cravado no QAS120. Ate 09/11/2026 este script tinha a
# unidade e o prefixo da marca escritos como literal: rodado para o QAS130 ele olhava a unidade do
# QAS120, extraia uma marca com o nome errado e - se a unidade do QAS130 ainda nao existisse -
# saia dizendo que nao achou o WorkingDirectory, sem falar de ambiente nenhum.
#
# Uso:  sudo ./instalar-release-acm-qas.sh {conferir|aplicar} [AMB=QAS130]

set -euo pipefail

# AMB como ARGUMENTO tambem, pela mesma razao dos outros instaladores: com env_reset o sudo
# descarta variavel nao permitida, e se ela nao atravessar o script trabalha no QAS120 em
# SILENCIO. Como argumento nao depende de nada.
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
  echo "pasta deste script. Sem ele eu nao sei de qual ambiente e o release." >&2
  exit 1
}
. "$TABELA"

PACOTE="${PACOTE:-/home/michael/fugates-motor.tgz}"
# O mesmo SHA_MT do instalar-servicos-qas.sh. Se os dois divergirem, um dos dois esta velho.
#
# E ELES ESTAVAM DIVERGENTES, encontrado em 26/11/2026: aqui estava e067f95f... e la
# 03982bc2..., que era o do pacote que existia no disco. Quer dizer que este script ja recusava o
# fugates-motor.tgz enviado pelo Enviar-Servicos.ps1, dizendo "o pacote NAO e o que este script
# espera" - a frase certa sobre o arquivo errado. Era o numero de 07/11/2026, de um pacote que foi
# reconstruido depois sem que esta copia acompanhasse: exatamente o que o comentario de cima
# avisa, e a familia de defeito que mais custou neste repositorio.
#
# Agora os dois valem o pacote de 26/11/2026, reconstruido com o QAS110.
SHA_MT='b5cee340b34a07874d96392cdc5bb04d9c2a2b71ecb3d3247ecfd20634297cbb'
RAIZ_ACM="${RAIZ_ACM:-/opt/fugates/releases/FugaTES.ACM}"
UNIDADE="${UNIDADE:-$UNIDADE_ACM}"
# A unidade do motor SD DESTE ambiente. Serve so para saber o DONO quando ainda nao existe motor
# de ACM aqui - ver o comentario do "aplicar".
UNIDADE_SD_AMB="${UNIDADE_SD_AMB:-$UNIDADE_SD}"
# As marcas que PROVAM que o pacote tem a mudanca de 08/11/2026. O SHA prova que o arquivo e o
# esperado; a marca prova que o conteudo e. Literal de .NET esta em UTF-16 no assembly, por isso
# o "tr -d '\0'" antes do grep - grep ASCII direto no .dll nao acha e a guarda recusaria um
# binario correto.
# GUARDIAN_R57_CONTRATO_AINDA_NAO_VISIVEL entrou em 09/11/2026 e e a razao desta publicacao: sem
# ela, o 400 "o contrato nao foi encontrado" continua virando FALHA_DEFINITIVA e o protocolo
# continua sendo criado a mao. Um pacote sem esta marca nao serve para o que estamos corrigindo,
# por mais que o SHA confira - o SHA prova que o arquivo e o esperado, a marca prova o conteudo.
MARCAS='ACM-1106-D CamposAdicionaisAcm ACM_REFERENCE_SENTIDO_INVALIDO GuardianContractRejected fugates_qas_acm_app GUARDIAN_R57_CONTRATO_AINDA_NAO_VISIVEL fugates-sd-protocolo-qas130.service ExistingContractAdoptionApproved CONTRATO_DIVERGE_EM_'

CONCLUIDO=0
trap '[ "$CONCLUIDO" = 1 ] || echo "INTERROMPIDO: confira o que ficou pela metade antes de repetir."' EXIT

test "$(id -u)" = 0 || { echo "Execute com sudo."; CONCLUIDO=1; exit 1; }

dir_atual()  { systemctl show "$UNIDADE" -p WorkingDirectory --value 2>/dev/null; }
estado()     { systemctl is-active "$UNIDADE" 2>/dev/null || true; }

conferir_pacote() {
  [ -f "$PACOTE" ] || { echo "Pacote ausente: $PACOTE  (rode o Enviar-Servicos.ps1 no Windows)"; CONCLUIDO=1; exit 1; }
  local real; real="$(sha256sum "$PACOTE" | cut -d' ' -f1)"
  if [ "$real" != "$SHA_MT" ]; then
    echo "O pacote $PACOTE NAO e o que este script espera."
    echo "   esperado ... $SHA_MT"
    echo "   no arquivo . $real"
    echo "Um dos dois esta velho. Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== pacote conferido pelo SHA"
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-22s %s\n' "$UNIDADE" "$(estado)"
  printf '  %-22s %s\n' "WorkingDirectory" "$(dir_atual)"
  echo
  echo "releases sob $RAIZ_ACM:"
  if [ -d "$RAIZ_ACM" ]; then ls -1 "$RAIZ_ACM" | sed 's/^/   /'; else echo "   (o diretorio nao existe)"; fi
  echo
  conferir_pacote
  echo
  echo "o release NO AR tem estas marcas?"
  ATUAL="$(dir_atual)"
  if [ -n "$ATUAL" ] && [ -f "$ATUAL/FugaTES.Aplicacao.dll" ]; then
    for m in $MARCAS; do
      if [ "$(tr -d '\0' < "$ATUAL/FugaTES.Aplicacao.dll" | grep -c "$m" || true)" != 0 ]; then
        printf '   %-34s presente\n' "$m"
      else
        printf '   %-34s AUSENTE (release anterior a 08/11/2026)\n' "$m"
      fi
    done
  else
    echo "   (nao achei o FugaTES.Aplicacao.dll do release no ar)"
  fi
  echo
  echo "Nada foi alterado. Para extrair o release novo: sudo $0 aplicar AMB=$NOME"
  CONCLUIDO=1
  ;;

aplicar)
  conferir_pacote

  # O DONO SAI DO QUE EXISTE, NUNCA DE UM PALPITE - mas num ambiente NOVO nao existe motor de ACM
  # ainda, e exigir um era um impasse: o instalar-acm-qas.sh precisa deste release para criar a
  # unidade, e este script pedia a unidade para criar o release. Foi o estado do QAS130 em
  # 09/11/2026.
  #
  # Sem motor de ACM, o dono vem do MOTOR SD DO MESMO AMBIENTE - que esta no ar, e cujo User= e o
  # mesmo que o instalar-acm-qas.sh vai escrever na unidade de ACM. Continua sendo um fato LIDO da
  # maquina, e nao "fugates-http" chutado: chutar daria um release ilegivel para o servico, e o
  # sintoma seria 203/EXEC ou UnauthorizedAccessException - nenhum dos dois fala de dono.
  ATUAL="$(dir_atual)"
  if [ -n "$ATUAL" ] && [ -d "$ATUAL" ]; then
    DONO="$(stat -c '%U:%G' "$ATUAL")"
    echo "== release no ar: $ATUAL  (dono $DONO)"
  else
    U_SD="$(systemctl show "$UNIDADE_SD_AMB" -p User --value 2>/dev/null || true)"
    G_SD="$(systemctl show "$UNIDADE_SD_AMB" -p Group --value 2>/dev/null || true)"
    [ -n "$U_SD" ] || {
      echo "Nao existe motor de ACM no $NOME ($UNIDADE) e nem o motor SD ($UNIDADE_SD_AMB) esta"
      echo "instalado, entao nao ha de onde LER o dono do release. Suba os servicos do $NOME"
      echo "primeiro:  sudo $(dirname "$0")/instalar-servicos-qas.sh conferir AMB=$NOME"
      echo "Nada foi alterado."
      CONCLUIDO=1; exit 1; }
    DONO="$U_SD:${G_SD:-$U_SD}"
    ATUAL=""
    echo "== ainda nao ha motor de ACM no $NOME; o dono vem do $UNIDADE_SD_AMB  (dono $DONO)"
  fi

  MARCA="${NOME}_$(date -u +%Y%m%d_%H%M%SZ)"
  DESTINO="$RAIZ_ACM/$MARCA/runtime/host"
  [ -e "$DESTINO" ] && { echo "$DESTINO ja existe. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  install -d -m 0755 "$DESTINO"
  tar -xzf "$PACOTE" -C "$DESTINO"
  echo "== extraido em $DESTINO"

  # O BIT DE EXECUCAO NAO SOBREVIVE AO PACOTE: os .tgz sao montados no Windows, que nao tem bit
  # de execucao, e o apphost sai 0644. O systemd falharia com 203/EXEC, sem uma linha do
  # aplicativo, porque o aplicativo nunca chegaria a rodar. A busca e PELO CONTEUDO (os quatro
  # bytes magicos do ELF) e nao pelo nome: o apphost daqui se chama FugaTES.HostIntegracao, tem
  # ponto no nome, e um filtro "sem extensao" descartaria justamente ele.
  EXECUTAVEIS=0
  while IFS= read -r arq; do
    case "$(basename "$arq")" in *.dll|*.so|*.json|*.pdb|*.xml) continue ;; esac
    head -c4 "$arq" 2>/dev/null | grep -q $'\x7fELF' || continue
    chmod +x "$arq"; echo "   executavel . $arq"; EXECUTAVEIS=$((EXECUTAVEIS+1))
  done < <(find "$DESTINO" -maxdepth 1 -type f)
  [ "$EXECUTAVEIS" -gt 0 ] || echo "   (nenhum apphost ELF na raiz - o ExecStart usa o dotnet, como hoje)"

  chown -R "$DONO" "$RAIZ_ACM/$MARCA"

  # A GUARDA DEPOIS DE EXTRAIR. Sem ela, "aplicar" com o pacote velho imprimiria sucesso e o
  # motor subiria sem a mudanca - e o proximo protocolo sairia com a referencia antiga.
  # A MARCA PODE ESTAR EM QUALQUER UM DOS DOIS ASSEMBLIES.
  #
  # A primeira versao procurava so no FugaTES.Aplicacao.dll, e em 09/11/2026 isso ia recusar um
  # pacote CORRETO: GuardianContractRejected e o nome do evento de log do cliente SOAP, e vive no
  # FugaTES.Integracao.Guardian.dll. Guarda que recusa binario bom custa o mesmo que guarda que
  # aceita binario ruim - o operador perde o ciclo igual.
  for m in $MARCAS; do
    achou=0
    for dll in "$DESTINO/FugaTES.Aplicacao.dll" "$DESTINO/FugaTES.Integracao.Guardian.dll"; do
      [ -f "$dll" ] || continue
      if [ "$(tr -d '\0' < "$dll" | grep -c "$m" || true)" != 0 ]; then achou=1; break; fi
    done
    [ "$achou" = 1 ] || {
      echo "O release extraido NAO tem a marca $m. Apague $RAIZ_ACM/$MARCA e reconstrua o pacote."
      CONCLUIDO=1; exit 1; }
    echo "   marca ...... $m presente"
  done

  echo
  echo "=============================================================="
  if [ -n "$ATUAL" ]; then
    echo " O RELEASE ESTA NO DISCO. A UNIDADE AINDA RODA O ANTIGO."
  else
    echo " O RELEASE ESTA NO DISCO. A UNIDADE DE ACM DO $NOME AINDA NAO EXISTE."
  fi
  echo "=============================================================="
  echo "release novo ... $DESTINO"
  if [ -n "$ATUAL" ]; then echo "no ar ainda .... $ATUAL"; fi
  echo
  if [ -n "$ATUAL" ]; then
    echo "Para repor a unidade neste release, rode a linha abaixo (ela reinicia o motor de ACM):"
  else
    echo "Para CRIAR a unidade de ACM do $NOME neste release, rode a linha abaixo:"
  fi
  echo
  echo "  sudo REL_QAS=$DESTINO ~/instalar-acm-qas.sh aplicar AMB=$NOME"
  echo
  if [ -n "$ATUAL" ]; then
    echo "O release antigo fica no disco: para voltar, repita a linha com REL_QAS=$ATUAL"
  else
    echo "O instalar-acm-qas.sh ainda pede os atestados do $NOME, e diz quais faltam."
  fi
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar} [AMB=QAS130]"
  CONCLUIDO=1; exit 1
  ;;
esac
