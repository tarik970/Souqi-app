# Files written by app 1.4.7+15

Made **by the code of app 1.4.7+15 itself** (commit `046f456`, schema 14,
sync protocol 7), not by the version under test:

- `hub.db`, `client.db` — one shop: its main device, and a counter ("Counter
  2", device 1) that sold, took goods back, voided, took money and added a
  product **while the main device was away**. None of that had gone up when
  the app was closed. The main device went on meanwhile. Besides the named
  papers below, both did some hundred random steps of `ShopOps` before them,
  so that every kind of row is there.
- `plain-backup.souqi` — a backup of a shop of one phone, password
  `souq-2026`. Up to 1.4.x only the card keys in it are encrypted: its
  `souqi.db` is a database in the clear.

The named papers, in the order they were made:

| Where | Paper | Goods |
|---|---|---|
| Hub | sale, then 0.5 of its first line given back | Tea 2, Sugar 1.5 (and a service) |
| Hub | sale, voided | Tea 1 |
| Counter | sale | Tea 3 |
| Counter | sale to Ahmad, then 1 given back | Sugar 4 |
| Counter | sale, voided | Tea 5 (and a service) |
| Counter | sale of a product the counter itself made | Coffee 2 |
| Hub (meanwhile) | sale to Ahmad | Sugar 2.5 |
| Backup | sale to Sara | Rice 7 |

Used by `test/data/backup_test.dart` and the upgrade tests of schema 15.

## Making them again

Only needed if the fixture itself must change; no test regenerates it.

1. `git archive 046f456 | tar -x -C <empty folder>`
2. Copy `make_fixture.dart.txt` there as `test/make_fixture_test.dart`.
3. In that folder: `flutter pub get --offline`, then
   `set SOUQI_FIXTURE_OUT=<output folder>` and
   `flutter test --timeout 9m test/make_fixture_test.dart`.
4. Copy the three files from the output folder here.
