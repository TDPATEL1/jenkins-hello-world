
#!/bin/bash
set -euo pipefail

SOURCE_FILE="hello.c"
EXECUTABLE="./a.out"

echo "Starting Hello World output test..."

# Extract expected output from a simple printf statement
EXPECTED=$(sed -n 's/.*printf("\(.*\)\\n".*/\1/p' "$SOURCE_FILE" | head -n 1)

if [[ -z "$EXPECTED" ]]; then
    echo "TEST FAILED: Could not extract expected output from hello.c"
    exit 1
fi

# Execute the compiled program
ACTUAL=$("$EXECUTABLE")

echo "Expected: $EXPECTED"
echo "Actual:   $ACTUAL"

# Compare expected and actual output
if [[ "$ACTUAL" == "$EXPECTED" ]]; then
    echo "TEST PASSED: Output matches!"
else
    echo "TEST FAILED: Output does not match!"
    exit 1
fi
