# Building Eddy yourself

Eddy is a Swift package without any third-party code. You need macOS 26 or later and Xcode 26 or later. It was last tested with Xcode 27.3 on macOS 27.3.

```bash
git clone https://github.com/LakshyaSingh/eddy.git
cd eddy
./build.sh --install
```

This builds `build.noindex/Eddy.app` and copies it to `/Applications`. Leave out `--install` to only build.

- `swift test` runs the tests.
- `swift run -c release eddy-check` prints the totals as JSON.
- `./release.sh` builds `build.noindex/Eddy.dmg` for Apple silicon and Intel. With `--publish` it also puts it on GitHub as a release, with the notes from `Support/notes.md`.
- `Support/DMG/background.swift` draws the picture in the window of the disk image. Its first lines say how to run it.

A copy you built tells you about new versions but does not replace itself. Pull and build again to update it.

macOS ties what you allow an app to its signature. The copies on GitHub are signed with the same key every time, so it asks once. A copy you built has a signature of its own each time, so macOS can ask again after you build a new one, for example about project icons in Documents.
