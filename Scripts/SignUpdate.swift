import Foundation
import CryptoKit
import Darwin

// Developer tool, never built into the app. Keep the private key outside the checkout.
let home = FileManager.default.homeDirectoryForCurrentUser
let dir = home.appendingPathComponent("Library/Application Support/SamsungNotesForMacReleaseSigning")
let keyURL = dir.appendingPathComponent("publisher.ed25519")
let args = Array(CommandLine.arguments.dropFirst())
func fail(_ message:String) -> Never {
    FileHandle.standardError.write(Data((message+"\n").utf8))
    exit(1)
}
umask(0o077)
if args == ["--create-key"] {
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.write(to:keyURL,options:.withoutOverwriting)
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
guard args.count == 4 else { fail("Usage: SignUpdate.swift VERSION DMG CHANGELOG OUTPUT") }
let version=args[0], dmg=URL(fileURLWithPath:args[1])
guard dmg.lastPathComponent == "Samsung-Notes-for-Mac-Unofficial-\(version)-arm64.dmg" else { fail("Unexpected filename.") }
let key = try Curve25519.Signing.PrivateKey(rawRepresentation:Data(contentsOf:keyURL))
let trusted = try String(contentsOfFile:"Sources/UpdateTrust.swift",encoding:.utf8)
guard trusted.contains("\"\(key.publicKey.rawRepresentation.base64EncodedString())\"") else { fail("Signing key mismatch.") }
let notes = try String(contentsOfFile:args[2],encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
let image = try Data(contentsOf:dmg,options:.mappedIfSafe)
let digest = SHA256.hash(data:image).map{String(format:"%02x",$0)}.joined()
let record:[String:Any] = [
    "product":"local.tabnotes.reader", "version":version, "notes":notes,
    "size":image.count, "sha256":digest, "platform":"macos-arm64"
]
let payload = try JSONSerialization.data(withJSONObject:record,options:[.sortedKeys])
let signature = try key.signature(for:payload)
let envelope = ["payload":payload.base64EncodedString(), "signature":signature.base64EncodedString()]
let data = try JSONSerialization.data(withJSONObject:envelope,options:[.sortedKeys,.prettyPrinted])
try data.write(to:URL(fileURLWithPath:args[3]),options:.atomic)
print("Signed \(version) (\(image.count) bytes)")
