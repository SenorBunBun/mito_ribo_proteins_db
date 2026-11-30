#!/usr/bin/env bash
#
# Sync the DESIRE_mito_as1 database from apollo2 into the Platform.sh managed
# MySQL. Run this for the FIRST load and for every UPDATE — mysqldump emits
# `DROP TABLE IF EXISTS` + `CREATE`, so re-running cleanly replaces the data.
#
# Requirements:
#   - You are on the GT VPN (apollo2 / 130.207.36.76 is only reachable there).
#   - `mysqldump` and the `upsun` CLI are installed and you're logged in
#     (`upsun auth:info`), with the repo bound to the project.
#   - DJANGO_USERNAME / DJANGO_PASSWORD are set (e.g. `source .env.local`).
#
# Usage:
#   source .env.local && ./scripts/sync_mito_db.sh
#   PSH_ENV=upsun ./scripts/sync_mito_db.sh        # override target environment
#
set -euo pipefail

SRC_HOST="${SRC_HOST:-130.207.36.76}"
SRC_PORT="${SRC_PORT:-3306}"
SRC_DB="${SRC_DB:-DESIRE_mito_as1}"
PSH_ENV="${PSH_ENV:-upsun}"
# Some mysqldump 8 clients need --column-statistics=0 against older servers;
# drop it here if your client rejects the flag.
EXTRA_DUMP_FLAGS="${EXTRA_DUMP_FLAGS:---column-statistics=0}"

: "${DJANGO_USERNAME:?set DJANGO_USERNAME (e.g. source .env.local)}"
: "${DJANGO_PASSWORD:?set DJANGO_PASSWORD (e.g. source .env.local)}"

echo ">> Dumping ${SRC_DB} from ${SRC_HOST} and loading into Platform.sh env '${PSH_ENV}'..."
MYSQL_PWD="${DJANGO_PASSWORD}" mysqldump \
  -h "${SRC_HOST}" -P "${SRC_PORT}" -u "${DJANGO_USERNAME}" \
  --single-transaction --no-tablespaces --set-gtid-purged=OFF --no-create-db \
  ${EXTRA_DUMP_FLAGS} \
  "${SRC_DB}" \
| upsun sql -e "${PSH_ENV}" --relationship database --no-interaction

echo ">> Running Django migrations (creates/updates Django's own tables in 'main')..."
upsun ssh -e "${PSH_ENV}" --no-interaction 'python manage.py migrate --noinput'

echo ">> Done. Verify with:  upsun sql -e ${PSH_ENV} --relationship database 'SELECT COUNT(*) FROM Polymer_data;'"
