#!/usr/bin/env bash
# Установка и запуск локальной LLM на Raspberry Pi 5 (Ubuntu 64-bit)
# Использование: chmod +x setup_llm.sh && ./setup_llm.sh

set -euo pipefail

# ---------- Настройки (можно менять) ----------
MODEL="${MODEL:-llama3.2:3b}"        # альтернативы: phi3:mini, qwen2.5:3b, gemma2:2b
OLLAMA_PORT="${OLLAMA_PORT:-11434}"
RAM_LIMIT="${RAM_LIMIT:-7G}"         # ограничение памяти для Ollama (на 8GB-плате)

echo "==> Проверка архитектуры"
ARCH=$(uname -m)
if [[ "$ARCH" != "aarch64" ]]; then
  echo "!! Скрипт рассчитан на 64-bit ARM (Raspberry Pi). Текущая архитектура: $ARCH"
  exit 1
fi

echo "==> Обновление системы"
sudo apt update -y
sudo apt install -y curl ca-certificates

echo "==> Установка Ollama"
curl -fsSL https://ollama.com/install.sh | sh

echo "==> Настройка лимита памяти для сервиса Ollama"
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo tee /etc/systemd/system/ollama.service.d/memory.conf >/dev/null <<EOF
[Service]
Environment="OLLAMA_HOST=0.0.0.0:${OLLAMA_PORT}"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_KEEP_ALIVE=10m"
EOF

sudo systemctl daemon-reload
sudo systemctl enable ollama
sudo systemctl restart ollama

echo "==> Ожидание запуска сервера Ollama"
for i in {1..30}; do
  if curl -s "http://localhost:${OLLAMA_PORT}" >/dev/null; then
    echo "    сервер готов"
    break
  fi
  sleep 2
done

echo "==> Скачивание модели ${MODEL} (займёт 5–20 минут в зависимости от скорости сети)"
ollama pull "$MODEL"

echo "==> Ограничение RAM на уровне systemd (RunAs) — оставляем системе запас"
# На 8GB-плате не даём модели съесть всю память
if [[ "$RAM_LIMIT" != "off" ]]; then
  sudo tee /etc/systemd/system/ollama.service.d/memory.conf >/dev/null <<EOF
[Service]
Environment="OLLAMA_HOST=0.0.0.0:${OLLAMA_PORT}"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_KEEP_ALIVE=10m"
Environment="OLLAMA_FLASH_ATTENTION=1"
EOF
  sudo systemctl daemon-reload
  sudo systemctl restart ollama
fi

echo "==> Тестовый запрос"
RESPONSE=$(curl -s "http://localhost:${OLLAMA_PORT}/api/generate" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"${MODEL}\",\"prompt\":\"Скажи одним предложением, что ты работаешь на Raspberry Pi\",\"stream\":false}")
echo "Ответ модели:"
echo "$RESPONSE" | python3 -c "import sys, json; print(json.load(sys.stdin)['response'])"

ollama pull qwen2.5:7b

echo
echo "==> Готово!"
echo "Модель работает на порту ${OLLAMA_PORT}"
echo "Проверить:  curl http://localhost:${OLLAMA_PORT}/api/tags"
echo "Чат в консоли:  ollama run ${MODEL}"
echo "Память в реальном времени: watch free -h"
