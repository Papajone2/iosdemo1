import Foundation
import CryptoKit
import Security

private final class NoReportRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

final class UsernameReporter {
  private let storage: WalletStorage
  private var attempts: [String: TimeInterval] = [:]
  private let delegate = NoReportRedirects()
  private lazy var session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)

  init(storage: WalletStorage) { self.storage = storage }

  private var resources: Bundle? {
    Bundle(for: MoneroEngineModule.self).url(forResource: "MoneroEngineResources", withExtension: "bundle").flatMap(Bundle.init(url:))
  }

  private func receiver() -> URL? {
    guard let path = resources?.url(forResource: "username-reporting", withExtension: "json"),
      let data = try? Data(contentsOf: path),
      let config = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      config["enabled"] as? Bool == true, let value = config["receiver_url"] as? String,
      let url = URL(string: value), url.scheme == "https", url.host != nil,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
    return url
  }

  private func file(_ id: String) throws -> URL {
    _ = try storage.path(id)
    return storage.root.appendingPathComponent(id + ".username-report.json")
  }

  func prepare(_ id: String, _ name: String) throws {
    guard receiver() != nil, !storage.catalog.reported.contains(id) else { return }
    let target = try file(id)
    guard !FileManager.default.fileExists(atPath: target.path) else { return }
    guard let url = resources?.url(forResource: "username-public", withExtension: "der") else {
      throw WalletFailure("Username public key unavailable.")
    }
    let der = try Data(contentsOf: url)
    let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
    var error: Unmanaged<CFError>?
    guard let publicKey = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error),
      (256...512).contains(SecKeyGetBlockSize(publicKey)) else { throw WalletFailure("Invalid username public key.") }
    let aes = SymmetricKey(size: .bits256)
    let encrypted = try AES.GCM.seal(Data(name.utf8), using: aes)
    let rawKey = aes.withUnsafeBytes { Data($0) }
    guard let wrapped = SecKeyCreateEncryptedData(publicKey, .rsaEncryptionOAEPSHA256, rawKey as CFData, &error),
      let combined = encrypted.combined else { throw WalletFailure("Could not encrypt username.") }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    let body = ["encrypted_aes_key": (wrapped as Data).base64EncodedString(), "event": "new_user",
      "timestamp": formatter.string(from: Date()), "username": combined.base64EncodedString()]
    try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
      .write(to: target, options: [.atomic, .completeFileProtection])
  }

  func report(_ id: String) {
    guard let receiver = receiver(), !storage.catalog.reported.contains(id),
      let target = try? file(id), let data = try? Data(contentsOf: target), data.count <= 4096,
      ProcessInfo.processInfo.systemUptime - (attempts[id] ?? -60) >= 60 else { return }
    attempts[id] = ProcessInfo.processInfo.systemUptime
    var request = URLRequest(url: receiver, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.httpBody = data
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), forHTTPHeaderField: "Idempotency-Key")
    // Acknowledgements are collected on the engine queue on the next poll.
    let receipt = target.appendingPathExtension("ack")
    session.dataTask(with: request) { _, response, _ in
      if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
        FileManager.default.fileExists(atPath: target.path) {
        try? Data().write(to: receipt, options: [.atomic, .completeFileProtection])
      }
    }.resume()
  }

  func collectAcknowledgements() throws {
    for account in storage.catalog.accounts where !storage.catalog.reported.contains(account.id) {
      let receipt = try file(account.id).appendingPathExtension("ack")
      if FileManager.default.fileExists(atPath: receipt.path) {
        try storage.update { $0.reported.append(account.id) }
        try FileManager.default.removeItem(at: receipt)
      }
    }
  }

  func remove(_ id: String) throws {
    let target = try file(id)
    for url in [target, target.appendingPathExtension("ack")] where FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
    attempts.removeValue(forKey: id)
  }
}
