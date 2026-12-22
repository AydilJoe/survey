set -x
PKG=com.aydiljoe.duitful
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for r in sorted(d) if 'iOS' in r for x in d[r] if 'iPhone' in x['name']][-1])")
xcrun simctl boot $D || true; xcrun simctl bootstatus $D -b
APP=app_flutter/build/ios/iphonesimulator/Runner.app
PKG=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" $APP/Info.plist)
xcrun simctl install $D $APP
xcrun simctl launch --console-pty $D $PKG > vios.log 2>&1 &
for i in $(seq 1 200); do grep -q "VCHECK DONE" vios.log && break; sleep 3; done
grep -a "VCHECK\|rror" vios.log | head -40
C=$(xcrun simctl get_app_container $D $PKG data)
mkdir -p vout; for f in 0 1 2; do cp "$C/Documents/vcheck/$f.mp4" vout/i$f.mp4; done
ls -la vout
cat > dec.swift <<'S'
import AVFoundation
let s = DispatchSemaphore(value: 0)
Task { for p in CommandLine.arguments.dropFirst() {
  let a = AVURLAsset(url: URL(fileURLWithPath: p))
  let play = try! await a.load(.isPlayable), d = try! await a.load(.duration)
  var line = "APPLE \(p) playable \(play) \(d.seconds)s"
  for t in try! await a.load(.tracks) {
    let r = try! AVAssetReader(asset: a)
    let o = AVAssetReaderTrackOutput(track: t, outputSettings: t.mediaType == .video ? [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA] : [AVFormatIDKey: kAudioFormatLinearPCM])
    r.add(o); r.startReading(); var n = 0
    while let b = o.copyNextSampleBuffer() { n += CMSampleBufferGetNumSamples(b) }
    line += " \(t.mediaType.rawValue) \(n) read \(r.status == .completed)"
  }
  print(line) }; s.signal() }
s.wait()
S
xcrun swiftc dec.swift -o dec && ./dec vout/*.mp4
