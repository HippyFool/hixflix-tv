# HixFlix for LG and Samsung TVs

[Moonfin for Smart TVs](https://github.com/Moonfin-Client/Smart-TV) (MPL-2.0) with the HixFlix web app as its Home. `build.sh` takes Moonfin at a fixed version, applies `moonfin.patch`, adds `src/` and the HixFlix pictures, and packages `hixflix-lg.ipk` (LG) and `hixflix-samsung.wgt` (Samsung). Everything in this folder is under MPL-2.0 too, so this folder and the version named in `build.sh` are the app's full source.

- `src/host.js` shows `https://hixflix.hicklepickle.com/lg` in a frame over Home and answers what the page asks for: approving its sign-in, playing (Moonfin's player), trailers (the TV's YouTube app), exit. The page's side of it is `lg.js` and `tv.js`, which the HixFlix server sends, so most changes need nothing installed on the TV.
- `src/HixflixHome.jsx` is what's behind the page: a spinner, or Try again and Moonfin's own Home when HixFlix can't be reached.
- `moonfin.patch`: calls itself "HixFlix TV" to Jellyfin; a phone can start movies, episodes and sport channels on it; skips Moonfin's setup questions and update offers; fills in the server by itself on first sign-in; its own app ids, `com.hicklepickle.hixflix` on LG and `HixFlixApp.hixflix` on Samsung.

Every push that changes this folder builds it and puts it on the `test` release. To take in a newer Moonfin, change the commit in `build.sh`, fix whatever in the patch no longer fits, and make the patch again with `git diff`.

LG removes apps installed through Developer Mode when its 1,000 hours run out. The app renews them each time it's opened.

The Samsung file isn't signed, because a Samsung certificate only covers the TVs it was made for. [Apps2Samsung](https://github.com/Apps2Samsung/Apps2Samsung) signs it for the TV and installs it. Samsung's Developer Mode doesn't run out.

A TV's browser stays as old as the TV (Samsung: 2021 has Chrome 76, 2022 has 85, 2023 has 94). `lg.js` fills in what HixFlix's page needs there. Chrome 76 to try it on: https://storage.googleapis.com/chromium-browser-snapshots/Linux_x64/662092/chrome-linux.zip with puppeteer-core 1.17.0. Set `window.__moonfinBundle = 'legacy'` before the app's scripts, as the packaged app does, or its text doesn't draw.
