# Souqi (سوقي)

An offline point-of-sale and invoice app for small shops: groceries,
internet-card and subscription shops, anything that sells products, services
or cards. Android only; Arabic, English and Turkish; no server, no internet,
no accounts. Everything lives in one SQLite database on the phone.

The permanent project brief — what the app does and the rules its code
follows — is `.cursor/rules/souqi.mdc`. This file is about building,
releasing and maintaining it.

- [Build](#build)
- [The three things that must never be lost](#the-three-things-that-must-never-be-lost)
- [The release keystore](#the-release-keystore)
- [Building a release](#building-a-release)
- [Licensing and the key generator](#licensing-and-the-key-generator)
- [Feature flags](#feature-flags)
- [Database versions](#database-versions)
- [Languages, regions, legal and tax (1.1.1)](#languages-regions-legal-and-tax-111)
- [Profit and reports (1.2.0)](#profit-and-reports-120)
- [Users, shifts and sync groundwork (1.3.0)](#users-shifts-and-sync-groundwork-130)
- [Several devices in one shop (1.4.0 – 1.4.4)](#several-devices-in-one-shop-140--144)
- [Who is selling, permissions, lists and shifts across devices (1.4.5)](#who-is-selling-permissions-lists-and-shifts-across-devices-145)
- [Payments, connecting and who is signed in (1.4.6)](#payments-connecting-and-who-is-signed-in-146)
- [Stock (2.0.0)](#stock-200)
- [Purchases and suppliers (2.0.1)](#purchases-and-suppliers-201)
- [Several places and stocktakes (2.0.2)](#several-places-and-stocktakes-202)
- [Printers](#printers)
- [The error log](#the-error-log)
- [Release checklist](#release-checklist)

## Build

Needs Flutter 3.50 (Dart 3.14), JDK 17 and the Android SDK.

```powershell
flutter pub get
flutter gen-l10n                  # after editing lib/l10n/app_*.arb
flutter analyze                   # must report no issues
pwsh tool/run_full_suite.ps1      # the full test suite (below)
flutter run                       # debug build on a connected phone
```

Things this project depends on that are easy to break:

- **`--concurrency=1`** for the whole test suite on the development machine:
  several test processes at once run out of memory. The scripts pass it.
- **Never run `flutter test` and `flutter build`/`flutter run` at the same
  time.** Both regenerate `lib/l10n/generated/`; `flutter gen-l10n` restores
  it.
- **`kotlin.incremental=false`** in `android/gradle.properties` stays (a
  Windows Kotlin cache bug).
- **The Aliyun Maven mirrors** in `android/settings.gradle.kts`,
  `android/build.gradle.kts` (and `~/.gradle/init.gradle`) stay: Google's
  Maven is blocked on the development network.
- UI code imports `package:material_ui/material_ui.dart`
  (`package:flutter/material.dart` is deprecated in this Flutter).
- No printer plugin, no scheduler plugin: Bluetooth printing, the daily job
  and licensing go through the app's own platform channels in
  `android/app/src/main/kotlin/com/souqi/souqi/`.

The tests are run with two scripts:

- `pwsh tool/run_full_suite.ps1` — every test but those tagged `slow`, one
  file at a time, at most 120 s a test. The output is in
  `build/full-suite-<time>.log`; a run whose log stops growing for 15
  minutes is stopped and reported as hung; at the end it prints how long it
  took, how many passed and the names of what failed. (About an hour for
  7,331 tests after 1.4.6.)
  `-Paths test/sync,test/data/backup_test.dart` runs only those.
- `pwsh tool/run_slow_suite.ps1` — the tag `slow`: `-Part timing` (every
  test that measures time; nothing else may run on the machine) and `-Part
  chaos -Seeds 100 -From 4000` (the long sync and card chaos, below).

`third_party/sqflite_android` is sqflite's Android half with one change: a
database SQLite calls corrupt is not deleted by Android (its README says how
to upgrade it).

A Kotlin-only check without a full build:
`cd android; ./gradlew :app:compileDebugKotlin --offline`.

## The three things that must never be lost

Every customer's activation depends on all three. Lose or change any one of
them and **every phone that was activated stops selling** until it gets a new
build and a new activation code.

| What | Where it is | Why it can never change |
| --- | --- | --- |
| **The release keystore** and its password | A file outside this repository (for example `C:\SouqiKeys\souqi-release.jks`) | A phone's request code is derived from the key the app is signed with. An update signed with another key shows another request code, cannot be installed over the old app, and fails the app's own signature check. |
| **The licensing private key** | The key file `souqi_keygen init` wrote (outside this repository, see `..\souqi_keygen\README.md`) | The app trusts this key only. Without it no activation code and no PIN-reset code can be issued for the apps already installed. |
| **Three constants in `lib/core/licensing/license_keys.dart`**: `licensePublicKeyHex`, `licenseDeviceSalt`, `expectedSigningCertSha256` — and the package name `com.souqi.souqi` | In this repository | They are part of how a code is checked and how a phone is identified. They are not secret, but changing one invalidates every license issued. |

**Back up, in at least three places that are not this computer** (two USB
sticks kept in two buildings and a printed copy of the passwords is a good
set):

1. `C:\SouqiKeys\souqi-release.jks` — the keystore file itself.
2. The keystore password (and alias `souqi`), written down or in a password
   manager. `android/key.properties` holds it too, but that file is only a
   convenience and is not in git.
3. The licensing key file, and `keygen.config.json` and `issued.csv` from
   `..\souqi_keygen` (the record of every license issued).
4. This repository (it holds the three constants): keep the git remote up to
   date.
5. `releases\<version>\` of every version handed out (APK, symbols, mapping).

Never put the keystore, `key.properties` or the licensing key into this
repository, a chat or a cloud folder. `android/.gitignore` already ignores
`key.properties`, `*.jks` and `*.keystore`; the root `.gitignore` ignores
`*.key` and `releases/`.

## The release keystore

Done **once**, before the first release. In PowerShell:

```powershell
# 1. A folder OUTSIDE the repository.
New-Item -ItemType Directory -Force C:\SouqiKeys | Out-Null

# 2. The keystore: RSA 4096, valid for 30 years (10958 days). keytool asks for
#    a password twice. Use at least 20 letters and digits — no spaces, no
#    backslash, no '#', '!', '=' or ':' (they have a meaning in key.properties).
keytool -genkeypair -v `
  -keystore C:\SouqiKeys\souqi-release.jks -storetype PKCS12 `
  -alias souqi -keyalg RSA -keysize 4096 -sigalg SHA256withRSA `
  -validity 10958 -dname "CN=Souqi, O=Souqi, C=SY"

# 3. android/key.properties (git-ignored). The password is typed, not pasted
#    into a command, so it does not end up in the shell history.
$secure = Read-Host 'Keystore password' -AsSecureString
$plain  = [System.Net.NetworkCredential]::new('', $secure).Password
Set-Content -Path D:\Souqi\android\key.properties -Encoding ascii -Value @(
  'storeFile=C:/SouqiKeys/souqi-release.jks'
  "storePassword=$plain"
  "keyPassword=$plain"
  'keyAlias=souqi'
)
Remove-Variable plain, secure

# 4. Check that git does not see it (must print the .gitignore rule).
git -C D:\Souqi check-ignore -v android/key.properties

# 5. Print the certificate's SHA-256 and write it into
#    expectedSigningCertSha256, then commit that one file.
pwsh D:\Souqi\tool\seal_release.ps1
git -C D:\Souqi add lib/core/licensing/license_keys.dart
git -C D:\Souqi commit -m "Seal the release build with the release certificate"
```

Then back the keystore up (previous section) **before** building anything for
a customer.

`android/app/build.gradle.kts` signs the release build with this keystore
whenever `android/key.properties` exists. Without it a release build still
compiles but is signed with the debug key; such an APK reports itself as
modified and does not sell.

**Request codes change with the signing key.** A license issued for a debug
build, or for a build signed with any other key, does not work on the release
build: issue real licenses only from request codes shown by an APK built with
`tool/build_release.ps1`.

## Building a release

```powershell
pwsh tool/build_release.ps1
```

It refuses to run unless the keystore of `android/key.properties` matches
`expectedSigningCertSha256`, builds ONE obfuscated APK for arm and arm64,
derives an arm64-only APK from it (its 32-bit libraries removed, signed
again with the same key), checks both — certificate, ABIs, alignment, no
DWARF in `libapp.so`, the same `libapp.so` in both — and fills one folder:

```
releases/<version>/
  souqi-<version>-universal.apk  every real phone (arm + arm64)
  souqi-<version>-arm64.apk      64-bit phones only, ~25 MB smaller
  symbols/                       Dart debug symbols, for BOTH APKs
  mapping.txt                    R8's name map of the Android side
  build-info.txt                 date, commit, Flutter, certificate, sizes, SHA-256s
```

The two APKs are the same app with the same version code: either installs
over the other, and one symbols folder reads the error logs of both. Never
`--split-per-abi`: its APKs get different version codes and cannot update
each other. When in doubt which one a phone needs, hand out the universal
one (an arm64 APK does not install on a 32-bit phone).

**Archive that folder with every version you hand out.** A customer's error
log is obfuscated and can only be read with the symbols of the same build:

```powershell
flutter symbolize -i souqi-error-log.txt -d releases/1.0.0+1/symbols/app.android-arm64.symbols
```

`pwsh tool/build_release.ps1 -AllowDebugSigning` builds without the release
key into `releases/<version>-UNSIGNED/` — for looking at the size or trying
the build on your own phone, never for a customer.

A new version: raise `version:` in `pubspec.yaml` (`1.1.0+4` — the number
after `+` is Android's version code and must grow with every release), commit,
build. An update installs over the old app and keeps its data **only** when it
is signed with the same keystore and has a higher version code.

R8 runs on every release build. What is reached by name at run time (the
WorkManager worker, the file provider, the plugins) is kept by
`android/app/proguard-rules.pro`; add a rule there whenever a new class is
referenced from the manifest, created by reflection or called through JNI.

Developer tools (the test-data seeders on Settings → About) exist in debug
builds only: they sit behind `kDebugMode`, so a release build does not
contain their code.

## Licensing and the key generator

Offline. Each phone needs an activation code signed with the developer's
Ed25519 private key; the app holds only the public key. The design is in the
brief (`.cursor/rules/souqi.mdc`, phase 5b). The key generator is a separate
project next to this one and is never part of this repository:

```powershell
cd D:\souqi_keygen
dart pub get
dart run bin/keygen.dart                       # lists the commands

# Once: make the key pair. Prints the public key for license_keys.dart.
dart run bin/keygen.dart init --out E:\souqi\souqi-licensing.key

# An activation code. The customer sends the REQUEST CODE the app shows
# (Settings -> Activation, or the activation screen).
dart run bin/keygen.dart issue --request K7QM-29XD-HF4P-8WZN --shop "بقالة النور" --features all --lifetime
dart run bin/keygen.dart issue --request K7QM-29XD-HF4P-8WZN --shop "Al Noor" --features debt,vouchers,barcode --expires 2027-12-31
```

- `--shop` is the name printed on every invoice of that shop
  (`--shop-file name.txt` when the console cannot type Arabic).
- `--features`: `debt`, `customers`, `accounts`, `vouchers`, `barcode`,
  `discount`, `multiCurrency`, `dailyReport`, `backup`, the three
  wholesale ones — `priceLevels`, `packages`, `a4` — the two of 1.2.0:
  `profit` (cost prices, profit reports, expenses) and `dailySummary` (the
  daily "sales, profit, cash" notification and its screen) — and the two of
  1.3.0: `users` (users with their own PIN, roles and permissions, the
  manager override, the figures per user) and `shifts` (shifts and the cash
  drawer). Bundles: `standard` (everything but wholesale: the first nine,
  `profit`, `dailySummary`, `users` and `shifts`), `wholesale`
  (`priceLevels`, `packages`, `a4`) and `all` (everything). A wholesaler
  usually gets `--features all`; `--features standard,wholesale` is the
  same thing.
- **Stock (2.0.0)**: three more bits — `inventory` (counting, write-offs,
  minimum levels, the stock value), `purchases` (suppliers and deliveries,
  since 2.0.1) and `multiLocation` (warehouses, vans, transfers and
  stocktakes, since 2.0.2) — and the bundle
  `stock`, which is the three
  together. They are in `all` and NOT in `standard`:
  `--features standard,stock` is a grocery that keeps stock. A license issued
  before 2.0.0 has none of them, also one issued with `all`: the shop needs
  a new code (same request code), and until then sees no Stock section.
- **A license issued before 1.3.0 has neither `users` nor `shifts`**, also
  when it was issued with `all` or `standard`: a code never gains a feature.
  The shop keeps working on its old code exactly as before — no Users tile,
  no Shifts section — and needs a new one (same request code) for the two.
  The sync groundwork of 1.3.0 needs no code.
- **Devices (1.4.0)**: `issue … --devices N` (1–255; not given = 1) writes
  how many devices the shop may run together into the code — payload
  version 2, one byte more. A code for one device is written as version 1,
  bit for bit what it always was; every code from before 1.4.0 keeps
  working and means one device. Every phone still gets its own code from
  its own request code; the MAIN device admits devices up to the number in
  its own code (itself included) — give every code of a shop the same
  number, so that any of its phones can be the main one. A code with
  `--devices 2` or more needs app 1.4.0 on that phone. See
  `..souqi_keygenREADME.md`. `license_vectors_1_3.json` and
  `license_vectors_1_4.json` are pinned beside the older ones. The 1.2.x test vectors,
  `license_vectors_1_2.json`, are pinned beside the older ones (no field code
  of 1.2.x is pinned with them: `issued.csv` held none with the 1.2.0 bits
  when 1.3.0 was made — pin one in `license_compat_test.dart` and the key
  generator's `compat_test.dart` if one was handed out since).
- **A license issued before 1.2.0 has neither `profit` nor `dailySummary`**,
  also when it was issued with `all` or `standard`: a code never gains a
  feature. The shop keeps working on its old code exactly as before and
  needs a new one (same request code) for the two. Price check, demo mode
  and archiving a year (part of `backup`) need no new code. The 1.1.x codes
  — a real one from the field and the 1.1.x test vectors,
  `license_vectors_1_1.json` — are pinned beside the 1.0.x ones.
- **A license issued before 1.1.0 does not contain the wholesale features**,
  whatever it was issued with: the shop needs a new code (same request
  code, same command with `all` or `wholesale` added) before the Wholesale
  section appears in its settings. Everything else in the old license keeps
  working after the update: the code format did not change, and codes from
  the 1.0.x generator — a real one from the field among them — are pinned
  as fixed test vectors in both projects (`license_compat_test.dart` here,
  `test/compat_test.dart` in the key generator). A new feature always gets
  a NEW bit; an existing bit never changes meaning.
- It prints the code (send it as text; spaces and line breaks do not matter)
  and writes a QR code to `out/` that the app can scan.
- A PIN-reset code for a shop that lost its PIN **and** its recovery code is
  issued the same way from the request code in the "Forgot PIN?" dialog; see
  `..\souqi_keygen\README.md`.

A license belongs to one phone and one signing key: a factory reset, another
phone, or a build signed with another keystore all show a different request
code and need a new activation. The code format is shared between the two
projects (`license_codec.dart`, `base32.dart`, `license_vectors.json`); never
change a field or a feature bit in one without the other
(`dart run tool/check_shared.dart` in the key generator compares them).

`developerWhatsApp` in `lib/config/support.dart` is still the placeholder
`+963XXXXXXXXX`: replace the X's with your number (a `+`, spaces and dashes
are fine) and "Send on WhatsApp" on the activation screen opens your chat
with the request code typed in. While it holds X's the app treats it as "no
number" and lets the shop choose the chat (`developerWhatsAppNumber`).

## Feature flags

One question everywhere: `featureOn(Feature.x)` (`lib/config/features.dart`).
A feature is on when all three are true:

1. its **compile-time flag** in `features.dart` (`debtEnabled`,
   `customersEnabled`, `accountsEnabled`, `voucherStockEnabled`,
   `barcodeEnabled`, `discountEnabled`, `multiCurrencyEnabled`,
   `dailyReportEnabled`, `backupEnabled`, since 1.2.0 `profitEnabled` and
   `dailySummaryEnabled`, since 1.3.0 `usersEnabled` and `shiftsEnabled`) —
   the upper limit of a build;
2. the **license** has its bit (everything during the trial);
3. what it **requires** is on (accounts and debt need customers; the daily
   report needs debt).

Nothing outside `features.dart` reads a flag constant or the license mask.
With a feature off nothing of it appears anywhere — menus, buttons, invoice
lines, statistics — but its tables exist from version 1, so turning it on
later needs no migration.

A new module: add a `Feature`, a flag, and a bit in `licenseFeatureBits`
(`license_codec.dart`, in both projects). Tests turn a feature off with
`FeatureGate.applyWithout([...])` and `addTearDown(FeatureGate.reset)`.

### Stock (2.0.0): the sixth switch

`Feature.inventory` is opt-in, the settings row `inventory_enabled`. Its
switch does more than the others': `StockRepository.switchOn` makes the place
"the shop" and remembers since when stock is kept (`inventory_since`). **The
ledger follows the shop's setting, never the device's license**
(`StockLedger.open` reads the setting): a counter whose license has no stock
shows nothing of it and still moves the goods it sells.
`Feature.multiLocation` has its bit and is compiled off.

`Feature.purchases` (2.0.1) is the seventh switch, `purchases_enabled`, set by
`PurchaseSwitch`. It needs stock: with stock off it is off.

### Wholesale (1.1.0): three features the shop switches on

`Feature.priceLevels`, `Feature.packages` and `Feature.a4`
(`priceLevelsEnabled`, `packagesEnabled`, `a4Enabled`) have a fourth
condition: **the shop switched them on**. Licensed is not enough — a grocery
that happens to hold an "all" license must see exactly what it saw in 1.0.2.

- The switches are settings rows (`lib/config/wholesale.dart`,
  `loadFeatureSwitches` on every start). Settings → Wholesale has one switch
  per licensed feature; choosing the shop type **Wholesale (جملة)** in the
  setup or in the settings switches all three on and makes invoices and
  account statements A4 (`applyWholesaleDefaults`).
- A feature the license does not have has no switch, and a stored "on" for it
  does nothing.
- Tests: these three are **off** unless the test says
  `FeatureGate.switchOn([Feature.priceLevels, ...])`; `FeatureGate.reset()`
  in the tear-down.

"Shop type" (Grocery / Cards & subscriptions / Both / Wholesale) is a runtime
setting, not a flag: it only changes defaults and what is shown first — and,
for Wholesale, switches the three features above on.

### Profit (1.2.0): the fourth feature the shop switches on

`Feature.profit` is opt-in the same way (`featureSwitchKeys` in
`lib/config/wholesale.dart`, the settings row `profit_enabled`): Settings →
Profit & expenses, offered only when the license has the bit. Off — the
default of every shop, also after the update — nothing of costs, profit or
expenses is shown anywhere. The cost SNAPSHOT of a sale is stored whatever the
switch says, so a shop that turns it on later already has its history.
`Feature.dailySummary` is licensed, not opt-in: it has its own on/off setting
like the daily debt report. In tests `Feature.profit` is off until
`FeatureGate.switchOn([Feature.profit])`.

### Users and shifts (1.3.0): the fifth switch, and a feature the second user turns on

`Feature.shifts` is opt-in like profit: the settings row `shifts_enabled`
(the fifth of `featureSwitchKeys`), Settings → Shifts & cash drawer → "Use
shifts", offered only when the license has the bit. Off — the default, also
after the update — nothing of shifts is shown or queried anywhere. In tests
it is off until `FeatureGate.switchOn([Feature.shifts])`.

`Feature.users` is licensed and has **no switch**: with the bit the settings
show a "Users" tile and nothing else changes. What turns the app into a
multi-user app is the shop itself — **the license bit and two or more users
who can sign in** (`UserSession.multiUser`). With the Owner alone, or
without the bit, there is no sign-in screen and every PIN gate behaves as it
did in 1.2.0. (Since 1.4.5 a COUNTER follows its shop: it asks who is
selling as soon as the main device has a second user, whatever the
counter's own license says.)

## Database versions

The schema is at **version 18**. Each version is one class in
`lib/data/db/migrations/`, listed in `AppDatabase.migrations`.

1. **A schema change is always a new version step**, added at the end.
   Never edit or remove an existing migration: phones in the field have
   already run it.
2. **A migration never drops user data.** When it must change rows (version 7
   clears duplicate barcodes), it changes the least it can and writes what it
   did to the audit log.
3. **Every step has a test** in `test/data/migration_test.dart` that opens a
   populated database of the previous version, upgrades it, and checks that
   no row was lost and that the result equals a fresh install.
4. **SQL must run on SQLite 3.9** (Android 7): no window functions, no
   UPSERT, no `RETURNING`, no `VACUUM INTO`, no `RENAME COLUMN`, at most 999
   parameters in one statement.
5. A database from a **newer** version is refused
   (`NewerDatabaseException`), never relabelled. A backup records its schema
   version; an older backup is migrated on restore, a newer one is refused.
6. Multi-step writes go in one transaction, and inside it everything uses the
   transaction, never the outer database.
7. Money is INTEGER minor units of its currency, quantities are INTEGER
   thousandths, rates are two INTEGERs. A currency's decimal places are
   frozen once anything is stored in it.
8. The debt ledger is append-only: its rows are never updated or deleted
   (triggers refuse), a correction is a REVERSAL entry. The one change an
   entry may see is a link being cleared (`invoice_id`, `return_id`) when
   its invoice is deleted.
9. An invoice is never deleted to fix a mistake: it is VOIDED
   (`invoices.voided_at`, counted nowhere, still in the archive) or items
   are RETURNED (`invoice_returns`, own counter `return_no`). Every query
   that counts sales has `voided_at IS NULL`; a new one must too.
10. The background engine (the daily job) opens the database with
   `AppDatabase.open(ownConnection: true)`. The ordinary open would hand it
   the app's own connection — sqflite keeps one per process — and closing it
   there would close it for the app.

What each version did:

| Version | What |
| --- | --- |
| 1 | Everything: products, units, currencies, invoices, customers, accounts, card codes, audit log |
| 2 | No table change: the name search columns recomputed with the stronger Arabic normalization |
| 3 | Normalized, indexed search columns on the invoice snapshots (archive search at 50,000 invoices) |
| 4 | What selling card codes needs: batch expiry, status notes, sale snapshots, audit product columns |
| 5 | The debt ledger rebuilt (types, direction, receipts, never-edited triggers); credit limits |
| 6 | The undo record of a bulk price change |
| 7 | `products.barcode` unique (duplicates cleared, logged as `BARCODE_DEDUP`); short codes stored the way they are looked up |
| 8 | Void and returns: `invoices.voided_at` / `void_reason` and the renewal dates before the sale; `invoice_returns` + `invoice_return_items`; the ledger rebuilt once more for the RETURN type (`return_id`, `return_no`), every row and id kept |
| 9 | No table change: every stored barcode in the one canonical form (UPC-A as EAN-13, UPC-E expanded, GTIN-14 with a leading 0 shortened); barcodes that became equal are cleared by the rule of version 7 |
| 10 | Wholesale (1.1.0). New tables and new columns (NULL or their default on existing rows) — no existing value changes; `price_change_items` is rebuilt with every row kept: `price_levels` (five slots; `products.price_minor` IS level 1, Retail), `product_level_prices`, `product_packages` + `package_level_prices` (one barcode across products and packages: unique index + triggers), `customer_prices`, `customers.price_level_id` / `address`, `currencies.price_round_minor`, the invoice snapshots (`price_level_id` / `price_level_name` / `customer_address`; per line `price_source`, `package_id`, `package_factor_thousandths`, `base_qty_thousandths`, `base_unit_name`; the same three package columns on return lines), `price_changes.level_id` / `price_change_items.package_id` |
| 11 | Turkish and tax (1.1.1). New columns only, every one 0 / NULL on existing rows: `products.tax_rate_bp` (NULL = the shop's default rate), `invoice_items.tax_rate_bp`, `invoices.tax_mode` / `tax_minor` / `tax_base_minor` / `tax_breakdown`, `invoice_returns.tax_base_minor`. The name search columns are recomputed ONLY for rows whose name has a letter the search folds since 1.1.1 — İ, ı, ş, ç, ğ, ö, ü, â, î, û in either case (they were stored lower-cased by the old rule and would no longer be found) |
| 12 | Profit and reports (1.2.0). New columns (NULL on every existing row) and new tables — no existing value changes: `products.cost_minor` / `cost_currency_code`, `product_packages.cost_minor`; the cost snapshot of a sale on `invoice_items` (`cost_unit_minor`, `cost_currency_code`, `cost_rate_num` / `cost_rate_den`, `cost_basis`, `cost_base_minor`) and the line's net revenue (`net_base_minor`); `invoice_return_items.cost_base_minor` / `net_base_minor`; `cost_changes` + `cost_change_items` (undo of the last bulk cost change); `expense_categories` (five presets seeded), `expenses`, `recurring_expenses`; `archive_runs` + `archived_days` (what an archived year leaves behind, per day) |
| 13 | Users, shifts and the sync groundwork (1.3.0). No existing value changes; every existing row gains a `uuid`, this device's id and version 1. On every table of shop data (`SyncSchema.tables`): `uuid`, `device_id`, `row_version`, `created_at`, `updated_at`, `created_by_user_id`, `updated_by_user_id`, a unique index on the uuid and three triggers. New tables: `local_state` (this device: id, name, number prefix, signed-in user, `paused`), `change_log`, `deleted_rows` (tombstones); `roles` (the three presets seeded), `users`, `user_pin_guards`; `shifts`, `shift_cash`, `cash_movements` (with the triggers that freeze a closed shift). New columns: `cashier_name` on invoices, returns and ledger entries; `invoices.voided_by_user_id` / `void_shift_id`; `shift_id` on invoices, returns, ledger entries and expenses; `series_prefix` / `series_no` on invoices, returns and ledger entries; `counters.block_end`; `voucher_codes.reserved_device_id`; `created_by_user_id` on `price_changes` / `cost_changes` |
| 14 | Several devices in one shop (1.4.0). No row is lost and no value a person reads changes. Every `uuid` is REGENERATED in SQL as a 16-byte time-ordered BLOB (it was 36 characters of text; no other device has seen the old one) and every row's `device_id` becomes the device NUMBER (`'0'`); `change_log` and `deleted_rows` are rebuilt for that form and start empty, with a column mask per update (`cols`), the device number, and an index by row. `local_state` gains `device_no`, `role` ('S' on every existing phone), `shop_id`, `epoch`, `clock_offset_ms`, `ro_mask`. New tables: `devices` (the shop's devices; synced), `sync_state`, `sync_peers`, `local_setting_keys` (this device's own; never in a backup). Document numbers keep their values: the stored number is `device number × 10⁹ + series number` and every existing phone is device 0. Links without `REFERENCES` into tables whose ids SQLite hands out again (an audit line's product and subject, the customer a card code was sold to) are cleared where they point at no row, and `trg_soft_links_*` keep them honest from now on (three partial indexes). Tested on a populated version 13 database (`test/data/migration_v14_test.dart`). **Since app 1.4.1 the same step also clears the links that point at a WRONG row** (a product or card batch whose id SQLite had handed out again) and writes one `LINK_REPAIR` audit line with the count, and it leaves a note (`counters.schema14_vacuum`) so that the file is compacted once after the first start — only when free storage is at least twice the file. A database that 1.4.0 had already brought to 14 gets both once at its first start with 1.4.1 (`Schema14Followup`; no schema change — `test/data/soft_link_repair_test.dart`, `schema14_vacuum_test.dart`) |
| 15 | Stock (2.0.0). **No row is touched and none is made**: new, empty tables and new, empty columns, so it takes as long in a shop with 50,000 invoices as in an empty one. Tables, synced: `stock_locations`, `stock_rules` (minimum levels), `stock_movements` (the ledger) and — empty until the version that has their screens — `suppliers`, `stocktakes` + `stocktake_lines`, `stock_transfers` + items, `transfer_receipts` + items, `purchases` + items, `purchase_returns` + items, `supplier_transactions`, `product_groups`. This device's own, never sent, empty in a backup and rebuilt: `stock_levels`, `stock_costs`; `stock_drafts`. Columns: `products.track_stock` / `supplier_id` / `group_id`, `invoices.location_id`, `invoice_items.location_id` (empty = the invoice's), `invoice_return_items.location_id` (empty = the sold line's), `devices.location_id`, `voucher_batches.purchase_item_id`, `shift_cash.suppliers_minor`. Tested on a populated version 14 database (`test/data/migration_v15_test.dart`) and with a counter's unsent 1.4.7 work (`test/sync/sync_upgrade_147_test.dart`) |
| 16 | The activity log (2.0.4). No line is lost or changed for a person: `audit_log` gets `customer_id`, `amount_minor` and `search`, filled for the lines that are there (without a new row version and without a line in `change_log`: every device works out the same), four indexes for the filters, and two triggers that refuse every edit and delete. |
| 17 | What to order, expiry dates and the Excel import (2.0.6). **No row is touched**: new, empty tables and columns. Synced: `purchase_orders`, `purchase_order_items`, `purchase_items.order_item_id` (what was received for an order line; what is still open is worked out, never stored), `expires_at` on `stock_movements` and `stocktake_lines`, `stock_movements.dated_thousandths` (how many of the counted ones carry the date; empty = all). This device's own, never sent: `import_runs`, `import_rows` (what "Undo the import" reads). A `REVERSAL` may now name a count. Tested on a populated version 16 database (`test/data/migration_v17_test.dart`) |
| 18 | Vans, distributors' phones and archived stock (2.0.7). **No row is touched**: new, empty tables and columns. Synced: `archived_stock` (what the removed movements of an archived year add up to, per product and place), `archived_costs` (the average cost at its end), `devices.field_copy` (a distributor's phone), `archive_runs.stock_cut` (from when on the ledger is whole; empty = a run of an older app, whose movements stayed). This device's own: `local_state.field_copy`. The lines of an order may change their product (merging duplicates). Tested on a populated version 17 database (`test/data/migration_v18_test.dart`) |

11. An ARCHIVED year is gone from `invoices` but not from the figures: a
    query that sums sales, tax, returns or profit of a period must add the
    `archived_days` of that period (`StatsRepository.summary`,
    `ProfitRepository.summary`) — and a new column there must be filled by
    `YearArchiveRepository.removeChunk` in the same transaction that deletes
    the invoices.
12. **The sync columns are written by triggers, never by hand** (version 13,
    `lib/data/db/sync_schema.dart`): insert → uuid, device, version 1,
    author; update → version + 1; delete → a tombstone in `deleted_rows`;
    each also a line in `change_log`. A new table of shop data joins
    `SyncSchema.tables` and is installed in its migration
    (`SyncSchema.install`); a table that belongs to the device joins
    `SyncSchema.localTables`.
13. **No `INSERT OR REPLACE` on a sync table** (and no
    `ConflictAlgorithm.replace`): it deletes the row and makes a new one — a
    new uuid for what was only a change. Update, else insert.
14. **`local_state` is the device and never travels in a backup**: a
    snapshot leaves it and `change_log` empty, and a file without that row is
    not a live database (its triggers do nothing). A restored file takes the
    identity of the phone it is restored on; every row keeps its uuid.
15. **Rows that go with their parent leave no tombstone**
    (`SyncSchema.cascadeParents`): the parent's says it all. And **archiving
    a year deletes with the triggers paused** — the archive run and its
    `archived_days` are the record, not one tombstone per invoice. Everything
    else that deletes (one invoice, a range, the retention sweep) is logged.
16. **A closed shift is frozen**: triggers refuse any change to its rows,
    any delete, and any cash movement on it but an ADJUSTMENT. Like the
    ledger's, these triggers are never dropped.
17. **No user row is ever deleted** (`removed_at` hides one), and the primary
    owner is never deactivated, removed or given another role — the database
    refuses too. A permission's stored name (`Permission.wire`) is never
    renamed or reused. Since 1.4.5 a role's list starts with `@v2` and
    also carries what the role sees of each list (`scope.<list>=…`); a
    list without the mark was written by 1.3.0 – 1.4.4 and is read as
    what it meant (`RoleGrants`). No schema step.

18. **A row's uuid is a 16-byte BLOB and its `device_id` a device number**
    (version 14). Text for a screen or a message comes from
    `SyncSchema.uuidText`; nothing compares a uuid with a string. The uuid
    expression is ONE `CAST(… AS BLOB)`: on old SQLite `blob || blob` is
    typed TEXT.
19. **The stored number of a document is not what a person reads**: it is
    `device number × 10⁹ + series number` (`deviceNumberSpan`). Screens,
    papers, file names and search boxes use the series number
    (`seriesNumberOf`, `documentNumber`); the stored one is an identity.
20. **A business timestamp is shop time**: `ShopClock.now()` in Dart,
    `SyncSchema.shopNowSql` in a trigger — never `DateTime.now()` /
    `strftime('now')` directly. On a phone on its own both are the same.
21. **A new table of shop data** also gets its links declared in
    `SyncSpec` (`lib/data/sync/sync_spec.dart`; a test fails otherwise) and
    its bit is in a client's `ro_mask` unless it joins
    `SyncSchema.clientWritable`. **A new setting key** is put in a scope
    on purpose: the shop's (default — it travels to every device) or this
    device's (`SettingsKeys.deviceKeys` / `printerKeys`).
22. **The database's own rules are never switched off for the sync.** Only
    the sync triggers stand still while rows of the Hub are written
    (`local_state.paused`, inside the transaction). A row the rules refuse
    waits; it is never forced in.
23. **A link without `REFERENCES` into a table without `AUTOINCREMENT`**
    (products, customers, units, customer accounts, card batches, the audit
    log: SQLite hands a deleted row's id to the next row) is listed in
    `SyncSchema.softLinks`: the database clears it when its row goes, on
    every device alike. A test fails for a new one that is not listed.
    Better still: give a new link its `REFERENCES`.
24. **`stock_movements` is append-only like the debt ledger** (version 15):
    triggers refuse a change or a delete; a mistake is another movement.
    Nothing writes to it but `StockLedger`, and nothing writes
    `stock_levels` but the trigger and `StockLevels`: the number is the SUM
    of the movements, and the daily check holds it to that. The id of a
    movement is CALCULATED from the line it belongs to (`StockIds`), so two
    devices that both write it write one row. Every path that saves a
    product carries `track_stock`.

## Languages, regions, legal and tax (1.1.1)

Version 1.1.1 adds Turkish and nothing a shop has to use: a shop updated from
1.1.0 looks and prints exactly as before until its owner changes a setting.

### Three languages

- The app language and the invoice language are each Arabic / English /
  Türkçe (`lib/core/l10n/languages.dart` is the one list; the setup, the
  settings and the invoice settings draw it with `LanguageSegments`).
  Turkish is left-to-right.
- `lib/l10n/app_tr.arb` has every key of `app_en.arb`.
  `test/l10n/arb_parity_test.dart` fails on a missing key, a placeholder that
  differs, a plural without the forms its language needs (Arabic: one, two,
  few, many, other) and on the word "Fatura" anywhere but the warning about
  it.
- **Fonts.** Tajawal has no ğ, İ, ş, Ğ, Ş or ₺. Barlow (SIL Open Font
  License, `assets/fonts/Barlow-*.ttf` with its licence beside it) is bundled
  for them: Turkish text uses Barlow first and Tajawal after it, Arabic and
  English use Tajawal first and Barlow after it — on screen
  (`lib/core/text/app_fonts.dart`), on the printed raster and in the PDFs
  (`ReportFonts.themeFor(language)`). `test/core/turkish_fonts_test.dart`
  reads the font files and draws the letters.
- **Search.** `normalizeName` folds İ and ı to "i" before it lower-cases, so
  "İSTANBUL" finds "istanbul" and "IŞIK" finds "ışık" whatever the phone's
  language is. It also reads ş, ç, ğ, ö, ü as s, c, g, o, u (and â, î, û as
  a, i, u), the way أ is ا: a name typed without its Turkish letters —
  "sut", "cay", "isik", "sogan" — finds "süt", "çay", "ışık", "soğan". The
  duplicate-product question uses the same rule, so "sut" is offered as the
  existing "süt". Only the search form is folded: a name is stored, shown
  and printed as it was typed. Other marked letters (é, ñ) are left alone;
  codes and barcodes are not touched.

### Numbers, dates, the week

`RegionFormats` (`lib/core/format/region_format.dart`) is the one place that
knows how a number and a date are written and which day starts the week. It
is filled on every start, in the background job, and when the language or a
region setting changes.

| | Arabic | English | Turkish |
| --- | --- | --- | --- |
| Numbers (automatic) | 1,250.50 | 1,250.50 | 1.250,50 |
| Dates on paper (automatic) | 2026/11/24 | 2026/11/24 | 24.11.2026 |
| Week starts (automatic) | Saturday | Saturday | Monday |

Arabic and English are what they were in 1.1.0. Each of the three can be set
by hand in Settings → Region: numbers 1,250.50 or 1.250,50, dates dd/MM/yyyy
or dd.MM.yyyy, the week from Saturday, Sunday or Monday.

**What a typed number means** (`typedNumberToPlain`,
`lib/core/money/number_input.dart`, by example in
`test/core/number_input_test.dart`):

1. Arabic digits are digits; "٫" is a decimal mark and "٬" a thousands mark.
2. With both "." and ",", the LAST one is the decimal mark: `1.250,50` and
   `1,250.50` are both 1250.5.
3. One kind of mark typed more than once is thousands: `1.250.000`,
   `1,250,000`.
4. One mark alone is the decimal mark: `1250.50`, `1250,50`, `12,5`, `0.125`.
5. The one exception, only where numbers are written 1.250,50: a single DOT
   after one to three digits (not a leading 0) and followed by exactly three
   digits is thousands — `1.250` is 1250 there, as a Turkish owner means it.
   `1,250` is 1.25 there and `1.250` is 1.25 everywhere else.

Numbers the app stores or writes for a machine (the database, backups, CSV)
never pass through this: they use the `parsePlain…` / `…ToPlainText`
functions, always with a dot.

### Country presets

The setup and Settings → Region offer Syria / Turkey / Other
(`lib/features/region/region_presets.dart`). A preset only FILLS defaults —
every one of them stays a setting the owner can change:

| | Syria | Turkey | Other |
| --- | --- | --- | --- |
| App and invoice language | Arabic | Turkish | unchanged |
| Base currency | SYP | TRY "₺", 2 decimals | unchanged |
| Dates | automatic | dd.MM.yyyy | unchanged |
| Week starts | Saturday | Monday | unchanged |
| Numbers | automatic | automatic | unchanged |
| Phone country code | 963 | 90 | unchanged |

The base currency is only changed in a shop that has no product, sale or
debt yet; anywhere else the preset says it kept the currency. A shop from
before 1.1.1 has no country and nothing of it is changed by the update.

### Legal & tax (Settings → Invoice → Legal & tax)

Nothing here is hard-coded for a country; the texts are stored per invoice
language (`doc_title_thermal_tr`, …), and a text that was never edited is
the built-in one of that language (`lib/domain/models/legal_settings.dart`,
`lib/features/invoice/legal_text.dart`).

- **Document titles**, one for the thermal receipt and one for the A4
  invoice. Turkish defaults: "Bilgi Fişi" and "Satış Belgesi"; Arabic and
  English print what they printed in 1.1.0. The app never proposes "Fatura"
  or "e-Arşiv", and the first time the owner types a title with "Fatura" it
  says once that Souqi does not issue official e-Fatura / e-Arşiv documents.
- **Legal footer line**: a switch and a text, on for Turkish invoices by
  default ("Bilgi Fişi — Mali değeri yoktur"). Changing it asks for the PIN
  when one is set and is written to the audit log (`LEGAL_FOOTER_CHANGE`).
- **Business identity**: tax number (VKN/TCKN), tax office, MERSİS no, trade
  registry no, address. All optional; a filled one is printed in the header.
- **Tax (KDV / VAT)**, off by default, for any country. On: a rate per
  product from an editable list (0 / 1 / 10 / 20 % to start with) and a
  default rate; prices include the tax unless switched; the invoice shows the
  taxable amount and the tax per rate and the totals; the statistics can show
  sales without the tax.
  - The arithmetic is `computeTax` (`lib/domain/models/tax.dart`): lines are
    grouped by rate, the invoice discount is shared between the groups in
    proportion, and each group is rounded ONCE, half up, in minor units.
  - A sale stores what it showed (`invoices.tax_mode`, `tax_minor`,
    `tax_base_minor`, `tax_breakdown`, and the rate on every line), so a
    reprint never changes when a rate or the switch does.
- The page ends with: "Souqi documents are not official fiscal documents;
  check with your accountant."

### Having the translation reviewed

- **Debug builds only**: Settings → About → Export translations shares one
  CSV (key, Arabic, English, Turkish) that opens in Excel.
- The reviewer corrects the Turkish column; then

  ```
  dart run tool/import_translations.dart corrected.csv
  flutter gen-l10n
  dart run tool/gen_translation_table.dart
  ```

  The import changes only the lines of `app_tr.arb` whose text changed, and
  refuses a text whose placeholders differ from the English ones.
- `lib/l10n/translation_table.dart` is generated
  (`dart run tool/gen_translation_table.dart` after any ARB change — a test
  fails when it is stale). It is only referenced under `kDebugMode`, so a
  release build does not contain it.

## Profit and reports (1.2.0)

Nothing of this is on after the update: a shop sees what it saw in 1.1.1
until its owner turns something on.

| What | License | Turned on in |
| --- | --- | --- |
| Costs, profit reports, expenses | `profit` | Settings → Profit & expenses |
| Daily summary notification | `dailySummary` | Settings → Daily summary |
| Price check | none | Settings → Selling → Price check |
| Demo mode | none (works unlicensed) | Settings → About → Demo mode |
| Archive a year / open an archive | `backup` | Settings → Archive |

### Cost and profit

- **Cost** is optional: per product (any currency) and per package (empty =
  the product's cost × the factor). No cost = "cost unknown" — never zero.
- **The snapshot** (`lib/domain/models/profit.dart`,
  `lib/data/repositories/sale_costing.dart`): when a sale is saved each line
  stores its cost (unit cost, currency, that day's rate, the line's cost in
  the base currency) and its NET REVENUE in the base currency — its total
  less its pro-rata share of the invoice discount, without the tax. The
  lines of an invoice add up to exactly `total_base_minor − tax_base_minor`.
  A card line's cost is the sum of the batch costs of the cards it handed
  out. A later change of the catalog cost never changes a past sale.
- **Profit = net sales − cost of goods sold**, one rounding per stored
  figure, sums are integer sums. A return takes back its share of both on
  the day of the RETURN (cumulative: the returns of a line add up to exactly
  the line); a voided invoice counts nowhere. Lines without a cost are left
  out and the **coverage** says so ("Profit covers 87 % of sales"). Sales
  from before 1.2.0 have no snapshot: they are in the sales and in no
  profit.
- **Reports** (`lib/features/profit/`, behind the admin PIN when "PIN to open
  settings, archive and statistics" is on): per period and per day/month,
  per product, per kind (goods / services and cards — the catalog has no
  product categories), per customer, margin, most profitable, and the "sold
  below cost" list; profit per invoice in the invoice detail; cards and a
  12-month net-profit chart on the statistics.
- **Bulk cost change** with one-step undo (Products menu → Change costs),
  logged as `COST_BULK_CHANGE` / `COST_BULK_UNDO`.
- **"Below cost" on the sale screen** is a quiet note under the line (its own
  switch); it never blocks: Save stays one tap.

### Expenses

Categories (five presets, translated until renamed; the shop's own can be
added), amount in any currency (stored with that day's rate and its amount in
the base currency), date, note, "paid from the cash drawer". Editing or
deleting asks for the PIN when one is set and writes `EXPENSE_EDIT` /
`EXPENSE_DELETE` to the audit log. A monthly recurring expense only REMINDS
(home screen and Expenses screen) once its day has come: one tap records it;
the app records nothing by itself. **Net profit = gross profit − expenses** of
the period.

### Daily summary

The third output of the daily job (`lib/features/debts/report/daily_job.dart`;
one shared time for the debt report, the backup and the summary). The
notification has its own channel and id; the lock screen shows only its
title. A tap opens the summary screen (`lib/features/daily_summary/`), which
can be shared as text or as a picture — through the system share sheet; the
app sends nothing. `DailySummaryRepository` documents every figure;
**expected cash in the drawer = cash sales − cash refunds − expenses paid from
the drawer + debt payments received in cash**.

### Price check

Scan or type → the name and the price at every active level and for every
package, by the sale's own price functions (`lib/features/price_check/`).
Nothing is written. The full-screen price checker for a counter device keeps
the screen on, ignores Back and leaves only through Exit (PIN when set).

### Demo mode

A SEPARATE database file (`souqi_demo.db`), created fresh on every entry and
deleted on leaving and at the next start; the real database is never written
while the demo runs. Licensing, backups, the daily job and archiving are off
inside it, a banner (DEMO / وضع العرض / DEMO MODU) sits on every screen with
one tap to leave, and every paper carries the DEMO mark
(`lib/features/demo/`).

### Archiving a year

Settings → Archive → "Archive a year" (`lib/features/year_archive/`,
`lib/data/repositories/year_archive_repository.dart`,
`lib/core/backup/archive_file.dart`): the invoices, lines, returns and return
lines of a past year go into an encrypted `.souqi-archive` file (password,
the backup's crypto), the file is verified, and only then are they removed
from the database in chunks — each chunk adds its sums to `archived_days` and
deletes its invoices in ONE transaction, so the statistics and the profit of
any period read the same before, during and after. An interrupted run is
continued at the next start, never restarted. The current year is refused.
Debt ledger entries, sold-card snapshots, customers and products are never
removed. "Open archive" is a read-only viewer; what it prints carries ARCHIVE
and COPY. **The file and its password are the only copy of those invoices:
keep them with the backups.**

## Users, shifts and sync groundwork (1.3.0)

Nothing of this is on after the update. **A shop that never adds a second
user sees no login and no change at all**; a shop that never switches shifts
on sees nothing of shifts.

| What | License | Turned on by |
| --- | --- | --- |
| Users, roles, permissions, manager override | `users` | Settings → Security → Users: the Owner, then a second user |
| Figures per user; who did each audit line | `users` | by itself, once the shop has users |
| Shifts and the cash drawer | `shifts` | Settings → Shifts & cash drawer → "Use shifts" |
| Sync groundwork (ids, versions, change log) | none | always there, invisible |

### Users and permissions

- **Settings → Security → Users** (`lib/features/users/`,
  `lib/data/repositories/user_repository.dart`,
  `lib/domain/models/permission.dart`). The first visit asks only for the
  Owner's name — behind the shop's PIN, which is chosen then if the shop has
  none. **The Owner signs in with the shop's PIN**: the PIN the shop always
  had keeps working, with its recovery code and the developer's PIN reset.
  The Owner can never be deactivated, removed or given another role.
- With the Owner alone nothing changes. **The second user who can sign in is
  what makes the app ask "Who is selling?"** — a tile per user, then
  that user's own PIN (4 to 6 digits, stored as a salted hash; five free
  attempts, then a lock that doubles, counted per user). A forgotten PIN is
  replaced by someone who manages users; it is never shown.
- **Roles**: Owner, Manager and Cashier are built in; the shop can rename
  them, change what Manager and Cashier may do ("Reset to defaults" puts them
  back) and add its own. A role is a list of permissions and the largest
  discount it may give. The Owner role always allows everything. As shipped
  until 1.4.4, a Manager may do everything but delete invoices, see cost and
  profit, open the settings, back up / restore and manage users; a Cashier
  sells, takes debt payments and opens and closes their own shift. **1.4.5
  split nine permissions out of these, added what a role SEES of each list,
  and ships a narrower Cashier — see "Who is selling, permissions, lists
  and shifts across devices (1.4.5)".**
- **What a permission gates**: selling, discounts (up to the role's
  maximum), changing a price at the sale, selling below cost, selling on
  credit, debt payments, writing the ledger by hand, returns, voids, deleting
  invoices, cost and profit, statistics, the archive, products, the bulk
  price and cost changes, customers, card codes, expenses, one's own shift,
  cash in / out, managing shifts, settings, backup and restore, managing
  users. In a shop with users the shop PIN is no longer asked at those
  gates — whoever is signed in already entered theirs; the gate is the
  permission. A sale by a user who may sell is still one tap on Save.
- **Ask a manager**: a user who may not do something is told so and can hand
  the phone to someone whose role allows it; that person enters their own
  PIN and the one action goes through. It is written to the audit log with
  both names (`MANAGER_OVERRIDE`), and what the action records stays the work
  of the user who is signed in. Every check is the one function `authorize()`
  (`lib/features/users/authorize.dart`).
- **The session** locks back to the sign-in screen after the "lock again
  after" time without a touch (the setting of everything the PIN opens), and
  when a phone wakes after longer than that — not on every trip to the
  background. "Switch user" is the badge in the home screen's app bar; the
  next user starts on the home screen, never on what the last one left open.
- **Who did it**: every row carries the user who wrote it and the one who
  changed it last; invoices, returns and ledger entries also keep the
  seller's NAME as it was (`cashier_name`), and a voided invoice who voided
  it. A user who is removed stays in the database, so their work keeps its
  name. Adding, changing, deactivating or removing a user, a new PIN and
  every change of a role are in the audit log.
- **Per user** (`lib/data/repositories/user_report_repository.dart`): the
  statistics screen has a "By user" card for the period it shows — sales and
  their count, discounts, returns, voids, and over/short of the shifts
  closed in the period when shifts are on. A return counts for whoever made
  it on the day of the return, a void for whoever voided on the day of the
  void; what has no user is one "No user" line. Invoices of an archived year
  are not in it (the card says so). The statistics screen has no printed or
  shared report, so neither has this card.
- **The audit log** shows "By {name}" on each line a signed-in user wrote
  and filters by user — only in a shop with users.

### Shifts and the cash drawer

- **Settings → Shifts & cash drawer → "Use shifts"** (`lib/features/shifts/`,
  `lib/data/repositories/shift_repository.dart`,
  `lib/domain/models/shift.dart`). Works with or without users: without, the
  shop has one shift at a time; with users, **one open shift per user per
  phone**.
- The home screen gets a "Shift" card (open since when, or none); a tap
  opens the shift, and every past shift is one tap further.
- **Opening** takes the cash in the drawer, per currency. From then on
  every sale, return, debt payment and drawer expense written by that user
  on that phone belongs to the shift — the database attaches it (a trigger),
  no screen has to.
- **Expected cash**, per currency and never mixed: opening + cash sales −
  cash refunds + cash debt payments − drawer expenses + cash in − cash out.
  A sale voided in its own shift took nothing; the money of a sale from
  another shift voided in this one is a refund of this one.
- **Cash in / cash out** need a reason and are logged (`CASH_IN`,
  `CASH_OUT`); in a shop with users they need the permission or a manager,
  without users the shop's PIN when one is set.
- **Closing**: the cash is counted per currency — one amount, or note by
  note (the notes and coins offered are a setting) — beside what the drawer
  should hold and the difference. With **Blind close** only the count is on
  the screen; expected and over/short appear once it is confirmed. Closing
  cannot be undone.
- **A closed shift is never edited** — the database refuses. A mistake found
  later is an **Adjustment**: a signed entry beside the shift ("more / less
  cash than counted", with a reason), added to its over/short and logged
  (`SHIFT_ADJUSTMENT`).
- **The shift report** (Z-report) is printed and shared from the closed
  shift's page: the receipt strip always, an A4 page too while the A4
  feature is on. It is worded in the app language, like the daily summary.
- **Selling with no shift open** is the shop's choice: ask once ("Open
  shift" or "Sell without a shift" — that sale belongs to no shift), or
  refuse the sale until one is open. With a shift open the sale screen shows
  and asks nothing: Save stays one tap.
- "Use shifts" cannot be switched off while a shift is open on the phone.
  Off hides everything and deletes nothing.

### Sync groundwork — no networking yet

(1.4.0 and 1.4.1 built the networking on top of this: see "Several devices in one
shop" below. What this section says about the columns, the triggers and
`local_state` still holds; row ids and the log changed form in version 14.)

1.3.0 only prepares the database for several devices. **Nothing is sent or
received; the app is as offline as it was.** What exists
(`lib/data/db/sync_schema.dart`, `lib/data/repositories/sync_repository.dart`):

- Every row of shop data has a `uuid` (its identity across devices), the
  device that wrote it last, a version that goes up with every change, and
  who wrote and changed it. Triggers fill these; no screen or repository
  does.
- `change_log` (one line per insert, update, delete) and `deleted_rows` (the
  tombstone a deleted row leaves) are what a later version will read. The
  log is kept small at start-up: one line per row, nothing older than 30
  days, at most 20,000 lines (about 2 MB) — small on purpose while no device
  is paired with another; a device further behind takes a full copy.
- **This device** is the one row of `local_state`: an id made once, a name,
  the number prefix, who is signed in. It is never part of a backup: a
  backup restored on another phone becomes that phone's database, not a
  clone of the first.
- **Settings → This device** (`lib/features/settings/device_settings.dart`;
  only with a license that has `users` or `shifts`, never in demo mode): the
  device's name, its number prefix and its id (shown short, copied whole).
- **Device prefix** ("Number prefix" on that page): invoices, returns and
  receipts carry a per-device
  series (`series_prefix`, `series_no`) beside the number they always had.
  The prefix is 1 to 4 Latin letters or digits ("B" → "B-123"); empty — the
  default — numbers look exactly as before, character for character. A
  number already given keeps the prefix it was given with. Every paper and
  file name writes a number through `documentNumber` /
  `documentFileNumber` (`lib/core/format/document_number.dart`).
- **Cashier name on papers**: Settings → Invoice → "Cashier name" (off by
  default, only with the `users` license) prints the name stored with the
  invoice, return or receipt (`printedCashierName`,
  `lib/features/invoice/cashier_line.dart`). A paper from before the shop
  had users has none.
- Counters can be limited to a block of numbers and a card code can be
  reserved for one device; both are unused in 1.3.0.

## Several devices in one shop (1.4.0 – 1.4.4)

1.4.0 is phase **1.4a**, 1.4.1 phase **1.4b**, 1.4.2 phase **1.4c** and
1.4.3 phase **1.4d** — the last — of `docs/sync-design.md` (its "Decisions"
section is what the owner approved; the "What building … settled"
sections say where the build differs from the long text below them — they
are right); 1.4.4 closes two items of the 1.4d review. The database is
version 14 in all five. The phone test of all
of it is `docs/phone-test-1.4.md`. **A shop that never pairs sees one new tile —
Settings → Devices & sync — and nothing else**: no socket is opened, nothing
is announced on the Wi-Fi, and its numbers and papers are what they were.

### What it does

- One phone is the **main device** (the "Hub" in the code): it holds the
  shop. Other phones **join** it and become **clients**: each holds a full
  copy of the shop — products, prices, customers, invoices, balances — that
  the main device keeps up to date, **sells on its own, also with the main
  device switched off, and sends its work up** when the two meet (1.4.1;
  in 1.4.0 a client sold for cash only and its sales stayed on it). What
  only the main device changes — loading, voiding and expiring card codes,
  units, currencies, price levels, expense categories, users and roles, the
  shop's settings (accounts and renewals too until 1.4.3) — a client
  shows greyed under "Changed on the main device only", before anybody
  tries (`HubOnly` in `lib/core/widgets/hub_only_notice.dart`).
- **Everything stays on the shop's Wi-Fi** (a router or one phone's
  hotspot). The app connects only to private addresses — the promise shown
  in About and on both pairing screens, "Souqi only talks to devices in your
  shop; it never connects to the internet.", is kept by
  `test/sync/no_internet_test.dart`. The `INTERNET` permission in the
  manifest is what Android requires for ANY socket, also a local one.
- **Adding a device**: main device → Devices & sync → Add a device shows a
  QR code (and a typed code) good for five minutes and one phone. The new
  phone → Devices & sync → Join a shop scans it. **Joining replaces the
  phone's data**, so the phone first makes a full backup, saves it to
  `Download/Souqi/Backups` and shows its name; Cancel keeps everything. The
  owner confirms the new phone by name on the main device.
- **Removing a device** (main device → the device → Remove): a device that
  is connected is first given the time to upload what it still holds; one
  that is not hands in everything it still holds the next time it reaches
  the main device (1.4.3; before, the owner confirmed that it was lost to
  the shop). The device is refused from then on and says so; its seat is
  free again. A device number is never given to another phone. A
  client that wants to **leave the shop** with work the main device has not
  acknowledged is stopped until it has uploaded, or the owner confirms with
  the PIN.
- **Numbers**: each device numbers its own documents; with a prefix per
  device ("B-12") they are told apart on paper. The main device's numbers
  simply go on.
- **How many devices**: the main device's licence says (`--devices N` when
  the code is issued; codes from before 1.4.0 are for one device and keep
  working unchanged; the trial allows two). Every phone still has its own
  activation code. The number is checked when a device is ADDED; a licence
  that later ends or shrinks removes nobody. The shop name on every paper
  is the MAIN device's licence's: a second phone's own code may spell the
  name differently — it is accepted all the same and changes no name.
- **While paired, a backup is restored and a year archived on the main
  device only** (1.4.3; before, not at all while paired); the other devices
  follow — see 1.4.3 below.

### 1.4.1: a client's work goes up

- **The sale never waits for the network.** A sale, a return, a void, a
  payment, an expense, a shift and its count are saved on the client as on
  any phone — one tap — and go up to the main device when it is in reach:
  at once while connected, otherwise at the next connection, however long
  that takes. The status chip says how much waits ("3 waiting"); Devices &
  sync on the main device shows each device's last sync and how much it
  still holds.
- **Nothing is lost and nothing arrives twice**, whatever is cut: the main
  device takes a batch whole or not at all, says how far it has got, and
  the client forgets a line only then. A sale arrives with its lines and
  its ledger entry, or not yet.
- **A client updated from 1.4.0 uploads the sales it made on 1.4.0** at its
  first connection. 1.4.0 and 1.4.1 do not sync with each other (each says
  "update the app" and keeps selling): update the main device and the
  clients together.
- **Credit on a client**: on credit, part payment, payments and receipts,
  against the balances the client last received. While the client is not
  connected the payment sheet says so ("Balance as of 14:02 — this device
  is offline") and the limit is checked against what the device knows — a
  warning, nothing more (the default). Main device → Settings → "The shop's
  other devices" → "Credit sales on an offline device" → "Require a
  manager's approval": a device that has not synced for over an hour then
  needs, for any sale on credit to a customer who has a limit, the same
  approval as a sale over the limit (PIN or a manager; the audit line says
  "offline"). A cash sale is never asked. When the uploads of several
  devices put a customer over the limit, nothing is undone — the audit log
  says so.
- **The catalog on a client**: products and customers are made and prices
  changed on a client by whoever has the permission. Two devices changing
  the same product are merged column by column; where both changed the
  same column the later change wins (the main device on a tie) and the
  audit log keeps what was lost ("Two devices changed the same thing").
  A client deletes what it may make — an unused product, a package, an
  expense; a product the shop sold meanwhile is switched off instead and
  comes back to that client whole (its packages, prices and history).
- **Users, roles and PINs are the main device's** and work on every
  client: the same people sign in with the same PINs and the same
  permissions.
- **Correcting**: a client voids or returns ITS OWN sale freely while the
  main device has not received it; once it has, only while connected to the
  main device (it says so in plain words). Another device's sale is
  corrected on the main device.
- **Reports**: on the main device, statistics, profit, the daily summary,
  debt figures, debtors and the shift list cover ALL devices, with a filter
  per device. A client shows its own figures and says that the shop's
  figures are on the main device.
- **Jobs**: the daily debt report and the daily summary run on the main
  device only; on a client their pages are greyed with "Runs on the main
  device" (its own switches are kept and apply again if it leaves the
  shop). The automatic backup of a client keeps running while it holds
  work the main device has not acknowledged ("3 waiting for the main
  device — backup still on") and is off after that ("All uploaded to the
  main device — automatic backup is off here"; one "handed over" line in
  the audit log). A manual backup is possible on every device.
- **"Stop selling without the main device"** (main device → Settings →
  "The shop's other devices", 7–60 days, 30 by default): a client that has
  not reached the main device for that long stops selling and taking
  payments until it connects — with a countdown on Home and on the sale
  screen from three days before. The owner can allow the same number of
  days again on that device with the PIN (audit log: who, until when); the
  next connection ends the extension. Nothing is lost: everything can
  still be opened, printed and backed up.
- **Card codes were sold from the main device only** in 1.4.1; since 1.4.2
  a client sells the block of codes it was handed (below).
- **Document numbers always carry their device's prefix** where two
  devices could be confused (lists of card codes, the code look-up, the
  audit log, the debt report): "B-17", or "D2-17" for a device that has no
  prefix; the main device's own numbers stay as they always were. A search
  finds "B-17", "b17" and "17". Settings → This device refuses a prefix
  another device of the shop uses (or used, if it was removed).
- **Updating to 1.4.1** repairs, once, audit-log links that an old
  database may have pointed at the wrong product or card batch (they are
  cleared, and one audit line says how many), and compacts the database
  file once when there is room for it (free storage at least twice the
  file).

### 1.4.2: cards on every device, and the owner's review list

Phase 1.4c. The database is still version 14: everything new that a device
has to remember is a key in its own `sync_state`, which never travels.

- **1.4.1 and 1.4.2 do not sync with each other** (protocol version 3):
  each says "update the app on both devices" — when connecting and when
  pairing — and keeps selling; a client's work goes up at the first
  connection after both are updated. Update the main device and the clients
  together.
- **A client sells cards.** The main device hands each client a block of
  codes of every card product (Card stock → "Cards on each device" →
  "Change how many": 5, 10, 20, 50, 100, 200, or "None" = cards stay on the
  main device; 10 by default) and tops it up, while connected, when the
  client holds fewer than half — oldest expiry first, never an expired code. Selling a card on
  a client asks nobody: the code and its secret are on the phone. A client
  that has sold its block says "No cards left on this device" until it
  meets the main device again.
- **A code belongs to exactly one device at any time.** Whose a code is
  changes only on the main device; a client sells a code only when the row
  says it is its own and it holds the code's secret under its own key; the
  database refuses a sale by anybody else. Two devices that sell "the last
  cards" each sell their own.
- **Codes come back** when the owner takes them back from a device (Card
  stock → the device's menu → "Take its cards back"; "Give it cards again"
  undoes it), when a device is removed while it can
  be reached, and when a device leaves the shop. Stopping the main device
  takes every unsold code back.
- **A lost device**: removing a device that cannot be reached FREEZES the
  codes it held — nobody sells them — and puts one question on the review
  list. The owner releases them to the main device or keeps them frozen,
  with the PIN and a line in the audit log. If the lost phone ever comes
  back it is refused, but the cards it sold are recorded as sold. A
  released code is sold on the main device only, never handed out again:
  should the lost phone have sold it too, the main device finds out and
  says so ("Sold twice", on the review list).
- **The card stock screens of the main device** show, per device: handed
  over, sold, left, frozen.
- **"To review"** (main device: a card with a count on Home, and under
  Devices & sync): what the merge decided and the owner may want to see — a
  price or name that lost to a later change, a barcode two devices gave to
  two products, a customer two devices put over the limit, a product
  deleted on one device and sold on another, "sell anyway" used on a
  counter that could not see the main device, the cards of a removed
  device. Each line says what happened and on which devices, with one tap
  to keep it as it is or to restore.
- **A ledger entry is reversed once.** A client reverses an entry the main
  device has not seen freely; one it has seen only with the main device's
  yes, asked at that moment. The second device is told at once — "Device B
  is correcting this entry", or that it is already reversed — and nothing
  is left waiting.
- **A device's number prefix is given by the main device.** A client
  changes its prefix only while connected (otherwise: "Connect to the main
  device"), and the main device refuses one that any device of the shop
  uses or ever used — two devices cannot end up with the same prefix while
  apart.
- **An expense edited on the main device stays with the device that
  recorded it** under the device filter; the audit log says who edited it.
- **"Hide for today"** on the stop-selling countdown survives a restart of
  the app, until the next day of the countdown.

### 1.4.3: nothing a device did is lost, corrections anywhere, moving the main device

Phase 1.4d. Still database version 14 (again only `sync_state` keys);
protocol version 4.

- **1.4.2 and 1.4.3 do not sync with each other**; both keep selling. Now
  each side says WHICH phone needs the update ("«Counter 3» needs the
  update: it has Souqi 1.4.2, this device has 1.4.3" on the main device,
  "Update Souqi on the main device" / "…on this device" on a counter).
- **A removed or lost phone hands in its work.** When it reaches the main
  device again it sends, once, everything it had not sent — sales,
  returns, voids, payments, ledger entries, expenses, shifts, audit lines,
  card sales — and is then refused for good ("handed in"); it takes no new
  work. Each handed-in document is on "To review" ("received from a
  removed device", with "OK for all of «device»"). A sale the main device
  deleted meanwhile is not brought back.
- **The frozen cards of a lost phone**: the question starts on "Keep
  frozen" and says plainly, before the PIN, that a released card the lost
  phone already sold will be sold twice. A card sold twice is on "To
  review" once.
- **Corrections on any device.** A counter voids or returns any invoice of
  the shop — another device's too, and a sale of cards — with the main
  device's yes, asked before anything else; two devices never correct the
  same invoice ("«A» is not finished with this invoice"). Its own invoice
  that the main device has not seen it corrects offline.
- **Customer accounts and renewals on counters**, offline. An account
  renewed on two devices at once: both sales stand, it moves one period per
  payment, and "To review" says so. Debts of the same minute are paid in
  the same order on every device.
- **Two customers that are one** (same phone, or same name and no phone,
  made on two devices) are on "To review": one tap (with the PIN) merges
  them — balances, invoices, cards and accounts move — and "Undo merge" on
  either customer's page puts everything back.
- **A deleted product made again with its barcode** takes its old sales
  back; "To review" also offers "Bring «name» back".
- **Hand cards to a device by hand**: Card codes → the device → "Hand over
  cards", product and count.
- **Restore on the main device while paired**: the shop's devices stay
  paired, every device checks its copy against the restored main device and
  its sales come back; card sales on the main device wait until every
  device has done so. A counter still cannot restore.
- **Archive a year while paired** on the main device; the counters follow
  on their own. A sale that arrives late for an archived year is kept and
  is on "To review".
- **"Check everything against the main device"** on a counter compares the
  two copies row by row and puts right what differs; it also happens on its
  own when a counter was away for longer than the main device keeps its log
  (no more "join again").
- **Moving the main device**: "Move the main device here" on a connected
  counter's row (the others follow without a scan); "Make this phone the
  main device" on a counter when the main device is lost (type MAIN; the
  old main device's unhanded cards are locked until its key is imported
  from its backup, or written off; when the old phone comes back it is made
  a device of the shop with one tap — since 1.4.4 it hands in and is
  retired); "Replace with a new phone" keeps a
  device's name and prefix on a new phone.
- **"Check the connection"** (Devices & sync, on both sides) says why two
  phones do not meet — no Wi-Fi, a guest network that keeps phones apart,
  the main device asleep — and how fast and how far apart their clocks are.
  "Copy the report" holds no customer, sale, price or key.

### 1.4.4: the replaced main device hands in, kept deletes on the review list

Still database version 14 (again only `sync_state` keys); protocol
version 5 — **1.4.3 and 1.4.4 do not sync with each other** ("update the
app", naming the phone), both keep selling. Also the Items layout setting
(below, under Printers).

- **An old main device replaced by "Make this phone the main device"**
  (not a move) that comes back no longer becomes a counter with a tap. It
  stops taking work ("This phone was the main device"), finds the new
  main device by itself (or through a counter that follows it), sends
  once everything it had not sent — sales, returns, voids, payments,
  ledger, expenses, shifts, audit lines, card sales — then hands over its
  card key and its main-only state (its locked cards become readable on
  the new main device) and is retired like a removed device. Each
  handed-in document is on "To review". To use the phone again: leave the
  shop and join as a new device.
- **An invoice deleted on the old main device while it was away** that
  another device still holds is kept, and "To review" says so: "Invoice N
  kept", naming the returns (and their refunds) that only the old main
  device held and that went with the delete — "check the money". "Delete
  it" (PIN with the delete-invoices permission) deletes it on every
  device.

### Where it lives

| What | Where |
|---|---|
| Schema, triggers, uuids, number blocks, client restrictions | `lib/data/db/sync_schema.dart`, `migrations/migration_v14.dart` |
| What a client sends up, and how the main device takes it | `lib/data/sync/sync_outbox.dart`, `sync_receiver.dart` |
| Card codes handed to the devices (1.4.2) | `lib/data/sync/code_leases.dart`, `lib/features/vouchers/lease_widgets.dart` |
| Who may reverse a ledger entry (1.4.2) | `lib/data/sync/correction_claims.dart` |
| "To review" (1.4.2) | `lib/data/sync/review_list.dart`, `lib/features/sync/review_list_screen.dart` |
| A removed device's hand-in (1.4.3) | `lib/data/sync/hand_in.dart`, `lib/features/sync/removed_device.dart`, `hand_in_review.dart` |
| Corrections of another device's invoice (1.4.3) | `lib/data/sync/correction_claims.dart`, `lib/features/returns/correction_claim.dart` |
| Renewals on two devices, customer merge (1.4.3) | `lib/data/sync/renewal_chain.dart`, `customer_twins.dart`, `lib/data/repositories/customer_merge_repository.dart` |
| A deleted product made again (1.4.3) | `lib/data/sync/product_revival.dart` |
| Full reconcile, restore and archive while paired (1.4.3) | `lib/data/sync/reconcile.dart`, `reconcile_receive.dart`, `hub_restore.dart`, `archive_mirror.dart` |
| Moving / promoting the main device, replacing a phone (1.4.3) | `lib/data/sync/hub_change.dart`, `code_key_import.dart`, `lib/features/sync/hub_change_widgets.dart` |
| Check the connection (1.4.3) | `lib/data/sync/diagnostics.dart`, `connection_check.dart`, `lib/features/sync/connection_check_screen.dart` |
| What a report counts for which device | `lib/data/repositories/device_scope.dart`, `lib/features/reports/report_device.dart` |
| The 1.4.1 follow-up of schema 14 (link repair, one VACUUM) | `lib/data/db/soft_link_repair.dart`, `lib/data/repositories/schema14_followup.dart` |
| What travels and how it is applied (reader, applier, links, first copy, join) | `lib/data/sync/` |
| Sessions and the running Hub / client | `lib/data/sync/hub_session.dart`, `client_session.dart`, `sync_runtime.dart` |
| Encryption, framing, sockets, discovery, pairing code, device key | `lib/core/sync/` |
| Android: network info, mDNS, bind-to-Wi-Fi, the Hub's foreground service | `android/.../SyncChannel.kt`, `HubService.kt` |
| Screens | `lib/features/sync/` |
| Role of this device for the screens | `lib/config/device_gate.dart` |
| Shop time | `lib/core/utils/shop_clock.dart` |

### Testing it without phones

```
flutter test --concurrency=1 test/sync test/core/sync test/data/sync_spec_test.dart test/data/migration_v14_test.dart
```

(Or `pwsh tool/run_full_suite.ps1 -Paths …` with the same files, which also
stops a run that hangs.)

- `test/sync/simulator.dart` runs several devices in one process: real
  database files, the app's own sessions, links that can be cut after any
  message of either side. `sync_engine_test.dart`, `sync_push_test.dart`
  (uploads) and `sync_chaos_test.dart` are built on it.
- `test/fixtures/sync_1_4_0/` holds a main device's and a client's
  database **written by app 1.4.0+8 itself**; `sync_upgrade_140_test.dart`
  opens them with the current app and proves that the client's 1.4.0 sales
  reach the main device. Never regenerate them with newer code (its README
  says how they were made).
- The chaos test plays seeded random days of a three-device shop in which
  every device works: uploads, cuts on either side, lost answers, batches
  repeated and out of turn, kills, clocks hours apart, removals. A long
  run: `pwsh tool/run_slow_suite.ps1 -Part chaos -Seeds 100 -From 4000`
  (100 days of each kind, every feature on; the same as `SOUQI_CHAOS`,
  `SOUQI_CHAOS_FROM` and `SOUQI_14D=all` in the environment). REQUIRED,
  with at least 200 seeds in all, before a customer gets a version whose
  sync changed. A failure
  prints its seed, the last steps and — for a row one device has and
  another has not — everything each device knows about it; that seed fails
  the same way again, and `set SOUQI_CHAOS_TRACE=1` adds after which step
  the row came to each device and went. (1.4.1 was run on seeds 1000–1119
  and 2000–2149;
  the long run found what the four default seeds did not: a product whose
  delete the main device refused came back to the client without its
  packages.)
- Cards (1.4.2): `test/sync/sim_cards.dart` keeps a book of every card
  ever loaded — who holds it, who handed it to a customer, on which
  invoice — and checks two laws after every step: a code has one owner
  (`expectOneOwner`) and no code is handed to two customers
  (`expectNeverTwice`). `lease_chaos_test.dart` plays seeded days of a
  shop that sells cards on every device — refill under load, the last
  codes sold on several devices at once, removal with codes handed over,
  a lost device that keeps selling, lost answers, restarts of the main
  device — with the same `SOUQI_CHAOS` / `SOUQI_CHAOS_FROM` switches;
  `code_lease_test.dart` and `sync_14c_test.dart` are the single cases.
  (1.4.2 was run on seeds 1000–1149 and 2000–2099 of the card chaos and
  1000–1119 and 2000–2099 of the upload chaos. Upload seed 2034 found a
  fault that was there since 1.4.1: a delete the main device had to say a
  second time was forgotten when it tidied its log, and a late change
  brought the product back without its packages. With a failure,
  `set SOUQI_CHAOS_WATCH=products:name_norm=<value>` beside the trace
  follows one row through every step on every device.)
- 1.4.3: `test/sync/ops_14d.dart` adds the 1.4d steps to the chaos test —
  a removed device coming back with a backlog, a lost device with sold
  cards, twin customers and merges, renewals on two devices, corrections
  across devices, cards by hand, products made again. `set SOUQI_14D=all`
  draws all of them (or a list such as `handIn,customerMerge`; `all,-x`
  leaves one out). After every seed the money law is checked: every
  document once, balances equal to the ledger, a merged customer owes
  nothing, no reversal twice, no claim left, the two card laws.
  `sync_14d_test.dart` holds the single stories; every area has its own
  file (`sync_handin_test`, `sync_corrections_test`, `sync_renewals_test`,
  `sync_customers_test`, `sync_products_test`, `code_handover_test`,
  `sync_reconcile_test`, `sync_archive_test`, `sync_restore_test`,
  `sync_hubchange_test`, `diagnostics_runtime_test`).
- `tool/bench/` holds the two measurement scripts behind the design's
  storage and encryption figures.

### What 1.4 does not do

A client still cannot load, void or expire card codes or change units,
currencies, price levels, expense categories, users or the shop's settings.
The main device does not hand its app to an out-of-date phone over Wi-Fi
(each phone is updated by hand), and the main device is a phone — not yet
a Windows computer. A customer is merged only from "To review", not by
hand.

## Who is selling, permissions, lists and shifts across devices (1.4.5)

What real phones showed on 1.4.4, fixed. Still database version 14 — no
migration: a role's permissions are the same one JSON list in
`roles.permissions`, written in a new form. **Protocol version 6: 1.4.4 and
1.4.5 do not sync with each other** — each says "update the app", naming
the phone, and both keep selling; update every phone of a shop, the main
device first or last, it does not matter. (No message changed: what
changed is what a role's list MEANS, and a 1.4.4 counter reading a 1.4.5
role would take away what the Owner gave.)

### Opening the app never needs the Owner's PIN to sell

1.4.4 treated a counter like the Owner's phone: closed and opened again, it
asked for the shop's PIN before anything, and a cashier cannot know it.

- **A shop with users** (two or more who can sign in): the app opens on
  **"Who is selling?"** — a tile per user, then that user's own PIN. On a
  counter this follows the SHOP (the users came down from the main
  device), not the counter's own license: `UserSession.multiUser`.
- **A shop without users**: the app opens straight on the home screen and
  sells. Only the Owner's part of the app asks for the shop's PIN (below).
- **"Ask for a PIN when the app opens"** (Settings → Security; this device
  only, off by default; `SettingsKeys.askPinOnOpen`,
  `lib/features/security/app_open_lock.dart`): for a phone that should not
  open at all without the shop's PIN. It locks at start and again after
  the "lock again after" time in the background — never on a short trip
  out of the app. Switching it on needs a PIN to exist; switching it off
  asks for it. In a shop with users the tile says that users sign in
  instead. (Since 1.4.6 that shop has "Ask who is selling every time"
  there.)

### A permission for every screen and every action

`lib/domain/models/permission.dart`, `lib/features/users/authorize.dart`,
`roles_screen.dart`, `user_session.dart`.

- **33 permissions in ten groups** (the role editor shows them under these
  headings): *Selling* — sell for cash, on credit, with a part payment,
  discount (with the role's largest), change a price at the sale, sell
  below cost. *Invoices, returns and voids* — open the invoices page,
  returns, voids, delete invoices. *Debts and payments* — open the debts,
  take a payment, write the ledger by hand. *Customers* — open, add, edit.
  *Products and prices* — add, edit and delete, change prices, the bulk
  changes. *Card codes*. *Expenses* — record, edit and delete. *Shifts and
  the cash drawer* — open one's own, close it and count, cash in / out,
  manage every shift. *Statistics and profit*. *Settings, users, backup
  and devices*.
- Nine are new, each a part that left an older permission:

  | 1.3.0 – 1.4.4 | 1.4.5 |
  |---|---|
  | sell on credit (credit and partial) | sell on credit + **sell with a part payment** |
  | debt payments (open and pay) | **open the debts** + debt payments |
  | manage customers (add and edit) | **add customers** + manage customers |
  | the customers page (anybody) | **open the customers** |
  | manage products (add, edit, price) | **add products** + manage products + **change product prices** |
  | expenses (record, edit, delete) | expenses + **edit and delete expenses** |
  | own shift (open and close) | own shift + **close their own shift and count the cash** |
  | devices (the Owner) | **devices & sync** |

- **What a role sees in the lists** — for invoices, returns, debt
  payments, shifts and expenses, each on its own: **the whole shop**,
  **this device only**, or **their own only** (`ScopeArea` × `DataScope`;
  the role editor's last section). A list that is cut says so in one line
  ("You see only what you recorded yourself.").
- **The roles as shipped**: the Owner may do and sees everything, always.
  A **Manager** may do everything but delete invoices, see cost and
  profit, open the settings, back up / restore, manage users and manage
  devices, and sees every list whole. A **Cashier** sells for cash, opens
  the invoices page (their own invoices), opens and closes their own
  shift — nothing else until the Owner switches it on. "Reset to
  defaults" puts either back.
- **NOBODY LOSES WHAT THEY HAD.** A role stored by 1.3.0 – 1.4.4 is read
  with the right-hand column filled in (`RoleGrants.fromV1`) and sees
  every list whole (shifts: whole only with "manage shifts", as before).
  At the first start of 1.4.5 on the main device or a phone on its own
  the roles are rewritten once in the new form
  (`UserRepository.upgradeRoles`, logged as `ROLE_UPDATED`; a counter
  never rewrites, it receives). So yesterday's cashier still takes debt
  payments and still opens an invoice from a customer's page — and is
  not handed the invoices page unasked. The one exception: a Manager or
  Cashier preset that nobody changed AND no user has simply becomes the
  new default (a new shop starts with the 1.4.5 Cashier). **An existing
  shop gets the new Cashier with "Reset to defaults"** in the role
  editor, or switch by switch.
- **In a shop with users no gate asks for the shop's PIN**: the gate is
  the permission, and "Ask a manager" lets one action through with
  another user's PIN, logged with both names — as since 1.3.0.
- **A counter in a shop WITHOUT users** (`UserSession.openCounter`) does
  the daily work without a PIN: selling in every form, payments, returns,
  voids, expenses, shifts, customers, the invoices page. What asks for
  the shop's PIN there is the Owner's part: settings, users, backup and
  restore, devices, deleting invoices, the bulk price and cost changes
  (`ownerAreaPermissions`). Two switches of the shop still hold on every
  device: "PIN to open the debts" and "PIN to open settings, archive and
  statistics". The three hard PIN questions stay everywhere — showing or
  reprinting a card code, reversing a ledger entry, a sale over the
  customer's limit. The main device and a phone on its own are as before.
- **"Other devices can add products and change prices"** (Settings → The
  shop's other devices, on the main device; on by default;
  `SettingsKeys.countersCatalog`): for a shop without users. On, a new
  item typed at a counter's sale is saved as a product and a price changed
  there is kept — until 1.4.4 it was silently not saved, because the
  permission it needed could be given nowhere. Off, counters go on selling
  everything and are told where the switch is. With users the tile is
  greyed: each role's "Add products" / "Change product prices" decides.

### What the main device changes applies on a running counter

`lib/features/sync/live_apply.dart`, called by `SyncRefresher` when
settings, users or roles arrive.

- Feature switches (shifts, wholesale, profit, A4, tax …), the shop's
  settings, users, roles and permissions take effect on a counter **while
  it runs** — until 1.4.4 only after the app was closed and opened.
- Nothing a person is doing is lost and nothing starts over: the cart, a
  text being typed, the open screen and whoever is signed in stay. A
  changed role is in force at the next tap; a user who was removed is
  back at "Who is selling?". The sale's Save waits for none of it.
- `test/sync/live_apply_test.dart` reads the source: a provider that
  reads a setting must be refreshed by `refreshSettingsProviders` (or be
  on its list of this device's own) — a new one that is forgotten fails
  the test.

### Lists say who and where

`lib/data/repositories/list_filter.dart`,
`lib/features/reports/list_filter_bar.dart`, `list_scope_guard.dart`.

- **Every row names its device and its user**: invoices (and voided
  ones: "Voided by …"), returns, the entries of a customer's account
  (credit sales, payments, returns, adjustments), expenses and shifts.
  The user is shown in a shop with users, the device in a shop with more
  than one — by its prefix ("B") when it has one, else its name. A phone
  on its own without users shows what it always showed, and reads its
  lists with the very same SQL (pinned by
  `test/data/list_filter_test.dart`).
- **Filters**: each list has a bar with **device** and **user** beside the
  period control it already had. The device filter is on the main device
  only; a counter lists what it holds and what the role's scope allows.
  The expenses page — which had neither — has both, and the names on each
  row.
- **The role's scope is applied in the query** (`ListFilter`, `listWho`),
  not by hiding rows on the screen, and a single document checks it
  itself: an invoice, a return or a payment receipt opened from anywhere
  (a customer's page, a ledger entry, the profit list, a card code) is
  refused in plain words when the scope does not cover it.
- **A customer's balance is never narrowed.** Under "own" or "this
  device" the account lists only the entries in scope and says so; the
  balance on top, the running balance beside each entry, the statement
  and the limit check are the customer's whole account.
- "Delete these invoices" (by period) is not offered while a device or a
  user is chosen, nor to a role whose scope hides part of the period.
- There is no shop-wide list of payments (a payment is seen in its
  customer's account): none was added.

### Shifts across devices, and Z reports

`lib/features/shifts/`, `lib/domain/models/shift_z_report.dart`,
`lib/data/repositories/shift_repository.dart`.

- 1.4.4 showed "No shift open" on the main device while a counter had one
  open: the home card only knew the signed-in user's own shift on this
  device. It now adds **"Other open shifts: N"** — device, user and since
  when — on the main device for every device, on a counter for the other
  users of that counter.
- **The list of shifts** on the main device holds every device's shifts,
  open and closed, each with its device and user; filters by period,
  state, user and device. A counter lists its own device (every device's
  shifts are complete on the main device only). The list no longer goes
  blank when a shift changes or arrives: what is on screen stays until
  the answer is there.
- **Scope**: the role's "Shifts" scope (whole shop / this device / their
  own) narrows the list, the home card, a shift opened by its number and
  the Z reports. SEEING is the scope; DOING stays the permission: closing
  somebody else's shift, the expected cash under a blind close and
  correcting a closed shift still need "manage shifts".
- **Z report** (the list's app bar): closed shifts of the chosen period,
  user and device added up — per currency the floats, cash sales,
  refunds, payments, expenses, cash in / out, expected, counted and over
  / short; in the base currency the invoices, sales, credit sales,
  discounts, returns and voids. On the main device for the whole shop: a
  block per device and the shop total. A shift counts on the day it was
  opened; a shift still open is listed and is in no total (so a total is
  exactly the sum of the single shifts' own reports, and a blind close
  stays blind). Prints on the receipt printer (58 / 80 mm) and shares as
  a picture or PDF. It needs no permission of its own: it is the sum of
  shifts the user may already see.

### A counter reconnects within seconds

`lib/core/sync/discovery.dart`, `lib/data/sync/sync_runtime.dart`,
`lib/features/sync/sync_providers.dart`, `android/.../SyncChannel.kt`.
Nothing on the wire changed for it.

- The **last known address** is asked first and given 250 ms; then the
  search (mDNS, gateway, the walk) runs beside it instead of after it.
- After a start, a return to the app or a **Wi-Fi change** the counter
  retries after 0.5, 1 and 2 seconds for half a minute before it falls
  back to the slow doubling; any of the three also ends the ten-minute
  pause after a refusal.
- The chip says **"Connecting…"** while it looks, and "Offline" only
  after it looked and did not reach — a counter no longer starts by
  saying "Offline".
- On the main device: a new session of a device closes its older one at
  once (it used to linger a minute), a search probe that says nothing is
  no longer counted as a failed handshake (three of them locked a
  counter's address out for 30 s, which the counter read as "does not
  know me" — ten minutes), and "there is news" is never sent before the
  greeting (the race behind the "cards by hand" test that failed now and
  then; on a phone it dropped a fresh connection for about four seconds).

### A removed phone leaves by itself, and can start fresh

`lib/features/sync/removed_device.dart`, `leave_shop.dart`,
`left_shop_notice.dart`, `lib/data/sync/left_shop.dart`.

- **"Leave the shop" is on the "This phone was removed" card itself** —
  no settings, no Owner's PIN. The PIN is asked only before "leave
  anyway" gives up work that was never sent.
- After leaving, the phone says what it still holds of the shop — its
  users and the Owner's PIN — once in a dialog, then on a card on the
  home screen (until "Hide") and on Devices & sync. It says only what is
  true of that phone (`LeftShopWords`): a shop with no users, only a
  PIN, hears nothing about users or "who is selling", and its button is
  "Remove the shop's PIN".
- **"Reset users and PIN"**: the question, the shop's PIN, a **full
  backup first** (into `Download/Souqi/Backups`, as when joining), then
  one transaction: every user but the Owner is taken off the lists (no
  row is deleted — what they sold keeps their name), the PIN and its
  recovery code are cleared, the lock-outs forgotten, one line in the
  audit log (`USERS_PIN_RESET`). Sales, customers and everything else
  stay. Only on a phone on its own; without the PIN nothing is reset —
  the notice says so, and that a phone meant for something else is
  emptied in Android's settings.

### Sideways (landscape)

`lib/core/widgets/sideways.dart`, `test/features/landscape/`.

- A phone held sideways has some 330 dp of height. The **sale screen**
  stacked favourites, search and totals until the cart had no height
  left; sideways it is two panes — the cart (with the favourites in the
  same list) beside the totals with Save pinned — and the search box
  moves into the app bar. The **quantity sheet** puts its number pad
  beside the form.
- A page that is a column — a search box and bars over a list (invoices,
  products, bulk prices) — is a `FoldingColumn`: upright it is that
  column to the pixel; sideways the bars scroll away with the first drag
  and the list has the page.
- **The screens and the dialogs are in a test matrix** at 640 × 360 and
  780 × 360, with and without the keyboard (`test/features/landscape/`,
  some 280 checks): nothing may overflow and every control must be
  reached by scrolling. The side insets (the camera cut-out, the
  navigation bar) are kept clear for the whole app (`SideSafeArea`).
- Known: on the smallest phone at the large font, with the keyboard up, a
  product name of three lines in the sale's search results shows its
  first line above the keyboard; the rest is one drag away.
- Tablets and split windows keep the upright layout
  (`isSidewaysPhone`: wider than tall, under 500 dp high, at least 560 dp
  wide).

### Smaller things, from the earlier list

- **A PIN lock-out counts elapsed time**, not the clock on the wall
  (`lib/core/security/lock_clock.dart`): moving the phone's date forward
  ends nothing and moving it back lengthens nothing. After a restart of
  the phone only the time since it started counts.
- **Card code lists have no end at 500**: a batch, the expired codes and
  an invoice's codes are read a page at a time by key
  (`VoucherRepository.codesOfBatchPage`), with the batch's true counts on
  top.
- **Plurals** in Arabic, Turkish and English go through ICU everywhere a
  number stands beside a noun; `test/l10n/arb_parity_test.dart` fails a
  new message that glues a count to a word.
- **A trial's invoice count survives a restore**: both copies of the
  license memory keep the highest count (`LicenseMemory.trialPeak`).
- **A damaged database is found before it is opened**
  (`lib/data/db/database_health.dart`): the file is set aside under a
  name with its date — never deleted — and a screen offers "Restore a
  backup", "Try again", "Share error log" and "Start with an empty
  shop". Android's own handler used to delete a corrupt file without a
  word.
- **The items table on 58 mm** keeps its numbers readable at the largest
  font: they never go under half the font (20 dots at font 40); when the
  columns cannot hold them the name takes a line of its own, and at
  worst each number its own line beside its label. 80 mm prints exactly
  what 1.4.4 printed.

### Where it lives (1.4.5)

| What | Where |
|---|---|
| Permissions, groups, scopes, the mapping of old roles | `lib/domain/models/permission.dart` |
| Who is signed in, what they may do and see | `lib/features/users/user_session.dart`, `authorize.dart` |
| The role editor | `lib/features/users/roles_screen.dart`, `permission_labels.dart` |
| "Who is selling?" and the app's PIN at open | `lib/features/users/user_lock.dart`, `lib/features/security/app_open_lock.dart` |
| The PIN gates | `lib/features/security/pin_dialogs.dart`, `admin_lock.dart` |
| "Other devices can add products and change prices" | `lib/features/hub_absence/device_rules_settings.dart` |
| Applied on a running counter | `lib/features/sync/live_apply.dart`, `sync_refresh.dart` |
| Who and where in the lists, the filter bar, the scope of one document | `lib/data/repositories/list_filter.dart`, `lib/features/reports/list_filter_bar.dart`, `list_scope_guard.dart` |
| Shifts of every device, Z reports | `lib/features/shifts/`, `lib/domain/models/shift_z_report.dart` |
| Reconnecting | `lib/core/sync/discovery.dart`, `lib/data/sync/sync_runtime.dart` |
| Leaving, the notice after it, "Reset users and PIN" | `lib/features/sync/leave_shop.dart`, `left_shop_notice.dart`, `lib/data/sync/left_shop.dart` |
| Sideways layouts | `lib/core/widgets/sideways.dart` |
| Lock-outs by elapsed time | `lib/core/security/lock_clock.dart`, `lib/core/platform/boot_clock.dart` |
| A damaged database at start | `lib/data/db/database_health.dart`, `lib/features/startup/` |

### What 1.4.5 does not do

- (A shop-wide list of payments and a permission to return other users'
  sales came with 1.4.6, below.)
- A counter lists and reports its own shifts; every device's shifts and
  the whole shop's Z report are on the main device.
- (The combined Z report on A4, and the recovery screen for damage that is
  first met while the app runs, came after 1.4.6, below.)
- A trial's count is lost only when the phone's Keystore copy is gone
  AND an older backup is restored.
- Nothing was tried on a real phone by the people who built it: the
  steps are `docs/phone-test-1.4.5.md`.

## Payments, connecting and who is signed in (1.4.6)

Twelve fixes after testing 1.4.5 on real phones. Still database version
14. **Protocol version 7: 1.4.5 and 1.4.6 do not sync with each other** —
each says "update the app" and keeps selling; update every phone of a shop.
The reasons are in `docs/sync-design.md`, "What building 1.4.6 settled";
the steps for two phones are `docs/phone-test-1.4.6.md`.

- **A payment larger than the debt is never saved in silence.** A connected
  counter asks the main device what the customer owes at that moment
  (`lib/data/sync/payment_intents.dart`), and two counters taking the same
  debt at once do not both get "fits". The form says "The customer owes
  only X"; saved all the same, the extra is the customer's credit, on the
  receipt too. Offline the form shows "Balance as of …", and an
  overpayment that comes out of it is on the main device's "To review":
  **Refund it** or **Keep as credit**. The invoice page shows paid and
  remaining from the same ledger on every device.
- **A payment is reversed once.** The second device hears "This payment was
  already reversed on «device»" instead of a success.
- **A cashier who is switched off, or gets another PIN, on the main
  device** is signed out on every counter when the change arrives (a
  counter that is offline: when it reconnects).
- **"Require manager approval"** asks for every credit sale over the limit
  in a shop with several devices, connected or offline, on the main device
  too. (Until 1.4.5: only after an hour without the main device.)
- **The nightly database check never makes a sale wait**: it reads a copy
  of the file, on a thread of its own
  (`lib/data/db/database_health.dart`, `DatabaseCheck.kt`). The automatic
  backup reads from such a copy too and holds no lock any more.
- **A reopened counter reaches the main device by itself**: the last known
  address at once, then the search; retries after 0.5, 1 and 2 s for half a
  minute, then at most every 10 s; at once when the Wi-Fi changes. No
  answer from Android holds it up any more.
- **"Who is selling?" is asked once**: the user stays signed in across
  restarts until "Switch user" or until they close their shift. The Owner's
  part of the app and card codes ask for the user's own PIN again when it
  was not entered lately. Settings → Security → **"Ask who is selling every
  time"** (this device only, off) asks at every start and after the "lock
  again after" time, as 1.4.5 did.
- **Z report buttons**: on every closed shift, and on the main device "Z
  report per device" and "Z report for the whole shop" on the shifts page.
- **A product that is switched off** has a "Re-enable" button in the list
  and in its form; its barcode typed on a new product names it and offers
  "Restore «name»" (`lib/features/products/product_enable.dart`).
- **Permission "Return or void other users' sales"** (34 permissions now).
  A role that sees only its own invoices finds another user's sale by
  typing its invoice number, and returns or voids it. Roles that could do
  it on 1.4.5 still can.
- **A list of every payment** (Debts → the payments button): period,
  device and user filters, the sum, scoped like the other lists by what the
  role sees under "Debt payments"
  (`lib/features/debts/payments_screen.dart`).

### What 1.4.6 does not do

- The approval for a sale over the limit is asked from the balance this
  device knows; a connected counter's is seconds old, an offline one's is
  as old as it says. The sale never waits for the main device.
- Two payments taken OFFLINE for the same debt are both saved; the review
  list on the main device says so once they arrive.
- The whole shop's Z report and the review list are on the main device.
- A nightly check that finds no still moment, or no room for a copy of the
  database, is skipped; the app's next start checks at least once a day.
  An automatic backup without one is not made then: the job says it failed
  and is run again.

### After 1.4.6 (not released yet)

- **A database that turns out damaged while the app runs** shows the same
  recovery screen as at a start — the file set aside, never deleted,
  "Restore a backup" with the date and place of the latest automatic one
  (`lib/data/db/damage_watch.dart`,
  `lib/features/startup/running_damage.dart`).
- **The automatic backup never makes a sale wait**: it is made from a copy
  of the file, on a thread of its own (`DatabaseScript.kt`,
  `lib/data/backup/database_snapshot.dart`).
- **The Z report on A4** — the whole shop, a device or a user — beside its
  receipt buttons, for shops with the A4 forms
  (`lib/features/shifts/shift_z_paper.dart`).
- **A card of a lost phone that was released too early**: sold on the main
  device, brought back and taken as used there, and sold by the phone as
  well — the owner is now told that it was sold twice (card chaos, seed
  3025).
- **Two faults of moving the main device**, found by the long chaos runs
  (seeds 3060 and 3089): what the owner had deleted just before a move came
  back through a counter that had not heard of it; and a counter that had
  only just been greeted by the new main device, promoted in its turn, was
  not believed by it — the shop had two main devices. No protocol change:
  it works with 1.4.6 devices, and what each part does needs the new
  version on the device that does it.

## Stock (2.0.0)

Phase 2.0a of `docs/inventory-design.md` ("What building 2.0a settled" there
has the reasons). Schema 15, **protocol version 8: 1.4.x and 2.0.0 do not
sync with each other** — both keep selling, nothing is lost, and what a
counter sold on 1.4.7 goes up once both are updated. The steps for two phones
are `docs/phone-test-2.0a.md`.

**Off until the owner switches it on** (Settings → Stock → "Keep stock",
offered only with the license bit). Off: no tile, no note, no query, and every
paper and report is what it was, character for character.

- **Every product starts as "not counted yet"** and is counted whenever there
  is time: Stock → "Count" → scan, type, scan the next. The shop goes on
  selling, several phones count at once. A product nobody counted is never
  warned about.
- **The sale never waits.** Its goods leave in the sale's own transaction, on
  the device that sells. More than there is: "Only 2 left" on the line, and
  Save stays one tap. A shop can choose "Forbid" (a manager's PIN, or the
  shop's) or "No warning".
- **A count is right although a phone was offline**: sales from before the
  count that arrive after it do not change it (§6.2; the main device writes
  the correction).
- Returns go back on the shelf, or are marked "Damaged". Write-offs have a
  reason and can be taken back. Minimum levels, a "Low stock" card on Home, a
  line in the daily summary, the stock value at cost.
- **Other devices** count and write off too. Without users the main device can
  switch that off; with users four permissions decide. No existing role gets
  them by itself: the owner is asked once, when stock is switched on.

| What | Where |
| --- | --- |
| The ledger, calculated ids, the count rule | `lib/data/repositories/stock_ledger.dart` |
| The numbers, the daily check, rebuilding | `lib/data/repositories/stock_levels.dart` |
| What the screens ask for | `lib/data/repositories/stock_repository.dart` |
| What the main device does with arriving rows | `lib/data/sync/stock_keeper.dart` |
| The screens | `lib/features/stock/` |
| The goods law of the simulator | `test/sync/stock_sim.dart` |

Not in it, on purpose: several places, transfers and the stocktake with a
review (2.0c); ordering and the Excel import (2.0d).

**Backups are locked as a whole since 2.0.0.** A `.souqi` file used to protect
only the card codes with its password; now the whole database is encrypted,
and only the date, the version and the row counts can be read without it.
Older files still restore. Files made before this version stay as open as they
were — delete them from `Download/Souqi/Backups` once a new one exists.

## Purchases and suppliers (2.0.1)

Phase 2.0b of `docs/inventory-design.md` ("What building 2.0b settled" there
has the reasons). Schema 15 as before, **protocol version 9: 2.0.0 and 2.0.1
do not sync with each other**. The steps for two phones are
`docs/phone-test-2.0b.md`.

**Off until the owner switches it on** (Settings → Stock → "Enter purchases").
Off: every paper and report is what it was, character for character.

- **Receive goods**: scan or search, cartons or pieces, a price for either,
  free goods, an expiry date, discount, transport, tax, "paid now". A draft is
  kept on the phone. It works offline, with the device's own numbers.
- **The average cost** of a product follows from what was paid for it. A sale
  keeps the cost it was saved with. After a delivery the app lists the costs
  that changed, with a selling price that keeps the margin.
- **Putting it right**: void, correct (void and new, with the same date), send
  goods back. What the main device already has needs its yes.
- **What we owe**: one balance per currency for each supplier, payments in
  another currency, "To pay" with the oldest first, a statement. Money taken
  from the drawer is a line of the shift, the Z report and the daily summary.
- **Deliveries are not expenses.** The profit counts the cost of what was
  sold; the app says so when purchases are switched on.
- **Losses** (write-offs and what a count found missing) are a line of the net
  profit.
- **Product groups** narrow the products, the stock, a count and the reports.
  They need stock, not purchases.

| What | Where |
| --- | --- |
| Receiving, voiding, returning | `lib/data/repositories/purchase_repository.dart` |
| Suppliers and their accounts | `lib/data/repositories/supplier_repository.dart` |
| The average cost | `lib/data/repositories/average_costs.dart` |
| The switch | `lib/data/repositories/purchase_switch.dart` |
| What the main device asks about | `lib/data/sync/supplier_rules.dart` |
| The screens and papers | `lib/features/purchases/` |
| The supplier-balance rule of the simulator | `test/sync/purchase_sim.dart` |

2.0.1 was run on chaos seeds 26400–26599, the upload and the card chaos, with
the goods law and the supplier-balance rule checked in every run that keeps
stock. 26480 and 26503 failed on a fault of the simulator and pass since it was
put right. Two earlier seeds found faults of the app: 26010 (a lost cost put
back from "To review" left the average old) and 26208 (a void went up without
its goods when the phone was lost between two batches).

## Several places and stocktakes (2.0.2)

Phase 2.0c of `docs/inventory-design.md` ("What building 2.0c settled" there
has the reasons). Schema 15 as before, **protocol version 10: 2.0.1 and 2.0.2
do not sync with each other**. The steps for two phones are
`docs/phone-test-2.0c.md`.

**Off until the owner switches it on** on the main device (Settings → Stock →
"Several places"). Off: every device sells from the shop, and every paper and
report is what it was, character for character.

- **Places**: warehouses and vans, made on the main device, switched off but
  never deleted. The main device says where each phone sells from. A van
  receives with confirmation; a warehouse beside the shop in one step.
- **Transfers**: "send" takes the goods out at once; the other place says what
  really came. Short, extra, came later, never left, lost, cancelled, received
  twice on two phones (the first word stands), and a reminder on the main
  device after 3 days. The paper has no prices and two lines to sign.
- **"Take from"**: one sale from another place, for who may transfer.
- **Stocktakes**: opened on the main device for a place (everything, groups, a
  supplier's goods, a shelf, a list), counted on any phone also offline, then
  reviewed and applied in one step. Applied is final; lines that come later go
  to the review list.
- **Low stock** names the place that still has it ("Store: 96 → move 24").
- **The places report**: stock and value per place, movements and losses.

| What | Where |
| --- | --- |
| Places and where a phone sells from | `lib/data/repositories/location_repository.dart` |
| Transfers | `lib/data/repositories/transfer_repository.dart` |
| The first word about a transfer (main device) | `lib/data/sync/transfer_rules.dart` |
| Stocktakes | `lib/data/repositories/stocktake_repository.dart` |
| Low stock elsewhere, the places report | `lib/data/repositories/place_reports.dart` |
| The screens and the transfer paper | `lib/features/stock/` |
| The transfer law of the simulator | `test/sync/place_sim.dart` |

Checked for 2.0.2 with the slow suite: timing 44/44, and chaos seeds
27206–27405 of both kinds (400 runs, places, transfers and stocktakes in
every even seed): 399 passed. The one that failed, sync seed 27368, is not
about places: a delete the old main device made before a promote is struck
from its hand-in when the new main device had pulled more of its log than
it knew (`HubChange.retireReplaced`, `HandIn.strikeLines`, app 1.4.4).
Seeds 27055 (a purchase voided on a new main device before its goods and
supplier entries arrived) and lease seed 27101 fail the same way on 2.0.1.
All three are closed in 2.0.3.

### 2.0.3: three failing chaos seeds

Nothing new to use. Schema 15 and **protocol version 10 as before: 2.0.2 and
2.0.3 work together**. The reasons are in `docs/sync-design.md`, "What
building 2.0.3 settled".

- A sale the old main device deleted before a promote, which the shop still
  holds, is always on the review list once that device has handed in
  (27368; `RemovedDevice.sayInvoiceDeletesAgain`).
- A purchase of which only a part has arrived is not voided or corrected:
  "Waiting for the rest of this purchase from «device»". It can be as soon as
  everything is there (27055; `lib/data/sync/purchase_rest.dart`).
- 27101 was the test's mistake, not the app's: the counter that voided the
  sale had not connected yet, so the main device could not know the void.

Checked for 2.0.3: the full suite (8,122 tests), and chaos seeds 27055, 27101,
27368 and 28000–28199 of both kinds: all passed but sync seed 28018. It fails
the same way on 2.0.2 and is open: after a promote, a customer the new main
device had merged into another one is switched on again. It owes nothing and
nothing points at it.

### 2.0.4: the activity log

Schema **16** and **protocol version 11: 2.0.3 and 2.0.4 refuse each other**
("update the app") until every phone of the shop has 2.0.4; each goes on
selling meanwhile. The reasons are in `docs/sync-design.md`, "What building
2.0.4 settled".

- **The audit log is now the activity log** (Settings → Security). It has a
  line for everything a person does: sales, voids, returns, discounts, sales
  below cost, prices and costs (old → new), deletes, shifts and cash, debts,
  stock, purchases, sign-ins and wrong PINs, users and roles, settings,
  devices, backups, the licence. A line says who, on which device, when (shop
  time) and what changed. A PIN, a card code or a password is never in it.
- **Nobody can change or delete a line**, the owner included: triggers refuse
  it. The lines sync like a sale. Archiving a year leaves them where they are.
- **Search and filters**: user, device, type, dates, product, customer,
  amount. Sixty lines at a time; the filtered list goes to Excel (up to
  50,000 lines) or PDF (up to 2,000).
- **"View the activity log"** is a permission of its own, with a scope:
  everything, one device, one user, or only what they did themselves. The
  owner always sees everything. **No role gets it by the update**: the owner
  gives it.
- **Alerts** (Settings → Security → Alerts): many voids, large discounts,
  sales below cost, cash short, a price changed and changed back, sales while
  the main device was not reached, wrong PINs. Each has its own limit and can
  be off. They are read from the log, on Home of the main device and at the
  end of the daily summary.
- **"Void anyway"** for a purchase whose rest is on a device that never comes
  back: main device only, the owner's PIN each time, a warning, a reason, a
  line in the log. Whatever still arrives is taken back.
- Chaos seed 28018 is closed: a merged customer stays switched off also when
  the counter that made it had a clock that ran ahead. So is lease seed 29135
  (new, the same on 2.0.3): a sold card no longer waits on a counter for the
  line of an invoice the main device deleted.

Checked for 2.0.4: the full suite (8,246 tests), the timing tests (46), and
chaos seeds 28018, 27055, 27101, 27368, 29135 and 29000–29299 of both kinds.
With 500,000 lines in the log a page takes under 30 ms, the slowest search
0.7 s, and a sale of five lines 0.2 ms (quiet machine) to 5 ms (busy) more
than without the log (on a desktop).

| What | Where |
| --- | --- |
| The words, the kinds, the scope, an alert | `lib/domain/models/activity.dart`, `voucher.dart` (`AuditAction`) |
| What the repositories write | `lib/data/repositories/activity_log.dart` |
| Search text and amount of a line | `lib/data/repositories/activity_index.dart` |
| Reading it: pages, filters, scope | `lib/data/repositories/activity_repository.dart` |
| The alerts and their limits | `lib/data/repositories/activity_alerts.dart` |
| The screens, the export | `lib/features/activity/`, `lib/features/security/audit_log_screen.dart` |

### 2.0.5: the cash drawer, keyboards, and what was left over

Schema 16 as before and **protocol version 12: 2.0.4 and 2.0.5 refuse each
other** ("update the app") until every phone of the shop has 2.0.5; each goes
on selling meanwhile. The reasons are in `docs/sync-design.md` and
`docs/inventory-design.md`, "What building 2.0.5 settled".

- **Cash drawer** (Invoice settings → printer): one that is plugged into the
  receipt printer opens never, on every cash sale or on every sale, and by
  hand from the sale menu for who has the permission. Every opening is in the
  activity log. **ESC/POS only**: the label language TSPL has no command for a
  drawer, so a printer in label mode has to be switched to receipt mode.
- **Keyboards and scanners in keyboard mode** (USB or Bluetooth) work on every
  number pad; a scanner sells on the sale screen without a tap on a field.
- **"Correct anyway"** for a purchase whose rest never comes: main device, the
  owner's PIN, a line in the log.
- **Alerts as notifications** on the main device and on the phone of a user
  who may view the activity log; Alerts → "Notify me on this phone" turns them
  off for that phone. They are worked out on the phone: one that is not
  connected, or where Souqi was closed, hears of it later.
- **A place per line** of a sale, the **transfer paper in A4**, a **stocktake
  opened on a counter**, **"Count again"** in its review, **merging two
  suppliers** with undo, and **"Correct the cost" by the package**.
- Sideways on the smallest phone at the large font, a long product name in
  the search is read whole above the keyboard.

Mended on the way, found by new chaos seeds: the average cost after the return
of a purchase that was voided on another device (29482, wrong since 2.0.1),
and two phones that received one transfer while stock was being switched off
(29648, 29652, since 2.0.2).

Checked for 2.0.5: the full suite (8,359 tests), the timing tests (46), and
chaos seeds 29300–29899 of both kinds.

| What | Where |
| --- | --- |
| The drawer | `lib/features/invoice/cash_drawer.dart`, `EscPos.openDrawer` |
| Keyboard and scanner keys | `lib/core/widgets/hardware_keys.dart` |
| Notifications | `lib/features/activity/alert_notifier.dart`, `ReportChannel.kt` |
| Merging suppliers | `lib/data/repositories/supplier_merge_repository.dart` |
| Cost by the package | `lib/features/products/correct_cost.dart` |

### 2.0.6: what to order, expiry, reports, products from Excel

Schema 17 and **protocol version 13: 2.0.5 and 2.0.6 refuse each other**
("update the app") until every phone of the shop has 2.0.6; each goes on
selling meanwhile. The reasons are in `docs/sync-design.md` ("What building
2.0.6 settled") and `docs/inventory-design.md` ("What building 2.0d settled").
A shop that keeps no stock and enters no purchases sees nothing new.

- **What to order** (Purchases): per supplier, for the whole shop, in whole
  cartons. The list is corrected by hand, then sent by WhatsApp, printed as a
  strip or A4, or only saved.
- **Orders** are kept and count as "already ordered". Receiving starts from an
  order; what does not come stays open until it comes or is cancelled.
- **Expires soon** (Stock → ⋮): the date is typed at a purchase line or a count.
  How many are left is an estimate: the oldest goods are taken to be sold first.
- **Stock reports** (Stock → ⋮): slow movers, stock on a past date, purchases of
  a period, price history, what is owed by age. All go to Excel.
- **Import products from Excel** (Products → ⋮, main device): template, a
  preview with the errors of every row, import beside the selling, and undo of
  the whole import. Up to 20,000 rows.

Mended on the way (chaos 29967, there since 2.0.1): "it is one delivery" on
the review list failed when the shop had stopped keeping stock since it was
asked. It is answered now, and the supplier's account is right.

Measured on the development PC, database in a file (a phone is several times
slower): with 5,000 products and 40,000 sales, what to order takes 0.1 s,
expires soon 0.14 s, stock on a past date 0.3 s and the other reports less.
5,200 rows are imported in 26 s and taken back in 19 s (database in memory);
522 sales were saved meanwhile, and the longest waited 0.3 s.

| What | Where |
| --- | --- |
| Suggestions and orders | `lib/data/repositories/order_repository.dart`, `lib/features/purchases/order_*.dart` |
| The numbers of the reports, expiry | `lib/data/repositories/stock_reports.dart`, `lib/domain/models/expiry.dart` |
| The pages of the reports, their Excel files | `lib/features/stock/stock_report_*.dart`, `expiry_screen.dart` |
| Reading .xlsx | `lib/core/reports/xlsx_reader.dart` |
| Checking a file, importing, undo | `lib/domain/models/product_import.dart`, `lib/data/repositories/import_repository.dart` |
| The import page and the template | `lib/features/products/import_*.dart` |

### 2.0.7: vans, distributors' phones, archiving frees the stock too

Schema 18 and **protocol version 14: 2.0.6 and 2.0.7 refuse each other**
("update the app") until every phone of the shop has 2.0.7; each goes on
selling meanwhile. The reasons are in `docs/sync-design.md` ("What building
2.0.7 settled") and `docs/inventory-design.md` ("What building 2.0e settled").
A shop without vans and distributors' phones sees nothing new.

- **Vans** (Home, once there is a place of the kind "Van"): "Load van" from
  today's sales, the last working day's sales or the last load; "End of day" on
  the van's phone, on one page: sold, cash collected, goes back, damaged,
  missing. The shop receives and counts what comes back. The owner sees all
  vans, with the last contact and the profit of each.
- **Distributor's phone** (when a device is added, or Settings → Devices): costs,
  profit, suppliers, purchases and the stock of other places never reach it.
  Products, selling prices, customers with what they owe, and all invoices
  without costs are on it. It can never become the main device.
- **Archiving a year** also removes the stock movements of its invoices and
  keeps their sums and the average cost of the year's end. Stock numbers stay
  as they were. Purchases, counts, losses and transfers stay.
- **What to order** counts sales per day over the days a product was in stock:
  one that is often out is suggested higher. Merging duplicate products moves
  the lines of open orders.

Mended on the way, found by new chaos seeds:

- A year that was only half archived when a counter took over, or when a backup
  was restored, could count its archived days twice; and a counter that took
  over before it had followed a finished year gave the others its sales back
  (both since 1.4.3).
- An old main device that came back with a cashier it had made, who had changed
  their own record since: sales of that cashier could arrive without their
  lines (since 1.4.4; 30635).
- The main device is lost while a counter was still receiving: a sale, return,
  delivery, transfer or void whose stock movement had not arrived yet gets it
  on the new main device (since 2.0.0; 30558, 31467, 31500).
- An old main device that had deleted a product and hands in no longer takes
  that product from the sales of the new one (since 2.0.0; 31765).
- A counter that followed a new main device by its code without ever having
  heard of it, and then took over itself, did not know which device it replaced:
  that one could not hand in when it came back (since 1.4.3; 32194).
- The average cost no longer marks a product as changed when it is the same
  (since 2.0.1; 31225, 31257).

Checked for 2.0.7: the full suite (8,756 tests), the timing tests (48), and
chaos seeds 32100–32399 of both kinds, with vans, distributors' phones and
archived years in them (the ones before, from 30150, while it was built). Two of
these failed and pass now: 32194 was mended in the app, 32357 in the check.

| What | Where |
| --- | --- |
| Vans | `lib/data/repositories/van_repository.dart`, `lib/features/vans/` |
| What a distributor's phone never gets | `lib/data/sync/field_copy.dart` |
| The cost of what it sold | `lib/data/sync/field_costs.dart` |
| Archived stock | `lib/data/repositories/year_archive_repository.dart`, `lib/data/sync/archive_mirror.dart` |
| Vans, distributor's phones and archives in the simulator | `test/sync/van_sim.dart`, `test/sync/field_sim.dart` |

## Printers

Receipts are rendered as a picture and sent as ESC/POS raster or TSPL bitmap
(`lib/core/printing/`). A printer works without setup:

- A printer the app knows by its Bluetooth name gets a built-in profile
  (`lib/core/printing/printer_detect.dart`). **XP-365B** → TSPL, 512 dots,
  centred. Add a model there when one is tested on paper.
- Any other printer is asked once, on the first connection: a status
  question in each language, 0.4 s each. The one it answers is the one it
  speaks; a printer that answers nothing is taken for ESC/POS, 512 dots on
  80 mm paper (384 on 58 mm).
- The answer is remembered per printer. Settings → Invoice & printing →
  Printer diagnostics has "Detect the printer's language", the two language
  tests, the image modes and pacing; calibration (moving or narrowing the
  print) is under Advanced there.

### Items layout (1.4.4; first shipped on the 1.0.x line in 1.0.3)

Settings → Invoice & printing → Content → **Items layout**: *List* — each
item a name line and a "qty × price … total" line, the default and what
every earlier version printed — or *Table* (Item | Qty | Price | Total, with
a header row and lines; `lib/features/invoice/invoice_items_table.dart`).
One settings row, `invoice_items_layout` = `list` / `table` (no row = list,
anything else = list); no schema change. The key and values are the ones
1.0.3+4 wrote, so a 1.0.3 shop that chose Table keeps it after updating
(`test/data/items_layout_upgrade_test.dart`). A SHOP setting: greyed on a
counter, every device prints the same layout at its own paper width. It
applies to the two thermal papers with item lines — the invoice (also
voided, reprinted from the archive, shared as image or PDF, and on every
screen) and the return (Item | Qty | Refund: a return has no unit price) —
in ESC/POS and TSPL alike; A4 is always its own table. The table is planned
for the printable width before it is drawn: numbers stay whole — when they
do not fit on one line they break between the number and its unit or
currency, then the item column gives up its share, then they get smaller
(not below the smallest invoice font before a long word of a name may
break). **Since 1.4.5 the numbers have a floor**
(`itemsTableMinNumberFont`: on 58 mm half the invoice font, never under
the smallest font; on 80 mm the smallest font, as 1.4.4 printed): when the
columns cannot hold them at that size the row is *stacked* — the name on
a line of its own across the table, the numbers under it in their columns
— and at worst each number takes a line beside its label. 80 mm and 58 mm
up to font 22 print exactly what 1.4.4 printed
(`test/features/items_table_144.dart` is the frozen 1.4.4 table the
tests compare pixels with). Since 1.4.4 `PaperPair` (the "label … value" lines under the items,
on every paper) never breaks inside a number either: the label wraps, or the
value takes a line of its own.

### A4 documents (wholesale, 1.1.0)

With `Feature.a4` on, each kind of document — invoice, return, payment
receipt, account statement — has its own format in Settings → Invoice &
printing: **Thermal** (the default, the receipt printer exactly as before) or
**A4**. A wholesale shop starts with A4 for invoices and statements.

- An A4 document is a PDF of real text made by the `pdf` package
  (`lib/features/a4/`), in the invoice language, right to left for Arabic,
  with the table header and "page X of Y" on every page.
- **Print** opens Android's own print dialog (`NativeBridge.printPdf` →
  `PrintManager` in `MainActivity.kt`): any WiFi or USB printer the phone
  has a print service for, or "Save as PDF". There is no printer plugin and
  no permission. Share PDF, Send on WhatsApp and Save to phone use the same
  file.
- The preview on the screen stays the receipt strip, with a line saying the
  document goes out as A4.
- Text for the pdf package goes through `BidiSafeTtfFont` and
  `bidiPassSafe` (`lib/core/printing/pdf_fonts.dart`): without them it
  prints boxes for the invisible direction marks and crashes on a vowel
  sign after a hamza letter ("أَحمد").

## The error log

No crash service, no internet. An error nobody caught is written to
`<app files>/logs/errors-*.log` (rotating, under 1 MB in all;
`lib/core/logging/`), a crash on the Android side to `errors-native.log`
(`CrashLog.kt`). **Settings → About → Share error log** hands them to the
share sheet as one text file with the version, the database version and the
license state on top. The values a database error quotes (names, amounts) are
cut off before they are written. Read the stack traces with the symbols of
the same build (above).

## Release checklist

Before the build:

- [ ] `version:` raised in `pubspec.yaml`; the version code is higher than
      the last release.
- [ ] `flutter analyze` — no issues. `pwsh tool/run_full_suite.ps1` — all
      green; `pwsh tool/run_slow_suite.ps1 -Part timing` on a quiet machine.
- [ ] Did the sync change? `pwsh tool/run_slow_suite.ps1 -Part chaos`, at
      least 200 seeds in all, from a seed no run used before.
- [ ] `git status` clean; the commit is pushed.
- [ ] `licensePublicKeyHex` and `expectedSigningCertSha256` are filled in;
      `developerWhatsApp` is your number.

The build:

- [ ] `pwsh tool/build_release.ps1` ends with "certificate matches" and no
      warning.
- [ ] `releases/<version>/` copied to the backup places.

On a real phone, with the APK from `releases/<version>/` (not a debug build):

- [ ] Installs over the previous version and the data is still there.
- [ ] Settings → About shows the version and build number; no "Developer
      tools" section.
- [ ] A new phone starts its trial; the request code is shown; a code issued
      for it activates it; the shop name is on the invoice.
- [ ] A sale: one tap on Save, the invoice prints and shares.
- [ ] The printer was found without choosing a language (try the shop's
      XP-365B and one ordinary receipt printer).
- [ ] A barcode scan with the camera.
- [ ] A backup is made, and restored on the same phone.
- [ ] The daily report or backup runs at its time **while the app is open**,
      and a sale still saves afterwards.
- [ ] Settings → About → Share error log opens the share sheet.
- [ ] Settings → About has no "Export translations" row.
- [ ] A phone that never paired: Settings shows "Devices & sync" and
      nothing else is new.
- [ ] Two phones on one Wi-Fi: one becomes the main device, the other
      joins by QR (its backup appears in `Download/Souqi/Backups`); a price
      changed on the main device shows on the other within seconds; the
      other sells with the main device switched off, shows "1 waiting", and
      the sale is on the main device — with its lines, once — seconds after
      the main device is back.
- [ ] A client updated from 1.4.0 with sales of its own: after both phones
      run 1.4.1 its sales appear on the main device; the main device's
      statistics show them under that device and under "All devices".
- [ ] Cards on two phones (1.4.2): the client shows the cards it was
      handed and sells one with the main device switched off; the main
      device shows it sold under that device when they meet, and hands
      more. A device removed while switched off: its cards are frozen and
      "To review" on Home shows 1.
- [ ] 1.4.3: a phone removed while switched off, with a sale on it, is
      switched on — its sale is on the main device once, on "To review",
      and the phone then says "handed in". The full list is
      `docs/phone-test-1.4.md`.
- [ ] 1.4.5, two phones, a shop WITHOUT users: the counter is closed and
      opened — it sells at once, no PIN; a credit sale, a payment, a
      return, an expense and a shift ask for no PIN there; Settings asks
      for the shop's PIN. A new item typed at the counter's sale is a
      product on both phones.
- [ ] 1.4.5, the same shop gets two users on the main device: the counter
      shows "Who is selling?" without being restarted; the cashier signs
      in with their own PIN, sees their own invoices only, and "Ask a
      manager" lets one refused action through.
- [ ] 1.4.5: a shift opened on the counter shows on the main device's
      home screen as "Other open shifts: 1"; the Z report of the day has
      a block per device and the shop total.
- [ ] 1.4.5: the counter's app is closed and opened beside the main
      device — "Connecting…", then "Synced" within seconds. Sideways,
      the sale's cart scrolls. The full list is
      `docs/phone-test-1.4.5.md`.
- [ ] 1.4.6, two phones: both take the whole debt of one customer at the
      same moment — the second is told "The customer owes only …"; the
      counter's app is closed and opened — nobody is asked who is selling,
      and it says "Synced" within seconds without touching the main device.
      The full list is `docs/phone-test-1.4.6.md`.
- [ ] 1.4.5 and 1.4.6 side by side refuse each other with "update the
      app" and both keep selling: every phone of a shop gets 1.4.6.
- [ ] 2.0.0, updated from 1.4.x without switching anything on: Home, the
      sale, the papers and the reports are as before; Settings has a new,
      switched-off "Stock" section (only with the license bit).
- [ ] 2.0.0, two phones: a counter offline sells, the shelf is counted on
      the main device, the counter comes back — the count is still right. A
      backup shows no name or price without its password. The full list is
      `docs/phone-test-2.0a.md`.
- [ ] 2.0.1, updated without switching purchases on: the papers, the shift
      report and the daily summary are as before. Switched on, two phones: a
      delivery received offline, its average cost, a payment from the drawer.
      The full list is `docs/phone-test-2.0b.md`.
- [ ] 2.0.2, updated without switching several places on: the papers and
      reports are as before. Switched on, two phones: a transfer to a van
      received short on the counter, a transfer received on both phones
      offline counts once, a stocktake counted on both and applied on the
      main device. The full list is `docs/phone-test-2.0c.md`.
- [ ] 2.0.3 over 2.0.2, two phones with purchases on: a delivery received on
      the counter and sent is voided on the main device in one step, and
      corrected in one step on the counter. ("Waiting for the rest…" must NOT
      come up when both phones show "Synced".)
- [ ] 2.0.4, two phones (both must be updated): what a counter did offline is
      in the log of the main device with its user and its time; a manager with
      the scope "one user" sees only those lines; three voids are on Home and
      in the shared daily summary. The full list is
      `docs/phone-test-2.0.4.md`.
- [ ] 2.0.5 to 2.0.7: everything since 1.4.7 on two phones, in sessions:
      `docs/phone-test-2.0.5.md` (2.0.6 is session 12, 2.0.7 is session 13).
- [ ] With the invoice language Türkçe: a receipt prints ç ğ ı İ ö ş ü and ₺
      as letters, not boxes, on the shop's printer.
- [ ] Updated from the previous version: nothing new is visible until it is
      turned on (no profit, no expenses, no price check, no summary).
- [ ] Demo mode in and out: the real invoices, settings and license are as
      they were; a paper printed in the demo says DEMO.
- [ ] The daily summary notification arrives at its time; the lock screen
      shows only its title; a tap opens the summary.
- [ ] Updated from 1.2.0 with its old activation code: no sign-in screen, no
      Users tile, no Shifts section, the PIN asks where it always asked; a
      sale is one tap on Save.
- [ ] With a code that has `users`: the Owner alone changes nothing; after a
      second user is added the app asks who is there, the Owner's PIN is the
      shop's PIN, a cashier is refused a void and "Ask a manager" lets it
      through once; the audit log names both.
- [ ] With `shifts` switched on: open a shift, sell, cash out with a reason,
      close with a count that is short; the closed shift shows the shortage,
      its report prints, and the statistics' "By user" card shows it.
- [ ] A backup made on this phone and restored on it: the users can still
      sign in with their PINs, and invoice numbers go on where they were.

After handing it out: write the customer, the request code and the license
number down (the key generator's `issued.csv` does it), and keep the APK you
gave them.
