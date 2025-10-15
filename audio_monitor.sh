#!/bin/bash
# Real-time audio level monitor using ffmpeg
# Outputs audio level (0-100) continuously

/opt/homebrew/bin/ffmpeg -f avfoundation -i ":1" -af "volumedetect,astats=metadata=1:reset=1" -f null - 2>&1 | \
grep -oE "RMS_level.*-[0-9.]+" | \
while IFS= read -r line; do
    # Extract dB value (e.g., "-25.5 dB")
    db=$(echo "$line" | grep -oE "\-[0-9.]+")
    # Convert to 0-100 scale (assuming -60dB = 0, 0dB = 100)
    level=$(echo "scale=0; (60 + $db) * 100 / 60" | bc)
    # Clamp to 0-100
    if [ "$level" -lt 0 ]; then level=0; fi
    if [ "$level" -gt 100 ]; then level=100; fi
    echo "$level"
done
