# HixFlix for LG TVs

[Moonfin for Smart TVs](https://github.com/Moonfin-Client/Smart-TV) (MPL-2.0) with the HixFlix web app as its Home. `build.sh` takes Moonfin at a fixed version, applies `moonfin.patch`, adds `src/` and the HixFlix pictures, and packages `hixflix-lg.ipk`. Everything in this folder is under MPL-2.0 too, so this folder and the version named in `build.sh` are the app's full source.

- `src/host.js` shows `https://hixflix.hicklepickle.com/lg` in a frame over Home and answers what the page asks for: approving its sign-in, playing (Moonfin's player), trailers (the TV's YouTube app), exit. The page's side of it is `lg.js` and `tv.js`, which the HixFlix server sends, so most changes need nothing installed on the TV.
- `src/HixflixHome.jsx` is what's behind the page: a spinner, or Try again and Moonfin's own Home when HixFlix can't be reached.
- `moonfin.patch`: calls itself "HixFlix TV" to Jellyfin; a phone can start movies, episodes and sport channels on it; skips Moonfin's setup questions and update offers; fills in the server by itself on first sign-in; its own app id, `com.hicklepickle.hixflix`.

Every push that changes this folder builds it and puts it on the `test` release. To take in a newer Moonfin, change the commit in `build.sh`, fix whatever in the patch no longer fits, and make the patch again with `git diff`.

LG removes apps installed through Developer Mode when its 1,000 hours run out. The app renews them each time it's opened.
