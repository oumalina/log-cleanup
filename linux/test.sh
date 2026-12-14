#!/usr/bin/env bash
set -euo pipefail

# Find the directory containing this script
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
CLEANUP_SCRIPT="$SCRIPT_DIR/cleanup.sh"

# Check required utilities
for command in truncate tar lzma; do
    if ! command -v "$command" > /dev/null 2>&1; then
        echo "Error: required command '$command' is not installed."
        exit 1
    fi
done

if [[ ! -x "$CLEANUP_SCRIPT" ]]; then
    echo "Error: cleanup.sh not found or not executable."
    exit 1
fi

# Create temporary workspace
TEST_DIR=$(mktemp -d)
trap 'rm -rf -- "$TEST_DIR"' EXIT

PASSED=0
FAILED=0

# Print test result
pass() {
    echo "[PASS] $1"
    ((PASSED += 1))
}

fail() {
    echo "[FAIL] $1"
    ((FAILED += 1))
}

# Create a file of the specified logical size
create_file() {
    truncate -s "$2" "$1"
}

# Count files in a directory
count_files() {
    find "$1" -type f | wc -l
}

echo "================================"
echo "       LOG CLEANUP TESTS"
echo "================================"

# TEST 1: Directory usage is below threshold
echo
echo "Test 1: Usage below threshold"

LOG="$TEST_DIR/test1/log"
BACKUP="$TEST_DIR/test1/backup"
mkdir -p "$LOG" "$BACKUP"

create_file "$LOG/data.log" 512M

if "$CLEANUP_SCRIPT" "$LOG" 70 1024 "$BACKUP" > /dev/null &&
   [[ -f "$LOG/data.log" ]] &&
   [[ $(count_files "$BACKUP") -eq 0 ]]; then
    pass "No archive created when usage is below threshold"
else
    fail "Unexpected changes when usage is below threshold"
fi

# TEST 2: Directory usage exceeds threshold
echo
echo "Test 2: Usage above threshold"

LOG="$TEST_DIR/test2/log"
BACKUP="$TEST_DIR/test2/backup"
mkdir -p "$LOG" "$BACKUP"

create_file "$LOG/data.log" 512M

if "$CLEANUP_SCRIPT" "$LOG" 70 600 "$BACKUP" > /dev/null; then
    ARCHIVE=$(find "$BACKUP" -type f -name '*.tar.gz' -print -quit)

    if [[ -n "$ARCHIVE" ]] &&
       [[ ! -f "$LOG/data.log" ]] &&
       tar -tzf "$ARCHIVE" | grep -Fxq "data.log"; then
        pass "Old file archived and original removed"
    else
        fail "Archive missing, incorrect, or original file still exists"
    fi
else
    fail "Cleanup script returned an error"
fi

# TEST 3: Oldest files are selected first
echo
echo "Test 3: Oldest files selection"

LOG="$TEST_DIR/test3/log"
BACKUP="$TEST_DIR/test3/backup"
mkdir -p "$LOG" "$BACKUP"

create_file "$LOG/old.log" 128M
create_file "$LOG/middle.log" 192M
create_file "$LOG/new.log" 192M

touch -d "3 days ago" "$LOG/old.log"
touch -d "2 days ago" "$LOG/middle.log"
touch -d "1 day ago" "$LOG/new.log"

if "$CLEANUP_SCRIPT" "$LOG" 70 600 "$BACKUP" > /dev/null; then
    ARCHIVE=$(find "$BACKUP" -type f -name '*.tar.gz' -print -quit)

    if [[ -n "$ARCHIVE" ]] &&
       tar -tzf "$ARCHIVE" | grep -Fxq "old.log" &&
       ! tar -tzf "$ARCHIVE" | grep -Fxq "middle.log" &&
       [[ -f "$LOG/middle.log" ]] &&
       [[ -f "$LOG/new.log" ]] &&
       [[ ! -f "$LOG/old.log" ]]; then
        pass "Only the oldest file was archived"
    else
        fail "Files were not selected in modification-date order"
    fi
else
    fail "Cleanup script returned an error"
fi

# TEST 4: Invalid threshold
echo
echo "Test 4: Invalid threshold"

LOG="$TEST_DIR/test4/log"
BACKUP="$TEST_DIR/test4/backup"
mkdir -p "$LOG" "$BACKUP"

create_file "$LOG/data.log" 512M

if "$CLEANUP_SCRIPT" "$LOG" 101 600 "$BACKUP" > /dev/null 2>&1; then
    fail "Invalid threshold was accepted"
elif [[ -f "$LOG/data.log" ]] && [[ $(count_files "$BACKUP") -eq 0 ]]; then
    pass "Invalid threshold rejected without changing files"
else
    fail "Files were changed despite invalid arguments"
fi

# TEST 5: LZMA compression
echo
echo "Test 5: LZMA compression"

LOG="$TEST_DIR/test5/log"; BACKUP="$TEST_DIR/test5/backup"
mkdir -p "$LOG" "$BACKUP"
create_file "$LOG/data.log" 512M

if LAB1_MAX_COMPRESSION=1 "$CLEANUP_SCRIPT" "$LOG" 70 600 "$BACKUP" > /dev/null; then
    ARCHIVE=$(find "$BACKUP" -type f -name '*.tar.lzma' -print -quit)

    if [[ -n "$ARCHIVE" ]] &&
       lzma -t "$ARCHIVE" &&
       tar -t --use-compress-program="xz --format=lzma" \
           -f "$ARCHIVE" | grep -Fxq "data.log" &&
       [[ ! -f "$LOG/data.log" ]]; then
        pass "LZMA archive created and verified"
    else
        fail "LZMA archive missing or invalid"
    fi
else
    fail "LZMA compression failed"
fi

# Summary
echo
echo "================================"
echo "             SUMMARY"
echo "================================"
echo "Passed: $PASSED"
echo "Failed: $FAILED"

if (( FAILED > 0 )); then
    exit 1
fi

echo "All tests passed!"