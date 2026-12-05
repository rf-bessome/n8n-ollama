#!/bin/bash
# ============================================================
#  start_portainer.sh — установка portainer-ce с выводом setup_token
# ============================================================
set -euo pipefail
cd "$(dirname "$0")"

echo "[start] поднимаем portainer..."
docker compose up -d

# Ждём появления setup_token в логах (portainer печатает его при старте)
TOKEN=""
for _ in $(seq 1 30); do
  TOKEN=$(docker compose logs portainer 2>/dev/null \
    | grep -oE "setup_token=[0-9a-f]{64}" \
    | tail -n1 | cut -d= -f2)
  [ -n "$TOKEN" ] && break
  sleep 2
done

echo "[start] последние строки логов:"
docker compose logs portainer --tail 10

echo "=========================="
if [ -n "$TOKEN" ]; then
  echo "setup_token: $TOKEN"
  echo "=========================="
  echo
  echo "Используйте его на странице первичной настройки:"
  echo "  https://localhost:9443  (или в заголовке X-Setup-Token)"
else
  echo "setup_token не найден в логах"
  echo "=========================="
  echo
  echo "Возможные причины:"
  echo "  - портейнер уже инициализирован ранее (токен печатается только до первичной настройки)"
  echo "  - проверьте логи вручную: docker compose logs portainer | grep setup_token"
fi
