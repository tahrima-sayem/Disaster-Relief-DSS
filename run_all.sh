#!/usr/bin/env bash
# Loads the warehouse, runs the queries and rebuilds both pages.
# Written for GitHub Codespaces / Debian / Ubuntu. Usage: bash run_all.sh
# WARNING: recreates the "dw" schema and sets the LOCAL postgres user's password to "postgres".
set -euo pipefail
cd "$(dirname "$0")/disaster_relief_dw_project"

if ! command -v psql >/dev/null; then
  sudo apt-get update || true
  sudo apt-get install -y postgresql
fi
sudo service postgresql start
for _ in $(seq 1 30); do pg_isready -q -h localhost && break; sleep 1; done
sudo su postgres -c "psql -q -c \"ALTER USER postgres PASSWORD 'postgres';\""

export PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres PAGER=cat
python3 -c "import psycopg2" 2>/dev/null || python3 -m pip install -q psycopg2-binary
psql -tAc "SELECT 1 FROM pg_database WHERE datname='disaster_relief_dw'" | grep -q 1 \
  || psql -q -c "CREATE DATABASE disaster_relief_dw"

DB="psql -q -v ON_ERROR_STOP=1 -d disaster_relief_dw"
$DB -f sql/schema.sql
python3 etl/etl_load.py
$DB -f sql/dss_view.sql
$DB -f queries/analytical_queries.sql > query_results.txt
python3 dashboard/export_dashboard_data.py
python3 dashboard/build_dashboard.py
python3 dashboard/export_dss_data.py
python3 dashboard/build_dss.py

echo
echo "Done. Query results are in disaster_relief_dw_project/query_results.txt"
echo "To view the pages:  python3 -m http.server 8080 --directory disaster_relief_dw_project/dashboard"
