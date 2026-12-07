#!/usr/bin/env bash
# Cria o banco do ambiente PRD na VM de PRODUCAO, a partir do RETRATO do fugates_qas130.
#
# E A QUARTA COPIA desta familia, e a primeira que NAO roda ao lado da origem. Os tres irmaos
# (criar-banco-qas.sh, criar-banco-qas130.sh, criar-banco-qas110.sh) nasceram um do outro no MESMO
# cluster da vm-fugatesbio, e por isso podiam fazer "pg_dump -d fugates_qas130" e ler encoding,
# collate e a lista de tabelas do catalogo vizinho. Aqui a maquina e outra - vmfugatesprodfbc,
# 192.168.17.237, criada em 07/12/2026 - e o fugates_qas130 NAO EXISTE nela.
#
# POR ISSO SAO DOIS PASSOS, E ESTE E O SEGUNDO:
#
#   na vm-fugatesbio:   sudo ./exportar-estrutura-prd.sh gerar     -> gera o retrato
#   scp -r <retrato> michael@192.168.17.237:~/
#   nesta maquina:      sudo ./criar-banco-prd.sh conferir RETRATO=~/<retrato>
#
# A ALTERNATIVA ERA UM pg_dump DAQUI PARA LA, e ela foi recusada: exigiria credencial de
# homologacao na maquina de producao, ou confianca de rede entre as duas, e isso e uma ponte que
# nao se desfaz depois. O retrato atravessa como arquivo, conferido por sha256, e nenhuma das duas
# maquinas abre conexao para a outra. ESTE SCRIPT NAO FALA COM A VM DE HOMOLOGACAO EM NENHUM MODO.
#
# O QUE ISSO MUDA NO CORPO, e e a unica diferenca de fundo contra os tres irmaos: onde eles
# consultavam a origem, este LE O RETRATO. Encoding, collate, ctype e a contagem de tabelas saem do
# retrato.env; a estrutura sai do estrutura.sql; a matriz de privilegios de referencia sai do
# privilegios.tsv. Nada disso e escrito aqui - continua sendo LIDO da origem, so que de um arquivo
# em vez de um catalogo. Se o retrato estiver incompleto ou mexido, o script para.
#
# O RETRATO.ENV NAO E EXECUTADO. Ele e um arquivo que ATRAVESSOU DE OUTRA MAQUINA, e "source" nele
# daria a quem escrevesse naquele arquivo um shell de root nesta. Os campos sao lidos um a um, por
# sed, e nenhum deles vira comando.
#
# OS PRIVILEGIOS NAO VEM DA ESTRUTURA. Eles estao literais na tabela PAPEIS abaixo, igual aos
# irmaos - e por isso o mesmo achatamento acontece: "GRANT <privs> ON ALL TABLES" aplica o
# privilegio GERAL do papel a TODA tabela e APAGA as excecoes por tabela da origem. Nos tres QAS
# isso foi descoberto depois (450 concessoes contra 383, incluindo seis papeis com ESCRITA em
# fugates.usuario, a tabela de login, que na origem nao tem nenhuma) e corrigido por um script
# separado, o alinhar-privilegios-qas110.sh. O cabecalho dele avisa: "QUEM COPIAR ESTE ARQUIVO
# PARA O PROXIMO AMBIENTE TEM DE COPIAR AQUELE PASSO TAMBEM. Sem ele o ambiente novo nasce com
# privilegio que ninguem concedeu e que nenhum teste pega - foi assim nos quatro, e nos tres
# primeiros ninguem olhou."
#
# AQUI ELE NAO E UM ARQUIVO SEPARADO, de proposito. Um passo que se perde quando alguem esquece de
# copiar um arquivo nao e um passo: e uma armadilha. O alinhamento virou o modo "alinhar" DESTE
# script, o "aplicar" o executa sozinho no fim - o banco de producao nunca chega a existir com a
# matriz achatada - e o "validar" REPROVA enquanto a matriz nao for a da origem. Em producao o
# estado intermediario nao e aceitavel: entre o GRANT geral e o REVOKE da diferenca ha papeis com
# leitura na tabela de senha em texto puro (incremento 008-A1).
#
# NENHUMA SENHA E CRIADA, LIDA OU IMPRESSA. Os papeis nascem com LOGIN e SEM senha, o que com
# scram-sha-256 significa que ainda nao autenticam. Quem define cada senha e voce, depois, com
# "\password", que pergunta sem ecoar e sem passar pelo historico. Ver o fim de "aplicar".
#
# ESTE SCRIPT NAO CONFIGURA O SAP NEM O GUARDIAN, por decisao do operador em 07/12/2026: URL do
# SAP, URL do Guardian e credenciais ficam para quando o SAP produtivo for disponibilizado. O
# ambiente PRD existe no codigo sem par SAP (ver AmbientesSap.AguardandoPar), e tudo o que este
# script faz - banco, papeis, privilegios - nao depende dele.
#
# Uso:  sudo ./criar-banco-prd.sh {conferir|ensaio|aplicar|alinhar|validar|reverter} RETRATO=<dir>
set -euo pipefail

# ----------------------------------------------------------------------------------- parametros

PORTA="${PORTA:-}"
SOCKET="${SOCKET:-/var/run/postgresql}"
DB_PRD="${DB_PRD:-fugates_prd}"
DONO_PRD="${DONO_PRD:-fugates_prd_owner}"
HOST_ESPERADO="${HOST_ESPERADO:-vmfugatesprodfbc}"

# O retrato pode vir como RETRATO=... em qualquer posicao, no estilo dos instalar-*.sh (AMB=, MARCA=).
RETRATO="${RETRATO:-}"
MODO=""
SUBMODO=""
for arg in "$@"; do
  case "$arg" in
    RETRATO=*) RETRATO="${arg#RETRATO=}" ;;
    *) if [ -z "$MODO" ]; then MODO="$arg"; elif [ -z "$SUBMODO" ]; then SUBMODO="$arg"; fi ;;
  esac
done

# Os sete papeis de aplicacao do PRD, espelhando um a um os do QAS130.
#
# PAPEIS PROPRIOS, e aqui isso nao e a segunda nem a ultima defesa - e a PRIMEIRA, porque o PRD
# AINDA NAO TEM PAR SAP. Nos QAS o par (origem, client) ja recusava parte do erro; neste ambiente
# nao ha par para recusar nada, e o que separa producao do resto e o par (banco, papel) mais a
# maquina. Reusar um "fugates_qas130_*" aqui faria um processo de homologacao mal configurado abrir
# o banco de PRODUCAO - e no dia em que o par SAP produtivo entrar, gravar nele.
#
# Formato:  papel_prd|papel_qas130_espelhado|privilegios|tabela unica (vazio = todas)
PAPEIS=(
  "fugates_prd_app|fugates_qas130_app|INSERT,SELECT,UPDATE"
  "fugates_prd_read_app|fugates_qas130_read_app|SELECT"
  "fugates_prd_acm_app|fugates_qas130_acm_app|INSERT,SELECT,UPDATE"
  "fugates_prd_mm_app|fugates_qas130_mm_app|INSERT,SELECT"
  "fugates_prd_sap_inbound_app|fugates_qas130_sap_inbound_app|INSERT,SELECT"
  "fugates_prd_sd_app|fugates_qas130_sd_app|INSERT,SELECT,UPDATE"
  "fugates_prd_usuario_app|fugates_qas130_usuario_app|SELECT,INSERT,UPDATE|usuario"
)

# OS GRANTS POR COLUNA. ELES NAO CABEM NO CAMPO DE PRIVILEGIOS DA TABELA ACIMA, que e uma lista
# PLANA aplicada a TODAS as tabelas do esquema - e foi assim que os tres QAS nasceram sem eles.
#
# A MIGRATION_007M1 da ao papel MM apenas SELECT,INSERT na tabela e UPDATE em CINCO COLUNAS; a
# 007M2 faz o mesmo na tabela de comandos. E privilegio minimo de proposito: o motor MM pode
# INSERIR a reserva e FECHAR o resultado, e nao pode tocar em chave natural, payload ou hash.
#
# O QUE A AUSENCIA CUSTOU, e vale repetir aqui porque em producao custaria mais: em 30/11/2026, nos
# tres QAS ao mesmo tempo, o motor MM reservava a linha (INSERT, permitido), tentava o POST, e
# gravar o desfecho era recusado com 42501 - dentro de um catch. A linha ficava para sempre em
# INDETERMINADO com a mensagem da RESERVA ("Reservado antes do POST"), que diz O OPOSTO do que
# aconteceu: parecia que nunca tinha enviado. Vinte pedidos, tres ambientes, semanas, sem um unico
# erro visivel. O grant ausente nao causava a falha de envio - ele APAGAVA A PROVA dela.
#
# E nada disso aparece em information_schema.table_privileges, que e onde se olha: grant de coluna
# so aparece em column_privileges. Por isso ele tem de estar AQUI, explicito, e por isso o validar
# confere coluna por coluna.
#
# Formato:  papel|tabela|colunas do UPDATE
GRANTS_COLUNA=(
  "fugates_prd_mm_app|protocolo_mm_pedido_compra|estado,http_status,protocolo_id,mensagem_segura,atualizado_em,conciliado_em"
  "fugates_prd_mm_app|protocolo_mm_reenvio_comando|estado,claim_token,envio_iniciado_em,resultado_json,atualizado_em"
  # O sap_inbound existe, e provisionado, e HOJE NADA SE CONECTA COM ELE: a ingestao de contratos
  # roda com o papel acm. Mas o desenho tem papel proprio para ela, e no dia em que for ligado o
  # update de ultima_versao - que roda em TODA registracao, inclusive a primeira, e dentro de uma
  # transacao com rollback - falharia com 42501 sem mensagem util.
  "fugates_prd_sap_inbound_app|contrato_sap_toledo_identidade|ultima_versao"
)

# -------------------------------------------------------------------------- o que para o script

CONCLUIDO=0
LINHA_DO_ERRO="?"
trap 'LINHA_DO_ERRO=$LINENO' ERR
trap 'if [ "$CONCLUIDO" != 1 ]; then echo; echo "FALHOU na linha $LINHA_DO_ERRO. Confira o estado com: sudo $0 conferir RETRATO=$RETRATO"; fi' EXIT
trap 'echo; echo "INTERROMPIDO."; exit 130' INT TERM

# Parada EXPLICADA: o script decidiu parar e a razao esta dita. Diferente de FALHOU, que e defeito
# meu - foi para nao confundir os dois que este par existe.
parar() {
  CONCLUIDO=1
  [ -z "${1:-}" ] || { echo; echo "$1"; }
  exit "${2:-2}"
}

[ "$(id -u)" = 0 ] || parar "Rode com sudo." 1

# A MAQUINA. Esta e a guarda que impede o erro mais caro possivel neste arquivo: rodar o
# criar-banco-prd.sh na VM de HOMOLOGACAO, onde ele criaria um "fugates_prd" ao lado dos quatro
# ambientes e um processo de producao mal configurado o encontraria. O nome vem da tabela do codigo
# (MaquinasAprovadas.Prd.Host), e a comparacao ignora caixa pelo mesmo motivo que a de la: hostname
# em maiusculas nao e motivo de recusa.
HOST_AQUI="$(hostname)"
if [ "$(printf '%s' "$HOST_AQUI" | tr 'A-Z' 'a-z')" != "$(printf '%s' "$HOST_ESPERADO" | tr 'A-Z' 'a-z')" ]; then
  parar "Esta maquina e \"$HOST_AQUI\", e este script e da maquina de PRODUCAO (\"$HOST_ESPERADO\").

  Se voce esta na vm-fugatesbio, o script daqui e o exportar-estrutura-prd.sh, que GERA o retrato.
  Criar o fugates_prd no cluster de homologacao poria o banco de producao ao lado dos quatro
  ambientes, e e justamente o que esta guarda existe para impedir.

  Se a maquina de producao foi RENOMEADA, diga o nome novo de proposito - e acerte tambem a
  MaquinasAprovadas.Prd no codigo, senao o servico recusa a partida com MM_VM_HOST_REJECTED:
    sudo HOST_ESPERADO=$HOST_AQUI $0 ${MODO:-conferir} RETRATO=$RETRATO"
fi

command -v psql >/dev/null 2>&1 || parar "FALTA o comando psql nesta maquina.

  O PostgreSQL ainda nao esta instalado, e ele e o primeiro passo do roteiro:
    sudo apt-get update
    sudo apt-get install -y postgresql-18
    sudo -u postgres psql -c 'show server_version'

  Depois volte para ca com:  sudo $0 conferir RETRATO=<dir>"

# A PORTA DO CLUSTER NAO E ADIVINHADA. Os quatro ambientes de homologacao moram num cluster na
# 5433, e repetir "5433" aqui faria o script falhar com "could not connect" numa maquina nova onde
# o apt instalou o cluster na 5432 - erro que parece de rede e e de parametro. Entao ele PROCURA, e
# se houver duvida obriga voce a dizer qual.
achar_porta() {
  local candidatas=() p
  for p in 5433 5432; do
    sudo -u postgres psql -X -At -w -q -h "$SOCKET" -p "$p" -d postgres \
      -c 'select 1' >/dev/null 2>&1 && candidatas+=("$p")
  done
  case "${#candidatas[@]}" in
    1) PORTA="${candidatas[0]}" ;;
    0) parar "Nenhum cluster responde no socket $SOCKET, nem na 5433 nem na 5432.

  O PostgreSQL esta instalado, mas o cluster pode nao estar no ar:
    sudo systemctl status postgresql
    sudo -u postgres pg_lsclusters

  Se ele atende em outra porta, diga qual:  sudo PORTA=<n> $0 ${MODO:-conferir}" ;;
    *) parar "Ha cluster respondendo em DUAS portas (${candidatas[*]}), e eu nao escolho sozinho em
  qual criar o banco de producao. Diga de proposito:
    sudo PORTA=${candidatas[0]} $0 ${MODO:-conferir} RETRATO=$RETRATO" ;;
  esac
}
[ -n "$PORTA" ] || achar_porta

TMP="$(mktemp -d)"; chmod 700 "$TMP"
trap 'rm -rf "$TMP"; if [ "$CONCLUIDO" != 1 ]; then echo; echo "FALHOU na linha $LINHA_DO_ERRO. Confira o estado com: sudo $0 conferir RETRATO=$RETRATO"; fi' EXIT

pg()   { sudo -u postgres psql -X -w -v ON_ERROR_STOP=1 -h "$SOCKET" -p "$PORTA" -d "$1" "${@:2}"; }
pg_q() { sudo -u postgres psql -X -At -w -F'|' -v ON_ERROR_STOP=1 -h "$SOCKET" -p "$PORTA" -d "$1" -c "$2"; }

existe_banco() { pg_q postgres "select 1 from pg_database where datname='$1'" | grep -q 1; }
existe_papel() { pg_q postgres "select 1 from pg_roles where rolname='$1'" | grep -q 1; }

# A matriz de privilegios, na MESMA forma que o exportar-estrutura-prd.sh escreve o
# privilegios.tsv: o prefixo do ambiente sai do nome do papel ("fugates_prd_sd_app" -> "sd_app"),
# para as duas matrizes poderem ser comparadas linha a linha. Se as duas formas divergirem, o comm
# acusa diferenca em TUDO e a mensagem nao diria porque.
Q_PRIV="select table_schema || '.' || table_name || '|' || regexp_replace(grantee, '^fugates_[a-z0-9]+_', '') || '|' || privilege_type
   from information_schema.role_table_grants
   where table_schema in ('fugates','masterdata') and grantee like 'fugates%'
   order by 1;"

Q_TABELAS="select schemaname||'.'||tablename from pg_tables
   where schemaname in ('fugates','masterdata') order by 1;"

# ------------------------------------------------------------------------------------- o retrato

# Campo do retrato.env, lido por sed. O arquivo ATRAVESSOU DE OUTRA MAQUINA e nao e executado:
# "source" nele daria a quem escrevesse naquele arquivo um shell de root nesta.
campo() { sed -n "s/^$1=//p" "$RETRATO/retrato.env" | head -1; }

exigir_retrato() {
  [ -n "$RETRATO" ] || parar "Falta dizer onde esta o retrato gerado na vm-fugatesbio:
    sudo $0 ${MODO:-conferir} RETRATO=~/retrato-prd-<marca>"
  [ -d "$RETRATO" ] || parar "O diretorio do retrato nao existe: $RETRATO"

  local f
  for f in estrutura.sql retrato.env privilegios.tsv MANIFESTO.sha256; do
    [ -f "$RETRATO/$f" ] || parar "O retrato esta incompleto: falta $f em $RETRATO.
  Leve o diretorio INTEIRO da vm-fugatesbio, nao so o .sql."
  done

  # O MANIFESTO RECUSA O PAR DESCASADO, que e o erro silencioso desta travessia: um estrutura.sql
  # de hoje com um retrato.env de ontem criaria o banco com o encoding de um e as tabelas do outro,
  # e nada reclamaria. O sha256 cobre as TRES pecas juntas.
  ( cd "$RETRATO" && sha256sum -c --quiet MANIFESTO.sha256 ) >/dev/null 2>&1 \
    || parar "O retrato NAO confere com o MANIFESTO.sha256 em $RETRATO.

  Ou um dos arquivos foi alterado, ou eles vieram de geracoes diferentes. Nao da para saber qual, e
  por isso nada e aproveitado: gere o retrato de novo na vm-fugatesbio e traga o diretorio inteiro.
    (cd $RETRATO && sha256sum -c MANIFESTO.sha256)   # diz qual peca nao bate"

  ENC="$(campo ENCODING)"
  COL="$(campo COLLATE)"
  CTY="$(campo CTYPE)"
  TAB_ORIGEM="$(campo TABELAS)"
  DB_ORIGEM="$(campo ORIGEM_BANCO)"
  local v
  for v in ENC COL CTY TAB_ORIGEM DB_ORIGEM; do
    [ -n "${!v}" ] || parar "O retrato.env nao tem o campo de $v. Gere o retrato de novo."
  done

  # NENHUMA LINHA DE DADO ATRAVESSOU. O exportador ja confere isto do lado dele; conferir dos dois
  # lados custa um grep e cobre o arquivo ter sido editado no caminho.
  local dados
  dados="$(grep -cE '^(INSERT|COPY) ' "$RETRATO/estrutura.sql" || true)"
  [ "$dados" = "0" ] || parar "O estrutura.sql tem $dados linha(s) de DADO (INSERT/COPY).
  O retrato e --schema-only: dado de homologacao nao entra no banco de producao."
}

# A estrutura com o SET ROLE na frente: os objetos nascem pertencendo ao dono do PRD, e nao ao
# postgres.
preparar_estrutura() {
  printf 'SET ROLE %s;\n' "$DONO_PRD" | cat - "$RETRATO/estrutura.sql" > "$TMP/estrutura-prd.sql"
}

# ------------------------------------------------------------------------------------- conferir

mostrar_estado() {
  echo "=============================================================="
  echo " MAQUINA DE PRODUCAO - $HOST_AQUI"
  echo "=============================================================="
  echo "  cluster .......... porta $PORTA, socket $SOCKET"
  echo "  versao ........... $(pg_q postgres 'show server_version')"
  echo
  echo "  retrato .......... $RETRATO"
  echo "    origem ......... $DB_ORIGEM (na vm-fugatesbio), versao $(campo ORIGEM_VERSAO)"
  echo "    gerado em ...... $(campo GERADO_UTC)"
  echo "    encoding ....... $ENC / $COL"
  echo "    tabelas ........ $TAB_ORIGEM"
  echo "    concessoes ..... $(wc -l < "$RETRATO/privilegios.tsv")  linhas de referencia"
  echo "    manifesto ...... confere"
  echo
  if existe_banco "$DB_PRD"; then
    echo "  banco ............ $DB_PRD JA EXISTE, com $(pg_q "$DB_PRD" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')") tabela(s)"
  else
    echo "  banco ............ $DB_PRD ainda nao existe"
  fi
  echo
  echo "  papeis do PRD:"
  if existe_papel "$DONO_PRD"; then echo "    $DONO_PRD ... existe"; else echo "    $DONO_PRD ... ausente"; fi
  local linha papel senha
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    if existe_papel "$papel"; then
      # DE pg_authid, E NAO DE pg_roles. A view devolve a constante '********' no rolpassword de
      # TODO papel, entao "is not null" nela e SEMPRE verdadeiro - era um verificador que nunca
      # reprova, e em 06/11/2026 chegou a dizer "0 pendencia(s)" sobre um banco cujos papeis nao
      # autenticavam. O valor nunca e selecionado: so se ele EXISTE.
      senha="$(pg_q postgres "select case when rolpassword is null then 'SEM SENHA (nao autentica ainda)' else 'com senha definida' end from pg_authid where rolname='$papel'")"
      echo "    $papel ... existe, $senha"
    else
      echo "    $papel ... ausente"
    fi
  done
  echo
  # ESTA MAQUINA E SO DE PRODUCAO, e esta conferencia e nova nesta copia. Nos irmaos os quatro
  # ambientes dividiam cluster e a pergunta era "os papeis do vizinho alcancam o meu banco?". Aqui
  # cabe a pergunta mais forte: vizinho NENHUM deveria existir nesta maquina.
  local intrusos
  intrusos="$(pg_q postgres "select datname from pg_database where datname like 'fugates%' and datname <> '$DB_PRD' order by 1" | tr '\n' ' ')"
  if [ -n "${intrusos// /}" ]; then
    echo "  ATENCAO: ha banco de OUTRO ambiente neste cluster de producao: $intrusos"
  else
    echo "  Nenhum banco de homologacao neste cluster, como deve ser."
  fi
}

# ------------------------------------------------------------------------------------- alinhar

# A matriz local e a de referencia, nas duas formas comparaveis. O DONO fica FORA dos dois lados:
# privilegio de dono e intrinseco - ele pode se reconceder o que quiser a qualquer momento -, e
# revogar dele seria enfeite que some no proximo DDL.
preparar_matrizes() {
  sort -u "$RETRATO/privilegios.tsv" | { grep -v '|owner|' || true; } > "$TMP/ref.txt"
  pg_q "$DB_PRD" "$Q_PRIV" | sort -u | { grep -v '|owner|' || true; } > "$TMP/alvo.txt"
  comm -13 "$TMP/ref.txt" "$TMP/alvo.txt" > "$TMP/sobrou.txt" || true
  comm -23 "$TMP/ref.txt" "$TMP/alvo.txt" > "$TMP/falta.txt" || true
  : > "$TMP/revokes.sql"
  local tabela papel priv
  while IFS='|' read -r tabela papel priv; do
    [ -n "${tabela:-}" ] || continue
    printf 'revoke %s on table %s from fugates_prd_%s;\n' "$priv" "$tabela" "$papel" >> "$TMP/revokes.sql"
  done < "$TMP/sobrou.txt"
}

relatorio_matriz() {
  echo "  referencia ($DB_ORIGEM, do retrato) .. $(wc -l < "$TMP/ref.txt") concessoes"
  echo "  alvo ($DB_PRD, neste cluster) ........ $(wc -l < "$TMP/alvo.txt") concessoes"
  echo
  echo "  SOBROU no $DB_PRD (seria revogado): $(wc -l < "$TMP/sobrou.txt")"
  [ -s "$TMP/sobrou.txt" ] && awk -F'|' '{print $1}' "$TMP/sobrou.txt" | sort | uniq -c | sed 's/^/     /'
  echo
  # NADA E CONCEDIDO AQUI. Se a origem tem algo que falta no PRD, isso aparece e NAO e aplicado:
  # conceder privilegio e outro ato, e em producao ele e do operador, nao deste script.
  echo "  FALTA no $DB_PRD (NAO e concedido por este script): $(wc -l < "$TMP/falta.txt")"
  [ -s "$TMP/falta.txt" ] && sed 's/^/     /' "$TMP/falta.txt"
  true
}

alinhar() {
  preparar_matrizes
  relatorio_matriz
  if [ ! -s "$TMP/revokes.sql" ]; then
    echo
    echo "  Nada a revogar: a matriz do $DB_PRD ja e a da origem."
    return 0
  fi
  echo
  echo "  == revogando $(wc -l < "$TMP/revokes.sql") concessao(oes), numa transacao so"
  sudo -u postgres psql -X -q -w -v ON_ERROR_STOP=1 --single-transaction \
    -h "$SOCKET" -p "$PORTA" -d "$DB_PRD" -f - < "$TMP/revokes.sql"
  pg_q "$DB_PRD" "$Q_PRIV" | sort -u | { grep -v '|owner|' || true; } > "$TMP/alvo2.txt"
  comm -13 "$TMP/ref.txt" "$TMP/alvo2.txt" > "$TMP/sobrou2.txt" || true
  if [ -s "$TMP/sobrou2.txt" ]; then
    echo "  AINDA sobra:"; sed 's/^/     /' "$TMP/sobrou2.txt"
    return 1
  fi
  echo "  nada sobra: a matriz do $DB_PRD virou a do $DB_ORIGEM (fora o dono)."
}

# ---------------------------------------------------------------------------------------- modos

case "$MODO" in

conferir)
  exigir_retrato
  mostrar_estado
  echo
  if existe_banco "$DB_PRD"; then
    echo "Para conferir o que foi criado:  sudo $0 validar RETRATO=$RETRATO"
  else
    echo "Nada foi alterado. Para ver o que seria feito, sem tocar em nada:"
    echo "  sudo $0 ensaio RETRATO=$RETRATO"
  fi
  ;;

ensaio)
  exigir_retrato
  echo "Nada sera alterado. Isto so mostra o que o aplicar faria."
  echo
  preparar_estrutura
  echo "== a estrutura que veio no retrato"
  echo "  linhas ............ $(wc -l < "$RETRATO/estrutura.sql")"
  echo "  CREATE TABLE ...... $(grep -c '^CREATE TABLE' "$RETRATO/estrutura.sql" || true)"
  echo "  CREATE INDEX ...... $(grep -cE '^CREATE (UNIQUE )?INDEX' "$RETRATO/estrutura.sql" || true)"
  echo "  CREATE SCHEMA ..... $(grep -c '^CREATE SCHEMA' "$RETRATO/estrutura.sql" || true)"
  echo "  linhas de dado .... $(grep -cE '^(INSERT|COPY) ' "$RETRATO/estrutura.sql" || true)   (tem de ser 0)"
  echo
  echo "== o banco que seria criado"
  echo "  $DB_PRD, dono $DONO_PRD, encoding $ENC, collate $COL, ctype $CTY"
  echo "  CONNECT revogado do PUBLIC; so os papeis abaixo recebem."
  echo
  echo "== os papeis que seriam criados, TODOS SEM SENHA"
  echo "  $DONO_PRD  (dono do banco e dos esquemas)"
  for linha in "${PAPEIS[@]}"; do
    IFS='|' read -r papel espelho privs escopo <<< "$linha"
    printf '  %-32s espelha %-30s %s%s\n' "$papel" "$espelho" "$privs" "${escopo:+  (so fugates.$escopo)}"
  done
  echo
  echo "== e os grants de COLUNA, que a lista plana acima nao expressa"
  for cg in "${GRANTS_COLUNA[@]}"; do
    IFS='|' read -r cg_papel cg_tabela cg_colunas <<< "$cg"
    printf '  %-32s UPDATE(%s)\n' "$cg_papel" "$cg_colunas"
    printf '  %-32s   em fugates.%s\n' "" "$cg_tabela"
  done
  echo
  echo "== e por fim o alinhamento da matriz, que o aplicar executa sozinho"
  echo "  O GRANT geral acima ACHATA as excecoes por tabela da origem. O aplicar revoga a diferenca"
  echo "  no mesmo ato, para o banco de producao nunca existir com a matriz achatada."
  ;;

aplicar)
  exigir_retrato
  if existe_banco "$DB_PRD"; then
    n="$(pg_q "$DB_PRD" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')")"
    echo "$DB_PRD ja existe, com $n tabela(s)."
    echo
    if [ "$n" = "0" ]; then
      echo "Vazio: provavelmente um aplicar que parou no meio. Como nao ha dado a perder,"
      echo "o caminho limpo e recomecar - o reverter derruba o banco e os papeis do PRD:"
      echo
      echo "  sudo $0 reverter"
      echo "  sudo $0 aplicar RETRATO=$RETRATO"
    else
      echo "TEM TABELAS, e este e o banco de PRODUCAO. Nao vou por nada por cima."
      echo "Confira o que ha ali antes de decidir:  sudo $0 validar RETRATO=$RETRATO"
    fi
    parar "" 1
  fi

  preparar_estrutura

  echo "== criando os papeis, SEM senha"
  existe_papel "$DONO_PRD" || pg postgres -q -c "CREATE ROLE $DONO_PRD LOGIN"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    existe_papel "$papel" || pg postgres -q -c "CREATE ROLE $papel LOGIN"
  done

  echo "== criando $DB_PRD  (encoding $ENC, collate $COL - os da origem, lidos do retrato)"
  pg postgres -q -c "CREATE DATABASE $DB_PRD OWNER $DONO_PRD TEMPLATE template0
                     ENCODING '$ENC' LC_COLLATE '$COL' LC_CTYPE '$CTY'"

  # ISOLAMENTO. Papel e do CLUSTER, nao do banco. Nesta maquina nao ha vizinho hoje, e e por isso
  # mesmo que o REVOKE vai agora: no dia em que alguem criar um papel qualquer neste cluster, ele
  # NAO deve abrir o banco de producao de graca.
  echo "== revogando CONNECT do PUBLIC em $DB_PRD"
  pg postgres -q -c "REVOKE CONNECT ON DATABASE $DB_PRD FROM PUBLIC"
  pg postgres -q -c "GRANT CONNECT ON DATABASE $DB_PRD TO $DONO_PRD"
  for linha in "${PAPEIS[@]}"; do
    pg postgres -q -c "GRANT CONNECT ON DATABASE $DB_PRD TO ${linha%%|*}"
  done

  # POR STDIN, e nao por -f <arquivo>: o diretorio temporario e do root, em modo 700, e o psql roda
  # como postgres - ele nao leria o arquivo ("Permission denied", em 06/11/2026). Com o
  # redirecionamento o arquivo e aberto pelo ROOT, antes de o sudo baixar privilegio, e o postgres
  # recebe o descritor ja aberto. Afrouxar o diretorio resolveria tambem, e deixaria a estrutura do
  # banco legivel por qualquer um na maquina - o que nao e preciso.
  echo "== carregando a estrutura"
  pg "$DB_PRD" -q -f - < "$TMP/estrutura-prd.sql" >/dev/null

  echo "== concedendo privilegios, espelhando o $DB_ORIGEM"
  for linha in "${PAPEIS[@]}"; do
    IFS='|' read -r papel espelho privs escopo <<< "$linha"
    # O ESCOPO (quarta coluna) ESTREITA O PAPEL A UMA TABELA. Vazio, os privilegios valem para
    # TODAS as tabelas dos dois esquemas - que e o certo para os papeis de fluxo e seria demais
    # para o papel de usuarios, que so le e grava fugates.usuario. O recorte e o da MIGRATION_010M1.
    if [ -n "$escopo" ]; then
      pg "$DB_PRD" -q -c "GRANT USAGE ON SCHEMA fugates TO $papel"
      pg "$DB_PRD" -q -c "GRANT $privs ON fugates.$escopo TO $papel"
    else
      pg "$DB_PRD" -q -c "GRANT USAGE ON SCHEMA fugates, masterdata TO $papel"
      pg "$DB_PRD" -q -c "GRANT $privs ON ALL TABLES IN SCHEMA fugates, masterdata TO $papel"
    fi

    # Os grants de COLUNA deste papel, que a lista plana nao expressa. Ver GRANTS_COLUNA.
    for cg in "${GRANTS_COLUNA[@]}"; do
      IFS='|' read -r cg_papel cg_tabela cg_colunas <<< "$cg"
      [ "$cg_papel" = "$papel" ] || continue
      pg "$DB_PRD" -q -c "GRANT UPDATE($cg_colunas) ON fugates.$cg_tabela TO $papel"
    done

    # Sequencia acompanha quem insere: sem USAGE, um INSERT com coluna serial falha.
    case "$privs" in *INSERT*)
      if [ -n "$escopo" ]; then
        # SO AS SEQUENCIAS DA TABELA DO ESCOPO, procuradas no catalogo como a 010M1 faz: o nome da
        # sequencia de uma coluna serial e derivado pelo PostgreSQL, e escreve-lo aqui seria
        # adivinhar - e um nome errado nao da erro, da um INSERT que falha so no primeiro uso.
        for seq in $(pg_q "$DB_PRD" "select quote_ident(n.nspname)||'.'||quote_ident(c.relname) from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='S' and n.nspname='fugates' and c.relname like '$escopo%'"); do
          pg "$DB_PRD" -q -c "GRANT USAGE, SELECT ON SEQUENCE $seq TO $papel"
        done
      else
        pg "$DB_PRD" -q -c "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA fugates, masterdata TO $papel"
      fi ;;
    esac
  done

  # NO MESMO ATO, e nao depois. Ver o cabecalho: nos tres QAS este passo era um arquivo separado que
  # podia nao ser copiado, e nos tres o ambiente nasceu com privilegio que ninguem concedeu -
  # inclusive leitura na tabela de senha em texto puro. Em producao esse estado intermediario nao e
  # aceitavel nem por um minuto.
  echo "== alinhando a matriz de privilegios a da origem"
  alinhar

  echo
  echo "=============================================================="
  echo " Banco de PRODUCAO criado. FALTA A SENHA DE CADA PAPEL."
  echo "=============================================================="
  echo
  echo "Os papeis nasceram com LOGIN e SEM senha: com scram-sha-256 eles ainda NAO autenticam."
  echo "Defina uma a uma, pelo proprio psql, que pergunta sem ecoar e nao deixa no historico:"
  echo
  echo "  sudo -u postgres psql -p $PORTA"
  for linha in "${PAPEIS[@]}"; do echo "    \\password ${linha%%|*}"; done
  echo "    \\q"
  echo
  echo "Depois:  sudo $0 validar RETRATO=$RETRATO"
  echo
  echo "O QUE ESTE SCRIPT NAO FEZ, e e o que falta no ambiente PRD: URL do SAP, URL do Guardian e"
  echo "credenciais. O par SAP produtivo ainda nao existe no codigo (AmbientesSap.AguardandoPar),"
  echo "de proposito - um par provisorio seria um par APROVADO, e gravaria no endereco errado com"
  echo "toda a confianca."
  ;;

alinhar)
  exigir_retrato
  existe_banco "$DB_PRD" || parar "$DB_PRD nao existe neste cluster." 1
  echo "== matriz de privilegios: $DB_PRD contra o retrato do $DB_ORIGEM"
  case "${SUBMODO:-aplicar}" in
    conferir) preparar_matrizes; relatorio_matriz ;;
    ensaio)   preparar_matrizes; relatorio_matriz
              echo; echo "  == os REVOKE que seriam executados:"
              sed 's/^/     /' "$TMP/revokes.sql" ;;
    aplicar)  alinhar ;;
    *)        parar "Uso: sudo $0 alinhar {conferir|ensaio|aplicar} RETRATO=$RETRATO" ;;
  esac
  ;;

validar)
  exigir_retrato
  existe_banco "$DB_PRD" || parar "$DB_PRD nao existe neste cluster." 1
  falhas=0

  echo "== as tabelas sao as do retrato?"
  # A ORIGEM NAO ESTA AQUI PARA SER CONSULTADA, e por isso a conferencia e contra o RETRATO. Nos
  # irmaos esta secao fazia "diff" entre dois catalogos vivos; aqui a contagem vem do retrato.env.
  pg_q "$DB_PRD" "$Q_TABELAS" > "$TMP/destino.txt"
  n_aqui="$(wc -l < "$TMP/destino.txt")"
  if [ "$n_aqui" = "$TAB_ORIGEM" ]; then
    echo "   SIM: $n_aqui tabela(s), o mesmo que o $DB_ORIGEM tinha quando o retrato foi gerado."
  else
    echo "   NAO: $n_aqui aqui contra $TAB_ORIGEM no retrato."; falhas=$((falhas+1))
  fi

  echo "== o $DB_PRD esta vazio de dados?"
  # Em producao isto nao e so conferencia de instalacao: dado de homologacao dentro do banco
  # produtivo seria pesagem de mentira em relatorio de verdade.
  vazio=1
  while read -r t; do
    [ -n "$t" ] || continue
    linhas="$(pg_q "$DB_PRD" "select count(*) from $t")"
    [ "$linhas" = "0" ] || { echo "   $t tem $linhas linha(s)"; vazio=0; }
  done < "$TMP/destino.txt"
  if [ "$vazio" = 1 ]; then
    echo "   SIM: nenhuma linha. A estrutura veio sem dado, como deve."
  else
    falhas=$((falhas+1))
  fi

  echo "== o PUBLIC foi revogado?"
  if pg_q postgres "select has_database_privilege('public','$DB_PRD','CONNECT')" | grep -qi '^f'; then
    echo "   SIM: so quem recebeu CONNECT explicitamente abre $DB_PRD."
  else
    echo "   NAO: PUBLIC ainda alcanca $DB_PRD."; falhas=$((falhas+1))
  fi

  # NESTA MAQUINA A PERGUNTA E MAIS FORTE QUE NOS IRMAOS. La os quatro ambientes dividiam cluster e
  # a conferencia listava os papeis alheios um a um, nos dois sentidos. Aqui vizinho NENHUM deveria
  # existir: um papel "fugates_qas130_*" neste cluster significa que alguem replicou homologacao na
  # maquina de producao, e ai o par (banco, papel) - que e a unica defesa enquanto nao ha par SAP -
  # deixa de separar nada.
  echo "== ha papel ou banco de outro ambiente neste cluster de producao?"
  alheios="$(pg_q postgres "select rolname from pg_roles where rolname like 'fugates%' and rolname not like 'fugates_prd%' order by 1" | tr '\n' ' ')"
  bancos="$(pg_q postgres "select datname from pg_database where datname like 'fugates%' and datname <> '$DB_PRD' order by 1" | tr '\n' ' ')"
  if [ -z "${alheios// /}" ] && [ -z "${bancos// /}" ]; then
    echo "   Nenhum. Esta maquina e so de producao."
  else
    [ -n "${alheios// /}" ] && { echo "   PAPEIS de outro ambiente: $alheios"; falhas=$((falhas+1)); }
    [ -n "${bancos// /}" ] && { echo "   BANCOS de outro ambiente: $bancos"; falhas=$((falhas+1)); }
  fi

  # A MATRIZ, e nao so a existencia dos grants. E aqui que o achatamento do "ON ALL TABLES"
  # apareceria: nos tres QAS ele deu 450 concessoes contra 383 da origem, com seis papeis
  # escrevendo na tabela de login. O aplicar ja alinha, e esta conferencia REPROVA se nao alinhou.
  echo "== a matriz de privilegios e a da origem?"
  preparar_matrizes
  if [ -s "$TMP/sobrou.txt" ]; then
    echo "   NAO: $(wc -l < "$TMP/sobrou.txt") concessao(oes) a MAIS que a origem."
    awk -F'|' '{print $1}' "$TMP/sobrou.txt" | sort | uniq -c | sed 's/^/     /'
    echo "     corrija com:  sudo $0 alinhar aplicar RETRATO=$RETRATO"
    falhas=$((falhas+1))
  else
    echo "   SIM: $(wc -l < "$TMP/alvo.txt") concessoes, iguais as da origem (fora o dono)."
  fi
  if [ -s "$TMP/falta.txt" ]; then
    # FALTA nao e reprovacao: conceder privilegio e outro ato, e em producao ele e do operador.
    echo "   (a origem tem $(wc -l < "$TMP/falta.txt") concessao(oes) que faltam aqui; nenhum script as concede)"
  fi

  echo "== os grants de COLUNA existem?"
  # Eles NAO aparecem em table_privileges, que e onde se olha - so em column_privileges. Foi essa
  # invisibilidade que deixou o defeito dormir semanas nos tres QAS.
  for cg in "${GRANTS_COLUNA[@]}"; do
    IFS='|' read -r cg_papel cg_tabela cg_colunas <<< "$cg"
    esperadas="$(printf '%s' "$cg_colunas" | tr ',' '\n' | sort -u | wc -l)"
    achadas="$(pg_q "$DB_PRD" "select count(distinct column_name) from information_schema.column_privileges where table_schema='fugates' and table_name='$cg_tabela' and grantee='$cg_papel' and privilege_type='UPDATE'")"
    if [ "$achadas" = "$esperadas" ]; then
      echo "   $cg_papel / $cg_tabela ... $achadas coluna(s)"
    else
      echo "   $cg_papel / $cg_tabela ... $achadas de $esperadas coluna(s) - FALTAM"; falhas=$((falhas+1))
    fi
  done

  echo "== cada papel do PRD tem senha?"
  # De pg_authid, e nao de pg_roles - ver a nota no mostrar_estado.
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    if pg_q postgres "select rolpassword is not null from pg_authid where rolname='$papel'" | grep -qi '^t'; then
      echo "   $papel ... sim"
    else
      echo "   $papel ... AINDA SEM SENHA (nao autentica)"; falhas=$((falhas+1))
    fi
  done
  # O DONO fica DE PROPOSITO sem senha, e isto e dito em voz alta para a omissao nao parecer
  # descuido. O DDL do PRD vai pelo mesmo caminho dos outros - "sudo -u postgres" com "set role" -,
  # exatamente como os migrar-*.sh fazem. Sem senha ele nao autentica de lugar nenhum, que e o
  # estado mais estreito possivel para um papel que so precisa ser DONO, e nunca cliente.
  if pg_q postgres "select rolpassword is not null from pg_authid where rolname='$DONO_PRD'" | grep -qi '^t'; then
    echo "   $DONO_PRD ... tem senha. Nao e preciso: o DDL vai por sudo -u postgres com set role."
  else
    echo "   $DONO_PRD ... sem senha, DE PROPOSITO (so dono, nunca cliente)."
  fi

  echo
  if [ "$falhas" = 0 ]; then
    echo "VALIDADO: 0 pendencia(s) no banco."
    echo
    echo "O que ainda NAO existe no ambiente PRD, e e o proximo passo quando o SAP liberar:"
    echo "  par SAP produtivo (origem + client), URL do Guardian, credenciais e os centros do ACM."
  else
    parar "$falhas pendencia(s) acima." 1
  fi
  ;;

reverter)
  echo "Isto DERRUBA $DB_PRD e os sete papeis do PRD nesta maquina."
  echo "Nenhuma outra maquina e tocada."
  if existe_banco "$DB_PRD"; then
    echo "O banco existe, com $(pg_q "$DB_PRD" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')") tabela(s)."
  else
    echo "O banco nao existe; so os papeis seriam derrubados."
  fi
  printf 'Para confirmar, escreva exatamente: REVERTER %s\n> ' "$DB_PRD"
  read -r resposta
  [ "$resposta" = "REVERTER $DB_PRD" ] || parar "Nada foi alterado." 1
  existe_banco "$DB_PRD" && pg postgres -q -c "DROP DATABASE $DB_PRD"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    existe_papel "$papel" && pg postgres -q -c "DROP ROLE $papel"
  done
  existe_papel "$DONO_PRD" && pg postgres -q -c "DROP ROLE $DONO_PRD"
  echo "Revertido."
  ;;

*)
  CONCLUIDO=1
  echo "Uso: sudo $0 {conferir|ensaio|aplicar|alinhar|validar|reverter} RETRATO=<dir>"
  echo
  echo "  conferir  o que ha nesta maquina e o que veio no retrato. Nao altera nada."
  echo "  ensaio    o que o aplicar faria, peca por peca. Nao altera nada."
  echo "  aplicar   cria o banco, os sete papeis sem senha, os privilegios, e ALINHA a matriz."
  echo "  alinhar   {conferir|ensaio|aplicar} so a matriz de privilegios, contra o retrato."
  echo "  validar   confere o que foi criado: tabelas, vazio, PUBLIC, matriz, grants de coluna."
  echo "  reverter  derruba o banco e os papeis do PRD. Pede confirmacao por extenso."
  echo
  echo "O retrato e gerado na vm-fugatesbio pelo exportar-estrutura-prd.sh e trazido por scp."
  exit 2
  ;;
esac

CONCLUIDO=1
