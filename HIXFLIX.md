# HixFlix TV

HixFlix for Google TV and Android TV. It is a modified version of [Moonfin](https://github.com/Moonfin-Client/Moonfin-Core),
changed from 1 January 2027, and has the same licence: GPL-3.0 or later (`LICENSE`). It isn't made or endorsed by the Moonfin project.
Problems with this app belong here, not with Moonfin.

## What's different from Moonfin
- Name, icon, TV banner and logo. Its own app id (`com.hicklepickle.hixflix`), so it installs beside Moonfin and shares nothing with it.
- **Home is the HixFlix web app itself** on a TV (`lib/hixflix/home_screen.dart`), so it looks and works like it does on a phone. A script of ours,
  `assets/hixflix/tv.js`, runs in the page: it moves a highlight with the remote, sizes things for a TV, and hands playing, live channels, trailers
  and typing to the app. Back closes what's open, then goes to the menu, then Home. Me > Player and TV settings opens Moonfin's own view, which also has
  the settings and switching user. Everything plays in Moonfin's player.
- A phone can put a sport channel on, change it and stop it (`lib/hixflix/remote.dart`). The home server sends it through Jellyfin, as a
  DisplayContent command with ItemType `HixFlixChannel`. The app is called "HixFlix TV" in Jellyfin's list of devices.
- A **Sport** page in the menu of Moonfin's view (`lib/hixflix/`). It signs in to the HixFlix web app, lists its live channels with what's on, and plays them
  with the same native player that movies use. Up and Down change channel. Only the session is kept on the TV, never the password.
- Push notifications and Moonfin's "new version" messages are off, because both are for Moonfin's own app.

Movies, shows, and everything that plays them are Moonfin's code, unchanged.

## Building
`.github/workflows/hixflix.yml` tests it, builds `hixflix.apk`, opens it on an emulator, plays two pretend channels,
and works a small pretend HixFlix page with the remote's keys.
When all of that passes, the app is put at https://github.com/HippyFool/hixflix-tv/releases/download/test/hixflix.apk.
There are no passwords or server keys in this repository, and none may be added: it is public.

## Taking in a newer Moonfin
`main` began as a copy of Moonfin commit `803fa84aa1d7430baaa34bcc39607b0d849bedbd`, in one commit and without its history or its `.github` folder.
For a newer one: diff that commit against the new one in a Moonfin clone, apply it here, then update the commit id in this file.
Our changes outside `lib/hixflix/` are small on purpose: the two menus, the router, `playHere` in the session repository, `leavesApp` on Moonfin's Home, `build.gradle.kts`, the app title and the pictures.

## LG TVs

The LG version is separate, in [`lg/`](lg/README.md). It shares `assets/hixflix/tv.js`, which the HixFlix server also keeps a copy of.
