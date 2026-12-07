#!/usr/bin/env bash
# Tira da VM de HOMOLOGACAO o retrato do fugates_qas130, para a VM de PRODUCAO criar o banco dela.
#
# POR QUE ESTE ARQUIVO EXISTE, e e a diferenca que o ambiente de producao trouxe. Os quatro
# ambientes anteriores nasceram um do outro NO MESMO CLUSTER: o criar-banco-qas110.sh faz
# "pg_dump -d fugates_qas130" na propria maquina, porque origem e destino moram ali. O PRD roda em
# OUTRA maquina (vmfugatesprodfbc, 192.168.17.237), onde o fugates_qas130 nao existe - nem deve
# existir. Entao o que era uma chamada virou dois passos, e este e o primeiro.
#
# E ELE NAO ASSUME CONFIANCA ENTRE AS DUAS MAQUINAS. Nada aqui abre conexao para a producao: o
# script so LE o cluster de homologacao e escreve um arquivo. Quem leva o arquivo e voce. Fazer
# este script alcancar a producao exigiria chave ou senha de producao guardada na maquina de
# homologacao, e seria um caminho de escrita de HML para PRD que hoje nao existe e que nao vale
# criar por conveniencia de deploy.
#
# ELE NAO ALTERA NADA, e isso e verificado e nao prometido: a unica escrita e no diretorio de
# saida. Toda consulta e de leitura, o pg_dump e --schema-only, e o fim do script confere que o
# fugates_qas130 continua com o mesmo numero de tabelas e o mesmo dono de antes.
#
# O QUE O RETRATO LEVA, e cada peca existe por um motivo:
#
#   estrutura.sql     o esquema, sem uma linha de dado (--schema-only) e sem os papeis da origem
#                     (--no-owner --no-privileges). Os papeis do PRD sao postos do outro lado.
#   retrato.env       encoding, collate e ctype da ORIGEM. O criar-banco do outro lado nao pode
#                     ler isso do catalogo, porque a origem nao esta la - e escrever "UTF8" a mao
#                     num CREATE DATABASE e como o banco nasce com ordenacao diferente da origem
#                     e um indice de texto passa a ordenar de outro jeito, o que ninguem descobre
#                     ate uma consulta devolver linha fora de ordem.
#   privilegios.tsv   a matriz de privilegios da origem, JA NORMALIZADA - o prefixo do ambiente e
#                     retirado do nome do papel, exatamente como o alinhar-privilegios-qas110.sh
#                     faz, para o outro lado poder comparar com "comm".
#
#                     ESTA E A PECA QUE OS QUATRO AMBIENTES ANTERIORES NAO TIVERAM NA HORA CERTA.
#                     O criar-banco concede privilegio com "GRANT ... ON ALL TABLES", que ACHATA
#                     qualquer excecao por tabela da origem: em 26/11/2026 o QAS110 nasceu com 450
#                     concessoes contra 383 do QAS130, e entre elas seis papeis com ESCRITA em
#                     fugates.usuario - a tabela de login, com senha em texto puro - que na origem
#                     nao tem nenhuma. Foi corrigido depois, por um passo proprio. Levando a matriz
#                     junto, o PRD pode ser alinhado na mesma volta em que nasce, e nao semanas
#                     depois.
#   MANIFESTO.txt     o que foi lido, de onde, quando e com que SHA256 - para o outro lado recusar
#                     um par (estrutura, retrato) que nao saiu da mesma corrida.
#
# NENHUMA SENHA E LIDA OU ESCRITA. Nada aqui toca pg_authid nem .pgpass; os papeis do PRD nascem
# sem senha do outro lado, e quem as define e o operador, com "\password".
#
# Uso, na VM de homologacao:
#   sudo ./exportar-estrutura-prd.sh conferir     # nada e lido ainda: so diz o que vai ler
#   sudo ./exportar-estrutura-prd.sh gerar        # escreve o retrato em SAIDA
#
# Depois leve o diretorio para a VM de producao e rode o criar-banco-prd.sh de la.

set -Eeuo pipefail

PORTA="${PORTA:-5433}"
DB_ORIGEM="${DB_ORIGEM:-fugates_qas130}"
SAIDA="${SAIDA:-/tmp/retrato-prd-$(date -u +%Y%m%dT%H%M%SZ)}"
# O host do socket, e nao TCP: o mesmo caminho que os irmaos usam.
HOST="${HOST:-/var/run/postgresql}"

# ---------------------------------------------------------------- nunca termina calado

CONCLUIDO=0
LINHA_DO_ERRO="?"

# O LINENO TEM DE SER CAPTURADO NO ERR, e nao lido dentro do trap de EXIT: ali ele vale a linha do
# PROPRIO trap, e o script dizia "FALHOU na linha 1" sempre - uma mensagem com cara de informacao
# e sem nenhuma. Medido na primeira corrida deste arquivo, 07/12/2026.
trap 'LINHA_DO_ERRO=$LINENO' ERR
trap 'if [ "$CONCLUIDO" != 1 ]; then echo; echo "FALHOU na linha $LINHA_DO_ERRO. Nada foi aproveitado."; fi' EXIT
trap 'echo; echo "INTERROMPIDO."; exit 130' INT TERM

# ------------------------------------------------------------------------ leitura

pg()   { sudo -u postgres psql -X -At -w -v ON_ERROR_STOP=1 -h "$HOST" -p "$PORTA" "$@"; }
pg_q() { pg -d "$1" -c "$2"; }

# PARADA EXPLICADA, que e diferente de falha. O trap de EXIT existe para a morte SILENCIOSA - o
# script que acaba no meio sem dizer nada. Quando ele mesmo acabou de explicar o problema, o
# "FALHOU na linha ?" logo abaixo nao acrescenta nada e empurra a explicacao para cima, longe dos
# olhos. Pior: acostuma quem le a passar por cima de um FALHOU, e um dia ele sera o de verdade.
parar() {
  echo
  echo "$1"
  CONCLUIDO=1
  exit "${2:-1}"
}

exigir() {
  command -v "$1" >/dev/null 2>&1 || parar "FALTA o comando $1 nesta maquina."
}

existe_banco() {
  [ "$(pg_q postgres "select count(*) from pg_database where datname='$1'")" = "1" ]
}

# A matriz de privilegios da origem, na MESMA forma que o alinhador compara. O regexp tira o
# prefixo do ambiente do nome do papel ("fugates_qas130_sd_app" -> "sd_app"), para a matriz servir
# a um ambiente de outro nome. Copiado do alinhar-privilegios-qas110.sh de proposito: se as duas
# formas divergirem, o "comm" do outro lado acusa diferenca em TUDO, e a mensagem nao diria porque.
Q_PRIV="select table_schema || '.' || table_name || '|' || regexp_replace(grantee, '^fugates_[a-z0-9]+_', '') || '|' || privilege_type
   from information_schema.role_table_grants
   where table_schema in ('fugates','masterdata') and grantee like 'fugates%'
   order by 1;"

Q_TABELAS="select count(*) from information_schema.tables
   where table_schema in ('fugates','masterdata') and table_type='BASE TABLE';"

mostrar_estado() {
  echo "=============================================================="
  echo " O QUE SERA LIDO  (nada e alterado em nenhum modo)"
  echo "=============================================================="
  echo "  cluster .......... porta $PORTA, socket $HOST"
  echo "  origem ........... $DB_ORIGEM"
  if ! existe_banco "$DB_ORIGEM"; then
    echo
    parar "  O banco $DB_ORIGEM NAO EXISTE neste cluster.
  Este script roda na VM de HOMOLOGACAO (vm-fugatesbio), onde ele mora.
  Na VM de producao quem roda e o criar-banco-prd.sh, com o retrato que este gera."
  fi
  echo "  versao ........... $(pg_q postgres 'show server_version')"
  echo "  encoding ......... $(pg_q postgres "select pg_encoding_to_char(encoding) from pg_database where datname='$DB_ORIGEM'")"
  echo "  collate .......... $(pg_q postgres "select datcollate from pg_database where datname='$DB_ORIGEM'")"
  echo "  ctype ............ $(pg_q postgres "select datctype from pg_database where datname='$DB_ORIGEM'")"
  echo "  dono ............. $(pg_q postgres "select pg_get_userbyid(datdba) from pg_database where datname='$DB_ORIGEM'")"
  echo "  tabelas .......... $(pg_q "$DB_ORIGEM" "$Q_TABELAS")  em fugates e masterdata"
  echo "  concessoes ....... $(pg_q "$DB_ORIGEM" "$Q_PRIV" | wc -l)  linhas de privilegio"
  echo
  echo "  saida ............ $SAIDA"
  echo
  echo "Os bancos dos outros ambientes NAO sao lidos nem citados no retrato:"
  for b in fugates_dev fugates_qas fugates_qas110 fugates_prd; do
    existe_banco "$b" && echo "  $b existe neste cluster e sera ignorado"
  done
  true
}

# ------------------------------------------------------------------------ modos

case "${1:-}" in

conferir)
  exigir psql
  mostrar_estado
  echo
  echo "Nada foi lido da estrutura e nada foi escrito. Para gerar o retrato:"
  echo "  sudo $0 gerar"
  ;;

gerar)
  exigir psql
  exigir pg_dump
  exigir sha256sum
  mostrar_estado
  echo

  # O retrato de ANTES, para o fim do script provar que a leitura nao mexeu em nada.
  ANTES_TABELAS="$(pg_q "$DB_ORIGEM" "$Q_TABELAS")"
  ANTES_DONO="$(pg_q postgres "select pg_get_userbyid(datdba) from pg_database where datname='$DB_ORIGEM'")"

  mkdir -p "$SAIDA"
  chmod 750 "$SAIDA"

  echo "== o esquema, sem uma linha de dado"
  # --schema-only: nenhum dado sai da origem - e a producao nao deve nascer com dado de
  #   homologacao, que e justamente o tipo de erro que ninguem percebe por semanas.
  # --no-owner e --no-privileges: o dump nao carrega os papeis do QAS130 para dentro do PRD. Dono e
  #   privilegios sao postos do outro lado, com os papeis do PRD.
  sudo -u postgres pg_dump -h "$HOST" -p "$PORTA" -d "$DB_ORIGEM" \
    --schema-only --no-owner --no-privileges > "$SAIDA/estrutura.sql"

  # A prova de que e schema-only. Se um COPY ou INSERT aparecer aqui, o retrato esta errado e vale
  # parar: dado de homologacao dentro de producao nao se desfaz apagando o arquivo depois.
  VAZAMENTO="$(grep -cE '^(INSERT|COPY) ' "$SAIDA/estrutura.sql" || true)"
  if [ "$VAZAMENTO" != "0" ]; then
    echo "FALHOU: o dump tem $VAZAMENTO linha(s) de dado. Isso nao deveria acontecer com --schema-only."
    exit 1
  fi

  echo "== a matriz de privilegios da origem"
  pg_q "$DB_ORIGEM" "$Q_PRIV" | sort -u > "$SAIDA/privilegios.tsv"

  echo "== os fatos do banco de origem"
  {
    echo "ORIGEM_BANCO=$DB_ORIGEM"
    echo "ORIGEM_HOST=$(hostname)"
    echo "ORIGEM_VERSAO=$(pg_q postgres 'show server_version')"
    echo "ENCODING=$(pg_q postgres "select pg_encoding_to_char(encoding) from pg_database where datname='$DB_ORIGEM'")"
    echo "COLLATE=$(pg_q postgres "select datcollate from pg_database where datname='$DB_ORIGEM'")"
    echo "CTYPE=$(pg_q postgres "select datctype from pg_database where datname='$DB_ORIGEM'")"
    echo "TABELAS=$ANTES_TABELAS"
    echo "GERADO_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$SAIDA/retrato.env"

  # O MANIFESTO AMARRA AS TRES PECAS. Sem ele, um estrutura.sql de hoje com um retrato.env de
  # semana passada e um par que o outro lado aceitaria - e o banco nasceria com o collate de um
  # estado do cluster que nao e o do esquema que esta sendo carregado.
  {
    echo "Retrato do $DB_ORIGEM para criar o banco do ambiente PRD."
    echo "Gerado em $(date -u +%Y-%m-%dT%H:%M:%SZ) na maquina $(hostname), cluster porta $PORTA."
    echo "Nada foi alterado na origem: so leitura e pg_dump --schema-only."
    echo
    echo "Confira do outro lado com:  sha256sum -c MANIFESTO.sha256"
  } > "$SAIDA/MANIFESTO.txt"
  ( cd "$SAIDA" && sha256sum estrutura.sql privilegios.tsv retrato.env > MANIFESTO.sha256 )

  # O RETRATO TEM DE SER LEGIVEL POR QUEM CHAMOU, e nao so por root.
  #
  # Este script roda com sudo, entao tudo aqui nasce root:root. Mas o retrato existe para
  # ATRAVESSAR para a outra maquina: o passo seguinte do roteiro e copia-lo para a VM de
  # producao, e quem copia e o usuario comum. Sem isto o scp recusa um arquivo que acabou de ser
  # gerado com sucesso, dizendo "Permission denied" - que se le como problema de chave ou de
  # rede, e e de dono. Depois do manifesto, de proposito: antes dele os arquivos ainda nao
  # existiam, e um chown no mkdir pegaria so o diretorio.
  # A guarda do id -u e necessaria: chown so funciona como root. Sem ela, uma chamada sem sudo
  # abortaria aqui pelo set -e, no fim, com o retrato inteiro ja escrito e correto.
  if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    chown -R "$SUDO_USER" "$SAIDA"
    echo "   dono do retrato: $SUDO_USER  (e quem vai copiar para a producao)"
  fi

  echo
  echo "== a origem continua intocada?"
  DEPOIS_TABELAS="$(pg_q "$DB_ORIGEM" "$Q_TABELAS")"
  DEPOIS_DONO="$(pg_q postgres "select pg_get_userbyid(datdba) from pg_database where datname='$DB_ORIGEM'")"
  if [ "$ANTES_TABELAS" != "$DEPOIS_TABELAS" ] || [ "$ANTES_DONO" != "$DEPOIS_DONO" ]; then
    echo "   ATENCAO: o $DB_ORIGEM mudou durante a leitura."
    echo "   tabelas antes=$ANTES_TABELAS depois=$DEPOIS_TABELAS"
    echo "   dono    antes=$ANTES_DONO depois=$DEPOIS_DONO"
    echo "   O retrato pode estar inconsistente. Nao use; gere de novo."
    exit 1
  fi
  echo "   tabelas $DEPOIS_TABELAS, dono $DEPOIS_DONO - iguais aos de antes"

  echo
  echo "=============================================================="
  echo " RETRATO PRONTO"
  echo "=============================================================="
  ( cd "$SAIDA" && ls -la | sed 's/^/  /' )
  echo
  echo "  CREATE TABLE ..... $(grep -c '^CREATE TABLE' "$SAIDA/estrutura.sql" || true)"
  echo "  CREATE INDEX ..... $(grep -cE '^CREATE (UNIQUE )?INDEX' "$SAIDA/estrutura.sql" || true)"
  echo "  CREATE SCHEMA .... $(grep -c '^CREATE SCHEMA' "$SAIDA/estrutura.sql" || true)"
  echo "  linhas de dado ... 0   (conferido acima)"
  echo "  concessoes ....... $(wc -l < "$SAIDA/privilegios.tsv")"
  echo
  echo "Leve o diretorio inteiro para a VM de producao - as quatro pecas, nao so o .sql:"
  echo "  scp -r $SAIDA michael@192.168.17.237:~/"
  echo
  echo "E la:"
  echo "  sudo ./criar-banco-prd.sh conferir RETRATO=~/$(basename "$SAIDA")"
  ;;

*)
  echo "Uso: sudo $0 {conferir|gerar}"
  echo
  echo "  conferir  diz o que sera lido; nao le a estrutura nem escreve nada"
  echo "  gerar     escreve o retrato em SAIDA (hoje: $SAIDA)"
  echo
  echo "Variaveis: PORTA, DB_ORIGEM, SAIDA, HOST"
  # NAO E FALHA: pedir o uso e uso. Sem isto o texto de ajuda saia seguido de "FALHOU", o que faz
  # quem leu achar que algo quebrou - e, pior, esconde um FALHOU de verdade no meio do ruido.
  CONCLUIDO=1
  exit 2
  ;;
esac

CONCLUIDO=1
