#!/usr/bin/env bash
# =============================================================================
# RetailPulse — one-command build for MySQL 8.0.31+
#   1. creates the database + schema      5. security (roles / users)
#   2. loads 1,000-customer seed data     6. smoke-runs every SQL example file
#   3. indexes + views                    7. runs the 20-test quality suite
#   4. functions, procedures, triggers
#
# Usage:  ./scripts/run_all.sh
#         MYSQL="mysql -h 127.0.0.1 -u root -pSecret" ./scripts/run_all.sh
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

MYSQL="${MYSQL:-mysql -u root}"

run() { echo "  • $1"; $MYSQL < "$1" > /dev/null; }

echo "▶ Schema & data"
run sql/01_schema/01_tables.sql
run sql/02_data/01_seed_data.sql
run sql/01_schema/02_indexes.sql
echo "▶ Views"
run sql/03_views/01_views.sql
echo "▶ Functions, procedures, triggers"
run sql/04_programmability/01_functions_procedures.sql
run sql/04_programmability/02_triggers.sql
echo "▶ Security"
run sql/07_security/01_roles_and_users.sql
echo "▶ Smoke-running every SQL example"
for f in sql/05_sql_reference/*.sql sql/06_analytics/*.sql; do run "$f"; done
echo "▶ Data-quality tests"
$MYSQL --table < tests/test_data_quality.sql

echo "✅ RetailPulse is ready:  $MYSQL retailpulse"
