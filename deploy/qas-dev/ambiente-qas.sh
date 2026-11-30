# A TABELA DOS AMBIENTES DE QUALIDADE, LIDA PELOS SEIS INSTALADORES.
#
# Este arquivo nao faz nada: ele so define variaveis. Os instaladores o leem com "source".
#
# O SEXTO entrou em 11/11/2026: o liberar-ip-qas.sh, que tinha "qas120" cravado em nove lugares
# e, invocado com AMB=QAS130, mexia no nginx e no callback.env do QAS120 dizendo "aplicado".
#
# POR QUE ELE EXISTE. Parametrizar os cinco instaladores por ambiente, cada um com a propria
# tabela, criaria CINCO COPIAS da mesma decisao - e seria o mesmo defeito que a parametrizacao
# estava evitando. Em 09/11/2026 eu escrevi a tabela dentro do instalar-servicos-qas.sh e, ao
# comecar o segundo, vi que ia copia-la. Entao ela saiu para ca antes da segunda copia existir.
#
# A MESMA FAMILIA DE DEFEITO desta semana: a mesma regra em duas copias, corrigida numa so.
# Derrubou pesagem tres vezes em tres dias (IdAgendamento, IdParceiro, IdTransportadora) e a porta
# do receptor chegou a estar escrita em tres lugares.
#
# DUAS CONVENCOES DE NOME, E E POR ISSO QUE SAO DUAS VARIAVEIS:
#
#   SUF_UNIDADE  entra em NOME DE UNIDADE, DE DIRETORIO DE ESTADO e DE CREDENCIAL. No QAS120 e
#                "qas", SEM numero - as unidades nasceram quando havia um ambiente de qualidade
#                so (fugates-callback-qas, fugates-mm-qas-purchase-orders, /var/lib/fugates-mm-qas).
#                Renomear qualquer uma delas hoje pararia servico que esta no ar.
#
#   SUF_ROTA     entra em ROTA PUBLICA do nginx e nos diretorios de armazenamento derivados dela.
#                No QAS120 e "qas120", COM numero (/venda-qas120, /recebimento-qas120).
#
# Derivar as duas de um sufixo so daria "/etc/fugates/qas" ou "fugates-callback-qas120" - nos dois
# casos um nome que NAO EXISTE, e o erro apareceria como arquivo ou unidade ausente, longe da
# causa. Nome de unidade, de diretorio e de credencial e CONTRATO com o que esta instalado: nao se
# deriva por elegancia.
#
# AS PORTAS AQUI TEM DE CONCORDAR COM O CODIGO. PORTA_RECEPTOR e o par (ambiente, porta) de
# IngressosPrivadosReceptor; PORTA_LEITURA e o canal de LeituraPrivadaIngressos. Mudar uma aqui
# sem mudar a lista de la faz o servico subir e recusar toda requisicao em silencio.
#
# Uso, dentro de um instalador:
#     . "$(dirname "$0")/ambiente-qas.sh"

AMB="${AMB:-QAS120}"

case "$AMB" in

  QAS120)
    NOME=QAS120
    PORTA_RECEPTOR=18087                                    # IngressosPrivadosReceptor.Qas120
    PORTA_LEITURA=18764                                     # LeituraPrivadaIngressos.Qas120
    PORTA_COMANDO=18766                                     # ComandoRetryIngressos.Qas120
    SAP_CLI=120
    SUF_UNIDADE=qas
    SUF_ROTA=qas120
    DIR_PADRAO=/etc/fugates/qas120
    BANCO=fugates_qas
    PREFIXO_PAPEL=fugates_qas_
    APROVACAO_LEITURA='FUGATES-UNIFIED-POSTGRESQL-QAS120'
    ;;

  QAS130)
    NOME=QAS130
    PORTA_RECEPTOR=18088                                    # IngressosPrivadosReceptor.Qas130
    PORTA_LEITURA=18765                                     # LeituraPrivadaIngressos.Qas130
    PORTA_COMANDO=18767                                     # ComandoRetryIngressos.Qas130
    SAP_CLI=130
    SUF_UNIDADE=qas130
    SUF_ROTA=qas130
    DIR_PADRAO=/etc/fugates/qas130
    BANCO=fugates_qas130
    PREFIXO_PAPEL=fugates_qas130_
    APROVACAO_LEITURA='FUGATES-UNIFIED-POSTGRESQL-QAS130'
    ;;

  QAS110)
    NOME=QAS110
    PORTA_RECEPTOR=18089                                    # IngressosPrivadosReceptor.Qas110
    PORTA_LEITURA=18768                                     # LeituraPrivadaIngressos.Qas110
    PORTA_COMANDO=18769                                     # ComandoRetryIngressos.Qas110
    SAP_CLI=110
    SUF_UNIDADE=qas110
    SUF_ROTA=qas110
    DIR_PADRAO=/etc/fugates/qas110
    BANCO=fugates_qas110
    PREFIXO_PAPEL=fugates_qas110_
    APROVACAO_LEITURA='FUGATES-UNIFIED-POSTGRESQL-QAS110'
    ;;

  *)
    echo "AMB desconhecido: \"$AMB\". Use QAS110, QAS120 ou QAS130." >&2
    exit 1 ;;

esac

# A ORIGEM DO SAP E A MESMA PARA OS TRES QAS - um servidor servindo tres clients, confirmado pelo
# operador em 09/11/2026 (120 e 130) e em 26/11/2026 (110). Entre eles SO O CLIENT SEPARA, e e por
# isso que SAP_CLI e o valor mais importante deste arquivo: errado, ele nao da recusa, da o OUTRO
# ambiente aprovado, que grava no SAP errado sem nada reclamar. Ver AmbientesSap.Qas130.
#
# COM O QAS110 ISSO PIOROU, e o aviso fica aqui porque e aqui que o valor e escolhido: o client
# "110" tambem e o do DEV110, e o que separa os dois ambientes passa a ser SO a origem - uma letra,
# "qs4ci" contra "ds4ci". Um SAP_CLI=110 com a URL do DEV e um ambiente aprovado, nao um erro.
# Ver AmbientesSap.Qas110.
SAP_URL='https://vhfufqs4ci.sap.fugacouros.com.br:44300'

# Os papeis, derivados do prefixo num lugar so.
PAPEL_ACM="${PREFIXO_PAPEL}acm_app"
PAPEL_SD="${PREFIXO_PAPEL}sd_app"
PAPEL_MM="${PREFIXO_PAPEL}mm_app"
PAPEL_LEITURA="${PREFIXO_PAPEL}read_app"
PAPEL_SAP_INBOUND="${PREFIXO_PAPEL}sap_inbound_app"

# As unidades, derivadas do sufixo de unidade num lugar so.
UNIDADE_CB="fugates-callback-$SUF_UNIDADE"
UNIDADE_SD="fugates-sd-protocolo-$SUF_UNIDADE"
UNIDADE_LEITURA="fugates-leitura-$SUF_UNIDADE"
UNIDADE_MM="fugates-mm-$SUF_UNIDADE-purchase-orders"
UNIDADE_ACM="fugates-acm-motor-$SUF_UNIDADE"
# O servico de comandos de reenvio. O do DEV110 se chama fugates-acm-manual-retry, sem sufixo.
UNIDADE_COMANDO="fugates-acm-manual-retry-$SUF_UNIDADE"

# Diretorio de estado do MM. Segue o SUF_UNIDADE porque e irmao do nome da unidade.
MM_DIR_PADRAO="/var/lib/fugates-mm-$SUF_UNIDADE"

# A ROTA DE RETORNO DO SD, e ela NAO e derivavel do sufixo.
#
# O valor vai DENTRO do pre-cadastro mandado ao Guardian, dizendo onde devolver a pesagem, e a
# guarda do codigo (RotasRetornoSd) compara o caminho BYTE A BYTE. O nginx expoe DUAS formas de
# cada rota - a curta na raiz e a longa sob o caminho canonico -, e qual delas vale e a que o
# operador combinou com o Guardian, nao a que o sufixo sugere.
#
# QAS120 e QAS130 usam a curta; o QAS110 usa a LONGA, combinada em 26/11/2026. Ver
# RotasRetornoSd.Qas110 e AcmR104Bindings.InternalHmlUrlQas110 - as tres tem de dizer a mesma
# coisa sobre este ambiente.
#
# POR QUE AQUI: o instalar-servicos-qas.sh escrevia "/venda-$SUF_ROTA" no modelo do motor.env. No
# QAS110 isso entrega a forma curta para quem for preencher, e o aplicar ACEITA - a guarda dele so
# exige que a URL termine em "-$SUF_ROTA", o que as duas formas fazem. O protocolo nasceria
# bloqueado depois, em tempo de execucao, com SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE: um codigo que fala
# de "outro ambiente" sobre uma rota que e deste.
ROTA_RETORNO_SD="${ROTA_RETORNO_SD:-/venda-$SUF_ROTA}"
# ESTE if NAO PODE SER UM "&&", E O MOTIVO NAO E ESTILO.
#
# A linha era:
#
#   [ "$NOME" = QAS110 ] && ROTA_RETORNO_SD="/api/guardian/set26/callback/venda-qas110"
#
# Sendo a ULTIMA linha de um arquivo que e SOURCED, o status dela e o status do source. Com
# NOME=QAS110 o teste da 0 e tudo segue; com QAS120 ou QAS130 o "&&" curto-circuita, o compound
# retorna 1, o ". ambiente-qas.sh" retorna 1 - e no chamador com "set -e" o script MORRE ALI,
# sem imprimir uma linha.
#
# Em 30/11/2026 isso derrubou o instalar-mm-qas.sh no QAS120 em silencio, com exit 1 e saida
# vazia, inclusive no "conferir", que nao altera nada. Levou um rastreio com "bash -x" para
# aparecer, porque nao havia o que ler. E nao era um script: eram ONZE, todos os que carregam
# esta tabela com "set -euo pipefail" - instalar-acm, instalar-comando, instalar-leitura,
# instalar-mm, instalar-release-acm, instalar-rotas, instalar-servicos, liberar-ip,
# ligar-ingresso-sap, mapear-material e mapear-parceiro. Todos quebrados para DOIS dos tres
# ambientes, desde que o QAS110 nasceu, por uma linha que so olhava para o QAS110.
#
# Um "if" com condicao falsa retorna 0. E o "true" do fim fecha a classe inteira: nenhuma linha
# futura acrescentada aqui decide, pelo seu proprio resultado, se o chamador continua vivo.
if [ "$NOME" = QAS110 ]; then
  ROTA_RETORNO_SD="/api/guardian/set26/callback/venda-qas110"
fi

# O STATUS DESTA TABELA E SEMPRE 0. Ver o comentario acima - nao remova.
true
