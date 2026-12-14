#!/usr/bin/env bash

set -euo pipefail # Настройка bash

# Check arguments
if [[ $# -lt 1 || $# -gt 4 ]]; then
    echo "Usage: $0 <log_directory> [threshold] [max_size_mb] [backup_directory]"
    exit 1
fi

# Read arguments
LOG_DIR="$1"
THRESHOLD="${2:-70}"
MAX_SIZE_MB="${3:-1024}"
BACKUP_DIR="${4:-$HOME/backup}"

# Select compression algorithm
if [[ "${LAB1_MAX_COMPRESSION:-0}" == "1" ]]; then
    TAR_COMPRESSION_ARGS=(--use-compress-program="xz --format=lzma")
    ARCHIVE_EXTENSION="tar.lzma"
    COMPRESSION_NAME="LZMA"
    VERIFY_COMMAND="lzma"
else
    TAR_COMPRESSION_ARGS=(-z)
    ARCHIVE_EXTENSION="tar.gz"
    COMPRESSION_NAME="GZIP"
    VERIFY_COMMAND="gzip"
fi

# Check directory
if [[ ! -d "$LOG_DIR" ]]; then
    echo "Error: directory does not exist: $LOG_DIR"
    exit 1
fi

# Нормализация пути, после проверки сущ-ния
LOG_DIR=$(cd -- "$LOG_DIR" && pwd -P)

# Validate threshold
if [[ ! "$THRESHOLD" =~ ^[0-9]+$ ]] || (( THRESHOLD < 1 || THRESHOLD > 100 )); then
    echo "Error: threshold must be between 1 and 100"
    exit 1
fi

# Validate maximum size
if [[ ! "$MAX_SIZE_MB" =~ ^[0-9]+$ ]] || (( MAX_SIZE_MB < 1 )); then
    echo "Error: maximum size must be a positive integer"
    exit 1
fi

# Calculate directory size in bytes
LOG_SIZE_BYTES=$(du -sb -- "$LOG_DIR" | cut -f1)

# Convert maximum size from MB to bytes
MAX_SIZE_BYTES=$((MAX_SIZE_MB * 1024 * 1024))

# Calculate usage percentage
USAGE=$(awk -v used="$LOG_SIZE_BYTES" -v max="$MAX_SIZE_BYTES" \
    'BEGIN { printf "%.2f", used * 100 / max }')

echo "Directory: $LOG_DIR"
echo "Current size: $LOG_SIZE_BYTES bytes"
echo "Maximum size: $MAX_SIZE_MB MB"
echo "Usage: $USAGE%"
echo "Threshold: ${THRESHOLD}%"
echo "Backup directory: $BACKUP_DIR"

# Проверка на превышение порога
if (( LOG_SIZE_BYTES * 100 > MAX_SIZE_BYTES * THRESHOLD )); then
    echo "Warning: directory usage exceeds the threshold!"

    # Calculate how much space must be freed
    TARGET_SIZE_BYTES=$((MAX_SIZE_BYTES * THRESHOLD / 100))
    NEEDED_BYTES=$((LOG_SIZE_BYTES - TARGET_SIZE_BYTES))

    echo "Target size: $TARGET_SIZE_BYTES bytes"
    echo "Space to free: $NEEDED_BYTES bytes"

    # Find files and sort them from oldest to newest
    mapfile -d '' -t OLDEST_FILES < <(
        find "$LOG_DIR" -type f -printf '%T@ %p\0' |
        sort -z -n |
        while IFS= read -r -d '' entry; do
            printf '%s\0' "${entry#* }"
        done
    )

    # Select the oldest files until enough space is accumulated
    SELECTED_FILES=()
    FREED_BYTES=0

    for file in "${OLDEST_FILES[@]}"; do
        FILE_SIZE=$(stat -c '%s' -- "$file")

        SELECTED_FILES+=("$file")
        FREED_BYTES=$((FREED_BYTES + FILE_SIZE))

        if (( FREED_BYTES >= NEEDED_BYTES )); then
            break
        fi
    done

    echo ""
    echo "Files selected for archiving:"

    for file in "${SELECTED_FILES[@]}"; do
        printf '  %q\n' "$file"
    done

    echo ""
    echo "Selected files size: $FREED_BYTES bytes"

    ###
    if (( FREED_BYTES < NEEDED_BYTES )); then
        echo "Warning: all available files are insufficient to reach the target."
    else
        echo "Enough files selected to reach the target."

        # Create backup directory if it does not exist
        mkdir -p -- "$BACKUP_DIR"

        # Generate a unique archive name
        ARCHIVE_PATH=$(mktemp --tmpdir="$BACKUP_DIR" \
            --suffix=".$ARCHIVE_EXTENSION" \
            "logs-$(date +%Y%m%d-%H%M%S)-XXXXXX")

        echo ""
        echo "Creating archive: $ARCHIVE_PATH"

        # Create compressed archive
        RELATIVE_FILES=()

        for file in "${SELECTED_FILES[@]}"; do
            RELATIVE_FILES+=("${file#"$LOG_DIR"/}")
        done

        if tar -c "${TAR_COMPRESSION_ARGS[@]}" -f "$ARCHIVE_PATH" \
                -C "$LOG_DIR" -- "${RELATIVE_FILES[@]}"; then
            echo "Archive created successfully."
        else
            echo "Error: archive creation failed."
            rm -f -- "$ARCHIVE_PATH"
            exit 1
        fi

        if "$VERIFY_COMMAND" -t "$ARCHIVE_PATH" &&
            tar -t "${TAR_COMPRESSION_ARGS[@]}" -f "$ARCHIVE_PATH" > /dev/null; then
            echo "Archive integrity verified."
        else
            echo "Error: archive verification failed."
            rm -f -- "$ARCHIVE_PATH"
            exit 1
        fi

        # Remove original files only after successful verification
        echo "Removing original files..."

        rm -- "${SELECTED_FILES[@]}"

        echo "Original files removed successfully."
        echo "Backup saved to: $ARCHIVE_PATH"
    fi
else
    echo "Directory usage is within the threshold."
fi