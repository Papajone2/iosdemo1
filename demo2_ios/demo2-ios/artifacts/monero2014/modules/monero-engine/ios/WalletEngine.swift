import Foundation
import MoneroWalletC

final class WalletEngine {
  let storage: WalletStorage
  private var wallet: UnsafeMutableRawPointer?
  private var selected: String?
  private var pending: UnsafeMutableRawPointer?
  private var quote: [String: String]?
  private var connected = false
  private var refreshStarted = false
  private var closeFailed = false
  private var network: Int32 = 2
  private let session: WalletSession
  private lazy var reporter = UsernameReporter(storage: storage)
  private var usernameReceipt = false
  private var manager: UnsafeMutableRawPointer? { MONERO_WalletManagerFactory_getWalletManager() }

  init(session: WalletSession) throws {
    self.session = session
    storage = try WalletStorage()
    MONERO_WalletManagerFactory_setLogLevel(-1)
  }

  func requireForeground() throws {
    try session.check()
  }

  private func text(_ value: UnsafePointer<CChar>?) throws -> String {
    guard let value else { throw WalletFailure("Native engine returned no data.") }
    defer { MONERO_free(UnsafeMutableRawPointer(mutating: value)) }
    return String(cString: value)
  }

  private func current() throws -> UnsafeMutableRawPointer {
    try requireForeground()
    guard let wallet else { throw WalletFailure("Unlock and select a native wallet first.") }
    return wallet
  }

  private func checked(_ value: UnsafeMutableRawPointer?) throws -> UnsafeMutableRawPointer {
    guard let value, MONERO_Wallet_status(value) == 0 else {
      throw WalletFailure("Native wallet operation failed. Check the phrase, height or wallet files.")
    }
    return value
  }

  private func store() throws {
    let w = try current()
    pauseRefreshAndWait(w)
    defer { resumeRefresh(w) }
    try requireWallet(MONERO_Wallet_store(w, ""), "Wallet persistence failed; stop and keep your recovery backup.")
  }

  private func pauseRefreshAndWait(_ w: UnsafeMutableRawPointer) {
    guard refreshStarted else { return }
    MONERO_Wallet_pauseRefresh(w)
    MONERO_Wallet_stop(w)
    MONERO_Wallet_setOffline(w, true)
    // pauseRefresh only flips a flag. Synchronous refresh joins its mutex;
    // offline mode makes that barrier return without starting another scan.
    _ = MONERO_Wallet_refresh(w)
  }

  private func resumeRefresh(_ w: UnsafeMutableRawPointer) {
    guard refreshStarted, connected, (try? requireForeground()) != nil else { return }
    MONERO_Wallet_setOffline(w, false)
    MONERO_Wallet_startRefresh(w)
    MONERO_Wallet_refreshAsync(w)
  }

  private var defaultDaemon: String {
    network == 0 ? "https://xmr-node.cakewallet.com:18081" : "https://xmr.nodely.dev:38089"
  }

  private var daemon: String { storage.catalog.daemons[String(network)] ?? defaultDaemon }

  func list() -> [[String: Any]] {
    storage.catalog.accounts.sorted {
      $0.id == storage.catalog.selected && $1.id != storage.catalog.selected
    }.map {
      ["id": $0.id, "name": $0.name, "iconId": $0.iconId,
       "network": $0.network == 0 ? "mainnet" : "stagenet", "needsCustomization": $0.needsCustomization]
    }
  }

  func create(_ name: String, _ seed: String, _ height: String, _ networkType: Int) throws -> [String: String] {
    try requireForeground()
    try requireWallet(networkType == 0 || networkType == 2, "Choose mainnet or stagenet.")
    guard let restoreHeight = UInt64(height) else { throw WalletFailure("Invalid restore height.") }
    try close()
    network = Int32(networkType)
    let generated = seed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let phrase = generated ? try text(MONERO_Wallet_createPolyseed("English"))
      : seed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let count = phrase.split(separator: " ").count
    try requireWallet(count == 16 || count == 25, "Use a valid 16-word Polyseed or 25-word Monero phrase.")
    let id = UUID().uuidString.lowercased()
    let password = try storage.password(id, create: true)
    let path = try storage.path(id)
    let result = count == 16
      ? MONERO_WalletManager_createWalletFromPolyseed(manager, path, password, network, phrase, "", generated, restoreHeight, 1)
      : MONERO_WalletManager_recoveryWallet(manager, path, password, phrase, network, restoreHeight, 1, "")
    do {
      let w = try checked(result)
      wallet = w
      selected = id
      try store()
      let address = try text(MONERO_Wallet_address(w, 0, 0))
      try storage.update {
        $0.accounts.append(WalletAccount(id: id,
          name: name.isEmpty ? "Wallet \($0.accounts.count + 1)" : String(name.prefix(16)), network: networkType))
        $0.selected = id
      }
      return ["id": id, "seed": generated ? phrase : "", "address": address]
    } catch {
      if let result { _ = MONERO_WalletManager_closeWallet(manager, result, false) }
      wallet = nil
      selected = nil
      try? storage.removeFiles(id)
      throw error
    }
  }

  func open(_ id: String) throws -> [String: Any] {
    try requireForeground()
    if closeFailed { try close() }
    if selected == id && wallet != nil { return try snapshot() }
    try close()
    guard let account = storage.catalog.accounts.first(where: { $0.id == id }) else {
      throw WalletFailure("Account not found.")
    }
    network = Int32(account.network)
    let result = MONERO_WalletManager_openWallet(manager, try storage.path(id), try storage.password(id), network)
    do { wallet = try checked(result) }
    catch {
      if let result { _ = MONERO_WalletManager_closeWallet(manager, result, false) }
      throw error
    }
    selected = id
    try storage.update { $0.selected = id }
    return try snapshot()
  }

  static func validateNode(_ value: String, tor: Bool) throws -> URL {
    guard let url = URL(string: value), let host = url.host,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
      throw WalletFailure("Enter a node URL without credentials, query or fragment.")
    }
    if tor {
      try requireWallet(["http", "https"].contains(url.scheme ?? "") &&
        host.range(of: "^[a-z2-7]{56}\\.onion$", options: .regularExpression) != nil,
        "Tor requires a v3 onion node. Public nodes are never used in Tor mode.")
    } else {
      try requireWallet(url.scheme == "https" && !host.hasSuffix(".onion"), "Use an HTTPS node, or enable Tor for an onion node.")
    }
    return url
  }

  func connect(_ value: String) throws {
    try requireForeground()
    let tor = storage.catalog.tor
    let url = try Self.validateNode(value, tor: tor)
    let w = try current()
    connected = false
    pauseRefreshAndWait(w)
    MONERO_Wallet_setOffline(w, false)
    try requireWallet(MONERO_Wallet_init(w, value, 0, "", "", url.scheme == "https", false,
      tor ? "127.0.0.1:9050" : ""), "Could not connect to node. Tor requires an available local SOCKS5 proxy on port 9050; no direct fallback is used.")
    try requireWallet(MONERO_Wallet_connected(w) == 1, "Could not connect to node.")
    try requireForeground()
    MONERO_Wallet_setTrustedDaemon(w, false)
    refreshStarted = true
    MONERO_Wallet_startRefresh(w)
    MONERO_Wallet_refreshAsync(w)
    connected = true
    try storage.update { $0.daemons[String(network)] = value }
  }

  func privacy() -> [String: Bool] { ["tor": storage.catalog.tor] }

  func configureNode(_ url: String, _ tor: Bool) throws {
    try requireForeground()
    _ = try Self.validateNode(url, tor: tor)
    guard let id = selected else { throw WalletFailure("Open a wallet first.") }
    try close()
    try storage.update { $0.tor = tor; $0.daemons[String(network)] = url }
    _ = try open(id)
    try connect(url)
  }

  func snapshot() throws -> [String: Any] {
    let w = try current()
    let history = MONERO_Wallet_history(w)
    MONERO_TransactionHistory_refresh(history)
    var txs: [[String: Any]] = []
    for i in 0..<max(0, MONERO_TransactionHistory_count(history)) {
      let tx = MONERO_TransactionHistory_transaction(history, i)
      if MONERO_TransactionInfo_isFailed(tx) { continue }
      txs.append([
        "id": try text(MONERO_TransactionInfo_hash(tx)),
        "kind": MONERO_TransactionInfo_direction(tx) == 0 ? "in" : "out",
        "amount": String(MONERO_TransactionInfo_amount(tx)), "fee": String(MONERO_TransactionInfo_fee(tx)),
        "confirmations": Int(min(MONERO_TransactionInfo_confirmations(tx), UInt64(Int32.max))),
        "createdAt": Double(MONERO_TransactionInfo_timestamp(tx)) * 1000, "address": "", "note": ""
      ])
    }
    txs.sort { ($0["createdAt"] as! Double) > ($1["createdAt"] as! Double) }
    let id = selected!
    if let warning = storage.catalog.broadcasts[id],
      txs.contains(where: { $0["id"] as? String == warning && ($0["confirmations"] as? Int ?? 0) > 0 }) {
      try storage.update { $0.broadcasts.removeValue(forKey: id) }
    }
    let count = min(MONERO_Wallet_numSubaddresses(w, 0), 10000)
    let addresses = try (0..<count).map { try text(MONERO_Wallet_address(w, 0, UInt64($0))) }
    try requireWallet(!addresses.isEmpty, "Native wallet returned no addresses.")
    let complete = connected && MONERO_Wallet_synchronized(w)
    usernameReceipt = network == 0 && complete && txs.contains {
      $0["kind"] as? String == "in" && ($0["confirmations"] as? Int ?? 0) > 0 && (UInt64($0["amount"] as? String ?? "") ?? 0) > 0
    }
    return ["id": id, "address": addresses[0], "addresses": addresses, "txs": txs,
      "total": String(MONERO_Wallet_balance(w, 0)), "available": String(MONERO_Wallet_unlockedBalance(w, 0)),
      "height": Double(MONERO_Wallet_blockChainHeight(w)),
      "target": connected ? Double(MONERO_Wallet_daemonBlockChainHeight(w)) : 0,
      "complete": complete, "network": network == 0 ? "mainnet" : "stagenet",
      "tor": storage.catalog.tor, "daemon": daemon, "broadcastWarning": storage.catalog.broadcasts[id] ?? ""]
  }

  func subaddress() throws -> [String: Any] {
    let w = try current()
    pauseRefreshAndWait(w)
    defer { resumeRefresh(w) }
    MONERO_Wallet_addSubaddress(w, 0, "")
    _ = try checked(w)
    try store()
    return try snapshot()
  }

  func secret(_ id: String, _ recovery: Bool) throws -> String {
    try requireForeground()
    guard let account = storage.catalog.accounts.first(where: { $0.id == id }) else {
      throw WalletFailure("Account not found.")
    }
    let temporary = id != selected
    let result = temporary
      ? MONERO_WalletManager_openWallet(manager, try storage.path(id), try storage.password(id), Int32(account.network))
      : try current()
    defer { if temporary, let result { _ = MONERO_WalletManager_closeWallet(manager, result, false) } }
    let w = try checked(result)
    if !recovery { return try text(MONERO_Wallet_secretViewKey(w)) }
    let polyseed = try text(MONERO_Wallet_getPolyseed(w, ""))
    return polyseed.isEmpty ? try text(MONERO_Wallet_seed(w, "")) : polyseed
  }

  func profile(_ id: String, _ name: String, _ icon: String) throws {
    try requireForeground()
    try requireWallet(!name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.unicodeScalars.count <= 16, "Use 1–16 characters.")
    guard let index = storage.catalog.accounts.firstIndex(where: { $0.id == id }) else {
      throw WalletFailure("Account not found.")
    }
    let account = storage.catalog.accounts[index]
    try storage.update {
      $0.accounts[index].name = name
      $0.accounts[index].iconId = icon
      $0.accounts[index].needsCustomization = false
    }
    if account.needsCustomization && account.network == 0 { try? reporter.prepare(id, name) }
  }

  func reportUsername() {
    guard (try? requireForeground()) != nil, let id = selected, usernameReceipt, !storage.catalog.tor else { return }
    try? reporter.collectAcknowledgements()
    reporter.report(id)
  }

  func remove(_ id: String) throws {
    try requireForeground()
    if selected == id { try close() }
    try storage.removeFiles(id)
    try reporter.remove(id)
    try storage.update {
      $0.accounts.removeAll { $0.id == id }
      $0.broadcasts.removeValue(forKey: id)
      $0.reported.removeAll { $0 == id }
      if $0.selected == id { $0.selected = nil }
    }
  }

  func prepare(_ address: String, _ atomic: String) throws -> [String: String] {
    let w = try current()
    try requireWallet(pending == nil, "Discard the previous review before preparing another payment.")
    try requireWallet(storage.catalog.broadcasts[selected!] == nil, "An earlier broadcast has an uncertain outcome. Check its transaction hash before sending again.")
    try requireWallet(connected && MONERO_Wallet_synchronized(w), "Funds are still syncing. Wait until fully synced before sending.")
    try requireWallet(MONERO_Wallet_addressValid(address, network), "Invalid address or wrong network. Check the recipient address.")
    let sweep = atomic == "MAX"
    guard let amount = sweep ? 0 : UInt64(atomic), sweep || amount > 0 else { throw WalletFailure("Invalid atomic amount.") }
    let spendable = MONERO_Wallet_unlockedBalance(w, 0)
    try requireWallet(spendable > 0 && (sweep || amount <= spendable), "Not enough spendable balance. Allow for the fee, or choose Max.")
    pauseRefreshAndWait(w)
    MONERO_Wallet_setOffline(w, false)
    defer { resumeRefresh(w) }
    try requireForeground()
    guard let tx = MONERO_Wallet_createTransaction(w, address, "", amount, 0, 0, 0, "", ";") else {
      throw WalletFailure("Could not prepare transaction.")
    }
    pending = tx
    try requireWallet(MONERO_PendingTransaction_status(tx) == 0, "Could not prepare payment. Check spendable balance including the fee, then check your node connection.")
    try requireWallet(MONERO_PendingTransaction_txCount(tx) == 1, "Split transactions are not supported in this native build.")
    let actual = MONERO_PendingTransaction_amount(tx)
    try requireWallet(sweep ? actual > 0 : actual == amount, "Engine amount differs from requested amount.")
    let review = ["token": UUID().uuidString, "address": address, "amount": String(actual),
      "fee": String(MONERO_PendingTransaction_fee(tx)), "txid": try text(MONERO_PendingTransaction_txid(tx, ";"))]
    quote = review
    return review
  }

  func commit(_ token: String) throws -> String {
    let w = try current()
    guard let review = quote, let tx = pending, review["token"] == token else { throw WalletFailure("Stale transaction review.") }
    try requireWallet(connected, "Reconnect before sending.")
    pauseRefreshAndWait(w)
    MONERO_Wallet_setOffline(w, false)
    defer { resumeRefresh(w) }
    try requireForeground()
    quote = nil
    let hash = review["txid"]!
    try storage.recordBroadcast(selected!, hash, checkForeground: requireForeground)
    try requireWallet(MONERO_PendingTransaction_commit(tx, "", false), "Broadcast outcome uncertain. Do not retry. Check transaction: \(hash)")
    try store()
    try storage.update { $0.broadcasts.removeValue(forKey: selected!) }
    pending = nil
    return hash
  }

  func discard() throws {
    guard pending != nil || quote != nil else { return }
    let id = selected
    try close()
    if let id {
      _ = try open(id)
      try? connect(daemon)
    }
  }

  func close() throws {
    quote = nil
    pending = nil
    connected = false
    usernameReceipt = false
    if let wallet {
      pauseRefreshAndWait(wallet)
      closeFailed = true
      try requireWallet(MONERO_WalletManager_closeWallet(manager, wallet, true), "Could not safely close wallet.")
    }
    wallet = nil
    selected = nil
    closeFailed = false
    refreshStarted = false
  }

  func erase() throws {
    try requireForeground()
    try close()
    for account in storage.catalog.accounts { try remove(account.id) }
    try storage.update { $0 = WalletCatalog() }
  }
}
