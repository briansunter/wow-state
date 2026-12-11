# /// script
# requires-python = ">=3.10"
# dependencies = ["opencv-python-headless>=4.9", "numpy>=1.26"]
# ///
"""Gate an encoded launch film on the defects that most often ship unnoticed.

  uv run check-film.py renders/film.mp4 [--expect vo-lines.txt] [--end-card 2.5]

Checks (FAIL exits non-zero; WARN needs a recorded decision):
  hook        the picture moves within the first 0.5 s and is not black at frame 0
  holds       no frozen stretch over --max-hold s mid-film; final card <= --end-card s
  dead space  in portrait, no quarter of the frame stays flat for most of the film
  loudness    integrated LUFS and true peak against the destination target
  silence     no unintended audio gap over --max-silence s
  speech      every --expect line is actually audible in the mix (local whisper)

It also writes <render>.check/: contact sheet, first-second strip, transcript, and
for portrait renders contact-1s-safe.png with the social safe zones shaded
(edit-standards.md, "Safe zones"): nothing that matters may sit under a shade.
Speech recognition needs whisper-cli and a ggml model (WHISPER_MODEL or the
usual model folders); without it the speech check is reported as skipped.
"""

import argparse
from difflib import SequenceMatcher
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np

MODEL_DIRS = ["/Volumes/Storage/models/whisper", "~/.cache/whisper", "~/models/whisper", "/opt/homebrew/share/whisper-cpp/models"]
results: list[tuple[str, str, str]] = []


def report(level: str, check: str, msg: str) -> None:
    results.append((level, check, msg))


def run(cmd: list[str]) -> str:
    """ffmpeg filters log to stderr."""
    return subprocess.run(cmd, capture_output=True, text=True).stderr


def probe(path: str) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path], capture_output=True, text=True)
    return json.loads(out.stdout)


def freezes(path: str, noise: float = 0.003, min_d: float = 0.5) -> list[tuple[float, float]]:
    log = run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-vf", f"freezedetect=n={noise}:d={min_d}", "-an", "-f", "null", "-"])
    starts = [float(x) for x in re.findall(r"freeze_start: ([\d.]+)", log)]
    ends = [float(x) for x in re.findall(r"freeze_end: ([\d.]+)", log)]
    return [(s, ends[i] if i < len(ends) else None) for i, s in enumerate(starts)]


def check_hook(path: str, fz: list, dur: float) -> None:
    cap = cv2.VideoCapture(path)
    ok, first = cap.read()
    if not ok:
        report("FAIL", "hook", "cannot decode the first frame")
        return
    if float(first.mean()) < 8:
        report("FAIL", "hook", "frame 0 is black; open on the image, not a fade from black")
    early = [s for s, e in fz if s < 0.05 and (e or dur) > 0.5]
    if early:
        report("FAIL", "hook", f"the opening is frozen until {min((e or dur) for s, e in fz if s < 0.05):.2f}s; something must move in the first 0.5 s")
    else:
        report("PASS", "hook", "picture moves within the first 0.5 s")


def check_holds(fz: list, dur: float, max_hold: float, end_card: float) -> None:
    total = 0.0
    for s, e in fz:
        e = dur if e is None else e
        d = e - s
        total += d
        if e >= dur - 0.1:
            level = "FAIL" if d > end_card + 0.25 else "PASS"
            report(level, "holds", f"final card holds {d:.1f}s (limit {end_card}s)")
        elif d > max_hold:
            report("FAIL", "holds", f"frozen {s:.1f}-{e:.1f}s ({d:.1f}s); add motion or cut (limit {max_hold}s)")
    share = total / dur if dur else 0
    report("WARN" if share > 0.25 else "PASS", "holds", f"{total:.1f}s of {dur:.1f}s is frozen ({share:.0%})")


def check_dead_space(path: str, w: int, h: int, dur: float) -> None:
    if h <= w:
        return
    cap = cv2.VideoCapture(path)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30
    step = max(1, int(fps))
    flat = np.zeros(4)
    n = 0
    i = 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        if i % step == 0:
            g = cv2.cvtColor(cv2.resize(f, (108, 192)), cv2.COLOR_BGR2GRAY).astype(np.float32)
            for q in range(4):
                band = g[q * 48 : (q + 1) * 48]
                flat[q] += float(band.std()) < 6.0
            n += 1
        i += 1
    names = ["top", "upper-middle", "lower-middle", "bottom"]
    bad = [f"{names[q]} quarter flat in {flat[q] / n:.0%} of seconds" for q in range(4) if n and flat[q] / n > 0.5]
    if bad:
        report("WARN", "dead space", "; ".join(bad) + ": recompose portrait instead of stacking the landscape layout")
    else:
        report("PASS", "dead space", "every quarter of the portrait frame carries content")


def check_audio(path: str, target: float, tol: float, max_silence: float, has_audio: bool) -> None:
    if not has_audio:
        report("WARN", "loudness", "no audio stream")
        return
    log = run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true", "-f", "null", "-"])
    summary = log[log.rfind("Summary:") :]
    lufs = re.search(r"I:\s+(-?[\d.]+) LUFS", summary)
    peak = re.search(r"Peak:\s+(-?[\d.]+) dBFS", summary)
    if lufs:
        v = float(lufs.group(1))
        report("PASS" if abs(v - target) <= tol else "WARN", "loudness", f"integrated {v:.1f} LUFS (target {target:+.0f} +/- {tol:.0f})")
    if peak and float(peak.group(1)) > -1.0:
        report("WARN", "loudness", f"true peak {float(peak.group(1)):.1f} dBTP is above -1 dBTP")
    log = run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", f"silencedetect=n=-45dB:d={max_silence}", "-vn", "-f", "null", "-"])
    gaps = re.findall(r"silence_start: ([\d.]+)[\s\S]*?silence_duration: ([\d.]+)", log)
    for s, d in gaps:
        report("WARN", "silence", f"silent {float(s):.1f}s for {float(d):.1f}s; intended?")
    if not gaps:
        report("PASS", "silence", f"no gaps over {max_silence}s")


def whisper_model() -> str | None:
    env = os.environ.get("WHISPER_MODEL")
    if env and Path(env).exists():
        return env
    for d in MODEL_DIRS:
        for name in ("ggml-small.en.bin", "ggml-base.en.bin", "ggml-small.bin", "ggml-base.bin"):
            p = Path(d).expanduser() / name
            if p.exists():
                return str(p)
    return None


NUMBER_WORDS = set(
    "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen "
    "seventeen eighteen nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand "
    "dollar dollars cents percent".split()
)


def words(text: str) -> list[str]:
    """Lowercase word tokens without numbers: transcripts write "3.99" where scripts say "three ninety-nine"."""
    tokens = re.findall(r"[a-z0-9']+", text.lower().replace("’", "'"))
    return [t for t in tokens if not t.isdigit() and t not in NUMBER_WORDS]


def heard_word(word: str, pool: set[str]) -> bool:
    if word in pool:
        return True
    # Recognizers misspell rare words ("Loveingly"); accept a close match for longer words.
    return len(word) >= 5 and any(SequenceMatcher(None, word, p).ratio() >= 0.8 for p in pool if abs(len(p) - len(word)) <= 2)


def check_speech(path: str, expect: str | None, out: Path, has_audio: bool) -> None:
    cli, model = shutil.which("whisper-cli"), whisper_model()
    if not has_audio:
        if expect:
            report("FAIL", "speech", "expected narration but the render has no audio stream")
        return
    if not (cli and model):
        report("WARN" if expect else "INFO", "speech", "skipped: whisper-cli or a ggml model is missing; transcribe the render another way")
        return
    wav = out / "mix-16k.wav"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-ac", "1", "-ar", "16000", str(wav)], check=True)
    transcription = subprocess.run([cli, "-m", model, "-f", str(wav), "-otxt", "-osrt", "-of", str(out / "transcript"), "-np"], capture_output=True)
    if transcription.returncode:
        report("FAIL" if expect else "WARN", "speech", f"whisper-cli exited {transcription.returncode}. Check the model and retry")
        return
    heard = (out / "transcript.txt").read_text() if (out / "transcript.txt").exists() else ""
    if not expect:
        report("INFO", "speech", f"transcript written to {out / 'transcript.srt'}; read it against the script")
        return
    pool = set(words(heard))
    missing = []
    expected_text = sys.stdin.read() if expect == "-" else Path(expect).read_text()
    for line in (line.strip() for line in expected_text.splitlines()):
        if not line or line.startswith("#"):
            continue
        want = [w for w in words(line) if len(w) > 2] or words(line)
        if not want:
            continue  # a line of only numbers cannot be checked by words
        hit = sum(heard_word(w, pool) for w in want) / len(want)
        if hit < (0.5 if len(want) <= 2 else 0.6):  # short lines tolerate one misheard word
            missing.append(f'"{line[:60]}" ({hit:.0%} heard)')
    if missing:
        report("FAIL", "speech", f"{len(missing)} line(s) not audible in the final mix: " + "; ".join(missing))
    else:
        report("PASS", "speech", "transcript word coverage passed for the expected lines")


# Social safe zones on a 9:16 frame, as fractions: red is background only (top 270 px and
# bottom 480 px of 1920), orange holds no text or focal UI (y 1250-1440 and the right-hand
# button rail), yellow outlines where text, logos, CTA and focal UI belong.
SAFE = ("drawbox=x=0:y=0:w=iw:h=ih*0.1406:color=red@0.45:t=fill,"
        "drawbox=x=0:y=ih*0.75:w=iw:h=ih*0.25:color=red@0.45:t=fill,"
        "drawbox=x=0:y=ih*0.651:w=iw:h=ih*0.099:color=orange@0.35:t=fill,"
        "drawbox=x=iw*0.88:y=ih*0.5:w=iw*0.12:h=ih*0.151:color=orange@0.35:t=fill,"
        "drawbox=x=iw*0.06:y=ih*0.1406:w=iw*0.82:h=ih*0.5104:color=yellow@0.9:t=12")


def sheets(path: str, out: Path, dur: float, portrait: bool) -> None:
    cols = 8
    rows = max(1, int(dur / 1.0) // cols + 1)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vf", f"fps=1,scale=240:-1,tile={cols}x{rows}", "-frames:v", "1", str(out / "contact-1s.png")])
    if portrait:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vf", f"fps=1,{SAFE},scale=240:-1,tile={cols}x{rows}", "-frames:v", "1", str(out / "contact-1s-safe.png")])
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-t", "2", "-i", path, "-vf", "fps=4,scale=270:-1,tile=8x1", "-frames:v", "1", str(out / "first-2s.png")])


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("render")
    p.add_argument("--size", nargs=2, type=int, metavar=("WIDTH", "HEIGHT"), help="expected encoded dimensions")
    p.add_argument("--expect", help="one expected spoken line per row (file path, or - for stdin)")
    p.add_argument("--max-hold", type=float, default=2.0)
    p.add_argument("--end-card", type=float, default=2.5)
    p.add_argument("--max-silence", type=float, default=1.5)
    p.add_argument("--lufs", type=float, default=-14.0, help="-14 social/web; -16 for store previews and quiet placements")
    p.add_argument("--lufs-tolerance", type=float, default=2.0)
    a = p.parse_args()

    info = probe(a.render)
    v = next(s for s in info["streams"] if s["codec_type"] == "video")
    has_audio = any(s["codec_type"] == "audio" for s in info["streams"])
    dur = float(info["format"]["duration"])
    w, h = int(v["width"]), int(v["height"])
    if a.size and [w, h] != a.size:
        report("FAIL", "dimensions", f"expected {a.size[0]}x{a.size[1]}, got {w}x{h}")
    out = Path(a.render).with_suffix(".check")
    out.mkdir(exist_ok=True)

    fz = freezes(a.render)
    check_hook(a.render, fz, dur)
    check_holds(fz, dur, a.max_hold, a.end_card)
    check_dead_space(a.render, w, h, dur)
    check_audio(a.render, a.lufs, a.lufs_tolerance, a.max_silence, has_audio)
    check_speech(a.render, a.expect, out, has_audio)
    sheets(a.render, out, dur, h > w)

    print(f"{a.render}: {w}x{h}, {dur:.2f}s, audio={'yes' if has_audio else 'no'}")
    for level, check, msg in results:
        print(f"  {level:<4}  {check:<10}  {msg}")
    print(f"  review images and transcript: {out}/")
    sys.exit(1 if any(r[0] == "FAIL" for r in results) else 0)


if __name__ == "__main__":
    main()
