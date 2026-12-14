#!/usr/bin/env bash

set -euo pipefail # Настройки bash

# Проверяем количество аргументов
if [[ $# -lt 1 || $# -gt 3 ]]; then
    echo "Usage: $0 <log_directory> [threshold] [backup_directory]"
    exit 1
fi

# Получаем аргументы
LOG_DIR="$1"
THRESHOLD="${2:-70}"
BACKUP_DIR="${3:-$HOME/backup}"

# Проверяем существование папки
if [[ ! -d "$LOG_DIR" ]]; then
    echo "Error: directory does not exist: $LOG_DIR"
    exit 1
fi

# Проверяем корректность порога
if [[ ! "$THRESHOLD" =~ ^[0-9]+$ ]] || (( THRESHOLD < 1 || THRESHOLD > 100 )); then
    echo "Error: threshold must be an integer between 1 and 100"
    exit 1
fi

# Получаем процент использования файловой системы
USAGE=$(df -P -- "$LOG_DIR" | awk 'NR == 2 {gsub(/%/, "", $5); print $5}')

echo "Directory: $LOG_DIR"
echo "Filesystem usage: ${USAGE}%"
echo "Threshold: ${THRESHOLD}%"
echo "Backup directory: $BACKUP_DIR"

if (( USAGE > THRESHOLD )); then
    echo "Warning: filesystem usage exceeds the threshold!"
else
    echo "Filesystem usage is within the threshold."
fi