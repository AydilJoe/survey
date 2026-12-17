# Landing page screenshots & hero video

The landing's hero phone frame uses a `<video>` element with fallbacks. Drop any of these exact filenames here and the page picks them up automatically.

| Filename | Type | Purpose |
|---|---|---|
| `hero-home.mp4` | MP4 (H.264) | Autoplays muted + loops in the hero phone frame |
| `hero-home.PNG` | PNG | Poster frame while the video loads **and** the fallback if a browser blocks video |
| `hero-tablet.png` | JPEG (despite the name) | The laptop behind the phone — the app's desktop layout |

The PNG doubles as the poster so slow connections see something useful instantly. Keep it under 150 KB (`npm run test:e2e` checks); `node scripts/render-site-images.mjs` compresses it.

**Current clip (December 2026, Duitful 2.0):** 11.5 s, 600×1216, ~290 KB, from the real Flutter app (`app_flutter`, branch `flutter-release`) with its built-in sample data in the Teh ais theme, plus made-up past debt payments so Kira's ring sits at half (no personal figures): Home → scroll to Upcoming and back → tap the bubble (Money out, Income, Scan, Kira) → **Debts** (Kira's ring, "Halfway hero") → Home. Drawn frame by frame in a Flutter widget test at 375×760 logical pixels (ratio 1.6) and encoded with ffmpeg (`libx264 -crf 26 -movflags +faststart`). `hero-tablet.png` is now three of those 2.0 screens side by side, since 2.0 is a phone app.

## Record the demo on iPhone

**1. Populate the app** — import `../sample.csv` via **Data → Import** so screens aren't empty.

**2. Enable Screen Recording**
- Settings → Control Center → add **Screen Recording** if not already there.

**3. Record**
- Swipe Control Center → long-press the record button → **Microphone off** → **Start**.
- After the 3-2-1, open Safari → `duitful.app/app` → unlock.
- Walk through slowly (target **10–14 seconds** total):
  1. Home tab (2s — balance left, upcoming)
  2. Tap **Debts** (2s — weighted APR, avalanche order)
  3. Tap **Savings** (2s — progress bars)
  4. Tap **Home** → **Spend** → type a small amount → **Add entry** (2s)
- Stop from Control Center (red pill at top-left).

**4. Trim**
- Photos → find clip → **Edit** → drag yellow handles to cut off the "opening Control Center" bits → **Done** → **Save Video as New Clip**.

**5. Compress** (iOS screen recordings are 20–60 MB raw — need ~1–3 MB for web)

Pick one:

- **CapCut** (free iOS app) — Import → Export → **720p, 30fps, Medium bitrate** → Save.
- **Web tool** — `freeconvert.com/video-compressor` or `ezgif.com/video-to-mp4` → target **~1200 kbps, 720p, 30fps**.

**6. Upload**
- In Files, rename the compressed clip to exactly **`hero-home.mp4`**.
- GitHub in Safari → repo → `screenshots/` → **Add file → Upload files** → pick the mp4 → commit to the branch.

## Still screenshots (optional, for other sections)

| Filename | Content |
|---|---|
| `hero-home.PNG` | Home tab poster — required even if you have a video |
| `debts-summary.png` | Debts tab: total, weighted APR, avalanche order |
| `scan-receipt.png` | Scan receipt modal with OCR result |
| `monthly.png` | Monthly tab: Income list + Recurring expenses |

Capture with the iPhone screenshot gesture, crop the PWA install banner if it appears, save with the exact filename above.

## If you skip the video

Just upload `hero-home.PNG` and the page falls back to a static image cleanly. Zero code changes needed.
