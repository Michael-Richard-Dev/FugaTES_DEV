#!/usr/bin/env bash
# Cria o banco do QAS130 no mesmo cluster, a partir do ESTADO do fugates_qas (o do QAS120).
#
# E UMA COPIA do criar-banco-qas.sh, por decisao do operador em 09/11/2026 - ele preferiu dois
# instaladores irmaos a um parametrizado. O que isso custa esta dito aqui para nao ser descoberto
# depois: CADA GUARDA DESTE ARQUIVO AGORA EXISTE EM DUAS COPIAS. A correcao de 06/11/2026, a do
# pg_authid (ver "cada papel tem senha?"), vale nos dois porque foi copiada JUNTO - quem mexer numa
# tem de mexer na outra, e os dois arquivos sao para ficar textualmente iguais fora do cabecalho.
# Foi exatamente essa familia de defeito - a mesma regra em duas copias, corrigida numa so - que
# derrubou pesagem tres vezes em tres dias nesta semana.
#
# A ORIGEM E O QAS120, E NAO O DEV. O QAS120 nasceu em 06/11/2026 do fugates_dev, mas DIVERGIU
# desde entao: ha coluna e constraint que existem so la (setor_atividade, ck_protocolo_sd_setor).
# O operador pediu "tudo que existe do FugaTES ambiente QAS120", e o que precisa existir no QAS130
# e o ESTADO do QAS120, nao o do DEV nem o das migracoes de docs/Incrementos - aquelas descrevem o
# HISTORICO. Se um dia a origem tiver de ser outra, ela e a variavel DB_ORIGEM e nada mais muda:
# encoding, collate e a lista de tabelas sao todos LIDOS da origem, nunca escritos aqui.
#
# OS PRIVILEGIOS NAO VEM DA ORIGEM. Eles estao literais na tabela PAPEIS abaixo, e o papel
# espelhado ali e so documentacao - trocar DB_ORIGEM nao mexe em privilegio nenhum.
#
# NENHUMA SENHA E CRIADA, LIDA OU IMPRESSA. Os papeis nascem com LOGIN e SEM senha, o que com
# scram-sha-256 significa que ainda nao autenticam. Quem define cada senha e voce, depois, com
# "\password", que pergunta sem ecoar e sem passar pelo historico. Ver o fim de "aplicar".
#
# NEM O fugates_dev NEM O fugates_qas SAO ALTERADOS: os dois so sao LIDOS. Este arquivo nao tem
# rotina que mexa em ambiente que esta no ar - o "blindar-dev" do irmao nao foi copiado, porque
# ali ele ja foi executado e o PUBLIC ja esta revogado nos dois bancos existentes.
#
# Uso:  sudo ./criar-banco-qas130.sh {conferir|ensaio|aplicar|validar|reverter}
set -euo pipefail

PORTA="${PORTA:-5433}"
DB_ORIGEM="${DB_ORIGEM:-fugates_qas}"
DB_130="${DB_130:-fugates_qas130}"
DONO_130="${DONO_130:-fugates_qas130_owner}"

# Os papeis de aplicacao, espelhando um a um os do QAS120 com os MESMOS privilegios.
#
# PAPEIS PROPRIOS, e aqui isso deixou de ser so higiene: o QAS130 compartilha a ORIGEM do SAP com
# o QAS120, onde so o sap-client separa os dois (ver AmbientesSap.Qas130). Se o client de um
# processo estiver trocado, o par SAP fecha como se fosse o outro ambiente e nada recusa; o que
# impede o estrago e o par (banco, papel), que nao fecha. Reusar "fugates_qas_*" aqui destruiria
# essa segunda defesa, e ela e a unica que sobra.
#
# Formato:  papel_qas130|papel_qas120_espelhado|privilegios|tabela unica (vazio = todas)
PAPEIS=(
  "fugates_qas130_app|fugates_qas_app|INSERT,SELECT,UPDATE"
  "fugates_qas130_read_app|fugates_qas_read_app|SELECT"
  "fugates_qas130_acm_app|fugates_qas_acm_app|INSERT,SELECT,UPDATE"
  "fugates_qas130_mm_app|fugates_qas_mm_app|INSERT,SELECT"
  "fugates_qas130_sap_inbound_app|fugates_qas_sap_inbound_app|INSERT,SELECT"
  "fugates_qas130_sd_app|fugates_qas_sd_app|INSERT,SELECT,UPDATE"
  "fugates_qas130_usuario_app|fugates_qas_usuario_app|SELECT,INSERT,UPDATE|usuario"
)

# OS GRANTS POR COLUNA. ELES NAO CABEM NO CAMPO DE PRIVILEGIOS DA TABELA ACIMA, que e uma lista
# PLANA aplicada a TODAS as tabelas do esquema - e foi assim que os tres QAS nasceram sem eles.
#
# A MIGRATION_007M1 da ao papel MM apenas SELECT,INSERT na tabela e UPDATE em CINCO COLUNAS; a
# 007M2 faz o mesmo na tabela de comandos. E privilegio minimo de proposito: o motor MM pode
# INSERIR a reserva e FECHAR o resultado, e nao pode tocar em chave natural, payload ou hash.
#
# O DEV110 recebeu as migracoes e tem os dois. O QAS120 foi espelhado do DEV por esta tabela
# plana e perdeu os dois; o QAS130 nasceu do QAS120 e o QAS110 do QAS130. O defeito se propagou
# por HERANCA, e nenhuma instalacao deu erro.
#
# O QUE ELE CUSTOU. Em 30/11/2026, nos tres QAS ao mesmo tempo: o motor MM reservava a linha
# (INSERT, permitido), tentava o POST, e gravar o desfecho era recusado com 42501 - dentro de um
# catch. A linha ficava para sempre em INDETERMINADO com a mensagem da RESERVA ("Reservado antes
# do POST"), que diz O OPOSTO do que aconteceu: parecia que nunca tinha enviado. Vinte pedidos,
# tres ambientes, semanas, sem um unico erro visivel. O grant ausente nao causava a falha de
# envio - ele APAGAVA A PROVA dela.
#
# E nada disso aparece em information_schema.table_privileges, que e onde se olha: grant de
# coluna so aparece em column_privileges. Por isso ele tem de estar AQUI, explicito.
#
# Formato:  papel|tabela|colunas do UPDATE
GRANTS_COLUNA=(
  "fugates_qas130_mm_app|protocolo_mm_pedido_compra|estado,http_status,protocolo_id,mensagem_segura,atualizado_em,conciliado_em"
  "fugates_qas130_mm_app|protocolo_mm_reenvio_comando|estado,claim_token,envio_iniciado_em,resultado_json,atualizado_em"
  # O sap_inbound existe, e provisionado, e HOJE NADA SE CONECTA COM ELE: a ingestao de
  # contratos roda com o papel acm. Mas o desenho tem papel proprio para ela, e no dia em que
  # for ligado o update de ultima_versao - que roda em TODA registracao, inclusive a primeira,
  # e dentro de uma transacao com rollback - falharia com 42501 sem mensagem util. Encontrado
  # pela secao 3 do conferir-paridade-ambientes.sh em 30/11/2026, dormente nos tres QAS.
  "fugates_qas130_sap_inbound_app|contrato_sap_toledo_identidade|ultima_versao"
)

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
chmod 700 "$TMP"

pg() { sudo -u postgres psql -p "$PORTA" -d "$1" -w -X -v ON_ERROR_STOP=1 "${@:2}"; }
pg_q() { sudo -u postgres psql -p "$PORTA" -d "$1" -w -X -At -F'|' -v ON_ERROR_STOP=1 -c "$2"; }

existe_banco() { pg_q postgres "select 1 from pg_database where datname='$1'" | grep -q 1; }
existe_papel() { pg_q postgres "select 1 from pg_roles where rolname='$1'" | grep -q 1; }

# ------------------------------------------------------------------------------------ conferir

mostrar_estado() {
  echo "cluster .......... porta $PORTA"
  echo "banco de origem .. $DB_ORIGEM  ($(pg_q postgres "select pg_size_pretty(pg_database_size('$DB_ORIGEM'))"))"
  echo "  tabelas ........ $(pg_q "$DB_ORIGEM" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')")"
  echo "  encoding ....... $(pg_q postgres "select pg_encoding_to_char(encoding)||' / '||datcollate from pg_database where datname='$DB_ORIGEM'")"
  echo
  if existe_banco "$DB_130"; then
    echo "banco de destino . $DB_130 JA EXISTE  ($(pg_q "$DB_130" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')") tabela(s))"
  else
    echo "banco de destino . $DB_130 ainda nao existe"
  fi
  echo
  echo "papeis do QAS130:"
  existe_papel "$DONO_130" && echo "  $DONO_130 ....... existe" || echo "  $DONO_130 ....... ausente"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    if existe_papel "$papel"; then
      senha="$(pg_q postgres "select case when rolpassword is null then 'SEM SENHA (nao autentica ainda)' else 'com senha definida' end from pg_authid where rolname='$papel'")"
      echo "  $papel ... existe, $senha"
    else
      echo "  $papel ... ausente"
    fi
  done
  echo
  echo "quem alcanca cada banco pelo PUBLIC:"
  for b in "$DB_ORIGEM" "$DB_130"; do
    existe_banco "$b" || continue
    if pg_q postgres "select has_database_privilege('public','$b','CONNECT')" | grep -qi '^t'; then
      echo "  $b: PUBLIC TEM connect - qualquer papel do cluster abre este banco"
    else
      echo "  $b: PUBLIC nao tem connect - so quem recebeu explicitamente"
    fi
  done
}

# ---------------------------------------------------------------------------- o retrato da origem

extrair_estrutura() {
  # --schema-only: nenhuma linha de dado sai da origem.
  # --no-owner e --no-privileges: o dump nao carrega os papeis da origem para dentro do QAS130; dono e
  #   privilegios sao postos aqui, explicitamente, com os papeis do QAS130.
  sudo -u postgres pg_dump -p "$PORTA" -d "$DB_ORIGEM" --schema-only --no-owner --no-privileges \
    > "$TMP/estrutura.sql"
  # SET ROLE antes de tudo: os objetos nascem pertencendo ao dono do QAS130, e nao ao postgres.
  printf 'SET ROLE %s;\n' "$DONO_130" | cat - "$TMP/estrutura.sql" > "$TMP/estrutura-qas.sql"
}

# ------------------------------------------------------------------------------------- aplicar

case "${1:-}" in

conferir)
  mostrar_estado
  ;;

ensaio)
  echo "Nada sera alterado. Isto so prova que a estrutura do $DB_ORIGEM pode ser extraida e lida."
  echo
  extrair_estrutura
  echo "estrutura extraida .. $(wc -l < "$TMP/estrutura.sql") linha(s)"
  echo "CREATE TABLE ........ $(grep -c '^CREATE TABLE' "$TMP/estrutura.sql" || true)"
  echo "CREATE INDEX ........ $(grep -c '^CREATE INDEX\|^CREATE UNIQUE INDEX' "$TMP/estrutura.sql" || true)"
  echo "CREATE SCHEMA ....... $(grep -c '^CREATE SCHEMA' "$TMP/estrutura.sql" || true)"
  echo "linhas com INSERT ... $(grep -c '^INSERT' "$TMP/estrutura.sql" || true)   (tem de ser 0: schema-only)"
  echo
  echo "Os papeis que SERIAM criados, todos sem senha:"
  echo "  $DONO_130  (dono do banco e dos esquemas)"
  for linha in "${PAPEIS[@]}"; do
    IFS='|' read -r papel espelho privs escopo <<< "$linha"
    printf '  %-30s espelha %-26s %s%s\n' "$papel" "$espelho" "$privs" "${escopo:+  (so fugates.$escopo)}"
  done
  ;;

aplicar)
  if existe_banco "$DB_130"; then
    n="$(pg_q "$DB_130" "select count(*) from pg_tables where schemaname in ('fugates','masterdata')")"
    echo "$DB_130 ja existe, com $n tabela(s)."
    echo
    if [ "$n" = "0" ]; then
      echo "Vazio: provavelmente um aplicar que parou no meio. Como nao ha dado a perder,"
      echo "o caminho limpo e recomecar - o reverter derruba o banco e os papeis do QAS130,"
      echo "e nao toca no $DB_ORIGEM:"
      echo
      echo "  sudo $0 reverter"
      echo "  sudo $0 aplicar"
    else
      echo "TEM TABELAS. Nao vou por nada por cima: confira o que ha ali antes de decidir."
    fi
    exit 1
  fi

  echo "== extraindo a estrutura de $DB_ORIGEM (somente leitura)"
  extrair_estrutura

  echo "== criando os papeis, SEM senha"
  existe_papel "$DONO_130" || pg postgres -c "CREATE ROLE $DONO_130 LOGIN"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    existe_papel "$papel" || pg postgres -c "CREATE ROLE $papel LOGIN"
  done

  # O encoding e o collate sao os da ORIGEM, lidos do catalogo - nao escritos aqui.
  ENC="$(pg_q postgres "select pg_encoding_to_char(encoding) from pg_database where datname='$DB_ORIGEM'")"
  COL="$(pg_q postgres "select datcollate from pg_database where datname='$DB_ORIGEM'")"
  CTY="$(pg_q postgres "select datctype from pg_database where datname='$DB_ORIGEM'")"
  echo "== criando $DB_130  (encoding $ENC, collate $COL)"
  pg postgres -c "CREATE DATABASE $DB_130 OWNER $DONO_130 TEMPLATE template0
                  ENCODING '$ENC' LC_COLLATE '$COL' LC_CTYPE '$CTY'"

  # ISOLAMENTO. Papel e do CLUSTER, nao do banco: sem isto, fugates_qas_sd_app - que e do QAS120 -
  # abriria o banco do QAS130, e uma cadeia de conexao com o nome do banco trocado cruzaria os
  # ambientes em silencio. O mesmo motivo de o par origem+sap-client ser conferido junto.
  echo "== revogando CONNECT do PUBLIC em $DB_130"
  pg postgres -c "REVOKE CONNECT ON DATABASE $DB_130 FROM PUBLIC"
  pg postgres -c "GRANT CONNECT ON DATABASE $DB_130 TO $DONO_130"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    pg postgres -c "GRANT CONNECT ON DATABASE $DB_130 TO $papel"
  done

  # POR STDIN, e nao por -f: o diretorio temporario e do root, em modo 700, e o psql roda como
  # postgres - ele nao leria o arquivo ("Permission denied", em 06/11/2026). Com o redirecionamento
  # o arquivo e aberto pelo ROOT, antes de o sudo baixar privilegio, e o postgres recebe o
  # descritor ja aberto. Afrouxar o diretorio resolveria tambem, e deixaria a estrutura do banco
  # legivel por qualquer um na maquina - o que nao e preciso.
  echo "== carregando a estrutura"
  pg "$DB_130" -f - < "$TMP/estrutura-qas.sql" >/dev/null

  echo "== concedendo privilegios, espelhando o QAS120"
  for linha in "${PAPEIS[@]}"; do
    IFS='|' read -r papel espelho privs escopo <<< "$linha"
    # O ESCOPO (quarta coluna) ESTREITA O PAPEL A UMA TABELA. Vazio, os privilegios valem para
    # TODAS as tabelas dos dois esquemas - que e o certo para os papeis de fluxo e seria demais
    # para o papel de usuarios, que so le e grava fugates.usuario. O recorte e o mesmo da
    # MIGRATION_010M1, que e quem criou esse papel nos bancos que ja rodam.
    if [ -n "$escopo" ]; then
      pg "$DB_130" -c "GRANT USAGE ON SCHEMA fugates TO $papel"
      pg "$DB_130" -c "GRANT $privs ON fugates.$escopo TO $papel"
    else
      pg "$DB_130" -c "GRANT USAGE ON SCHEMA fugates, masterdata TO $papel"
      pg "$DB_130" -c "GRANT $privs ON ALL TABLES IN SCHEMA fugates, masterdata TO $papel"
    fi

    # Os grants de COLUNA deste papel, que a lista plana nao expressa. Ver GRANTS_COLUNA.
    for cg in "${GRANTS_COLUNA[@]}"; do
      IFS='|' read -r cg_papel cg_tabela cg_colunas <<< "$cg"
      [ "$cg_papel" = "$papel" ] || continue
      pg "$DB_130" -c "GRANT UPDATE($cg_colunas) ON fugates.$cg_tabela TO $papel"
    done
    # Sequencia acompanha quem insere: sem USAGE, um INSERT com coluna serial falha.
    case "$privs" in *INSERT*)
      if [ -n "$escopo" ]; then
        # SO AS SEQUENCIAS DA TABELA DO ESCOPO, procuradas no catalogo como a 010M1 faz: o nome da
        # sequencia de uma coluna serial e derivado pelo PostgreSQL, e escreve-lo aqui seria
        # adivinhar - e um nome errado nao da erro, da um INSERT que falha so no primeiro uso.
        for seq in $(pg_q "$DB_130" "select quote_ident(n.nspname)||'.'||quote_ident(c.relname) from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='S' and n.nspname='fugates' and c.relname like '$escopo%'"); do
          pg "$DB_130" -c "GRANT USAGE, SELECT ON SEQUENCE $seq TO $papel"
        done
      else
        pg "$DB_130" -c "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA fugates, masterdata TO $papel"
      fi ;;
    esac
  done

  echo
  echo "=============================================================="
  echo " Banco criado. FALTA A SENHA DE CADA PAPEL - e ela e sua."
  echo "=============================================================="
  echo
  echo "Os papeis nasceram com LOGIN e SEM senha: com scram-sha-256 eles ainda NAO autenticam."
  echo "Defina uma a uma, pelo proprio psql, que pergunta sem ecoar e nao deixa no historico:"
  echo
  echo "  sudo -u postgres psql -p $PORTA"
  for linha in "${PAPEIS[@]}"; do echo "    \\password ${linha%%|*}"; done
  echo "    \\q"
  echo
  echo "Depois, confira com:  sudo $0 validar"
  ;;

validar)
  existe_banco "$DB_130" || { echo "$DB_130 nao existe."; exit 1; }
  falhas=0

  echo "== as tabelas sao as mesmas do $DB_ORIGEM?"
  pg_q "$DB_ORIGEM" "select schemaname||'.'||tablename from pg_tables where schemaname in ('fugates','masterdata') order by 1" > "$TMP/origem.txt"
  pg_q "$DB_130" "select schemaname||'.'||tablename from pg_tables where schemaname in ('fugates','masterdata') order by 1" > "$TMP/destino.txt"
  if diff -q "$TMP/origem.txt" "$TMP/destino.txt" >/dev/null; then
    echo "   SIM: $(wc -l < "$TMP/destino.txt") tabela(s), identicas."
  else
    echo "   NAO. Diferencas:"; diff "$TMP/origem.txt" "$TMP/destino.txt" | sed 's/^/     /'; falhas=$((falhas+1))
  fi

  echo "== o $DB_130 esta vazio de dados?"
  vazio=1
  while read -r t; do
    [ -n "$t" ] || continue
    n="$(pg_q "$DB_130" "select count(*) from $t")"
    [ "$n" = "0" ] || { echo "   $t tem $n linha(s)"; vazio=0; }
  done < "$TMP/destino.txt"
  [ "$vazio" = 1 ] && echo "   SIM: nenhuma linha. A estrutura veio sem dado, como deve." || falhas=$((falhas+1))

  echo "== o PUBLIC foi revogado?"
  if pg_q postgres "select has_database_privilege('public','$DB_130','CONNECT')" | grep -qi '^f'; then
    echo "   SIM: so quem recebeu CONNECT explicitamente abre $DB_130."
  else
    echo "   NAO: PUBLIC ainda alcanca $DB_130."; falhas=$((falhas+1))
  fi

  # OS DOIS SENTIDOS, e nao so um. No irmao esta conferencia olhava uma direcao - se os papeis do
  # DEV alcancavam o QAS. Aqui ela tem de olhar as duas, e a razao e nova: o QAS130 compartilha a
  # ORIGEM do SAP com o QAS120. Um processo do QAS130 com o sap-client trocado nao e recusado - ele
  # e OUTRO AMBIENTE APROVADO, e grava no SAP do QAS120 sem nada reclamar. O que sobra entre esse
  # processo e o estrago e o par (banco, papel): se o papel do QAS130 nao abrir o fugates_qas, a
  # pesagem para na partida em vez de entrar no ambiente errado. E por isso que o sentido
  # QAS130 -> QAS120 importa tanto quanto o contrario.
  ALHEIOS=(fugates_dev_app fugates_dev_read_app fugates_acm_hml_app fugates_mm_app
           fugates_sap_inbound_app fugates_sd_app
           fugates_qas_app fugates_qas_read_app fugates_qas_acm_app fugates_qas_mm_app
           fugates_qas_sap_inbound_app fugates_qas_sd_app
           fugates_usuario_app fugates_qas_usuario_app)

  echo "== os papeis dos outros ambientes alcancam $DB_130?"
  cruz=0
  for p in "${ALHEIOS[@]}"; do
    existe_papel "$p" || continue
    if pg_q postgres "select has_database_privilege('$p','$DB_130','CONNECT')" | grep -qi '^t'; then
      echo "   $p ALCANCA $DB_130 - nao deveria"; cruz=$((cruz+1))
    fi
  done
  if [ "$cruz" = 0 ]; then echo "   Nenhum alcanca."; else falhas=$((falhas+cruz)); fi

  echo "== os papeis do $DB_130 alcancam os bancos dos outros ambientes?"
  cruz=0
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    existe_papel "$papel" || continue
    for b in fugates_dev fugates_qas; do
      existe_banco "$b" || continue
      if pg_q postgres "select has_database_privilege('$papel','$b','CONNECT')" | grep -qi '^t'; then
        echo "   $papel ALCANCA $b - e este e o sentido que o SAP nao protege"; cruz=$((cruz+1))
      fi
    done
  done
  if [ "$cruz" = 0 ]; then
    echo "   Nenhum alcanca. Os tres ambientes estao separados por credencial."
  else
    falhas=$((falhas+cruz))
  fi

  # DE pg_authid, E NAO DE pg_roles. A view pg_roles devolve a constante '********' no campo
  # rolpassword para TODO papel, entao "rolpassword is not null" nela e SEMPRE verdadeiro - a
  # conferencia passava com os seis papeis recem-criados, nenhum deles com senha. Era um
  # verificador que nunca reprova, que e o pior tipo: ele nao erra de vez em quando, ele mente
  # sempre, e com cara de prova. Em 06/11/2026 chegou a dizer "VALIDADO: 0 pendencia(s)" sobre um
  # banco cujos papeis nao autenticavam.
  #
  # pg_authid guarda o valor de verdade e so superusuario le - aqui somos postgres. O valor nunca
  # e selecionado: so se ele EXISTE.
  echo "== cada papel do QAS130 tem senha?"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    if pg_q postgres "select rolpassword is not null from pg_authid where rolname='$papel'" | grep -qi '^t'; then
      echo "   $papel ... sim"
    else
      echo "   $papel ... AINDA SEM SENHA (nao autentica)"; falhas=$((falhas+1))
    fi
  done

  # O DONO fica DE PROPOSITO sem senha, e isto e dito em voz alta para a omissao nao parecer
  # descuido. O DDL do QAS130 vai pelo mesmo caminho dos outros - "sudo -u postgres" com "set role" -,
  # exatamente como os migrar-*.sh fazem hoje, porque tambem nao ha credencial do
  # fugates_dev_owner nesta maquina. Sem senha ele nao autentica de lugar nenhum, que e o estado
  # mais estreito possivel para um papel que so precisa ser DONO, e nunca cliente.
  if pg_q postgres "select rolpassword is not null from pg_authid where rolname='$DONO_130'" | grep -qi '^t'; then
    echo "   $DONO_130 ... tem senha. Nao e preciso: o DDL vai por sudo -u postgres com set role."
  else
    echo "   $DONO_130 ... sem senha, DE PROPOSITO (so dono, nunca cliente)."
  fi

  echo
  [ "$falhas" = 0 ] && echo "VALIDADO: $falhas pendencia(s)." || { echo "$falhas pendencia(s) acima."; exit 1; }
  ;;

reverter)
  echo "Isto DERRUBA $DB_130 e os papeis do QAS130. O $DB_ORIGEM nao e tocado."
  printf 'Para confirmar, escreva exatamente: REVERTER %s\n> ' "$DB_130"
  read -r resposta
  [ "$resposta" = "REVERTER $DB_130" ] || { echo "Nada foi alterado."; exit 1; }
  existe_banco "$DB_130" && pg postgres -c "DROP DATABASE $DB_130"
  for linha in "${PAPEIS[@]}"; do
    papel="${linha%%|*}"
    existe_papel "$papel" && pg postgres -c "DROP ROLE $papel"
  done
  existe_papel "$DONO_130" && pg postgres -c "DROP ROLE $DONO_130"
  echo "Revertido."
  ;;

*)
  echo "Uso: sudo $0 {conferir|ensaio|aplicar|validar|reverter}"
  exit 1
  ;;
esac
