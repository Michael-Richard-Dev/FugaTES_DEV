#!/usr/bin/env bash
# Cria o conjunto de servicos de UM ambiente de qualidade: receptor e motor do SD.
#
# NAO TOCA EM NENHUMA UNIDADE DO DEV110. As unidades do QAS sao NOVAS, com nomes proprios,
# porta propria e EnvironmentFile proprio. O DEV continua exatamente onde esta.
#
# DESENHO, e por que assim:
#
#   MESMO BINARIO, configuracao diferente. E o desenho que construimos hoje: o ambiente de um
#   processo e o par que ele tem configurado. Entao o QAS nao ganha um build proprio - ele aponta
#   para o release novo, que traz as guardas de ambiente. O DEV so passa a usar esse release
#   depois que o QAS provar que ele esta bom.
#
#   UM EnvironmentFile, e nao catorze drop-ins. O receptor do DEV acumulou 14 drop-ins ao longo
#   de semanas, numa disputa de precedencia por quantidade de "z" no nome. O QAS nasce com UM
#   arquivo, montado a partir das CHAVES que o DEV usa hoje - o estado, nao o historico.
#
#   O NGINX REESCREVE o caminho. As rotas sao constantes no codigo (/venda e /recebimento), entao
#   o receptor de cada QAS serve os MESMOS caminhos, na porta dele. Quem traduz a rota com o
#   sufixo do ambiente (/venda-qas120, /venda-qas130) para /venda e o nginx - ver
#   instalar-rotas-qas.sh. Mexer na constante criaria duas verdades no codigo.
#
# NENHUM SEGREDO E LIDO OU COPIADO. Do ambiente do DEV saem so os NOMES das chaves; todo valor
# vai como <PREENCHER> e quem preenche e voce. O "aplicar" recusa subir com <PREENCHER> sobrando.
#
# Uso:  sudo ./instalar-servicos-qas.sh {conferir|preparar|aplicar|reverter}
set -euo pipefail
# O AMBIENTE vem da tabela compartilhada, e nao de uma copia aqui.
#
# PARAMETRIZADO E NAO CLONADO (09/11/2026), por decisao tomada depois de contar: sao 155 literais
# de ambiente nos cinco instaladores. Clonar seria 155 substituicoes a mao em arquivo novo, e UMA
# que escape aponta um servico do QAS130 para o banco ou a unidade do QAS120 - o cruzamento contra
# o qual o par (banco, papel) e a ultima defesa. Invocado sem AMB, o comportamento do QAS120 e o
# mesmo.
#
# A TABELA SAIU PARA ambiente-qas.sh antes da SEGUNDA copia existir: cinco instaladores
# parametrizados, cada um com a propria tabela, seria o mesmo defeito que a parametrizacao estava
# evitando. Ler de la tambem faz a porta deste receptor e a do canal de leitura virem do MESMO
# lugar - elas tem de concordar com IngressosPrivadosReceptor e LeituraPrivadaIngressos.
# O AMBIENTE PODE VIR COMO ARGUMENTO, e nao so como variavel.
#
# "sudo AMB=QAS130 ./script" depende da politica de ambiente do sudo, que com env_reset - o
# padrao - descarta o que nao estiver permitido. Nao vou apostar nisso: se a variavel nao
# atravessar, o script instala o QAS120 em SILENCIO, que e o pior desfecho possivel aqui.
#
# Entao "AMB=QAS130" tambem vale como argumento, em qualquer posicao, e ele e retirado da lista
# antes de o script ler $1 e $2. E a mesma decisao que o tratamento da MARCA tomou: discutir com
# o operador sobre sintaxe de shell nao e o trabalho.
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
  echo "pasta deste script. Sem ele eu nao sei qual ambiente instalar, e adivinhar seria o erro" >&2
  echo "mais caro possivel aqui." >&2
  exit 1
}
. "$TABELA"

PORTA_QAS="${PORTA_QAS:-$PORTA_RECEPTOR}"
REL_CB="${REL_CB:-/opt/fugates/releases/FugaTES.Callback.Http}"
REL_MT="${REL_MT:-/opt/fugates/releases/FugaTES.HostIntegracao}"
PACOTE_CB="${PACOTE_CB:-/home/michael/fugates-callback.tgz}"
PACOTE_MT="${PACOTE_MT:-/home/michael/fugates-motor.tgz}"
# PACOTES DE 26/11/2026, reconstruidos para o QAS110.
#
# Os anteriores eram de 10/11/2026 (2431dd34... e 03982bc2...) e NAO conheciam o QAS110: as
# tabelas de ambiente vivem no binario, entao um servico daquele ambiente subiria com aqueles
# pacotes e recusaria toda requisicao - para ele o QAS110 nao existe. A lista de arquivos dos dois
# pacotes continua identica a dos anteriores, conferida entrada por entrada.
# 03/12/2026: pacotes refeitos com o conserto do ToledoSapReturnWorker (queda de banco nao derruba
# mais o receptor) e com o texto ZNFE saindo sem os nossos dois rotulos de lacre.
SHA_CB='6510fc2bc864f44c70f34b8475ae474e4992885902a5ec9bd42b2a81c39fc0d9'
SHA_MT='2fe0da684c0563ab65d09c22aa1d5f5d9bd69671f0fd10cce57d4a0100ced51f'

DEV_CB=fugates-toledo-callback
DEV_MT=fugates-sd-protocolo
QAS_CB="$UNIDADE_CB"
QAS_MT="$UNIDADE_SD"

# Sobrepor estes dois e o que torna o script ENSAIAVEL fora da VM, contra systemd falso. Tres
# scripts meus falharam hoje por nao ter sido ensaiados; ensaio deixou de ser opcional.
ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"

# A ORIGEM DO SAP E A MESMA PARA OS DOIS QAS - um servidor servindo dois clients. Entre eles SO O
# CLIENT SEPARA, e e por isso que $SAP_QAS_CLI e o valor mais importante deste arquivo: errado,
# ele nao da recusa, da o OUTRO ambiente aprovado. Ver AmbientesSap.Qas130.
SAP_QAS_URL="$SAP_URL"
SAP_QAS_CLI="$SAP_CLI"
BANCO_QAS="$BANCO"
# PAPEL_SD e PAPEL_ACM vem da tabela compartilhada.
# Derivado do ENV_QAS, e nao escrito de novo: os dois TEM de concordar.
PASSFILE="${PASSFILE:-$ENV_QAS/pg.pass}"

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
# $LINENO dentro de um trap EXIT aponta para a linha do PROPRIO trap, nao para a que falhou: o
# primeiro ensaio acusou "linha 2". Numero errado desorienta mais do que numero nenhum, entao
# quem guarda a linha de verdade e o trap ERR. set -E faz ele valer dentro de funcoes e subshells.
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

usuario_de() { systemctl show "$1" -p User --value 2>/dev/null; }
ativo() { systemctl is-active "$1" 2>/dev/null || true; }

# As CHAVES de ambiente que uma unidade do DEV usa, sem nenhum valor.
chaves_de() {
  systemctl show "$1" -p EnvironmentFiles --value 2>/dev/null | tr ' ' '\n' | grep -E '^/' | while read -r f; do
    [ -f "$f" ] || continue
    grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' "$f" 2>/dev/null | tr -d ' =' || true
  done | sort -u
}

# O ExecStart efetivo de uma unidade, para o QAS nascer com os MESMOS argumentos.
argv_de() {
  systemctl show "$1" -p ExecStart --value 2>/dev/null \
    | sed -n 's/.*argv\[\]=\(.*\) ; ignore_errors.*/\1/p' | head -1
}

# >>> GUARDA_RELEASE_INICIO  (o testar-guarda-release.sh extrai deste marcador ao de fim)
# ------------------------------------------------------------------ a release que DE FATO roda
#
# POR QUE ISTO EXISTE. Em 01/12/2026, no QAS130, este script reescreveu as duas unidades-base,
# imprimiu as unidades novas na tela, reiniciou os servicos, conferiu que a rota respondia 200 e
# declarou "Pronto: os DOIS servicos estao ativos e a rota responde". Tudo verdade. E o binario no
# ar continuou o anterior.
#
# A causa: havia QUATRO drop-ins em /etc/systemd/system/<unidade>.service.d/, todos com
# "ExecStart=" vazio seguido de um novo ExecStart, cada um apontando para a sua propria release. O
# systemd aplica drop-in em ordem lexicografica do NOME, entao o de nome maior vence a
# unidade-base - e os nomes tinham uma escalada de "z" justamente para se vencerem entre si.
#
# NENHUMA DAS PROVAS QUE ESTE SCRIPT TINHA OLHAVA PARA ISSO. WorkingDirectory e HTTP 200 nao
# dizem qual DLL subiu: o primeiro e texto da unidade e o segundo responde igual com o binario
# velho. A unica prova de que a release trocou e o /proc/<MainPID>/cmdline do processo no ar.
#
# ESTA DUPLICADO no instalar-leitura-qas.sh, de proposito: o escopo desta rodada foram os dois
# instaladores, e nao um terceiro arquivo. Se um dia consolidar, o lugar e o ambiente-qas.sh, que
# os dois ja carregam - e enquanto houver duas copias, elas mudam JUNTAS.
REL_RAIZ="${REL_RAIZ:-/opt/fugates/releases}"
# O /proc vai por variavel pelo mesmo motivo que UNIDADES e ENV_QAS vao: para o ensaio poder
# apontar para uma arvore falsa. Em producao ninguem a define.
PROC_RAIZ="${PROC_RAIZ:-/proc}"

# O caminho que IDENTIFICA a release dentro de uma linha de comando: a primeira palavra sob o
# diretorio de releases. Cobre as duas formas - "dotnet <...>/X.dll --urls ..." do receptor e o
# executavel nativo "<...>/FugaTES.HostIntegracao" do motor.
#
# SO ESTE CAMINHO SAI DAQUI, e nunca a linha inteira: argumento de processo pode levar coisa que
# nao se imprime.
binario_da_release() {
  printf '%s\n' "$1" | tr ' \t' '\n\n' | grep -m1 -E "^$REL_RAIZ/" || true
}

# O ExecStart EFETIVO da unidade - unidade-base MAIS drop-ins, como o systemd a entende.
#
# E A MESMA LEITURA QUE O argv_de FAZ, e esta aqui de proposito em vez de chamar aquele: este
# bloco e duplicado no instalar-leitura-qas.sh, e as duas copias tem de ser IDENTICAS para poderem
# ser comparadas. Depender de uma funcao que existe so num dos arquivos foi o que o
# testar-guarda-release.sh acusou na primeira corrida - o bloco nao era autocontido, e blocos
# duplicados que divergem sao o defeito que esta guarda inteira existe para evitar.
argv_efetivo() {
  systemctl show "$1" -p ExecStart --value 2>/dev/null \
    | sed -n 's/.*argv\[\]=\(.*\) ; ignore_errors.*/\1/p' | head -1
}

# Qual drop-in manda no ExecStart: o ULTIMO da lista que redefine a diretiva. A ordem que o
# systemd devolve em DropInPaths ja e a de aplicacao.
dropin_que_vence() {
  venc=""
  for f in $(systemctl show "$1" -p DropInPaths --value 2>/dev/null); do
    if grep -qE '^[[:space:]]*ExecStart=' "$f" 2>/dev/null; then venc="$f"; fi
  done
  printf '%s' "$venc"
}

# ANTES de reiniciar: a unidade carregada vai subir a release que este script pretende?
# Exige daemon-reload antes - sem ele o argv_de devolve a definicao velha, que foi metade do
# engano de 01/12.
conferir_release_efetiva() {   # $1=unidade  $2=argv pretendido
  esperado="$(binario_da_release "$2")"
  efetivo="$(binario_da_release "$(argv_efetivo "$1")")"
  if [ -z "$esperado" ]; then
    echo "   $1: nao consegui identificar a release pretendida - nao reinicio sem saber."
    return 1
  fi
  [ "$efetivo" = "$esperado" ] && return 0
  echo "   $1 NAO subiria a release pretendida:"
  echo "      pretendida .. $esperado"
  echo "      efetiva ..... ${efetivo:-<nao identificada>}"
  venceu="$(dropin_que_vence "$1")"
  if [ -n "$venceu" ]; then
    echo "      vence ....... $venceu"
    echo "      Este drop-in redefine o ExecStart e prevalece sobre a unidade-base. Reescrever a"
    echo "      unidade-base NAO troca o binario: quem decide qual release roda e ele."
  else
    echo "      Nenhum drop-in redefine ExecStart - a divergencia vem de outro lugar."
  fi
  return 1
}

# DEPOIS de reiniciar: o processo no ar e a release pretendida? Lido do MainPID, que e o unico
# lugar que nao mente.
provar_release_em_execucao() {   # $1=unidade  $2=argv pretendido
  esperado="$(binario_da_release "$2")"
  pid="$(systemctl show "$1" -p MainPID --value 2>/dev/null)"
  case "${pid:-0}" in ''|0|*[!0-9]*)
    echo "   $1: sem MainPID - nao ha como provar qual release subiu."; return 1 ;;
  esac
  if [ ! -r "$PROC_RAIZ/$pid/cmdline" ]; then
    echo "   $1: nao consigo ler $PROC_RAIZ/$pid/cmdline - sem prova de troca."; return 1
  fi
  rodando="$(binario_da_release "$(tr '\0' ' ' < "$PROC_RAIZ/$pid/cmdline")")"
  if [ "$rodando" != "$esperado" ]; then
    echo "   $1: o processo no ar NAO e a release pretendida."
    echo "      pretendida .. $esperado"
    echo "      em execucao . ${rodando:-<nao identificada>}"
    return 1
  fi
  echo "   $1: em execucao $rodando"
  return 0
}
# <<< GUARDA_RELEASE_FIM

# Type= e WorkingDirectory= da unidade do DEV, para o QAS nascer igual.
#
# NAO ADIVINHAR AQUI. Se o receptor do DEV e Type=simple e eu escrever notify, o systemd espera
# um aviso de prontidao que nunca chega, a unidade estoura o tempo e o diagnostico vai parecer
# erro de aplicacao. Derivar custa uma linha; adivinhar custa uma hora.
tipo_de() { systemctl show "$1" -p Type --value 2>/dev/null; }
dir_de()  { systemctl show "$1" -p WorkingDirectory --value 2>/dev/null; }

# O valor EFETIVO de uma chave na unidade do DEV: os EnvironmentFile sao aplicados em ordem e a
# ultima definicao vence, igual ao systemd. O receptor do DEV tem 14 drop-ins acumulados; ler o
# primeiro que casa daria o valor ERRADO para qualquer chave que tenha sido corrigida depois.
#
# O valor NUNCA e impresso: ele vai direto para o arquivo do QAS, root para root. Isto nao
# contraria a regra de nao exportar credencial - exportar e eu ver ou mandar para fora, e nada
# aqui sai do disco da VM nem passa pela tela.
valor_efetivo() {
  local u="$1" k="$2" achado="" f v
  while read -r f; do
    [ -f "$f" ] || continue
    v="$( { grep -E "^[[:space:]]*${k}=" "$f" 2>/dev/null | tail -1 | cut -d= -f2-; } || true )"
    if [ -n "$v" ]; then achado="$v"; fi
  done <<< "$(systemctl show "$u" -p EnvironmentFiles --value 2>/dev/null | tr ' ' '\n' | grep -E '^/' || true)"
  printf '%s' "$achado"
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-34s %s\n' "$DEV_CB" "$(ativo "$DEV_CB")  usuario $(usuario_de "$DEV_CB")"
  printf '  %-34s %s\n' "$DEV_MT" "$(ativo "$DEV_MT")  usuario $(usuario_de "$DEV_MT")"
  printf '  %-34s %s\n' "$QAS_CB" "$(ativo "$QAS_CB" || echo 'nao existe')"
  printf '  %-34s %s\n' "$QAS_MT" "$(ativo "$QAS_MT" || echo 'nao existe')"
  echo
  echo "porta $PORTA_QAS para o receptor do QAS:"
  if ss -lnt 2>/dev/null | grep -q ":$PORTA_QAS "; then
    echo "  OCUPADA - escolha outra com PORTA_QAS=..."
  else
    echo "  livre"
  fi
  echo
  echo "chaves de ambiente que o receptor do DEV usa (NOMES, nunca valores):"
  chaves_de "$DEV_CB" | sed 's/^/   /'
  echo
  echo "chaves de ambiente que o motor do DEV usa:"
  chaves_de "$DEV_MT" | sed 's/^/   /'
  echo
  echo "pacotes:"
  for p in "$PACOTE_CB" "$PACOTE_MT"; do
    if [ -f "$p" ]; then
      echo "  $(basename "$p") presente, sha $(sha256sum "$p" | cut -c1-16)..."
    else
      echo "  $(basename "$p") AUSENTE"
    fi
  done
  CONCLUIDO=1
  ;;

preparar)
  for par in "$PACOTE_CB:$SHA_CB" "$PACOTE_MT:$SHA_MT"; do
    p="${par%%:*}"; s="${par##*:}"
    [ -f "$p" ] || { echo "Pacote ausente: $p"; CONCLUIDO=1; exit 1; }
    [ "$(sha256sum "$p" | cut -d' ' -f1)" = "$s" ] || { echo "SHA nao confere: $p"; CONCLUIDO=1; exit 1; }
  done
  echo "== pacotes conferidos"

  MARCA="${NOME}_$(date -u +%Y%m%d_%H%M%SZ)"
  echo "== extraindo os releases do QAS (o DEV nao e tocado)"
  install -d -m 0755 "$REL_CB/$MARCA" "$REL_MT/$MARCA"
  tar -xzf "$PACOTE_CB" -C "$REL_CB/$MARCA"
  tar -xzf "$PACOTE_MT" -C "$REL_MT/$MARCA"
  U="$(usuario_de "$DEV_CB")"; [ -n "$U" ] || U=fugates-http
  chown -R "$U":"$U" "$REL_CB/$MARCA" "$REL_MT/$MARCA" 2>/dev/null || true

  # O BIT DE EXECUCAO NAO SOBREVIVE AO PACOTE.
  #
  # Os .tgz sao montados no Windows, que nao tem bit de execucao; o tar extrai o apphost com
  # 0644 e o systemd falha com 203/EXEC - "Main process exited", sem uma linha do aplicativo,
  # porque o aplicativo nunca chegou a rodar. O instalador do DEV ja fazia este chmod; eu nao
  # copiei essa linha quando escrevi este.
  #
  # PELO CONTEUDO, E NAO PELO NOME.
  #
  # A primeira versao pulava todo arquivo com ponto no nome, "porque apphost nao tem extensao".
  # O apphost daqui se chama FugaTES.HostIntegracao - tem ponto - e era justamente o arquivo que
  # a busca existia para achar. Pior: ela imprimia "nenhum apphost ELF", que se le como um fato
  # sobre o pacote e nao como o filtro tendo descartado tudo.
  #
  # Os quatro bytes magicos do ELF nao dependem de convencao de nome. So .dll, .so, .json e .pdb
  # sao pulados antes, para a saida nao listar biblioteca.
  EXECUTAVEIS=0
  for raiz in "$REL_CB/$MARCA" "$REL_MT/$MARCA"; do
    while IFS= read -r arq; do
      case "$(basename "$arq")" in *.dll|*.so|*.json|*.pdb|*.xml) continue ;; esac
      head -c4 "$arq" 2>/dev/null | grep -q $'\x7fELF' || continue
      chmod +x "$arq"
      echo "   executavel . $arq"
      EXECUTAVEIS=$((EXECUTAVEIS+1))
    done < <(find "$raiz" -maxdepth 1 -type f)
  done
  [ "$EXECUTAVEIS" -gt 0 ] || echo "   (nenhum apphost ELF na raiz dos releases - o ExecStart deve usar o dotnet)"

  echo "   receptor ... $REL_CB/$MARCA"
  echo "   motor ...... $REL_MT/$MARCA"


  # O PACOTE E O QUE EU ACHO QUE E?
  #
  # Tres vezes em 07/11/2026 nos dois lemos resultado de release anterior porque o "preparar"
  # rodou sem o "aplicar", ou porque o .tgz era o velho. O SHA acima prova que o ARQUIVO e o que
  # o instalador espera; isto prova que o CONTEUDO dele tem a mudanca que estou publicando.
  #
  # Literal de .NET esta em UTF-16 no assembly, por isso o "tr -d '\0'" antes do grep: buscar
  # ASCII direto no .dll nao acha e a guarda recusaria um binario correto.
  MARCAS_MT="ACM_REFERENCE_SENTIDO_INVALIDO TipoContratoAprovado GuardianContractRejected RequestExtraFieldNumbers fugates-sd-protocolo-qas130.service CodigoDePartida"
  for m in $MARCAS_MT; do
    achou=0
    for dll in "$REL_MT/$MARCA/FugaTES.Aplicacao.dll" "$REL_MT/$MARCA/FugaTES.Integracao.Guardian.dll" "$REL_MT/$MARCA/FugaTES.HostIntegracao.dll"; do
      [ -f "$dll" ] || continue
      if [ "$(tr -d '\0' < "$dll" | grep -c "$m" || true)" != 0 ]; then achou=1; break; fi
    done
    [ "$achou" = 1 ] || { echo "O pacote do motor NAO tem a marca $m - e anterior a 08/11/2026. Nada mais foi alterado."; CONCLUIDO=1; exit 1; }
    echo "   marca ...... $m presente no motor"
  done

  # O RECEPTOR DE QAS DEPENDE DO INGRESSO PRIVADO, e eu descobri isso derrubando o servico.
  #
  # Em 09/11/2026 publiquei um pacote construido do HEAD, achando que "rastreavel a um commit" era
  # melhor que "igual ao que funciona". O SapCorporatePrivateIngress ainda nao estava versionado,
  # e o SecurityMode do callback.env conta com ele: sem a classe, a composicao exige
  # LoopbackOnly/LoopbackBasicHttps e o receptor entrou em loop de core-dump com
  # SAP_INBOUND_SECURITY_MODE_REQUIRED. O "aplicar" imprimiu o estado real (activating,
  # GET /venda = 000ERRO), mas isso ja era DEPOIS de trocar a unidade.
  #
  # AQUELA RESTRICAO JA CAIU: o arquivo foi versionado em 7d24783, e o ToledoBusinessPartnerCode
  # tambem esta rastreado - conferido com git ls-files em 09/11/2026, nao lembrado. Pacote
  # construido de worktree limpo voltou a servir, e esta nota fica porque a versao anterior deste
  # comentario dizia o contrario e mandava NAO usar worktree limpo: comentario velho afirma o que
  # nao e mais verdade, com a autoridade de quem explica.
  #
  # A GUARDA FICA, e o motivo dela mudou. Ela nao prova mais "o arquivo existe na arvore": prova
  # que as classes estao DENTRO do pacote que vai ser instalado, qualquer que tenha sido a origem
  # dele. E recusa ANTES de tocar em qualquer unidade.
  MARCAS_CB="SapCorporatePrivateIngress ToledoBusinessPartnerCode IngressosPrivadosReceptor fugates-callback-qas130.service ObservationDirectoryFor ExistingContractAdoptionApproved CONTRATO_DIVERGE_EM_ ACM_COMMAND_ENVIRONMENT_DATABASE_MISMATCH TOLEDO_DELIVERY_BP_V2"
  for m in $MARCAS_CB; do
    achou=0
    for dll in "$REL_CB/$MARCA/FugaTES.Callback.Http.dll" "$REL_CB/$MARCA/FugaTES.Aplicacao.dll"; do
      [ -f "$dll" ] || continue
      if [ "$(tr -d '\0' < "$dll" | grep -c "$m" || true)" != 0 ]; then achou=1; break; fi
    done
    [ "$achou" = 1 ] || {
      echo "O pacote do receptor NAO tem a marca $m."
      echo "O callback.env do $NOME usa o ingresso privado, e sem essa classe o receptor aborta"
      echo "com SAP_INBOUND_SECURITY_MODE_REQUIRED. Reconstrua o pacote da ARVORE DE TRABALHO."
      echo "Nada mais foi alterado."
      CONCLUIDO=1; exit 1; }
    echo "   marca ...... $m presente no receptor"
  done
  # O DIRETORIO PRECISA SER ATRAVESSAVEL PELO SERVICO, E NAO SO O ARQUIVO LEGIVEL.
  #
  # "install -d -m 0750" cria root:root. O passfile dentro dele e fugates-http:fugates-http 600,
  # o que PARECE suficiente - mas para abrir um arquivo e preciso atravessar o diretorio, e
  # fugates-http nao e root nem esta no grupo root.
  #
  # Em 06/11/2026 isso derrubou o receptor com UnauthorizedAccessException no passfile, e o
  # sintoma enganou duas vezes: o servico vinha subindo normalmente, porque o EnvironmentFile e
  # lido pelo SYSTEMD, como root, antes de largar privilegio. So quebrou quando um worker foi ler
  # o arquivo por conta propria. E eu diagnostiquei dono do ARQUIVO primeiro, que estava certo.
  #
  # Compare com /etc/fugates, que e drwxr-xr-x: o passfile do DEV sempre funcionou por isso.
  install -d -m 0750 "$ENV_QAS"
  chown root:"$U" "$ENV_QAS" 2>/dev/null || true

  for alvo in cb mt; do
    case "$alvo" in
      cb) DEV="$DEV_CB"; ARQ="$ENV_QAS/callback.env"; PAPEL="$PAPEL_ACM" ;;
      mt) DEV="$DEV_MT"; ARQ="$ENV_QAS/motor.env";    PAPEL="$PAPEL_SD" ;;
    esac
    if [ -f "$ARQ" ]; then echo "== $ARQ ja existe, preservado"; continue; fi

    HERDADAS=0; TROCADAS=""
    {
      echo "# Ambiente do $NOME - gerado em $(date -u +%Y-%m-%dT%H:%M:%SZ) a partir do $DEV."
      echo "#"
      echo "# OS VALORES FORAM HERDADOS, e so os que TEM de diferir foram trocados. O receptor do"
      echo "# DEV tem 59 chaves, a maioria campo de aprovacao (ApprovalReference, NotBeforeUtc,"
      echo "# ExecutionAuthorized, SecurityMode). Pedir 50 delas preenchidas a mao e como se"
      echo "# desliga uma guarda sem perceber - e voce ja decidiu reaproveitar as aprovacoes do"
      echo "# DEV110 neste ambiente."
      echo "#"
      echo "# O que foi trocado esta marcado com $NOME na linha acima da chave."
      echo
      while IFS= read -r k; do
        v="$(valor_efetivo "$DEV" "$k")"
        case "$k" in
          ASPNETCORE_URLS|ASPNETCORE_HTTP_PORTS|Urls)
            echo "# $NOME: porta propria. Sem isto a unidade do QAS disputaria a porta do DEV."
            echo "$k=http://127.0.0.1:$PORTA_QAS"
            TROCADAS="$TROCADAS $k" ;;

          # O PAR (Environment, porta) DA ADMISSAO, que vale JUNTO.
          #
          # IngressosPrivadosReceptor aprova UM PAR POR AMBIENTE e confere o par INTEIRO. Os
          # numeros nao estao repetidos aqui de proposito: a lista vive no codigo, e uma copia em
          # prosa envelhece e passa a afirmar o que nao e mais verdade. A porta vem de $PORTA_QAS.
          # Em modo PrivateDevNetworkOnly a admissao exige que o par exista E que a porta local da
          # conexao seja a dele - a conferencia em tempo de execucao e o que prova que a
          # requisicao entrou pelo ingresso configurado, e nao so que a configuracao diz isso.
          #
          # Os dois sao trocados aqui porque sao um so: deixar Environment=DEV com a porta do QAS
          # - que foi o estado do QAS durante 06/11/2026 - recusa toda requisicao com
          # TOLEDO_SOURCE_NOT_ALLOWED, e trocar so um dos dois nunca e correto.
          *Authentication__Environment)
            echo "# $NOME: metade do par de ingresso; a outra e a porta, logo abaixo."
            echo "$k=$NOME"
            TROCADAS="$TROCADAS $k" ;;

          *PrivateListenerPort)
            echo "# $NOME: a porta deste receptor, e a outra metade do par de ingresso."
            echo "$k=$PORTA_QAS"
            TROCADAS="$TROCADAS $k" ;;

          # O AMBIENTE DECLARADO DO ENVIO Toledo->SAP, que e OUTRO par - e nao casava com o de
          # cima: o padrao "*Authentication__Environment" nao pega "ToledoSapReturn__Environment",
          # entao esta chave era HERDADA com o valor do DEV.
          #
          # O ToledoSapReturnComposition confere o par (declarado, SAP real): o declarado tem de
          # corresponder ao SAP que o processo realmente fala, derivado de Sap__BaseUrl e
          # Sap__SapClient - que SAO trocados logo abaixo. Com o declarado herdado como "DEV" e o
          # SAP do QAS, o par nao fecha e o receptor recusa a partida com
          # TOLEDO_SAP_EXPLICIT_ACTIVATION_REQUIRED - erro que fala de ATIVACAO quando o que falta
          # e o nome do ambiente. Foi o que derrubou o receptor do QAS130 em 09/11/2026, em laco de
          # reinicio, com todas as guardas deste script dizendo que estava tudo certo.
          #
          # O DEV declara "DEV" e nao "DEV110": o valor esta em producao desde antes de existir um
          # segundo ambiente. Para os ambientes de QAS o declarado e o proprio nome.
          ToledoSapReturn__Environment)
            echo "# $NOME: o ambiente DECLARADO do envio Toledo->SAP. Tem de corresponder ao SAP"
            echo "# que este processo fala - as duas chaves do Sap__ logo abaixo."
            echo "$k=$NOME"
            TROCADAS="$TROCADAS $k" ;;

          # O recebimento do QAS so funciona com o caminho ACM ligado. Ate 06/11/2026 ele nascia
          # desligado porque o vinculo com o banco so aceitava o DEV; agora ele deriva o ambiente.
          ToledoInbound__Enabled)
            echo "# $NOME: o caminho ACM e o que serve /recebimento-$SUF_ROTA."
            echo "$k=true"
            TROCADAS="$TROCADAS $k" ;;

          Sap__BaseUrl)   echo "# $NOME"; echo "$k=$SAP_QAS_URL"; TROCADAS="$TROCADAS $k" ;;
          Sap__SapClient) echo "# $NOME"; echo "$k=$SAP_QAS_CLI"; TROCADAS="$TROCADAS $k" ;;

          # A fabrica exige Passfile e Password NULO (HasExplicitAcmPassfile), e Search Path
          # fugates. Senha na cadeia faz recusar com R165R_EXPLICIT_ACM_PASSFILE_REQUIRED.
          *ConnectionString|ConnectionStrings__*)
            echo "# $NOME: banco e papel do QAS. A senha NAO vem aqui - vem do $PASSFILE,"
            echo "# porque a fabrica exige Passfile com Password nulo."
            echo "$k=Host=127.0.0.1;Port=5433;Database=$BANCO_QAS;Search Path=fugates;Username=$PAPEL;Enlist=false;Passfile=$PASSFILE"
            TROCADAS="$TROCADAS $k" ;;

          PGPASSFILE)
            echo "# $NOME: o passfile deste ambiente."
            echo "$k=$PASSFILE"
            TROCADAS="$TROCADAS $k" ;;

          # Diretorio de armazenamento compartilhado entre os dois ambientes seria o cruzamento
          # pelo disco: um grava o que o outro le, os dois com permissao legitima.
          *StoreDirectory|*Directory)
            echo "# $NOME: diretorio proprio - compartilhar com o DEV seria cruzar pelo disco."
            echo "$k=${v%/}-$SUF_ROTA"
            TROCADAS="$TROCADAS $k" ;;

          # A rota de retorno vai DENTRO do pre-cadastro que o FugaTES manda ao Guardian: e ela
          # que diz para onde devolver a pesagem. Por isso define em qual ambiente a devolutiva
          # cai, e por isso nao pode ser herdada.
          #
          # O QUE ELA TEM NO DEV NAO E NECESSARIAMENTE DERIVAVEL. Em 06/11/2026 o motor do DEV
          # tinha "https://webhook.site/<uuid>" aqui - um servico publico de captura, sem caminho
          # /venda nenhum. A troca por sufixo nao casou, e o valor foi copiado inteiro para o
          # QAS: o motor do QAS mandaria o Guardian devolver as pesagens dele para um endereco
          # publico na internet. A guarda do aplicar pegou, mas tarde demais para ser util.
          #
          # Entao: converte quando reconhece o caminho, e PEDE quando nao reconhece. Nunca copia.
          *UrlParaRetorno|*UrlRetorno|*CallbackUrl)
            # O sufixo vem do ambiente, entao o script do sed vai entre ASPAS DUPLAS: entre
            # simples, "$SUF_ROTA" seria copiado como texto e a rota sairia literalmente assim.
            # A ROTA DO SD SAI DA TABELA DO AMBIENTE ($ROTA_RETORNO_SD), e nao do sufixo. No QAS110
            # ela e a forma LONGA, e escrever "/venda-$SUF_ROTA" aqui entregaria a curta a quem
            # preenche - com o aplicar aceitando, porque a guarda dele so exige terminar em
            # "-$SUF_ROTA". O estrago apareceria depois, em execucao. Ver ambiente-qas.sh.
            # A de recebimento continua por sufixo: ela e do ACM e vive no atestado do ambiente.
            convertida="$(printf '%s' "$v" | sed -E "s#/venda/?\$#$ROTA_RETORNO_SD#; s#/recebimento/?\$#/recebimento-$SUF_ROTA#")"
            if [ "$convertida" != "$v" ]; then
              echo "# $NOME: mesmo host, caminho do QAS."
              echo "$k=$convertida"
            else
              echo "# $NOME: NAO consegui converter o valor que o DEV tem aqui - ele nao termina"
              echo "# em /venda nem /recebimento, entao nao da para saber qual e o equivalente no"
              echo "# QAS. Copiar o do DEV faria o motor do QAS devolver no endereco do DEV (ou"
              echo "# no que estiver configurado la), entao ele nao foi copiado."
              echo "#"
              echo "# Ponha o endereco que o Guardian usa para alcancar ESTA VM, com o caminho do"
              echo "# QAS. O aplicar confere que termina em -$SUF_ROTA."
              echo "$k=http://<PREENCHER_HOST>$ROTA_RETORNO_SD"
            fi
            TROCADAS="$TROCADAS $k" ;;

          *) printf '%s=%s\n' "$k" "$v"; HERDADAS=$((HERDADAS+1)) ;;
        esac
      done < <(chaves_de "$DEV")

      # O INGRESSO PRIVADO DO SAP, QUE NAO TEM DE ONDE SER HERDADO.
      #
      # O QUE CUSTOU ESTA SECAO, em 27/11/2026, no QAS110: o SAP postou na rota certa, o nginx
      # traduziu, a requisicao CHEGOU ao receptor - e ele respondeu 404, "Request reached the end
      # of the middleware pipeline without being handled by application code". A rota de contratos
      # nao estava publicada, e 404 nao diz qual das condicoes faltou.
      #
      # Faltavam cinco coisas, por dois motivos diferentes:
      #
      #   SecurityMode e ProductiveEnabled EXISTEM no DEV e foram herdados com o valor DELE -
      #   LoopbackOnly e false. O DEV nao publica a rota produtiva, entao herdar o valor efetivo
      #   dele, que e o certo para todo o resto, e justamente o errado aqui.
      #
      #   Environment, ListenerPort e ApprovalReference NAO EXISTEM no DEV. Nao ha de onde herdar,
      #   e ate hoje nenhum instalador as escrevia: no QAS120 e no QAS130 alguem as digitou a mao,
      #   e isso nao ficou registrado em lugar nenhum. O quarto ambiente foi o primeiro a nascer
      #   sem elas, e o sintoma apareceu longe da causa.
      #
      # As duas primeiras sao DERIVADAS do ambiente e vao resolvidas; a referencia de aprovacao e
      # declaracao do operador e vai como marcador, igual aos outros.
      #
      # O arquivo so e gerado quando NAO existe (ver o "preservado" acima), entao isto nao reescreve
      # o QAS120 nem o QAS130.
      if [ "$alvo" = cb ]; then
        echo "#"
        echo "# O ingresso privado do SAP. Sem as cinco linhas abaixo a rota de contratos nao e"
        echo "# publicada e o receptor responde 404 - ver SapCorporatePrivateIngress.TryBinding."
        echo "SapContractInbound__SecurityMode=CorporatePrivateIngress"
        echo "SapContractInbound__ProductiveEnabled=true"
        echo "SapInbound__PrivateIngress__Environment=$NOME"
        echo "SapInbound__PrivateIngress__ListenerPort=$PORTA_RECEPTOR"
        echo "SapInbound__PrivateIngress__ApprovalReference=<PREENCHER_APROVACAO_SAP>"
        echo "# Os enderecos permitidos NAO entram aqui: quem os escreve e o liberar-ip-qas.sh,"
        echo "# que mexe nas tres camadas de uma vez (firewall, nginx e esta lista)."

        # A DEVOLUTIVA DE SD, PELO MESMO MOTIVO E COM O MESMO SINTOMA.
        #
        # No DEV a devolutiva de SD nao roda no receptor: ela tem unidade propria, na porta 18086,
        # com /etc/fugates/sd-devolutiva.env. Entao esta chave nao existe no callback.env do DEV,
        # nao ha de onde herda-la, e nenhum instalador a escrevia - no QAS120 e no QAS130 alguem a
        # pos a mao. O QAS110 foi o primeiro a nascer sem ela.
        #
        # E a falta se disfarca: o Program.cs so mapeia a rota /venda se o repositorio existir no
        # container, e ele so e registrado com esta chave em true. Sem ela o Guardian recebe 404,
        # como se a rota nunca tivesse sido instalada.
        #
        # VAI COMO false, E NAO true. Diferente das duas do SAP acima, esta nao e derivavel do
        # ambiente: ligar a devolutiva exige que o papel de ACM tenha escrita nas duas tabelas do
        # SD, e isso e uma conferencia no banco, nao um valor que se calcula aqui. Com false a
        # chave fica VISIVEL - que e o que faltava - e explicitamente desligada. Quem liga e o
        # ligar-devolutiva-sd-qas.sh, que confere o vinculo e as concessoes antes.
        echo "#"
        echo "# A devolutiva de SD. Com false a rota /venda NAO e publicada (404 no Guardian)."
        echo "# Para ligar: sudo ./ligar-devolutiva-sd-qas.sh aplicar AMB=$NOME - ele confere o"
        echo "# vinculo dedicado e a escrita do papel de ACM nas tabelas do SD antes de escrever."
        echo "SdInbound__DevolutivaEnabled=false"
      fi
    } > "$ARQ"
    chmod 0640 "$ARQ"
    chown root:"$U" "$ARQ" 2>/dev/null || true

    echo "== $(basename "$ARQ"): $HERDADAS chave(s) herdada(s) do DEV, $(printf '%s' "$TROCADAS" | wc -w) trocada(s):"
    for k in $TROCADAS; do printf '      %s\n' "$k"; done
  done

  # O PASSFILE. A senha e sua: voce a definiu com \password, e eu nao a leio nem a escrevo.
  # Formato do libpq: host:porta:banco:usuario:senha, uma linha por papel, modo 0600.
  if [ -f "$PASSFILE" ]; then
    echo "== $PASSFILE ja existe, preservado"
  else
    {
      echo "# Passfile do $NOME. Formato do libpq: host:porta:banco:usuario:senha"
      echo "# Modo 0600 e obrigatorio - o libpq ignora o arquivo em silencio se estiver mais aberto."
      echo "127.0.0.1:5433:$BANCO_QAS:$PAPEL_ACM:<PREENCHER_SENHA>"
      echo "127.0.0.1:5433:$BANCO_QAS:$PAPEL_SD:<PREENCHER_SENHA>"
    } > "$PASSFILE"
    chmod 0600 "$PASSFILE"
    chown "$U":"$U" "$PASSFILE" 2>/dev/null || true
    echo "== $PASSFILE criado (modo 0600, dono $U)"
  fi

  echo
  echo "=============================================================="
  echo " FALTA VOCE PREENCHER - um arquivo so"
  echo "=============================================================="
  echo "  sudo nano $PASSFILE"
  echo
  # A LISTA CRESCEU COM O AMBIENTE, e a mensagem precisa crescer junto. Ate 06/11/2026 ela dizia
  # "duas linhas" e nomeava so o ACM e o SD; depois vieram o papel de leitura e o de MM. Mensagem
  # que descreve uma versao anterior do proprio sistema e lida como verdade - o mesmo defeito do
  # rotulo "as origens que serao reaproveitadas", no instalador das rotas.
  echo "  Uma linha por papel, com a senha que voce definiu com \password:"
  echo "     $PAPEL_ACM     (receptor)"
  echo "     $PAPEL_SD      (motor SD)"
  echo "     ${PREFIXO_PAPEL}read_app    (API privada de leitura)"
  echo "     ${PREFIXO_PAPEL}mm_app      (motor MM)"
  echo
  echo "  Sem a senha ficar no historico, uma de cada vez:"
  echo "     read -rs -p 'senha: ' S && printf '127.0.0.1:5433:$BANCO_QAS:<papel>:%s\\n' \"\$S\" \\"
  echo "       | sudo tee -a $PASSFILE > /dev/null; unset S"
  echo
  # ESTA FRASE OLHA OS ARQUIVOS. Ate 09/11/2026 ela era um echo incondicional dizendo "os dois
  # .env ja estao completos: nada de <PREENCHER> neles" - e no QAS130 ela disse isso sobre um
  # motor.env que tinha <PREENCHER_HOST> na rota de retorno. Afirmacao sem conferencia, impressa
  # no momento em que o operador decide seguir.
  #
  # O procurado e o PREFIXO "<PREENCHER", e nao "<PREENCHER>": os marcadores reais sao
  # <PREENCHER_HOST> e <PREENCHER_SENHA>, e a forma com ">" nao casa com nenhum deles. O aplicar
  # sempre procurou pelo prefixo e teria recusado - quem mentia era so a mensagem.
  pendentes=""
  for a in "$ENV_QAS/callback.env" "$ENV_QAS/motor.env"; do
    [ -f "$a" ] || continue
    if grep -v '^[[:space:]]*#' "$a" | grep -q '<PREENCHER'; then
      pendentes="$pendentes $(basename "$a")"
    fi
  done
  if [ -z "$pendentes" ]; then
    echo "  Os dois .env estao completos: nenhum <PREENCHER neles, conferido agora."
  else
    echo "  FALTA TAMBEM NOS .env - o aplicar recusa enquanto isto existir:"
    for a in $pendentes; do
      echo "     $ENV_QAS/$a"
      grep -n '<PREENCHER' "$ENV_QAS/$a" | grep -v ':[[:space:]]*#' | sed -E 's/=.*/=<PREENCHER...>/' | sed 's/^/        /'
    done
  fi
  echo "  Confira se quiser:  sudo diff <(sudo cat $ENV_QAS/motor.env) /dev/null | head -40"
  echo
  echo "  Marca deste release:  $MARCA"
  echo "  Depois:  sudo $0 aplicar MARCA=$MARCA AMB=$NOME"
  CONCLUIDO=1
  ;;
aplicar)
  # A MARCA VEM DO ARGUMENTO, E NAO SO DO AMBIENTE.
  #
  # "cmd aplicar MARCA=x" NAO define variavel nenhuma: o shell so trata ATRIBUICAO ANTES do
  # comando ("MARCA=x cmd aplicar"); depois do subcomando, "MARCA=x" e texto posicional. Eu
  # ensaiei com a forma de prefixo e DOCUMENTEI a de sufixo - entao o ensaio passou e a primeira
  # chamada de verdade caiu em "Informe a marca", logo depois de informar a marca.
  #
  # Aceita as tres formas, porque discutir com o operador sobre sintaxe de shell nao e o trabalho.
  MARCA="${MARCA:-}"
  case "${2:-}" in
    MARCA=*) MARCA="${2#MARCA=}" ;;
    "$NOME"_*) MARCA="$2" ;;
  esac
  # A MARCA TEM DE SER DESTE AMBIENTE.
  #
  # O case acima aceita "MARCA=..." venha de onde vier, e isso abriu um buraco que o proprio
  # script cavou: ate 09/11/2026 o preparar terminava imprimindo
  # "sudo ... aplicar MARCA=QAS130_<data>" SEM o AMB. Colada como impressa, aquela linha roda
  # como QAS120 - o padrao - e aponta as UNIDADES DO QAS120 para o release do QAS130, reescrevendo
  # as unidades do ambiente que esta no ar.
  #
  # Nao e erro de digitacao de ninguem: era a instrucao do script levando ao cruzamento.
  case "$MARCA" in
    ""|"${NOME}_"*) ;;
    *)
      echo "A marca \"$MARCA\" nao e do $NOME - ela comeca com o nome do ambiente a que pertence."
      echo "Este script esta rodando como $NOME (sem AMB, vale QAS120)."
      echo
      echo "Se era para instalar o ambiente da marca, acrescente o AMB:"
      echo "   sudo $0 aplicar MARCA=$MARCA AMB=<o ambiente da marca>"
      echo
      echo "Nada foi alterado."
      CONCLUIDO=1; exit 1 ;;
  esac
  [ -n "$MARCA" ] || {
    echo "Informe a marca, de qualquer um destes jeitos:"
    echo "   sudo $0 aplicar MARCA=${NOME}_..."
    echo "   sudo $0 aplicar ${NOME}_..."
    echo
    echo "As que existem agora:"
    ls -1 "$REL_CB" 2>/dev/null | grep "^${NOME}_" | sed 's/^/   /' || echo "   (nenhuma: rode preparar)"
    CONCLUIDO=1; exit 1; }
  [ -d "$REL_CB/$MARCA" ] && [ -d "$REL_MT/$MARCA" ] || { echo "Release $MARCA nao existe. Rode preparar."; CONCLUIDO=1; exit 1; }

  for a in "$ENV_QAS/callback.env" "$ENV_QAS/motor.env"; do
    [ -f "$a" ] || { echo "Falta $a. Rode preparar."; CONCLUIDO=1; exit 1; }
    # SO LINHAS DE VALOR. O primeiro ensaio reprovou exatamente aqui: o marcador aparece no
    # COMENTARIO que explica o marcador, entao o aplicar recusava para sempre - e a recusa falsa
    # escondeu as duas conferencias seguintes, que nunca chegaram a rodar. Guarda que nunca passa
    # nao e guarda, e porta trancada; e uma recusa errada mascara as corretas que vem depois.
    if grep -v '^[[:space:]]*#' "$a" | grep -q '<PREENCHER'; then
      echo "AINDA HA <PREENCHER> em $a:"
      grep -n '<PREENCHER' "$a" | grep -v ':[[:space:]]*#' | sed -E 's/=.*/=<PREENCHER...>/' | sed 's/^/   /'
      echo "Nada foi alterado."
      CONCLUIDO=1; exit 1
    fi
  done
  echo "== ambiente preenchido nos dois arquivos"

  # O PASSFILE. Agora e o UNICO arquivo que depende de voce, e por isso o unico onde o
  # <PREENCHER> importa de verdade.
  [ -f "$PASSFILE" ] || { echo "Falta $PASSFILE. Rode preparar."; CONCLUIDO=1; exit 1; }
  if grep -v '^[[:space:]]*#' "$PASSFILE" | grep -q '<PREENCHER'; then
    echo "O $PASSFILE ainda tem <PREENCHER>."
    echo "Preencha as senhas dos dois papeis do $NOME e rode aplicar de novo. Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  # 0600 OU O LIBPQ IGNORA EM SILENCIO. Esta e a pior falha possivel aqui: o arquivo existe,
  # esta certo, e simplesmente nao e lido - e o erro que aparece e "autenticacao falhou", que
  # manda a gente procurar senha errada em vez de permissao errada.
  MODO="$(stat -c '%a' "$PASSFILE" 2>/dev/null || echo '?')"
  if [ "$MODO" != 600 ]; then
    echo "O $PASSFILE esta em modo $MODO; o libpq exige 600 e IGNORA o arquivo em silencio se"
    echo "estiver mais aberto - o erro apareceria como 'autenticacao falhou'. Corrija com:"
    echo "   sudo chmod 600 $PASSFILE"
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  # TODA LINHA PRECISA SER VALIDA, e nao so as dos papeis que procuramos.
  #
  # O Npgsql le o arquivo INTEIRO e recusa na primeira entrada malformada: uma linha solta derruba
  # as outras quatro, que estao perfeitas. Em 08/11/2026 a palavra "clear" ficou gravada no topo
  # do arquivo - comando digitado com o editor aberto - e o receptor do QAS nao subiu, com
  # "pgpass entry was not well-formed". Esta conferencia passou assim mesmo, porque so olhava se
  # as linhas dos dois papeis EXISTIAM.
  #
  # Guarda que nao alcanca o defeito que ela deveria pegar e pior do que nenhuma: ela da confianca.
  #
  # Nenhuma senha e impressa: o que se conta sao os campos, e o que se mostra e o numero da linha.
  ruins=""
  while IFS= read -r l; do
    n=$((${n:-0}+1))
    case "$l" in ''|'#'*) continue ;; esac
    # Cinco campos exatos. Dois-pontos dentro da senha contam, entao o libpq exige \: - e uma
    # senha com ":" sem escape aparece aqui como campo a mais, que e justamente o que se quer pegar.
    [ "$(printf '%s' "$l" | awk -F: '{print NF}')" = 5 ] || ruins="$ruins $n"
  done < "$PASSFILE"
  if [ -n "$ruins" ]; then
    echo "O $PASSFILE tem linha(s) fora do formato host:porta:banco:usuario:senha:$ruins"
    echo "O Npgsql le o arquivo inteiro e recusa na primeira linha malformada - uma linha solta"
    echo "derruba as demais. Comentario comeca com '#'; dois-pontos dentro da senha precisa de \\:."
    echo "Para ver a estrutura sem imprimir senha:"
    echo "   sudo awk -F: '{printf \"linha %d: %d campo(s)\\n\", NR, NF}' $PASSFILE"
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi

  # Uma linha por papel, com os cinco campos, e sem senha vazia. Nenhuma senha e impressa:
  # o que se confere e a CONTAGEM de campos e se o quinto nao esta vazio.
  for pp in "$PAPEL_ACM" "$PAPEL_SD"; do
    linha="$(grep -E "^127\.0\.0\.1:5433:$BANCO_QAS:$pp:" "$PASSFILE" | tail -1 || true)"
    if [ -z "$linha" ]; then
      echo "O $PASSFILE nao tem linha para 127.0.0.1:5433:$BANCO_QAS:$pp"; FALTA=1; continue
    fi
    if [ -z "${linha##*:}" ]; then
      echo "A linha de $pp no $PASSFILE esta com a senha vazia."; FALTA=1
    fi
  done
  echo "== passfile em modo 600, com linha para os dois papeis do $NOME"

  # LINHA DUPLICADA NO PASSFILE E AMBIGUIDADE, e nao redundancia. O libpq usa a PRIMEIRA que
  # casa; se as duas tiverem senhas diferentes, qual vale depende da ordem no arquivo - e o
  # sintoma seria "autenticacao falhou" para uma senha que esta la.
  #
  # Aconteceu em 06/11/2026 com o papel de MM: o comando de acrescentar rodou duas vezes.
  dups="$(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$PASSFILE" | cut -d: -f1-4 | sort | uniq -d)"
  if [ -n "$dups" ]; then
    echo "O $PASSFILE tem linha repetida para:"
    printf '%s\n' "$dups" | sed 's/^/   /'
    echo "   O libpq usa a primeira que casa. Remova as repetidas e deixe uma por papel:"
    echo "      sudo sed -i '/<papel>/d' $PASSFILE   # e acrescente de novo, uma vez"
    FALTA=1
  fi

  # O usuario do servico, derivado do DEV. Ele tambem e calculado mais abaixo, na hora de
  # escrever as unidades; aqui e necessario antes, porque a conferencia seguinte roda COMO ele.
  U="$(usuario_de "$DEV_CB")"; [ -n "$U" ] || U=fugates-http

  # O SERVICO CONSEGUE ATRAVESSAR O DIRETORIO ATE O PASSFILE?
  #
  # Dono do arquivo correto nao basta, e foi o que me enganou em 06/11/2026: eu confirmei
  # fugates-http:fugates-http 600 no arquivo e dei o diagnostico por errado. O diretorio era
  # root:root 0750, e sem travessia o arquivo e inalcancavel.
  #
  # "sudo -u" executa o teste COMO o servico, em vez de eu deduzir permissao de cabeca.
  if ! sudo -u "$U" test -r "$PASSFILE" 2>/dev/null; then
    echo "O usuario $U NAO consegue ler $PASSFILE."
    echo "   arquivo ...: $(stat -c '%U:%G %a' "$PASSFILE" 2>/dev/null)"
    echo "   diretorio .: $(stat -c '%U:%G %a' "$(dirname "$PASSFILE")" 2>/dev/null)"
    echo "   Dono do arquivo nao basta: para abri-lo e preciso ATRAVESSAR o diretorio."
    echo "   Corrija com:  sudo chown root:$U $(dirname "$PASSFILE") && sudo chmod 0750 $(dirname "$PASSFILE")"
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== o usuario $U consegue ler o passfile"

  # NENHUMA CHAVE HERDADA PODE TER FICADO VAZIA.
  #
  # A contagem de chaves fechar (49+8=57 no receptor) prova que nada se PERDEU - nao prova que os
  # valores foram LIDOS. Se valor_efetivo falhasse numa chave, ela sairia como "Chave=" e seria
  # contada como herdada: um ApprovalReference vazio, um ExecutionAuthorized vazio. Nenhum deles
  # da erro; eles DESLIGAM a guarda, e o servico sobe dizendo que esta tudo bem.
  #
  # Esta e a sexta vez hoje que um verificador precisa conferir o EFEITO em vez do codigo de
  # retorno. So os NOMES sao impressos; valor nenhum aparece.
  #
  # Chave vazia no DEV e legitima e nao e acusada: o que se compara e com a origem.
  for a in "$ENV_QAS/callback.env" "$ENV_QAS/motor.env"; do
    case "$a" in *callback.env) DEVO="$DEV_CB" ;; *) DEVO="$DEV_MT" ;; esac
    while IFS= read -r k; do
      if [ -n "$(valor_efetivo "$DEVO" "$k")" ]; then
        echo "$(basename "$a"): $k ficou VAZIA, mas tem valor no DEV."
        echo "   Uma aprovacao vazia nao da erro: ela desliga a guarda."
        FALTA=1
      fi
    done < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$a" | grep -E '=[[:space:]]*$' | cut -d= -f1)
  done
  [ "${FALTA:-0}" = 0 ] && echo "== nenhuma chave herdada ficou vazia"

  # PGPASSWORD DEFINIDO FAZ A FABRICA RECUSAR (R165R_EXPLICIT_ACM_PASSFILE_REQUIRED): uma senha
  # no ambiente poderia sobrepor o passfile, e o codigo prefere nao subir a subir sem saber de
  # onde veio a credencial.
  for a in "$ENV_QAS/callback.env" "$ENV_QAS/motor.env"; do
    if grep -qE '^[[:space:]]*PGPASSWORD=' "$a"; then
      echo "$(basename "$a") define PGPASSWORD: a fabrica recusa com"
      echo "   R165R_EXPLICIT_ACM_PASSFILE_REQUIRED. Remova a linha."; FALTA=1
    fi
  done

  # O PAR (banco, papel) E A ROTA DE RETORNO, CONFERIDOS ANTES DE SUBIR.
  #
  # As guardas no codigo ja recusam um par cruzado - o servico simplesmente nao sobe. Mas a
  # mensagem que chega ao journal e um codigo, e quem esta na VM as 19h nao quer decifrar
  # SD_MOTOR_BANCO_NAO_CONFERE_COM_O_AMBIENTE. Conferir aqui diz o que esta errado, por nome.
  #
  # Senha nenhuma e lida: o grep pega Database= e Username=, nunca Password=.
  for a in "$ENV_QAS/callback.env" "$ENV_QAS/motor.env"; do
    while IFS= read -r linha; do
      case "$linha" in \#*|"") continue ;; esac
      valor="${linha#*=}"
      case "$linha" in
        *ConnectionString*=*|ConnectionStrings__*=*)
          b="$(printf '%s' "$valor" | tr ';' '\n' | grep -iE '^ *Database *=' | cut -d= -f2- | tr -d ' ')"
          p="$(printf '%s' "$valor" | tr ';' '\n' | grep -iE '^ *Username *=' | cut -d= -f2- | tr -d ' ')"
          [ "$b" = "$BANCO_QAS" ] || { echo "$(basename "$a"): Database=\"$b\"; o $NOME e \"$BANCO_QAS\"."; FALTA=1; }
          case "$p" in
            "$PREFIXO_PAPEL"*) ;;
            *) echo "$(basename "$a"): Username=\"$p\" nao e papel do $NOME (${PREFIXO_PAPEL}*)."; FALTA=1 ;;
          esac
          # SENHA NA CADEIA FAZ RECUSAR. HasExplicitAcmPassfile exige Password NULO e um Passfile
          # absoluto; com senha na cadeia o servico nao sobe, e a mensagem e
          # R165R_EXPLICIT_ACM_PASSFILE_REQUIRED - que nao diz "tire a senha da cadeia".
          if printf '%s' "$valor" | tr ';' '\n' | grep -qiE '^ *Password *='; then
            echo "$(basename "$a"): a cadeia tem Password=. A fabrica exige Password NULO e"
            echo "   Passfile=; com senha na cadeia o servico recusa subir. A senha vai no passfile."
            FALTA=1
          fi
          if ! printf '%s' "$valor" | tr ';' '\n' | grep -qiE '^ *Passfile *= *\/'; then
            echo "$(basename "$a"): a cadeia nao tem Passfile= absoluto. Esperado: $PASSFILE"; FALTA=1
          fi
          # ENLIST PRECISA ESTAR ESCRITO, PORQUE O PADRAO DELE E "true".
          #
          # ValidateDedicatedBinding recusa a cadeia quando Enlist esta ligado - ele liga o
          # auto-alistamento em TransactionScope ambiente, e o vinculo dedicado nao admite isso.
          # Como o Npgsql assume true quando a chave FALTA, uma cadeia sem Enlist e recusada
          # exatamente como uma com Enlist=true: a ausencia nao e neutra.
          #
          # Foi o que derrubou o receptor do QAS em 06/11/2026. A cadeia que eu gerava tinha
          # banco, papel, porta, schema e passfile certos; faltava uma chave que ninguem escreve
          # porque "nao esta la" parece significar "desligado".
          if ! printf '%s' "$valor" | tr ';' '\n' | grep -qiE '^ *Enlist *= *false'; then
            echo "$(basename "$a"): a cadeia nao declara Enlist=false. O padrao do Npgsql e TRUE,"
            echo "   e o vinculo dedicado recusa com Enlist ligado - faltar e o mesmo que ligado."
            FALTA=1
          fi
          # Search Path: CriarAcm (receptor) EXIGE "fugates". O motor SD aceita ausente, mas aqui
          # as duas cadeias nascem com ele, entao divergir e sinal de edicao a mao.
          sp="$(printf '%s' "$valor" | tr ';' '\n' | grep -iE '^ *Search ?Path *=' | cut -d= -f2- | tr -d ' ' || true)"
          if [ -n "$sp" ] && [ "$sp" != fugates ]; then
            echo "$(basename "$a"): Search Path=\"$sp\"; o esperado e \"fugates\"."; FALTA=1
          fi ;;
        *UrlParaRetorno=*|*UrlRetorno=*|*CallbackUrl=*)
          case "$valor" in
            *-"$SUF_ROTA") ;;
            *) echo "$(basename "$a"): a URL de retorno nao termina em -$SUF_ROTA: \"$valor\""
               echo "   Um motor do QAS devolvendo na rota do DEV grava no banco do DEV."; FALTA=1 ;;
          esac ;;
        Sap__SapClient=*)
          [ "$valor" = "$SAP_QAS_CLI" ] || { echo "$(basename "$a"): Sap__SapClient=\"$valor\"; o $NOME e $SAP_QAS_CLI."; FALTA=1; } ;;
        # O AMBIENTE DECLARADO DO ENVIO Toledo->SAP.
        #
        # Esta linha existe porque a sua falta custou um ciclo em 09/11/2026: o receptor do QAS130
        # subiu em laco de reinicio com TOLEDO_SAP_EXPLICIT_ACTIVATION_REQUIRED, que fala de
        # ATIVACAO, enquanto o que faltava era o NOME do ambiente - herdado como "DEV" porque o
        # padrao de troca das chaves de ingresso nao pegava este nome. Todas as guardas deste
        # script diziam que estava tudo certo, e estavam certas sobre o que conferiam.
        #
        # CONFERIDO SO NO callback.env, de proposito: quem le esta chave e o
        # ToledoSapReturnComposition, que roda no receptor. Se ela existir herdada no motor.env, o
        # motor nao a le - e recusar por causa dela impediria reaplicar o QAS120, que esta no ar.
        ToledoSapReturn__Environment=*)
          # AS ASPAS SAO DO FORMATO, NAO DO VALOR.
          #
          # O callback.env do QAS120 tem ToledoSapReturn__Environment="QAS120", com aspas, porque
          # o valor foi herdado assim do DEV. O systemd TIRA as aspas ao ler o EnvironmentFile,
          # entao o receptor sempre viu QAS120 - e a guarda, que le a linha crua, comparava
          # "QAS120" com QAS120 e recusava o ambiente que esta no ar. Em 10/11/2026 isso bloqueou
          # a publicacao do QAS120, com a mensagem absurda de que QAS120 nao declara QAS120.
          #
          # Guarda que recusa valor correto custa o mesmo que guarda que aceita valor errado: o
          # operador perde o ciclo igual. Uma camada de aspas casadas sai antes de comparar.
          valor_cru="$valor"
          case "$valor" in
            \"*\") valor="${valor#\"}"; valor="${valor%\"}" ;;
            \'*\') valor="${valor#\'}"; valor="${valor%\'}" ;;
          esac
          # if, e nao "[ ] && { }": com set -e, um teste falso como ultimo comando do ramo
          # abortaria o script inteiro em vez de seguir para a proxima linha.
          if [ "$(basename "$a")" = callback.env ] && [ "$valor" != "$NOME" ]; then
            # A MENSAGEM MOSTRA O VALOR CRU, nao o ja sem aspas: era ele que estava no arquivo, e
            # e nele que o operador vai mexer. Imprimir o normalizado faria a mensagem dizer
            # QAS120 no lugar em que o arquivo tem "QAS120", e a recusa pareceria sem sentido -
            # que e exatamente o que aconteceu com as aspas duplicadas antes desta correcao.
            echo "$(basename "$a"): ToledoSapReturn__Environment=$valor_cru; o $NOME declara $NOME."
            echo "   O receptor confere este nome contra o SAP que ele realmente fala; sem casar,"
            echo "   ele recusa a partida com TOLEDO_SAP_EXPLICIT_ACTIVATION_REQUIRED."
            FALTA=1
          fi ;;
      esac
    done < "$a"
  done
  [ "${FALTA:-0}" = 0 ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }
  echo "== o par (banco, papel), o sap-client, a rota de retorno e o ambiente declarado do"
  echo "   envio Toledo->SAP conferem com o $NOME"

  # O PAR DE INGRESSO DA ADMISSAO, conferido antes de subir.
  #
  # IngressosPrivadosReceptor aprova um par por ambiente e os confere JUNTOS. Environment=DEV
  # com a porta de um QAS recusa toda requisicao com TOLEDO_SOURCE_NOT_ALLOWED - sem erro na subida,
  # sem linha no journal do receptor: a requisicao simplesmente nao entra. Conferir aqui, por
  # nome, evita procurar isso no Guardian.
  if grep -qE '^ToledoInbound__Enabled=true' "$ENV_QAS/callback.env"; then
    amb="$(grep -E '^[A-Za-z_]*Authentication__Environment=' "$ENV_QAS/callback.env" | tail -1 | cut -d= -f2-)"
    prt="$(grep -E '^[A-Za-z_]*PrivateListenerPort=' "$ENV_QAS/callback.env" | tail -1 | cut -d= -f2-)"
    if [ "$amb" != "$NOME" ] || [ "$prt" != "$PORTA_QAS" ]; then
      echo "callback.env: o par de ingresso nao e o do $NOME."
      echo "   Environment=\"$amb\" (esperado $NOME), PrivateListenerPort=\"$prt\" (esperado $PORTA_QAS)."
      echo "   Os dois valem JUNTOS: trocar so um recusa toda requisicao em silencio."
      FALTA=1
    else
      echo "== o par de ingresso da admissao e ($NOME, $PORTA_QAS)"
    fi
  else
    echo "== caminho ACM desligado neste receptor (ToledoInbound__Enabled nao e true)"
  fi
  # A conferencia acima vem DEPOIS do ponto em que FALTA e avaliado, entao ela precisa do seu
  # proprio. Sem isto ela imprimia a recusa e o script seguia escrevendo as unidades - um aviso
  # que nao impede nada e so ruido, e o pior tipo: parece que algo foi feito a respeito.
  [ "${FALTA:-0}" = 0 ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }

  U="$(usuario_de "$DEV_CB")"; [ -n "$U" ] || U=fugates-http

  # Argumentos do DEV, com a porta trocada: o que o receptor do DEV recebe na linha de comando
  # e o que o do QAS precisa, menos a porta. Derivar evita esquecer uma chave que custou caro.
  ARGV_CB="$(argv_de "$DEV_CB" | sed "s|$REL_CB/[^/ ]*|$REL_CB/$MARCA|; s|http://127.0.0.1:[0-9]*|http://127.0.0.1:$PORTA_QAS|")"
  [ -n "$ARGV_CB" ] || { echo "Nao consegui ler o ExecStart do $DEV_CB."; CONCLUIDO=1; exit 1; }

  # A PORTA TEM DE ESTAR EM ALGUM LUGAR. Ela pode vir da linha de comando OU do ambiente - depende
  # de como o receptor do DEV foi configurado, e eu nao tenho como saber qual dos dois sem olhar.
  # Se nao estiver em nenhum, a unidade do QAS sobe tentando a porta do DEV e morre em
  # "address already in use". Melhor recusar aqui, com o nome do problema.
  if ! printf '%s' "$ARGV_CB" | grep -q ":$PORTA_QAS" \
     && ! grep -q ":$PORTA_QAS" "$ENV_QAS/callback.env"; then
    echo "A porta $PORTA_QAS nao aparece nem no ExecStart nem no callback.env."
    echo "Sem isso o receptor do QAS tentaria a porta do DEV. Como o DEV define a porta hoje:"
    echo "   ExecStart: $(argv_de "$DEV_CB")"
    echo "   e as chaves de ambiente dele estao em: sudo $0 conferir"
    echo "Acrescente a chave de porta no $ENV_QAS/callback.env e rode aplicar de novo."
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi

  # ENDURECIMENTO HERDADO, NAO INVENTADO. A primeira versao deste script escrevia
  # ProtectSystem=strict nas duas unidades por parecer prudente. Com strict o sistema de arquivos
  # inteiro fica somente-leitura: se o processo escreve um arquivo qualquer, ele morre - e o erro
  # aparece como falha de aplicacao, nao de unidade. O receptor do DEV roda ha semanas; o que ele
  # tem configurado e o que comprovadamente funciona com ESTE binario.
  #
  # Entao cada diretiva vem da unidade do DEV, e so e escrita se o DEV a tiver de fato.
  # O TEXTO DA UNIDADE, E NAO O RELATORIO DELA.
  #
  # Duas versoes anteriores liam "systemctl show -p <nome>", enumerando as propriedades que eu
  # tinha LEMBRADO. As duas falharam pela mesma razao, em formas diferentes:
  #
  #   RestrictAddressFamilies veio como "~" - a representacao de uma lista negada vazia no
  #   RELATORIO, que nao e um valor que se escreve num arquivo de unidade.
  #
  #   LoadCredential veio como "[unprintable]": o systemd RECUSA imprimir esse valor, de
  #   proposito. A unidade do QAS nasceu sem ela, o motor nao achou CREDENTIALS_DIRECTORY e
  #   morreu em SD_MOTOR_CREDENCIAIS_SYSTEMD_AUSENTES - com a unidade parecendo correta.
  #
  # "systemctl cat" devolve o TEXTO dos arquivos, a unidade e os drop-ins na ordem em que o
  # systemd os aplica. Copiar esse texto nao depende de eu saber o que procurar, e e a mesma
  # correcao que o bloco do nginx precisou: copiar o que esta la, em vez de montar parecido.
  #
  # O que NAO e copiado, e por que:
  #   ExecStart*        reescrito com o release e a porta do QAS
  #   EnvironmentFile   o QAS tem o seu, com um arquivo so
  #   WorkingDirectory  reescrito com o release do QAS
  #   SyslogIdentifier  ganha sufixo, para o journal distinguir os ambientes
  #   User/Group        escritos logo abaixo, derivados do DEV
  #   SetCredential     carrega o VALOR da credencial; copiar segredo nao e trabalho deste
  #                     script. Se o DEV usar essa forma, o QAS vai DIZER que falta credencial.
  herdar() {
    local u="$1"
    systemctl cat "$u" 2>/dev/null \
      | awk '/^\[Service\]/{dentro=1;next} /^\[/{dentro=0} dentro' \
      | grep -vE '^[[:space:]]*([#;]|$)' \
      | grep -vE '^[[:space:]]*(ExecStart|ExecStartPre|ExecStartPost|ExecStop|EnvironmentFile|WorkingDirectory|SyslogIdentifier|SetCredential|User|Group)[[:space:]]*=' \
      | sed "s|$REL_CB/[^/ ]*|$REL_CB/$MARCA|g; s|$REL_MT/[^/ ]*|$REL_MT/$MARCA|g"
  }

  # CÓPIA DAS UNIDADES-BASE ANTES DE ESCREVER, para a guarda de release poder DESFAZER.
  #
  # A guarda roda depois do daemon-reload, quando as unidades novas ja estao no disco - e se ela
  # recusar, deixar a unidade-base reescrita seria mentir no disco: ela declararia uma release que
  # o drop-in nao deixa subir. Quem olhasse o arquivo depois leria a release nova e concluiria que
  # ela esta no ar.
  SELO_UNIDADE="$(date -u +%Y%m%dT%H%M%SZ)"
  for u in "$QAS_CB" "$QAS_MT"; do
    [ -f "$UNIDADES/$u.service" ] && cp -p "$UNIDADES/$u.service" "$UNIDADES/$u.service.antes-$SELO_UNIDADE"
  done
  echo "== escrevendo as unidades do QAS"

  # Argumentos do DEV com o release e a porta trocados. Vale para as duas unidades: derivar o
  # ExecStart evita que eu erre o nome do executavel ou esqueca um argumento.
  ARGV_MT="$(argv_de "$DEV_MT" | sed "s|$REL_MT/[^/ ]*|$REL_MT/$MARCA|")"
  [ -n "$ARGV_MT" ] || { echo "Nao consegui ler o ExecStart do $DEV_MT."; CONCLUIDO=1; exit 1; }

  DIR_MT="$(dir_de "$DEV_MT" | sed "s|$REL_MT/[^/ ]*|$REL_MT/$MARCA|")"
  DIR_CB="$(dir_de "$DEV_CB" | sed "s|$REL_CB/[^/ ]*|$REL_CB/$MARCA|")"

  # O rotulo do journal de cada unidade do DEV, para o do QAS sair com sufixo. Vazio e resposta:
  # sem rotulo no DEV, o QAS tambem nao ganha um inventado.
  ROTULO_CB="$(systemctl show "$DEV_CB" -p SyslogIdentifier --value 2>/dev/null)"
  ROTULO_MT="$(systemctl show "$DEV_MT" -p SyslogIdentifier --value 2>/dev/null)"

  # O QUE ESTA NO ExecStart TEM DE EXISTIR E SER EXECUTAVEL.
  #
  # O preparar ja da +x nos apphosts, mas isso cobre o que ele reconhece. Esta conferencia pega
  # o caso geral, porque pergunta pelo arquivo que a unidade VAI MESMO executar - seja o apphost,
  # seja o /usr/bin/dotnet.
  #
  # Sem ela, o erro e 203/EXEC: "Main process exited", sem uma linha do aplicativo, porque o
  # aplicativo nunca chegou a rodar. Quem le isso procura defeito de configuracao durante um bom
  # tempo antes de desconfiar da permissao de um arquivo.
  for argv in "$ARGV_CB" "$ARGV_MT"; do
    bin="${argv%% *}"
    if [ ! -f "$bin" ]; then
      echo "O ExecStart aponta para um arquivo que nao existe:"; echo "   $bin"
      echo "Nada foi alterado."; CONCLUIDO=1; exit 1
    fi
    if [ ! -x "$bin" ]; then
      echo "O ExecStart aponta para um arquivo SEM permissao de execucao:"
      echo "   $bin   (modo $(stat -c '%a' "$bin" 2>/dev/null))"
      echo "O systemd falharia com 203/EXEC, sem nenhuma linha do aplicativo. Corrija com:"
      echo "   sudo chmod +x $bin"
      echo "Nada foi alterado."; CONCLUIDO=1; exit 1
    fi
  done
  echo "== os dois executaveis do ExecStart existem e sao executaveis"

  {
    echo "[Unit]"
    echo "Description=FugaTES - receptor do Guardian, ambiente $NOME (porta $PORTA_QAS)"
    echo "After=network-online.target postgresql.service"
    echo "Wants=network-online.target"
    echo
    echo "[Service]"
    # Padroes ANTES do herdar: se a unidade do DEV declarar os seus, os dela vencem - num arquivo
    # de unidade a ultima definicao e a que vale. Assim o QAS nao perde um Restart deliberado do
    # DEV so porque eu tinha um padrao.
    echo "Restart=on-failure"
    echo "RestartSec=5"
    herdar "$DEV_CB"
    echo "User=$U"
    echo "Group=$U"
    echo "EnvironmentFile=$ENV_QAS/callback.env"
    if [ -n "$DIR_CB" ]; then echo "WorkingDirectory=$DIR_CB"; fi
    echo "ExecStart=$ARGV_CB"
    # O rotulo do journal e a UNICA diretiva que NAO se herda igual: com os dois ambientes
    # gravando sob o mesmo nome, a linha do QAS seria lida como linha do DEV - e e no journal
    # que se descobre qual ambiente recusou o que.
    if [ -n "$ROTULO_CB" ]; then echo "SyslogIdentifier=$ROTULO_CB-$SUF_ROTA"; fi
    echo
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } > "$UNIDADES/$QAS_CB.service"

  {
    echo "[Unit]"
    echo "Description=FugaTES - motor de protocolos SD, ambiente $NOME"
    echo "After=network-online.target postgresql.service"
    echo "Wants=network-online.target"
    echo
    echo "[Service]"
    echo "Restart=on-failure"
    echo "RestartSec=10"
    herdar "$DEV_MT"
    echo "User=$U"
    echo "Group=$U"
    echo "EnvironmentFile=$ENV_QAS/motor.env"
    if [ -n "$DIR_MT" ]; then echo "WorkingDirectory=$DIR_MT"; fi
    echo "ExecStart=$ARGV_MT"
    if [ -n "$ROTULO_MT" ]; then echo "SyslogIdentifier=$ROTULO_MT-$SUF_ROTA"; fi
    echo
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } > "$UNIDADES/$QAS_MT.service"

  # A UNIDADE DO QAS LEVOU O QUE A DO DEV TEM? Conferir contando, e nao confiando no herdar.
  #
  # Em 06/11/2026 o motor do QAS subiu sem LoadCredential, porque minha lista de diretivas era o
  # que eu tinha LEMBRADO de enumerar. O erro que chegou foi
  # SD_MOTOR_CREDENCIAIS_SYSTEMD_AUSENTES, do lado do APLICATIVO - a unidade parecia correta, e
  # nada no systemd acusava a falta. Uma diretiva ausente nao gera aviso nenhum: ela so deixa de
  # acontecer.
  #
  # Nenhum VALOR de credencial e lido ou impresso aqui - so quantas entradas existem de cada lado.
  FALTOU_DIRETIVA=0
  for par in "$QAS_CB:$DEV_CB" "$QAS_MT:$DEV_MT"; do
    qas="${par%%:*}"; dev="${par##*:}"
    for p in LoadCredential ReadWritePaths RuntimeDirectory StateDirectory ProtectSystem Type; do
      # Contando do TEXTO dos dois lados. O "systemctl show" nao serve nem para contar: ele
      # devolve "[unprintable]" para LoadCredential - uma unica palavra onde podem existir tres
      # credenciais, e nenhuma onde existe uma.
      n_dev="$(systemctl cat "$dev" 2>/dev/null \
               | awk '/^\[Service\]/{d=1;next} /^\[/{d=0} d' \
               | grep -cE "^[[:space:]]*$p[[:space:]]*=" || true)"
      n_qas="$(grep -cE "^$p=" "$UNIDADES/$qas.service" 2>/dev/null || true)"
      if [ "$n_dev" != "$n_qas" ]; then
        printf '   %s: %s - o DEV tem %s entrada(s), a unidade do QAS ficou com %s\n' \
               "$qas" "$p" "$n_dev" "$n_qas"
        FALTOU_DIRETIVA=1
      fi
    done
  done
  if [ "$FALTOU_DIRETIVA" != 0 ]; then
    echo "A unidade do QAS nao levou tudo que a do DEV tem. As unidades foram escritas mas NAO"
    echo "subiram. Me mande estas linhas: e defeito do herdar, nao do seu ambiente."
    CONCLUIDO=1; exit 1
  fi
  echo "== as unidades do QAS levaram as mesmas diretivas de lista que as do DEV"

  echo "   as duas unidades, para voce conferir antes de subirem:"
  for u in "$QAS_CB" "$QAS_MT"; do
    echo "   --- $UNIDADES/$u.service"
    sed 's/^/      /' "$UNIDADES/$u.service"
  done
  echo

  systemctl daemon-reload

  # A GUARDA DE RELEASE, ANTES DE REINICIAR. Ver as funcoes no alto do arquivo.
  #
  # O daemon-reload acima e o que faz o argv_de devolver a definicao EFETIVA - unidade-base mais
  # drop-ins. Reload nao reinicia nada, entao conferir aqui nao mexe em servico nenhum: se a
  # release nao for a pretendida, nada subiu e nada muda.
  echo "== a release pretendida e a que vai subir?"
  DIVERGIU=0
  conferir_release_efetiva "$QAS_CB" "$ARGV_CB" || DIVERGIU=1
  conferir_release_efetiva "$QAS_MT" "$ARGV_MT" || DIVERGIU=1
  if [ "$DIVERGIU" != 0 ]; then
    echo
    echo "NAO VOU REINICIAR. Trocar a release por aqui nao teria efeito, e o 'Pronto' seria falso."
    echo "Devolvendo as unidades-base ao que estavam:"
    for u in "$QAS_CB" "$QAS_MT"; do
      if [ -f "$UNIDADES/$u.service.antes-$SELO_UNIDADE" ]; then
        mv -f "$UNIDADES/$u.service.antes-$SELO_UNIDADE" "$UNIDADES/$u.service"
        echo "   devolvida $UNIDADES/$u.service"
      else
        rm -f "$UNIDADES/$u.service"
        echo "   removida $UNIDADES/$u.service (nao existia antes desta corrida)"
      fi
    done
    systemctl daemon-reload
    echo
    echo "Os servicos continuam como estavam, com a release que ja rodava. Para trocar de verdade,"
    echo "decida o que fazer com o drop-in que prevalece - este script nao o altera de proposito."
    CONCLUIDO=1; exit 1
  fi
  echo "   as duas unidades sobem a release $MARCA"
  for u in "$QAS_CB" "$QAS_MT"; do rm -f "$UNIDADES/$u.service.antes-$SELO_UNIDADE"; done

  echo "== subindo"
  # ENGOLIR O ERRO DE SUBIDA FOI O QUE DEIXOU O MOTOR PARADO SEM NINGUEM SABER.
  #
  # A versao anterior fazia "enable --now ... >/dev/null 2>&1 || true" nas duas unidades, e o
  # veredito final so conferia o HTTP do receptor. Em 06/11/2026 o motor ficou inativo e o script
  # imprimiu "Pronto" assim mesmo - exatamente o tipo de sucesso falso que passei o dia
  # perseguindo nas ferramentas dos outros.
  #
  # "enable" e "start" separados, porque so o segundo pode falhar de forma interessante, e o que
  # ele disser vai para a tela.
  for u in "$QAS_CB" "$QAS_MT"; do
    systemctl enable "$u" >/dev/null 2>&1 || true
    systemctl restart "$u" || echo "   o systemd recusou subir $u (veja o journal abaixo)"
  done
  sleep 4

  echo
  echo "== estado"
  printf '  %-34s %s\n' "$QAS_CB" "$(ativo "$QAS_CB")"
  printf '  %-34s %s\n' "$QAS_MT" "$(ativo "$QAS_MT")"
  echo
  echo "== a rota do QAS responde na porta $PORTA_QAS?"
  cod="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:$PORTA_QAS/api/guardian/set26/callback/venda" || echo ERRO)"
  echo "   GET /venda = $cod   (200 = receptor pronto)"
  echo
  echo "== o DEV110 continua intocado?"
  printf '  %-34s %s\n' "$DEV_CB" "$(ativo "$DEV_CB")"
  printf '  %-34s %s\n' "$DEV_MT" "$(ativo "$DEV_MT")"
  echo
  # O VEREDITO COBRE OS DOIS SERVICOS, e nao so o que responde HTTP.
  #
  # Ate 06/11/2026 so o HTTP do receptor era conferido, e o motor podia ficar parado sob um
  # "Pronto". Um ambiente com metade dos servicos de pe nao esta pronto - e o motor e justamente
  # quem cria a remessa no SAP.
  PARADO=0
  for u in "$QAS_CB" "$QAS_MT"; do
    case "$(ativo "$u")" in
      active) ;;
      *) echo "O servico $u nao esta ativo. Veja o porque:"
         echo "   sudo journalctl -u $u -n 40 --no-pager"
         PARADO=1 ;;
    esac
  done
  if [ "$cod" != "200" ]; then
    echo "O receptor do QAS nao respondeu 200 na porta $PORTA_QAS. Veja o porque:"
    echo "   sudo journalctl -u $QAS_CB -n 40 --no-pager"
    PARADO=1
  fi

  # A PROVA DA TROCA, LIDA DO PROCESSO. Rota respondendo e servico ativo nao provam qual binario
  # subiu: em 01/12/2026 os dois disseram sim sobre a release anterior. O /proc/<MainPID>/cmdline
  # e o unico lugar que nao mente, e e por isso que o veredito depende dele.
  echo
  echo "== qual release esta REALMENTE em execucao?"
  provar_release_em_execucao "$QAS_CB" "$ARGV_CB" || PARADO=1
  provar_release_em_execucao "$QAS_MT" "$ARGV_MT" || PARADO=1

  [ "$PARADO" = 0 ] || { CONCLUIDO=1; exit 1; }
  echo "Pronto: os DOIS servicos do $NOME estao ativos, a rota responde e o processo no ar e a"
  echo "release $MARCA - conferido no /proc do MainPID, e nao pelo texto da unidade."
  echo "Falta a rota no nginx, se ainda nao: sudo ./instalar-rotas-qas.sh aplicar"
  CONCLUIDO=1
  ;;

reverter)
  echo "Isto para e remove as unidades do QAS. O DEV110 nao e tocado."
  printf 'Para confirmar, escreva exatamente: REVERTER QAS\n> '
  read -r r
  [ "$r" = "REVERTER QAS" ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }
  for u in "$QAS_CB" "$QAS_MT"; do
    systemctl disable --now "$u" >/dev/null 2>&1 || true
    rm -f "$UNIDADES/$u.service"
  done
  systemctl daemon-reload
  echo "Unidades removidas. Os releases e o $ENV_QAS ficaram - apague a mao se quiser."
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo $0 {conferir|preparar|aplicar|reverter}"
  CONCLUIDO=1; exit 1
  ;;
esac
