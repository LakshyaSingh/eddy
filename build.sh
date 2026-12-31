#!/bin/zsh
# Builds build.noindex/Eddy.app, the version that is safe to share. Pass --install to copy it to /Applications as well.
# Private/logos.json, if you have one, goes only into the installed copy.
set -euo pipefail
cd "${0:A:h}"
source Support/signing.sh

# UNIVERSAL=1 adds Intel, for a copy to share.
arch=(); [[ -n "${UNIVERSAL:-}" ]] && arch=(--arch arm64 --arch x86_64)
swift build -c release $arch --product Eddy
swift build -c release $arch --product EddyWidget
bin=$(swift build -c release $arch --show-bin-path)
# The folder's name keeps Spotlight out, so macOS does not find a second Eddy in it.
app=build.noindex/Eddy.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Eddy" "$app/Contents/MacOS/Eddy"
cp Support/Info.plist "$app/Contents/Info.plist"

# Support/AppIcon.icon opens in Icon Composer. Xcode turns it into the light, dark, clear and tinted icons.
icon=build.noindex/icon
if [[ ! -f $icon/Assets.car || -n $(find Support/AppIcon.icon -newer $icon/Assets.car) ]]; then
    rm -rf $icon && mkdir -p $icon
    xcrun actool "$PWD/Support/AppIcon.icon" --compile "$PWD/$icon" --app-icon AppIcon --output-partial-info-plist "$PWD/$icon/info.plist" \
        --platform macosx --target-device mac --minimum-deployment-target 26.0 --errors --warnings > /dev/null
fi
cp $icon/Assets.car $icon/AppIcon.icns "$app/Contents/Resources/"
# The widget goes inside its own sandboxed bundle.
mkdir -p "$app/Contents/PlugIns/EddyWidget.appex/Contents/MacOS"
widget="$app/Contents/PlugIns/EddyWidget.appex"
widget_built="$widget"
cp Support/Widget-Info.plist "$widget/Contents/Info.plist"
cp "$bin/EddyWidget" "$widget/Contents/MacOS/EddyWidget"
# Debugging notes hold the paths of this Mac's folders, and nobody who uses the app needs them.
strip -S "$app/Contents/MacOS/Eddy" "$widget/Contents/MacOS/EddyWidget"
"${sign[@]}" --entitlements Support/Widget.entitlements "$widget"
"${sign[@]}" "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
    # Never replace a different app that happens to have the same name.
    id=$(plutil -extract CFBundleIdentifier raw Support/Info.plist)
    if [[ -e /Applications/Eddy.app && $(plutil -extract CFBundleIdentifier raw /Applications/Eddy.app/Contents/Info.plist 2>/dev/null) != "$id" ]]; then
        echo "/Applications/Eddy.app is another app, so nothing was installed. Move or rename it first." >&2
        exit 1
    fi
    # A copy that is still running keeps its own files until it quits.
    rm -rf /Applications/.Eddy-new.app /Applications/.Eddy-old.app
    ditto "$app" /Applications/.Eddy-new.app
    if [[ -f Private/logos.json ]]; then
        cp Private/logos.json /Applications/.Eddy-new.app/Contents/Resources/
        widget=/Applications/.Eddy-new.app/Contents/PlugIns/EddyWidget.appex
        mkdir -p "$widget/Contents/Resources"
        cp Private/logos.json "$widget/Contents/Resources/"
        "${sign[@]}" --entitlements Support/Widget.entitlements "$widget"
    fi
    "${sign[@]}" /Applications/.Eddy-new.app
    if [[ -d /Applications/Eddy.app/Contents ]]; then
        # Only the inside is new. To Spotlight a new folder is another app, and it may list both until the next restart.
        mkdir /Applications/.Eddy-old.app
        mv /Applications/Eddy.app/Contents /Applications/.Eddy-old.app/Contents
        mv /Applications/.Eddy-new.app/Contents /Applications/Eddy.app/Contents || { mv /Applications/.Eddy-old.app/Contents /Applications/Eddy.app/Contents; exit 1; }
        touch /Applications/Eddy.app
        rm -rf /Applications/.Eddy-new.app /Applications/.Eddy-old.app
    else
        mv /Applications/.Eddy-new.app /Applications/Eddy.app
    fi
    # macOS must know the widget of the installed copy only. Were it to use the one in build.noindex/, the next build would take
    # that away and macOS would remove the widget from the desktop.
    register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    pluginkit -r "$PWD/$widget_built" 2>/dev/null || true
    "$register" -u "$PWD/$app" 2>/dev/null || true
    "$register" -f -R /Applications/Eddy.app
    pluginkit -a /Applications/Eddy.app/Contents/PlugIns/EddyWidget.appex
    # The background helper, if it is on, is still the old one, and macOS does not always start the new one after it ends.
    job="$HOME/Library/LaunchAgents/$id.watch.plist"
    if [[ -f $job ]]; then
        launchctl bootout "gui/$UID/$id.watch" 2>/dev/null || true
        # It can take a moment until the old one has ended.
        for try in {1..10}; do launchctl bootstrap "gui/$UID" "$job" 2>/dev/null && break; sleep 0.5; done
        launchctl print "gui/$UID/$id.watch" > /dev/null 2>&1 || echo "The background helper did not start. Turn it off and on again in Eddy." >&2
    fi
    echo "Installed /Applications/Eddy.app"
fi
