#!/usr/bin/env bash
# ============================================================
#  setup.sh — установка/обновление стека n8n + AI Code Sandbox
#  Порядок:
#    1) генерирует ключи ДО любых действий
#    2) подставляет их в .env на место плейсхолдеров key-1..4-n8n
#    3) дописывает только отсутствующие переменные
#    4) создаёт searxng-settings.yml, если его нет
#    5) поднимает стек и ждёт готовности раннера
# ============================================================
set -euo pipefail
cd "$(dirname "$0")"

ENV_FILE=".env"

log()  { printf '\033[1;36m[setup]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[setup]\033[0m %s\n' "$*"; }

gen_key() { openssl rand -hex 24; }

# ------------------------------------------------------------
# 0. Ключи: генерируем ДО начала любых действий
# ------------------------------------------------------------
KEY1="$(gen_key)"   # n8n -> sandbox-api, он же ключ модели в Assistant
KEY2="$(gen_key)"   # sandbox-api -> runner
KEY3="$(gen_key)"   # токен регистрации раннера
KEY4="$(gen_key)"   # секрет SearXNG
KEYR="$(gen_key)"   # токен task runners (N8N_RUNNERS_AUTH_TOKEN)

# ------------------------------------------------------------
# 1. .env: подстановка плейсхолдеров, затем добор недостающего
# ------------------------------------------------------------
if [ ! -f "$ENV_FILE" ]; then
  warn ".env не найден — создаю шаблон"
  cat > "$ENV_FILE" <<'TPL'
N8N_VERSION=latest
N8N_SANDBOX_VERSION=1.15.0
N8N_HOST=nodeWS
WEBHOOK_URL=http://192.168.6.186:5678/
GENERIC_TIMEZONE=Europe/Omsk
N8N_RUNNERS_ENABLED=true
N8N_RUNNERS_MODE=external
N8N_RUNNERS_AUTH_TOKEN=CHANGE_ME_RUNNERS_TOKEN
SANDBOX_API_KEYS=key-1-n8n
N8N_SANDBOX_SERVICE_API_KEY=key-1-n8n
N8N_SANDBOX_SERVICE_URL=http://sandbox.internal:3200
SANDBOX_RUNNER_API_KEYS=key-2-n8n
SANDBOX_API_RUNNER_API_KEY=key-2-n8n
SANDBOX_API_RUNNER_API_KEYS=key-2-n8n
SANDBOX_RUNNER_REGISTRATION_TOKEN=key-3-n8n
SANDBOX_API_RUNNER_REGISTRATION_TOKEN=key-3-n8n
N8N_INSTANCE_AI_SANDBOX_API_URL=http://sandbox.internal:3200
N8N_INSTANCE_AI_SANDBOX_API_KEY=key-1-n8n
SEARXNG_SECRET=key-4-n8n
TPL
else
  log ".env найден — существующие ключи не трогаем, меняем только плейсхолдеры"
fi

substitute_placeholder() {  # $1 - плейсхолдер, $2 - значение
  if grep -q "$1" "$ENV_FILE"; then
    sed -i "s|$1|$2|g" "$ENV_FILE"
    log "подставлен $2... вместо $1"
  fi
}

substitute_placeholder "key-1-n8n" "$KEY1"
substitute_placeholder "key-2-n8n" "$KEY2"
substitute_placeholder "key-3-n8n" "$KEY3"
substitute_placeholder "key-4-n8n" "$KEY4"
substitute_placeholder "CHANGE_ME_RUNNERS_TOKEN" "$KEYR"

# Дописать переменную, только если её ещё нет
set_env() {
  local key="$1" val="$2"
  if grep -qE "^${key}=" "$ENV_FILE" 2>/dev/null; then
    log "${key}: уже задан — пропускаем"
    return 0
  fi
  echo "${key}=${val}" >> "$ENV_FILE"
  log "${key}: дописан"
}

set_env "N8N_VERSION"         "latest"
set_env "N8N_SANDBOX_VERSION" "1.15.0"
set_env "N8N_HOST"            "nodeWS"
set_env "WEBHOOK_URL"         "http://192.168.6.186:5678/"
set_env "GENERIC_TIMEZONE"    "Europe/Omsk"
set_env "N8N_RUNNERS_ENABLED" "true"
set_env "N8N_RUNNERS_MODE"    "external"
set_env "N8N_RUNNERS_AUTH_TOKEN" "$KEYR"
set_env "SANDBOX_API_KEYS"              "$KEY1"
set_env "N8N_SANDBOX_SERVICE_API_KEY"   "$KEY1"
set_env "N8N_SANDBOX_SERVICE_URL"       "http://sandbox.internal:3200"
set_env "SANDBOX_RUNNER_API_KEYS"       "$KEY2"
set_env "SANDBOX_API_RUNNER_API_KEY"    "$KEY2"
set_env "SANDBOX_API_RUNNER_API_KEYS"   "$KEY2"
set_env "SANDBOX_RUNNER_REGISTRATION_TOKEN"     "$KEY3"
set_env "SANDBOX_API_RUNNER_REGISTRATION_TOKEN" "$KEY3"
set_env "N8N_INSTANCE_AI_SANDBOX_API_URL" "http://sandbox.internal:3200"
set_env "N8N_INSTANCE_AI_SANDBOX_API_KEY" "$KEY1"
set_env "SEARXNG_SECRET"      "$KEY4"

# ------------------------------------------------------------
# 2. searxng-settings.yml (если нет)
# ------------------------------------------------------------
if [ ! -f searxng-settings.yml ]; then
  cat > searxng-settings.yml <<'YAML'
use_default_settings: true
search:
  formats:
    - html
    - json
YAML
  log "создан searxng-settings.yml (минимальный, с форматом json)"
fi

# ------------------------------------------------------------
# 3. Проверка окружения
# ------------------------------------------------------------
command -v docker >/dev/null || { warn "docker не найден — установите docker.io"; exit 1; }
docker compose version >/dev/null 2>&1 || { warn "нет docker compose plugin"; exit 1; }

# ------------------------------------------------------------
# 4. Подъём стека
# ------------------------------------------------------------
#меняем расширение docker-compose 
mv docker-compose.xml docker-compose.yml

log "поднимаем стек: docker compose up -d"

docker compose up -d

# ------------------------------------------------------------
# 5. Ждём готовности раннера
# ------------------------------------------------------------
log "ждём готовности раннера (первый запуск — до ~3-5 минут)"
ready=0
for _ in $(seq 1 60); do
  if docker compose logs sandbox-runner-1 2>/dev/null | grep -q "sandbox image ready"; then
    ready=1
    log "раннер готов: sandbox image ready"
    break
  fi
  sleep 5
done
if [ "$ready" -ne 1 ]; then
  warn "раннер не сообщил о готовности за 5 минут — проверьте логи:"
  warn "  docker compose logs sandbox-runner-1 --tail 50"
fi

# ------------------------------------------------------------
# 6. Проверка и итоговая сводка
# ------------------------------------------------------------
echo
if curl -fsS http://localhost:3200/healthz >/dev/null 2>&1; then
  log "Sandbox API на хосте: OK (http://localhost:3200/healthz)"
else
  warn "Sandbox API не отвечает на localhost:3200 — проверьте порт 3200"
fi

SANDBOX_KEY="$(grep '^SANDBOX_API_KEYS=' "$ENV_FILE" | cut -d= -f2-)"
MODEL_URL="$(grep '^N8N_INSTANCE_AI_MODEL_URL=' "$ENV_FILE" | cut -d= -f2- || true)"
echo
log "Сводка:"
echo "  n8n UI:                http://192.168.6.186:5678/"
echo "  Sandbox API (стек):    http://sandbox.internal:3200"
echo "  Sandbox API (хост):    http://localhost:3200"
echo
echo "  В окне Assistant:"
echo "    Code sandbox -> URL:     http://sandbox.internal:3200"
echo "    Code sandbox -> API key: ${SANDBOX_KEY}"
if [ -n "${MODEL_URL:-}" ]; then
  echo
  echo "  Модель уже задана через env: ${MODEL_URL}"
else
  echo
  echo "  Модель Assistant (UI): Settings -> Assistant -> Connect a model"
  echo "    Base URL:  https://all.dev1c.tech/v1"
  echo "    API key:   ${SANDBOX_KEY}"
  echo "    Model:     qwen2.5:7b"
fi
echo
echo "  Логи при проблемах:"
echo "    docker compose logs -f sandbox-api sandbox-runner-1"
echo
log "Готово."
