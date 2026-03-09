# EvictionVault Hardening

This project turns the original single-file `EvictionVault` into a small modular Foundry project and fixes the main security issues from the original contract.

## What Changed

- The old monolithic contract was split into separate files.
- Sensitive admin actions now go through a multisig + timelock flow.
- `receive()` now credits `msg.sender`, not `tx.origin`.
- ETH transfers use low-level `call` instead of `.transfer`.
- User-facing value transfers are protected with a reentrancy guard.
- Emergency withdrawal rejects the zero address to avoid accidental fund burns.

## Project Layout

- `src/EvictionVault.sol` - main vault logic
- `src/base/MultisigTimelock.sol` - multisig approvals and timelocked execution
- `src/base/ReentrancyGuard.sol` - reentrancy protection
- `src/interfaces/IEvictionVault.sol` - shared interface, events, and custom errors
- `src/libraries/MerkleProofLib.sol` - Merkle proof verification
- `src/libraries/ECDSALib.sol` - signature recovery helper
- `src/libraries/SafeTransferLib.sol` - ETH transfer helper using `call`
- `test/EvictionVault.t.sol` - contract tests

## Security Fixes

### `setMerkleRoot`

Before: anyone could call it.

Now: only the vault itself can call it, so it must be executed through the multisig timelock.

### `emergencyWithdrawAll`

Before: anyone could drain the full contract balance.

Now: it can only be executed through governance, requires a recipient address, and rejects `address(0)`.

### `pause` / `unpause`

Before: a single owner could pause or unpause the vault directly.

Now: both actions must go through the multisig timelock.

### `receive()`

Before: deposits were credited to `tx.origin`.

Now: deposits are credited to `msg.sender`.

### `withdraw()` and `claim()`

Before: both used `.transfer`, which can fail for contract recipients.

Now: both use low-level `call` and are protected with `nonReentrant`.

### Timelock

Before: the single-owner case (`threshold == 1`) could bypass the timelock.

Now: the execution time is set correctly on submission when the threshold is already met.

## Tests

The test suite covers:

- deposits through `receive()`
- withdrawals to contract recipients
- claims to contract recipients
- Merkle root updates through governance
- pause and unpause through governance
- emergency withdrawal to a recovery address
- direct admin calls reverting
- timelock enforcement before execution
- paused withdrawals and claims reverting
- zero-address emergency withdrawal reverting

Current result:

- `12/12` tests passing

## How To Verify

Run these commands from the project folder:

```bash
~/.foundry/bin/forge build
FOUNDRY_OFFLINE=true ~/.foundry/bin/forge test -vv
```

## Current Status

- The single-file monolith has been removed.
- The contracts compile successfully.
- The full local test suite passes.
