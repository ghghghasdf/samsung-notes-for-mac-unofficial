import Foundation
import Security

enum CredentialError: Error { case status(OSStatus) }

/// Only for sessions started in this reader. Never query the legacy app's items.
enum CredentialVault {
    static func perform(_ operation: String, service: String, data: Data? = nil) throws -> Data? {
        let item = try key(for: service)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: item,
            kSecAttrAccount as String: "Samsung Notes for Mac Unofficial"
        ]
        switch operation {
        case "load":
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess else { throw CredentialError.status(status) }
            guard let bytes = result as? Data else { throw CredentialError.status(errSecDecode) }
            return bytes
        case "save":
            guard let data else { throw CredentialError.status(errSecParam) }
            let change = [kSecValueData as String: data]
            var status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
            if status == errSecItemNotFound {
                query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                query[kSecValueData as String] = data
                status = SecItemAdd(query as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw CredentialError.status(status) }
        case "delete":
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialError.status(status) }
        default:
            throw CredentialError.status(errSecParam)
        }
        return nil
    }

    static func key(for service: String) throws -> String {
        switch service {
        case NativeAuthStore.service: return "local.tabnotes.reader.samsung.auth"
        case SessionStore.service: return "local.tabnotes.reader.samsung.session"
        default: throw CredentialError.status(errSecParam)
        }
    }
}
