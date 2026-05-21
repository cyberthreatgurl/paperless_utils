# Paperless-ngx Pre-Consume Debugger

This repository contains a local debugging environment for testing and developing your Paperless-ngx `pre-consume.sh` scripts. It simulates the Paperless-ngx environment, intercepts outputs, and safely tests your PDF modifications on a copy of your files without destroying the originals.

## Prerequisites

Since Paperless-ngx runs in a Docker container that has many document-processing utilities pre-installed, you must install these dependencies on your local macOS machine to test the script successfully.

### System Dependencies (Homebrew)

You will need the `poppler` library (which includes `pdfinfo`, `pdftocairo`, and `pdftotext`), the `tesseract` OCR engine, and `ocrmypdf`. Additionally, `jbig2enc` and `pngquant` are highly recommended to allow `ocrmypdf` to properly optimize image and file sizes.

Run the following command to install them via Homebrew:

```bash
brew install poppler tesseract ocrmypdf jbig2enc pngquant
```

### Python Dependencies (pip)

The `debug_pre_consume.py` script is written using only Python 3 Standard Library modules (`os`, `sys`, `subprocess`, `argparse`, `shutil`, `tempfile`). 

**No external `pip` packages are required** to run the debugger script itself. 

*(Note: While `ocrmypdf` can technically be installed via `pip install ocrmypdf`, using `brew` on macOS is highly recommended because it automatically handles complex system dependencies like Ghostscript and Tesseract).*

## How It Works

When you run the debugger, it performs the following safety measures:
1. It creates a **temporary copy** of your target PDF so your original file is never accidentally damaged, flattened, or replaced during testing.
2. It sets up mock environment variables (`PRECONSUME_QUARANTINE_DIR`, etc.) to mimic Paperless.
3. It captures the exact exit code, `stdout`, and `stderr` so you can see exactly why a script might be failing in Paperless.
4. It places generated logs (`preconsume.log`, `preconsume-debug.log`), quarantines, and originals into a local `export/` folder.

## Usage

Run the Python wrapper script, pointing it to a test PDF document.

**Basic Usage:**
```bash
python3 debug_pre_consume.py ./path/to/your_document.pdf
```

**Specifying a custom shell script:**
If your Bash script has a different name or path, you can specify it using `--script`:
```bash
python3 debug_pre_consume.py ./path/to/your_document.pdf --script ./pre-consume.sh
```

## Viewing Logs & Outputs

After running the script, check the local directory for the simulated Paperless file structure:
* `export/originals/` - A safe copy of the document immediately before OCR/flattening.
* `export/.quarantine/` - Where the document goes if the script fails or encounters an invalid PDF.
* `export/preconsume.log` - Standard Paperless log outputs.
* `export/preconsume-debug.log` - Verbose debugging outputs.
