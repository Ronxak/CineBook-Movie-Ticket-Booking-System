#!/usr/bin/env bash
# Re-create all CineBook tables and load fresh sample data.
#
#   ./scripts/setup_db.sh
#
# Uses the Docker database (docker compose) if it is running,
# otherwise your local psql with $DATABASE_URL.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -n "$(docker compose ps -q db 2>/dev/null)" ]; then
  echo "Using the Docker database (service 'db')"
  run_sql() { docker compose exec -T db psql -U cinebook -d cinebook -v ON_ERROR_STOP=1 -q < "$1"; }
else
  url="${DATABASE_URL:-postgresql://cinebook:cinebook@localhost:5432/cinebook}"
  echo "Using local psql: $url"
  run_sql() { psql "$url" -v ON_ERROR_STOP=1 -q -f "$1"; }
fi

echo "1/2 schema ..."
run_sql DE/sql/01_schema.sql
echo "2/2 sample data ..."
run_sql DE/sql/02_seed.sql
echo "Done."
