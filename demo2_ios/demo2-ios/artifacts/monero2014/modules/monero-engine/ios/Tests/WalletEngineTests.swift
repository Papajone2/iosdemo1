import XCTest
import Security
import MoneroWalletC
@testable internal import MoneroEngine

final class WalletEngineTests: XCTestCase {
  private var engine: WalletEngine!
  private var session: WalletSession!

  override func setUpWithError() throws {
    #if !targetEnvironment(simulator)
    throw XCTSkip("Offline fixtures run only on a fresh simulator, never a physical wallet.")
    #endif
    session = WalletSession()
    engine = try WalletEngine(session: session)
    guard engine.list().isEmpty else {
      throw XCTSkip("Use a fresh simulator: existing wallet data must not be modified by tests.")
    }
  }

  override func tearDownWithError() throws {
    // A skipped test must never erase pre-existing simulator wallet data.
    if createdFixtures {
      session.set(true)
      try engine.erase()
    }
    engine = nil
  }

  private var createdFixtures = false
  private func create() throws -> [String: String] {
    createdFixtures = true
    return try engine.create("Offline fixture", "", "0", 2)
  }

  func testCreateEncryptedPersistenceReopenAndSubaddresses() throws {
    let created = try create()
    let id = try XCTUnwrap(created["id"])
    let phrase = try XCTUnwrap(created["seed"])
    XCTAssertTrue(phrase.split(separator: " ").count == 16)
    let initial = try engine.snapshot()
    XCTAssertTrue(initial["complete"] as? Bool == false)
    XCTAssertTrue(initial["available"] as? String == "0")
    let changed = try engine.subaddress()
    XCTAssertTrue((changed["addresses"] as? [String])?.count == 2)
    try engine.close()
    let reopened = try engine.open(id)
    XCTAssertTrue(reopened["address"] as? String == created["address"])
    XCTAssertTrue((reopened["addresses"] as? [String])?.count == 2)
    XCTAssertTrue(try engine.secret(id, true) == phrase)
    let keys = URL(fileURLWithPath: try engine.storage.path(id) + ".keys")
    XCTAssertTrue(try Data(contentsOf: keys).range(of: Data(phrase.utf8)) == nil)
    XCTAssertTrue(try engine.storage.root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    var item: CFTypeRef?
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.monero2014.wallet.file-passwords.v1",
      kSecAttrAccount as String: id, kSecReturnAttributes as String: true
    ]
    XCTAssertTrue(SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess)
    let attributes = item as? [String: Any]
    XCTAssertTrue(attributes?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
  }

  func testRestoreRoundTripAndNetworkIsolation() throws {
    let created = try create()
    let phrase = try XCTUnwrap(created["seed"])
    let restored = try engine.create("Restored fixture", phrase, "0", 2)
    XCTAssertTrue(restored["address"] == created["address"])
    let mainnet = try engine.create("Network fixture", phrase, "0", 0)
    XCTAssertTrue(mainnet["address"] != restored["address"])
    XCTAssertTrue(try engine.snapshot()["network"] as? String == "mainnet")
    XCTAssertTrue(engine.list().count == 3)
  }

  func testForegroundGateAndNoSendBeforeSync() throws {
    let created = try create()
    XCTAssertThrowsError(try engine.prepare(created["address"]!, "1"))
    XCTAssertThrowsError(try engine.commit("not-a-review-token"))
    session.set(false)
    XCTAssertThrowsError(try engine.snapshot())
    XCTAssertThrowsError(try engine.open(created["id"]!))
    XCTAssertThrowsError(try engine.connect("https://example.com"))
    try engine.close()
    session.set(true)
    let reopened = try engine.open(created["id"]!)
    XCTAssertTrue(reopened["address"] as? String == created["address"])
  }

  func testNodePolicyAndNativePinCompatibility() throws {
    XCTAssertNoThrow(try WalletEngine.validateNode("https://example.com:18081", tor: false))
    for url in ["http://example.com", "https://user:pass@example.com", "https://example.com?x=1"] {
      XCTAssertThrowsError(try WalletEngine.validateNode(url, tor: false))
    }
    XCTAssertThrowsError(try WalletEngine.validateNode("https://example.com", tor: true))
    XCTAssertThrowsError(try WalletEngine.validateNode("http://short.onion", tor: true))
    XCTAssertNoThrow(try WalletEngine.validateNode("http://" + String(repeating: "a", count: 56) + ".onion:18081", tor: true))
    let salt = "000102030405060708090a0b0c0d0e0f"
    // Same synthetic test vector as the existing Android instrumentation.
    XCTAssertTrue(try MoneroEngineModule.deriveSecret("2468", salt, 60000) ==
      "087e515636df1651b1884148d6f8fe469d1cb3f79dafc9b436f6aac0711cdb4c")
    XCTAssertTrue(try MoneroEngineModule.deriveSecret("Ａbcdefgh", salt, 60000) ==
      MoneroEngineModule.deriveSecret("Abcdefgh", salt, 60000))
  }

  func testCancellationBeforeBroadcastDoesNotStrandAnUnsentPayment() throws {
    let id = UUID().uuidString.lowercased()
    let hash = String(repeating: "a", count: 64)
    let storage = engine.storage
    defer { try? storage.update { $0.broadcasts.removeValue(forKey: id) } }
    XCTAssertThrowsError(try storage.recordBroadcast(id, hash) {
      XCTAssertTrue(storage.catalog.broadcasts[id] == hash)
      session.set(false)
      try session.check()
    })
    XCTAssertNil(storage.catalog.broadcasts[id])
    XCTAssertNil(try WalletStorage().catalog.broadcasts[id])
    session.set(true)
    try storage.recordBroadcast(id, hash, checkForeground: session.check)
    XCTAssertTrue(try WalletStorage().catalog.broadcasts[id] == hash,
      "Once broadcasting may start, its warning must survive restart until the outcome is known.")
  }

  func testInvalidRestoreLeavesExistingWalletAndPasswordsIntact() throws {
    let original = try create()
    let id = try XCTUnwrap(original["id"])
    try engine.close()
    let before = try FileManager.default.contentsOfDirectory(atPath: engine.storage.root.path).sorted()
    XCTAssertThrowsError(try engine.create("Invalid fixture", String(repeating: "not-a-seed ", count: 16), "0", 2))
    XCTAssertTrue(engine.list().count == 1)
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: engine.storage.root.path).sorted() == before)
    XCTAssertTrue(try engine.open(id)["address"] as? String == original["address"])
  }

  func testDamagedWalletKeysFailClosedAndCanReopenTheRestoredFixture() throws {
    let original = try create()
    let id = try XCTUnwrap(original["id"])
    try engine.close()
    let file = URL(fileURLWithPath: try engine.storage.path(id) + ".keys")
    let encrypted = try Data(contentsOf: file)
    try Data("invalid wallet fixture".utf8).write(to: file, options: [.atomic, .completeFileProtection])
    XCTAssertThrowsError(try engine.open(id))
    XCTAssertThrowsError(try engine.snapshot())
    try encrypted.write(to: file, options: [.atomic, .completeFileProtection])
    XCTAssertTrue(try engine.open(id)["address"] as? String == original["address"])
  }

  func testDeletingSelectedWalletPreservesTheOtherWallet() throws {
    let first = try create()
    let second = try engine.create("Second fixture", "", "0", 2)
    let firstId = try XCTUnwrap(first["id"])
    let secondId = try XCTUnwrap(second["id"])
    try engine.remove(secondId)
    XCTAssertTrue(engine.list().count == 1)
    XCTAssertThrowsError(try engine.open(secondId))
    XCTAssertTrue(try engine.open(firstId)["address"] as? String == first["address"])
    XCTAssertTrue(try engine.storage.password(firstId).isEmpty == false)
    XCTAssertThrowsError(try engine.storage.password(secondId))
  }

  func testLegacy25WordRecoveryAndSubaddresses() throws {
    let id = UUID().uuidString.lowercased()
    let storage = engine.storage
    defer { try? storage.removeFiles(id) }
    let manager = MONERO_WalletManagerFactory_getWalletManager()
    let legacy = try XCTUnwrap(MONERO_WalletManager_createWallet(manager, try storage.path(id),
      try storage.password(id, create: true), "English", 2))
    XCTAssertTrue(MONERO_Wallet_status(legacy) == 0)
    let raw = try XCTUnwrap(MONERO_Wallet_seed(legacy, ""))
    let phrase = String(cString: raw)
    MONERO_free(UnsafeMutableRawPointer(mutating: raw))
    XCTAssertTrue(MONERO_WalletManager_closeWallet(manager, legacy, true))
    XCTAssertTrue(phrase.split(separator: " ").count == 25)
    createdFixtures = true
    let restored = try engine.create("Legacy fixture", phrase, "0", 2)
    let restoredId = try XCTUnwrap(restored["id"])
    XCTAssertTrue(try engine.secret(restoredId, true) == phrase)
    XCTAssertTrue((try engine.subaddress()["addresses"] as? [String])?.count == 2)
    try engine.close()
    XCTAssertTrue(try engine.open(restoredId)["address"] as? String == restored["address"])
  }
}

final class WalletNodeConnectivityTests: XCTestCase {
  private func probe(_ network: Int) throws {
    #if !targetEnvironment(simulator)
    throw XCTSkip("Read-only node diagnostics are simulator-only.")
    #endif
    let session = WalletSession()
    let engine = try WalletEngine(session: session)
    guard engine.list().isEmpty else { throw XCTSkip("Use a fresh simulator.") }
    defer { try? engine.erase() }
    let created = try engine.create("Unfunded connection fixture", "", "0", network)
    let id = try XCTUnwrap(created["id"])
    let before = try engine.snapshot()
    let node = try XCTUnwrap(before["daemon"] as? String)
    for cycle in 0..<2 {
      try engine.connect(node)
      XCTAssertGreaterThan(try XCTUnwrap(engine.snapshot()["target"] as? Double), 0,
        "The native iOS engine must obtain a real daemon height; this is not a transfer test.")
      XCTAssertTrue((try engine.subaddress()["addresses"] as? [String])?.count == cycle + 2)
      try engine.close()
      XCTAssertTrue(try engine.open(id)["address"] as? String == created["address"])
    }
  }

  func testReadOnlyMainnetNodeHandshakeAndCloseReopen() throws { try probe(0) }
  func testReadOnlyStagenetNodeHandshakeAndCloseReopen() throws { try probe(2) }
}
