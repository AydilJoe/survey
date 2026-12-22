set -x
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for r in sorted(d) if 'iOS' in r for x in d[r] if 'iPhone' in x['name']][-1])")
xcrun simctl boot $D & BOOT=$!
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
plist() { printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>application-identifier</key><string>ABCDE12345.%s</string><key>keychain-access-groups</key><array>%s</array></dict></plist>' "$2" "$3" > $1; }
plist app.plist com.aydiljoe.duitful '<string>ABCDE12345.com.aydiljoe.duitful</string><string>ABCDE12345.com.aydiljoe.duitful.kira-boat</string>'
plist wid.plist com.aydiljoe.duitful.DuitfulWidget '<string>ABCDE12345.com.aydiljoe.duitful.kira-boat</string>'
make() { xcrun swiftc -sdk "$SDK" -target arm64-apple-ios17.0-simulator -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker $1.plist app_flutter/ios/Shared/*.swift check/main_$2/main.swift -module-name boat$2 -o boat$2; }
make app write; make wid read
wait $BOOT; xcrun simctl bootstatus $D -b
run() { xcrun simctl spawn $D $PWD/$@; }
run boatwrite; run boatread; run boatwrite clear; run boatread
# If the Keychain turned those away: the same, with the rights in the signature.
codesign -f -s - --entitlements app.plist boatwrite; codesign -f -s - --entitlements wid.plist boatread
run boatwrite; run boatread; run boatwrite clear; run boatread
exit 0
