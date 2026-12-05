"""Runs signals.py, on Windows in a new console. Usage: run_signals.py <worker>."""
import os, subprocess, sys
command = [sys.executable, "-u", "signals.py", os.path.abspath(sys.argv[1])]
flags = subprocess.CREATE_NEW_CONSOLE if os.name == "nt" else 0
with open("signals.log", "w") as log:
    code = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=log, stderr=log, timeout=120, creationflags=flags).returncode
print(open("signals.log").read())
sys.exit(code)
