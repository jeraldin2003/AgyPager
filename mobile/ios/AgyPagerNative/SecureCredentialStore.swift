import Foundation
import React
import Security

@objc(AgySecureCredentialStore)
final class AgySecureCredentialStore: NSObject {
    private let service = "com.agypager.mobile.credentials"
    private let pairingAccount = "pairing"
    private let sequenceAccount = "sequence"
    private let deviceAccount = "deviceId"

    @objc
    static func requiresMainQueueSetup() -> Bool { false }

    @objc(loadPairing:rejecter:)
    func loadPairing(
        _ resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        guard let data = readItem(account: pairingAccount),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            resolver(nil)
            return
        }
        resolver(obj)
    }

    @objc(savePairing:resolver:rejecter:)
    func savePairing(
        _ pairing: NSDictionary,
        resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        do {
            let data = try JSONSerialization.data(withJSONObject: pairing)
            try writeItem(data, account: pairingAccount)
            resolver(nil)
        } catch {
            rejecter("KEYCHAIN_ERROR", error.localizedDescription, error)
        }
    }

    @objc(clearPairing:rejecter:)
    func clearPairing(
        _ resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        deleteItem(account: pairingAccount)
        resolver(nil)
    }

    @objc(reserveNextSequence:rejecter:)
    func reserveNextSequence(
        _ resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        let current = readItem(account: sequenceAccount)
            .flatMap { String(data: $0, encoding: .utf8) }
            .flatMap(UInt64.init) ?? 0
        let next = current + 1
        do {
            try writeItem(Data(String(next).utf8), account: sequenceAccount)
            resolver(NSNumber(value: next))
        } catch {
            rejecter("KEYCHAIN_ERROR", error.localizedDescription, error)
        }
    }

    @objc(getOrCreateDeviceId:rejecter:)
    func getOrCreateDeviceId(
        _ resolver: RCTPromiseResolveBlock,
        rejecter: RCTPromiseRejectBlock
    ) {
        if let existing = readItem(account: deviceAccount).flatMap({ String(data: $0, encoding: .utf8) }) {
            resolver(existing)
            return
        }
        let created = UUID().uuidString.lowercased()
        try? writeItem(Data(created.utf8), account: deviceAccount)
        resolver(created)
    }

    private func readItem(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    private func writeItem(_ data: Data, account: String) throws {
        deleteItem(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private func deleteItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
