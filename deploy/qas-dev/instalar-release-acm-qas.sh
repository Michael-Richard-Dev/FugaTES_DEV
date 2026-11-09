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
# Uso:  sudo ./instalar-release-acm-qas.sh {conferir|aplicar}

set -euo pipefail

PACOTE="${PACOTE:-/home/michael/fugates-motor.tgz}"
# O mesmo SHA_MT do instalar-servicos-qas.sh. Se os dois divergirem, um dos dois esta velho.
SHA_MT='3a60ed6f71380d83565aaaff9fadbfb2ca2ddcb20d5404011c36066387b0940b'
RAIZ_ACM="${RAIZ_ACM:-/opt/fugates/releases/FugaTES.ACM}"
UNIDADE="${UNIDADE:-fugates-acm-motor-qas}"
# As marcas que PROVAM que o pacote tem a mudanca de 08/11/2026. O SHA prova que o arquivo e o
# esperado; a marca prova que o conteudo e. Literal de .NET esta em UTF-16 no assembly, por isso
# o "tr -d '\0'" antes do grep - grep ASCII direto no .dll nao acha e a guarda recusaria um
# binario correto.
# GUARDIAN_R57_CONTRATO_AINDA_NAO_VISIVEL entrou em 09/11/2026 e e a razao desta publicacao: sem
# ela, o 400 "o contrato nao foi encontrado" continua virando FALHA_DEFINITIVA e o protocolo
# continua sendo criado a mao. Um pacote sem esta marca nao serve para o que estamos corrigindo,
# por mais que o SHA confira - o SHA prova que o arquivo e o esperado, a marca prova o conteudo.
MARCAS='ACM-1106-D CamposAdicionaisAcm ACM_REFERENCE_SENTIDO_INVALIDO GuardianContractRejected fugates_qas_acm_app GUARDIAN_R57_CONTRATO_AINDA_NAO_VISIVEL fugates-sd-protocolo-qas130.service'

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
  echo "Nada foi alterado. Para extrair o release novo: sudo $0 aplicar"
  CONCLUIDO=1
  ;;

aplicar)
  conferir_pacote

  ATUAL="$(dir_atual)"
  [ -n "$ATUAL" ] || { echo "Nao achei o WorkingDirectory de $UNIDADE. A unidade existe? Nada foi alterado."; CONCLUIDO=1; exit 1; }
  [ -d "$ATUAL" ] || { echo "O WorkingDirectory de $UNIDADE ($ATUAL) nao existe. Nada foi alterado."; CONCLUIDO=1; exit 1; }
  # O dono sai do release no ar; o chown abaixo repete exatamente o que o servico ja consegue ler.
  DONO="$(stat -c '%U:%G' "$ATUAL")"
  echo "== release no ar: $ATUAL  (dono $DONO)"

  MARCA="QAS120_$(date -u +%Y%m%d_%H%M%SZ)"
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
  echo " O RELEASE ESTA NO DISCO. A UNIDADE AINDA RODA O ANTIGO."
  echo "=============================================================="
  echo "release novo ... $DESTINO"
  echo "no ar ainda .... $ATUAL"
  echo
  echo "Para repor a unidade neste release, rode a linha abaixo (ela reinicia o motor de ACM):"
  echo
  echo "  sudo REL_QAS=$DESTINO ~/instalar-acm-qas.sh aplicar"
  echo
  echo "O release antigo fica no disco: para voltar, repita a linha com REL_QAS=$ATUAL"
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|aplicar}"
  CONCLUIDO=1; exit 1
  ;;
esac
