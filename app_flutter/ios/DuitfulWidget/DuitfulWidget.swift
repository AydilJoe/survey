//  DuitfulWidget.swift
//  Ported from the Capacitor app's scripts/patch-ios.mjs (section 4):
//  same widget kind and bundle ID, so widgets already on a Home Screen
//  carry over. Keep the two in step.
//
//  Option D Home Screen & Lock Screen widget: month countdown ring ("12d"),
//  sage/peach/butter tiles, and quick-action pills, following the user's
//  Light / Dark / Pastel palette. Never shows a balance or amount.

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Palette (Light, Dark, Pastel)

private enum DuitfulThemeMode: String {
    case light
    case dark
    case pastel
}

private enum DuitfulPalette {
    static func resolve(_ choice: String, scheme: ColorScheme) -> DuitfulThemeMode {
        if choice == "pastel" { return .pastel }
        if choice == "light" { return .light }
        if choice == "dark" { return .dark }
        return scheme == .dark ? .dark : .light
    }

    static func canvas(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.992, green: 0.945, blue: 0.890) // #fdf1e3
        case .dark:   return Color(red: 0.133, green: 0.118, blue: 0.102) // #221e1a
        case .light:  return Color(red: 0.976, green: 0.961, blue: 0.929) // #f9f5ed
        }
    }

    static func well(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.961, green: 0.878, blue: 0.792) // #f5e0ca
        case .dark:   return Color(red: 0.180, green: 0.157, blue: 0.137) // #2e2823
        case .light:  return Color(red: 0.925, green: 0.898, blue: 0.847) // #ece5d8
        }
    }

    static func sage(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.769, green: 0.800, blue: 0.737) // #c4ccbc
        case .dark:   return Color(red: 0.192, green: 0.231, blue: 0.196) // #313b32
        case .light:  return Color(red: 0.863, green: 0.898, blue: 0.827) // #dce5d3
        }
    }

    static func peach(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.988, green: 0.831, blue: 0.737) // #fcd4bc
        case .dark:   return Color(red: 0.239, green: 0.169, blue: 0.133) // #3d2b22
        case .light:  return Color(red: 0.949, green: 0.875, blue: 0.827) // #f2dfd3
        }
    }

    static func butter(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.988, green: 0.784, blue: 0.424) // #fcc86c
        case .dark:   return Color(red: 0.259, green: 0.204, blue: 0.125) // #423420
        case .light:  return Color(red: 0.953, green: 0.890, blue: 0.776) // #f3e3c6
        }
    }

    static func action(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.941, green: 0.565, blue: 0.392) // #f09064
        case .dark:   return Color(red: 0.910, green: 0.835, blue: 0.725) // #e8d5b9
        case .light:  return Color(red: 0.110, green: 0.169, blue: 0.220) // #1c2b38
        }
    }

    static func actionText(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.165, green: 0.102, blue: 0.063) // #2a1a10
        case .dark:   return Color(red: 0.098, green: 0.086, blue: 0.078) // #191614
        case .light:  return Color(red: 0.976, green: 0.961, blue: 0.929) // #f9f5ed
        }
    }

    static func ink(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.239, green: 0.169, blue: 0.122) // #3d2b1f
        case .dark:   return Color(red: 0.953, green: 0.929, blue: 0.882) // #f3ede1
        case .light:  return Color(red: 0.141, green: 0.122, blue: 0.102) // #241f1a
        }
    }

    static func ink2(_ mode: DuitfulThemeMode) -> Color {
        switch mode {
        case .pastel: return Color(red: 0.341, green: 0.255, blue: 0.184) // #57412f
        case .dark:   return Color(red: 0.769, green: 0.741, blue: 0.690) // #c4bdb0
        case .light:  return Color(red: 0.341, green: 0.306, blue: 0.271) // #574e45
        }
    }

    static func ringArc(_ mode: DuitfulThemeMode, tone: String) -> Color {
        if tone == "over" {
            return mode == .dark
                ? Color(red: 0.878, green: 0.447, blue: 0.467)
                : Color(red: 0.690, green: 0.180, blue: 0.227)
        }
        if tone == "warn" {
            return mode == .dark
                ? Color(red: 0.941, green: 0.694, blue: 0.478)
                : Color(red: 0.851, green: 0.467, blue: 0.141)
        }
        switch mode {
        case .pastel: return Color(red: 0.310, green: 0.541, blue: 0.471) // #4f8a78
        case .dark:   return Color(red: 0.612, green: 0.769, blue: 0.698) // #9cc4b2
        case .light:  return Color(red: 0.239, green: 0.435, blue: 0.271) // #3d6f45
        }
    }
}

// MARK: - Action contract

struct DuitfulAction: Identifiable {
    let id: String
    let title: String
    let symbol: String

    var url: URL {
        URL(string: "duitful://action/" + id) ?? URL(fileURLWithPath: "/")
    }

    static let all: [DuitfulAction] = [
        DuitfulAction(id: "spend", title: "Spend", symbol: "plus.circle.fill"),
        DuitfulAction(id: "scan", title: "Scan receipt", symbol: "camera.fill"),
        DuitfulAction(id: "split", title: "Split", symbol: "person.2.fill"),
        DuitfulAction(id: "debt", title: "Pay debt", symbol: "creditcard.fill"),
    ]

    static var primary: DuitfulAction { all[0] }
    static var scan: DuitfulAction { all[1] }
    static var split: DuitfulAction { all[2] }
    static var debt: DuitfulAction { all[3] }
    static let noSpend = DuitfulAction(id: "no-spend", title: "No spend", symbol: "flame.fill")
}

// MARK: - Timeline & Summary

struct DuitfulEntry: TimelineEntry {
    let date: Date
    let themeChoice: String
    let locked: Bool
    let status: String
    let tone: String
    let month: String
    let daysLeft: Int
    let dayFraction: Double
    let daysLeftShort: String
    let daysLeftLong: String
    let reviewCount: Int
    let reviewWord: String
    let comingUp: String
    let due1Name: String
    let due1When: String
    let due2Name: String
    let due2When: String
    let dueSub: String
    let logSpendLabel: String
    let scanLabel: String
    let splitLabel: String
    let streakDays: Int
    let streakLabel: String

    static func current(at now: Date = Date()) -> DuitfulEntry {
        let cal = Calendar.current
        let day = cal.component(.day, from: now)
        let range = cal.range(of: .day, in: .month, for: now) ?? 1..<31
        let total = max(1, range.count)
        let left = max(1, total - day + 1)
        let frac = min(1.0, max(0.08, Double(day) / Double(total)))
        let fmt = DateFormatter()
        fmt.dateFormat = "MMMM"
        let defaultMonth = fmt.string(from: now)

        let raw = UserDefaults.standard.dictionary(forKey: "duitful.widget.summary") ?? [:]
        let locked = (raw["locked"] as? Bool) ?? false
        let theme = (raw["theme"] as? String) ?? "system"
        let status = !locked ? ((raw["status"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "On track") : "Duitful"
        let tone = !locked ? ((raw["tone"] as? String) ?? "ok") : "ok"
        let month = (raw["month"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultMonth
        let daysShort = (raw["daysLeftShort"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(left)d"
        let daysLong = (raw["daysLeftLong"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(left) days left"
        let revCount = (raw["reviewCount"] as? Int) ?? 0
        let revWord = (raw["reviewWord"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "to review"
        let coming = (raw["comingUp"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Coming up"
        let d1Name = !locked ? ((raw["due1Name"] as? String) ?? "") : ""
        let d1When = !locked ? ((raw["due1When"] as? String) ?? "") : ""
        let d2Name = !locked ? ((raw["due2Name"] as? String) ?? "") : ""
        let d2When = !locked ? ((raw["due2When"] as? String) ?? "") : ""
        let dSub = !locked ? ((raw["dueSub"] as? String) ?? "") : ""
        let logLbl = (raw["logSpendLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "+ Log a spend"
        let scanLbl = (raw["scanLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Scan receipt"
        let splitLbl = (raw["splitLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Split"
        let sDays = !locked ? max(0, (raw["streakDays"] as? Int) ?? 0) : 0
        let sLbl = (!locked && sDays > 0) ? ((raw["streakLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "🔥 \(sDays)d") : ""

        return DuitfulEntry(
            date: now,
            themeChoice: theme,
            locked: locked,
            status: status,
            tone: tone,
            month: month,
            daysLeft: left,
            dayFraction: frac,
            daysLeftShort: daysShort,
            daysLeftLong: daysLong,
            reviewCount: revCount,
            reviewWord: revWord,
            comingUp: coming,
            due1Name: d1Name,
            due1When: d1When,
            due2Name: d2Name,
            due2When: d2When,
            dueSub: dSub,
            logSpendLabel: logLbl,
            scanLabel: scanLbl,
            splitLabel: splitLbl,
            streakDays: sDays,
            streakLabel: sLbl
        )
    }

    var monthWithStreak: String {
        streakLabel.isEmpty ? month : "\(month) · \(streakLabel)"
    }
}

struct DuitfulProvider: TimelineProvider {
    func placeholder(in context: Context) -> DuitfulEntry {
        DuitfulEntry.current()
    }

    func getSnapshot(in context: Context, completion: @escaping (DuitfulEntry) -> Void) {
        completion(DuitfulEntry.current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DuitfulEntry>) -> Void) {
        let now = Date()
        let nextMidnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 1),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [DuitfulEntry.current(at: now)], policy: .after(nextMidnight)))
    }
}

// MARK: - Option D Pieces

private struct DuitfulMonthRing: View {
    let entry: DuitfulEntry
    let mode: DuitfulThemeMode
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(DuitfulPalette.ink(mode).opacity(0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(entry.dayFraction))
                .stroke(
                    DuitfulPalette.ringArc(mode, tone: entry.tone),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Text(entry.daysLeftShort)
                .font(.system(size: size * 0.23, weight: .heavy, design: .rounded))
                .foregroundColor(DuitfulPalette.ink(mode))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Kira, the receipt friend (1.75.0)
//
// A small static face on the status tile, drawn with SwiftUI Shapes from
// the same 64x72 drawing as app/kira.js: proud (^^ eyes, open smile) while
// a check-in streak runs, happy otherwise. Paper = canvas, outline = the
// month ring's arc colour, face = ink, from the user's Light / Dark /
// Pastel palette. Decorative: hidden from VoiceOver. No animation.

private struct DuitfulKiraBody: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 64
        let sy = rect.height / 72
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        p.move(to: pt(12, 5))
        p.addLine(to: pt(52, 5))
        p.addQuadCurve(to: pt(57, 10), control: pt(57, 5))
        p.addLine(to: pt(57, 65))
        var x: CGFloat = 57
        var down = false
        while x > 13 {
            x -= 5.6
            p.addLine(to: pt(x, down ? 65 : 61.4))
            down.toggle()
        }
        p.addLine(to: pt(7, 65))
        p.addLine(to: pt(7, 10))
        p.addQuadCurve(to: pt(12, 5), control: pt(7, 5))
        p.closeSubpath()
        return p
    }
}

private struct DuitfulKiraFace: Shape {
    let proud: Bool
    let strokes: Bool

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 64
        let sy = rect.height / 72
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        if strokes {
            if proud {
                p.move(to: pt(20.5, 39))
                p.addQuadCurve(to: pt(27.5, 39), control: pt(24, 35))
                p.move(to: pt(36.5, 39))
                p.addQuadCurve(to: pt(43.5, 39), control: pt(40, 35))
            } else {
                p.move(to: pt(27, 45))
                p.addQuadCurve(to: pt(37, 45), control: pt(32, 50))
            }
        } else if proud {
            p.move(to: pt(26, 44))
            p.addQuadCurve(to: pt(38, 44), control: pt(32, 51))
            p.closeSubpath()
        } else {
            p.addEllipse(in: CGRect(x: rect.minX + 21.2 * sx, y: rect.minY + 35.2 * sy, width: 5.6 * sx, height: 5.6 * sy))
            p.addEllipse(in: CGRect(x: rect.minX + 37.2 * sx, y: rect.minY + 35.2 * sy, width: 5.6 * sx, height: 5.6 * sy))
        }
        return p
    }
}

private struct DuitfulKiraView: View {
    let mode: DuitfulThemeMode
    let proud: Bool

    var body: some View {
        ZStack {
            DuitfulKiraBody()
                .fill(DuitfulPalette.canvas(mode))
            DuitfulKiraBody()
                .stroke(DuitfulPalette.ringArc(mode, tone: ""), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            DuitfulKiraFace(proud: proud, strokes: false)
                .fill(DuitfulPalette.ink(mode))
            DuitfulKiraFace(proud: proud, strokes: true)
                .stroke(DuitfulPalette.ink(mode), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 24, height: 27)
        .accessibilityHidden(true)
    }
}

// MARK: - Families (Option D)

private struct DuitfulSmallView: View {
    let entry: DuitfulEntry
    let mode: DuitfulThemeMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                DuitfulMonthRing(entry: entry, mode: mode, size: 42, lineWidth: 5.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.status)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink(mode))
                        .lineLimit(1)
                    Text(entry.reviewCount > 0 ? "\(entry.reviewCount) \(entry.reviewWord)" : (!entry.streakLabel.isEmpty ? entry.streakLabel : entry.month))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink2(mode))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(entry.reviewCount > 0 ? DuitfulPalette.butter(mode) : DuitfulPalette.sage(mode))
            )

            Spacer(minLength: 0)

            Text(entry.logSpendLabel)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundColor(DuitfulPalette.actionText(mode))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    Capsule()
                        .fill(DuitfulPalette.action(mode))
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct DuitfulMediumView: View {
    let entry: DuitfulEntry
    let mode: DuitfulThemeMode

    var body: some View {
        HStack(spacing: 10) {
            Link(destination: DuitfulAction.primary.url) {
                HStack(spacing: 10) {
                    DuitfulMonthRing(entry: entry, mode: mode, size: 54, lineWidth: 6.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.status)
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink(mode))
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        Text(entry.monthWithStreak)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink2(mode))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    DuitfulKiraView(mode: mode, proud: entry.streakDays > 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(DuitfulPalette.sage(mode))
                )
            }

            Link(destination: entry.due1Name.isEmpty ? DuitfulAction.scan.url : DuitfulAction.debt.url) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.comingUp)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink2(mode))
                    if !entry.due1Name.isEmpty {
                        Text(entry.due1Name)
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink(mode))
                            .lineLimit(1)
                        Text(entry.dueSub)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink2(mode))
                            .lineLimit(1)
                    } else {
                        Text(entry.scanLabel)
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink(mode))
                            .lineLimit(1)
                        Text(entry.daysLeftLong)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink2(mode))
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(DuitfulPalette.peach(mode))
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DuitfulLargeView: View {
    let entry: DuitfulEntry
    let mode: DuitfulThemeMode

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Link(destination: DuitfulAction.primary.url) {
                    HStack(spacing: 10) {
                        DuitfulMonthRing(entry: entry, mode: mode, size: 50, lineWidth: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.status)
                                .font(.system(size: 19, weight: .heavy, design: .rounded))
                                .foregroundColor(DuitfulPalette.ink(mode))
                                .lineLimit(1)
                            Text(entry.monthWithStreak)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(DuitfulPalette.ink2(mode))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        DuitfulKiraView(mode: mode, proud: entry.streakDays > 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(DuitfulPalette.sage(mode))
                    )
                }

                Link(destination: DuitfulAction.primary.url) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entry.reviewCount)")
                            .font(.system(size: 21, weight: .heavy, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink(mode))
                        Text(entry.reviewWord)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink2(mode))
                            .lineLimit(1)
                    }
                    .padding(12)
                    .frame(width: 92)
                    .frame(maxHeight: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(DuitfulPalette.butter(mode))
                    )
                }
            }

            Link(destination: DuitfulAction.debt.url) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.comingUp)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink2(mode))
                    HStack {
                        Text(entry.due1Name.isEmpty ? entry.daysLeftLong : entry.due1Name)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink(mode))
                            .lineLimit(1)
                        Spacer()
                        Text(entry.due1When)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(DuitfulPalette.ink2(mode))
                    }
                    if !entry.due2Name.isEmpty {
                        HStack {
                            Text(entry.due2Name)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(DuitfulPalette.ink(mode))
                                .lineLimit(1)
                            Spacer()
                            Text(entry.due2When)
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundColor(DuitfulPalette.ink2(mode))
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(DuitfulPalette.peach(mode))
                )
            }

            HStack(spacing: 8) {
                Link(destination: DuitfulAction.primary.url) {
                    Text(entry.logSpendLabel)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink(mode))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(DuitfulPalette.well(mode)))
                }
                Link(destination: DuitfulAction.debt.url) {
                    Text(DuitfulAction.debt.title)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink(mode))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(DuitfulPalette.well(mode)))
                }
            }
            .frame(height: 42)

            HStack(spacing: 8) {
                Link(destination: DuitfulAction.scan.url) {
                    Text(entry.scanLabel)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundColor(DuitfulPalette.actionText(mode))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(DuitfulPalette.action(mode)))
                }
                Link(destination: DuitfulAction.split.url) {
                    Text(entry.splitLabel)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundColor(DuitfulPalette.ink(mode))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(DuitfulPalette.well(mode)))
                }
            }
            .frame(height: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Lock Screen Views

private struct DuitfulLockCircularView: View {
    let entry: DuitfulEntry

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.25), lineWidth: 5.5)
            Circle()
                .trim(from: 0, to: CGFloat(entry.dayFraction))
                .stroke(Color.primary, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(entry.daysLeftShort)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
        }
    }
}

private struct DuitfulLockRectangularView: View {
    let entry: DuitfulEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.status)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .lineLimit(1)
            Text(entry.due1Name.isEmpty ? entry.daysLeftLong : "\(entry.due1Name) · \(entry.due1When)")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .opacity(0.85)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    @ViewBuilder
    func duitfulWidgetContainer(_ mode: DuitfulThemeMode) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(DuitfulPalette.canvas(mode), for: .widget)
        } else {
            self
                .padding(12)
                .background(DuitfulPalette.canvas(mode))
        }
    }
}

struct DuitfulWidgetEntryView: View {
    var entry: DuitfulProvider.Entry

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private var mode: DuitfulThemeMode {
        DuitfulPalette.resolve(entry.themeChoice, scheme: scheme)
    }

    var body: some View {
        content.duitfulWidgetContainer(mode)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemSmall:
            DuitfulSmallView(entry: entry, mode: mode).widgetURL(DuitfulAction.primary.url)
        case .systemLarge:
            DuitfulLargeView(entry: entry, mode: mode)
        case .accessoryCircular:
            DuitfulLockCircularView(entry: entry).widgetURL(DuitfulAction.primary.url)
        case .accessoryRectangular:
            DuitfulLockRectangularView(entry: entry).widgetURL(DuitfulAction.primary.url)
        default:
            DuitfulMediumView(entry: entry, mode: mode)
        }
    }
}

// MARK: - Widget

struct DuitfulActionsWidget: Widget {
    let kind = "DuitfulActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DuitfulProvider()) { entry in
            DuitfulWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Duitful")
        .description("Month pace at a glance, upcoming bills by name, and quick shortcuts. Never shows balances or amounts.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

@available(iOS 18.0, *)
struct DuitfulLogSpendControl: ControlWidget {
    let kind = "DuitfulLogSpendControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenURLIntent(DuitfulAction.primary.url)) {
                Label("Log a spend", systemImage: "plus.circle")
            }
        }
        .displayName("Log a spend")
        .description("Open Duitful straight to add a spend.")
    }
}

@available(iOS 18.0, *)
struct DuitfulScanReceiptControl: ControlWidget {
    let kind = "DuitfulScanReceiptControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenURLIntent(DuitfulAction.scan.url)) {
                Label("Scan a receipt", systemImage: "doc.viewfinder")
            }
        }
        .displayName("Scan a receipt")
        .description("Open Duitful's receipt scanner.")
    }
}

@available(iOS 18.0, *)
struct DuitfulNoSpendControl: ControlWidget {
    let kind = "DuitfulNoSpendControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenURLIntent(DuitfulAction.noSpend.url)) {
                Label("No spend today", systemImage: "flame")
            }
        }
        .displayName("No spend today")
        .description("Check in a no-spend day to keep your Duitful streak alive.")
    }
}

@main
struct DuitfulWidgetBundle: WidgetBundle {
    var body: some Widget {
        DuitfulActionsWidget()
        KiraBoatWidget()
        if #available(iOS 18.0, *) {
            DuitfulLogSpendControl()
            DuitfulScanReceiptControl()
            DuitfulNoSpendControl()
        }
    }
}
