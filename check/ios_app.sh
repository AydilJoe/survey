set -ex
cd app_flutter
flutter pub get
cp ../check/BoatKeychainTests.swift ios/RunnerTests/RunnerTests.swift
flutter build ios --simulator --debug
cd ios
xcodebuild test -workspace Runner.xcworkspace -scheme Runner -destination "id=$SIM" -only-testing:RunnerTests AppIdentifierPrefix=ABCDE12345. DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=- 2>&1 | grep -vE '^\s*(cd|/Applications|builtin|export|Swift|Compile|Process|Ld|Copy)' | tail -120
