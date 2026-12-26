#!/usr/bin/env bash
# Runs on the server, in /opt/sribees-wholesale-prod. Usage: deploy-prod.sh <image>
# Database, then migrations, then the API, then the sync. A failed step stops here.
set -Eeuo pipefail
cd "$(dirname "$0")"
echo "WHOLESALE_IMAGE=$1" > release.env
COMPOSE=(docker compose -f docker-compose.prod.yml --env-file .env --env-file release.env)

mkdir -p backups && chmod 700 backups
"${COMPOSE[@]}" up -d --wait postgres
"${COMPOSE[@]}" run --rm --no-deps api alembic upgrade head
"${COMPOSE[@]}" up -d --no-deps --wait api || { "${COMPOSE[@]}" logs --tail 60 api; exit 1; }
"${COMPOSE[@]}" up -d sync backup
"${COMPOSE[@]}" ps
echo "deployed $1"
