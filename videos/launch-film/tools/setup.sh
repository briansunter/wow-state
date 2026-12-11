#!/bin/sh
# One-time project setup: vendors GSAP and makes labelled placeholder media so
# the template builds and renders before any real capture exists.
set -eu
cd "$(dirname "$0")/.."
bun install
mkdir -p vendor placeholder assets/brand assets/capture assets/audio assets/fonts renders stills
cp node_modules/gsap/dist/gsap.min.js vendor/gsap.min.js
# Placeholder "capture": replace with a real recording in assets/capture/ and point film.json at it.
[ -f placeholder/demo.mp4 ] || ffmpeg -v error -y -f lavfi -i "gradients=s=780x1688:c0=0x1d2a26:c1=0x2d5a48:c2=0xe07a5f:x0=0:y0=0:x1=780:y1=1688:speed=0.02:r=30:d=18" \
	-vf "drawbox=x=60:y=120+mod(t*90\,900):w=660:h=150:color=white@0.85:t=fill,drawbox=x=60:y=1380:w=660:h=160:color=white@0.25:t=fill" -pix_fmt yuv420p -c:v libx264 -crf 20 placeholder/demo.mp4
# Placeholder bed: a quiet two-note pad. Replace with the real music.
[ -f placeholder/music.wav ] || ffmpeg -v error -y -f lavfi -i "sine=f=220:d=30" -f lavfi -i "sine=f=330:d=30" -filter_complex "amix=inputs=2,volume=0.25,afade=t=in:d=0.3" -ar 48000 -ac 2 placeholder/music.wav
echo "setup done: bun run build, then bun run check. To keep media in Google Drive: bun run media"
