---
cut: v3
mode: autonomous
status: locked
---
# Storyboard — WoWState Launch Film v3 (`41.3s`)

| ID | Window | Shot | On-screen copy | Motion | Audio |
| --- | --- | --- | --- | --- | --- |
| hook | `0.0–3.8s` (`3.8s`) | In-game WoW chat frame types `/wowstate`, fires Enter confirm & save pulse (`19/19 sections`). | `Give your AI your WoW state.` | Immediate `clipPath` type-in from `t=0`, progress fill, card drift | `vo-1-hook-v3.wav` (`3.11s` @ `+0.15s`), `sfx-enter.wav`, music |
| cli | `3.8–10.9s` (`7.1s`) | Terminal runs `wow-state --only character,stats,equipment`; compression meter (`34.9 KB Lua -> 3.7 KB JSON · 89% Smaller`) + Lyra JSON. | `Raw Lua -> Compact JSON.` | Command type-in, gauge sweep, staggered JSON columns | `vo-2-cli-v3.wav` (`6.44s` @ `+0.20s`), `sfx-reveal.wav`, music |
| data | `10.9–20.2s` (`9.3s`) | 6 glowing telemetry cards light up sequentially with real Lyra fixture data & animated bars. | `19 Sections. Zero Guesswork.` | Staggered card scale-ins + meter sweeps | `vo-3-data.wav` (`8.67s` @ `+0.20s`), music |
| agent | `20.2–27.6s` (`7.4s`) | AI Assistant consumes `3.7 KB` state JSON context and outputs grounded upgrade, crafting & quest advice. | `Ask Any Model. Real Advice.` | Prompt reveal + staggered recommendation cards | `vo-4-agent.wav` (`6.80s` @ `+0.20s`), `sfx-answer.wav`, music |
| compat | `27.6–38.9s` (`11.3s`) | Multi-flavor client pills (`Retail`, `WoW Forever 1.60.1`, `Mists Classic`, `TBC Classic`, `Classic Era`), `xpcall` core banner, and directory cards. | `Retail, WoW Forever & Classic.` | Flavor cascade + banner + directory reveal | `vo-5-compat-v3.wav` (`9.81s` @ `+0.20s`), `vo-6-end-v2.wav` starts `@ +10.42s` |
| end | `38.9–41.3s` (`2.4s`) | Moving Arcane brand frame (`<= 2.5s`): `WoWState`, `CurseForge · Wago · GitHub` CTA pill, `github.com/briansunter/wow-state`. | `WoWState` / `CurseForge · Wago · GitHub` | Continuous scale push + CTA shimmer sweep | `vo-6-end-v2.wav` tail + music chord resolve |
