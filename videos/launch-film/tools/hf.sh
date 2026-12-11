#!/bin/sh
# Pinned HyperFrames runner, so a project re-renders the same later.
#   sh tools/hf.sh preview build/landscape     live preview of one format
#   sh tools/hf.sh each check                  run a command in every built format
#   sh tools/hf.sh stills                      one still per scene per format -> stills/<cut>/<format>/,
#                                              and for portrait formats a copy with the social safe
#                                              zones shaded -> stills/<cut>/<format>-safe/
set -eu
HF="npx --yes hyperframes@0.8.121"
root=$PWD
# Social safe zones as fractions of a 9:16 frame (edit-standards.md, "Safe zones"): red is background
# only (top 270 px, bottom 480 px of 1920), orange holds no text or focal UI (y 1250-1440 and the
# right-hand button rail), yellow outlines where text, logos, CTA and focal UI belong.
SAFE="drawbox=x=0:y=0:w=iw:h=ih*0.1406:color=red@0.45:t=fill,drawbox=x=0:y=ih*0.75:w=iw:h=ih*0.25:color=red@0.45:t=fill,drawbox=x=0:y=ih*0.651:w=iw:h=ih*0.099:color=orange@0.35:t=fill,drawbox=x=iw*0.88:y=ih*0.5:w=iw*0.12:h=ih*0.151:color=orange@0.35:t=fill,drawbox=x=iw*0.06:y=ih*0.1406:w=iw*0.82:h=ih*0.5104:color=yellow@0.9:t=4"
case "${1:?usage: hf.sh preview <dir> | each <command…> | stills}" in
preview) cd "${2:?format directory}" && $HF preview ;;
each)
	shift
	for d in build/*/; do
		echo "== $(basename "$d")"
		(cd "$d" && $HF "$@")
	done
	;;
stills)
	cut=$(bun -e 'console.log((await Bun.file("film.json").json()).cut)')
	for d in build/*/; do
		f=$(basename "$d")
		(cd "$d" && $HF snapshot --at "$(cat "$root/build/stills.txt")" --output "$root/stills/$cut/$f" --describe false)
		portrait=$(bun -e 'const [w, h] = (await Bun.file("film.json").json()).formats[process.argv[1]]; console.log(h > w ? 1 : 0)' "$f")
		[ "$portrait" = 1 ] || continue
		mkdir -p "$root/stills/$cut/$f-safe"
		for png in "$root/stills/$cut/$f"/*.png; do
			[ -e "$png" ] || continue
			ffmpeg -v error -y -i "$png" -vf "$SAFE" "$root/stills/$cut/$f-safe/$(basename "$png")"
		done
		echo "safe-zone review: stills/$cut/$f-safe/ (nothing that matters under a shade)"
	done
	;;
*) echo "unknown command $1" >&2; exit 2 ;;
esac
