#!/usr/bin/env bash

set -euo pipefail

APP_URL="${APP_URL:-http://localhost:8080}"

echo "Running smoke test against ${APP_URL}/health"

response="$(curl --fail --silent --show-error "${APP_URL}/health")"

echo "Response: ${response}"

if echo "${response}" | grep -q '"status":"healthy"'; then
    echo "Smoke test passed."
    exit 0
fi

echo "Smoke test failed."
exit 1
