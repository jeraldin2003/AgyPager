import CryptoKit
import Foundation
import React

@objc(AgyCrypto)
final class AgyCrypto: NSObject {
    @objc
    static func requiresMainQueueSetup() -> Bool { false }

    @objc(hmacSha256:message:resolver:rejecter:)
    func hmacSha256(
        _ keyBase64: String,
        message: String,
        resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        guard let keyData = Data(base64Encoded: keyBase64) else {
            rejecter("CRYPTO_ERROR", "Invalid base64 secret", nil)
            return
        }
        let key = SymmetricKey(data: keyData)
        let code = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        resolver(Data(code).base64EncodedString())
    }
}
