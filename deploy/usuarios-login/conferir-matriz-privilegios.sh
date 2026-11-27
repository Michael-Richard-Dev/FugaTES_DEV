#!/usr/bin/env bash
# Compara a MATRIZ DE PRIVILEGIOS de dois bancos, por tabela e por papel, ignorando o prefixo do
# ambiente no nome do papel. So LE.
#
# POR QUE EXISTE. O criar-banco-qas110.sh copia a ESTRUTURA da origem, mas os privilegios nao vem
# dela: eles sao concedidos por papel com "GRANT <privs> ON ALL TABLES". Isso reproduz o privilegio
# GERAL de cada papel e achata qualquer EXCECAO por tabela que exista na origem - foi assim que o
# fugates_qas110_acm_app ganhou escrita em fugates.usuario, que nenhum papel ACM tem nos outros
# ambientes (gate 008-A4).
#
# Este script responde "que outras excecoes foram achatadas?". Saida vazia = as duas matrizes
# dizem a mesma coisa.
#
# Uso:  sudo -u postgres ./conferir-matriz-privilegios.sh fugates_qas130 fugates_qas110

set -euo pipefail

PORTA="${PORTA:-5433}"
HOST="${HOST:-/var/run/postgresql}"
A="${1:?banco de referencia}"
B="${2:?banco a comparar}"

# O prefixo do ambiente sai do nome do papel para os dois lados ficarem comparaveis:
# fugates_qas130_acm_app e fugates_qas110_acm_app viram os dois "acm_app".
# ORDER BY 1, E NAO "1,2,3": a consulta devolve UMA coluna - as tres partes vem concatenadas -, e
# "order by 2" sobre uma coluna so e erro de sintaxe ("ORDER BY position 2 is not in select list"),
# nao ordenacao melhor. A ordem final sai do "sort" do shell de qualquer forma, que e quem tem de
# ordenar para o diff funcionar.
# A TABELA VAI QUALIFICADA PELO SCHEMA. Sem isso, duas tabelas de mesmo nome em "fugates" e
# "masterdata" cairiam na mesma linha e uma diferenca de uma apareceria como diferenca da outra -
# e, pior, um REVOKE gerado a partir desta saida apontaria para a tabela errada.
Q="select table_schema || '.' || table_name || '|' || regexp_replace(grantee, '^fugates_[a-z0-9]+_', '') || '|' || privilege_type
   from information_schema.role_table_grants
   where table_schema in ('fugates','masterdata') and grantee like 'fugates%'
   order by 1;"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
psql -X -At -w -v ON_ERROR_STOP=1 -h "$HOST" -p "$PORTA" -d "$A" -c "$Q" | sort > "$T/a.txt"
psql -X -At -w -v ON_ERROR_STOP=1 -h "$HOST" -p "$PORTA" -d "$B" -c "$Q" | sort > "$T/b.txt"

echo "$A: $(wc -l < "$T/a.txt") concessao(oes)"
echo "$B: $(wc -l < "$T/b.txt") concessao(oes)"
echo
echo "diferencas  ( <  so em $A    |    >  so em $B ):"
if diff "$T/a.txt" "$T/b.txt"; then
    echo "   nenhuma: as duas matrizes dizem a mesma coisa."
fi
