#!/bin/bash

# Usage:
#   ./delete.sh jarMapping.txt /backup/base/dir [--dry-run]
#
# jarMapping.txt Format:
#   jarName.jar /path/one,/path/two,/path/three

mapping_file="$1"
backup_base_dir="$2"
dry_run="$3"

if [ $# -lt 2 ]; then
  echo "Usage: $0 <jar_mapping.txt> <backup_base_directory> [--dry-run]"
  exit 1
fi

timestamp=$(date +"%Y-%m-%d_%H-%M-%S")
backup_directory="$backup_base_dir/Backup_$timestamp"

mkdir -p "$backup_directory"
log_file="$backup_directory/deletion_log.txt"

log_action() {
  echo "$1" | tee -a "$log_file"
}

dos2unix "$mapping_file" >/dev/null 2>&1 || true

declare -a found_list

echo "🔍 Running validation scan..."
echo

while IFS=' ' read -r jar_name path_list; do
  [ -z "$jar_name" ] && continue

  IFS=',' read -ra paths <<< "$path_list"

  for path in "${paths[@]}"; do
    if [ ! -d "$path" ]; then
      echo "⚠️  Path does not exist: $path"
      continue
    fi

    while IFS= read -r jar_path; do
      if [ -f "$jar_path" ]; then
        echo "✔️ Found: $jar_path"
        found_list+=("$jar_path|$path|$jar_name")
      fi
    done < <(find "$path" -type f -name "$jar_name" 2>/dev/null)

  done
done < "$mapping_file"

echo
if [ ${#found_list[@]} -eq 0 ]; then
  echo "⚠️ No matching JARs found. Exiting."
  exit 0
fi

echo "-------------------------------------"
echo "📝 Summary of files that will be deleted:"
printf "%s\n" "${found_list[@]}" | sed 's/|/ → /g'
echo "-------------------------------------"
echo

if [ "$dry_run" == "--dry-run" ]; then
  echo "✅ Dry run complete. No files were deleted."
  exit 0
fi

read -p "❗ Do you want to proceed with deletion? (y/N): " ans
case "$ans" in
  y|Y) echo "Proceeding...";;
  *) echo "Cancelled."; exit 0;;
esac

deleted_count=0

for entry in "${found_list[@]}"; do
  jar_path="${entry%%|*}"
  rest="${entry#*|}"
  path="${rest%%|*}"
  jar_name="${rest#*|}"

  relative_path="${jar_path#$path/}"
  relative_dir=$(dirname "$relative_path")
  backup_path="$backup_directory/$relative_dir"

  mkdir -p "$backup_path"
  cp -p "$jar_path" "$backup_path/"
  log_action "📂 Backed up: $jar_path → $backup_path/$jar_name"

  rm -f "$jar_path"
  log_action "🗑️ Deleted: $jar_path"
  ((deleted_count++))
done

log_action "✅ Total deleted after backup: $deleted_count"
log_action "📝 Log file created at: $log_file"

echo "✅ Done!"
