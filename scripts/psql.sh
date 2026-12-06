#!/usr/bin/env bash
# Open psql on the CineBook database running in Docker.
#
#   ./scripts/psql.sh                                   # interactive prompt
#   ./scripts/psql.sh < DE/sql/04_constraint_tests.sql  # run a file
#   inside psql:  \i /sql/05_transaction_demo.sql       # DE/sql is mounted at /sql
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -t 0 ]; then
  exec docker compose exec db psql -U cinebook -d cinebook "$@"
else
  exec docker compose exec -T db psql -U cinebook -d cinebook "$@"
fi
