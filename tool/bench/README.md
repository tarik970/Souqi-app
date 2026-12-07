# tool/bench

Two small scripts behind numbers quoted in `docs/sync-design.md`. They are
not part of the app or of its tests, and nothing runs them automatically.

| Script | What it measures | Design section |
|---|---|---|
| `uuid_storage_bench.mjs` | Database size and insert time for the row id stored as a TEXT uuid (schema 13), a 16-byte BLOB (schema 14) or an integer pair — on tables shaped like `invoices` / `invoice_items`, 50,000 sales of 3 lines. | §14, Appendix C |
| `crypto_bench.dart` | Throughput of the pure-Dart ciphers and hashes the sync channel is built from (`package:cryptography`). | §3.1, Appendix C |

## Running them

```
node tool/bench/uuid_storage_bench.mjs C:\Temp\souqi-bench
dart run tool/bench/crypto_bench.dart
```

- `uuid_storage_bench.mjs` needs Node 22.5 or newer (`node:sqlite`). Give it
  an empty folder **outside the repository**: it writes a few hundred MB of
  throw-away databases there. It never opens the app's own database.
- `crypto_bench.dart` reads and writes nothing.

Both print desktop figures. They rank the options reliably; they are not
what a phone does — phone timings are taken on the slowest supported phone.
