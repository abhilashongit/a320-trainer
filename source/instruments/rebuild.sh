#!/bin/sh
# builds the named instruments (the EFB's stylesheet needs Tailwind afterwards) and writes the pages
cd /tmp/a320/instr && timeout 280 node build.mjs "$@" || exit 1
case " $* " in *" EFB "*) NODE_PATH=$PWD/node_modules timeout 200 node efbcss.cjs || exit 1;; esac
python3 pages.py
