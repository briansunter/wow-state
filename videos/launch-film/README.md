# Launch film project

Product-only launch film on HyperFrames. `film.json` holds every time; `index.html` holds the look; `tools/` holds the only commands used to produce it.

```bash
bun run setup      # once: GSAP, folders, labelled placeholder media
bun run build      # film.json -> timing.js, index.html attributes, build/<format>/
bun run dev        # live preview (landscape)
bun run check      # HyperFrames lint, runtime, layout, motion, contrast, per format
bun run stills     # one still per scene per format -> stills/<format>/
bun run render     # renders/<name>-<format>.mp4; never replaces a render (-take2, -take3, …)
bun run verify     # highest completed take in every configured format, dimensions, picture, sound and post
bun run cut <name> # start a variant in cuts/<name>/; the source cut is untouched
bun run post       # the post in POST.md: placeholders gone, at most 280 as X counts
bun run media      # keep assets/, renders/ and stills/ in Google Drive, linked here
bun run deliver    # verify, media, then one row per render in the ThoughtBubble Social Posts sheet
bun run sheet      # only the sheet rows; -- --dry previews them
```

Rules:

- Change timing only in `film.json`, then `bun run build`.
- Every cut has its own `POST.md`: the short text that goes out with its video. `bun run verify` copies it to `renders/<name>.post.txt`, beside the videos in Google Drive. Deliver it with the render.
- Once a cut has been shown to the user, leave it alone: changes go in a new cut.
- Variants live only in `cuts/<name>/` (own `index.html` and `film.json`; `assets/`, `tools/`, `renders/` and `stills/` are shared with the root, so every cut renders into the one `renders/` folder under its own name). Say what changed in its `CUT.md`.
- Git holds what rebuilds the film: `index.html`, `film.json`, `cuts/`, `tools/`, the documents and `assets.json`. Media (`assets/`, `renders/`, `stills/`) is ignored by git; `bun run media` moves it to Google Drive at `thoughtbubble/apps/<product>/<video>/` (from `film.json`) and links it back, and restores the links on a fresh checkout.
- One project folder per video, side by side, each with its own `film.json`, assets and outputs. The name is free: `launch-film`, `launch-film-funny`, `store-preview-ios`, a one-off like `halloween-promo`. Set it as `video` in `film.json`.
- Nothing is ever replaced: a re-render is saved as a new take, a revision is a new cut, a different idea is a new video folder.
- A cut is delivered by `bun run deliver`: its renders in Drive at `thoughtbubble/apps/<product>/<video>/renders/` and one row each in the ThoughtBubble Social Posts sheet. Set `film.json` `sheet.purpose` first; rows are only ever added. It uses the first `gws` account that can edit the sheet (`gws auth login --account <the sheet owner's Google account>` if none can).
- Media goes in `assets/` (`capture/`, `audio/`, `brand/`, `fonts/`); record every file in `assets.json`. Replace the `placeholder/` media and every `[bracketed]` line before delivery.
