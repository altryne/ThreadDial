#!/bin/bash
# Generate the README loops using sample threads only.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs .build/media
./tools/frames.sh
for group in switch suggestion setup; do
    frames=".build/media/$group/%03d.png"
    ffmpeg -y -v error -framerate 10 -i "$frames" -filter_complex \
        '[0:v]split[a][b];[a]palettegen=stats_mode=full:max_colors=240[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle' \
        -loop 0 "docs/$group.gif"
    ffmpeg -y -v error -framerate 10 -i "$frames" -an -c:v libx264 -crf 17 -pix_fmt yuv420p \
        -movflags +faststart ".build/media/$group.mp4"
done
