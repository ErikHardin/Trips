# Regenerating the training guides and video

These scripts drive the app in headless Chromium and write the PNGs in `../img/`.

**They never touch the production Firebase database.** The Firebase SDK imports are replaced with `fakefb.js`, an in-memory fake seeded from `seed.js`. All network traffic is blocked except static assets: Google Fonts and CARTO map tiles. Leaflet comes from npm, and the weather and the few Worker answers the screens need are samples in `lib.js`. The clock starts on 28 Sep 2026, so the sample Portugal trip is always in progress.

If CARTO is blocked where you run this, the maps come out blank: keep the committed `09`, `10`, `17` and `27` instead (`git checkout`).

## Run

```sh
# from the repo root
python3 -m http.server 8901 --bind 127.0.0.1 &
cd docs/training/tools
npm install --no-save playwright-core leaflet@1.9.4
node shoot.js            # all screenshots
node shoot.js 09         # only files whose name starts with "09"

# rebuild the admin, user and guest PDFs from ../README.md and the screenshots
npm install --no-save playwright-core marked marked-gfm-heading-id
node build-pdf.js
```

Environment overrides:

- `CHROME_PATH`: the Chromium binary (defaults to the preinstalled `/opt/pw-browsers/chromium`).
- `SHOOT_CACHE`: where downloaded assets are cached (defaults to the system temp dir).

## Files

- `seed.js`: the sample trips, users and settings shown in the screenshots. Edit this to change what appears.
- `shoot.js`: the list of screens to capture and how to reach each one.
- `build-pdf.js`: renders `../README.md` into three PDFs, one per role (`Hardin-Trips-Admin-Guide.pdf`, `-User-Guide.pdf`, `-Guest-Guide.pdf`), with a cover page and side-by-side screenshots. `node build-pdf.js guest` builds just one.

## Role markers in the guide

`../README.md` is the complete guide (the admin edition). HTML comments in it, which GitHub doesn't show, choose what goes in each role's PDF:

- `<!-- only: admin user -->` … `<!-- /only -->`: shown on GitHub, and only in the listed roles' PDFs. These can nest, and can sit inside a sentence.
- `<!-- for: guest` on one line, the text, then `-->` on its own line: hidden on GitHub, and added to the listed roles' PDFs. Use it for wording or screenshots that differ by role. The text inside can't contain `-->`.
- `<!-- only: readme -->` … `<!-- /only -->`: GitHub only, never in a PDF.

Sections that drop out are renumbered, along with the contents list and "section N" references. The build fails if a PDF links to a section it no longer has.
- `lib.js`: browser launch, request blocking, and fake-Firebase injection.
- `fakefb.js`: the fake Firebase modules (database, auth, storage).

## The training video

About three and a half minutes, narrated in Erik's own cloned voice, with captions and chapters. Needs `ffmpeg`, and the web server above.

```sh
cd docs/training/tools
node video/record.js video/out    # the pictures, about a minute
node video/speak.js  video/out    # the narration
node video/build.js  video/out    # video/out/Hardin-Trips-Training.mp4 and .vtt
```

- `video/script.js`: the words and what happens on screen. To change a line, edit it and run all three again. Only new lines are spoken. `node video/record.js video/out plan` records one session.
- `video/speak.js`: asks the Hardin Games Worker for the voice, from the Hardin Games site, because the Worker answers only that site. The whole script uses about 3,000 ElevenLabs credits.
- `video/stage.html`: the page around the phone.

`video/out/` is ignored, so the working files stay out of the repository.

## The training page

`/training/` in the repository root is the page the app links to (🔒 → **Training video and guide**, and ⚙️ → **Help**). It's public, like the rest of the site, so it uses only the sample trips and leaves out the admin tools.

```sh
node video/publish.js video/out   # puts the finished video, captions, cover and chapter times on the page
node video/page-shots.js          # retakes its phone screenshots (add a name, such as inbox, for just one)
```

- `training/index.html`: the words. Each **Watch this part** button names a chapter from `video/script.js`, so renaming a chapter there means renaming it here too. A button whose chapter is missing disappears.
- `video/alex.js`: who the video and these screenshots are shown as.
