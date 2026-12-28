#!/bin/zsh
# Builds build.noindex/Eddy.dmg for the version in Support/Info.plist. Pass --publish to put it on GitHub as a release,
# with the notes from Support/notes.md. Copies of Eddy that came from a disk image then offer it as an update.
set -euo pipefail
cd "${0:A:h}"
source Support/signing.sh
version=$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)

if [[ "${1:-}" == "--publish" ]]; then
    [[ -f $signing ]] || { echo "The signing key is missing. Without it macOS asks everyone for their permissions again." >&2; exit 1; }
    [[ -z $(git status --porcelain) ]] || { echo "Commit everything first, so the release matches the code." >&2; exit 1; }
    git fetch -q origin
    [[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || { echo "Push to main first, so the release matches the code." >&2; exit 1; }
    head -1 Support/notes.md | grep -qx "## Eddy $version" || { echo "Support/notes.md has to start with \"## Eddy $version\"." >&2; exit 1; }
fi

UNIVERSAL=1 ./build.sh
stage=build.noindex/dmg image=build.noindex/Eddy.dmg
rm -rf $stage $image && mkdir -p $stage/.background
ditto build.noindex/Eddy.app $stage/Eddy.app
# Tells Eddy that it may replace itself with a newer download.
plutil -insert EddyDownload -bool true $stage/Eddy.app/Contents/Info.plist
"${sign[@]}" $stage/Eddy.app
codesign --verify --deep --strict $stage/Eddy.app
if grep -rqaiF "$HOME" $stage; then echo "The app contains a path from your home folder, so nothing was packed." >&2; exit 1; fi
ln -s /Applications $stage/Applications
# Where the icons sit in the window. Finder wrote this file once for a disk of the same name.
cp Support/DMG/background.tiff $stage/.background/
cp Support/DMG/DS_Store $stage/.DS_Store
hdiutil create -quiet -volname Eddy -srcfolder $stage -fs HFS+ -format ULFO $image
hdiutil verify -quiet $image
echo "Built $image, $(du -h $image | cut -f1 | tr -d ' ')"

if [[ "${1:-}" == "--publish" ]]; then
    tail -n +2 Support/notes.md | gh release create "v$version" $image --title "Eddy $version" --notes-file - --target "$(git rev-parse HEAD)"
fi
