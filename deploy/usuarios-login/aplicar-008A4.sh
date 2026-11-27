#!/usr/bin/env bash
# FugaTES Incremento 008 Gate 008-A4 — aplicacao nos quatro bancos.
#
# Tira ESCRITA de fugates.usuario de todos os papeis de aplicacao. Nos tres bancos antigos nao ha
# nada para revogar; no fugates_qas110 ha, porque ele nasceu por copia de estrutura e o
# "GRANT ON ALL TABLES" do criar-banco-qas110.sh alcancou a tabela de login.
#
# Rode com VALIDAR=1 para so conferir, sem revogar nada.
#
#   sudo -u postgres env VALIDAR=1 ./aplicar-008A4.sh
#   sudo -u postgres ./aplicar-008A4.sh
#
# Se a sua pasta pessoal for 0750, o postgres nao atravessa: copie este script e os .sql para
# /tmp/008 antes, como no A1 e no A3.

set -euo pipefail

PORTA="${PORTA:-5433}"
HOST="${HOST:-/var/run/postgresql}"
AQUI="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$AQUI/MIGRATION_008A4_USUARIO_SEM_ESCRITA.sql" ]; then
    BASE="$AQUI"
else
    BASE="$(cd "$AQUI/../../docs/Incrementos/008" && pwd)"
fi
MIGRATION="$BASE/MIGRATION_008A4_USUARIO_SEM_ESCRITA.sql"
VALIDATION="$BASE/VALIDATION_008A4_USUARIO_SEM_ESCRITA.sql"

BANCOS=("fugates_dev" "fugates_qas" "fugates_qas130" "fugates_qas110")

for banco in "${BANCOS[@]}"; do
    echo "=============================================="
    echo "Banco: $banco"
    echo "=============================================="

    if [ "${VALIDAR:-0}" != "1" ]; then
        psql -X -q -w -v ON_ERROR_STOP=1 --single-transaction \
             -h "$HOST" -p "$PORTA" -d "$banco" -f "$MIGRATION"
        echo "-- revogacao aplicada em $banco"
    fi

    echo "-- validacao em $banco:"
    psql -X -q -w -v ON_ERROR_STOP=1 \
         -h "$HOST" -p "$PORTA" -d "$banco" -f "$VALIDATION"
done

echo
echo "Concluido nos ${#BANCOS[@]} bancos."
