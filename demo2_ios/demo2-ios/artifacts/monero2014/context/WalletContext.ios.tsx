// Both native platforms use the same serialized wallet provider and native contract.
export { WalletProvider, useWallet, WALLET_STORAGE_KEY, REQUIRED_CONFIRMATIONS, balances } from './WalletContext.android';
export type { Tx, TxKind, WalletState } from './WalletContext.android';
