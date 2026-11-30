#!/usr/bin/env bash

set -euo pipefail

# The Upsun host for connecting to the database server via tunnel.
CHISEL_UPSUN_HOST="${CHISEL_UPSUN_HOST:-0.0.0.0}"
# The Upsun port for connecting to the database server via tunnel.
CHISEL_UPSUN_PORT="${CHISEL_UPSUN_PORT:-3306}"
# The timeout for the tunnel connection to the database server.
CHISEL_TIMEOUT="${CHISEL_TIMEOUT:-30}"

echo "Waiting for database tunnel at ${CHISEL_UPSUN_HOST}:${CHISEL_UPSUN_PORT}..."

# Wait-and-check loop.
for ((i = 1; i <= CHISEL_TIMEOUT; i++)); do
    # If we get a response on the target port: can assume the tunnel connection is established.
    if (echo >/dev/tcp/"${CHISEL_UPSUN_HOST}"/"${CHISEL_UPSUN_PORT}") \
        >/dev/null 2>&1; then
        echo "Database tunnel is available."
        break
    fi

    # If we hit the timeout: exit with failure.
    if ((i == CHISEL_TIMEOUT)); then
        echo "Timed out waiting for database tunnel." >&2
        exit 1
    fi

    # Wait before restarting loop.
    sleep 1
done

# Start the Gunicorn workers for the application.
exec gunicorn DESIRE.wsgi:application \
    --bind "unix:${SOCKET}" \
    --workers "${GUNICORN_WORKERS:-4}" \
    --timeout "${GUNICORN_TIMEOUT:-120}"