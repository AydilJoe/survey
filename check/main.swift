import SwiftUI
import WidgetKit

let states: [(String, KiraBoatPicture)] = {
    let dir = CommandLine.arguments[1]
    var out: [(String, KiraBoatPicture)] = [("0sample", .sample), ("0rest", KiraBoatProvider.nothing)]
    for f in (try? FileManager.default.contentsOfDirectory(atPath: dir + "/check/pictures"))?.sorted() ?? [] {
        let d = try! Data(contentsOf: URL(fileURLWithPath: dir + "/check/pictures/" + f))
        out.append((f.replacingOccurrences(of: ".json", with: ""), try! JSONDecoder().decode(KiraBoatPicture.self, from: d)))
    }
    return out
}()
@MainActor func go() {
    let dir = CommandLine.arguments[1] + "/ios-stage"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let sizes: [(String, CGSize)] = [("small", CGSize(width: 158, height: 158)), ("medium", CGSize(width: 338, height: 158)), ("large", CGSize(width: 338, height: 354)), ("xl", CGSize(width: 715, height: 342))]
    for (n, p) in states {
        for (s, z) in sizes {
            let v = KiraBoatView(entry: KiraBoatEntry(date: Date(), picture: p))
                .frame(width: z.width, height: z.height).clipShape(RoundedRectangle(cornerRadius: 22))
            save(v, "\(dir)/\(s)__\(n).png")
        }
    }
    let v = KiraBoatView(entry: KiraBoatEntry(date: Date(), picture: states.last!.1)).frame(width: 338, height: 158)
    save(v.environment(\.redactionReasons, .privacy), "\(dir)/special__private.png")
    save(v.environment(\.widgetRenderingMode, .accented), "\(dir)/special__tinted.png")
    save(v.environment(\.colorScheme, .dark), "\(dir)/special__dark.png")
}
@MainActor func save<V: View>(_ v: V, _ path: String) {
    let r = ImageRenderer(content: v.environment(\.displayScale, 2)); r.scale = 2
    guard let i = r.uiImage, let d = i.pngData() else { print("no image", path); return }
    try! d.write(to: URL(fileURLWithPath: path))
}
MainActor.assumeIsolated { go() }
print("drawn")
let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
var p = KiraBoatPicture.sample; p.restOn = "2026-12-20"; p.restTitle = "old"
let now = f.date(from: "2026-12-10")!
let e = KiraBoatProvider.entries(.picture(p), now: now)
print("CHECK entries", e.count == 2, e[1].picture.mist, f.string(from: e[1].date) == "2026-12-20", e[1].picture.title == "old")
print("CHECK old", KiraBoatProvider.entries(.picture(p), now: f.date(from: "2026-12-20")!).first!.picture.mist)
print("CHECK none", KiraBoatProvider.entries(.nothing, now: now).first!.picture.mist)
