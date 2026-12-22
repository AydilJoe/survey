import Security
import XCTest
@testable import Runner

final class BoatKeychainTests: XCTestCase {
    func group(_ service: String) -> String? {
        var out: AnyObject?
        SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnAttributes: true] as CFDictionary, &out)
        return (out as? [String: Any])?[kSecAttrAccessGroup as String] as? String
    }
    func testHandOver() {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "vault.key"] as CFDictionary)
        XCTAssertEqual(SecItemAdd([kSecClass: kSecClassGenericPassword, kSecAttrService: "vault.key", kSecValueData: Data([1])] as CFDictionary, nil), errSecSuccess)
        print("CHECK default group", group("vault.key") ?? "nil")
        XCTAssertTrue(group("vault.key")!.hasSuffix("com.aydiljoe.duitful"))
        let s = KiraBoatShare.save(.sample)
        XCTAssertEqual(s, errSecSuccess)
        print("CHECK boat group", group("com.aydiljoe.duitful.kira-boat") ?? "nil")
        XCTAssertTrue(group("com.aydiljoe.duitful.kira-boat")!.hasSuffix("com.aydiljoe.duitful.kira-boat"))
        var again = KiraBoatPicture.sample; again.title = "Two"
        XCTAssertEqual(KiraBoatShare.save(again), errSecSuccess)
        guard case .picture(let p) = KiraBoatShare.load() else { return XCTFail("nothing") }
        XCTAssertEqual(p, again)
        KiraBoatShare.clear()
        if case .picture = KiraBoatShare.load() { XCTFail("kept") }
        XCTAssertNotNil(group("vault.key"))
        var left = KiraBoatPicture.sample; left.title = "From the app"
        XCTAssertEqual(KiraBoatShare.save(left), errSecSuccess)
    }
}
