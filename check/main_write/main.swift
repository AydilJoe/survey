import Foundation
import Security
SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "vault.key"] as CFDictionary)
print("CHECK app keeps a key:", SecItemAdd([kSecClass: kSecClassGenericPassword, kSecAttrService: "vault.key", kSecValueData: Data([1])] as CFDictionary, nil))
if CommandLine.arguments.contains("clear") { KiraBoatShare.clear(); print("CHECK app clears") }
else { var p = KiraBoatPicture.sample; p.title = "From the app"; print("CHECK app saves:", KiraBoatShare.save(p)) }
