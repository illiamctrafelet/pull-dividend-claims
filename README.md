# pull-dividend-claims

Dividends land in the contract, holders pull what they are owed. No loop over
holders, no push transfer that can brick a payout for everyone.

## How it works

- `deposit()` bumps the cumulative per-share index, so a deposit costs the same
  gas whether there are 3 holders or 3000.
- `owed(addr)` is a view: settled credit plus whatever accrued since the last
  touch of that account.
- `claim()` settles the caller, zeroes their credit, and sends the ether.
- Shares are assigned by the admin in batches; reassignment settles first, so a
  holder never loses accrued dividends when their balance moves.
- Deposits that arrive while `totalShares` is zero sit in `carry` until the
  first share batch is assigned, then fold into the index.

## Edges worth knowing

- Rounding dust from the per-share division stays in the contract; it is small
  and never blocks a claim.
- `claim()` reverts with `NothingOwed` instead of sending zero.
- Pause blocks deposits and claims but leaves `owed()` readable.
- A reverting recipient can only hurt itself, not the other holders.

## Usage

```solidity
DividendClaims pool = DividendClaims(deployed);
pool.deposit{value: 1 ether}();
uint256 due = pool.owed(msg.sender);
pool.claim();
```

## Build

```sh
python3 scripts/compile.py --solc solc
```

Artifacts land in `build/` as `<Contract>.bin` and `<Contract>.abi`. See
`docs/gas-and-storage.md` for cost notes and `docs/deploy-checklist.md` before
pointing this at real ether.
