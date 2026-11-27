#!/usr/bin/env bash
# FugaTES Incremento 008 Gate 008-A1 — aplicacao nos tres bancos.
#
# Cria fugates.usuario e carrega os quatro logins (admin, k.queiroz, a.vicenzi, f.chiot).
# A migration e REPETIVEL: create table if not exists + insert on conflict do nothing.
#
# PRECISA de um papel com DDL no schema fugates. Este script NAO adivinha qual: informe
# PGPASSFILE e PGUSER do papel dono, ou rode como postgres. Exemplos:
#
#   sudo -u postgres ./aplicar-008A1.sh
#   PGUSER=fugates_dev_owner PGPASSFILE=/caminho/pgpass ./aplicar-008A1.sh
#
# Rode com VALIDAR=1 para so conferir, sem aplicar nada.

set -euo pipefail

PORTA="${PORTA:-5433}"
# Padrao: SOCKET UNIX, como os demais scripts do projeto. Rodando como postgres, o socket autentica
# por peer e nao pede senha; em 127.0.0.1 o mesmo usuario e recusado com "no password supplied".
# Para ir por TCP com um papel de aplicacao, informe HOST=127.0.0.1 junto de PGUSER e PGPASSFILE.
HOST="${HOST:-/var/run/postgresql}"
# Funciona nos dois arranjos: dentro do repositorio (SQL em docs/Incrementos/008) ou copiado para
# a VM com os .sql ao lado do script.
AQUI="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$AQUI/MIGRATION_008A1_USUARIO_LOGIN.sql" ]; then
    BASE="$AQUI"
else
    BASE="$(cd "$AQUI/../../docs/Incrementos/008" && pwd)"
fi
MIGRATION="$BASE/MIGRATION_008A1_USUARIO_LOGIN.sql"
VALIDATION="$BASE/VALIDATION_008A1_USUARIO_LOGIN.sql"

# O fugates_qas110 entrou em 26/11/2026, com o ambiente QAS110. Ele nasce do fugates_qas130 por
# copia de ESTRUTURA (criar-banco-qas110.sh), entao a tabela fugates.usuario chega lá existindo e
# VAZIA - sem este insert, a tela de login do QAS110 nao encontra ninguem.
BANCOS=("fugates_dev" "fugates_qas" "fugates_qas130" "fugates_qas110")

for banco in "${BANCOS[@]}"; do
    echo "=============================================="
    echo "Banco: $banco"
    echo "=============================================="

    if [ "${VALIDAR:-0}" != "1" ]; then
        # ON_ERROR_STOP garante que um erro no meio nao deixe o banco pela metade; a migration
        # inteira roda numa transacao implicita do psql com --single-transaction.
        psql -X -q -w -v ON_ERROR_STOP=1 --single-transaction \
             -h "$HOST" -p "$PORTA" -d "$banco" -f "$MIGRATION"
        echo "-- migration aplicada em $banco"
    fi

    echo "-- validacao em $banco:"
    psql -X -q -w -v ON_ERROR_STOP=1 \
         -h "$HOST" -p "$PORTA" -d "$banco" -f "$VALIDATION"
done

echo
echo "Concluido nos ${#BANCOS[@]} bancos."
