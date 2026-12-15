#!/bin/bash
set -euo pipefail

SOURCE_FILE="hello.c"
EXECUTABLE="./a.out"

echo "=========================================="
echo "Starting Hello World Output Test"
echo "=========================================="


# Generate expected output from all simple printf statements
EXPECTED=$(python3 - <<'PY'
import re
import ast
import sys

with open("hello.c", "r") as file:
    source = file.read()

pattern = re.compile(
    r'printf\s*\(\s*("(?:\\.|[^"\\])*")\s*\)\s*;',
    re.DOTALL
)

matches = pattern.findall(source)

if not matches:
    print("No supported printf statements found.", file=sys.stderr)
    sys.exit(1)

for statement in matches:
    sys.stdout.write(ast.literal_eval(statement))
PY
)

# Include expected output from third-party static library
EXPECTED="${EXPECTED}"$'\n'"Hello from thirdparty static library!"

# Execute the compiled C program
ACTUAL=$("$EXECUTABLE")

echo ""
echo "Expected Output:"
echo "$EXPECTED"

echo ""
echo "Actual Output:"
echo "$ACTUAL"

# Compare complete output
if [[ "$ACTUAL" == "$EXPECTED" ]]; then
    echo ""
    echo "=========================================="
    echo "TEST PASSED: Output matches!"
    echo "=========================================="
else
    echo ""
    echo "=========================================="
    echo "TEST FAILED: Output does not match!"
    echo "=========================================="
    exit 1
fi
