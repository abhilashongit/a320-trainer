set -e
cd /tmp/a320/instr && node build.mjs "$@" && python3 /tmp/a320/disp/tools/site.py
