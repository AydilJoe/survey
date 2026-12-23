//  KiraBoatWidget.swift
//  "Kira's boat": Kira in the paper boat on the person's own water. A still
//  picture: iPhone widgets animate only when their data changes, for two
//  seconds at most. The app sends the picture (KiraBoatShare.swift); this
//  redraws it (KiraBoatScene.swift), and never knows an amount.
//
//  Misty instead: nothing sent yet, Kira in the water turned off, numbers too
//  old (restOn), or iOS hiding private widgets on a locked iPhone.

import SwiftUI
import WidgetKit

struct KiraBoatEntry: TimelineEntry {
    let date: Date
    let picture: KiraBoatPicture
}

struct KiraBoatProvider: TimelineProvider {
    static let nothing = KiraBoatPicture.resting("Open Duitful to set sail")

    func placeholder(in context: Context) -> KiraBoatEntry {
        KiraBoatEntry(date: Date(), picture: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (KiraBoatEntry) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        completion(Self.entries(KiraBoatShare.load(), now: Date())[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KiraBoatEntry>) -> Void) {
        let now = Date()
        let loaded = KiraBoatShare.load()
        // The app reloads it on every change. After a restart the Keychain
        // opens with the first unlock: look again a little later.
        var policy = TimelineReloadPolicy.never
        if case .closed = loaded { policy = .after(now.addingTimeInterval(15 * 60)) }
        completion(Timeline(entries: Self.entries(loaded, now: now), policy: policy))
    }

    /// The picture now, and mist from the day its numbers are too old.
    static func entries(_ loaded: KiraBoatShare.Loaded, now: Date) -> [KiraBoatEntry] {
        guard case .picture(let p) = loaded else { return [KiraBoatEntry(date: now, picture: nothing)] }
        let days = DateFormatter()
        days.calendar = Calendar(identifier: .gregorian)
        days.locale = Locale(identifier: "en_US_POSIX")
        days.dateFormat = "yyyy-MM-dd"
        guard let rest = days.date(from: p.restOn) else { return [KiraBoatEntry(date: now, picture: p)] }
        var misty = KiraBoatPicture.resting(p.restTitle)
        misty.dress = p.dress
        misty.dress?.kira = p.dress?.rest ?? []
        if rest <= now { return [KiraBoatEntry(date: now, picture: misty)] }
        return [KiraBoatEntry(date: now, picture: p), KiraBoatEntry(date: rest, picture: misty)]
    }
}

struct KiraBoatView: View {
    let entry: KiraBoatEntry

    @Environment(\.redactionReasons) private var redaction
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.displayScale) private var scale

    private static let sand = Color(red: 0.969, green: 0.867, blue: 0.643) // #f7dda4
    private static let ink = Color(red: 0.290, green: 0.204, blue: 0.149) // #4a3426
    /// The sand as the drawing's night shade leaves it, and words for it.
    private static let nightSand = Color(red: 0.667, green: 0.608, blue: 0.522) // #aa9b85
    private static let nightInk = Color(red: 0.165, green: 0.110, blue: 0.078) // #2a1c14

    private var picture: KiraBoatPicture {
        redaction.contains(.privacy) ? .resting("") : entry.picture
    }

    /// A tinted or clear Home Screen recolours words, and they would vanish
    /// on the sand: only the picture there.
    private var titled: Bool { mode == .fullColor && !picture.title.isEmpty }

    private var night: Bool { picture.dress?.night ?? false }
    private var ground: Color { night ? Self.nightSand : Self.sand }

    var body: some View {
        GeometryReader { box in
            VStack(spacing: 0) {
                let foot: CGFloat = titled ? (box.size.height > 250 ? 34 : 25) : 0
                drawing(CGSize(width: box.size.width, height: max(1, box.size.height - foot)))
                if titled {
                    Text(picture.title)
                        .font(.system(size: box.size.height > 250 ? 16 : 13, weight: .bold, design: .rounded))
                        .foregroundColor(night ? Self.nightInk : Self.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 7)
                        .frame(width: box.size.width, height: foot)
                        .background(ground)
                }
            }
        }
        .kiraBoatBackground(ground)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(picture.title.isEmpty ? "Kira's boat" : "Kira's boat. \(picture.title)")
    }

    @ViewBuilder
    private func drawing(_ size: CGSize) -> some View {
        if let image = KiraBoatScene.image(picture, size: size, scale: scale) {
            Image(decorative: image, scale: scale)
                .kiraBoatFullColor()
                .frame(width: size.width, height: size.height)
        } else {
            ground
        }
    }
}

private extension Image {
    /// Keeps the picture's own colours on a tinted or clear Home Screen,
    /// where it would turn into a plain square.
    @ViewBuilder
    func kiraBoatFullColor() -> some View {
        if #available(iOS 18.0, *) {
            self.resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            self.resizable()
        }
    }
}

private extension View {
    @ViewBuilder
    func kiraBoatBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self
        }
    }
}

private extension WidgetConfiguration {
    /// Edge to edge, and not offered first for places other people see on a
    /// locked phone.
    func kiraBoatPlaces() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return self
                .contentMarginsDisabled()
                .disfavoredLocations([.standBy, .lockScreen], for: [.systemSmall])
        } else {
            return self
        }
    }
}

struct KiraBoatWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: KiraBoatShare.kind, provider: KiraBoatProvider()) { entry in
            KiraBoatView(entry: entry)
                .widgetURL(URL(string: "duitful://action/boat"))
        }
        .configurationDisplayName("Kira's boat")
        .description("Kira afloat on your own debts: shallow when they shrink, deep when they grow. No amounts, but anyone who sees your Home Screen can see it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .kiraBoatPlaces()
    }
}
