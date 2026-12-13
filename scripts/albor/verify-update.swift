// Verify the final DMG against the Ed25519 key trusted by existing Albor installs.
import CryptoKit
import Foundation

func reject(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("Release blocked. \(reason)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 4 else { reject("Expected app, DMG and Ed25519 signature.") }
guard let info = NSDictionary(contentsOfFile: args[1] + "/Contents/Info.plist"),
      info["CFBundleIdentifier"] as? String == "org.alborbrowser.albor",
      info["SUFeedURL"] as? String == "https://edoisbetter.github.io/albor/appcast.xml",
      let encoded = info["SUPublicEDKey"] as? String,
      encoded == "YB9hoCCJV3FLAP5E3iYPVDxKoDTPWZce1lCMqThWoXE=",
      let raw = Data(base64Encoded: encoded),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
else { reject("Albor bundle, feed or Sparkle key changed. Review the migration first.") }

guard let data = try? Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe),
      !data.isEmpty, let signature = Data(base64Encoded: args[3]),
      key.isValidSignature(signature, for: data)
else { reject("Invalid Sparkle signature or missing disk image.") }
print("sparkle:edSignature=\"\(signature.base64EncodedString())\" length=\"\(data.count)\"")
