#!/bin/sh
# Builds and starts Sam's Monday Desk, waits until it answers, then opens the dashboard.
set -e
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "Docker is required: https://docs.docker.com/get-docker/"; exit 1; }
echo "Building and starting SCO + Monday Desk (first run takes a few minutes)..."
docker compose up -d --build
printf "Waiting for the desk to answer"
i=0
until curl -fs -u superuser:SYS http://localhost:52773/api/monday/kpis >/dev/null 2>&1; do
  i=$((i+1)); [ $i -gt 120 ] && { echo; echo "Still not up after 4 minutes. Check: docker compose logs sco"; exit 1; }
  printf "."; sleep 2
done
echo; echo "Ready: http://localhost:52773  (login superuser / SYS)"
(command -v open >/dev/null && open http://localhost:52773) || (command -v xdg-open >/dev/null && xdg-open http://localhost:52773) || true
