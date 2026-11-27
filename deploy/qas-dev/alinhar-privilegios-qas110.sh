#!/usr/bin/env bash
# Alinha a MATRIZ DE PRIVILEGIOS do fugates_qas110 a do fugates_qas130, tirando o que sobrou.
#
# POR QUE EXISTE. O criar-banco-qas110.sh copia a ESTRUTURA da origem, mas privilegio nao vem no
# dump: ele e concedido depois, por papel, com "GRANT <privs> ON ALL TABLES IN SCHEMA fugates,
# masterdata". Isso reproduz o privilegio GERAL de cada papel e ACHATA toda excecao por tabela que
# exista na origem - onde o QAS130 deu menos a um papel numa tabela, o QAS110 deu tudo.
#
# O QUE ISSO PRODUZIU, medido em 26/11/2026 (450 concessoes contra 383 da origem), em quatro
# tabelas:
#
#   fugates.usuario                        a tabela de LOGIN. O gate 008-A4 ja tirou a escrita;
#                                          sobrou SELECT para app, mm_app, sap_inbound_app e
#                                          sd_app, que na origem nao leem. Enquanto a senha
#                                          estiver em texto puro (008-A1), ler E o problema.
#   fugates.carrier_initial_update_journal
#   fugates.carrier_single_create_journal
#   fugates.emitter_catalog_journal        as tres sao de CADASTROS - catalogo de transportadoras
#                                          e de emissores. O QAS110 nasceu sem motor de cadastros,
#                                          por decisao do operador: aqui todo papel ganhou escrita
#                                          em tabela de fluxo que nem roda neste ambiente.
#
# A REFERENCIA E A ORIGEM, E NAO UMA LISTA MINHA. O script le as duas matrizes, tira a diferenca e
# revoga exatamente o que o QAS110 tem a mais. Nada e concedido: se a origem tiver algo que falta
# aqui, isso aparece no relatorio e NAO e aplicado - conceder privilegio e outro ato.
#
# O PAPEL "owner" E DEIXADO DE FORA, de proposito. No QAS110 as tabelas pertencem ao
# fugates_qas110_owner (a estrutura foi carregada com "set role"), e privilegio de dono e
# intrinseco: ele pode se reconceder o que quiser, a qualquer momento. Revogar dele seria enfeite
# que some no proximo DDL. No QAS130 nem aparece, porque la as tabelas sao do postgres.
#
# Uso:  sudo -u postgres ./alinhar-privilegios-qas110.sh {conferir|ensaio|aplicar}
#         conferir  mostra a diferenca nos dois sentidos. Nao altera nada.
#         ensaio    imprime os REVOKE que seriam executados. Nao altera nada.
#         aplicar   executa os REVOKE, numa transacao so, e confere a matriz no fim.

set -euo pipefail

PORTA="${PORTA:-5433}"
HOST="${HOST:-/var/run/postgresql}"
REF="${REF:-fugates_qas130}"
ALVO="${ALVO:-fugates_qas110}"
PREFIXO_ALVO="${PREFIXO_ALVO:-fugates_qas110_}"

Q="select table_schema || '.' || table_name || '|' || regexp_replace(grantee, '^fugates_[a-z0-9]+_', '') || '|' || privilege_type
   from information_schema.role_table_grants
   where table_schema in ('fugates','masterdata') and grantee like 'fugates%'
   order by 1;"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

pg() { psql -X -At -w -v ON_ERROR_STOP=1 -h "$HOST" -p "$PORTA" "$@"; }

pg -d "$REF"  -c "$Q" | sort -u > "$T/ref.txt"
pg -d "$ALVO" -c "$Q" | sort -u > "$T/alvo.txt"

# So em ALVO (o que sobrou) e so em REF (o que falta), sem o dono nos dois lados.
comm -13 "$T/ref.txt" "$T/alvo.txt" | grep -v '|owner|' > "$T/sobrou.txt" || true
comm -23 "$T/ref.txt" "$T/alvo.txt" | grep -v '|owner|' > "$T/falta.txt" || true

while IFS='|' read -r tabela papel priv; do
    [ -n "${tabela:-}" ] || continue
    printf 'revoke %s on table %s from %s;\n' "$priv" "$tabela" "$PREFIXO_ALVO$papel"
done < "$T/sobrou.txt" > "$T/revokes.sql"

relatorio() {
    echo "referencia .. $REF   ($(wc -l < "$T/ref.txt") concessoes)"
    echo "alvo ........ $ALVO   ($(wc -l < "$T/alvo.txt") concessoes)"
    echo
    echo "SOBROU no $ALVO (seria revogado): $(wc -l < "$T/sobrou.txt") concessao(oes)"
    if [ -s "$T/sobrou.txt" ]; then
        awk -F'|' '{print $1}' "$T/sobrou.txt" | sort | uniq -c | sed 's/^/   /'
    fi
    echo
    echo "FALTA no $ALVO (NAO e concedido por este script): $(wc -l < "$T/falta.txt") concessao(oes)"
    [ -s "$T/falta.txt" ] && sed 's/^/   /' "$T/falta.txt"
    echo
    echo "(o papel owner fica fora dos dois lados: privilegio de dono e intrinseco)"
}

case "${1:-conferir}" in

conferir)
  relatorio
  ;;

ensaio)
  relatorio
  echo
  echo "== os REVOKE que seriam executados:"
  sed 's/^/   /' "$T/revokes.sql"
  ;;

aplicar)
  relatorio
  if [ ! -s "$T/revokes.sql" ]; then echo; echo "Nada a revogar: as duas matrizes ja dizem o mesmo."; exit 0; fi
  echo
  echo "== revogando ($(wc -l < "$T/revokes.sql") comando(s)), numa transacao so"
  psql -X -q -w -v ON_ERROR_STOP=1 --single-transaction -h "$HOST" -p "$PORTA" -d "$ALVO" -f "$T/revokes.sql"
  echo "== feito. conferindo de novo:"
  pg -d "$ALVO" -c "$Q" | sort -u > "$T/alvo2.txt"
  comm -13 "$T/ref.txt" "$T/alvo2.txt" | grep -v '|owner|' > "$T/sobrou2.txt" || true
  if [ -s "$T/sobrou2.txt" ]; then
    echo "   AINDA sobra:"; sed 's/^/     /' "$T/sobrou2.txt"; exit 1
  fi
  echo "   nada sobra: a matriz do $ALVO virou a do $REF (fora o dono)."
  ;;

*)
  echo "Uso: sudo -u postgres $0 {conferir|ensaio|aplicar}" >&2; exit 1 ;;

esac
