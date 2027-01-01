# HixFlix TV

HixFlix for Google TV and Android TV. It is a modified version of [Moonfin](https://github.com/Moonfin-Client/Moonfin-Core),
changed from 1 January 2027, and has the same licence: GPL-3.0 or later (`LICENSE`). It isn't made or endorsed by the Moonfin project.
Problems with this app belong here, not with Moonfin.

## What's different from Moonfin
- Name, icon, TV banner and logo. Its own app id (`com.hicklepickle.hixflix`), so it installs beside Moonfin and shares nothing with it.
- A **Sport** page in the menu (`lib/hixflix/`). It signs in to the HixFlix web app, lists its live channels with what's on, and plays them
  with the same native player that movies use. Up and Down change channel. Only the session is kept on the TV, never the password.
- Push notifications and Moonfin's "new version" messages are off, because both are for Moonfin's own app.

Movies, shows, and everything that plays them are Moonfin's code, unchanged.

## Building
`.github/workflows/hixflix.yml` tests it, builds `hixflix.apk`, opens it on an emulator, and plays two pretend channels.
When all of that passes, the app is put at https://github.com/HippyFool/hixflix-tv/releases/download/test/hixflix.apk.
There are no passwords or server keys in this repository, and none may be added: it is public.

## Taking in a newer Moonfin
`main` began as a copy of Moonfin commit `803fa84aa1d7430baaa34bcc39607b0d849bedbd`, in one commit and without its history or its `.github` folder.
For a newer one: diff that commit against the new one in a Moonfin clone, apply it here, then update the commit id in this file.
Our changes outside `lib/hixflix/` are small on purpose: the two menus, the router, `build.gradle.kts`, the app title and the pictures.
