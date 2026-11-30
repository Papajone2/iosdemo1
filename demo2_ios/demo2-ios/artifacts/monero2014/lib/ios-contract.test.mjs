import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const source = path => readFileSync(new URL(path, import.meta.url), 'utf8');

test('iPhone selects the native wallet provider, never the browser simulation', () => {
  assert.match(source('../context/WalletContext.ios.tsx'), /from '\.\/WalletContext\.android'/);
  assert.match(source('./native-engine.ts'), /IS_NATIVE_WALLET = IS_NATIVE_ANDROID \|\| Platform\.OS === 'ios'/);
  for (const file of ['../app/send.tsx', '../components/wallet-setup.tsx', '../context/LockContext.tsx', './network-policy.ts']) {
    assert.match(source(file), /IS_NATIVE_WALLET/);
    assert.doesNotMatch(source(file), /IS_NATIVE_ANDROID/);
  }
});

test('Apple autolinking and every native engine operation have a Swift implementation', () => {
  const config = JSON.parse(source('../modules/monero-engine/expo-module.config.json'));
  assert.ok(config.platforms.includes('apple'));
  assert.deepEqual(config.apple.modules, ['MoneroEngineModule']);
  const bridge = source('../modules/monero-engine/ios/MoneroEngineModule.swift');
  const contract = source('./native-engine.ts').split('type Engine = {')[1].split('\n};')[0];
  for (const [, method] of contract.matchAll(/^\s+(\w+)\(/gm)) {
    assert.ok(bridge.includes(`AsyncFunction("${method}")`), `missing Swift method ${method}`);
  }
});

test('iPhone storage, lifecycle and clipboard protections are configured', () => {
  const storage = source('../modules/monero-engine/ios/WalletStorage.swift');
  assert.match(storage, /kSecAttrAccessibleWhenUnlockedThisDeviceOnly/);
  assert.match(storage, /isExcludedFromBackup = true/);
  assert.match(storage, /FileProtectionType\.complete/);
  const bridge = source('../modules/monero-engine/ios/MoneroEngineModule.swift');
  assert.match(bridge, /willResignActiveNotification/);
  assert.match(bridge, /UIScreen\.main\.isCaptured/);
  assert.match(bridge, /\.localOnly: true/);
  assert.match(bridge, /changeCount == change/);
  const app = JSON.parse(source('../app.json')).expo;
  assert.equal(app.ios.supportsTablet, false);
  assert.equal(app.ios.infoPlist.NSAppTransportSecurity.NSAllowsArbitraryLoads, false);
});

test('native C framework has a different module name from the iPhone app', () => {
  assert.match(source('../modules/monero-engine/ios/WalletEngine.swift'), /import MoneroWalletC/);
  assert.match(source('../modules/monero-engine/ios/MoneroEngine.podspec'), /MoneroWalletC\.xcframework/);
  assert.match(source('../../../scripts/prepare-ios-engine.py'), /framework module MoneroWalletC/);
});

test('iPhone broadcast cancellation is cleared only before the network call', () => {
  const engine = source('../modules/monero-engine/ios/WalletEngine.swift');
  const commit = engine.split('func commit(')[1].split('func discard(')[0];
  assert.ok(commit.indexOf('recordBroadcast(') < commit.indexOf('MONERO_PendingTransaction_commit('));
  assert.ok(commit.indexOf('MONERO_PendingTransaction_commit(') < commit.indexOf('try store()'));
  assert.ok(commit.indexOf('try store()') < commit.indexOf('broadcasts.removeValue'));
});

test('iPhone persistence and close wait for native refresh before saving', () => {
  const engine = source('../modules/monero-engine/ios/WalletEngine.swift');
  const barrier = engine.split('private func pauseRefreshAndWait(')[1].split('private func resumeRefresh(')[0];
  assert.ok(barrier.indexOf('MONERO_Wallet_pauseRefresh') < barrier.indexOf('MONERO_Wallet_stop'));
  assert.ok(barrier.indexOf('MONERO_Wallet_setOffline(w, true)') < barrier.indexOf('MONERO_Wallet_refresh(w)'));
  const close = engine.split('func close()')[1].split('func erase()')[0];
  assert.ok(close.indexOf('pauseRefreshAndWait(wallet)') < close.indexOf('MONERO_WalletManager_closeWallet'));
  const store = engine.split('private func store()')[1].split('private func pauseRefreshAndWait')[0];
  assert.ok(store.indexOf('pauseRefreshAndWait(w)') < store.indexOf('MONERO_Wallet_store(w'));
});
