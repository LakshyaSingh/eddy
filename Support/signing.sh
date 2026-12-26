# Sets `sign`, the command that signs the app. macOS ties what you allow an app to its signature. With the same key every time,
# a new version counts as the same app and macOS does not ask again. Without the key the signature holds for one build only.
signing=~/Library/Keychains/eddy-signing.keychain-db
sign=(codesign --force --sign -)
if [[ -f $signing ]]; then
    security unlock-keychain -p "$(security find-generic-password -s "Eddy signing key" -w)" "$signing"
    sign=(codesign --force --keychain "$signing" --sign Eddy)
fi
