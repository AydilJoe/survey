import Foundation
import Security
switch KiraBoatShare.load() {
case .picture(let p): print("CHECK widget side reads:", p.title)
case .nothing: print("CHECK widget side: nothing")
case .closed: print("CHECK widget side: closed")
}
var out: AnyObject?
let s = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: "vault.key", kSecReturnData: true] as CFDictionary, &out)
print("CHECK widget side asks for the vault's key:", s == errSecItemNotFound ? "not found (good)" : "status \(s)")
