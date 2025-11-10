#!/usr/bin/env bash
# Generic Multi-File Downloader (mapping file: <URL> <target_dir>)
# Usage: ./downloadMappedJar.sh <mapping_file> [--parallel] [--force]

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <mapping_file> [--parallel] [--force]"
  exit 1
fi

MAPPING_FILE="$1"
shift || true

PARALLEL_MODE=false
FORCE_MODE=false
MAX_JOBS=5

for arg in "$@"; do
  case "$arg" in
    --parallel) PARALLEL_MODE=true ;;
    --force) FORCE_MODE=true ;;
    *) echo "$(date +"%F %T") - Unknown option: $arg" ;;
  esac
done

if [ ! -f "$MAPPING_FILE" ]; then
  echo "$(date +"%F %T") - Mapping file not found: $MAPPING_FILE"
  exit 1
fi

TIMESTAMP=$(date +"%F_%H-%M-%S")
LOG_FILE="./download_log_$TIMESTAMP.txt"

# Logging helper: timestamp + append to log
log_action() {
  local msg="$1"
  local line="$(date +"%F %T") - $msg"
  echo "$line" | tee -a "$LOG_FILE"
}

# choose downloader
if command -v curl >/dev/null 2>&1; then
  DOWNLOADER="curl"
elif command -v wget >/dev/null 2>&1; then
  DOWNLOADER="wget"
else
  log_action "ERROR: Neither curl nor wget found. Please install one."
  exit 1
fi

log_action "Starting mapped downloads"
log_action "Downloader: $DOWNLOADER"
$PARALLEL_MODE && log_action "Parallel mode enabled (max $MAX_JOBS)"
$FORCE_MODE && log_action "Force mode enabled (will overwrite existing files)"

download_mapped_file() {
  local FILE_URL="$1"
  local TARGET_DIR="$2"
  local FILE_NAME
  FILE_NAME=$(basename "$FILE_URL")
  local TARGET_PATH="$TARGET_DIR/$FILE_NAME"

  mkdir -p "$TARGET_DIR"

  if [ -f "$TARGET_PATH" ] && [ "$FORCE_MODE" = false ]; then
    log_action "Skipped (exists): $TARGET_PATH"
    return 0
  fi

  log_action "Downloading: $FILE_URL -> $TARGET_DIR"

  if [ "$DOWNLOADER" = "curl" ]; then
    if ! curl -s -L -o "$TARGET_PATH" "$FILE_URL" >>"$LOG_FILE" 2>&1; then
      log_action "Failed download: $FILE_URL"
      return 1
    fi
  else
    if ! wget -q -O "$TARGET_PATH" "$FILE_URL" >>"$LOG_FILE" 2>&1; then
      log_action "Failed download: $FILE_URL"
      return 1
    fi
  fi

  if [ -f "$TARGET_PATH" ]; then
    log_action "Success: $TARGET_PATH"
    return 0
  else
    log_action "Failed: $FILE_URL"
    return 1
  fi
}

# sanitize mapping: ignore lines that look like shell commands (sudo, chmod, chown) + skip blank/comment lines
filtered_lines() {
  grep -vE '^\s*($|#|sudo|chmod|chown)' "$MAPPING_FILE" || true
}

if [ "$PARALLEL_MODE" = true ]; then
  log_action "Running downloads in parallel (max $MAX_JOBS)"

  # Launch jobs with simple job slot control
  while IFS= read -r line; do
    # skip empty/comment lines
    [[ -z "$line" ]] && continue
    FILE_URL=$(echo "$line" | awk '{print $1}')
    TARGET_DIR=$(echo "$line" | awk '{print $2}')
    [ -z "$FILE_URL" ] || [ -z "$TARGET_DIR" ] && continue

    # wait for a free slot if necessary
    while [ "$(jobs -rp | wc -l)" -ge "$MAX_JOBS" ]; do
      sleep 0.1
    done

    # run in background
    (
      download_mapped_file "$FILE_URL" "$TARGET_DIR"
    ) &

  done < <(filtered_lines)

  # wait for all background jobs
  wait
else
  # sequential mode
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    FILE_URL=$(echo "$line" | awk '{print $1}')
    TARGET_DIR=$(echo "$line" | awk '{print $2}')
    [ -z "$FILE_URL" ] || [ -z "$TARGET_DIR" ] && continue
    download_mapped_file "$FILE_URL" "$TARGET_DIR"
  done < <(filtered_lines)
fi

TARGET_BASE=$(awk '{print $2}' "$MAPPING_FILE" | head -1)
log_action ="Target base:$TARGET_BASE"
sudo chown -R svc_automate:svc_bamboogroup "$TARGET_BASE"
sudo chmod -R 775 "$TARGET_BASE"
log_action "🔧 Permissions applied under: $TARGET_BASE"

log_action "All downloads complete. Log saved at: $LOG_FILE"
