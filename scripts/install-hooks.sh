#!/bin/sh
# Ставит pre-commit хук, который не пропускает ключи Telegram API в коммит.
set -e
cd "$(git rev-parse --show-toplevel)"
cp scripts/pre-commit .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
echo "Хук установлен: .git/hooks/pre-commit"
