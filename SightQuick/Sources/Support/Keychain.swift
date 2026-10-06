import Foundation
import Security

/// Minimal Keychain helper for small, persistent values that should survive an
/// app reinstall (so credits + the "first target free" grant can't be farmed by
/// deleting and reinstalling).
enum Keychain {
    /// Keychain service namespace. Production never changes it; unit tests point
    /// it at a throwaway per-test namespace so they never touch the real ledger.
    nonisolated(unsafe) static var service = "com.blainemiller.SightQuick.credits"

    #if DEBUG
    /// UI-test backend: when non-nil every read/write goes to this dictionary
    /// instead of the real Keychain (`-UITestMode` sets it to `[:]` before any
    /// store is built), so XCUITest runs never touch the simulator's ledger.
    nonisolated(unsafe) static var memory: [String: Data]?
    private static func memoryKey(_ key: String) -> String { "\(service)/\(key)" }
    #endif

    static func data(_ key: String) -> Data? {
        #if DEBUG
        if let memory { return memory[memoryKey(key)] }
        #endif
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func set(_ value: Data, _ key: String) {
        #if DEBUG
        if memory != nil { memory?[memoryKey(key)] = value; return }
        #endif
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = value
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    /// Removes one item (tests use this to clean up their namespace).
    static func delete(_ key: String) {
        #if DEBUG
        if memory != nil { memory?[memoryKey(key)] = nil; return }
        #endif
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Removes every item in the current `service` namespace.
    static func deleteAll() {
        #if DEBUG
        if memory != nil { memory = memory?.filter { !$0.key.hasPrefix("\(service)/") }; return }
        #endif
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func string(_ key: String) -> String? { data(key).flatMap { String(data: $0, encoding: .utf8) } }
    static func setString(_ value: String, _ key: String) { set(Data(value.utf8), key) }
    static func int(_ key: String) -> Int? { string(key).flatMap(Int.init) }
    static func setInt(_ value: Int, _ key: String) { setString(String(value), key) }
    static func bool(_ key: String) -> Bool { string(key) == "1" }
    static func setBool(_ value: Bool, _ key: String) { setString(value ? "1" : "0", key) }
}
