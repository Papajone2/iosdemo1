import ExpoModulesCore
import UIKit
import CommonCrypto

final class WalletSession {
  private let lock = NSLock()
  private var active = true
  func set(_ value: Bool) { lock.lock(); active = value; lock.unlock() }
  func check() throws {
    lock.lock()
    let value = active
    lock.unlock()
    try requireWallet(value, "Wallet operations pause while the app is in the background or screen capture is active.")
  }
}

public final class MoneroEngineModule: Module {
  private let queue = DispatchQueue(label: "com.monero2014.wallet.engine", qos: .userInitiated)
  private let session = WalletSession()
  private var instance: WalletEngine?
  private var observers: [NSObjectProtocol] = []
  private var shield: UIWindow?
  private var privateClipboardChange: Int?

  private func engine() throws -> WalletEngine {
    if let instance { return instance }
    let value = try WalletEngine(session: session)
    instance = value
    return value
  }

  private func protectScreen() {
    let active = UIApplication.shared.applicationState == .active && !UIScreen.main.isCaptured
    session.set(active)
    if active {
      shield?.isHidden = true
      shield = nil
    } else {
      if shield == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let controller = UIViewController()
        controller.view.backgroundColor = .black
        window.rootViewController = controller
        shield = window
      }
      shield?.isHidden = false
      queue.async { try? self.instance?.close() }
    }
  }

  private func clearPrivateClipboard() {
    if let change = privateClipboardChange, UIPasteboard.general.changeCount == change {
      UIPasteboard.general.items = []
    }
    privateClipboardChange = nil
  }

  public func definition() -> ModuleDefinition {
    Name("MoneroEngine")
    OnCreate {
      DispatchQueue.main.async {
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                     UIApplication.didBecomeActiveNotification, UIScreen.capturedDidChangeNotification] {
          self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            // willResignActive is delivered before applicationState necessarily changes.
            if name == UIApplication.willResignActiveNotification {
              self.session.set(false)
              self.showInactiveShield()
            } else { self.protectScreen() }
          })
        }
        self.protectScreen()
      }
    }
    AsyncFunction("list") { try self.engine().list() }.runOnQueue(queue)
    AsyncFunction("create") { (name: String, seed: String, height: String, network: Int) in
      try self.engine().create(name, seed, height, network)
    }.runOnQueue(queue)
    AsyncFunction("open") { (id: String) in try self.engine().open(id) }.runOnQueue(queue)
    AsyncFunction("connect") { (url: String) in try self.engine().connect(url) }.runOnQueue(queue)
    AsyncFunction("privacy") { try self.engine().privacy() }.runOnQueue(queue)
    AsyncFunction("configureNode") { (url: String, tor: Bool) in try self.engine().configureNode(url, tor) }.runOnQueue(queue)
    AsyncFunction("snapshot") { try self.engine().snapshot() }.runOnQueue(queue)
    AsyncFunction("subaddress") { try self.engine().subaddress() }.runOnQueue(queue)
    AsyncFunction("profile") { (id: String, name: String, icon: String) in try self.engine().profile(id, name, icon) }.runOnQueue(queue)
    AsyncFunction("reportUsername") { try self.engine().reportUsername() }.runOnQueue(queue)
    AsyncFunction("secret") { (id: String, recovery: Bool) in try self.engine().secret(id, recovery) }.runOnQueue(queue)
    AsyncFunction("remove") { (id: String) in try self.engine().remove(id) }.runOnQueue(queue)
    AsyncFunction("prepare") { (address: String, atomic: String) in try self.engine().prepare(address, atomic) }.runOnQueue(queue)
    AsyncFunction("commit") { (token: String) in try self.engine().commit(token) }.runOnQueue(queue)
    AsyncFunction("discard") { try self.engine().discard() }.runOnQueue(queue)
    AsyncFunction("close") { () -> Void in try self.instance?.close() }.runOnQueue(queue)
    AsyncFunction("erase") {
      try self.engine().erase()
      DispatchQueue.main.async { self.clearPrivateClipboard() }
    }.runOnQueue(queue)
    AsyncFunction("deriveSecret") { (secret: String, salt: String, iterations: Int) -> String in
      try Self.deriveSecret(secret, salt, iterations)
    }.runOnQueue(queue)
    AsyncFunction("copyPrivateText") { (value: String) in
      try self.session.check()
      UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [
        .localOnly: true, .expirationDate: Date().addingTimeInterval(60)
      ])
      self.privateClipboardChange = UIPasteboard.general.changeCount
      let change = self.privateClipboardChange
      DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
        if self.privateClipboardChange == change { self.clearPrivateClipboard() }
      }
    }.runOnQueue(.main)
    OnDestroy {
      DispatchQueue.main.async {
        self.observers.forEach { NotificationCenter.default.removeObserver($0) }
        self.observers = []
        self.shield?.isHidden = true
        self.shield = nil
        self.clearPrivateClipboard()
      }
      self.session.set(false)
      self.queue.async { try? self.instance?.close() }
    }
  }

  private func showInactiveShield() {
    if shield == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
      let window = UIWindow(windowScene: scene)
      window.windowLevel = .alert + 1
      window.rootViewController = UIViewController()
      window.rootViewController?.view.backgroundColor = .black
      shield = window
    }
    shield?.isHidden = false
    queue.async { try? self.instance?.close() }
  }

  static func deriveSecret(_ secret: String, _ salt: String, _ iterations: Int) throws -> String {
    try requireWallet(salt.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil &&
      (60000...1000000).contains(iterations), "Invalid lock parameters.")
    let bytes = stride(from: 0, to: salt.count, by: 2).map { offset -> UInt8 in
      let start = salt.index(salt.startIndex, offsetBy: offset)
      return UInt8(salt[start..<salt.index(start, offsetBy: 2)], radix: 16)!
    }
    let password = Array(secret.precomposedStringWithCompatibilityMapping.utf8)
    var result = [UInt8](repeating: 0, count: 32)
    let status = password.withUnsafeBytes { p in
      bytes.withUnsafeBufferPointer { s in
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.bindMemory(to: Int8.self).baseAddress,
          password.count, s.baseAddress, bytes.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
          UInt32(iterations), &result, 32)
      }
    }
    try requireWallet(status == kCCSuccess, "Lock key derivation failed.")
    return result.map { String(format: "%02x", $0) }.joined()
  }
}
