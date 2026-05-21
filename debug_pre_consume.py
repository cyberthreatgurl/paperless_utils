#!/usr/bin/env python3
import sys
import subprocess
import argparse
import os
import shutil
import tempfile

def debug_pre_consume(script_path, pdf_path):
    if not os.path.exists(script_path):
        print(f"[-] Error: Script not found at {script_path}")
        sys.exit(1)
    if not os.path.exists(pdf_path):
        print(f"[-] Error: PDF not found at {pdf_path}")
        sys.exit(1)

    # Create a temporary copy to avoid destroying the original file
    temp_dir = tempfile.mkdtemp(prefix="paperless_debug_")
    temp_pdf_path = os.path.join(temp_dir, os.path.basename(pdf_path))
    shutil.copy2(pdf_path, temp_pdf_path)

    print("==========================================")
    print(" PAPERLESS PRE-CONSUME DEBUGGER")
    print("==========================================")
    print(f"Script:   {script_path}")
    print(f"Original: {pdf_path}")
    print(f"Testing:  {temp_pdf_path}")
    print("==========================================\n")
    
    # Paperless passes the document path as the first argument.
    # We pass the temporary copy.
    command = [script_path, temp_pdf_path]
    
    # Simulate Paperless-ngx environment variables just in case
    env = os.environ.copy()
    env['DOCUMENT_SOURCE_PATH'] = temp_pdf_path
    
    # Override paths for local testing
    env['PRECONSUME_QUARANTINE_DIR'] = 'export/.quarantine'
    env['PRECONSUME_ORIGINALS_DIR'] = 'export/originals'
    env['PRECONSUME_LOG_FILE'] = 'export/preconsume.log'
    env['PRECONSUME_DEBUG_LOG'] = 'export/preconsume-debug.log'
    
    os.makedirs('export/.quarantine', exist_ok=True)
    os.makedirs('export/originals', exist_ok=True)
    
    # Clear old debug logs before running
    if os.path.exists('export/preconsume.log'):
        os.remove('export/preconsume.log')
    if os.path.exists('export/preconsume-debug.log'):
        os.remove('export/preconsume-debug.log')

    try:
        print(f"Executing: {' '.join(command)}\n")
        
        # Run the command and capture output
        result = subprocess.run(
            command,
            capture_output=True,
            text=True,
            env=env
        )
        
        print("--- Standard Output (stdout) ---")
        print(result.stdout if result.stdout.strip() else "<no output>")
        
        print("\n--- Standard Error (stderr) ---")
        print(result.stderr if result.stderr.strip() else "<no output>")
        
        print("\n==========================================")
        print(f" EXIT CODE: {result.returncode}")
        print("==========================================")
        
        if os.path.exists('export/preconsume-debug.log'):
            print("\n--- preconsume-debug.log ---")
            with open('export/preconsume-debug.log', 'r') as f:
                print(f.read().strip())
                
        if os.path.exists('export/preconsume.log'):
            print("\n--- preconsume.log ---")
            with open('export/preconsume.log', 'r') as f:
                print(f.read().strip())

        if result.returncode != 0:
            print(f"\n[!] The script FAILED with exit status {result.returncode}.")
        else:
            print("\n[+] The script executed SUCCESSFULLY.")
            
    except Exception as e:
        print(f"\n[-] Python execution failed: {e}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Debug paperless-ngx pre-consume scripts")
    parser.add_argument("pdf_path", help="Path to the PDF document to test")
    parser.add_argument("--script", default="./pre-consume.sh", help="Path to your pre-consume.sh script")
    
    args = parser.parse_args()
    debug_pre_consume(args.script, args.pdf_path)