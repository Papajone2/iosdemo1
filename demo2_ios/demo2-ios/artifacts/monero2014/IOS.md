# Native iPhone version — experimental

The `ios` branch starts from `native-android-engine`. It keeps the original
React Native interface and adds a Swift Expo module calling the pinned
`monero_c v0.18.4.6-RC2` C API directly. iPhone uses the native wallet provider,
not the simulated browser ledger. Expo Go cannot load this module.

## Requirements and downloads

- iPhone with iOS 16.4 or newer; portrait, iPhone-only interface.
- macOS with Xcode 26.0–26.2, its command-line tools, CocoaPods, Node
  24.22.1 and pnpm 10.26.1. CI selects the newest installed compatible version.
  The locked ExpoModulesJSI dependency has a Swift concurrency compile error
  under both tested Xcode 26.2 and 26.3. A version-pinned pnpm patch uses Expo's
  existing `UncheckedSendableBox` for a temporary pointer captured by a
  synchronous actor-isolated closure. Its lifetime remains inside the original
  temporary allocation; no asynchronous dispatch or compiler-wide safety
  checks are disabled. Keep `patches/` and the pnpm lockfile with the source.
- An Apple development signing team to install on a physical iPhone.
  TestFlight/App Store distribution also needs the appropriate Apple Developer
  membership, provisioning and review. No Apple credentials are in the repo.

Open GitHub Actions → **Native iPhone build** → the run for `ios`.
The artifact `monero2014-iphone-N` contains:

- `MoneroWallet-unsigned.xcarchive.zip`: native physical-iPhone Release archive.
  This is unsigned source-build output, **not an installable IPA**.
- `MoneroWallet-simulator.zip`: ARM64 iPhone simulator app, not a physical-device
  app. Intel simulator binaries are not supplied by this pinned upstream engine.
- Build logs, checksums, offline native XCTest results and an onboarding
  screenshot when an ARM64 runner can boot its simulator. Offline fixture tests
  do not establish funded-transfer behavior.
- `iphone-onboarding-test.mp4`: an actual simulator UI test recording of the
  welcome screens and wallet choices. The UI test also asserts the recovery
  warning, but simulator recordings can omit late frames. It stops before
  wallet generation, so no recovery phrase is recorded. It is not evidence of
  funded transfers or physical-device acceptance.
- `node-connectivity.log`: separate read-only native-engine diagnostics for the
  default mainnet and stagenet nodes. These never fund wallets or broadcast a
  transaction. Public-node outages can fail this diagnostic; inspect its log
  separately from deterministic offline tests. It also closes/reopens each
  wallet during active scanning to exercise refresh shutdown.

Unzip the archive and open `MoneroWallet.xcarchive` in Xcode Organizer, then
distribute/sign for your registered device with your own development team.
Alternatively, follow the local build below and run directly from Xcode.
Never share production signing keys or recovery phrases in issues or CI logs.

## Local build

```sh
pnpm install --frozen-lockfile
pnpm exec tsc --build lib/api-client-react
pnpm --filter @workspace/monero2014 run typecheck
node --experimental-strip-types --test artifacts/monero2014/lib/*.test.mjs
python3 -m unittest discover -s scripts/tests -p 'test_ios_engine.py'
python3 scripts/prepare-ios-engine.py
cd artifacts/monero2014
pnpm exec expo prebuild --platform ios --clean --no-install
ruby ../../scripts/configure-ios-tests.rb
cd ios
pod install
open MoneroWallet.xcworkspace
```

Select **MoneroWallet**, select your iPhone, set your own unique bundle identifier
if needed, and select your team under Signing & Capabilities. Build and run.
Prebuild output and native binaries are ignored; regenerate them using the steps
above. Do not run `prebuild --clean` on a hand-customized Xcode project without
preserving those customizations first.

The packaging script verifies the same release archive SHA-256 as Android,
checks the ARM64 device/simulator Mach-O platform and minimum OS, verifies the
matching C header, and creates an embedded dynamic XCFramework. It rewrites the
library install name for framework embedding and the upstream macOS-style IOKit
dependency path to the unversioned Apple framework path. Hardware-wallet support
is not offered. Private-API/App Store compatibility and the complete transitive
license inventory require independent review before public distribution.

## Implemented iPhone path

- Offline 16-word Polyseed creation, 16/25-word restore with a restore height,
  encrypted wallet-file creation/open/close, account naming, subaddresses,
  actual native balances/history, foreground scanning and untrusted HTTPS nodes.
- Monero encrypts wallet files using random 256-bit passwords held in
  non-synchronizing, `WhenUnlockedThisDeviceOnly` Keychain items. Files/catalog
  live in Application Support, with complete file protection and explicit
  backup exclusion. Recovery phrases are not written into catalog/preferences.
- Native CommonCrypto PBKDF2-SHA256 preserves the Android PIN/password verifier
  format, 60,000 iterations and NFKC normalization. Lock verifiers use
  device-only, unlocked-access Keychain storage.
- Prepared-transaction review tokens, exact integer atomic amounts/fees,
  one-use commit, network-specific address validation, and persisted uncertain
  broadcast hashes. An uncertain broadcast blocks subsequent sends until
  chain inclusion is observed. Never automatically retry an ambiguous send.
- Private recovery clipboard writes are local-only with a 60-second expiry and
  conditional cleanup. Clipboard expiry remains best-effort under OS lifecycle
  restrictions. Recovery/key reveal still requires the existing app approval.
- A native black privacy window covers inactive/app-switcher and detected
  screen-recording sessions; native wallet operations stop and the wallet closes.
  **iOS cannot prevent user screenshots like Android `FLAG_SECURE`.**
  This is not screenshot prevention. It cannot undo captures made before the
  capture notification or protect a compromised device.
- Direct public market data on iOS, with the same Tor-mode price-traffic block.
- The optional username-only reporter retains the four-field encrypted format,
  device-private queued reports, confirmed-mainnet-receipt gate, redirect refusal,
  cooldown and idempotency key. It uses the existing Android public config/key
  as its build source and stays **disabled by default**. It does not send seeds,
  keys, addresses or amounts. Rebuild to change config. Server interoperability
  and consent review remain required before enabling it.

## Important limitations / acceptance checklist

The existing experimental mainnet/stagenet behavior is preserved; this is **not
an audited or production-ready wallet**. Do not test with valuable funds or
funded recovery phrases.

Tor is not embedded. The iPhone build requires an actually available SOCKS5
endpoint at `127.0.0.1:9050` and a v3 onion node; installing Orbot/a VPN alone does
not establish that endpoint. Without it the wallet connection must fail closed,
never fall back to HTTPS. iPhone onion connectivity is unverified.

Before calling the port fully iPhone-compatible, verify on physical devices:

1. Fresh install, permissions, backup, 16/25-word restoration to the same address,
   restart/reopen and wallet deletion; confirm no wallet data appears in backups.
2. PIN setup/lockout, inactivity/backgrounding, device lock, screenshot warning,
   recording/app-switcher privacy, process death and interrupted writes.
3. Funded **stagenet** receive, confirmations/unlocking, QR scan, fee/Max review,
   send, successful confirmation and ambiguous-broadcast recovery.
4. Tor proxy availability/no direct fallback, disabled price requests, network
   interruption and multiple create/delete/draft cycles.
5. Signed device archive installation and the exact Xcode/iOS versions you ship.

CI typechecks, regression checks and JavaScript export do not replace these
native/device checks. An unsigned archive cannot be installed by tapping a
download link. Keep offline recovery backups; reinstalling removes app files,
and Keychain retention is not a wallet backup.

The generated Xcode test target runs only on a fresh simulator and skips rather
than modifying pre-existing wallet data. It tests offline native Polyseed
create/restore/network isolation, encrypted persistence/reopen/subaddresses,
device-only Keychain attributes, PBKDF2 compatibility, node URL policy,
foreground gating and rejection of sends before sync. It uses disposable
unfunded fixtures; it never logs recovery phrases.

The offline `WalletEngineTests` suite additionally checks 25-word recovery,
failed-restore cleanup, damaged-key-file rejection/recovery, selected-wallet
deletion and cancellation immediately before broadcasting. Cancellation known
to occur before the network call removes its warning; any potentially attempted
broadcast keeps its persisted warning until its outcome can be established.
Native cache writes and closure pause/stop scanning, switch temporarily offline
and wait on the engine's synchronous refresh mutex before saving. Pausing alone
does not wait for a running scan. Online refresh resumes after foreground
mutations; closure leaves it stopped.
The separate `WalletNodeConnectivityTests` suite performs live, read-only daemon
handshakes. It does not establish a completed scan or working transfers.

Simulator builds use ad-hoc signing with a clearly separate `SIMULATOR0`
application identifier and Keychain access group, configured only for
`iphonesimulator`. This lets the simulator exercise secure storage without an
Apple account. It is not an Apple signing identity, is not used for physical
archives, and cannot authorize installation or distribution on real devices.
