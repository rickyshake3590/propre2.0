// For make_update.command. The key is a file with one line of base64, only readable by its owner.
//   sign new KEYFILE            makes a key
//   sign public KEYFILE         prints the public half, for ProPreUpdateKey in app/Info.plist
//   sign make KEYFILE ZIP OUT   writes the signature and then the zip
//   sign check PUBLIC FILE      is this file good?
import CryptoKit
import Foundation
let a = CommandLine.arguments
func stop(_ text: String) -> Never { FileHandle.standardError.write((text + "\n").data(using: .utf8)!); exit(1) }
func key(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8), let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { stop("The update key could not be read: \(path)") }
    return key
}
switch (a.count > 1 ? a[1] : "", a.count) {
case ("new", 3):
    let line = (Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString() + "\n").data(using: .utf8)!
    let file = open(a[2], O_WRONLY | O_CREAT | O_EXCL, 0o600)   // never over an existing key
    guard file >= 0, line.withUnsafeBytes({ write(file, $0.baseAddress, $0.count) }) == line.count else { stop("The key could not be made.") }
case ("public", 3): print(key(a[2]).publicKey.rawRepresentation.base64EncodedString())
case ("make", 5):
    guard let zip = FileManager.default.contents(atPath: a[3]), let mark = try? key(a[2]).signature(for: zip),
          (try? (mark + zip).write(to: URL(fileURLWithPath: a[4]))) != nil else { stop("The update could not be signed.") }
case ("check", 4):
    guard let raw = Data(base64Encoded: a[2]), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw), let all = FileManager.default.contents(atPath: a[3]),
          all.count > 64, key.isValidSignature(all.prefix(64), for: all.dropFirst(64)) else { stop("The update file is not good.") }
default: stop("Unknown command")
}
