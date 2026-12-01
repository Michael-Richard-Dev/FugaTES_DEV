#!/usr/bin/env bash
# TESTE OFFLINE DA GUARDA DE RELEASE dos dois instaladores.
#
# Nao toca em systemd, em servico, em rede nem em arquivo de ambiente. Roda em qualquer maquina,
# inclusive sem systemd: o "systemctl" e uma funcao de shell e o "/proc" e uma arvore temporaria.
#
# POR QUE ELE EXTRAI O CODIGO EM VEZ DE REESCREVE-LO. As funcoes vem dos PROPRIOS instaladores,
# entre os marcadores GUARDA_RELEASE_INICIO e GUARDA_RELEASE_FIM. Um teste que redefinisse as
# funcoes testaria uma copia, e a copia e exatamente o que diverge sem ninguem ver - foi uma regra
# em duas copias que custou quatro partidas recusadas no MmRetryPolicyFile. Se alguem mexer na
# guarda e nao nos marcadores, este teste passa a exercitar o codigo novo sozinho.
#
# OS TRES CASOS SAO OS QUE ACONTECERAM, e nao casos imaginados:
#
#   1. drop-in que SO ACRESCENTA configuracao  - a guarda nao pode atrapalhar. E o caso do
#      98-carrier-catalog-readiness-r8, que define Environment e nao ExecStart.
#   2. drop-in que SOBREPOE a DLL             - a guarda tem de recusar e NOMEAR o drop-in. E o
#      caso do QAS130 em 01/12/2026, com quatro no receptor e cinco na leitura.
#   3. rota saudavel com a DLL ERRADA         - porta servida e HTTP 200 nao provam troca de
#      binario. Foi exatamente isto que fez o instalador declarar "Pronto" sobre a release
#      anterior.
#
# Uso:  bash ./testar-guarda-release.sh
set -uo pipefail

AQUI="$(cd "$(dirname "$0")" && pwd)"
TRAB="$(mktemp -d)"; trap 'rm -rf "$TRAB"' EXIT
FALHAS=0

ok()   { printf '   ok    %s\n' "$1"; }
ruim() { printf '   FALHA %s\n' "$1"; printf '         %s\n' "$2"; FALHAS=$((FALHAS+1)); }

# ------------------------------------------------------------------ o dublê de systemctl
#
# Le o estado de arquivos em $TRAB, para cada caso montar o seu. Cobre so as tres consultas que a
# guarda faz: ExecStart, DropInPaths e MainPID.
systemctl() {
  unidade=""; prop=""
  for a in "$@"; do
    case "$a" in
      show) ;;
      -p) ;;
      --value) ;;
      ExecStart|DropInPaths|MainPID) prop="$a" ;;
      -*) ;;
      *) [ -z "$unidade" ] && unidade="$a" ;;
    esac
  done
  case "$prop" in
    ExecStart)    cat "$TRAB/$unidade.execstart" 2>/dev/null || true ;;
    DropInPaths)  cat "$TRAB/$unidade.dropins"   2>/dev/null || true ;;
    MainPID)      cat "$TRAB/$unidade.mainpid"   2>/dev/null || echo 0 ;;
  esac
}
export -f systemctl 2>/dev/null || true

# Monta o ExecStart no formato que o systemd devolve - com path=, argv[]= e ignore_errors=, que e
# o que o argv_de e o argv_efetivo sabem ler. Formato errado aqui daria teste verde sobre codigo
# que nao funciona.
execstart_de() {   # $1=unidade  $2=linha de comando
  printf '{ path=%s ; argv[]=%s ; ignore_errors=no ; start_time=[n/a] }\n' "${2%% *}" "$2" \
    > "$TRAB/$1.execstart"
}
dropins_de()  { shift_u="$1"; shift; printf '%s\n' "$*" > "$TRAB/$shift_u.dropins"; }
mainpid_de()  { printf '%s\n' "$2" > "$TRAB/$1.mainpid"; }
cmdline_de()  { mkdir -p "$TRAB/proc/$1"; printf '%s' "$2" | tr ' ' '\0' > "$TRAB/proc/$1/cmdline"; }

# ------------------------------------------------------------------ carregar a guarda real
carregar() {   # $1=arquivo do instalador
  arq="$AQUI/$1"
  [ -f "$arq" ] || { echo "Falta o $arq."; exit 1; }
  bloco="$(sed -n '/GUARDA_RELEASE_INICIO/,/GUARDA_RELEASE_FIM/p' "$arq")"
  case "$bloco" in
    *binario_da_release*) ;;
    *) echo "Nao achei a guarda entre os marcadores em $1 - os marcadores mudaram?"; exit 1 ;;
  esac
  # As funcoes do instalador de servicos citam UNIDADES e QAS_CB nas mensagens; o de leitura cita
  # UNIDADE. Definidos aqui para o bloco carregar isolado.
  UNIDADES="$TRAB/unidades"; QAS_CB="receptor"; NOME="QAS130"; REL_CB="/opt/fugates/releases/FugaTES.Callback.Http"
  PROC_RAIZ="$TRAB/proc"
  eval "$bloco"
}

REL="/opt/fugates/releases/FugaTES.Callback.Http"
NOVA="$REL/QAS130_20261201_124437Z"
VELHA="$REL/QAS130_TOLEDO_SAP_LACRES_20261124_R1"

# ==================================================================== instalar-servicos-qas.sh
echo "=============================================================="
echo " instalar-servicos-qas.sh"
echo "=============================================================="
( carregar instalar-servicos-qas.sh

  echo "-- caso 1: drop-in que SO acrescenta configuracao"
  mkdir -p "$TRAB/d1"
  printf '[Service]\nEnvironment=FUGATES_CARRIER_SNAPSHOT_DIRECTORY=/var/lib/x\n' > "$TRAB/d1/98-so-config.conf"
  execstart_de receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088"
  dropins_de receptor "$TRAB/d1/98-so-config.conf"
  if saida="$(conferir_release_efetiva receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088" 2>&1)"; then
    ok "nao atrapalha: drop-in sem ExecStart deixa a guarda passar"
  else
    ruim "drop-in de configuracao foi barrado" "$saida"
  fi

  echo "-- caso 2: drop-in que SOBREPOE a DLL"
  mkdir -p "$TRAB/d2"
  printf '[Service]\nExecStart=\nExecStart=/usr/bin/dotnet %s/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088\n' "$VELHA" > "$TRAB/d2/zzzz-lacres.conf"
  execstart_de receptor "/usr/bin/dotnet $VELHA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088"
  dropins_de receptor "$TRAB/d2/zzzz-lacres.conf"
  saida="$(conferir_release_efetiva receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088" 2>&1)" && rc=0 || rc=1
  if [ "$rc" = 1 ]; then ok "recusa quando o drop-in sobrepoe a DLL"; else ruim "deixou passar com DLL sobreposta" "$saida"; fi
  case "$saida" in *zzzz-lacres.conf*) ok "nomeia o drop-in que prevalece" ;;
                   *) ruim "nao nomeou o drop-in" "$saida" ;; esac
  case "$saida" in *"$NOVA"*) ok "diz a release pretendida" ;; *) ruim "nao disse a pretendida" "$saida" ;; esac
  case "$saida" in *"$VELHA"*) ok "diz a release efetiva" ;;  *) ruim "nao disse a efetiva" "$saida" ;; esac

  echo "-- caso 3: processo no ar com a DLL errada (rota responderia 200)"
  mainpid_de receptor 4242
  cmdline_de 4242 "/usr/bin/dotnet $VELHA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088"
  saida="$(provar_release_em_execucao receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll" 2>&1)" && rc=0 || rc=1
  if [ "$rc" = 1 ]; then ok "recusa: o MainPID roda outra release"; else ruim "aceitou DLL errada no processo" "$saida"; fi
  case "$saida" in *"em execucao"*) ok "mostra a release que esta no ar" ;; *) ruim "nao mostrou a em execucao" "$saida" ;; esac

  echo "-- caso 3b: processo no ar com a DLL certa"
  cmdline_de 4242 "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:18088"
  if provar_release_em_execucao receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll" >/dev/null 2>&1; then
    ok "aceita quando o processo roda a release pretendida"
  else
    ruim "recusou a release correta" "falso negativo"
  fi

  echo "-- caso 4: motor nativo, sem dotnet e sem .dll"
  execstart_de motor "$REL/../FugaTES.HostIntegracao/QAS130_20261201_124437Z/FugaTES.HostIntegracao"
  dropins_de motor ""
  if conferir_release_efetiva motor "$REL/../FugaTES.HostIntegracao/QAS130_20261201_124437Z/FugaTES.HostIntegracao" >/dev/null 2>&1; then
    ok "reconhece o executavel nativo do motor, sem .dll"
  else
    ruim "nao reconheceu o motor nativo" "a guarda so serviria para o receptor"
  fi

  echo "-- caso 5: sem MainPID nao e sucesso"
  mainpid_de receptor 0
  if provar_release_em_execucao receptor "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll" >/dev/null 2>&1; then
    ruim "declarou sucesso sem MainPID" "ausencia de prova nao e prova"
  else
    ok "sem MainPID recusa, em vez de assumir"
  fi
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))

# ==================================================================== instalar-leitura-qas.sh
echo
echo "=============================================================="
echo " instalar-leitura-qas.sh"
echo "=============================================================="
( carregar instalar-leitura-qas.sh

  echo "-- origem da release: vinda de DROP-IN do receptor"
  mkdir -p "$TRAB/d3"
  printf '[Service]\nExecStart=\nExecStart=/usr/bin/dotnet %s/FugaTES.Callback.Http.dll\n' "$VELHA" > "$TRAB/d3/zzzz-lacres.conf"
  dropins_de receptor "$TRAB/d3/zzzz-lacres.conf"
  saida="$(dizer_origem_da_release "$VELHA" 2>&1)"
  case "$saida" in *DROP-IN*) ok "diz que a release veio de drop-in" ;; *) ruim "nao disse a origem" "$saida" ;; esac
  case "$saida" in *zzzz-lacres.conf*) ok "nomeia qual drop-in decide" ;; *) ruim "nao nomeou" "$saida" ;; esac
  case "$saida" in *"nao troca esta release"*) ok "avisa que o instalar-servicos seria inocuo" ;;
                   *) ruim "nao avisou da inocuidade" "$saida" ;; esac

  echo "-- origem da release: vinda da unidade-base"
  dropins_de receptor ""
  saida="$(dizer_origem_da_release "$NOVA" 2>&1)"
  case "$saida" in *unidade-base*) ok "diz que veio da unidade-base quando nao ha drop-in" ;;
                   *) ruim "nao distinguiu a origem" "$saida" ;; esac
  case "$saida" in *DROP-IN*) ruim "citou drop-in onde nao ha" "$saida" ;; *) ok "nao inventa drop-in" ;; esac

  echo "-- caso 3: porta servida com a DLL errada"
  mainpid_de leitura 777
  cmdline_de 777 "/usr/bin/dotnet $VELHA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  saida="$(provar_release_em_execucao leitura "$NOVA/FugaTES.Callback.Http.dll" 2>&1)" && rc=0 || rc=1
  if [ "$rc" = 1 ]; then ok "recusa: porta servida por outra release" ; else ruim "aceitou" "$saida"; fi

  echo "-- e aceita quando a DLL e a esperada"
  cmdline_de 777 "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  if provar_release_em_execucao leitura "$NOVA/FugaTES.Callback.Http.dll" >/dev/null 2>&1; then
    ok "aceita a release correta"
  else
    ruim "recusou a correta" "falso negativo"
  fi
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))

echo
echo "=============================================================="
if [ "$FALHAS" = 0 ]; then
  echo " TODOS OS CASOS PASSARAM"
else
  echo " $FALHAS caso(s) com FALHA"
fi
echo "=============================================================="
# NENHUMA CREDENCIAL E NENHUM ARGUMENTO SENSIVEL SAO IMPRESSOS AQUI: as linhas de comando dos
# dubles sao fabricadas por este arquivo e so contem caminho de release, porta e flags publicas.
exit "$FALHAS"
