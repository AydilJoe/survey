import SwiftUI
import WidgetKit
let root = CommandLine.arguments[1]
@MainActor func go() {
    let out = root + "/ios-stage"
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    let dir = root + "/app_flutter/build/dress"
    for f in (try! FileManager.default.contentsOfDirectory(atPath: dir)).sorted() {
        let p = try! JSONDecoder().decode(KiraBoatPicture.self, from: Data(contentsOf: URL(fileURLWithPath: dir + "/" + f)))
        let again = try! JSONDecoder().decode(KiraBoatPicture.self, from: JSONEncoder().encode(p))
        print("CHECK round trip", f, again == p, p.dress != nil)
        let n = f.replacingOccurrences(of: ".json", with: "")
        for (s, z) in [("small", CGSize(width: 158, height: 158)), ("medium", CGSize(width: 338, height: 158)), ("large", CGSize(width: 338, height: 354))] {
            let v = KiraBoatView(entry: KiraBoatEntry(date: Date(), picture: p)).frame(width: z.width, height: z.height).clipShape(RoundedRectangle(cornerRadius: 22))
            save(v, "\(out)/\(s)__\(n).png")
        }
        if n == "captain" || n == "mixed" {
            var q = p; q.restOn = "2020-01-01"
            let e = KiraBoatProvider.entries(.picture(q), now: Date())
            save(KiraBoatView(entry: e[0]).frame(width: 338, height: 158).clipShape(RoundedRectangle(cornerRadius: 22)), "\(out)/medium__\(n)_old.png")
        }
    }
}
@MainActor func save<V: View>(_ v: V, _ path: String) {
    let r = ImageRenderer(content: v.environment(\.displayScale, 2)); r.scale = 2
    guard let i = r.uiImage, let d = i.pngData() else { print("no image", path); return }
    try! d.write(to: URL(fileURLWithPath: path))
}
MainActor.assumeIsolated { go() }
