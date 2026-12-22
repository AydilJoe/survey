//  KiraBoatShare.swift
//  In both the app and the widget extension: how "Kira's boat" gets its
//  picture (lib/widget/boat_widget.dart decides what may be in it: rounded
//  numbers and a short title, never an amount).
//
//  Through a shared Keychain group, not an App Group: it needs nothing set up
//  in the Apple developer account. The app's entitlements list its own group
//  first, so everything else it saves stays out of the widget's reach
//  (Runner.entitlements); the widget can open this one group only.

import Foundation
import Security

struct KiraBoatPicture: Codable, Equatable {
    var level = 0.3
    var drift = 0.4
    var cleared = 0
    var goals = 0.0
    /// Kira's pet level, 0...5.
    var step = 0
    var buoys = 0
    var mist = false
    var owes = true
    var debts = true
    var mood = "happy"
    var title = ""
    /// yyyy-MM-dd: from this day the numbers are too old to show.
    var restOn = ""
    var restTitle = ""
    /// What Kira wears; nil for plain Kira, and in a picture saved by an
    /// older version.
    var dress: KiraBoatDress?

    /// Nothing to show: mist, and Kira asleep.
    static func resting(_ title: String) -> KiraBoatPicture {
        KiraBoatPicture(level: 0.5, drift: 0, mist: true, mood: "sleepy", title: title)
    }

    /// For the widget gallery: made up.
    static let sample = KiraBoatPicture(
        level: 0.3, drift: 0.6, cleared: 45, goals: 0.6, step: 2, buoys: 2, title: "Sailing steady")
}

/// A dressed Kira as shapes to draw, back to front (boatDress in
/// lib/widget/boat_widget.dart): names, reasons and amounts are not in it.
struct KiraBoatDress: Codable, Equatable {
    /// [path, fill, line, line width]; colours are ARGB, 0 for none.
    struct Shape: Codable, Equatable {
        var path: String
        var fill: UInt32
        var line: UInt32
        var width: Double

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            path = try c.decode(String.self)
            fill = try c.decode(UInt32.self)
            line = try c.decode(UInt32.self)
            width = try c.decode(Double.self)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(path)
            try c.encode(fill)
            try c.encode(line)
            try c.encode(width)
        }
    }

    /// [bit, x as a share of the width, y, 1 when y is from the top and not
    /// from the water, scale, turn, alpha].
    struct Mark: Codable, Equatable {
        var bit: String
        var x: Double
        var y: Double
        var sky: Bool
        var scale: Double
        var turn: Double
        var alpha: Double

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            bit = try c.decode(String.self)
            x = try c.decode(Double.self)
            y = try c.decode(Double.self)
            sky = try c.decode(Int.self) == 1
            scale = try c.decode(Double.self)
            turn = try c.decode(Double.self)
            alpha = try c.decode(Double.self)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(bit)
            try c.encode(x)
            try c.encode(y)
            try c.encode(sky ? 1 : 0)
            try c.encode(scale)
            try c.encode(turn)
            try c.encode(alpha)
        }
    }

    /// Kira's size in the boat.
    var scale: Double
    /// Behind the boat, at its front, Kira, whoever came along, and what
    /// goes over the near side.
    var back: [Shape]
    var bow: [Shape]
    var kira: [Shape]
    /// Kira asleep in the same clothes, for when the numbers are too old.
    var rest: [Shape]
    var mate: [Shape]
    var mateLeft: Bool
    var over: [Shape]
    /// The boat's near side, inside and outline; nil for the white one.
    var hull: [UInt32]?
    var print: [Shape]?
    var shore: [Shape]
    var tint: UInt32
    var night: Bool
    var behind: [Mark]
    var front: [Mark]
    var bits: [String: [Shape]]
}

enum KiraBoatShare {
    static let kind = "KiraBoatWidget"
    private static let service = "com.aydiljoe.duitful.kira-boat"

    enum Loaded {
        case picture(KiraBoatPicture)
        case nothing
        /// Restarted and not unlocked yet: the Keychain is still closed.
        case closed
    }

    private static func query(_ group: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "picture",
        ]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    /// The widget's side. The shared group is the only one it lists.
    static func load() -> Loaded {
        var q = query(nil)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess:
            guard let data = out as? Data,
                  let p = try? JSONDecoder().decode(KiraBoatPicture.self, from: data) else { return .nothing }
            return .picture(p)
        case errSecInteractionNotAllowed:
            return .closed
        default:
            return .nothing
        }
    }

    /// The app's side.
    @discardableResult
    static func save(_ picture: KiraBoatPicture) -> OSStatus {
        guard let group = sharedGroup(), let data = try? JSONEncoder().encode(picture) else {
            return errSecMissingEntitlement
        }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            // The widget redraws while the phone is locked.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let q = query(group)
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status != errSecItemNotFound { return status }
        return SecItemAdd(q.merging(attrs) { $1 } as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(query(nil) as CFDictionary)
    }

    /// "<team>.com.aydiljoe.duitful.kira-boat". The team's prefix is read off
    /// an item of the app's own, so it is never written down here.
    private static func sharedGroup() -> String? {
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service + ".probe",
            kSecAttrAccount as String: "probe",
        ]
        var q = probe
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        var status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound {
            var add = probe
            add[kSecValueData as String] = Data()
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecReturnAttributes as String] = true
            status = SecItemAdd(add as CFDictionary, &out)
        }
        guard status == errSecSuccess,
              let group = (out as? [String: Any])?[kSecAttrAccessGroup as String] as? String,
              let dot = group.firstIndex(of: ".") else { return nil }
        return String(group[..<dot]) + "." + service
    }
}
