#!/bin/zsh
# make-bundle.sh DYLIB OUT.dthubplugin IDENTIFIER NAME VERSION PRINCIPAL_CLASS [CONTRACT]
# Wraps the dynamic library a plug-in package builds into a .dthubplugin bundle and signs it.
#
# Signing: ad hoc by default (enough for Add… in Preferences). A plug-in published in a release must be signed by the
# same developer team as the app, or the app's repository card and update window refuse it. For that, set one of:
#   DTHUB_SIGN_LIKE_APP=<path to the built DT Hub.app>   sign with the identity that signed that app;
#   DTHUB_SIGN_IDENTITY=<identity>                       a codesign identity (its name or SHA-1, as `security find-identity` shows).
# The identity is never written in the repository; with either set, a bundle that ends up without a team fails the build.
set -e
DYLIB="$1"; OUT="$2"; ID="$3"; NAME="$4"; VERSION="$5"; CLASS="$6"; CONTRACT="${7:-1}"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS"
cp "$DYLIB" "$OUT/Contents/MacOS/$NAME"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>NSPrincipalClass</key><string>$CLASS</string>
<key>DTHubContract</key><integer>$CONTRACT</integer>
</dict></plist>
PLIST
IDENTITY="${DTHUB_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" && -n "${DTHUB_SIGN_LIKE_APP:-}" ]]; then
  IDENTITY="$(codesign -dvv "$DTHUB_SIGN_LIKE_APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
  [[ -n "$IDENTITY" ]] || { echo "make-bundle.sh: $DTHUB_SIGN_LIKE_APP is not signed with an identity" >&2; exit 1 }
fi
if [[ -z "$IDENTITY" || "$IDENTITY" == "-" ]]; then
  codesign -s - --force "$OUT" >/dev/null 2>&1
else
  codesign --force --sign "$IDENTITY" --timestamp=none "$OUT"
  codesign --verify --deep --strict "$OUT"
  codesign -dvv "$OUT" 2>&1 | grep -q '^TeamIdentifier=[A-Z0-9]\{10\}$' \
    || { echo "make-bundle.sh: $OUT was signed but carries no team identifier" >&2; exit 1 }
fi
