#!/bin/bash
# Convert binary file to C header file for Arduino PROGMEM
# Usage: ./bin2header.sh input.bin output.h

set -e

INPUT=$1
OUTPUT=$2

if [ -z "$INPUT" ] || [ -z "$OUTPUT" ]; then
    echo "Usage: $0 input.bin output.h"
    exit 1
fi

if [ ! -f "$INPUT" ]; then
    echo "Error: Input file '$INPUT' not found"
    exit 1
fi

SIZE=$(wc -c < "$INPUT" | tr -d ' ')

echo "// Auto-generated from $INPUT" > "$OUTPUT"
echo "// Size: $SIZE bytes" >> "$OUTPUT"
echo "" >> "$OUTPUT"
echo "PROGMEM const unsigned char rom_bin[] = {" >> "$OUTPUT"

# Use xxd to convert binary to hex, format for C array
xxd -i < "$INPUT" | sed 's/^/    /' >> "$OUTPUT"

echo "};" >> "$OUTPUT"

echo "Generated $OUTPUT ($SIZE bytes)"
