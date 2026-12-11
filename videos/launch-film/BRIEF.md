---
workflow: launch-video
mode: autonomous
---
# WoWState Launch Film

- **Product:** WoWState (`wow-state` v1.1.2, MIT open-source World of Warcraft addon + zero-dependency Python CLI; PyPI `wow-state`, CurseForge, Wago Addons, WoWInterface, GitHub)
- **Audience:** World of Warcraft players and developers using AI coding assistants and chatbots (Claude, ChatGPT, Codex, Gemini, Antigravity)
- **Message:** One `/wowstate` slash command plus `uvx wow-state` gives any AI agent compact, real JSON of your live WoW character — zero screenshots or manual copy-pasting.
- **Type / tone:** Product demo / launch announcement — crisp, clear, knowledgeable, warm-confident software demo
- **CTA:** Install WoWState & run `uvx wow-state` (`github.com/briansunter/wow-state`)
- **Goal and success signal:** Developer/player installs (PyPI `wow-state`, addon downloads on CurseForge/Wago/WoWInterface, GitHub stars & shares/saves)
- **Formats:** landscape `1920x1080` (16:9) and portrait `1080x1920` (9:16), 30 fps, `-14 LUFS`
- **Audio route:** Gemini API CLI narration (`gemini-3.8-flash-tts`, voice `achird`, `--style "Clear, warm, capable software engineer explaining a clever tool with natural, confident pacing"`) + Replicate fallback music (`minimax/music-2.6`, prediction `5tb6kyhzxsrmt0d294zrtkjqbr`, since Gemini Free Tier returned 0 quota for Lyria) + `ffmpeg` synthesized dry UI SFX
- **Budget:** $8.00 cap; spent $0.15 (`minimax/music-2.6` stereo WAV) + $0.00 Gemini Free Tier TTS

## Visual approach

Product-only UI motion design in HyperFrames (`clips: []`), rendered in the Arcane Terminal visual language (`#0d1424` obsidian canvas, `#66ccff` WoWState cyan, `#e5b84b` Warcraft gold, `#34d399` status emerald, vendored SF Pro / SF Pro Rounded / SF Mono).

- **Realistic generated people, hands, rooms:** not used.
- **Other generated visuals:** none (pure crisp HTML/CSS/SVG/GSAP native-resolution product UI surfaces + audio stems only).

## Evidence and truthfulness

All character metrics, JSON output, compression stats, and UI behavior come strictly from `/Volumes/Storage/code/wow-state` and sanitized test fixture `tests/fixtures/wowstate_sample.lua`:

- **Slash command & output text:** Exact strings from `WoWState/WoWState.lua` (`|cff66ccffWoWState|r`, `/wowstate`, `/wstate`, `19 sections, 0 errored`, `SavedVariables/WoWState.lua`).
- **Sanitized character fixture:** `Lyra - Azeroth`, `High Elf` `Frost` `Mage`, level `13`, `Elwynn Forest / Goldshire @ 47.42, 69.81%`, `0g 88s 34c`, `itemLevel` `612.50` equipped / `615.00` overall, `Tailoring 26/75`, `Enchanting 23/75`, `Bolt of Linen Cloth x2`, `Beaded Orb (iLvl 25)`, `Kobold Camp Cleanup`.
- **Measured size reduction:** `tests/fixtures/wowstate_sample.lua` (`34,926` bytes = `34.9 KB`) -> full AI JSON (`7,467` bytes = `7.5 KB`, `78.6%` smaller) -> `--only character,stats,equipment` (`3,698` bytes = `3.7 KB`, `89.4%` smaller).
- **Compatibility & availability:** `WoWState/WoWState.toc` (`Retail`, `Mists Classic`, `Cataclysm`, `TBC`, `Classic Era`, `16001`); published on PyPI, CurseForge, Wago Addons, WoWInterface, and GitHub.
- **Safety note:** Zero personal account IDs, real character/guild names, hostnames, or local machine paths appear anywhere.

## Cover deliverables and review

| Exact video render / cut / take | Destination and checked cover specs/source | Cover export (or selected frame timestamp) | Video + cover Drive links / media-record association | Pixel review: full size, phone thumbnail, crops | Drive upload/preview | Destination upload/preview or pending limitation |
| --- | --- | --- | --- | --- | --- | --- |
| `renders/wowstate-launch-landscape-take2.mp4` (`main`, take 2) | YouTube / GitHub 16:9 (`1920x1080` PNG, HTML/CSS product cover) | `renders/wowstate-launch-landscape-take2.cover-youtube.png` | Local repo output (Drive/sheet skipped) | Passed (1920x1080 + 200px thumb legible) | Skipped (local open-source repo) | Pending manual social upload if published |
| `renders/wowstate-launch-portrait-take2.mp4` (`main`, take 2) | TikTok / Reels / Shorts (`1080x1920` PNG, centered for 9:16, 4:5, 1:1 grid crops) | `renders/wowstate-launch-portrait-take2.cover-social.png` | Local repo output (Drive/sheet skipped) | Passed (1080x1920 + 200px thumb + center crops legible) | Skipped (local open-source repo) | Pending manual social upload if published |

## Cuts

| Cut | What it is | Status |
| --- | --- | --- |
| main | Narrated 6-scene product launch film (16:9 + 9:16 take 2 verified) | verified |
| v2 | Revised hook/CTA (no screenshots, CurseForge/Wago/WoWInterface/GitHub CTA) + 8.0 MB GitHub embed | verified |

## Assumptions and gaps

- Local open-source repository delivery in `videos/launch-film/renders/`; ThoughtBubble Google Drive / Social Posts sheet skipped because `wow-state` is not in ThoughtBubble's `apps/` portfolio.
- No human listening pass until Brian reviews the rendered MP4s; audio is verified programmatically via Whisper (`check-film.py --expect`), loudness (`ebur128`), and silence detection.
