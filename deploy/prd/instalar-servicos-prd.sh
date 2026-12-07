#!/usr/bin/env bash
# Instala os servicos do ambiente de PRODUCAO na vmfugatesprodfbc: o receptor e o motor do SD.
#
# E O IRMAO DE PRODUCAO do deploy/qas-dev/instalar-servicos-qas.sh, e nao uma copia dele. O que
# NAO foi copiado, e por que:
#
#   - a GUARDA DE RELEASE nao esta aqui dentro. Ela vive no ambiente-prd.sh, que este arquivo
#     carrega por source. O instalador do QAS leva uma copia propria, e o comentario dela diz: "se
#     um dia consolidar, o lugar e o ambiente-qas.sh, que os dois ja carregam". No lado do PRD ha
#     uma copia so, e o testar-guarda-release.sh compara as quatro funcao por funcao;
#
#   - a DERIVACAO A PARTIR DAS UNIDADES DO DEV110 nao existe aqui. O instalador do QAS le Type=,
#     WorkingDirectory= e os valores de ambiente das unidades do DEV que rodam na MESMA maquina
#     ("nao adivinhar aqui... derivar custa uma linha; adivinhar custa uma hora"). Nesta maquina
#     nao ha unidade do DEV nem de QAS para derivar de - nem deve haver. Entao o que era derivado
#     passa a ser DECLARADO, e o que nao se pode declarar com honestidade fica PENDENTE.
#
# O QUE ESTE SCRIPT NAO FAZ, por decisao do operador em 07/12/2026: nao configura URL do SAP, URL
# do Guardian nem credencial. O par SAP produtivo nao existe no codigo (AmbientesSap.AguardandoPar)
# porque um par provisorio seria um par APROVADO - passaria o EhAprovado e gravaria no endereco
# errado com toda a confianca. Os modelos de ambiente nascem com <<PENDENTE>> nesses campos, e o
# "aplicar" RECUSA enquanto houver um - fail-closed, igual ao perfil do desktop.
#
# OS HASHES DOS PACOTES NAO VEM PREENCHIDOS, e isto e diferente do irmao do QAS, onde SHA_CB e
# SHA_MT sao literais no arquivo. Eu nao invento hash de pacote que nao existe: seria um numero com
# cara de garantia e sem nada atras. Em vez disso o "conferir" CALCULA o sha256 dos pacotes que
# achar e imprime, voce prega o valor aqui (ou passa por variavel), e o "preparar" recusa enquanto
# o pino estiver vazio ou diferente. A propriedade que o irmao tem - nenhum pacote sem pino chega a
# producao - fica de pe; o que muda e quem escreve o numero.
#
# Uso:  sudo ./instalar-servicos-prd.sh conferir
#       sudo ./instalar-servicos-prd.sh preparar
#       sudo ./instalar-servicos-prd.sh aplicar MARCA=PRD_20261207_...
#       sudo ./instalar-servicos-prd.sh reverter MARCA=<a anterior>
set -euo pipefail

# ------------------------------------------------------------------------------- argumentos

_ARGS=()
MARCA="${MARCA:-}"
for a in "$@"; do
  case "$a" in
    MARCA=*) MARCA="${a#MARCA=}" ;;
    *) _ARGS+=("$a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}

TABELA="$(dirname "$0")/ambiente-prd.sh"
[ -f "$TABELA" ] || { echo "Falta a tabela do ambiente: $TABELA" >&2; exit 1; }
# shellcheck source=ambiente-prd.sh
. "$TABELA"

# OS PINOS DOS PACOTES, dos dois .tgz montados em 07/12/2026 a partir de bc5ea31.
#
# O NUMERO CERTO E ESTE, e nao uma copia no remetente. Em 06/11/2026 um remetente levava o SHA
# esperado escrito dentro dele, o pacote foi reconstruido, os dois numeros divergiram e a
# publicacao instalou o PACOTE ANTIGO duas vezes, dizendo sucesso nas duas.
#
# Refez o pacote? Troque o pino aqui. A sobreposicao por variavel continua, para um ensaio.
SHA_CB="${SHA_CB:-0ec84d0b7dbaea8a5310a8f088070902616d3f8c4eeefda84594d48c95acc969}"
SHA_MT="${SHA_MT:-c8683bbde2dd280eed7a2b007dad469388a160c6ad5d93d0e33c8b4da3abd353}"

PACOTE_CB="${PACOTE_CB:-/home/michael/fugates-callback-prd.tgz}"
PACOTE_MT="${PACOTE_MT:-/home/michael/fugates-motor-prd.tgz}"
REL_CB="${REL_CB:-$REL_RAIZ/FugaTES.Callback.Http}"
REL_MT="${REL_MT:-$REL_RAIZ/FugaTES.HostIntegracao}"

ENV_PRD="${ENV_PRD:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
# A CONTA DE SERVICO E DEDICADA, E NAO A DO OPERADOR.
#
# Isto era "michael" ate 07/12/2026, e nasceu errado. As tres unidades do QAS na vm-fugatesbio
# rodam como fugates-http; so as do PRD rodavam como a conta de login do operador - que esta no
# grupo sudo. Um servico de producao exposto numa porta HTTP nao roda com privilegio de
# administrador, e nao escreve no home de ninguem. O nome tem de ser o mesmo do QAS, porque a
# conferir-paridade-ambientes compara os dois lados.
USUARIO_SERVICO="${USUARIO_SERVICO:-fugates-http}"

# ------------------------------------------------------------------------ o que para o script

CONCLUIDO=0
FALHOU=""
# $LINENO dentro de um trap EXIT aponta para a linha do PROPRIO trap, nao para a que falhou. Quem
# guarda a linha de verdade e o trap ERR; set -E faz ele valer dentro de funcoes e subshells.
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

# Parada EXPLICADA: o script decidiu parar e a razao esta dita. Diferente do INTERROMPIDO acima,
# que e defeito meu.
parar() { CONCLUIDO=1; [ -z "${1:-}" ] || { echo; echo "$1"; }; exit "${2:-2}"; }

[ "$(id -u)" = 0 ] || parar "Rode com sudo." 1

# A MAQUINA, ANTES DE QUALQUER LEITURA DE ESTADO. A tabela traz a recusa pronta e explicada; aqui
# so se decide parar. Rodar isto na vm-fugatesbio criaria as unidades de producao ao lado das de
# QAS, apontando para o banco de producao.
exigir_maquina_de_producao || parar "" 1

ativo()      { systemctl is-active "$1" 2>/dev/null || true; }
habilitado() { systemctl is-enabled "$1" 2>/dev/null || true; }
existe_unidade() { [ -f "$UNIDADES/$1.service" ]; }

hash_de() { [ -f "$1" ] && sha256sum "$1" | cut -d' ' -f1 || true; }

# ----------------------------------------------------------------- os modelos de ambiente
#
# O QUE VAI NOS ARQUIVOS E O QUE NAO VAI. Porta, banco e papel saem da tabela, que por sua vez
# concorda com as listas do codigo. O que depende do SAP produtivo entra como <<PENDENTE>>, e nao
# como valor do vizinho: um modelo com a URL do QAS dentro seria aceito pelo aplicar (a guarda dele
# olha o sufixo da rota, nao o host) e o processo falaria com homologacao em nome da producao.
#
# SENHA NENHUMA E ESCRITA AQUI. O arquivo nasce com PGPASSWORD=<<PENDENTE>> e quem preenche e voce,
# com o arquivo em 600 root:root. Nada do que este script escreve passa pela tela.
modelo_receptor() {
  cat <<EOF
# Ambiente do receptor do PRD - $UNIDADE_CB
# Gerado por instalar-servicos-prd.sh. Todo campo marcado PENDENTE tem de ser preenchido por voce.
FUGATES_AMBIENTE=$NOME
FUGATES_RECEPTOR_PORTA=$PORTA_RECEPTOR
FUGATES_BANCO=$BANCO
FUGATES_PAPEL=$PAPEL_ACM
PGPASSWORD=<<PENDENTE-SENHA-DO-$PAPEL_ACM>>
# O Guardian: a rota de retorno e NOSSA e ja existe; a base e dele e ainda nao.
FUGATES_GUARDIAN_BASEURL=<<PENDENTE-GUARDIAN-BASEURL-PRD>>
FUGATES_ROTA_RETORNO_SD=$ROTA_RETORNO_SD
EOF
}

modelo_motor() {
  cat <<EOF
# Ambiente do motor do SD do PRD - $UNIDADE_SD
# Gerado por instalar-servicos-prd.sh. Todo campo marcado PENDENTE tem de ser preenchido por voce.
FUGATES_AMBIENTE=$NOME
FUGATES_BANCO=$BANCO
FUGATES_PAPEL=$PAPEL_SD
PGPASSWORD=<<PENDENTE-SENHA-DO-$PAPEL_SD>>
# O PAR SAP. Os dois juntos, ou nenhum: origem aprovada com client de OUTRO ambiente e o que a
# conferencia separada deixava passar. Ver AmbientesSap.Por(origin, client).
FUGATES_SAP_BASEURL=<<PENDENTE-SAP-BASEURL-PRD>>
FUGATES_SAP_CLIENT=<<PENDENTE-SAP-CLIENT-PRD>>
FUGATES_URL_RETORNO=<<PENDENTE-URL-RETORNO-PRD>>$ROTA_RETORNO_SD
EOF
}

# A unidade do receptor. Type=simple e o que o receptor do DEV110 usa; aqui ele e DECLARADO porque
# nao ha unidade do DEV nesta maquina para derivar - ver o cabecalho.
unidade_receptor() {
  cat <<EOF
[Unit]
Description=FugaTES - receptor de callback do PRD (porta $PORTA_RECEPTOR)
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
User=$USUARIO_SERVICO
WorkingDirectory=$REL_CB/$MARCA
EnvironmentFile=$ENV_PRD/callback.env
ExecStart=/usr/bin/dotnet $REL_CB/$MARCA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:$PORTA_RECEPTOR
# Restart=always, e nao on-failure: o receptor que morre por excecao nao tratada tem de voltar.
# Conferir isto pelo TEXTO da unidade nao prova nada - um drop-in pode redefinir. O "aplicar" olha
# o efeito, com systemctl show -p Restart.
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
}

unidade_motor() {
  cat <<EOF
[Unit]
Description=FugaTES - motor de protocolo do SD do PRD
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
User=$USUARIO_SERVICO
WorkingDirectory=$REL_MT/$MARCA
EnvironmentFile=$ENV_PRD/motor.env
ExecStart=$REL_MT/$MARCA/FugaTES.HostIntegracao
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
}

# --------------------------------------------------------------------------- pendencias

# Um arquivo de ambiente com <<PENDENTE>> dentro NAO PODE SUBIR. E o mesmo fail-closed do perfil do
# desktop: melhor o servico nao iniciar do que iniciar falando com o lugar errado.
# SO LINHA DE ATRIBUICAO CONTA, e nao qualquer linha que mencione a palavra.
#
# A primeira versao fazia "grep -c '<<PENDENTE'", e isso contava o COMENTARIO do proprio modelo,
# que explica o que PENDENTE significa. O operador preencheria os dois campos de verdade e o
# aplicar continuaria recusando - uma guarda que NAO PODE SER SATISFEITA, que e pior do que guarda
# nenhuma: ela ensina a contornar o script. Pego exercitando o preparar seguido do aplicar.
pendencias_de() { grep -cE '^[A-Za-z_][A-Za-z0-9_]*=.*<<PENDENTE' "$1" 2>/dev/null || true; }

exigir_sem_pendencia() {
  local f="$1" n
  n="$(pendencias_de "$f")"
  [ "${n:-0}" = 0 ] && return 0
  echo "   $f tem $n campo(s) <<PENDENTE>>:"
  grep -nE '^[A-Za-z_][A-Za-z0-9_]*=.*<<PENDENTE' "$f" | sed -E 's/=.*/=<<PENDENTE...>>/' | sed 's/^/      /'
  return 1
}

# ------------------------------------------------------------------------------- conferir

mostrar_estado() {
  echo "=============================================================="
  echo " AMBIENTE DE PRODUCAO - $NOME em $(hostname)"
  echo "=============================================================="
  echo "  receptor ......... porta $PORTA_RECEPTOR     banco $BANCO / $PAPEL_ACM"
  echo "  motor do SD ...... banco $BANCO / $PAPEL_SD"
  echo "  rota de retorno .. $ROTA_RETORNO_SD"
  if id -u "$USUARIO_SERVICO" >/dev/null 2>&1; then
    if id -nG "$USUARIO_SERVICO" 2>/dev/null | tr ' ' '\n' | grep -qx sudo; then
      echo "  conta ............ $USUARIO_SERVICO NO GRUPO SUDO - o preparar vai recusar"
    else
      echo "  conta ............ $USUARIO_SERVICO (uid $(id -u "$USUARIO_SERVICO")), fora do sudo"
    fi
  else
    echo "  conta ............ $USUARIO_SERVICO ainda nao existe - o preparar cria"
  fi
  if [ -z "$SAP_CLI" ] && [ -z "$SAP_URL" ]; then
    echo "  par SAP .......... AUSENTE, de proposito (AmbientesSap.AguardandoPar)"
  else
    echo "  par SAP .......... client $SAP_CLI"
  fi
  echo
  echo "  unidades:"
  for u in "$UNIDADE_CB" "$UNIDADE_SD" "$UNIDADE_COMANDO"; do
    if existe_unidade "$u"; then
      printf '    %-36s %s / %s\n' "$u" "$(ativo "$u")" "$(habilitado "$u")"
    else
      printf '    %-36s nao instalada\n' "$u"
    fi
  done
  echo
  echo "  vizinho nesta maquina:"
  # NENHUMA UNIDADE DE QAS OU DEV DEVERIA EXISTIR AQUI. Nos QAS a pergunta era "o vizinho alcanca
  # o meu?"; aqui cabe a mais forte - vizinho nenhum mora nesta maquina.
  local alheias
  alheias="$(systemctl list-unit-files 'fugates-*' --no-legend 2>/dev/null \
    | awk '{print $1}' | grep -vE -- "-$SUF_UNIDADE\.service|-$SUF_UNIDADE-" | tr '\n' ' ' || true)"
  if [ -n "${alheias// /}" ]; then
    echo "    ATENCAO: unidade que nao e do PRD nesta maquina: $alheias"
  else
    echo "    nenhuma unidade de QAS ou DEV, como deve ser."
  fi
  echo
  echo "  pacotes:"
  for par in "CB:$PACOTE_CB:$SHA_CB" "MT:$PACOTE_MT:$SHA_MT"; do
    local qual="${par%%:*}" resto="${par#*:}" arq pino h
    arq="${resto%%:*}"; pino="${resto#*:}"
    if [ ! -f "$arq" ]; then
      printf '    %-4s %s\n         AUSENTE\n' "$qual" "$arq"
      continue
    fi
    h="$(hash_de "$arq")"
    printf '    %-4s %s\n' "$qual" "$arq"
    printf '         sha256 %s\n' "$h"
    if [ -z "$pino" ]; then
      printf '         PINO VAZIO - pregue este valor em SHA_%s antes de preparar\n' "$qual"
    elif [ "$pino" = "$h" ]; then
      printf '         pino confere\n'
    else
      printf '         PINO DIFERENTE do arquivo - nao vou preparar\n'
    fi
  done
  echo
  echo "  ambiente:"
  for f in "$ENV_PRD/callback.env" "$ENV_PRD/motor.env"; do
    if [ -f "$f" ]; then
      printf '    %-34s %s pendencia(s)\n' "$f" "$(pendencias_de "$f")"
    else
      printf '    %-34s nao existe\n' "$f"
    fi
  done
  echo
  echo "  release que de fato subiria:"
  for par in "$UNIDADE_CB:$REL_CB" "$UNIDADE_SD:$REL_MT"; do
    local u="${par%%:*}" raiz="${par#*:}"
    existe_unidade "$u" || { printf '    %-36s unidade ausente\n' "$u"; continue; }
    local venceu
    venceu="$(dropin_que_vence "$u")"
    printf '    %-36s %s\n' "$u" "$(binario_da_release "$(argv_efetivo "$u")")"
    # IF EXPLICITO, E NAO "[ ... ] && printf".
    #
    # Sendo a ULTIMA instrucao do laco, um && que curto-circuita devolve 1, esse 1 vira o retorno
    # da funcao e o set -e derruba o script inteiro - depois de imprimir tudo, o que faz parecer
    # defeito de outra coisa. Medido em 07/12/2026 no conferir do PRD: a falha so apareceu quando
    # as unidades passaram a existir sem drop-in, porque antes o "continue" fechava o laco com 0.
    # Mesma familia do && solto que matou onze instaladores em 30/11/2026 - ver ambiente-prd.sh.
    if [ -n "$venceu" ]; then
      printf '    %-36s   vence o drop-in %s\n' "" "$venceu"
    fi
  done
}

# ---------------------------------------------------------------------------------- modos

case "${1:-}" in

conferir)
  mostrar_estado
  echo
  echo "Nada foi alterado."
  CONCLUIDO=1
  ;;

preparar)
  # OS PINOS PRIMEIRO. Pacote sem pino nao entra em producao: e o unico ponto onde se sabe que o
  # .tgz que chegou e o que saiu da compilacao, e nao um que ficou de uma rodada anterior.
  for par in "CB:$PACOTE_CB:$SHA_CB" "MT:$PACOTE_MT:$SHA_MT"; do
    qual="${par%%:*}"; resto="${par#*:}"; arq="${resto%%:*}"; pino="${resto#*:}"
    [ -f "$arq" ] || parar "Falta o pacote $qual: $arq
  Compile e traga o .tgz, depois rode o conferir para ver o sha256."
    [ -n "$pino" ] || parar "O pino SHA_$qual esta VAZIO, e eu nao preparo pacote sem pino.
  O sha256 de $arq e:
    $(hash_de "$arq")
  Pregue-o em SHA_$qual neste script, ou passe de proposito nesta invocacao:
    sudo SHA_$qual=$(hash_de "$arq") $0 preparar"
    h="$(hash_de "$arq")"
    [ "$pino" = "$h" ] || parar "O pacote $qual NAO e o do pino.
    pino ... $pino
    arquivo $h
  Ou o pacote trocou, ou o pino envelheceu. Nada foi alterado."
  done

  MARCA="${MARCA:-${NOME}_$(date -u +%Y%m%d_%H%M%SZ)}"
  echo "marca ... $MARCA"
  echo

  # A CONTA DE SERVICO EXISTE ANTES DA RELEASE, senao a unidade falha no primeiro restart com
  # "Failed to determine user credentials" - erro que nao diz que falta criar o usuario. Conta de
  # sistema: sem senha, sem shell, sem home. Nada roda como o operador.
  echo "== conta de servico"
  if id -u "$USUARIO_SERVICO" >/dev/null 2>&1; then
    echo "   $USUARIO_SERVICO ja existe (uid $(id -u "$USUARIO_SERVICO"))"
  else
    useradd --system --no-create-home --shell /usr/sbin/nologin "$USUARIO_SERVICO"
    echo "   $USUARIO_SERVICO criado (uid $(id -u "$USUARIO_SERVICO")), sem shell e sem home"
  fi
  if id -nG "$USUARIO_SERVICO" 2>/dev/null | tr ' ' '\n' | grep -qx sudo; then
    parar "$USUARIO_SERVICO esta no grupo sudo. Uma conta de servico de producao nao pode estar."
  fi

  # O ESTADO ANTERIOR FICA ONDE ESTA. preparar nao mexe em unidade nem reinicia nada: ele so monta
  # a release nova ao lado da que roda, para o aplicar poder trocar - e poder voltar.
  echo "== desempacotando"
  for par in "$PACOTE_CB:$REL_CB" "$PACOTE_MT:$REL_MT"; do
    arq="${par%%:*}"; raiz="${par#*:}"
    destino="$raiz/$MARCA"
    [ -d "$destino" ] && parar "Ja existe $destino. Escolha outra MARCA."
    mkdir -p "$destino"
    tar -xzf "$arq" -C "$destino"
    echo "   $destino  ($(find "$destino" -type f | wc -l) arquivo(s))"

    # O APPHOST TEM DE SER EXECUTAVEL, E NAO SE SUPOE QUE O PACOTE TRAGA O BIT.
    #
    # Medido em 07/12/2026, montando o pacote do PRD: o tgz gravou o FugaTES.HostIntegracao
    # como 644. O chmod local nao pega no NTFS, logo o bit se perde em qualquer pacote feito
    # no Windows, sem aviso. A unidade do motor chama o apphost direto, sem dotnet, entao 644
    # nao atrapalha nem o desempacotar nem o conferir: aparece como "Permission denied" so no
    # restart, com a release nova ja no lugar da que rodava. Aqui custa uma linha.
    if [ -f "$destino/FugaTES.HostIntegracao" ]; then
      chmod 755 "$destino/FugaTES.HostIntegracao"
      echo "   apphost executavel: $(stat -c '%a' "$destino/FugaTES.HostIntegracao")"
    fi

    # O DONO DOS ARQUIVOS E A CONTA DE SERVICO, e nao o que veio dentro do tar.
    #
    # tar -xzf como root preserva o dono gravado no arquivo. Os pacotes sao montados no Windows,
    # onde nao ha uid de Linux: medido em 07/12/2026, a release nasceu com uid 197609, que nao
    # existe nesta maquina. Os modos 644/755 deixam o servico ler de qualquer jeito, entao isso
    # nao quebra nada hoje e por isso passaria batido - mas um dono inexistente no diretorio de
    # producao e so divida.
    # USUARIO E GRUPO, nao so o usuario. "chown -R nome" deixa o GRUPO como estava, e o grupo que
    # veio no tar e o gid do Windows: medido em 07/12/2026, a release ficou fugates-http:UNKNOWN
    # depois do primeiro chown, que e metade do conserto.
    chown -R "$USUARIO_SERVICO:$USUARIO_SERVICO" "$destino"
    echo "   dono: $(stat -c '%U:%G' "$destino")"
  done

  echo "== modelos de ambiente"
  mkdir -p "$ENV_PRD"
  chmod 750 "$ENV_PRD"
  for par in "callback.env:modelo_receptor" "motor.env:modelo_motor"; do
    f="$ENV_PRD/${par%%:*}"; gera="${par#*:}"
    if [ -f "$f" ]; then
      echo "   $f JA EXISTE - nao sobrescrevo arquivo de ambiente preenchido."
    else
      "$gera" > "$f"
      chown root:root "$f"; chmod 600 "$f"
      echo "   $f escrito, com $(pendencias_de "$f") campo(s) PENDENTE"
    fi
  done

  echo "== unidades (escritas, NAO recarregadas nem reiniciadas)"
  unidade_receptor > "$UNIDADES/$UNIDADE_CB.service"
  unidade_motor    > "$UNIDADES/$UNIDADE_SD.service"
  echo "   $UNIDADES/$UNIDADE_CB.service"
  echo "   $UNIDADES/$UNIDADE_SD.service"

  echo
  echo "=============================================================="
  echo " PREPARADO. Nada esta no ar ainda."
  echo "=============================================================="
  echo
  echo "Preencha os <<PENDENTE>> antes de aplicar - o aplicar recusa com eles:"
  echo "  sudo nano $ENV_PRD/callback.env"
  echo "  sudo nano $ENV_PRD/motor.env"
  echo
  echo "Depois:"
  echo "  sudo $0 aplicar MARCA=$MARCA"
  CONCLUIDO=1
  ;;

aplicar)
  [ -n "$MARCA" ] || parar "Falta dizer a marca: sudo $0 aplicar MARCA=<a do preparar>"
  for d in "$REL_CB/$MARCA" "$REL_MT/$MARCA"; do
    [ -d "$d" ] || parar "Nao existe $d. A marca esta certa? Rode o preparar primeiro."
  done

  # AS PENDENCIAS, ANTES DE TOCAR NO SYSTEMD. Subir com <<PENDENTE>> dentro faria o servico falar
  # com o lugar errado, ou nao falar com nenhum - e o segundo caso pareceria defeito de rede.
  echo "== os arquivos de ambiente estao preenchidos?"
  falta=0
  for f in "$ENV_PRD/callback.env" "$ENV_PRD/motor.env"; do
    [ -f "$f" ] || { echo "   $f NAO EXISTE"; falta=1; continue; }
    exigir_sem_pendencia "$f" || falta=1
  done
  [ "$falta" = 0 ] || parar "Preencha os campos acima antes de aplicar. Nada foi alterado." 1
  echo "   os dois preenchidos."

  # Guarda as marcas que estao no ar AGORA, para o reverter ter para onde voltar.
  ANTES_CB="$(binario_da_release "$(argv_efetivo "$UNIDADE_CB")")"
  ANTES_MT="$(binario_da_release "$(argv_efetivo "$UNIDADE_SD")")"

  # AS UNIDADES SAO REESCRITAS AQUI, PARA A MARCA PEDIDA, e nao herdadas do ultimo preparar.
  #
  # A primeira versao nao fazia isto, e com ela o REVERTER NAO VOLTAVA. O preparar escreve a
  # unidade com a marca dele; o aplicar apenas CONFERIA. Entao "aplicar MARCA=<anterior>" - que e
  # exatamente o que o reverter faz - encontrava a unidade apontando para a marca NOVA e recusava,
  # corretamente, para sempre. Um caminho de volta que nunca volta e pior do que nenhum: ele e
  # oferecido na mensagem de falha, no pior momento, e falha de novo.
  #
  # Reescrever aqui nao enfraquece a guarda seguinte. Ela compara o que o SYSTEMD carregou com o
  # que este script pretende, e um drop-in que redefina ExecStart continua vencendo a unidade-base
  # - que e o caso de 01/12/2026 e segue sendo pego.
  echo "== escrevendo as unidades para $MARCA"
  unidade_receptor > "$UNIDADES/$UNIDADE_CB.service"
  unidade_motor    > "$UNIDADES/$UNIDADE_SD.service"

  echo "== daemon-reload"
  # SEM ELE o argv_efetivo devolve a definicao VELHA, e a conferencia abaixo aprovaria a release
  # que ja estava - foi metade do engano de 01/12/2026 no QAS130.
  systemctl daemon-reload

  echo "== a unidade carregada subiria a release pretendida?"
  ok=0
  conferir_release_efetiva "$UNIDADE_CB" "/usr/bin/dotnet $REL_CB/$MARCA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:$PORTA_RECEPTOR" || ok=1
  conferir_release_efetiva "$UNIDADE_SD" "$REL_MT/$MARCA/FugaTES.HostIntegracao" || ok=1
  [ "$ok" = 0 ] || parar "Nao reinicio sem que a unidade carregada aponte para a release pretendida.
  Nada foi alterado: os servicos continuam como estavam." 1
  echo "   as duas apontam para $MARCA."

  echo "== reiniciando"
  systemctl enable "$UNIDADE_CB" "$UNIDADE_SD" >/dev/null 2>&1 || true
  systemctl restart "$UNIDADE_CB"
  systemctl restart "$UNIDADE_SD"
  sleep 3

  echo "== o processo no ar E a release pretendida?"
  prova=0
  provar_release_em_execucao "$UNIDADE_CB" "/usr/bin/dotnet $REL_CB/$MARCA/FugaTES.Callback.Http.dll --urls http://127.0.0.1:$PORTA_RECEPTOR" || prova=1
  provar_release_em_execucao "$UNIDADE_SD" "$REL_MT/$MARCA/FugaTES.HostIntegracao" || prova=1

  echo "== Restart=always vale de fato?"
  # PELO EFEITO, e nao pelo texto da unidade: dentro de um arquivo de unidade a ULTIMA atribuicao
  # de uma diretiva vence, e um drop-in pode redefinir sem aparecer no que este script escreveu.
  for u in "$UNIDADE_CB" "$UNIDADE_SD"; do
    r="$(systemctl show "$u" -p Restart --value 2>/dev/null)"
    printf '   %-36s Restart=%s\n' "$u" "${r:-<vazio>}"
    [ "$r" = always ] || prova=1
  done

  echo "== a porta privada responde?"
  if command -v curl >/dev/null 2>&1; then
    cod="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://127.0.0.1:$PORTA_RECEPTOR/" || true)"
    echo "   127.0.0.1:$PORTA_RECEPTOR -> ${cod:-sem resposta}"
    # 200 ou 404 provam que ALGO atende; a prova de QUAL binario atende ja foi feita acima, pelo
    # /proc. Em 01/12/2026 o HTTP 200 foi exatamente o que enganou: ele responde igual com o
    # binario velho.
    case "${cod:-000}" in 000) prova=1 ;; esac
  else
    echo "   curl ausente - sem esta conferencia."
  fi

  if [ "$prova" != 0 ]; then
    echo
    echo "ALGO NAO SE PROVOU. As marcas que estavam no ar antes desta tentativa:"
    echo "   $UNIDADE_CB .. ${ANTES_CB:-<nao identificada>}"
    echo "   $UNIDADE_SD .. ${ANTES_MT:-<nao identificada>}"
    parar "Confira a saida acima antes de seguir. Para voltar, use a marca anterior:
    sudo $0 aplicar MARCA=<a anterior>" 1
  fi

  echo
  echo "=============================================================="
  echo " NO AR: $MARCA"
  echo "=============================================================="
  echo
  echo "A release foi provada pelo /proc dos processos, e nao pelo texto das unidades."
  echo
  echo "O que este ambiente AINDA NAO FAZ: falar com o SAP. O par produtivo nao existe no codigo"
  echo "(AmbientesSap.AguardandoPar), de proposito - ver o cabecalho deste arquivo."
  CONCLUIDO=1
  ;;

reverter)
  [ -n "$MARCA" ] || parar "Falta dizer para qual marca voltar: sudo $0 reverter MARCA=<anterior>"
  for d in "$REL_CB/$MARCA" "$REL_MT/$MARCA"; do
    [ -d "$d" ] || parar "Nao existe $d - nao ha para onde voltar com esta marca."
  done
  echo "Voltar as duas unidades do PRD para $MARCA."
  printf 'Para confirmar, escreva exatamente: REVERTER %s\n> ' "$MARCA"
  read -r resposta
  [ "$resposta" = "REVERTER $MARCA" ] || parar "Nada foi alterado." 1
  # O reverter E um aplicar da marca anterior: mesmo caminho, mesmas provas. Um atalho que so
  # trocasse o ExecStart sem reprovar a release seria a volta sem a garantia da ida.
  exec "$0" aplicar "MARCA=$MARCA"
  ;;

*)
  CONCLUIDO=1
  echo "Uso: sudo $0 {conferir|preparar|aplicar|reverter} [MARCA=...]"
  echo
  echo "  conferir  o que ha nesta maquina, os pacotes e o sha256 deles. Nao altera nada."
  echo "  preparar  desempacota a release nova ao lado da que roda e escreve as unidades."
  echo "            Nao recarrega o systemd nem reinicia nada."
  echo "  aplicar   recarrega, confere que a unidade aponta para a release certa, reinicia e"
  echo "            PROVA pelo /proc qual binario subiu."
  echo "  reverter  o mesmo aplicar, com a marca anterior - mesmas provas."
  echo
  echo "Esta maquina e so de producao: a guarda de host recusa rodar na vm-fugatesbio."
  exit 2
  ;;
esac
