#!/bin/zsh
# Builds build.noindex/Eddy.app, the version that is safe to share. Pass --install to copy it to /Applications as well.
# Private/logos.json, if you have one, goes only into the installed copy.
set -euo pipefail
cd "${0:A:h}"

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
codesign --force --sign - --entitlements Support/Widget.entitlements "$widget"
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
    # Never replace a different app that happens to have the same name.
    id=$(plutil -extract CFBundleIdentifier raw Support/Info.plist)
    if [[ -e /Applications/Eddy.app && $(plutil -extract CFBundleIdentifier raw /Applications/Eddy.app/Contents/Info.plist 2>/dev/null) != "$id" ]]; then
        echo "/Applications/Eddy.app is another app, so nothing was installed. Move or rename it first." >&2
        exit 1
    fi
    # Swap the whole bundle, so a copy that is still running keeps its own files until it quits.
    rm -rf /Applications/.Eddy-new.app
    ditto "$app" /Applications/.Eddy-new.app
    if [[ -f Private/logos.json ]]; then
        cp Private/logos.json /Applications/.Eddy-new.app/Contents/Resources/
        widget=/Applications/.Eddy-new.app/Contents/PlugIns/EddyWidget.appex
        mkdir -p "$widget/Contents/Resources"
        cp Private/logos.json "$widget/Contents/Resources/"
        codesign --force --sign - --entitlements Support/Widget.entitlements "$widget"
    fi
    codesign --force --sign - /Applications/.Eddy-new.app
    rm -rf /Applications/Eddy.app
    mv /Applications/.Eddy-new.app /Applications/Eddy.app
    # macOS must know the widget of the installed copy only. Were it to use the one in build.noindex/, the next build would take
    # that away and macOS would remove the widget from the desktop.
    register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    pluginkit -r "$PWD/$widget_built" 2>/dev/null || true
    "$register" -u "$PWD/$app" 2>/dev/null || true
    "$register" -f -R /Applications/Eddy.app
    pluginkit -a /Applications/Eddy.app/Contents/PlugIns/EddyWidget.appex
    echo "Installed /Applications/Eddy.app"
fi
