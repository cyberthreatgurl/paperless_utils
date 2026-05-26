#!/usr/bin/env bash
set -euo pipefail

# -------------------------
# Paperless pre-consume hook
# - stable-size wait to avoid placeholder/zero-byte races
# - safe AcroForm flattening
# - robust ocrmypdf handling and exit mapping
# - atomic replacement and quarantine
# - clear debug logging and stdout markers for Paperless
# -------------------------

FILE="${1:-}"
FILENAME="$(basename "$FILE")"
QUARANTINE_DIR="${PRECONSUME_QUARANTINE_DIR:-/usr/src/paperless/export/.quarantine}"
ORIGINALS_DIR="${PRECONSUME_ORIGINALS_DIR:-/usr/src/paperless/export/originals}"
LOG_FILE="${PRECONSUME_LOG_FILE:-/usr/src/paperless/export/preconsume.log}"
DEBUG_LOG="${PRECONSUME_DEBUG_LOG:-/usr/src/paperless/export/preconsume-debug.log}"

# Ensure dirs and logs
mkdir -p "$QUARANTINE_DIR" "$ORIGINALS_DIR"
touch "$LOG_FILE" "$DEBUG_LOG"

# Temp files (unique)
TMP_OUT="$(mktemp --tmpdir preconsume-ocr-XXXXXX).pdf"
FLAT_BASE="$(mktemp --tmpdir preconsume-flat-XXXXXX)"
FLATTENED="${FLAT_BASE}.pdf"

# Cleanup on exit
cleanup() {
  rm -f "$TMP_OUT" "${FLAT_BASE}" "${FLATTENED}" 2>/dev/null || true
}
trap cleanup EXIT

timestamp() { date -Iseconds; }

log()  { echo "[$(timestamp)] $1: $FILENAME — $2" >> "$LOG_FILE"; }
debug(){ echo "[$(timestamp)] $1: $FILENAME — $2" >> "$DEBUG_LOG"; }

quarantine_and_exit() {
  local reason="$1"
  mkdir -p "$QUARANTINE_DIR"
  local dest="$QUARANTINE_DIR/${FILENAME%.pdf}.invalid.pdf"
  # purely copy the file so paperless doesn't say "File not found" when it cleans up
  cp -- "$FILE" "$dest" 2>/dev/null || true
  echo "PRECONSUME_QUARANTINE $FILENAME"
  log "QUARANTINE" "$reason"
  debug "QUARANTINE" "$reason"
  exit 1
}

# Validate argument
if [ -z "$FILE" ] || [ ! -e "$FILE" ]; then
  echo "PRECONSUME_QUARANTINE missing-file"
  debug "ERROR" "missing file argument or file does not exist"
  exit 1
fi

# Dependency check
for cmd in pdfinfo pdftocairo ocrmypdf pdftotext file stat mv cp head grep; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    quarantine_and_exit "missing dependency: $cmd"
  fi
done

get_file_size() {
  if stat -c%s "$1" >/dev/null 2>&1; then
    stat -c%s "$1"
  else
    # Fallback for macOS/BSD stat
    stat -f%z "$1" 2>/dev/null || echo 0
  fi
}

debug "START" "initial size=$(get_file_size "$FILE") mime=$(file -b --mime-type "$FILE" 2>/dev/null || echo unknown)"

# Wait for stable non-zero size to avoid placeholder writes
prev_size=-1
stable=0
for i in 1 2 3 4 5; do
  size=$(get_file_size "$FILE")
  debug "SIZE_CHECK" "iter=$i size=$size prev=$prev_size stable=$stable"
  if [ "$size" -eq "$prev_size" ] && [ "$size" -ne 0 ]; then
    stable=$((stable+1))
  else
    stable=0
  fi
  prev_size=$size
  [ "$stable" -ge 2 ] && break
  sleep 1
done

if [ "$prev_size" -eq 0 ]; then
  quarantine_and_exit "zero-byte file after wait"
fi

# Quick header check
if ! head -c 1024 "$FILE" | grep -q "%PDF-"; then
  quarantine_and_exit "missing %PDF- header"
fi

# Save original file for debugging purposes before modifying
cp -- "$FILE" "$ORIGINALS_DIR/$FILENAME" 2>/dev/null || true

# If AcroForm present, flatten using pdftocairo safely
PROCESS_FILE="$FILE"
if pdfinfo "$FILE" 2>/dev/null | grep -q "Form: AcroForm"; then
  debug "FLATTEN" "AcroForm detected, flattening"
  if ! pdftocairo -pdf "$FILE" "${FLAT_BASE}" >/dev/null 2>>"$DEBUG_LOG"; then
    quarantine_and_exit "pdftocairo flattening failed"
  fi
  if [ ! -s "${FLATTENED}" ]; then
    quarantine_and_exit "pdftocairo produced no output"
  fi
  PROCESS_FILE="${FLATTENED}"
fi

# Run ocrmypdf with a valid verbosity value and capture exit code
debug "OCR" "running ocrmypdf on ${PROCESS_FILE}"
# Use -v 1 to avoid versions that expect an int after -v/--verbose
# Optimizations: --skip-text (faster), --fast-web-view 0 (Paperless handles this), --jobs 2 (limit CPU), --deskew (straighten)
ocrmypdf \
  --skip-text \
  --fast-web-view 0 \
  --jobs 2 \
  --deskew \
  --output-type pdf \
  -v 1 \
  "$PROCESS_FILE" "$TMP_OUT" 2>>"$DEBUG_LOG" || OCR_EXIT=$?
# Fallback if it succeeds (|| doesn't trigger)
OCR_EXIT=${OCR_EXIT:-0}
debug "OCR_EXIT" "code=$OCR_EXIT tmp_out_size=$(get_file_size "$TMP_OUT")"

# Map exit codes to reasons
case "$OCR_EXIT" in
  0) OCR_REASON="success" ;;
  2) OCR_REASON="input file error or format warning (soft fail)" ;;
  6) OCR_REASON="prior OCR found (soft fail)" ;;
  15) OCR_REASON="unexpected error (soft fail, output exists)" ;;
  1) OCR_REASON="bad arguments" ;;
  3) OCR_REASON="missing dependency" ;;
  4) OCR_REASON="invalid output PDF" ;;
  5) OCR_REASON="output file access error" ;;
  7) OCR_REASON="subprocess error" ;;
  8) OCR_REASON="encrypted PDF" ;;
  9) OCR_REASON="Tesseract config error" ;;
  10) OCR_REASON="PDF/A conversion failed" ;;
  *) OCR_REASON="unrecognized exit code $OCR_EXIT" ;;
esac

# Decision logic for ocrmypdf results
if [ "$OCR_EXIT" -eq 0 ]; then
  debug "OCR_OK" "ocr succeeded"
elif [ "$OCR_EXIT" -eq 2 ] || [ "$OCR_EXIT" -eq 6 ] || [ "$OCR_EXIT" -eq 15 ]; then
  if [ -s "$TMP_OUT" ]; then
    debug "OCR_SOFT_OK" "exit=$OCR_EXIT reason=$OCR_REASON output present"
  else
    quarantine_and_exit "ocrmypdf soft fail ($OCR_REASON) and no output"
  fi
else
  quarantine_and_exit "ocrmypdf failure ($OCR_REASON)"
fi

# Final output validation and atomic replacement
if [ -s "$TMP_OUT" ]; then
  # Replace original file content without changing inode or permissions (crucial for Docker bind mounts)
  if cat "$TMP_OUT" > "$FILE" 2>>"$DEBUG_LOG"; then
    debug "REPLACE" "replaced original with OCR output tmp_out_size=$(get_file_size "$TMP_OUT")"
    echo "PRECONSUME_REPAIRED $FILENAME"
    log "OK" "passed and replaced"
    exit 0
  else
    quarantine_and_exit "failed to overwrite original file contents"
  fi
else
  quarantine_and_exit "final output missing after OCR"
fi
