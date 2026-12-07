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

# ==================================================================== instalar-leitura-dev.sh
#
# A unidade do DEV110 esta NASCENDO: hoje nao ha drop-in nenhum nela. Os dois primeiros casos sao
# deliberadamente sobre o futuro - o dia em que alguem acrescentar um drop-in a esta unidade - e e
# por isso que a guarda entrou junto com ela, e nao depois do engano.
echo
echo "=============================================================="
echo " instalar-leitura-dev.sh"
echo "=============================================================="
( carregar ../dev-read-api-todos/instalar-leitura-dev.sh

  echo "-- sem drop-in: a unidade recem-escrita sobe a release pretendida"
  execstart_de leitura_dev "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  dropins_de leitura_dev ""
  if conferir_release_efetiva leitura_dev "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only" >/dev/null; then
    ok "aceita quando a unidade-base e a unica definicao"
  else
    ruim "aceita quando a unidade-base e a unica definicao" "recusou sem haver divergencia"
  fi

  echo "-- drop-in acrescentado depois: a guarda recusa ANTES de derrubar nada"
  mkdir -p "$TRAB/ddev"
  printf '[Service]\nExecStart=\nExecStart=/usr/bin/dotnet %s/FugaTES.Callback.Http.dll --dev-unified-read-only\n' \
    "$VELHA" > "$TRAB/ddev/zz-alguem.conf"
  execstart_de leitura_dev "/usr/bin/dotnet $VELHA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  dropins_de leitura_dev "$TRAB/ddev/zz-alguem.conf"
  saida="$(conferir_release_efetiva leitura_dev "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only" 2>&1 || true)"
  case "$saida" in
    *"NAO subiria a release pretendida"*) ok "recusa quando um drop-in vence a unidade-base" ;;
    *) ruim "recusa quando um drop-in vence a unidade-base" "disse: $saida" ;;
  esac
  case "$saida" in
    *"zz-alguem.conf"*) ok "nomeia o drop-in que venceu" ;;
    *) ruim "nomeia o drop-in que venceu" "nao citou o arquivo" ;;
  esac

  echo "-- a prova vem do /proc do MainPID, e nao do texto da unidade"
  mainpid_de leitura_dev 4242
  cmdline_de 4242 "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  if provar_release_em_execucao leitura_dev "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only" >/dev/null; then
    ok "prova a release quando o /proc concorda"
  else
    ruim "prova a release quando o /proc concorda" "nao provou com cmdline correto"
  fi
  mainpid_de leitura_dev 4243
  cmdline_de 4243 "/usr/bin/dotnet $VELHA/FugaTES.Callback.Http.dll --dev-unified-read-only"
  saida="$(provar_release_em_execucao leitura_dev "/usr/bin/dotnet $NOVA/FugaTES.Callback.Http.dll --dev-unified-read-only" 2>&1 || true)"
  case "$saida" in
    *"NAO e a release pretendida"*) ok "acusa quando o processo no ar e outra release" ;;
    *) ruim "acusa quando o processo no ar e outra release" "disse: $saida" ;;
  esac
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))

# ==================================================================== a unidade que ele escreve
#
# POR QUE TESTAR O TEXTO DA UNIDADE. Tres diretivas aqui nao sao estilo, sao o que faz a unidade
# subir ou falhar em 203/EXEC, e nenhuma delas se ve rodando o script no Windows:
#   - ProtectHome AUSENTE, porque os tres arquivos do DEV moram em /home/michael e ProtectHome=true
#     esconderia /home do proprio ExecStart. O template do QAS tem essa linha, e copia-la para ca
#     e o erro mais facil de cometer;
#   - --urls AUSENTE, porque a porta vem de UseUrls no codigo e declara-la aqui sugeriria que ela e
#     configuravel pela unidade;
#   - Sap__* AUSENTE, porque o processo do DEV nunca os teve, e origem SAP e sap-client sao um par
#     que nao se inventa.
echo
echo "=============================================================="
echo " a unidade do DEV110 que o instalar-leitura-dev.sh escreve"
echo "=============================================================="
(
  FALHAS=0
  DEV_SH="$AQUI/../dev-read-api-todos/instalar-leitura-dev.sh"
  [ -f "$DEV_SH" ] || { echo "Falta o $DEV_SH."; exit 1; }
  eval "$(sed -n '/^texto_da_unidade()/,/^}/p' "$DEV_SH")"
  PORTA=18762; U=michael; MM_DIR=/var/lib/fugates-mm
  APROVACAO=FUGATES-UNIFIED-POSTGRESQL-DEV; PAPEL=fugates_dev_read_app
  CHAVE=/home/michael/.fugates-r165al-physical-R2/run/READ_API_KEY
  PASSFILE=/home/michael/.fugates-dev-read/pgpass
  REL=/home/michael/.fugates-unified-dev-read/20261104_MM_RETRY_4000DFD83F4F
  DLL="$REL/FugaTES.Callback.Http.dll"
  u="$(texto_da_unidade)"

  tem()    { case "$u" in *"$1"*) ok "tem $1" ;; *) ruim "tem $1" "ausente" ;; esac; }
  nao_tem(){ case "$u" in *"$1"*) ruim "NAO tem $1" "presente, e nao deveria" ;; *) ok "nao tem $1" ;; esac; }

  nao_tem "ProtectHome"
  nao_tem "--urls"
  nao_tem "Sap__"
  tem "User=michael"
  tem "Group=michael"
  tem "ProtectSystem=strict"
  tem "ReadWritePaths=/var/lib/fugates-mm"
  tem "Restart=on-failure"
  tem "WantedBy=multi-user.target"
  tem "--dev-unified-read-only"
  tem "WorkingDirectory=$REL"

  n="$(printf '%s\n' "$u" | grep -c '^Environment=')"
  if [ "$n" = 5 ]; then ok "cinco linhas Environment=, as mesmas cinco do processo no ar"
  else ruim "cinco linhas Environment=" "achei $n"; fi

  if printf '%s\n' "$u" | grep -q "^ExecStart=/usr/bin/dotnet $DLL --dev-unified-read-only$"; then
    ok "ExecStart identico ao do processo no ar"
  else
    ruim "ExecStart identico ao do processo no ar" "$(printf '%s\n' "$u" | grep '^ExecStart=')"
  fi
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))

# ==================================================================== as tres copias da guarda
#
# O comentario dentro do bloco promete que as copias "mudam JUNTAS". Promessa em comentario nao
# segura nada: foi divergencia entre copias que este ensaio acusou na primeira corrida. Aqui a
# promessa passa a ser conferida.
#
# O que tem de ser identico sao as CINCO FUNCOES, e nao o bloco inteiro: a prosa de cada arquivo
# conta a historia com as palavras daquele arquivo, e as mensagens do instalar-leitura-qas.sh
# diferem de proposito, porque ele DERIVA a release do receptor em vez de escolhe-la.
echo
echo "=============================================================="
echo " as quatro copias da guarda nao divergiram"
echo "=============================================================="
(
  FALHAS=0
  A="$AQUI/instalar-servicos-qas.sh"
  B="$AQUI/instalar-leitura-qas.sh"
  C="$AQUI/../dev-read-api-todos/instalar-leitura-dev.sh"
  # A QUARTA, de 07/12/2026: o ambiente de PRODUCAO. Ela nao esta dentro de um instalador, e sim na
  # TABELA do PRD - que e o que o comentario da copia A recomenda ("se um dia consolidar, o lugar e
  # o ambiente-qas.sh, que os dois ja carregam"). No lado do PRD ha uma copia so, e os
  # instaladores de la a recebem por source. Ela entra nesta comparacao no mesmo dia em que nasce:
  # copia nao conferida e exatamente o que este ensaio acusou na primeira corrida.
  D="$AQUI/../prd/ambiente-prd.sh"
  fn_de() { sed -n "/^$2()/,/^}/p" "$1"; }

  # Os tres primitivos existem nos quatro arquivos e tem de bater nos quatro.
  for f in binario_da_release argv_efetivo dropin_que_vence; do
    if [ "$(fn_de "$A" "$f")" = "$(fn_de "$B" "$f")" ] && [ "$(fn_de "$A" "$f")" = "$(fn_de "$C" "$f")" ] \
       && [ "$(fn_de "$A" "$f")" = "$(fn_de "$D" "$f")" ]; then
      ok "$f identico nos quatro"
    else
      ruim "$f identico nos quatro" "divergiu - compare os quatro arquivos"
    fi
  done

  # Estas duas existem em quem ESCOLHE a release: o instalar-servicos, o instalar-leitura-dev e a
  # tabela do PRD. O instalar-leitura-qas.sh nao as tem: ele deriva, e por isso tem
  # dizer_origem_da_release.
  for f in conferir_release_efetiva provar_release_em_execucao; do
    if [ "$(fn_de "$A" "$f")" = "$(fn_de "$C" "$f")" ] && [ "$(fn_de "$A" "$f")" = "$(fn_de "$D" "$f")" ]; then
      ok "$f identico entre servicos-qas, leitura-dev e ambiente-prd"
    else
      ruim "$f identico entre servicos-qas, leitura-dev e ambiente-prd" "divergiu"
    fi
  done

  # A RAIZ DE RELEASE DO DEV NAO E A DO QAS, e isto nao se pega pelos casos acima: o bloco
  # extraido cai no default /opt/fugates/releases, que e o certo para o QAS. No DEV o binario mora
  # sob /home/michael, e com a raiz errada o binario_da_release nao identificaria release nenhuma
  # - a guarda recusaria tudo, corretamente, mas pelo motivo errado.
  if grep -q '^REL_RAIZ="\${REL_RAIZ:-/home/michael/\.fugates-unified-dev-read}"' "$C"; then
    ok "o leitura-dev fixa REL_RAIZ na raiz do DEV antes dos marcadores"
  else
    ruim "o leitura-dev fixa REL_RAIZ na raiz do DEV" "nao achei a atribuicao esperada"
  fi
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))


# ==================================================================== o veredito do conferir
#
# A REGRESSAO QUE ESTES CASOS GUARDAM. Em 01/12/2026 o conferir do DEV110 rodou na VM, achou o
# processo de sessao na 18762, disse "e este o problema" - e fechou com "1 pendencia(s). Nao
# aplique antes de resolve-las". Mandou nao aplicar por causa exatamente do que o aplicar resolve.
#
# Nenhuma linha estava errada sozinha; o que estava errado era o veredito contradizer o
# diagnostico, porque "ha o que fazer" e "ha impedimento" eram contados no mesmo lugar. O
# operador le a ultima linha, entao esse tipo de engano e pior do que nao concluir nada.
#
# O veredito nao le nada do sistema - so tres contadores -, e e por isso que da para percorrer
# todas as combinacoes aqui.
echo
echo "=============================================================="
echo " o veredito do conferir do DEV110"
echo "=============================================================="
(
  FALHAS=0
  DEV_SH="$AQUI/../dev-read-api-todos/instalar-leitura-dev.sh"
  [ -f "$DEV_SH" ] || { echo "Falta o $DEV_SH."; exit 1; }
  eval "$(sed -n '/^veredito_do_conferir()/,/^}/p' "$DEV_SH")"
  PORTA=18762; UNIDADE=fugates-leitura-dev110

  # $1=falhas $2=alvos $3=interrompe -> imprime a saida
  # O quarto argumento e o SESSAO: quem esta na porta e um processo de sessao (1) ou a
  # propria unidade (0). A frase sobre a volta depende dele desde 01/12/2026.
  MARCA=MARCA_DE_ENSAIO
  v() { FALHAS_ANTES="$FALHAS"; FALHAS="$1" ALVOS="$2" INTERROMPE="$3" SESSAO="${4:-0}" veredito_do_conferir 2>&1 || true; FALHAS="$FALHAS_ANTES"; }

  echo "-- com impedimento"
  s="$(v 1 0 0)"
  case "$s" in *"impedimento"*) ok "diz impedimento" ;; *) ruim "diz impedimento" "disse: $s" ;; esac
  case "$s" in *"Nao aplique"*) ok "manda nao aplicar" ;; *) ruim "manda nao aplicar" "disse: $s" ;; esac

  echo "-- nada a fazer: a unidade ja atende a porta"
  s="$(v 0 0 0)"
  case "$s" in *"Nada a fazer"*) ok "diz que nao ha o que fazer" ;; *) ruim "diz que nao ha o que fazer" "disse: $s" ;; esac
  case "$s" in *AUTORIZO_INTERRUPCAO*) ruim "nao oferece aplicar" "ofereceu sem haver o que consertar" ;; *) ok "nao oferece aplicar" ;; esac

  echo "-- O CASO DA REGRESSAO: processo de sessao na porta, nada mais errado"
  s="$(v 0 1 1)"
  case "$s" in
    *"Nao aplique"*) ruim "NAO manda nao aplicar" "mandou nao aplicar pelo que o aplicar resolve - a regressao de 01/12 voltou" ;;
    *) ok "nao manda nao aplicar" ;;
  esac
  case "$s" in *"Sem impedimentos"*) ok "diz que nao ha impedimento" ;; *) ruim "diz que nao ha impedimento" "disse: $s" ;; esac
  case "$s" in *"MARCA="*"aplicar"*|*"aplicar MARCA="*) ok "o comando impresso leva o MARCA" ;; *) ruim "o comando impresso leva o MARCA" "disse: $s" ;; esac
  case "$s" in *"fica fora"*) ok "avisa da interrupcao da porta" ;; *) ruim "avisa da interrupcao" "disse: $s" ;; esac
  s2="$(v 0 1 1 1)"
  case "$s2" in *"volta automatica"*) ok "processo de sessao: avisa que nao ha volta automatica" ;; *) ruim "processo de sessao: avisa que nao ha volta automatica" "disse: $s2" ;; esac
  case "$s" in *"propria unidade"*) ok "unidade: diz que o systemd a levanta de volta" ;; *) ruim "unidade: diz que o systemd a levanta de volta" "disse: $s" ;; esac

  echo "-- porta vazia: aplicar nao derruba nada"
  s="$(v 0 1 0)"
  case "$s" in *"nao derruba nada"*) ok "diz que nao derruba nada" ;; *) ruim "diz que nao derruba nada" "disse: $s" ;; esac
  case "$s" in *"fica fora"*) ruim "nao avisa de interrupcao que nao havera" "avisou a toa" ;; *) ok "nao avisa de interrupcao que nao havera" ;; esac

  echo "-- impedimento vence alvo, e nao o contrario"
  s="$(v 1 1 1)"
  case "$s" in
    *AUTORIZO_INTERRUPCAO*) ruim "nao oferece aplicar havendo impedimento" "ofereceu mesmo com impedimento" ;;
    *) ok "nao oferece aplicar havendo impedimento" ;;
  esac
  exit "$FALHAS"
) || FALHAS=$((FALHAS+$?))

# ==================================================================== "volta no reboot" provado
#
# A LACUNA QUE ESTES CASOS FECHAM. Na aplicacao real de 01/12/2026 o script subiu a unidade,
# provou pelo /proc qual binario estava no ar, e declarou "volta no reboot: sim" - sem nunca ter
# conferido isso. O enable tinha sido chamado com ">/dev/null 2>&1 || true", e sobreviver ao
# reboot era o motivo INTEIRO da unidade existir.
#
# A primeira correcao errou para o outro lado, aceitando enabled-runtime, static, indirect e alias
# como prova. Nenhum dos quatro prova: o primeiro vive em /run e o reboot o apaga; os outros tres
# dizem que quem sobe e outra coisa, ou que nao ha [Install]. So "enabled" prova.
echo
echo "=============================================================="
echo " o DEV110 volta no reboot (is-enabled)"
echo "=============================================================="
(
  FALHAS=0
  DEV_SH="$AQUI/../dev-read-api-todos/instalar-leitura-dev.sh"
  eval "$(sed -n '/^julgar_is_enabled()/,/^}/p' "$DEV_SH")"
  UNIDADE=fugates-leitura-dev110
  ok_()  { printf '   ok    %s\n' "$1"; }
  # O julgar_is_enabled usa ok/nao/nota do instalador; aqui eles viram captura.
  ok()   { echo "OK:$*"; }
  nao()  { echo "NAO:$*"; }
  nota() { echo "nota:$*"; }

  aceita() {  # $1=valor  $2=deve aceitar? sim|nao
    s="$(julgar_is_enabled "$1" 2>&1 || true)"
    case "$s" in OK:*) r=sim ;; *) r=nao ;; esac
    if [ "$r" = "$2" ]; then ok_ "is-enabled=${1:-<vazio>} -> $( [ "$2" = sim ] && echo aceita || echo recusa )"
    else printf '   FALHA is-enabled=%s deveria %s\n' "${1:-<vazio>}" "$2"; FALHAS=$((FALHAS+1)); fi
  }

  aceita enabled sim
  aceita enabled-runtime nao
  aceita static nao
  aceita indirect nao
  aceita alias nao
  aceita disabled nao
  aceita masked nao
  aceita "" nao

  echo "-- e explica o porque, em vez de so recusar"
  s="$(julgar_is_enabled enabled-runtime 2>&1 || true)"
  case "$s" in *"/run"*) ok_ "diz que o enabled-runtime morre no reboot" ;; *) printf '   FALHA nao explicou o enabled-runtime\n'; FALHAS=$((FALHAS+1)) ;; esac
  s="$(julgar_is_enabled static 2>&1 || true)"
  case "$s" in *"[Install]"*) ok_ "diz que static e falta de [Install]" ;; *) printf '   FALHA nao explicou o static\n'; FALHAS=$((FALHAS+1)) ;; esac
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
