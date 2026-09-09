# deploy checklist

1. `solc --version` is 0.8.20 or newer and matches the pragma.
2. `python3 scripts/compile.py` finishes clean.
3. Deploy with the treasury or multisig as the constructor `admin_`.
4. Assign the first share batch, then read `totalShares` back on chain.
5. Send a 1 wei deposit and confirm `owed(holder)` moves.
6. Claim from that holder and confirm `reserved` returns to zero.
7. Only then open `deposit()` to the wider group.
8. Keep `sweepCarry` admin-only; carry should normally be zero.
9. Pause before any share migration, unpause after the batch settles.
10. Re-run the ABI dump and diff it against the client copy.
