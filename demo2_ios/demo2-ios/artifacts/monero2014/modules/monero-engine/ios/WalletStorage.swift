import Foundation
import Security

struct WalletFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

func requireWallet(_ condition: Bool, _ message: String) throws {
  if !condition { throw WalletFailure(message) }
}

struct WalletAccount: Codable {
  var id: String
  var name: String
  var iconId = "monero"
  var network: Int
  var needsCustomization = true
}

struct WalletCatalog: Codable {
  var accounts: [WalletAccount] = []
  var selected: String?
  var tor = false
  var daemons: [String: String] = [:]
  var broadcasts: [String: String] = [:]
  var reported: [String] = []
}

final class WalletStorage {
  let root: URL
  private(set) var catalog: WalletCatalog
  private let service = "com.monero2014.wallet.file-passwords.v1"
  private var catalogURL: URL { root.appendingPathComponent("catalog.json") }

  init() throws {
    let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    root = base.appendingPathComponent("MoneroWallet", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var excluded = root
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try excluded.setResourceValues(values)
    let url = root.appendingPathComponent("catalog.json")
    catalog = FileManager.default.fileExists(atPath: url.path)
      ? try JSONDecoder().decode(WalletCatalog.self, from: Data(contentsOf: url))
      : WalletCatalog()
  }

  func update(_ edit: (inout WalletCatalog) -> Void) throws {
    var next = catalog
    edit(&next)
    try JSONEncoder().encode(next).write(to: catalogURL, options: [.atomic, .completeFileProtection])
    catalog = next
  }

  func recordBroadcast(_ id: String, _ hash: String, checkForeground: () throws -> Void) throws {
    try update { $0.broadcasts[id] = hash }
    do {
      try checkForeground()
    } catch {
      // No network call has happened, so cancellation has a known, unsent outcome.
      try update { $0.broadcasts.removeValue(forKey: id) }
      throw error
    }
  }

  func path(_ id: String) throws -> String {
    try requireWallet(UUID(uuidString: id)?.uuidString.lowercased() == id, "Invalid wallet identifier.")
    return root.appendingPathComponent(id).path
  }

  private func query(_ id: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service, kSecAttrAccount as String: id,
     kSecAttrSynchronizable as String: false]
  }

  func password(_ id: String, create: Bool = false) throws -> String {
    var q = query(id)
    if create {
      var bytes = [UInt8](repeating: 0, count: 32)
      try requireWallet(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess, "Secure randomness unavailable.")
      let value = Data(bytes).base64EncodedString()
      bytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
      q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      q[kSecValueData as String] = Data(value.utf8)
      try requireWallet(SecItemAdd(q as CFDictionary, nil) == errSecSuccess, "Could not protect wallet password.")
      return value
    }
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    try requireWallet(SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, "Wallet password unavailable. Unlock the device.")
    guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
      throw WalletFailure("Wallet password unreadable.")
    }
    return value
  }

  func removeFiles(_ id: String) throws {
    _ = try path(id)
    for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      where url.lastPathComponent == id || url.lastPathComponent.hasPrefix(id + ".") {
      try FileManager.default.removeItem(at: url)
    }
    let status = SecItemDelete(query(id) as CFDictionary)
    try requireWallet(status == errSecSuccess || status == errSecItemNotFound, "Could not remove wallet password.")
  }
}
