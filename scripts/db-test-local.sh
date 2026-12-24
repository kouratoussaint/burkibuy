#!/usr/bin/env bash
# Applique toutes les migrations sur une base PostgreSQL locale neuve, puis
# exécute les tests pgTAP. Sert quand Docker (et donc `supabase start`) n'est
# pas disponible. Prérequis : PostgreSQL 15+, pgTAP, pg_prove.
#
# Usage : scripts/db-test-local.sh
# Variables : PGHOST, PGPORT, PGUSER (superutilisateur), TEST_DB (défaut burkibuy_test)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DB="${TEST_DB:-burkibuy_test}"
PSQL=(psql -v ON_ERROR_STOP=1 -q -X)

echo "▶ Base de test neuve : $DB"
"${PSQL[@]}" -d postgres -c "drop database if exists \"$DB\" with (force);"
"${PSQL[@]}" -d postgres -c "create database \"$DB\";"

echo "▶ Émulation Supabase (local uniquement)"
"${PSQL[@]}" -d "$DB" -f "$ROOT/scripts/sql/supabase_emulation.sql"

"${PSQL[@]}" -d postgres -c "alter database \"$DB\" set search_path = \"\$user\", public, extensions;"
echo "▶ Migrations"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "   $(basename "$f")"
  "${PSQL[@]}" -d "$DB" -f "$f"
done

echo "▶ Tests pgTAP"
pg_prove -d "$DB" --ext .sql "$ROOT"/supabase/tests/database/
