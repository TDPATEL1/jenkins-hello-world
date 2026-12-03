
#!/bin/bash
set -euo pipefail

SOURCE_FILE="hello.c"
EXECUTABLE="./a.out"

echo "=========================================="
echo "Starting Hello World Output Test"
echo "=========================================="

# Generate expected output from all simple printf statements
EXPECTED=$(cat <<'EOF'
Hello World
Welcome to DevOps
Testing GitHub Actions
EOF
)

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
