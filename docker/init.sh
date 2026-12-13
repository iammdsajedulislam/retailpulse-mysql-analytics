#!/usr/bin/env bash
# Runs once, on the container's first start (docker-entrypoint-initdb.d)
set -euo pipefail
cd /project
MYSQL="mysql -uroot -p${MYSQL_ROOT_PASSWORD}" bash ./scripts/run_all.sh
