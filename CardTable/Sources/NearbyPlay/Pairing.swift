#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// How two phones that have never met agree on a key, with a number people can compare.
///
/// The guest commits to its half before it sees the host's, so someone in between can't
/// search for keys that give both phones the same number. They get one guess in 10,000.
struct Pairing {
    /// One phone's half.
    struct Half: Codable, Equatable {
        let publicKey: Data
        let nonce: Data
    }

    private let privateKey = Curve25519.KeyAgreement.PrivateKey()
    let half: Half

    init() {
        let nonce = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        half = Half(publicKey: privateKey.publicKey.rawRepresentation, nonce: nonce)
    }

    static func commitment(to half: Half, name: String) -> Data {
        digest("commitment", [half.publicKey, half.nonce, Data(name.utf8)])
    }

    struct Agreement {
        /// Four digits, shown on both phones.
        let code: String
        let key: SymmetricKey
    }

    /// Both phones call this with the same guest and host halves.
    func agree(guest: Half, host: Half, name: String) throws -> Agreement {
        let other = half == guest ? host : guest
        let secret = try privateKey.sharedSecretFromKeyAgreement(
            with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: other.publicKey))
        let transcript = [guest.publicKey, guest.nonce, host.publicKey, host.nonce, Data(name.utf8)]
        let number = Self.digest("code", transcript).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let digits = String(number % 10_000)
        return Agreement(
            code: String(repeating: "0", count: 4 - digits.count) + digits,
            key: secret.hkdfDerivedSymmetricKey(
                using: SHA256.self, salt: Self.digest("key", transcript), sharedInfo: Data(),
                outputByteCount: 32))
    }

    /// Lengths are included, so moving a byte from one part to the next changes the result.
    private static func digest(_ purpose: String, _ parts: [Data]) -> Data {
        var hash = SHA256()
        for part in [Data(purpose.utf8)] + parts {
            withUnsafeBytes(of: UInt32(part.count).bigEndian) { hash.update(bufferPointer: $0) }
            hash.update(data: part)
        }
        return Data(hash.finalize())
    }
}
#endif
