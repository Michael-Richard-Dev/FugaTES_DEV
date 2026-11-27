#!/usr/bin/env bash
# FugaTES Incremento 008 Gate 008-A3 — aplicacao nos tres bancos.
#
# Concede leitura de fugates.usuario ao PAPEL ACM de cada ambiente, que e a identidade com que a
# API privada de leitura abre o banco quando FUGATES_DEV_READ_ROLE nao esta definida no servico —
# o caso do DEV110, que sobe a API a mao. Sem isto, o login entra no QAS e, no DEV110, devolve
# "Nao foi possivel consultar os usuarios: UNIFIED_DEV_READ_PRIVILEGE_REQUIRED".
#
# O gate 008-A2 ja concedeu o mesmo ao papel <banco>_read_app; este NAO o substitui, soma.
# A migration e REPETIVEL: grant e idempotente, e banco fora da lista de ambientes recusa.
#
# PRECISA de um papel que possa conceder privilegio em fugates.usuario — o dono da tabela, criada
# por postgres no gate 008-A1. Este script NAO adivinha qual: informe PGPASSFILE e PGUSER, ou rode
# como postgres. Exemplos:
#
#   sudo -u postgres ./aplicar-008A3.sh
#   PGUSER=fugates_dev_owner PGPASSFILE=/caminho/pgpass ./aplicar-008A3.sh
#
# Rode com VALIDAR=1 para so conferir, sem conceder nada.

set -euo pipefail

PORTA="${PORTA:-5433}"
# Padrao: SOCKET UNIX, como os demais scripts do projeto. Rodando como postgres, o socket autentica
# por peer e nao pede senha; em 127.0.0.1 o mesmo usuario e recusado com "no password supplied".
HOST="${HOST:-/var/run/postgresql}"
# Funciona nos dois arranjos: dentro do repositorio (SQL em docs/Incrementos/008) ou copiado para
# a VM com os .sql ao lado do script.
AQUI="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$AQUI/MIGRATION_008A3_USUARIO_LOGIN_GRANTS_ACM.sql" ]; then
    BASE="$AQUI"
else
    BASE="$(cd "$AQUI/../../docs/Incrementos/008" && pwd)"
fi
MIGRATION="$BASE/MIGRATION_008A3_USUARIO_LOGIN_GRANTS_ACM.sql"
VALIDATION="$BASE/VALIDATION_008A3_USUARIO_LOGIN_GRANTS_ACM.sql"

# O fugates_qas110 entrou em 26/11/2026, com o ambiente QAS110.
BANCOS=("fugates_dev" "fugates_qas" "fugates_qas130" "fugates_qas110")

for banco in "${BANCOS[@]}"; do
    echo "=============================================="
    echo "Banco: $banco"
    echo "=============================================="

    if [ "${VALIDAR:-0}" != "1" ]; then
        psql -X -q -w -v ON_ERROR_STOP=1 --single-transaction \
             -h "$HOST" -p "$PORTA" -d "$banco" -f "$MIGRATION"
        echo "-- concessao aplicada em $banco"
    fi

    # Esperado: duas linhas, as duas com select_ok = t e as tres colunas de escrita em f.
    echo "-- validacao em $banco:"
    psql -X -q -w -v ON_ERROR_STOP=1 \
         -h "$HOST" -p "$PORTA" -d "$banco" -f "$VALIDATION"
done

echo
echo "Concluido nos ${#BANCOS[@]} bancos."
