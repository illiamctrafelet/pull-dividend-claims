# gas and storage notes

## deposit

- one SSTORE for `accPerShare`, one for `reserved`, one event
- cost is flat: holders are never touched in a loop

## assignShares

- settles each listed holder before the balance moves
- a batch of 50 holders is roughly 50 * 25k gas plus one event each

## claim

- two SSTOREs for the caller plus the ether transfer
- a contract recipient needs a cheap `receive`, otherwise its own claim fails
  and the state rolls back

## claim walkthrough

1. `owed(holder)` reads the index delta and adds the settled credit.
2. `claim()` settles the caller, zeroes credit, and pins `settledPerShare`.
3. `reserved` drops by the paid amount; dust stays behind.
4. A revert from the recipient rolls the whole call back, so state stays clean.

## rounding

- `(amount * 1e18) / totalShares` floors, so a few wei stay in `reserved`
- dust is never claimable and never blocks a payout

## storage layout

- slot 0: `admin` and `paused`, packed together
- slot 1: `totalShares`
- slot 2: `accPerShare`
- slot 3: `reserved`
- slot 4: `carry`
- mappings follow in declaration order
