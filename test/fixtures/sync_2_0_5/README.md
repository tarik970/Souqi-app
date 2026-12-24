# Files written by app 2.0.5+21

Made **by the code of app 2.0.5+21 itself** (commit `c737976`, schema 16,
sync protocol 12), not by the version under test:

- `hub.db`, `client.db` — one shop: its main device, and a counter ("Counter
  2", device 1) that worked **while the main device was away**. None of that
  had gone up when the app was closed. Both did some hundred random steps of
  `ShopOps` (stock, purchases and several places included), so that every kind
  of row is there. Then, by the app's own repositories, the lines of the audit
  log that name a customer, a product, an amount or a document: a void and a
  return of sales to Ahmad, a balance adjustment, a special price, a void on
  the counter.
  Also a delivery with a "use by" date, opening stock and a second count.

Used by `test/data/migration_v17_test.dart`.

## Making them again

Only needed if the fixture itself must change; no test regenerates it.

1. `git archive c737976 | tar -x -C <empty folder>`
2. Copy `make_fixture.dart.txt` there as `test/make_fixture_test.dart`.
3. In that folder: `flutter pub get --offline`, then
   `set SOUQI_FIXTURE_OUT=<output folder>` and
   `flutter test --timeout 9m test/make_fixture_test.dart`.
4. Copy the two files from the output folder here.
