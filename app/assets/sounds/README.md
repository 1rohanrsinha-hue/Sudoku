# assets/sounds/

`applause.mp3` — the win-celebration clip — is the one file this app expects here
and it is **not yet supplied**. Rohan is sourcing it; the code path is already
wired (`_kApplauseAsset` in `lib/main.dart`) and fails silently until the file
lands, so the app builds and plays fine without it.

Requirements for the file:

- **Name/path:** `assets/sounds/applause.mp3` (the pubspec lists this whole
  directory, so no pubspec edit is needed when it arrives).
- **Length:** ~3s, to match the confetti burst (`ConfettiController` is
  constructed with `duration: Duration(seconds: 3)`).
- **Licensing:** must be clearly licensed for commercial redistribution. If the
  license requires attribution, drop the license text in this directory as
  `LICENSE.txt` — the same precedent as `fonts/OFL.txt` for Fraunces.

This README exists so the directory is non-empty and the `assets/sounds/` entry
in `pubspec.yaml` resolves. **Delete it once `applause.mp3` and any license file
are in place.**
