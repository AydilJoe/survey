set -ex
R=$PWD
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun swiftc -sdk "$SDK" -target arm64-apple-ios17.0-simulator -parse-as-library -typecheck app_flutter/ios/DuitfulWidget/*.swift app_flutter/ios/Shared/*.swift
xcrun swiftc -sdk "$SDK" -target arm64-apple-ios17.0-simulator app_flutter/ios/DuitfulWidget/KiraBoat*.swift app_flutter/ios/Shared/*.swift check/dress/main.swift -o boatstage
codesign -s - boatstage
xcrun simctl list devices available | tail -30
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for r in sorted(d) if 'iOS' in r for x in d[r] if 'iPhone' in x['name']][-1])")
echo "SIM=$D" >> $GITHUB_ENV
xcrun simctl boot $D || true; xcrun simctl bootstatus $D -b
xcrun simctl spawn $D $R/boatstage $R
ls ios-stage | head -80
