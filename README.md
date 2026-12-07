# Solitaire

A simple, classic Klondike solitaire for the Mac. Open it and play — no accounts, no ads, no settings screens.

- Native Swift + AppKit + Core Animation, light and fast
- Runs on macOS 10.13 High Sierra and later, Intel and Apple Silicon
- Draw One / Draw Three, Standard / Vegas / no scoring, timer
- Drag and drop, double-click to send a card up, right-click to play everything possible
- Undo, hints (H), auto-finish, game saved automatically
- Updates itself silently (checks daily, installs on quit)

## Install

1. Download `Solitaire.dmg` from the [latest release](https://github.com/herzzanu/solitaire/releases/latest) and open it.
2. Drag **Solitaire** onto the **Applications** folder.
3. The app isn't notarized by Apple, so the first launch needs one extra step:
   - **macOS 10.13 – 14:** right-click the app, choose **Open**, then **Open** again.
   - **macOS 15 and later:** open it once (it will be blocked), then go to **System Settings → Privacy & Security** and click **Open Anyway**.

After that it opens normally.

## Build

Requires Xcode (command line tools are used; no Xcode project).

```sh
./build.sh
```

This runs the tests, then produces `build/Solitaire.app` and `build/Solitaire.dmg` (ad-hoc signed, not notarized).

## Release

Push a version tag; GitHub Actions builds the DMG and publishes the release:

```sh
git tag v1.1.0 && git push origin v1.1.0
```

Installed apps (1.1.0+) update themselves via [Sparkle](https://sparkle-project.org) 2.9.x (last version supporting macOS 10.13): the release also publishes `appcast.xml`, signed with the EdDSA key in the `SPARKLE_PRIVATE_KEY` repo secret (backup: the maintainer's login keychain, account `io.github.herzzanu.solitaire`). Short download link: https://dub.sh/solitaire

## Layout

| Path | What |
| --- | --- |
| `Sources/Model.swift` | Rules, scoring, undo, hints, save format |
| `Sources/BoardView.swift` | Table rendering, animations, mouse input |
| `Sources/CardArt.swift` | Card back / slots drawing, card face loading |
| `Sources/main.swift` | App, window, menus, timer, persistence |
| `Tests/main.swift` | Game logic tests (run by `build.sh`) |
| `Tools/MakeIcon.swift` | Renders the app icon |
| `Resources/cards/` | Card face images |

## Credits

Card faces: [Vector Playing Cards](https://opengameart.org/content/playing-cards-vector-png) by Byron Knoll, released into the public domain (CC0). See `Resources/CARDS-LICENSE.txt`.

## License

Code: MIT (see `LICENSE`). Card images: CC0.
