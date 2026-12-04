#!/bin/sh
cd "$TEMP/claude/bench"
R="C:/Program Files/R/R-4.6.1/bin/Rscript.exe"
echo "=== harness new 33 $(date)"; "$R" harness.R new 33 2>&1 | grep -v "built under\|^Warning\|^[0-9]:"
echo "=== hav_test 33 RJ $(date)"; "$R" hav_test.R 33 RJ 2>&1 | grep -v "built under\|^Warning\|^[0-9]:\|Agregando"
echo "=== diff200 RJ $(date)"; "$R" diff200.R RJ 2>&1 | grep -v "built under\|^Warning\|^[0-9]:"
echo "=== done $(date)"
