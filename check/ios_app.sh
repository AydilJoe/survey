set -ex
cd app_flutter
flutter pub get
cp ../check/BoatKeychainTests.swift ios/RunnerTests/RunnerTests.swift
flutter build ios --simulator --debug
cd ios
xcodebuild test -workspace Runner.xcworkspace -scheme Runner -destination "id=$SIM" -only-testing:RunnerTests AppIdentifierPrefix=ABCDE12345. DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=- 2>&1 | tee xcb.log | grep --line-buffered -E "CHECK|error|Test Case|TEST|BUILD|failed|passed|Testing" | tail -200
cd ../..
cat > w.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>application-identifier</key><string>ABCDE12345.com.aydiljoe.duitful.DuitfulWidget</string><key>keychain-access-groups</key><array><string>ABCDE12345.com.aydiljoe.duitful.kira-boat</string></array></dict></plist>
P
xcrun swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios17.0-simulator -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker w.plist app_flutter/ios/Shared/*.swift -module-name boatread -o boatread check/main_read/main.swift
codesign -f -s - --entitlements w.plist boatread
xcrun simctl spawn $SIM $PWD/boatread
