# A TABELA DO AMBIENTE DE PRODUCAO, LIDA PELOS INSTALADORES DO PRD.
#
# Este arquivo nao faz nada: ele so define variaveis e funcoes. Os instaladores o leem com "source".
#
# POR QUE NAO E UMA LINHA NO ambiente-qas.sh. Aquela tabela se chama "A TABELA DOS AMBIENTES DE
# QUALIDADE" e e lida por ONZE instaladores que moram na vm-fugatesbio. Uma linha "PRD)" ali daria
# a todos os onze a capacidade de instalar PRODUCAO - e nenhum deles tem ideia do que e maquina:
# "AMB=PRD sudo ./instalar-servicos-qas.sh aplicar", rodado na VM de homologacao, criaria as
# unidades de producao ao lado das de QAS, apontando para o banco de producao. A tabela de la nao
# tem onde recusar isso, porque quando ela foi escrita havia uma maquina so.
#
# E O CUSTO DESSA ESCOLHA, dito aqui para nao ser descoberto depois: as DERIVACOES abaixo - nomes
# de unidade a partir do sufixo, nomes de papel a partir do prefixo - sao uma SEGUNDA COPIA das do
# ambiente-qas.sh. E a mesma familia de defeito que aquele arquivo existe para evitar, e a unica
# defesa e esta frase: QUEM MUDAR A REGRA DE DERIVACAO DE UM LADO MUDA DO OUTRO. O que NAO esta
# duplicado, de proposito, sao os VALORES - porta, banco, papel, rota: esses sao de producao e nao
# tem irmao em lugar nenhum.
#
# AS PORTAS AQUI TEM DE CONCORDAR COM O CODIGO. PORTA_RECEPTOR e o par (ambiente, porta) de
# IngressosPrivadosReceptor.Prd; PORTA_LEITURA e o canal de LeituraPrivadaIngressos.Prd;
# PORTA_COMANDO e o de ComandoRetryIngressos.Prd. Mudar uma aqui sem mudar a lista de la faz o
# servico subir e recusar toda requisicao em silencio.
#
# Uso, dentro de um instalador:
#     . "$(dirname "$0")/ambiente-prd.sh"

NOME=PRD

# A MAQUINA, e esta e a variavel que o ambiente-qas.sh nao tem. Vem da tabela do codigo
# (MaquinasAprovadas.Prd). Quem carrega esta tabela chama "exigir_maquina_de_producao" antes de
# qualquer leitura de estado - ver o fim deste arquivo.
HOST_PRD="${HOST_PRD:-vmfugatesprodfbc}"
IP_PRD=192.168.17.237

PORTA_RECEPTOR=18090                                    # IngressosPrivadosReceptor.Prd
PORTA_LEITURA=18770                                     # LeituraPrivadaIngressos.Prd
PORTA_COMANDO=18771                                     # ComandoRetryIngressos.Prd

# O CLIENT DO SAP NAO TEM VALOR AQUI, e a ausencia e a decisao de 07/12/2026: o par SAP produtivo
# nao existe no codigo (AmbientesSap.AguardandoPar) porque um par provisorio seria um par
# APROVADO - passaria o EhAprovado e gravaria no endereco errado com toda a confianca.
#
# NO ambiente-qas.sh ESTE E O VALOR MAIS PERIGOSO DO ARQUIVO. O comentario de la diz: "errado, ele
# nao da recusa, da o OUTRO ambiente aprovado, que grava no SAP errado sem nada reclamar". Em
# producao isso significaria gravar no SAP de homologacao - ou, pior, homologacao gravando aqui.
# Enquanto estiver vazio, todo caminho que fale com o SAP recusa o PRD, que e o estado certo.
SAP_CLI="${SAP_CLI:-}"
SAP_URL="${SAP_URL:-}"

# DUAS CONVENCOES DE NOME, como no ambiente-qas.sh - e aqui elas coincidem, pela primeira vez.
#
# Nos QAS elas divergem por historia: SUF_UNIDADE do QAS120 e "qas" SEM numero, porque as unidades
# nasceram quando havia um ambiente de qualidade so, e renomear qualquer uma delas hoje pararia
# servico no ar. O PRD nasce depois de tudo isso, entao as duas podem ser "prd" - e continuam
# sendo DUAS variaveis de proposito, para o instalador do PRD poder ser lido ao lado do do QAS sem
# que a diferenca pareca erro.
SUF_UNIDADE=prd
SUF_ROTA=prd

DIR_PADRAO=/etc/fugates/prd
BANCO=fugates_prd                                       # AmbientesBanco.Prd
PREFIXO_PAPEL=fugates_prd_
APROVACAO_LEITURA='FUGATES-UNIFIED-POSTGRESQL-PRD'      # LeituraPrivadaIngressos.Prd

# Os papeis, derivados do prefixo num lugar so. MESMA REGRA do ambiente-qas.sh - ver o aviso do
# cabecalho sobre as duas copias.
PAPEL_ACM="${PREFIXO_PAPEL}acm_app"
PAPEL_SD="${PREFIXO_PAPEL}sd_app"
PAPEL_MM="${PREFIXO_PAPEL}mm_app"
PAPEL_LEITURA="${PREFIXO_PAPEL}read_app"
PAPEL_SAP_INBOUND="${PREFIXO_PAPEL}sap_inbound_app"

# As unidades, derivadas do sufixo num lugar so. MESMA REGRA do ambiente-qas.sh. Os tres primeiros
# nomes tem de dizer exatamente o que UnidadesSystemd.Prd diz - a lista do codigo e a que o
# desktop e os diagnosticos usam para procurar o servico.
UNIDADE_CB="fugates-callback-$SUF_UNIDADE"              # UnidadesSystemd.Prd.Receptor
UNIDADE_SD="fugates-sd-protocolo-$SUF_UNIDADE"          # UnidadesSystemd.Prd.MotorSd
UNIDADE_COMANDO="fugates-acm-manual-retry-$SUF_UNIDADE" # UnidadesSystemd.Prd.ComandoRetry
UNIDADE_LEITURA="fugates-leitura-$SUF_UNIDADE"
UNIDADE_MM="fugates-mm-$SUF_UNIDADE-purchase-orders"
UNIDADE_ACM="fugates-acm-motor-$SUF_UNIDADE"

# Diretorio de estado do MM. Irmao do nome da unidade, como no QAS - e tem de bater com
# MmRetryPolicyFile.Caminhos para o PRD.
MM_DIR_PADRAO="/var/lib/fugates-mm-$SUF_UNIDADE"

# A ROTA DE RETORNO DO SD, e ela NAO e derivavel do sufixo.
#
# O valor vai DENTRO do pre-cadastro mandado ao Guardian, dizendo onde devolver a pesagem, e a
# guarda do codigo (RotasRetornoSd) compara o caminho BYTE A BYTE. O nginx expoe duas formas de
# cada rota, e qual vale e a que o operador combinou com o Guardian, nao a que o sufixo sugere.
#
# O PRD USA A FORMA LONGA, como o QAS110 - ver RotasRetornoSd.Prd. Escrever "/venda-prd" aqui
# entregaria a forma curta para quem preencher o motor.env, o aplicar ACEITARIA (a guarda dele so
# exige que a URL termine em "-$SUF_ROTA", o que as duas formas fazem) e o protocolo nasceria
# bloqueado depois, em execucao, com SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE - um codigo que fala de
# "outro ambiente" sobre uma rota que e deste. Foi isso que aconteceu no QAS110.
ROTA_RETORNO_SD="${ROTA_RETORNO_SD:-/api/guardian/set26/callback/venda-prd}"

# ---------------------------------------------------------------- a maquina, antes de tudo
#
# POR QUE E UMA FUNCAO E NAO UMA LINHA SOLTA. Esta tabela e SOURCED, e uma linha solta que
# terminasse em erro faria o "." devolver nao-zero: no chamador com "set -e" o script morre ali,
# sem imprimir nada. Foi o defeito de 30/11/2026 no ambiente-qas.sh, que derrubou ONZE
# instaladores em silencio por uma linha com "&&" no fim do arquivo. Aqui a recusa e explicita,
# chamada pelo instalador quando ele quiser, e esta tabela continua terminando em "true".
exigir_maquina_de_producao() {
  _aqui="$(hostname)"
  if [ "$(printf '%s' "$_aqui" | tr 'A-Z' 'a-z')" != "$(printf '%s' "$HOST_PRD" | tr 'A-Z' 'a-z')" ]; then
    echo "Esta maquina e \"$_aqui\", e os instaladores do PRD sao da maquina de PRODUCAO (\"$HOST_PRD\")." >&2
    echo >&2
    echo "  Na vm-fugatesbio quem instala e o deploy/qas-dev/instalar-servicos-qas.sh, com AMB=." >&2
    echo "  Criar as unidades do PRD no cluster de homologacao poria os servicos de producao ao" >&2
    echo "  lado dos de QAS, apontando para o banco de producao - e e isso que esta guarda impede." >&2
    echo >&2
    echo "  Se a maquina foi RENOMEADA, diga o nome de proposito e acerte a MaquinasAprovadas.Prd" >&2
    echo "  no codigo, senao o servico recusa a partida com MM_VM_HOST_REJECTED:" >&2
    echo "    sudo HOST_PRD=$_aqui <instalador> ..." >&2
    return 1
  fi
  return 0
}

# >>> GUARDA_RELEASE_INICIO  (o testar-guarda-release.sh extrai deste marcador ao de fim)
# ------------------------------------------------------------------ a release que DE FATO roda
#
# POR QUE ISTO EXISTE. Em 01/12/2026, no QAS130, o instalador reescreveu as duas unidades-base,
# imprimiu as unidades novas na tela, reiniciou os servicos, conferiu que a rota respondia 200 e
# declarou "Pronto: os DOIS servicos estao ativos e a rota responde". Tudo verdade. E o binario no
# ar continuou o anterior.
#
# A causa: havia QUATRO drop-ins em /etc/systemd/system/<unidade>.service.d/, todos com
# "ExecStart=" vazio seguido de um novo ExecStart, cada um apontando para a sua propria release. O
# systemd aplica drop-in em ordem lexicografica do NOME, entao o de nome maior vence a
# unidade-base - e os nomes tinham uma escalada de "z" justamente para se vencerem entre si.
#
# WorkingDirectory e HTTP 200 NAO DIZEM QUAL DLL SUBIU: o primeiro e texto da unidade e o segundo
# responde igual com o binario velho. A unica prova de que a release trocou e o
# /proc/<MainPID>/cmdline do processo no ar.
#
# ESTA E A QUARTA COPIA deste bloco - as outras tres estao no instalar-servicos-qas.sh, no
# instalar-leitura-qas.sh e no instalar-leitura-dev.sh. Ela esta AQUI, na tabela, e nao dentro do
# instalador do PRD, porque e o que o comentario da primeira copia recomenda: "se um dia
# consolidar, o lugar e o ambiente-qas.sh, que os dois ja carregam". No lado do PRD ha uma copia
# so, e os instaladores do PRD a recebem por source.
#
# AS CINCO FUNCOES TEM DE SER IDENTICAS NAS QUATRO COPIAS, e isso nao e promessa: o
# testar-guarda-release.sh compara funcao por funcao e reprova divergencia. Esta copia esta na
# lista dele.
REL_RAIZ="${REL_RAIZ:-/opt/fugates/releases}"
# O /proc vai por variavel pelo mesmo motivo que UNIDADES e DIR_PADRAO vao: para o ensaio poder
# apontar para uma arvore falsa. Em producao ninguem a define.
PROC_RAIZ="${PROC_RAIZ:-/proc}"

# O caminho que IDENTIFICA a release dentro de uma linha de comando: a primeira palavra sob o
# diretorio de releases. Cobre as duas formas - "dotnet <...>/X.dll --urls ..." do receptor e o
# executavel nativo "<...>/FugaTES.HostIntegracao" do motor. SO ESTE CAMINHO SAI DAQUI, e nunca a
# linha inteira: argumento de processo pode levar coisa que nao se imprime.
binario_da_release() {
  printf '%s\n' "$1" | tr ' \t' '\n\n' | grep -m1 -E "^$REL_RAIZ/" || true
}

# O ExecStart EFETIVO da unidade - unidade-base MAIS drop-ins, como o systemd a entende.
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

# ANTES de reiniciar: a unidade carregada vai subir a release que este script pretende? Exige
# daemon-reload antes - sem ele o argv devolve a definicao velha, que foi metade do engano de 01/12.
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

# O STATUS DESTA TABELA E SEMPRE 0. Ver o comentario do exigir_maquina_de_producao - nenhuma linha
# futura acrescentada aqui decide, pelo seu proprio resultado, se o chamador continua vivo.
true
