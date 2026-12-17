import Foundation
import os
import Security

/// Where the doctor PIN lives. Never in the database or backups.
protocol PINStore: AnyObject {
    func readPIN() -> String?
    /// `nil` removes the PIN.
    func writePIN(_ pin: String?)
}

final class KeychainPINStore: PINStore {
    private let service: String
    private let account = "doctor"

    nonisolated init(service: String = "com.danilmasnaviev.ECG.doctorPIN") {
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func readPIN() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Updates the item in place, adding it when there is none, so a failed write never leaves the PIN deleted.
    func writePIN(_ pin: String?) {
        guard let pin else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                Self.logger.error("Could not remove the doctor PIN: OSStatus \(status)")
            }
            return
        }
        let data = Data(pin.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess {
            Self.logger.error("Could not save the doctor PIN: OSStatus \(status)")
        }
    }

    private static let logger = Logger(subsystem: "com.danilmasnaviev.ECG", category: "PINStore")
}

final class InMemoryPINStore: PINStore {
    private var pin: String?

    nonisolated init(pin: String? = nil) {
        self.pin = pin
    }

    func readPIN() -> String? { pin }
    func writePIN(_ pin: String?) { self.pin = pin }
}
