# Tedography Frame

A Mac app that plays photos on an external monitor like a digital picture frame. It plays shows (`.tedframe` packages) and needs nothing else: not Tedography, not the photo drive.

Design: `Docs/FRAME_APP_DESIGN.md` in the Tedography repository. Built so far: the package format, the player, captions and the remembered display.

```bash
swift test               # run the tests
./scripts/build-app.sh   # build "build/Tedography Frame.app"
```

To make a show by hand:

```bash
swift run make-show "build/My Show.tedframe" "My Show" 30 --shuffle photo1.jpg photo2.jpg
```

Opening a show copies it into `~/Library/Application Support/Tedography Frame/Shows`. One with the same name replaces the old copy.

| Key | Does |
|---|---|
| Space | Pause or play |
| ← → | Previous or next photo |
| F, or double-click | Full screen on or off |
| C | Captions on or off, if the show has them |
| Esc | Leave full screen |

The app remembers the last display a show was full screen on, and opens shows there. If that display is disconnected during a show, the show pauses and waits for it.

## Code

- `Sources/FrameCore`: the package format, play order, Fit on Screen and the library, with no windows. Covered by the tests.
- `Sources/TedographyFrame`: the app.
- `Sources/make-show`: makes a test show from photos.
