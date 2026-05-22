#!/usr/bin/env bash
set -euo pipefail

# This script recursively searches a source folder for PDFs
# and copies them to a destination folder. If a duplicate
# filename is found, it appends a random 3-digit number.

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <source_folder> <destination_folder>"
    echo "Example: $0 /path/to/archive /usr/src/paperless/consume"
    exit 1
fi

SRC_DIR="$1"
DEST_DIR="$2"

if [ ! -d "$SRC_DIR" ]; then
    echo "Error: Source directory '$SRC_DIR' does not exist."
    exit 1
fi

if [ ! -d "$DEST_DIR" ]; then
    echo "Error: Destination directory '$DEST_DIR' does not exist."
    exit 1
fi

echo "Scanning '$SRC_DIR' for PDF files..."

# Read files into an array (compatible with macOS Bash 3.2)
pdf_files=()
while IFS= read -r -d '' file; do
    pdf_files+=("$file")
done < <(find "$SRC_DIR" -type f -iname "*.pdf" -print0)
total_files=${#pdf_files[@]}

if [ "$total_files" -eq 0 ]; then
    echo "No PDF files found in '$SRC_DIR'."
    exit 0
fi

# Determine appropriate stat command flag for macOS vs Linux
if stat -c%s . >/dev/null 2>&1; then
    STAT_CMD="stat -c%s"
else
    STAT_CMD="stat -f%z"
fi

echo "Calculating total size..."
total_size_bytes=0
for f in "${pdf_files[@]}"; do
    sz=$($STAT_CMD "$f" 2>/dev/null || echo 0)
    total_size_bytes=$((total_size_bytes + sz))
done

# Calculate size in GB (using awk for floating point math)
total_gb=$(awk "BEGIN {printf \"%.2f\", $total_size_bytes / 1024 / 1024 / 1024}")

echo "Found $total_files PDF files totaling ${total_gb} GB."
echo "Starting import..."

count=0
for file in "${pdf_files[@]}"; do
    filename=$(basename "$file")
    base="${filename%.*}"
    # Capture the actual extension to preserve case
    ext="${filename##*.}"

    target="$DEST_DIR/$filename"

    # Handle duplicate filenames in the destination folder
    while [ -e "$target" ]; do
        # Generate a random 3-digit number (000-999)
        rand=$(printf "%03d" $((RANDOM % 1000)))
        target="$DEST_DIR/${base}-${rand}.${ext}"
    done

    # COPY the file (using 'cat' instead of 'cp' to avoid macOS extended attribute errors across filesystems)
    cat "$file" > "$target"
    
    count=$((count + 1))
    
    # Progress bar logic
    percent=$((count * 100 / total_files))
    completed=$((percent / 2)) # 50 chars wide
    remaining=$((50 - completed))
    
    # Draw progress bar
    bar=$(printf "%${completed}s" | tr ' ' '#')
    spaces=$(printf "%${remaining}s" | tr ' ' '-')
    printf "\r[%s%s] %d%% (%d/%d)" "${bar}" "${spaces}" "$percent" "$count" "$total_files"
done

echo
echo "Done! Processed $count PDF files."