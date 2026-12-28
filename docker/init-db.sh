#!/bin/bash
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv password APP_DB_PASSWORD
CREATE ROLE mapwarper LOGIN PASSWORD :'password';
CREATE EXTENSION postgis;
GRANT CREATE ON SCHEMA public TO mapwarper;
SQL
