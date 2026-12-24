# Souqi 1.4 — multi-device sync in one shop (design)

Status: **APPROVED by the owner on 2026-12-06 with the answers in
"Decisions" below. Phases 1.4a (app 1.4.0+8), 1.4b (1.4.1+9), 1.4c
(1.4.2+10) and 1.4d (1.4.3+11) are built, all on schema 14; 1.4.4+12 and
1.4.5+13 (protocol 6) and 1.4.6+14 (protocol 7) followed real-phone
testing; 2.0.0+16 (schema 15, protocol 8) added stock, 2.0.1+17
(protocol 9) purchases and 2.0.2+18 (protocol 10) several locations; 2.0.3+19
(protocol 10) mends three chaos seeds, 2.0.4+20 (schema 16, protocol 11) is the
activity log, 2.0.5+21 (protocol 12) two suppliers that are one and
stocktakes opened on a counter, 2.0.6+22 (schema 17, protocol 13) orders, and
2.0.7+23 (schema 18, protocol 14) distributors' phones and the stock of
archived years — see "What building 2.0.0 (stock) settled" and the seven
sections after it.** Where
"Decisions" and a later section disagree, "Decisions" is right.
Base of the design: app 1.3.0+7, schema version 13 (sync groundwork: `uuid` /
`device_id` / `row_version` on every row, trigger-written `change_log`,
`deleted_rows` tombstones, per-device number prefix).
Goal of 1.4.0: any number of devices in ONE shop, **no internet**, over the
shop's Wi-Fi or a phone hotspot.

Words used below: **Hub** = the one device that orders and stores the shop's
truth. **Client** = every other device. **Standalone** = a device that was
never paired (every shop today). **Outbox** = a client's own unsent
`change_log` lines. **Shop time** = the Hub's clock.

---

## Decisions (owner, 2026-12-06)

The design was approved with these answers. Every question of §18 that is
not listed here was answered **"as recommended"**.

### Answers

| # | Decision | What it changes below |
|---|---|---|
| Q1 | **Joining a shop REPLACES the phone's data — but only after an automatic FULL backup of that phone**, which is shown to the owner and saved to `Download/Souqi/Backups`. **Cancel keeps everything.** | §1.2, §2.3, §15.1: the backup is made always (not only "when it holds data"), before anything is replaced; the join screen names the file; a backup that cannot be written stops the join. |
| Q3 | **Yes**: cashier devices may create products and change prices, **subject to their permissions**, from 1.4b. | §6, §17. In 1.4a the catalog is read-only on clients. |
| Q4 | **Yes**: correcting an already-synced sale needs the Hub to be reachable. | §6.3 as written. |
| Q6 | A lost device's leased card codes stay **frozen until the Owner decides**. Never returned by a timer. | §8.4 as written. |
| Q8 | Offline credit over the limit = **a warning by default**; a setting **"require manager approval"** is available. | §9.2: `credit_offline_rule` has two values in the settings screen, `WARN` (default) and `STRICT`; `FORBID` is not offered. (1.4c) |
| Q13 | "Stop selling if the Hub has not been seen" is **a setting, 7–60 days, default 30**; **the Owner can extend it with the PIN on the device.** | §11.3: the seat grant's length is the shop setting `sync_hub_absence_days`; a device past it shows "ask the owner", and the Owner's PIN on that device extends it once by the same number of days (audited). Enforced from 1.4d, as planned; the key is declared in 1.4a. |
| Q15 | **Each device keeps its own activation code. The Hub enforces "max devices" from ITS OWN licence.** The key generator gets `--devices N`. **A code without the field means 1 device (no sync).** Old codes keep working (compat vectors). | §11.2 is simplified: activation payload **version 2 = version 1 + one byte, `max devices`**. There is **no shop id and no "sync" feature bit**: more than one device *is* the sync licence. `--devices 1` (the default) still issues a version-1 code, byte for byte what 1.3 issued, so it also activates an older app. |
| Q16 | The release build gets `INTERNET` (and the local-network permission Android asks for). About and the pairing screen say plainly: **"Souqi only talks to devices in your shop; it never connects to the internet."** A test proves the app makes no non-LAN connection. | §2.2, §3.6: one socket factory (`lib/core/sync/lan.dart`) that refuses every address outside the private ranges; a test that no other file opens a socket; a test that a shop which never pairs opens none at all. |
| Storage | **Adopted**: the 16-byte time-ordered BLOB + the device number, in schema 14, regenerated in SQL; migration test on a populated version-13 database. | §14. |

### To be fixed before any pairing code (all part of 1.4a)

| Fix | How it is built |
|---|---|
| **Compacting the change log never drops a line the Hub has not acknowledged.** | `SyncRepository.compact` works by role. Standalone: as in 1.3 (30 days / 20,000 lines). **Client: nothing is ever dropped by age or by size** — lines of the same row are folded into one (their column masks OR-ed) and that is all, until the Hub's acknowledgement (1.4b) removes them. Hub: a line goes once every active device has pulled past it, or at 90 days / 250,000 lines. |
| **Foreign-key clears do not flood the change log.** | The update trigger of every table computes the mask of the columns that changed. A column that a parent's delete set to NULL (`ON DELETE SET NULL`, and the parent is gone) is not counted; an update whose mask is 0 writes no log line and does not move the version. An update that changes nothing is no change either. |
| **Every card code is reserved to exactly one device when sync is on.** | Until leases exist (1.4c) **one device — the Hub — owns all codes**: becoming the Hub reserves every code to it, codes loaded later are reserved at once, a paired device sells only codes reserved to itself, and a trigger refuses to mark a code SOLD on a device that does not own it. A client loads no codes and sells no stock cards. |
| **Settings have a scope: shop / device / printer.** | `SettingsKeys.scopeOf`. Shop settings sync. Device settings (language of the app, font size, output mode, formats, report folder, counters of this phone…) and printer settings (address, language, calibration, paper, margins, pacing…) never leave the device and are never logged as changes. A joining device keeps its own device and printer settings. |
| **`invoice_no = device_no × 10⁹ + series`, the Hub keeping today's numbers.** | §7.2 as written. The Hub is device 0, so its numbers are unchanged, character for character; a client's counters start at its base at pairing. What is shown is the series number (`documentNumber`). |

### Also decided

- The two benchmark scripts behind §3.1 and §14 live in `tool/bench/`.
- **1.4a = the scope of §17**: catalog (and everything else the Hub holds)
  DOWN from the Hub to the clients, pairing, discovery, transport, the sync
  status on every screen, the device list, revoke. **Clients stay cash-only
  in 1.4a.** The in-process multi-device simulator and the chaos tests are
  built before the network.

### What building 1.4a settled (differences from the text below)

- **A device number in a `device_id` column is decimal text** (`'0'`, `'1'`):
  the columns were declared `TEXT` in schema 13 and SQLite converts a number
  stored in such a column to text. `change_log` / `deleted_rows` are new
  tables and hold real integers.
- **The uuid expression is wrapped in one `CAST(… AS BLOB)`.** On old
  SQLite (Android 7–9) `blob || blob` yields a value typed TEXT; written as
  in §14.2 the id would have been stored as text on exactly the old phones.
- **The Hub sends every table, not only the catalog.** A client is a full
  read copy of the shop (invoices, ledger, shifts, codes as opaque rows)
  plus its own sales. Sending "only the catalog" would have left a client's
  balances and statistics frozen at the moment it joined.
- **What a 1.4a client may not write is refused by the database itself**:
  `local_state.ro_mask` (one bit per table) makes the sync triggers of the
  Hub-only tables abort with `souqi:hub_only`. Lifting a restriction in
  1.4b is clearing a bit — no schema change.
- `review_items`, `sync_rejects`, `leased_codes`, `correction_leases`
  (Appendix A) are not in schema 14: each comes with the phase that uses it.
  Schema 14 has `devices` (synced), `sync_state`, `sync_peers` and
  `local_setting_keys` (local).
- **A row travels at its NEWEST line only** (instead of §4.1's "one line,
  one message"). The Hub's reader skips every log line that has a later
  line for the same row, and sends the row as it is NOW at the position of
  that newest line. A row changed fifty times since a client last came
  travels once; and no client ever sees a state of a row that the Hub's own
  rules would no longer accept (a shift that was closed after its cash was
  counted arrives closed, with its cash). `change_log` has an index
  `(tbl, row_uuid, seq)` for it.
- **Rows that cannot be written yet WAIT** (§4.5). A row whose parent has
  not arrived, or that a rule of the client's own database refuses as
  things stand (a unique code another row still holds), is kept in
  `sync_state` (`pend:` keys, with the reason) and tried again after every
  batch, in the same transaction that moves the cursor. Two rows that
  traded a unique value are untied by parking the value (NULL) on the row
  whose own newest state is on its way. The database's rules are never
  switched off for the sync — only the sync triggers stand still
  (`local_state.paused`, set and cleared inside the transaction).
  Two things the chaos tests found on top of that: **rows that wait for
  each other** (a user who changed their own record; two users, each last
  changed by the other) can never be "first" — one of them is written
  without the link it cannot have yet and gets it a moment later, in the
  same transaction; and **a row that waits for a row the Hub then deleted**
  goes with it (where the link is its life: `ON DELETE CASCADE`, or a
  column that may not be empty) or goes on without the link.
- **A link the schema never declared does not outlive its row**
  (`SyncSchema.softLinks`). Six old tables have a plain `INTEGER PRIMARY
  KEY`: delete the newest product and the next product gets its id. An
  audit line's `product_id` / `entity_id` and a card code's
  `sold_customer_id` have no `REFERENCES`, so they kept the old number and
  then silently pointed at the NEW product or customer — on that device
  only, since another device knows rows by uuid. Schema 14 clears the ones
  that point at nothing, and `trg_soft_links_*` clear such a link when its
  row is deleted (on every device alike, also when the sync deletes the
  row) and store an audit line written about a row that is already gone
  without the link. Like an `ON DELETE SET NULL`, that is no change of the
  child: no version, no log line. A link into a table with `AUTOINCREMENT`
  needs none of this (its ids never come back).
- **The first copy is EXACT, not fuzzy** (instead of §4.4). The Hub makes
  the copy with the backup's own snapshot (one read transaction, with the
  log position read inside it), strips what is the Hub's own (its local
  settings, its sync state, its keys), and sends it with its SHA-256. No
  replay window, no "rows seen twice": the client starts at exactly the
  position the copy was taken at. Measured cost on the Hub is the cost of
  a backup.
- **Joining is the restore's swap** (`RestoreJournal`): the phone keeps its
  install id, its name, its own device settings and its own card-code key;
  an interrupted swap is rolled back at the next start like an interrupted
  restore. The Hub adds the device when the owner says yes and **takes the
  adding back** if the connection ends before the phone has said that its
  copy is in place — a failed join never costs a seat.
- **Device numbers are never reused**, a returning install keeps its
  number, and its number prefix is suggested (B, C, …) — the Hub keeps
  whatever numbers it had (`invoice_no = device_no × 10⁹ + series`, Hub =
  device 0, so its numbers are today's numbers).
- **The jobs of one device are device settings**: the automatic backup,
  the scheduled debt report and the daily summary (their on/off switches,
  times and retention) stay on the device that runs them. A client that
  joins does not inherit the Hub's schedule, and the Hub's backup is not
  suddenly made on three phones.
- **Shop time** (§5) is one number per client, `local_state.
  clock_offset_ms`, measured at every hello (differences under 2 s count
  as none). The triggers (`SyncSchema.shopNowSql`) and the Dart side
  (`ShopClock`) read the same number.
- **Android permissions**: `INTERNET`, `ACCESS_NETWORK_STATE`,
  `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `WAKE_LOCK`,
  `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`.
  `ACCESS_LOCAL_NETWORK` (the "nearby devices on the local network"
  permission of §3.6) is NOT declared: at target SDK 36 it is granted
  implicitly and declaring it changes nothing; it becomes necessary with
  target SDK 37, and the Kotlin side already asks for it there.
- **"Never the internet" is enforced in one file.** Only
  `lib/core/sync/lan.dart` may open or accept a connection, and it refuses
  every address outside 10/8, 172.16/12, 192.168/16 and 169.254/16 before
  any socket call; the Hub binds each private address by itself, never
  `0.0.0.0`. `test/sync/no_internet_test.dart` keeps both halves true: no
  other file under `lib/` (or in the Kotlin code) may name a socket, an
  HTTP client or a name lookup, and the running app is watched opening no
  socket while on its own and only private addresses once paired.
- **The licence** (Q15): activation code payload version 2 = version 1 +
  one byte "max devices" (a code for 1 device is still written as version
  1, so codes for single-device shops are bit-for-bit what they were).
  Trial = 2 devices, unlicensed = 1. The Hub counts devices not removed
  (itself included) against its own licence when a device is ADDED; a
  licence that later shrinks removes nobody. `keygen --devices N`.
  **The shop's name is the Hub's licence's**: a licence writes its shop
  name into the shop-name setting, which is a setting of the shop — so a
  client's own code (each device keeps its own) does not write it, however
  the name is spelled in it, and is accepted and checked all the same.
- **A pairing code** is good for five minutes and for ONE device; three
  wrong tries from an address close the door to it for 30 seconds. The QR
  carries the Hub's addresses, the port, the one-time secret and the id of
  the Hub's key; the typed form is the address plus the secret. The code
  itself says what became of the phone that took it (`OpenPairing.added`:
  its copy confirmed, or its connection over without that) — the "add a
  device" page waits for that and guesses nothing from the device list,
  which the shop's other phones change too.
- **Not in 1.4a** (comes with 1.4b–d, as planned): a client's sales going
  UP, credit and payments on a client, shifts on a client, card codes on
  a client, corrections of synced sales, the review list, moving or
  promoting the Hub, restoring a backup or archiving a year while paired
  (both refuse with an explanation: remove the other devices first).

### What building 1.4b settled (differences from the text below)

App 1.4.1, schema still 14: nothing in 1.4b needed a new table or column.

- **Protocol version 2; 1.4.0 and 1.4.1 do not talk to each other.** A
  1.4.0 Hub would not understand an upload and a 1.4.0 client would be sent
  its own rows back, so the hello is refused with `version` in both
  directions (the Noise prologue is unchanged, so the refusal is delivered
  and shown as "update the app on both devices"). Both keep selling;
  nothing is lost; the client's sales go up at the first session after both
  are updated.
- **A client's outbox is its `change_log`** — no second queue (instead of
  §4.3's separate "outbox"). Whatever a client writes leaves a line as it
  always did; the lines are what is still owed to the Hub. A batch
  (`SyncOutbox.read`) is "every row whose newest line is in `(from, upTo]`,
  as the row is now", with the columns the client changed (`cols`; "made
  here" = all). The Hub (`SyncReceiver.receive`) takes a batch in ONE
  transaction and only when `from` is exactly what it last acknowledged for
  that device (`sync_peers.pushed_seq`); anything else — a batch twice, an
  old batch, a batch after a lost acknowledgement — changes nothing and is
  answered with the Hub's position, which the client realigns to. So an
  upload is idempotent twice over: by position, and by uuid.
- **Acknowledged = gone from the client's log.** `SyncOutbox.acknowledge`
  deletes the lines the Hub has confirmed (never a row that changed again
  meanwhile). That IS the compaction of a client's log; the periodic
  compaction never drops a line that was not acknowledged and keeps the
  "made here" mark of a row (`op = 1`), which is how a device knows a row
  is still its own alone (`SyncOutbox.isPrivate`).
- **A paper goes up whole, and nothing goes up before what it points at.**
  With the rows of a batch (100 log lines) ride along, as they are now:
  the parts of every paper in it that have not gone up (the items and the
  ledger entry of a sale or a return, the cash of a shift), and every row
  MADE ON THIS DEVICE that one of them points at (the product typed in at
  the till and priced again in the evening, the customer, the shift the
  sale was rung up in) — with its parts. Their own turn would come later
  (a row travels at its newest line); they go now, the batch stays in the
  order of the log, and the acknowledgement strikes their lines too.
  Without this the Hub could hold a sale without its lines — or keep a
  whole day's sales waiting for a shift that was closed in the evening —
  until a later batch. (Stretching the batch to that later line instead
  was tried first: one open shift then made the whole backlog one batch.)
- **The Hub does not echo.** What the Hub stored exactly as a device sent
  it is logged under THAT device's number, and the reader skips, for a
  device, rows all of whose newer lines are its own. What the Hub changed
  on the way in (a merge, a parked duplicate, a clamped stamp) is logged
  under the Hub's number and does go back.
- **Merge is per column, by `updated_at`, the Hub wins a tie** (§6.2 as
  written), with one addition: **a stamp from the future is cut back** to
  the Hub's clock + 5 minutes when it arrives, so a phone with a wrong
  clock (shop time not measured yet) cannot win every argument for hours.
  Each lost column is one `SYNC_CONFLICT` audit line (table, row, what was
  kept, what was lost, the device). **The same rule is applied on the
  client when the Hub's change comes DOWN onto a column the client changed
  and has not sent**: only there is it known that the client's change was
  made without having seen the other one (sent up afterwards it would look
  like a change made in full knowledge, and win). The later stamp wins on
  the spot; a column that lost is struck from what the client still has to
  send, and the client's own audit log — which travels up — says what was
  lost.
- **Two devices, one new thing.** The same barcode or code on two new
  products: the second keeps the product and loses the code
  (`SYNC_DUPLICATE`). The same package of a product or the same level
  price (rows whose key is their parent — `SyncSpec.keyOf`): one row; the
  later uuid is remembered as an alias of the first (`alias:` keys) and the
  client is told to rename its row.
- **What a client may delete** is what it may make and the app deletes at
  all (`SyncSpec.clientDeletable`): an unused product, a package, a level
  price, an expense. A product somebody sold meanwhile is switched off
  instead. Any other delete from a client is not carried out and the row is
  sent back — **whole**: on the client the delete took along the rows that
  live with the row (a product's packages, their prices, a customer's
  special price) and emptied the links to it (an audit line's product),
  none of which left a line anywhere. So after the row the Hub says again
  every row that points at it and is not on its way to that device anyway
  (`SyncReceiver._sayAgainWhatPointsAt`; found by chaos seeds 1036, 1049
  and 1055, where the product came back alone).
- **A row whose parent is not on the Hub yet waits on the Hub** (`wait:`
  keys in `sync_state`, retried in every later batch of that device). A
  parent the Hub deleted meanwhile: the link is cleared where the row can
  live without it, otherwise the row is not taken (`SYNC_DROPPED`, with
  what it was). A sale is never dropped: its product link is cleared and
  the line keeps the name and price it was sold at.
- **Ledger entries, cash movements and audit lines are written once**
  (`SyncSpec.writtenOnce`): one the Hub has is never written again.
- **Credit on a client (Q8)**: a client sells on credit against the
  balance it knows. When the uploads of several devices put a customer
  over the limit, nothing is refused after the fact — the Hub writes
  `SYNC_OVER_LIMIT` (customer, limit, balance, device) for the owner.
- **Correcting what the Hub already has (Q4) — no leases yet.** A client
  voids, returns or reverses only what IT made (by number block). While
  the Hub has not seen the paper, freely and offline. Once it has, only
  while the Hub is at the other end of the connection
  (`SyncRepository.hubReachable`: heard within 45 s; cleared the moment a
  session ends) — otherwise `HubOnlyReason.needsHub`, said before any
  dialog opens. Another device's paper is corrected on the Hub. The lease
  of §6.3 is still 1.4c; until then two devices reversing the same ledger
  entry in the same seconds leaves the later reversal waiting on the Hub.
- **Coming from 1.4.0** (`SyncRepository.adoptVersion`, at every start):
  the client's `ro_mask` is made to say what this version allows, and the
  log lines 1.4.0's compaction had folded to "changed" for the sales the
  device made itself are marked "made here" again (once; `rules = 2`), so
  they upload in full. Proven on databases written by 1.4.0+8 itself
  (`test/fixtures/sync_1_4_0`).
- **A session** is: hello (cursor, what was pushed, how much waits) →
  push everything → pull everything → again if something was sold
  meanwhile → idle, woken by the Hub's "there is news" or by local work
  (the outbox is looked at every 2 s). The sale itself never touches the
  network: it writes its rows and its log lines in its own transaction and
  is done.
- **Removing a device** (`HubRuntime.uploadsBeforeRemoval`): a device that
  is connected is given up to 20 s to finish uploading first; for one that
  is not, the Hub knows how many rows it last said were waiting and the
  owner confirms; what is given up is written down (`DEVICE_UNSENT_LOST`).
  **Leaving a shop** on a client with unsent work throws
  `UnsentWorkException` until it uploads or the owner confirms.
- **Whose a row is, for a report** (`device_scope.dart`): an invoice by its
  number block (`invoice_no ÷ 10⁹`; a void counts with its invoice), a
  return by `return_no`, a ledger entry by its receipt, return or invoice
  number and only then by `device_id`, a card sale by the invoice it was
  sold on, a shift by `opened_device_id`, an expense by `device_id` (the
  LAST writer: an expense edited on the Hub counts as the Hub's). The Hub's
  reports cover all devices with a filter per device (removed devices stay
  selectable); balances are always the shop's; archived days carry no
  device and are left out under a filter. A client shows its own figures
  and says where the shop's are.
- **A number is never shown bare where two devices could be confused**: the
  prefix stamped on the document, else the same device's nearest other
  document's, else the device's current one (`devices.prefix`, which a
  device now reports at every hello and the main device writes for itself
  the moment it changes), else `D<device number>` — "D2-17". Device 0
  without a prefix stays as printed. Nothing is written for it. **One
  prefix, one device (D8):** the Device page refuses a prefix another
  device of the shop uses or used (`SyncRepository.prefixesOfOthers`; a
  removed device's papers still carry its prefix). Each device checks what
  it knows: two that pick the same letter while they cannot see each other
  are not stopped — the Devices page shows both, and the reports' device
  filter still tells their papers apart (by number block, not by prefix).
- **The jobs** (§12.1): the daily debt report and the daily summary run on
  the Hub only — on a client never, whether scheduled, caught up at start
  or asked for by hand; its stored switches are left alone (they apply
  again when it leaves the shop) and its pages say "runs on the main
  device" (`device_jobs.dart`, read from the database at every run). A
  client's automatic backup runs as configured WHILE IT HOLDS WORK THE HUB
  HAS NOT ACKNOWLEDGED; the first due backup with nothing unsent is skipped
  and the hand-over is written down once (`backup_handover.dart`:
  `SyncStore.backupHandedOver` + `BACKUP_HANDOVER` in the audit log, which
  goes up like any line). New unsent work switches the backup on again.
  Manual backup stays on every device.
- **What only the main device changes is greyed before it is touched**
  (the 1.4a review): a setting, a switch or a whole form that is the Hub's
  is shown disabled under the banner "Changed on the main device only" —
  it never moves and is refused afterwards; forms open read-only with no
  Save (`hub_only_notice.dart`, `DeviceGate`). The two things that are
  still said at the tap are a return or a void of a paper the Hub already
  has while the Hub is out of reach (Q4: it depends on the moment, not on
  the device).
- **Q8 and Q13 came forward into 1.4b.** *Credit on a device that is out of
  touch* (`credit_offline_rule`, a shop setting on the Hub): `WARN` (the
  default) adds one line to the payment sheet — "balance as of <last
  sync>, this device is offline" — and asks nothing; `STRICT` asks for the
  same approval as going over the limit (shop PIN / a manager with
  `manageCustomers` / a plain confirmation in a shop without a PIN) when
  the device is not connected, its last sync is older than 60 minutes or
  unknown, something goes on the account and the customer has a limit; the
  override line in the audit log says `offline: 1`. A cash sale is never
  asked. *Stop selling without the main device* (`sync_hub_absence_days`,
  7–60, default 30; `hub_absence_repository.dart`, `SellingGuard`): "last
  met" is the newest of the last greeting, the last rows taken and the end
  of the last connection; past the limit sales, returns, voids and ledger
  entries stop (reading and printing do not), with a countdown on Home and
  the sale screen from three days before. The Owner allows the device to go
  on for the limit again, on the device, with the PIN
  (`HUB_ABSENCE_EXTEND`: days, until, by whom); the first meeting with the
  Hub ends the extension. The clock is the licence's (a date set back does
  not help).
- **Two repairs ride with the update, without a schema step**
  (`Schema14Followup`): links that point at a WRONG row in a database that
  was at version 13 or was brought to 14 by 1.4.0 (`soft_link_repair.dart`:
  a link stays only when its row exists and the log itself proves it is
  the right one; otherwise it is cleared and one `LINK_REPAIR` line says
  how many), and one VACUUM after the migration when free storage is at
  least twice the file (`counters.schema14_vacuum`).
- **Still Hub-only after 1.4b** (1.4c–d as planned): selling card codes,
  customer accounts and renewals, units, currencies and rates, price
  levels, expense categories, users and roles, shop settings; correcting
  another device's paper; the review list; moving or promoting the Hub;
  restore and archive while paired.

### What building 1.4c settled (differences from the text below)

App 1.4.2, schema still 14: nothing in 1.4c needed a new table or column.
Everything new that a device must remember is a key in its own `sync_state`
(never synced): `lease:<uuid>`, `hold:<N>`, `rel:<uuid>`, `claim:<kind>:<uuid>`,
`sure:<N>`, `twin:<uuid>`, `rev:<audit id>`, `absence_hidden`.

- **Protocol version 3; 1.4.1 and 1.4.2 do not talk to each other.** A 1.4.1
  client would be handed card codes it cannot sell and would number its
  papers with a prefix it chose itself; a 1.4.1 Hub knows no questions. The
  hello and a pairing request are refused with `version` in both directions,
  shown as "update the app on both devices". Both keep selling; a client's
  work goes up at the first session after both are updated.
- **Questions (`ask` 50 / `answer` 51)** ride on the open session after the
  push and the pull: `codes` (the secrets of the codes a device was handed),
  `prefix`, `claim` / `release`, `hold`. A question is never needed to SELL:
  the sale button asks nobody.
- **Card codes: leased blocks (§8.3), `CodeLeases`.**
  - *Whose a code is* is the one column that always existed,
    `voucher_codes.reserved_device_id` (a device number as text; `x<N>` =
    frozen with removed device N). It is changed only on the Hub, in the
    Hub's own transaction, and travels down like any row. A client sells a
    code only when the row says it is its own AND it holds the code's secret
    under its own key (`lease:<uuid>` in `sync_state`, encrypted with the
    device's Keystore key — the Hub's ciphertext in the row means nothing to
    a client, §8.5). The database refuses a sale by anyone else
    (`trg_voucher_sold_owner`). So a code has exactly one owner at any time
    and "sold twice" needs two owners, which the Hub never makes.
  - *Size*: the shop setting `code_lease_size` (0–200, default 10; 0 = cards
    are sold on the Hub only), per product. *Refill*: at every greeting,
    push and pull of a device the Hub tops it up to the size when it holds
    fewer than half — oldest expiry first, never an expired code, never more
    than the Hub has. Two devices selling the last codes each sell only
    their own: the one that runs out says "no cards left on this device".
  - *The hand-over in two steps*: the row comes down with the pull; the
    secret is asked for (`codes`) and stored. A device removed, cut off or
    restarted between the two holds a row it cannot sell — nothing is lost
    and nothing is sold twice; the next session asks again (`missing()`).
  - *A sale goes up as a row change* (status, invoice link, `sold_invoice_no`)
    with its invoice in the same batch ("a paper goes up whole"). The Hub
    takes it only from the code's owner; from anyone else it is noted
    (`CODE_LATE_SALE` / `CODE_SOLD_TWICE`) and never overwrites a sale.
  - *Return*: unsold codes go back when the Owner takes them
    (`hold:<N>` on the Hub → `recall` with every answer → the device destroys
    its secrets and hands the rows back in ITS OWN transaction, then
    uploads), when a device is removed while it can be reached (the same,
    waited for up to 20 s), and when a device leaves the shop (it asks for
    the hold itself, value 2, and gives back before it leaves). A return
    whose upload is lost leaves the codes "with the device" on the Hub's
    books: nobody sells them. "Cards again" (the Owner's, or a device that
    stays after all) changes no row of any table, so a session that stays
    open looks for it at every pull (`HubSession._wasHeld`) — the
    simulator opens a connection per sync and could not have seen that it
    was missing; `sync_runtime_test.dart` holds one open over real
    sockets and did.
  - *A lost device (Q6)*: removing a device that could not be reached
    FREEZES what it held (`x<N>`) and puts one question on the review list.
    The Owner releases them to the Hub or keeps them frozen — a plain
    question, then the PIN (with users: the Owner, or a manager's PIN), and
    an audit line (`CODE_LEASE_RELEASE` / `CODE_LEASE_KEEP`). A removed
    device that comes back is refused, but its greeting carries the list of
    the codes it sold (`sold`): the Hub records them as sold on its invoice
    numbers. **A released code is sold on the Hub only** (`rel:<uuid>`,
    never leased again), so the one way a card can be sold twice — released
    too early, sold by the Hub AND by the lost phone — always ends at the
    Hub, which finds it and says so (`CODE_SOLD_TWICE`, on the review list
    — after 1.4.6 also when the Hub's customer had brought it back and it
    was taken as used; chaos seed 3025).
  - *Stopping the Hub* takes every unsold code back, frozen ones included;
    the question says how many and what that risks.
  - *Not built*: correcting a card sale on a client (void / return of an
    invoice with codes stays the Hub's: `HubOnlyReason.cardStock`); loading,
    voiding and expiring codes on a client; handing a chosen number of cards
    to one device by hand; sharing in proportion to sales. A removed device's
    unsent SALES are not uploaded — only the fact that its codes are sold.
- **Number prefixes are the Hub's to give** (review of 1.4b). The Hub's
  `devices.prefix` is the truth. `agreePrefix` at every greeting tells a
  device its prefix (a device from 1.4.1 that had chosen one keeps it only if
  no device of the shop uses or used it). A client changes its prefix only
  over the open session (`prefix` question); the Hub refuses one that any
  device — active or removed — uses or used (`document_prefixes` and
  `devices`). Offline the page says "connect to the main device". Two
  devices can therefore never hold the same prefix while apart.
- **An entry of the ledger is cancelled once (§6.3, §9.3), `CorrectionClaims`.**
  - A client reverses an entry the Hub has NOT seen freely, offline
    (`SyncOutbox.isPrivate`). One the Hub has it reverses only with the Hub's
    yes, asked over the open session just before (`claim`); the Hub gives
    the entry to one device at a time (`claim:debt:<uuid>` = device number)
    and its own owner is refused meanwhile (`HubOnlyReason.beingCorrected`).
    The second device is told at once who is at it, or that it is done.
  - **No clock.** A claim ends when its reversal arrives, when the device
    lets go, when the device's next greeting no longer lists it (the app was
    killed with the dialog open), or when the device is removed.
  - **The lost answer.** A device uploads an entry, the Hub takes it, the
    answer is lost: the maker still thinks the entry its own and may reverse
    it offline. So the Hub gives nobody else an entry whose maker may not
    know (`sure:<N>` = the device's upload position at its last PULL, which
    it only sends after every upload was answered; `pushed_seq > sure` =
    "may not know"). The refusal names the device. It ends at the maker's
    next pull, or when the maker is removed.
  - **The last net.** Ledger rows are never deleted and never edited, their
    uuid included, on any device (triggers), so two reversals of one entry
    could not be repaired by deleting one. If they ever met all the same
    (two voids of one credit invoice at the same moment): the Hub keeps the
    first and drops the second with a tombstone and `SYNC_DROPPED`; the
    device whose reversal lost keeps its own row STANDING IN for the Hub's
    (`twin:<uuid>` → local id; its log line is removed, the tombstone is a
    no-op, links to the Hub's row resolve to it). One reversal on every
    device, equal balances, nothing waiting — but that one row has another
    uuid, note and time on that device.
  - *Not built*: correction leases for void / return ("corrections
    anywhere"). A client still voids or returns only its own papers, the
    Hub's only while connected; another device's paper is corrected on the
    Hub.
- **An expense stays its maker's** (review of 1.4b). All that says which
  device recorded an expense is the row's stamp (`device_id`), and an edit
  moves the stamp to the editing device — so `ExpenseRepository.update`
  puts it back in the same transaction (a change of the stamp alone is no
  new version and no new log line; it travels with the edit's own line).
  Under the device filter the expense stays with the device that made it,
  on every device. Who edited it is in the audit log: `EXPENSE_EDIT` is
  stamped with the editing device and user and says `recorded_on`.
- **"Hide for today" survives a restart** (review of 1.4b): the day a
  countdown line was put away for (`deadline:daysLeft`) is kept in
  `sync_state.absence_hidden`. The next day, or after a new deadline, the
  line is back; a device that has stopped is never hidden.
- **The review list (§6.6), `ReviewList`.** Nothing new is stored about what
  happened: an item IS the audit line the merge wrote (`SYNC_CONFLICT` with
  the values that lost, `SYNC_DUPLICATE`, `SYNC_OVER_LIMIT`,
  `SYNC_PRODUCT_KEPT`, `SYNC_SOLD_DELETED`, `HUB_ABSENCE_EXTEND`,
  `CODE_LEASE_FROZEN`, `CODE_SOLD_TWICE`); the list only remembers which
  lines the Owner has not answered (`rev:<id>` on the Hub). *Keep* removes
  the key; *Restore* is an ordinary change on the Hub that travels like any
  other (the lost values written back; the barcode given to the row that
  went without; the kept product switched on again; the frozen codes
  released). Both write `REVIEW_DECISION`. A line deleted with its day
  leaves the list. Home shows the count on the Hub.
  - *A product deleted on one device and sold on another*: the sale stands.
    Deleted on the Hub, sold on a client → the line keeps its name and
    price, the product stays gone (`SYNC_SOLD_DELETED`). Deleted on a
    client, sold elsewhere → the Hub keeps the product, switched off
    (`SYNC_PRODUCT_KEPT`), and one tap puts it on sale again.
  - *Not built*: restoring a deleted product by re-creating it; customer
    merge (Q12) — two customers with one phone are still only two rows.
- **A tombstone lives as long as any line of the log speaks of its row**
  (a fault of 1.4b that the longer chaos run of 1.4c found, seed 2034).
  When a device uploads a change to a row the Hub deleted, the delete
  stands and the Hub says it again — a NEW line, the OLD tombstone. The
  Hub's tidying dropped tombstones by their age ("older than the oldest
  line left"), so that one went while the device had still not read the
  delete (its connections kept ending before the news, and a row travels
  at its newest line only). Its next upload of the row was then taken as
  a new row: a product back on every device, its packages only on the
  device that never lost it. Now a tombstone goes only when no line of
  the log names its row (`SyncRepository._dropTombstonesBeforeOldestLine`,
  the same rule a client's outbox always had).
- **Per-device card counts** on the Hub's card stock screens
  (`CodeLeases.perDevice`): handed over, sold, left, frozen — a sale is the
  device's by its invoice number, like every report by device.
- **Still Hub-only after 1.4c** (as before, and listed so nobody looks for
  them): loading / voiding / expiring card codes and correcting a card
  sale; customer accounts and renewals; units, currencies and rates, price
  levels, expense categories; users and roles; shop settings; correcting
  another device's paper; moving or promoting the Hub; restore and archive
  while paired (1.4d).
- **Simulator**: `test/sync/sim_cards.dart` (every card ever loaded, who
  handed it to a customer, on which invoice — and the two laws:
  `expectOneOwner`, `expectNeverTwice`), `test/sync/lease_chaos_test.dart`
  (leases, refill under load, sell-out of the last codes on several
  devices, removal mid-lease, a lost device that keeps selling, lost
  answers, Hub restarts, recall, size changes), `code_lease_test.dart`,
  `sync_14c_test.dart`; over real sockets, on one connection that stays
  open (refill after a sale, the questions, recall and "cards again",
  the hello and the pairing of a 1.4.1 app): `sync_runtime_test.dart`.

### What building 1.4d settled (differences from the text below)

App 1.4.3, schema still 14, protocol version 4: again no table or column.
The owner's list for 1.4d came first; where it differed from the plan in
§17 it was followed (below: *Owner's list*). New keys in a device's own
`sync_state`: removed devices `gone:<N>`, `retired:<N>`, `held:<N>`,
`dev:<N>:handin_epoch`; corrections `claim:inv:<uuid>`; customers
`merged:<uuid>`, `merge:<uuid>`, `renew:<account uuid>`; products
`pgone:<uuid>`; reconcile `recon:since`, `recon:pos:<N>`,
`recon:await:<N>`, `recon:wait:<N>:…`, `recon:stale`, `recon:stale:by`,
`recon:up:<N>:…` (main), `recon:down:…` (device); restore `guard:codes`;
archive on a counter `arch:head`, `arch:t:…`, `arch:own:…`, `arch:run:…`;
versions `skew:<N>` (main), `hub_app` (device); main device change
`moving`, `oldhub`, `oldcur`, `hubfrom`, `hubepoch`, `nokey`, `nokeyseen`, `handover`,
`repl:<N>`, `replpend:<N>`, `mergeb:<uuid>`.

- **Protocol version 4; 1.4.2 and 1.4.3 refuse each other** at the hello
  and at pairing, both ways, and both keep selling; nothing is removed,
  retired or lost, and the work goes up once both are updated. Since 1.4.3
  every refusal (`refused`, `pairRefuse`) carries the sender's app version,
  protocol and schema (`v`), so each side can say WHICH device needs the
  update: the main device keeps `skew:<N>` per refused device (cleared at
  its next good greeting) and the Devices page says "«Counter 3» needs the
  update: it has Souqi 1.4.2, this device has 1.4.3"; a counter keeps
  `hub_app` and says "Update Souqi on the main device" or "…on this
  device". The older side is decided by protocol, schema, app version,
  build — in that order.
- **A removed or lost device hands in all its unsent work once**
  (*Owner's list*; the long text let it be refused with its work given
  up). `HandInDesk`: when a removed device reaches the main device again,
  its outbox is taken like any upload (`receive(handIn: true)`, positional
  and idempotent: sales, returns, voids, payments and other ledger entries,
  expenses, shifts, audit lines, card sales), then the device is RETIRED
  (`retired:<N>`) and refused for good with its final position, so it
  strikes what was taken and says "handed in"; anything left (it could not
  be placed) is counted on its screen, never deleted. A retired device
  stops reconnecting; its database takes no new sale, payment or change
  (`RemovedDevice`, read-only mask). Every handed-in document is one
  `SYNC_HANDED_IN` item on the review list ("received from a removed
  device", worded by kind), with "OK for all of «device»" when there are
  two or more (`HandInReview.keepAll`, one transaction). A catalogue change
  from a removed device is not applied: it is a `SYNC_CONFLICT` with
  `handin: 1`, restorable. `DEVICE_HAND_IN` sums it up; `DEVICE_UNSENT_LOST`
  at a 1.4.3 removal says "will be handed in" (`handin: 1`).
  - *The main device's log is held for it*: at removal `held:<N>` keeps the
    device's pulled position, and the tidying cuts the log only down to the
    lowest hold (dropped below the usual floor: 90 days / 250,000 lines) —
    so a sale the main device DELETED after the device last pulled is not
    brought back by its hand-in: a row the main device lacks, with no
    tombstone, sent as a change and not as new, is not written while the
    main device's epoch is still the one of the removal
    (`dev:<N>:handin_epoch`); the review item says it was deleted here.
  - *Frozen cards*: the "release a lost device's cards" dialog starts on
    **Keep frozen**, states the risk of a double sale and the count BEFORE
    the PIN, and asks the PIN only to release (*Owner's list*). A released
    card the device sold meanwhile is `CODE_SOLD_TWICE` on the review list,
    ONCE however often the main device hears of it
    (`CodeLeases.soldTwiceNoted`). After retirement the dialog says the
    device can never sell again.
- **Corrections anywhere, with the main device's yes** (*Owner's list*;
  the long text had correction leases). A counter voids or returns
  another device's invoice — and corrects a card sale — when the main
  device gives it the invoice (`claim:inv:<uuid>`, the question `claim`
  with kind `inv`); its own invoice the main device has not seen it
  corrects freely offline. The question comes BEFORE the reason, the PIN
  and the return lines: "«A» is not finished with this invoice" / "voided
  already" / "connect to the main device". The main device gives an
  invoice to one device at a time and to nobody while its maker may not
  know the main device has it; the claim ends when the void or the return
  arrives, on release (cancel, refusal, leaving the screen), at the next
  greeting or at removal — never by a clock. The main device itself asks
  the same before any dialog. A void of a credit sale and a reversal of
  its own ledger entry exclude each other. Two voids can meet only through
  a hand-in: the invoice is voided once, the second reversal is dropped
  (`SYNC_DROPPED`), both `INVOICE_VOID` lines stay.
  - *Card sales*: a counter's own card sale put back goes back to its own
    block (sellable there at once, offline). Another device's card sale put
    back on a counter: the code's owner is never changed on a counter, so
    the code is sellable nowhere until the main device takes it into ITS
    stock (or it is voided) — the same as when the main device corrects a
    counter's card sale. A code changed back by a device that is not its
    owner is taken only when that device held the claim — also when the
    main device deleted that sale meanwhile (the claim's invoice is
    tombstoned); a device keeps naming a finished claim at its greetings
    until its card changes have gone up. A row that names an invoice line
    and its invoice stops waiting once the invoice is tombstoned (the line
    went by cascade and has no tombstone of its own).
- **Customer accounts and renewals on counters** (*Owner's list*).
  `customer_accounts` is client-writable (never deleted). Two devices that
  renew one account blind: both sales stand, the account moves one period
  per payment, and `SYNC_DOUBLE_RENEWAL` goes on the review list (OK only).
  `RenewalChain` (after every batch on the main device, and after any void
  or return of a renewal) orders the renewals of an account by
  (`created_at`, `uuid`) — a renewal whose stored previous date is a later
  renewal's date goes right after it (a clock behind) — makes every
  renewal's stored previous dates the state the one before it left, and
  puts the account at the chain's end; `renew:<account uuid>` remembers
  which renewals were blind, so a later void of an earlier one takes the
  extra period off. *Limit*: dates set by hand on the account between two
  renewals made on different devices can be read as blind (one extra
  period and a double-renewal line).
- **FIFO tie-break** (*Owner's list*): debits of one customer with the same
  `created_at` are paid in the order (maker device, `recorded_at`, `uuid`),
  the same on every device; the query is unchanged, ties are broken in
  Dart (no measurable cost at 200k entries).
- **Customer merge (Q12)** (*Owner's list*). A new customer arriving from
  a device (push or hand-in) with the phone of another, or the same
  normalized name and no phone on either, is `SYNC_CUSTOMER_TWIN` on the
  review list, asked once per pair (never a switched-off customer, never
  two of one batch). "They are one — merge" (PIN or `manageCustomers`,
  one transaction, `CustomerMergeRepository`): accounts, invoices, returns,
  sold cards and special prices move to the kept customer; the ledger is
  never re-pointed — the balance moves by an ADJUSTMENT pair in base money;
  the merged one is switched off at 0 and remembers `merged:<uuid>` → kept,
  so anything still arriving for it (a counter's unsent credit sale or
  payment, an entry written on it here) is carried over at once
  (`afterEntry`). "Undo merge" on either page puts both balances back
  exactly (reversals; foreign currency by its exact fraction), late
  arrivals included; a payment taken on the kept customer after the merge
  stays its own. `CUSTOMER_MERGE` / `CUSTOMER_MERGE_UNDO` (both name the
  two customers' uuids). When merge keys reach a new main device late (by
  a hand-over), it sweeps once what still points at a merged-away
  customer (`sweep`). A device promoted without a hand-over rebuilds
  `merged:` from those audit lines and sweeps; what it moves so is kept
  apart (`mergeb:`), and "Undo merge" waits until the old main device's
  record arrives ("can be undone after the hand-over"). *Not built*: a
  manual "merge with another customer…" without a review item.
- **A deleted product re-created links back** (*Owner's list*). A hard
  delete on the main device writes `pgone:<uuid>` (barcode, code, name);
  sales of it that arrive later wait, and when a live product carries the
  barcode again — made on any device — they are linked to it
  (`PRODUCT_RELINKED`) and the `SYNC_SOLD_DELETED` item closes itself; the
  item also offers "Bring «name» back". Two devices that re-create it:
  identical rows (barcode, name, kind, unit, currency) become one (`alias:`),
  else `SYNC_DUPLICATE` and "Merge duplicates". A counter postpones the
  main device's delete of a product while it holds an unsent sale or
  return line naming it (a 1.4.2 hole: the delete emptied the link).
- **Cards handed by hand** (*Owner's list*): Card codes → a device → "Hand
  over cards": product and count, the main device's own oldest unexpired
  codes (never a released one), `CODE_LEASE_HAND`; the top-up never takes
  them back. Refused for a frozen or removed device and while cards are
  awaited after a restore.
- **Full reconcile (§9.5)** (`Reconcile`, messages `recon` 60 /
  `reconAnswer` 61). The hello carries the device's epoch and position.
  Device epoch lower, or a position beyond the main device's log → EPOCH
  reconcile (nothing is deleted; the device's rows go up); position behind
  the log's floor → SAME reconcile (the main device is the truth, deletes
  are safe) — "join again" is gone. Device epoch higher → `stale`: the
  answering device is an old main device and says so. Both compare 256
  bucket digests, then lists, then rows; nothing is kept between
  connections (a cut restarts it); short transactions — both keep selling
  during it. Newer = `row_version`, `updated_at`, device number; per-column
  merge only for rows the main device changed since `recon:since`;
  written-once rows are inserted if absent (the main device's copy wins a
  stamp difference); ledger rows are never removed; card codes follow the
  owner rules and the two laws. Counters only go up. Order: parents first,
  except shift cash before its shift. "Check everything against the main
  device" on a counter runs one by hand. `SYNC_RECONCILE` audit. 50,000
  invoices: nothing differs 0.8 s, 1 % differs 9 s. The digest hashes the
  stamps (uuid, version, time, device) and WHICH LINKS OF THE ROW ARE SET
  (an audit line's soft link only while the row it names exists), not the
  rest of the content — so EQUAL STAMPS MUST MEAN EQUAL ROWS: the main
  device copies a device's stamps only when the row becomes that device's
  row whole. The one write without a stamp is a link emptied by a parent's
  delete. Two copies with equal stamps and different links have their
  links compared by content (ops `children`, `relink`); when a reconcile
  writes a row on a side that lacked it (noted in `recon:up:` /
  `recon:down:` so a cut does not lose it), the rows pointing at it —
  links and audit soft links — are compared the same way (`pointing`,
  `unlink`, `back`, `links`). An empty link takes the row the other side
  names; a link the database never sets again (a ledger entry's sale) is
  emptied everywhere instead. Every link the main device fills or empties
  in a reconcile is its own change — new version, stamp and line
  (`Reconcile.relink`) — so every device ends up holding it. The main device's changes to a
  row are counted as versions, not log lines (`ReconcileChanges.count`: a
  void's inner stamp line and a row only sent again are no change).
  *Limit*: when the main device took a device's row with its stamps, one
  line can stand for several versions; a competing change could then be
  taken as known (needs a version per log line, a schema change; not seen
  in chaos).
- **Restore on the main device while paired** (`HubSeat`): a warning with
  the backup's time and each device's last contact; the shop's seat (role,
  shop id, devices and their keys, counters, the log head, the
  remembered keys `rel:`/`hold:`/`gone:`/`retired:`/`lease:`) is taken
  from the live database and put back in the same transaction as the
  restore; the epoch goes up, so every device reconciles and its sales,
  sent or not, come back; counters = the higher of live and restored.
  Until every active device has reconciled, card sales on the main device
  wait (`guard:codes`, "cards are awaited from «A», «B»"); revoking a device
  ends its wait. A backup of another shop is refused while paired; a
  counter still never restores. `HUB_RESTORE`.
- **Year archive in a paired shop**: archived on the main device only; the
  runs and days travel; a counter folds its own invoices of the year chunk
  by chunk once the run is complete and it has sent everything
  (`ArchiveMirror`), never an invoice with unsent lines. The warning names
  devices not heard from since the year's end. An invoice claimed for
  correction is kept until the correction arrives. A sale arriving late for
  an archived year stays an invoice and is `SYNC_LATE_SALE` on the review
  list.
- **Moving, promoting, replacing** (`HubChange`). *Promote* (the main
  device is lost): on a counter, Owner, the copy's date shown, the word
  MAIN typed; the epoch goes up, new device numbers start at the next
  thousand, and the old main device's unleased cards are LOCKED (`nokey`)
  until the Owner imports the old key from a backup of it with its password
  (`CodeKeyImport`, `CODE_KEY_IMPORT`) or writes them off (`CODE_WRITE_OFF`)
  — the screen warns that a still-selling old main device makes a double
  sale possible. Any code such a main device owns and cannot read (one a
  counter gives back under the old key) joins the locked cards
  (`lockUnreadable`, at every greeting and before a hand-over by hand);
  the sale skips unreadable codes. The other counters "Connect to the new main device" by
  scanning its Add-device code: over that code's one-time link the Owner
  confirms the counter by name on the new main device, which takes it with
  its own number, row and key — whether or not the two knew each other —
  and its data and unsent work stay and reconcile (refused: another shop,
  a number in use with another key, a removed device). The old main device,
  when back, is told every 60 s at its last address — explicitly "device
  N replaced you" (`replaces`), never by comparing epochs, so a restore on
  either side cannot leave two main devices; an older claim is refused by
  the epoch the device became main at (`hubfrom`). It stops serving and
  selling cards at once, HANDS IN everything it had not sent — once, like
  a removed device — and is retired (app 1.4.4, below; until 1.4.3 it was
  made a counter with one tap); it hands over its key (imported
  whenever it differs, so cards it loaded while away stay readable), pool
  and main-only keys. *Move* (both present): from the main device
  to a connected counter, Owner; the target pulls everything, takes the key
  and the main-only keys (`rev:`, `rel:`, `hold:`, `alias:`, `merged:`,
  `merge:`, `renew:`, `pgone:`, `gone:`, `retired:`, `dev:`, `repl:`; not
  `recon:`, `held:`, `wait:`, `claim:`, `sure:`, `guard:`, `skew:`,
  `replpend:`) and becomes main. The hand-over also carries WHAT WAS
  DELETED (`gone`: the tombstones of tables without a natural key, the
  newest 15,000; after 1.4.6): a reconcile "deletes nothing", so a delete
  that a counter had not heard of would otherwise come back through it
  (chaos seed 3060). A main device that does not send the field moves as
  before. Connected counters follow without a scan,
  absent ones scan the new code; a cut at any message leaves exactly one
  main device and nothing lost; it can be cancelled until the take-over.
  `HUB_MOVE` / `HUB_PROMOTE`. *Replace*: "Replace with a new phone" pairs a
  new phone under the old one's name and prefix, its number series going on
  at the old one's last + 1,000; the old device is revoked (and may hand in)
  only when the new phone's pairing is done (`DEVICE_REPLACE`). After a
  promote (as after a restore) a reconcile deletes nothing: a delete the
  promoted device had not yet received comes back when a device that still
  holds the row reconciles (the safe direction: nothing that may be money
  vanishes). An invoice the Owner deleted on the old main device while it
  was away is KEPT when another device holds it, and goes on the review
  list (`SYNC_DELETE_KEPT`, app 1.4.4) naming the returns only that device
  held — they went with the delete: "check the money"; "Delete it" (with
  the delete-invoices permission) deletes it everywhere. *Limits*: the old main
  device is looked for only at its last address; a shop without a PIN
  confirms with the typed word only. A promoted counter goes above the
  epoch of the main device it was last told of (`hubepoch`) — by the code
  it followed or by the main device's greeting, kept from the greeting on
  (after 1.4.6): a connection cut before the two reconciled, then a promote,
  took an epoch already in use and was not believed (chaos seed 3089) — not
  only its own, and every follow makes the followed device the only main in the
  counter's `devices` list. THE SHOP HAS ONE OWNER: when two main devices
  each switched users on while apart, the main device's owner wins — the
  other owner's uuid becomes an alias and its sales and stamps follow;
  the owner's PIN is the shop PIN, the same on every device. A role the
  main device deleted while a former main device still gives it to a user
  comes back everywhere at the epoch reconcile.
- **Diagnostics**: "Check the connection" (Settings → Devices & sync, both
  sides), read-only: a verdict (connected, refused, no local-network
  permission, no Wi-Fi, still searching, announced but unreachable — guest
  network or AP isolation, use the main device's hotspot —, an old address,
  not found — battery saver) and the facts (addresses, how the main device
  was found, last sync, round trip by `echo` 16 / `echoBack` 17 on the open
  session, the clock difference: "nothing to fix"). The main device shows
  its addresses, port, notification, battery exemption and each device's
  last address. "Copy the report" holds no key, customer, sale or price.
- **Seat grants** were enforced in 1.4b (Q13, `SellingGuard`); nothing new.
- **Not built in 1.4d** (findings in the 1.4.3 report): the APK hand-over
  (Q17 — needs `REQUEST_INSTALL_PACKAGES` and the owner's decision) and the
  Windows main device (the engine already runs on Windows in the tests;
  the service, firewall, discovery, printing and licence need their own
  release).
- **Still main-only after 1.4d** (*Owner's list*; §10's "users on any
  device" was not built): loading, voiding and expiring card codes; units;
  currencies and rates; users and roles; shop settings; also price levels
  and expense categories.
- **Simulator**: `test/sync/ops_14d.dart` and `sync_14d_test.dart` (a
  removed device returning with a backlog of every kind, a lost device with
  sold leased codes, twins, double renewals, cross-device corrections, hand
  over, relink, version skew); the chaos runs draw these steps
  (`SOUQI_14D=all`, or a list; `-x` leaves one out) and check the money law
  at rest (`Chaos14d.expectAtRest`: every document once, balances = the
  ledger, a merged customer owes 0, renewal chains, no double reversal, no
  claim left, the card laws). `sync_handin_test`, `sync_corrections_test`,
  `sync_renewals_test`, `sync_customers_test`, `sync_fifo_test`,
  `sync_products_test`, `code_handover_test`, `sync_reconcile_test`,
  `sync_archive_test`, `sync_restore_test`, `sync_hubchange_test`,
  `diagnostics_runtime_test`.

### What building 1.4.4 settled

Owner's two items: an old main device that a PROMOTE replaced (not a
move — a move is unchanged) hands in what it never sent, once, and is
retired; and a sale it deleted that the shop keeps is on the review list.
Protocol 5 (`SyncProtocol.version`); no schema step (`sync_state` keys
only).

- **The promote opens a hand-in for the old main device.** In the
  promote's one transaction the new main device revokes the old one's
  `devices` row and writes what a removal writes (`gone:` = how far it
  had pulled from the old one, `held:`, `handin_from`, `handin_epoch`)
  plus `wasmain:<N>` = {by, cur, epoch, knew, address}; `HUB_PROMOTE`
  says `handin: 1`. The old device never takes a seat again; to reuse the
  phone it joins as a new device.
- **The old main device freezes on any word that it was replaced** —
  told by the new main device (`replaces`), or greeted by a counter of a
  newer epoch — and retires itself only when it is SURE which device
  replaced it (`replsure`): told by that device, or the counter's
  greeting names the main device it follows (`main`, `main_at`, protocol
  5) and that device is on its list. Otherwise it waits, frozen ("Waiting
  for the new main device"). `HubChange.retireReplaced` (the running sync
  does it by itself; "Hand in now" on the notice) makes it a client of the
  new main device in one transaction: read-only, paused, log cut to what
  the new main device already has (every line at or below what that device
  pulled from it, and that device's own lines), then frozen
  (`RemovedDevice.freezeIn`). `demoteReplaced` and its tap are gone.
- **The hand-in** is a removed device's (`hand_in.dart`) with these
  rules for a former main device (`HandIn.formerMain`): `devices`,
  `archive_runs`, `archived_days` are ignored (the shop's list is the new
  main device's); a main-only row it made is inserted, a change to one is
  a conflict on the review list (restorable); a delete of a main-only row
  is not carried out; a role it gave a user travels again, ahead of that
  user (the new main device may have deleted it: seed 5063); a card code
  it loaded is taken, and the key and pool
  come with the hand-over it gives in the same session (`givekey`); then
  `HUB_MOVE` with `replaced: 1` on the old device and it is refused for
  good. The new main device's hello answer carries `strike` (its `gone:`
  position, used only when the old device's epoch is the one it knew) and
  `skip` (its own device numbers): nothing the new main device has is
  sent twice. If the old device's epoch moved (a restore) the position
  resets to what the old device says it pushed.
- **Telling**: the new main device greets every former main device whose
  hand-in is open every 60 s (`formerHubs`); a MOVE carries `wasmain:`,
  `delkept:` and writes `held:` for open hand-ins, so the device the main
  device was moved to keeps telling and takes the hand-in.
- **A sale it deleted** that the new main device holds is kept: one
  `SYNC_DELETE_KEPT` per invoice with its number, money, customer and the
  returns that went with the delete (from the `INVOICE_RETURN` lines of
  that invoice whose return is not there: number, refund, method). EVERY
  invoice tombstone of the old device goes up again at its retirement —
  also a delete the new main device had pulled before the promote: a
  counter that never heard of it brings the invoice back with its epoch
  reconcile, and a counter keeps no tombstone (chaos seed 1001). One the
  new main device does not hold leaves `delkept:<uuid>`; when a counter
  brings it, the same review item is written then. "Delete it"
  (delete-invoices permission, confirm) deletes it and the delete travels.
  An expense it deleted is deleted (a counter may delete one too).
- **The money law** (`ShopBooks.expectOnMainDevice`) excuses a return
  that went with a delete only when its invoice is gone, or when that
  invoice's `SYNC_DELETE_KEPT` line names it (until 1.4.4 it was excused
  without a word: seed 1058).
- **Limits**: the old main device hands in only to a device it knows (a
  device promoted from a device it never heard of cannot tell it — it
  stays frozen; scan to reuse the phone); its log is the usual 90 days /
  250,000 lines; devices it added or removed while away are not taken
  (add or remove them again on the new main device; the work of a device
  it added stays on that device); its archive runs are not taken; a
  counter's greeting without `main` (a 1.4.3 counter) only freezes it.

### What building 1.4.5 settled

Real-phone testing of 1.4.4 (two phones). No schema step — the database
stays at version 14. **Protocol 6** (`SyncProtocol.version`): no message
gained or lost a field, but the MEANING of `roles.permissions` changed
(permissions v2), and a 1.4.4 device reading a 1.4.5 role would drop the
names it does not know — a cashier given "add customers" would be refused
on a 1.4.4 counter. So 1.4.4 and 1.4.5 refuse each other like every other
version step ("update the app", §13); each keeps selling on its own.

- **§10, permissions v2.** `roles.permissions` is still one JSON list;
  1.4.5 writes `["@v2", <names…>, "scope.<list>=<all|device|own>", …]`
  (`RoleGrants`). A list without `@v2` is read as what it meant
  (`fromV1`: each of the nine new permissions is given to a role that had
  the older permission it was part of; every list whole, shifts whole
  only with `manageShifts`). The main device (or a phone on its own)
  rewrites its roles once at the first start (`upgradeRoles`): ordinary
  row changes, they travel like any other; a counter never rewrites a
  role (`roles` is in its read-only mask) — it reads what it holds
  through the mapping until the main device's rows arrive. Only a preset
  nobody changed AND no user has becomes the 1.4.5 default; every role
  somebody has is exactly what it meant — nothing lost, nothing new
  shown ("Reset to defaults" gives an existing shop today's Cashier).
- **§10, who is selling.** `UserSession.multiUser` is "two or more users
  who can sign in" AND (the license has users OR this device is a client)
  — a counter follows its shop, whatever its own license says. In a shop
  without users a counter is an OPEN TILL (`openCounter`): a gate that
  names a permission outside `ownerAreaPermissions` asks nothing; the
  Owner's part, gates that name no permission, and the three hard PIN
  questions (card code, ledger reversal, over the limit) ask the shop's
  PIN, which travels as it did (`pin_hash` is a shop setting). The app
  opens without a PIN unless THIS device says otherwise
  (`ask_pin_on_open`, a device key: never synced, never in a backup of
  another phone).
- **§10, the catalogue on counters.** `counters_catalog` (a shop
  setting, default on) is what "Other devices can add products and change
  prices" writes. It only gates the SCREENS of a counter in a shop
  without users (`UserSession.allows` for `catalogPermissions`); the
  main device takes a counter's product rows as before — the switch is a
  rule for people, not a second line of defence, and a counter that is
  switched off mid-sale still sells its new item (as a line, not a
  product).
- **Applied while running.** When `settings`, `users` or `roles` rows are
  applied on a client, `SyncRefresher` calls `applyShopChangesLive`:
  feature switches and formats are read again, every provider that holds
  a setting is invalidated, the session is reloaded, and — only when a
  switch or a format changed — every element is marked for rebuild. No
  state is started over (the main device still restarts its own state
  when its own owner flips a switch).
- **§10, what a role sees is applied where the list is read.** A scope
  ("the whole shop / this device only / their own only", per list:
  invoices, returns, debt payments, shifts, expenses) is a WHERE in the
  list's own query and a check of a single document when it is opened —
  on the device, against its copy of the role, like every permission. It
  is not a rule of the sync: a counter holds the rows it held before, the
  main device takes what a counter sends as before, and the wire does not
  know scopes exist. "This device" is the row's device stamp (the number
  block of a document, `device_id` elsewhere); "their own" is
  `created_by_user_id` (a shift: `user_id`). A customer's balance, the
  statement and the limit check are never narrowed — only the list.
- **§7.3, shifts of every device are read on the main device.** Nothing
  new travels: `shifts`, `shift_cash`, `shift_counts` and
  `cash_movements` always did. What 1.4.4 lacked was the reading: the
  home card asked for "the signed-in user's open shift on THIS device"
  and nothing else. The main device now also lists the open shifts of
  the other devices, the list of shifts holds every device's, and a Z
  report adds closed shifts up per device and for the shop. A counter
  reads only its own device's shifts (as since 1.4.1): complete figures
  are on the main device. `cash_movements` arriving alone (cash in / out
  on a counter) now refreshes the shift screens too.
- **§2.1, finding the main device again.** The order is unchanged, the
  waiting is not: the last known address is asked first and given a lead
  of 250 ms, then mDNS, the gateway and the walk run beside it (it used
  to cost a full second before mDNS even started). A start, a return to
  the app and a Wi-Fi change (`wifiChanged` from the network callback
  that already existed — no new permission) wake the client: retries
  after 0.5 / 1 / 2 s for 30 s, then the slow doubling; a wake also ends
  the ten-minute pause after a refusal. "Offline" is said only after the
  client looked and did not reach.
- **§3.2, the door of the main device.** A caller that connects and leaves
  without a byte (a search probe) is not a failed handshake — three of
  them used to lock the address out for 30 s, and the counter read the
  lock-out as "does not know me". A second session of the same device
  closes the first at once. `notify` is never sent before `helloOk`
  (`HubSession._greetingSent`): the poll timer could slip "there is
  news" in front of the greeting, the client refused the out-of-order
  message and came back seconds later. None of this changes a message.
- **§2.5, leaving, and what stays behind.** "Leave the shop" is offered
  on the removed-device card itself; it needs the PIN only to give up
  work that was never sent. A phone that left keeps the shop's users and
  PIN (they came with the copy) and says so (`left_shop_notice`, a
  device key that is not carried into the next shop). "Reset users and
  PIN" is local to a phone ON ITS OWN — refused on a counter and on a
  main device, where users and PIN are the shop's: the shop's PIN, a
  full backup, then one transaction (users but the primary Owner marked
  removed, never deleted; PIN, recovery code and lock-outs cleared;
  `USERS_PIN_RESET` in the audit log).
- **Lock-outs (§10) count elapsed time.** Still per device and never
  synced; a lock is now "N ms left as of boot-clock reading R"
  (`LockTimer`, device keys `pin_lock_timer`, `pin_recovery_lock_timer`,
  `pin_user_lock_timers`), so neither the wall clock nor shop time can
  shorten or lengthen it.

### What building 1.4.6 settled

Twelve fixes after real-phone testing of 1.4.5. No schema step — the
database stays at version 14; new memory is again only `sync_state` keys.
**Protocol 7** (`SyncProtocol.version`): 1.4.5 and 1.4.6 refuse each
other ("update the app", §13). What changed on the wire: the question
`pay`, the name of the device (`by`) in a `done` answer to a claim,
and `correctOthers` / `@v2.1` in `roles.permissions`.

- **§9.1, two payments at one moment (`PaymentIntents`).** Before a
  connected counter saves a payment it asks the Hub `pay` (customer,
  amount). The Hub answers what the customer owes NOW, less what OTHER
  devices announced a moment ago and have not sent yet
  (`pay:<customer uuid>:<device>` = amount@time, two minutes; gone when
  the payment arrives, in the same transaction). More than that: "The
  customer owes only X", and a person decides; the second question
  carries `sure`. The Hub's own payment form leaves the announced
  payments out as well. An intent is a HINT, never a lock: no payment is
  refused or delayed by it, no balance is worked out from it, and no
  answer within five seconds = the counter goes by its own books.
  (`DebtRepository.recordPayment(refuseOverpayment:)` looks again inside
  the write, so a balance that changed meanwhile is caught on one device
  too.)
- **§9.1, an overpayment that was made offline** stands — the money is in
  the drawer. `SyncReceiver.checkOverpaid` (after a batch) puts
  `SYNC_OVERPAID` on the review list with the part that was too much:
  "Refund it" (`DebtRepository.refundPayment`, an ordinary ledger entry)
  or "Keep as credit". What a cashier knew was too much — the receipt says
  so itself: more than its own `balance_before` — is no question.
- **Paid / remaining of an invoice is derived, never stored**: it is the
  FIFO allocation of the ledger (`domain/models/debt.dart`), read again
  when ledger rows arrive. `DebtRepository.invoiceDebt` gives the invoice
  page the same answer on every device.
- **§9.3, the second reversal is told by whom.** Reversing takes the claim
  on every device — the Hub's own reversal too — and the claim ends with
  the reversal (`CorrectionClaims.used`), not with the dialog. The
  second device hears `done` + `by` ("already reversed on «device»")
  or `busy`, and never a success. When the answer does not come in time
  the claim is given back (`release`): the Hub may have said yes to a
  device that will not go through with it.
- **§9.2, "require manager approval" means every sale over the limit** in
  a shop with several devices, connected or not, on the Hub too
  (`credit_offline_rule` = `STRICT`). A device out of touch for over an
  hour asks for every credit sale to a customer with a limit besides, as
  before. It is asked on the device, from its own books — the sale does
  not wait for the network.
- **§10, a stopped user is signed out where they stand.** `users` rows
  that arrive reload the session; a user who cannot sign in any more, or
  whose PIN hash is not the one they signed in with
  (`SessionMemory.pinMark`), is signed out and everything a PIN opened
  closes. Offline: as soon as the rows arrive after reconnecting. A shop
  whose last cashier was STOPPED stays a shop with users on its counters
  (`UserSession.stopped`); when the last one was REMOVED the counter goes
  behind the shop's PIN once.
- **§10, who is selling is remembered** (`session_user` in `sync_state`,
  this device only, empty after a restore) until "Switch user", a closed
  shift, or the point above. Remembered is not "has entered a PIN": the
  Owner's part and card codes ask for the user's own PIN again when it was
  entered longer ago than "lock again after" (`UserSession.needsOwnPin`).
  `ask_who_every_time` (device key, off) brings the 1.4.5 behaviour back.
- **§10, `correctOthers`**: returning or voiding a sale somebody else
  recorded, for a role that sees only its own invoices. Such a sale is
  found by its exact invoice number, never listed. The mark `@v2.1` in the
  list says the role was written by a version that knows the permission; a
  `@v2` list without it keeps what it could do (returns or voids with a
  wider invoice scope = `correctOthers`).
- **§2.1, a reopened counter connects by itself.** The search never waited
  for the Hub; it waited for ANDROID: a call for the network, the binding
  or the mDNS search that did not come back held everything up until
  something woke the process. Every platform call now has a time limit
  (1–2 s; the Keystore 10 s) and the last known address is tried at once
  without any of them. Retries 0.5 / 1 / 2 s for 30 s, then doubling to at
  most TEN seconds. On the Hub the foreground service starts BEFORE the
  mDNS announcement: an announcement that hung left a Hub listening with
  nothing to keep it awake.
- **§12, the nightly check takes no lock.** sqflite on Android runs all
  connections of the process on ONE thread, so even a check of a copy
  through it would hold up a sale. `copyWhileStill` copies the FILE and
  proves by its change counter and journal that nothing was written
  meanwhile; `DatabaseCheck.kt` runs `quick_check` on the copy, on a
  thread of its own. No still moment in five tries, or no room: not checked
  that night (the app's start checks once in 24 h). The automatic backup
  reads from such a copy too (`BackupService.lockFree`); since after 1.4.6
  its statements run on a thread of their own (`DatabaseScript.kt`) and
  not through sqflite's one, so a sale never waits for it. Without a still
  moment (looked for during two minutes) there is no backup that time, and
  the job runs again.

### What building 2.0.0 (stock) settled

Schema 15 and **protocol 8** (`SyncProtocol.version`): 1.4.x and 2.0.0
refuse each other with "update the app", and both keep selling. The whole
story is in `docs/inventory-design.md`, "What building 2.0a settled"; for the
engine it comes to this:

- **Sixteen new tables**, numbers 31–45 and 50. A counter may not write
  `stock_locations` (31), `stock_rules` (32) and `product_groups` (50).
  `stock_movements` (34) is written once: the main device's copy stands.
- **Calculated ids** (`StockIds`): a movement's uuid is worked out from the
  uuid of the line it belongs to, so a movement written by a counter and by
  the main device is one row. An insert keeps the uuid it is given.
- **After every batch the main device's `StockKeeper`** completes papers
  that arrived without movements, settles counts, and puts on the review list
  what was oversold where that is forbidden and what must be counted again.
  It writes with the triggers on: its rows are its own changes and travel.
- **A counter's unsent work from 1.4.7 goes up after the update**: new
  columns come last, so the column bits in old change-log lines keep their
  meaning (`test/sync/sync_upgrade_147_test.dart`, with a database written by
  1.4.7 itself).
- **The goods law** (`test/sync/stock_sim.dart`) is checked in every chaos
  run whenever all devices are connected and quiet.
- **A void is final** (seed 21095). The main device now changes
  an invoice after it was made (it names the place the goods left), so an old
  main device can come back with a LATER copy of a sale that was voided in the
  meantime. A merge never empties `voided_at` and what belongs to it.
- **Voided and then deleted on an old main device, kept by the shop** (seed
  21168): the sale stands here, so the movement that brought its goods back is
  not taken (`StockKeeper.givesBackASaleThatStands`). A void made here later
  writes the same movement again.
- **Two main devices at the same epoch** (seed 21021; older than stock): a
  counter promoted without having heard that the old main device's epoch had
  gone up takes the same number. A counter that follows it over its code saw
  "my epoch" and did not reconcile: what only it and the old main device had
  never arrived. It now goes below the new main device's epoch when it follows
  ANOTHER device (`HubChange._pin`), as a retired main device always did.
- **A new main device that was cut off in the middle of a pull** (seed 22061;
  older than stock). A row travels at its newest line, so "it had read the old
  log up to line N" does not mean it has every row made before N. A changed
  row it lacks is now TAKEN from a replaced old main device's hand-in (what it
  deleted itself has a tombstone), and rows that had arrived and were waiting
  for their paper wait on for the hand-in instead of being dropped at the
  promote. Before this, such a sale could be lost.
- **A code another product holds** (seed 22073; older than stock). When the
  main device does not take a unique value from a device, the row it keeps is
  no longer the device's row and gets newer stamps of its own. With the
  device's stamps a reconcile would call two different rows equal.
- **A closed shift is final** (seed 23019; older than stock). Opened while the
  counter's clock ran ahead and closed after the clock was put right, the
  close carried an EARLIER stamp than the open row on the main device and
  lost; the counter could then never take its closed shift back as an open
  one. An open shift never wins over the same shift closed, whatever the
  stamps say; the same holds for its counted cash lines.

### What building 2.0.1 (purchases) settled

**Protocol 9**, schema 15 unchanged. 2.0.0 and 2.0.1 refuse each other with
"update the app", and both keep selling. There is no new message and no new
table; what the rows MEAN changed. A 2.0.0 counter would go on saving its old
cost with every sale, would drop the new permissions with the next change of a
role, and a 2.0.0 main device does not know the claim of a purchase.

- **Purchases, purchase returns, suppliers, their entries and product groups
  are written on every device** and travel like invoices: a purchase goes up
  whole, with its lines, movements and entries.
- **A third kind of claim, `pur`** (`CorrectionClaims.purchase`), for
  voiding, correcting and returning a purchase the main device has. It works
  like an invoice's. **A voided purchase is final**, as a voided sale is.
- **Calculated ids** also for the reversal of a supplier's entry, the built-in
  cash supplier and a product group (from its name): made on two devices they
  are one row.
- **The average cost is never sent.** After every batch, and in the same
  transaction, each device works out again the products the batch touched
  (`StockKeeper.costs`).
- **Two questions for the review list** (`SupplierRules`): the same delivery
  twice, the same supplier twice. Nothing is put together by itself.
- **A void goes up in one piece** (seed 26208). The movements that take the
  goods back hang on the purchase's lines, which a void does not change; the
  outbox now follows those lines (`SyncOutbox._throughLines`). Before, a phone
  lost between two batches left a voided purchase whose goods were still in
  the stock.
- **A cost put back from the review list** starts the average again, like a
  cost typed in the product (found while looking at seed 26010).
- **A hand-in** shows purchases, returns and payments as lines of their own.
- **The supplier-balance rule** (`test/sync/purchase_sim.dart`), in every
  chaos run that keeps stock: what is owed to every supplier is the same on
  every device, and is the sum of the entries ever written on any of them.

### What building 2.0.2 (several locations) settled

**Protocol 10**, schema 15 unchanged. 2.0.1 and 2.0.2 refuse each other with
"update the app", and both keep selling. A 2.0.1 counter would ignore its
place (`devices.location_id`) and sell from the shop, would drop the new
permissions and the stock scope with the next change of a role, and a 2.0.1
main device would not put a second paper about a transfer right.

- **Transfers, the papers about them and stocktake lines are written on every
  device**, offline too, and travel like a purchase: a transfer goes up whole
  with its lines and movements, and so does a paper about it
  (`SyncOutbox._throughLines` follows `transfer_item_id` and
  `receipt_item_id`). A transfer is never changed; neither is a paper.
- **One new question, `xfer`**: before a device receives or cancels a
  transfer it asks the main device (5 s at most) and takes everything it has
  (`ClientRuntime.askTransfer`, pull after the answer). No answer: it goes by
  its own copy. A 2.0.1 main device would answer "unknown".
- **The first word stands** (`TransferRules`, in `StockKeeper.afterBatch`,
  in the batch's transaction): of the papers that say the first word about a
  transfer, the one the main device had first stands; another one is taken
  back with `REVERSAL` movements under calculated ids, and is a line on the
  review list. A paper about what was still on the way stands only while it
  fits. Decided in the main device's own order, so a new main device decides
  the same; what was taken back once stays taken back.
- **An applied or cancelled stocktake is final** like a void
  (`applied_at` is never emptied by a merge). Its lines that arrive later are
  one question on the review list per stocktake (`StocktakeRepository.afterBatch`)
  — counted from the batch, never from the counting phone's clock.
- **Places, the switch and where each device sells from** are the main
  device's rows and travel like any setting. A counter that has not heard of
  the switch yet sells from the shop.
- **A hand-in** shows transfers, papers about them and stocktake lines as
  lines of their own.
- **The transfer law** (`test/sync/place_sim.dart`), in the even chaos seeds
  that keep stock (the odd ones run exactly as before): per transfer line,
  sent = received + on the way + lost + returned, at most one first word
  standing, the same status on every device; and an applied stocktake counts
  each product once.

### What building 2.0.3 settled

**Protocol 10 and schema 15, both unchanged.** 2.0.2 and 2.0.3 work together.

- **A delete is said again after every strike** (chaos 27368). A replaced old
  main device turns its log into an outbox, without what the new main device
  had pulled, and says every invoice it deleted again when the line of the
  delete went (`HubChange.retireReplaced`). It knows only how far the new
  main device SAID it had come. That can be behind: the line then stayed, was
  not said again, and fell to the greeting's `strike`. The shop kept a deleted
  sale without a question on the review list.
  `RemovedDevice.sayInvoiceDeletesAgain` now runs after both. An acknowledged
  delete has no tombstone left, so it is not said for ever.
- **A purchase waits for its rest** (chaos 27055, owner's decision). The main
  device does not void or correct a purchase of which only a part is here
  (`PurchaseRest.waitingFor`, asked in the transaction of the void and before
  any dialog). It is read off the rows; nothing is written for it:
  - its lines are numbered without a gap and add up to its subtotal;
  - the entries for what it cost are there, and a payment of what was paid
    (on it, or on the purchase it corrected);
  - every line of a counted product moved its goods. This one counts only
    while a device that could bring them has not been heard to the end: its
    maker (not reconciled since the epoch went up, removed and not handed in,
    or not heard from since it sent something), or an old main device that has
    not handed in. A product may be counted only since, and then no goods ever
    come.
  - A counter is told with the main device's yes: `waiting`, the device's
    name, in the answer to `claim`. A 2.0.2 counter does not read it and
    would still void such a purchase; update the counters too.
  - **Known limits.** If the device with the rest never comes back, the
    purchase stays as it is. And while such a device is away, a purchase of a
    product that was switched to "counted" only afterwards waits as well.
- **A void comes with the device that made it** (chaos 27101; the test was
  wrong). A counter voids another counter's sale with the main device's yes
  and does not connect again; the seller is lost, turns up and hands in. The
  main device rightly does not know the void yet. It holds the claim for the
  voiding counter meanwhile, so nobody voids the sale twice, and the void
  arrives with that counter's next connection. The card chaos now asks for
  exactly that.

### What building 2.0.4 settled

**Protocol 11 and schema 16.** 2.0.3 and 2.0.4 refuse each other with "update
the app"; no message changed.

- **The activity log is `audit_log`** (table 29), with three more columns:
  the customer, the amount in the base currency, and the text a line is
  searched by. It is a document like a sale: written once by the device that
  did it, in the transaction of what it is about, and never changed. Two
  triggers refuse an edit or a delete on every device, whoever is signed in.
  What passes: the row's own stamps, a link that is cleared because its
  product or customer is gone, and writes with the triggers paused (the sync,
  a restore).
- **Schema 16 is worked out by every device by itself.** The lines that are
  there get the new columns while the table has no sync triggers: no new
  version, nothing in `change_log`. Search text and amount come from the
  line's own details, so all devices get the same.
- **A line says how it was, not how it is**: names, old and new value are in
  its details. The ids only open the document.
- **Voids of this kind are said by the log**: "Void anyway" writes
  `PURCHASE_VOID_ANYWAY`, and `PurchaseRepository.finishForcedVoids` reads it
  when more of that purchase arrives. The log is never deleted from and goes
  along to a new main device, so no key was needed. What arrives is taken
  back under calculated ids, once.
- **A merged customer stays switched off** (chaos 28018). A counter whose
  clock ran ahead had made the customer; the main device merged it into
  another one. After a promote the counter sent its whole row in the
  reconcile, with the later stamp, and "active" won. The merge now wins over
  such a row; only taking the merge back switches the customer on.
- **A card waits for no line of a deleted invoice** (lease chaos 29135; the
  same on 2.0.3). With batch costs a line is written once more after its
  cards, so the cards travel first. A counter cut off in between held the
  card and not the line; the main device then deleted the invoice, and the
  card's row waited on that counter for ever (its data was right, but the sync
  never said "nothing waits"). `SyncApplier` now has the main device's own
  rule: a card that names a line and no invoice waits for nothing. Rows that
  hang like this already are let go by the update.
- **Who may read it** is in `roles.permissions` (`viewActivityLog`,
  `scope.activity=all | own | device:<n> | user:<uuid>`). No role gets it by
  the update.
- **For the cloud** (`docs/cloud-design.md`) nothing has to change: the log is
  one more table the owner reads.

### What building 2.0.5 settled

**Protocol 12; schema 16 unchanged.** 2.0.4 and 2.0.5 refuse each other with
"update the app"; no message changed and there is no new table. What the rows
mean did change, in four places: supplier merges, stocktakes opened on a
counter, the second count, and `openDrawer` in `roles.permissions` (`@v2.5`).

- **Two suppliers that are one** follow the rules of two customers, on the
  main device only. Purchases, goods sent back and products change their
  `supplier_id`. A row of `supplier_transactions` never does: the balance of
  every currency goes over by entries of type ADJUSTMENT. On the kept account
  there is one for each bill that is still open, with the bill's number and
  the day it is due, so "to pay" says the same bills as before.
  - What the main device moved is remembered under `smerged:` and `smerge:` in
    `sync_state`. They go along to a new main device; one that has only the
    log reads the merges out of it (`smergeb:`).
  - What a counter still writes on the merged supplier is moved on when its
    batch arrives (`absorbLate`), and so is what this device writes itself by
    voiding an old purchase (`afterEntry`).
  - Undo puts back exactly what the merge moved. What happened on the kept
    account since stays there. A merge whose kept supplier was itself merged
    is undone in the opposite order.
- **A stocktake opened on a counter** is a row like any other; the main device
  reviews, applies and cancels it as before. Two counters may open one each
  for the same place: both are listed, and each is applied or cancelled.
- **"Count again" on the main device** replaces the lines of every device. The
  first line takes the new number, every other one is replaced by a line of 0
  that the lists leave out. Nothing is edited, so a counter that is away
  cannot bring the old number back.
- **"Correct anyway"** writes the void of "Void anyway" and the new purchase in
  one transaction, with a line of its own, `PURCHASE_CORRECT_ANYWAY`.
  `finishForcedVoids` reads both lines when more of the old purchase arrives.
- **A place per line of a sale** needed nothing: `invoice_items.location_id`
  has travelled since schema 15.
- **The average cost counts the goods as the movements do** (chaos 29482; the
  same since 2.0.1). A purchase voided on one device whose goods were sent
  back on another that was apart leaves the return standing: those goods are
  gone. `replayAverageCost` left them out together with the purchase, while a
  purchase taken as one step (`AverageCosts.stepBefore`) reads the stock
  itself, so two devices could mix the next delivery with different numbers.
  A return of a voided purchase, or of one that has not arrived, now counts as
  the movement it is.
- **The first word about a transfer stands with stock switched off too**
  (chaos 29648, 29652; the same since 2.0.2). Two phones received one transfer
  while apart, and the owner switched stock off before the second paper
  arrived: `StockKeeper.afterBatch` ended early, so the second paper was never
  taken back and "on the way" stayed below zero after stock was on again. The
  papers were written while stock was on and their goods moved, so
  `TransferRules.afterBatch` now runs either way. A device that takes over as
  the main device also decides every transfer it holds more than one paper
  about (`TransferRules.decideAll`).
- **Notifications** are worked out on each device from its own copy of the
  log. The main device hears of a counter's work when that counter connects,
  and no earlier.

### What building 2.0.6 settled

**Protocol 13, schema 17.** 2.0.5 and 2.0.6 refuse each other with "update the
app"; each goes on selling meanwhile. No message changed. A 2.0.5 device could
not take the new rows: two new tables, and a count that is taken back.

- **`purchase_orders` and `purchase_order_items`** (46, 47) are written by
  every device. The lines are written once. Of an order only the cancelling
  changes, and **the first cancelling the main device hears of stands**. A
  second one is no conflict and nobody is asked.
- **What is still open is worked out, not sent.** Two devices that receive for
  one order while apart both bring goods, and the open rest is the same on
  every device once both have arrived. More than was ordered may come; the
  rest is then 0.
- **New columns are last** in their tables (`purchase_items.order_item_id`,
  `stock_movements.expires_at` and `dated_thousandths`,
  `stocktake_lines.expires_at`), so the column bits in unsent lines of a
  counter keep their meaning.
- **A count can be taken back** (the undo of an import): a `REVERSAL` with a
  uuid made from the count's, dated like it, also of quantity 0. The count then
  never happened: `counted_at` is that of the count before, or empty. What the
  main device wrote to make later counts right is worked out again. Before
  2.0.6 only a write-off could be reversed.
- **An import is many small changes, not one message.** Only the main device
  imports. The rows reach the counters like any others. `import_runs` and
  `import_rows` never travel, so a counter that becomes the main device cannot
  take the old one's import back.
- **A removed device** hands in what it ordered: one line per order on the
  review list.
- **A merge of two suppliers** takes the orders along, and undo brings them
  back.

### What building 2.0.7 settled

**Protocol 14, schema 18.** 2.0.6 and 2.0.7 refuse each other with "update the
app"; each goes on selling meanwhile. An older app would show the stock of an
archived year twice, and would not leave out what a distributor's phone must
not get.

**A device that holds less than the others.** Until now every device held the
same rows. A distributor's phone (`devices.field_copy`, set on the main device)
does not. `FieldCopy` is the one list of what is withheld, and every road a row
can take reads it:

- **The first copy** is written without the withheld rows and columns. They are
  not in the file at any moment.
- **The log**: a withheld row is skipped, not even its deletion is said. A
  withheld column is **left out of the message**, not sent empty. So the phone
  can tell "not said" from "there is none", and so can the main device.
- **The comparison** checks the rows the phone should hold. Rows it holds and
  should not are removed.
- **What the phone sends** leaves the same columns out. The main device fills in
  the cost of its sales, returns and cards itself (`FieldCosts`) and sends the
  completed row to the other devices.
- **"Equal stamps mean equal rows"** (the rule the engine rests on) still holds
  between full devices. Towards a distributor's phone the comparison leaves the
  withheld columns out on both sides.

**Changing the kind, or the van.** The main device remembers which view a phone
was last compared under. When it is another one now, the open connection is
closed and the next greeting says the new kind.

- *Becoming one:* the phone sends what it has, then shuts the withheld tables in
  one transaction with "nothing is waiting", then forgets in small steps, then
  compares. Killed anywhere in between, it goes on. A row that something unsent
  still needs is left to the comparison.
- *The whole shop again:* the comparison brings every row that lacks a withheld
  column anew. Until it is through, the phone counts as one that holds less.

**Who may lead.** A phone that holds less is never made the main device, neither
by "Make this the main device" nor by a move; both sides check it. A phone that
replaces a lost distributor's phone starts as one too. The hand-in of a removed one is taken like any other.

**When the main device is lost** and another counter takes over that had not
heard of the last change: a phone that is a distributor's says so and stays one.
A phone that had been given the whole shop again is a distributor's phone again
until the owner repeats the change; what only it knew of withheld things waits
for the old main device's hand-in.

A distributor's phone holds all sales but only the stock movements of its own
place. When it brings sales back to a main device that never had them, that
device writes their movements itself, from the lines, under the ids they had
(`StockKeeper.broughtBack`). What such a sale of *another* device had cost is
unknown, not guessed, until a full device brings it.

A device that takes over in the middle of archiving a year drops the sums the
old main device had sent so far and archives from its own invoices.

A device that takes over and had **not followed a finished year yet** follows it
before it compares invoices with anybody. The comparison therefore goes through
the archive tables before the invoices: the new main device may hear of the year
from the very device it compares with. Otherwise a counter that had followed the
year was given its sales back, and kept them (chaos 30797).

A phone that has **begun to forget** always compares at its next connection,
whatever the main device believes it was given (`FieldPhone.compareKey`): with
the rest it threw away what waited there of a year being archived (chaos 30820).

A distributor's phone may **bring rows back** to a device that took over without
having heard of its van. They are news there, and are kept. But that device may
hold the phone for another place, and then they are not the phone's to keep: at
the end of the comparison it asks which of them it does not hold (`unseen`), and
removes those (chaos 31220).

**A paper without its goods** (`CutPapers`). A counter takes the news in pieces,
and may be cut between a paper and what it moved. If the main device is lost
before the next connection, nobody has the other half (chaos 31467: a sale;
31500: a transfer that was received). A counter therefore notes where its papers
stood when a piece began that did not reach the end of the log, and drops the
note when it has everything. When it takes over, it writes the goods of the
papers that came since then, from their lines and under the ids they had. When
another counter takes over, it names those papers at the end of the comparison
and the new main device writes them. Sales, returns, deliveries, returns to a
supplier, transfers, papers about a transfer and voids are covered. Older papers
are never touched: a product that is counted today may not have been counted
when it was sold. The one thing that cannot be known again is which returned
goods went into the bin: they are back on the shelf until the next count.

**A year that is half archived when the main device is lost.** The device that
takes over finishes the year from the sales it holds, and does not take what
another device had been told so far. It says so (`part` in the answer to `rows`),
and that device lets go of those rows: kept beside the sales they would count
twice (chaos 31960). And a day a counter added up by itself while it follows a
year is its own business until it is done; it is never sent up in a comparison
(`ArchiveMirror.ownRows`, chaos 31901).

**A return taken on a distributor's phone** goes into the van, wherever the
goods had been sold from: that phone does not see another place's stock.

**Archived stock.** The main device adds the movements up and removes them in the
same step as their invoices. `archived_stock` and `archived_costs` travel like
other rows, and a counter puts the lines aside until it has all of the run, then
swaps them for its own movements in the steps of `ArchiveMirror`. Its stock is
right at every moment. A return of the next year keeps its movement without the
link to the invoice. A distributor's phone gets the lines of its own place, and
no average.

**Merged products** take the open order lines along (`purchase_order_items` is
no longer written once). A line that another device wrote for the old product
meanwhile is counted for the kept one.

**Rows that wait for each other** (a cashier who changed their own record; two
who changed each other's) are opened on the receiving side too, in a push, a
hand-in and a comparison: one is written without the link, the others follow,
the link is set in the same transaction (`_Receive.openACircle`). Until now only
the pulling side did this. And a row whose parent is itself waiting is never
given up as an orphan: the lines of a sale were, a moment before the sale got in
(chaos 30635).

---

## 0. The design on one page

```
                 shop Wi-Fi / hotspot (no internet)
   ┌─────────────┐      encrypted TCP       ┌──────────────────────┐
   │  Client B   │◄────────────────────────►│                      │
   │ (Counter 2) │   push own changes       │        HUB           │
   └─────────────┘   pull everybody's       │  orders every change │
   ┌─────────────┐                          │  (hub sequence)      │
   │  Client C   │◄────────────────────────►│  runs backup, report,│
   │  (tablet)   │                          │  archive, card stock │
   └─────────────┘                          └──────────────────────┘
        each device: its own full SQLite database, sells offline
```

| # | Decision | Why |
|---|---|---|
| D1 | **Star topology, one Hub.** Clients never talk to each other. | One place orders changes; no vector clocks; simple to explain to a shop. |
| D2 | **Every device keeps a full copy and sells offline.** Saving a sale never touches the network. | "Save is one tap" stays true; a dead Hub does not stop the shop. |
| D3 | **State-based sync with a dirty list.** `change_log` says *which rows changed*; the sender always sends the row as it is *now*. | Duplicates, retries and reordering cannot corrupt anything: applying a row twice is a no-op. |
| D4 | **Order = Hub sequence, never a phone's date.** Dates are only for display and for "which edit is newer", and those use shop time. | A phone set to 2030 cannot win or break anything. |
| D5 | **Documents are append-only and never conflict** (invoices, lines, returns, ledger, payments, cash movements, audit). **Catalog rows merge column by column**, newest shop time wins, money-sensitive losers go to an Owner review list. | A price edit on one device and a barcode edit on another must both survive. |
| D6 | **A document belongs to its device until it is synced; after that, corrections need a short lease from the Hub** (void, return, ledger reversal). | Two devices can never void/return/reverse the same thing. Existing repository code is reused unchanged. |
| D7 | **Card codes: leased blocks per device; a code has exactly one owner at any moment; never reclaimed by a timer.** Clients never hold the shop's code key. | "Never sold twice" becomes a structural property, also offline. |
| D8 | **Per-device number series** `B-123` (prefix unique in the shop). Internally `invoice_no = device_no × 10⁹ + series_no`, so no table is rebuilt. | `invoice_no` / `return_no` are inline `UNIQUE` and cannot be relaxed without rebuilding 50,000-row tables. |
| D9 | **Transport: raw TCP, Noise handshake (X25519 + ChaCha20-Poly1305), length-prefixed frames, zlib.** Pairing by QR with a one-time secret. | Uses only `package:cryptography`, already shipped; pure Dart, so it runs in tests and later on Windows. |
| D10 | **Schema 14 changes the row identity before anything ships**: `uuid` becomes a 16-byte time-ordered BLOB, `device_id` a small device number, `change_log` compact. Measured: −61 % sync overhead per sale. | After the first pairing these can never be changed again. |
| D11 | **License: every device keeps its own activation; the code also carries `max devices` and a `shop id`.** The Hub admits at most that many. | Matches today's per-device request code; any licensed device can become the Hub. |
| D12 | **Hub-only jobs**: daily backup / debt report / daily summary, year archive, retention, deleting invoices, loading card codes, restore. | They need the whole shop's data or are destructive. |
| D13 | **A shop that never pairs sees nothing new.** No socket is opened, no screen changes. | The rule of every release since 1.1.0. |

Non-goals of 1.4: internet/cloud sync, two shops or branches, client-to-client
sync while the Hub is away, merging two shops that both already have data,
iOS.

### What was read before writing

`.cursor/rules/souqi.mdc` (all of it); `lib/data/db/migrations/migration_v1…v13.dart`;
`lib/data/db/sync_schema.dart`; `lib/data/repositories/sync_repository.dart`,
`counter_repository.dart`, `voucher_repository.dart` (allocation),
`product_merge_repository.dart`, `year_archive_repository.dart` (chunk removal);
`lib/data/backup/database_snapshot.dart`; `lib/core/security/code_cipher.dart`;
`lib/core/licensing/license_codec.dart`; `lib/core/constants/settings_keys.dart`;
`lib/core/format/document_number.dart`; `README.md` ("Database versions");
`test/data/sync_tables_test.dart`; the Android manifests.

### What the groundwork does not yet cover (found while reading)

These are not bugs in 1.3.0 — nothing syncs yet — but each must be settled in
schema 14, before the first pairing.

| # | Finding | Consequence | Where it is solved |
|---|---|---|---|
| G1 | `invoices.invoice_no` and `invoice_returns.return_no` are inline `UNIQUE`; `idx_debt_receipt` is unique on `receipt_no`. Two devices both have invoice 5. | Per-device series collide on the internal number. | §7 (composed number) |
| G2 | Every table refers to others by local `INTEGER id`. Ids differ per device after pairing. Many references are "soft" (no `REFERENCES`): `shift_id`, `void_shift_id`, `voided_by_user_id`, `price_level_id`, `package_id`, `sold_customer_id`, `created_by_user_id`, `audit_log.entity_id`, `shifts.owner_key`… | The wire must carry parent **uuids**; every id column must be declared. | §4.2 (sync spec + a schema test) |
| G3 | `ON DELETE SET NULL` fires the update trigger: deleting one product with 5,000 past lines writes 5,000 `change_log` lines and bumps 5,000 versions. | Derived changes would be pushed as if they were edits. | §4.2 (FK clears are not changes) |
| G4 | `change_log` records *that* a row changed, not *which columns*. | Column-level merge is impossible. | §6.2 (`cols` mask) |
| G5 | `SyncRepository.compact` drops lines by age/size. On a client those lines are unsent sales. | Data loss if kept as is after pairing. | §4.7 (retention by role) |
| G6 | `VoucherRepository.notReservedElsewhere` lets a code with `reserved_device_id IS NULL` be sold on any device. | Two devices could sell the same unreserved code. | §8 |
| G7 | The code keys (`souqi.voucher_keys.v1`) are random **per device**. | A client cannot read the Hub's `code_cipher`. Used on purpose in §8. | §8 |
| G8 | `settings` mixes shop settings, device settings (printer MAC, paper width, report folder URI, PIN lock-out counters) and device-bound ones (`license_code`). | Syncing the table as a whole would break every client's printer. | §6.4 |
| G9 | Composite-key tables (`product_level_prices`, `package_level_prices`, `customer_prices`, `shift_cash`, `archived_days`) get a random `uuid` per device for what is the same logical row; `deleted_rows` keeps only the uuid. | Two devices setting the same level price create two identities. | §6.1 (natural identity) |
| G10 | `SyncRepository.paused()` sets `paused = 1` outside a transaction. | A sale saved in the gap would not be logged. The applier must set and clear it inside its own transaction (as `removeChunk` already does). | §4.5 |
| G11 | The release manifest has no `INTERNET` permission (debug and profile do). | Sockets on the LAN need it. A visible change for a "100 % offline" app. | §3.6 |
| G12 | `uuid` and `device_id` are 36-character TEXT on every row, plus a unique index per table, plus ~100 bytes per log line. | 78 MB instead of 32 MB at 50,000 sales (measured, §14). | §14 |
| G13 | Papers and screens show `invoice_no` itself (the `Invoice` model has no `seriesNo`); the archive searches `i.invoice_no = ?`. | With G1 solved by a composed number, the shown number must come from `series_no`. | §7 |

### Rules of the project this design keeps

SQL runs on SQLite 3.9 (no window functions, UPSERT, `RETURNING`, JSON
functions). Nobody writes the sync columns by hand — the triggers do. The
ledger and closed shifts stay frozen by their triggers, also for the sync. No
plugin for platform work: NSD, the foreground service and the Wi-Fi lock go
through our own channel, like the printer. Save stays one tap. Nothing is sent
or received without the owner's decision: pairing *is* that decision.

---

## 1. Topology

### 1.1 Roles

```
 STANDALONE ──"Make this device the Hub"──► HUB ──"Add a device" (QR)──┐
     │                                                                 │
     └──"Join a shop" (scan the Hub's QR; local data replaced)──► CLIENT◄┘
```

- **Hub**: any Android phone or tablet. Recommended: the device that stays in
  the shop on a charger (the counter tablet). It listens on a TCP port while
  the app is alive (a foreground service keeps it alive with the screen off,
  §3.6).
- **Client**: connects when the app is in the foreground and the Hub is
  reachable. Stays connected, so a price changed on the Hub appears on
  clients in about a second.
- A device stores its role in `local_state` (`role`, `shop_id`, `epoch`,
  `device_no`).

### 1.2 Picking the Hub

Settings → Devices & sync → **"Use this device as the Hub"** (Owner only; PIN).
It creates the shop identity (`shop_id`, random 128 bits), epoch 1, the Hub's
key pair, and device number 0. The Hub's existing data becomes the shop's
data; nothing is rewritten.

A client joins with **"Join a shop"**: its own database is REPLACED by a copy
of the Hub's (an automatic `.souqi` backup of the old data is made first when
it holds any invoice, customer or product beyond the seed rows). Merging a
device that already has its own sales into a shop is not in 1.4 (Q1).

### 1.3 The Hub is off, out of range, or busy

| Area | Client behaviour without the Hub |
|---|---|
| Cash sales, printing, sharing | Unchanged. Unlimited. |
| New products, price changes, customers | Unchanged; merged later (§6). |
| Credit sales | By the offline credit policy (§9.2). |
| Debt payments, expenses, cash in/out, shifts | Unchanged (append-only / device-owned). |
| Card codes | Sold from this device's lease until it is empty (§8). |
| Void / return / reversal of something **not yet synced** | Unchanged (it is still private to this device). |
| Void / return / reversal of something **already synced** | Refused with "needs the Hub" (§6.3). |
| Deleting invoices, archive, restore, loading codes | Hub only (§12). |
| Indicator | "Offline · 12 not sent" (§15). |

Nothing a client records offline can be lost by staying offline: the outbox
is never trimmed (§4.7).

### 1.4 Changing the Hub while it works ("Move the Hub")

Both devices online. The old Hub (1) stops accepting writes for a moment and
drains every client that is connected, (2) sends the new Hub: every row it
lacks, the peer list, the card-code key, the code pool, (3) raises the
**epoch**, records `hub = new device` in the synced `devices` table and
becomes a client, (4) hands each connected client a fresh key for the new Hub
over its existing channel — no QR is scanned again. A client that was away
learns of the move from the old Hub (which now answers "the Hub is device X
at address Y") or re-pairs by QR.

### 1.5 The Hub is lost, stolen or broken ("Promote this device")

Every client holds a full copy of the shop as of its last pull, plus its own
outbox. So:

```
 Hub dies ──► Owner, on the client that synced last:
              Settings → Devices & sync → "Make this device the Hub"
              (Owner PIN; shows "this copy is from 6 Dec 14:02")
                  │
                  ├─ epoch += 1, this device becomes the Hub
                  ├─ other clients re-pair by QR and RECONCILE (§4.6):
                  │  whatever they hold that the new Hub lacks is pushed
                  └─ card codes: this device can sell only its own lease
                     until the code key is imported from any Hub backup
```

What is lost: only what the old Hub recorded itself after the last time *any*
client pulled, and that no client has. With clients connected, that window is
seconds. This is **better than restoring a backup** (yesterday's), so when a
restore is started on a paired Hub the app first offers "a paired device has
newer data" (§12.2).

Card codes after a promotion (the only delicate part):
- The new Hub has every code row and status as of its last pull, but the
  codes not leased to it are encrypted with the OLD Hub's key (G7, §8.5).
  Importing that key needs a Hub backup file of any age + its password (the
  key never changes). Without one, the unleased stock must be loaded again
  from the supplier's list.
- **Split-brain guard**: until the owner declares the old Hub "lost for
  good" (irreversible, audited) or the old Hub has come back and reconciled,
  the promoted Hub leases out and sells no code from the old pool. The owner
  is told why.

If the old Hub comes back later it sees a higher epoch at its first contact,
stops being a Hub ("Device X became the Hub on 6 Dec"), reconciles as a
client and loses nothing.

New device numbers after a promotion start at the next multiple of 1,000
above every number the new Hub knows, so two Hubs that both paired devices
during a split never hand out the same number.

### 1.6 A Windows PC as the Hub — later, and possible

Nothing in the protocol is Android-specific. To keep that door open, 1.4 is
built so that:
- the sync engine is pure Dart (`dart:io` sockets, `package:cryptography`,
  `sqflite_common_ffi` already runs the whole schema on Windows in tests);
- everything Android-only sits behind four small interfaces: `Discovery`
  (NSD → DNS-SD or manual IP on Windows), `SecretKeyStore` (Keystore → DPAPI),
  `KeepAlive` (foreground service → a normal process), `LicensePlatform`
  (ANDROID_ID → a machine id; needs a new request-code source and so the
  owner's decision).

A Windows Hub would be a Flutter desktop build of the same app, or a
headless "Souqi Hub" with only the device list and backup screens. Not in
1.4; estimated as its own release once 1.4d is stable in the field.

---

## 2. Discovery and pairing

### 2.1 Finding the Hub (in this order, first hit wins)

1. **Last known address** (kept per shop).
2. **NSD / mDNS**: the Hub registers `_souqi._tcp` named
   `souqi-<first 8 chars of shop id>` with TXT `v=1`, `e=<epoch>`. Through
   `NsdManager` on our own channel (`SyncChannel.kt`); no plugin.
3. **The gateway address**: when the Hub phone itself runs the hotspot, the
   Hub *is* the client's default gateway. Read from `LinkProperties`. This
   is the reliable path on a hotspot, where mDNS often is not advertised on
   the tethering interface.
4. **Subnet probe**: a parallel TCP connect to the sync port on the /24 the
   device is in (254 addresses, 300 ms each, about 2 s). Last automatic
   resort, e.g. when a *client* runs the hotspot.
5. **Manual**: type the address shown on the Hub's "This device" screen, or
   scan the Hub's QR again.

Whatever answers must still prove it is this shop's Hub in the handshake
(§3.2); discovery is never trusted.

Port: 48621 by default; if taken, a free one, and NSD/QR carry it.

### 2.2 Hotspot cases

| Who runs the hotspot | Works by | Notes |
|---|---|---|
| A Wi-Fi router (no internet needed) | NSD, else probe | The normal shop. "AP / client isolation" on the router blocks it — the diagnostics screen says so (§16.1). |
| The Hub phone | Gateway address | Recommended hotspot setup. Address is stable. |
| A client phone | NSD, else probe | Works, but slower to find. |
| A third phone | NSD, else probe | Same as a router. |

Android prefers mobile data when Wi-Fi "has no internet". Sockets are bound
to the Wi-Fi interface's own address (`Socket.connect(sourceAddress:)`), so
sync never leaves through mobile data, and the Hub listens only on
private-range interfaces (10/8, 172.16/12, 192.168/16, 169.254/16). A client
refuses to connect to any other address. That is what keeps "no internet"
checkable.

### 2.3 Pairing

```
   HUB (Owner signed in)                         NEW DEVICE
   Devices & sync → "Add a device"               "Join a shop" → camera
   ┌──────────────────────────┐
   │  ▓▓▓▓▓▓▓  QR, 2 minutes  │   scan ───────►  reads: addresses, port,
   │  ▓▓▓▓▓▓▓  single use     │                  one-time secret (128 bit),
   └──────────────────────────┘                  Hub key fingerprint, shop id
            ◄────── Noise NNpsk0 handshake, psk = one-time secret ──────►
            ◄── client: device id, name, app + schema version, license ──
   checks: license (§11), version (§13),
   seat free, clock (§5)
            ── Hub: shop id, epoch, device_no, suggested prefix,  ──────►
               Hub static public key
            ◄── client static public key ────────────────────────────────
   "Counter 2 wants to join" → Owner taps Allow        shows "Waiting for
            ── OK + snapshot offer (size, rows) ────────────────────────►
                                                 "Replace this phone's data
                                                  with <shop>?" → Join
            ══ snapshot (§4.4) ═════════════════════════════════════════►
```

- The QR is `souqi://pair?v=1&a=<ip,ip>&p=<port>&s=<secret>&k=<fingerprint>&h=<shop>`,
  drawn with the `qr` package and read with the existing `CodeScanScreen`.
- **Mutual authentication**: the one-time secret is seen only by a camera
  pointed at the Hub's screen. A device that does not know it cannot finish
  the handshake; a fake Hub does not know it either. No comparison of
  numbers by the user is needed.
- No camera: the same content can be typed as an address plus a 26-character
  code in groups of four (the shop already types activation codes).
- After pairing each side stores the other's **static public key**. All
  later sessions use those (§3.2); the one-time secret is forgotten.

### 2.4 Keys

| Key | Where | Notes |
|---|---|---|
| Device static key pair (X25519) | `flutter_secure_storage` → Android Keystore, entry `souqi.sync.device.v1` | Same mechanism as the code keys and the license. A key generated inside the Keystore itself (X25519) exists only on recent Android versions, so on every phone the key is wrapped by a Keystore key instead. |
| Hub: each client's public key | `sync_peers` (local table) | A public key; no secret. |
| Client: the Hub's public key | `sync_state` (local table) | Pins the Hub. |
| One-time pairing secret | Hub memory only | 2 minutes, single use. |

A backup never carries the device key (`local_state` and the new local
tables stay out of a snapshot, like today).

### 2.5 Revoking, replacing, renaming

- **Revoke** (Hub, Owner, PIN, audited `DEVICE_REVOKE`): the Hub deletes the
  client's public key and marks the `devices` row revoked. From that moment
  the device cannot connect, and — because its seat grant is no longer
  renewed (§11.3) — it stops selling within 30 days at most. A revoked device
  that connects is told "this device was removed from the shop"; it keeps
  its data readable and can make a backup, exactly like an unlicensed phone.
  What it could not push is listed for the owner on that device.
  Its card-code lease is frozen (§8.4). Its correction leases are released.
- **Replace** ("Counter 2 has a new phone"): the new phone takes the old
  device's name and prefix; its series continues at the last number the Hub
  knows + 1,000 (a gap, in case the old phone printed numbers it never
  synced). The old device is revoked in the same step.
- **Rename / change prefix**: on the device itself (Settings → This device,
  as today) or from the Hub's device list; a synced change of the `devices`
  row, audited. A prefix ever used by one device is never given to another
  (§7).

---

## 3. Transport and security

### 3.1 Protocol choice

| Option | For | Against | Verdict |
|---|---|---|---|
| HTTP(S) / WebSocket | Familiar. | Needs TLS certificates anyway; request/response fits badly with "Hub tells clients at once"; nothing here is a browser. | No |
| TLS 1.3 over TCP, pinned self-signed certificates | BoringSSL does the cryptography. | Dart cannot make an X.509 certificate without a new dependency; mutual pinning needs per-client trust stores rebuilt on every pairing/revocation; the private key is a PEM in memory either way. | Fallback |
| **Raw TCP + Noise (X25519, ChaCha20-Poly1305, SHA-256)** | Only primitives already shipped (`package:cryptography`); about 300 lines; public test vectors; pure Dart, so the simulator and a Windows Hub use the very same code; mutual authentication and forward secrecy built in. | It is our framing code — mitigated by the published vectors, by AEAD on every byte, and by a fuzz test of the frame parser. | **Chosen** |

Measured on this machine (pure Dart, Dart VM, 8 MB in 256 KB chunks):
ChaCha20-Poly1305 **36 MB/s**, AES-256-GCM **12 MB/s**, one X25519 handshake
**2.5 ms**. A phone is several times slower, which is why ChaCha20 is chosen
over AES-GCM: a 15 MB snapshot must stay a matter of seconds. (To be
re-measured on the slowest supported phone in 1.4a.)

### 3.2 Handshakes

- **Pairing**: `Noise_NNpsk0_25519_ChaChaPoly_SHA256`, psk = the QR's
  one-time secret.
- **Every later session**: `Noise_KK_25519_ChaChaPoly_SHA256`. Both static
  keys are known from pairing; each side proves it holds its private key;
  fresh ephemeral keys give forward secrecy (a phone stolen tomorrow cannot
  decrypt traffic recorded today). The prologue binds `shop_id` and the
  protocol version.
- A session that fails authentication is closed without a reason on the
  wire; three failures from one address → that address waits 30 s.

### 3.3 Framing

```
 ┌────────────┬──────────────────────────────────────────────┐
 │ length u32 │ AEAD( type u8 ‖ flags u8 ‖ payload ) ‖ tag16 │   ≤ 1 MiB per frame
 └────────────┴──────────────────────────────────────────────┘
   flags bit0 = payload is zlib-deflated      nonce = per-direction counter
```

- Payload = UTF-8 JSON for control and row batches (BLOBs as base64),
  deflated when larger than 512 bytes. JSON is chosen for 1.4 because it is
  debuggable and needs no dependency; `dart:io` zlib is native and fast. A
  binary encoding can replace it behind the same frame later (the payload
  format is versioned in `HELLO`).
- The snapshot is not JSON: raw 256 KB file chunks, deflated.
- Keep-alive: `PING` every 20 s; a peer silent for 60 s is dropped.

### 3.4 Batching

- Push: up to 300 rows or 256 KB per batch, **never cutting a document**
  (an invoice travels with its lines; a return with its lines) and always
  **parents first** (§4.3).
- Pull: up to 500 rows per batch.
- The Hub applies one batch in one database transaction of at most ~50 ms
  target on a phone, so the Hub cashier's own Save never waits behind a
  long sync write.

### 3.5 Idempotency

- A push batch is identified by `(device, from_seq, to_seq)`. The Hub stores
  "highest client sequence applied" **in the same transaction** as the rows.
  A batch at or below it is acknowledged again without being applied.
- A row is applied by identity: insert if absent, else merge by version
  (§6). Applying it twice changes nothing.
- A pull is "rows after hub sequence N"; the client stores N in the same
  transaction as the rows. Asking twice returns the same rows.

So a lost acknowledgement, a duplicate, a retry after a crash on either side
all converge. TCP + the Noise counters remove reordering inside a session;
the cursors remove it across sessions.

### 3.6 Android facts this depends on

| Need | How | Risk |
|---|---|---|
| Sockets on the LAN | `INTERNET` permission in the **release** manifest (today only debug/profile have it), `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`. | The app's permission list changes for a "100 % offline" app. Mitigation: sockets only on private addresses (§2.2), said in About. Q16. |
| Android 17 (API 37) | Apps targeting 37 must hold the runtime permission `ACCESS_LOCAL_NETWORK` to reach LAN addresses; below 37 it is implied by `INTERNET`. | Depends on the `targetSdk` Flutter sets; ask for the permission at pairing when the platform has it. Verified against developer.android.com on 2026-12-06. |
| Hub reachable with the screen off | A foreground service (type `connectedDevice`, which has no daily time limit — `dataSync` is capped at 6 h/day since Android 15) with a permanent notification "Souqi Hub · 3 devices", a Wi-Fi lock, and the battery-optimisation exemption the daily job already asks for. | Vendor battery killers. The diagnostics screen tests it. The exact eligibility of `connectedDevice` for a LAN server is to be confirmed in the 1.4a spike. |
| One database connection | The sync engine runs in the main isolate on the app's own connection (sqflite serialises transactions); encryption, compression and JSON run in a helper isolate. | Keeps the "one connection per process" rule of the project. |

---

## 4. Sync protocol

### 4.1 The model

`change_log` is a **dirty list**: one line = "row R of table T changed (I/U/D)".
The sender reads the row as it is *now* and sends that. Nothing is replayed,
so there is no "operation that fails on the other side".

```
   CLIENT                                             HUB
   change_log (own)                                   change_log (everybody's)
   seq: 1 2 3 4 5 6 7                                 seq: … 880 881 882 883
            ▲       ▲                                           ▲
     push cursor    head                          per device: pull cursor
     (acked by Hub)                               per device: applied-in seq
```

Two cursors per client, both stored on both sides:
- **push cursor**: the highest *client* `seq` the Hub has applied;
- **pull cursor**: the highest *Hub* `seq` the client has applied.

### 4.2 The sync spec (one table in code, enforced by a test)

Every table of `SyncSchema.tables` gets one entry:

| Field | Meaning |
|---|---|
| class | APPEND / MUTABLE / NATURAL / OWNED / HUB_ONLY (§6.1) |
| identity | `uuid`, or the natural key (e.g. `settings.key`) |
| references | every column that holds another row's id → its table, including the soft ones (G2) |
| merge columns | the ordered list the `cols` bit mask counts over (≤ 62) |
| derived columns | set by a foreign-key action, never sent as a change (`product_id` cleared by a product delete, `invoice_id` cleared on a ledger entry…) |
| sensitive columns | a lost conflict on them makes a review item (price, cost, credit limit, rate, permissions) |
| unique rules | what to do when a UNIQUE index refuses the row (§6.5) |

A schema test (the sibling of `sync_tables_test.dart`) fails when any column
of a sync table is not classified, or an `INTEGER` column ending in `_id` /
`_key` is neither a declared reference nor declared "not a reference". That
is the guard against G2 for every future migration.

On the wire a reference is the parent's uuid; the receiver turns it back into
its own local id. Local ids never cross the wire and are never compared
between devices.

**FK clears are not changes** (G3): the update trigger does not log and does
not bump the version when the only columns that changed are derived columns
going to NULL. Each device derives them itself when it applies the parent's
tombstone.

### 4.3 A session

```
 CLIENT                                                  HUB
   │── HELLO {device, shop, epoch, app, schema, proto,     │
   │          push_cursor, pull_cursor, clock} ───────────►│  checks: revoked?
   │◄── HELLO_OK {hub time, your push cursor as I have it, │  version? epoch?
   │              head seq, log floor, seat grant}  ───────│  (§11, §13)
   │                                                       │
   │   (1) PUSH — own changes first                        │
   │── PUSH {from, to, rows[] parents first} ─────────────►│  one transaction:
   │◄── PUSH_ACK {to, per-row: applied | merged |          │  apply, log, cursor
   │              rejected(reason) | replaced_by(uuid)} ───│
   │      … until the outbox is empty                      │
   │                                                       │
   │   (2) PULL — everybody's changes                      │
   │── PULL {after: pull_cursor} ─────────────────────────►│
   │◄── ROWS {rows[], next, more} ─────────────────────────│  skips the client's
   │      … until more = false                             │  own unmodified rows
   │                                                       │
   │   (3) LIVE                                            │
   │◄── NOTIFY {head}  (whenever the Hub's log grows) ─────│
   │── PUSH … (whenever the local log grows, debounced 300 ms)
```

- **Push before pull**, so the Hub merges with the client's intent before
  the client sees the result.
- **Parents first**: before a row is sent, each row it references is either
  already acknowledged or earlier in the same batch. (Log order alone is not
  enough: compaction keeps only the newest line of a row.)
- **Acknowledgement per row**: `merged` means "the Hub's version differs from
  what you sent — you will receive it in the pull"; `replaced_by` is the
  alias notice of §6.5; `rejected` goes to the review list (§6.6). A sale is
  never rejected.
- Retries: exponential back-off 1 s → 60 s; any failure simply ends the
  session, and the next one starts from the stored cursors.

### 4.4 First sync of a large shop: fuzzy snapshot + log replay

A 50,000-invoice shop is about 43 MB of database (after the schema-14
compaction, without the change log; §14) and about 14 MB deflated.

```
 HUB                                                    NEW CLIENT
  S0 = head seq now
  for each table, in chunks of 10,000 rows by rowid:
     short read (≤ ~50 ms) → rows into snapshot file     (Hub keeps selling)
  ── SNAPSHOT_BEGIN {schema 14, S0, size, sha256} ─────────►
  ══ chunks (256 KB, deflated, encrypted, resumable by offset) ═►
                                                         verify sha256
                                                         open beside the live file
                                                         PRAGMA integrity_check,
                                                         foreign_key_check
                                                         keep own local_state,
                                                         device settings, license
                                                         SWAP (RestoreJournal)
                                                         pull_cursor = S0
  ◄── PULL {after: S0} ───────────────────────────────────
```

- "Fuzzy" because the tables are copied at slightly different moments, so the
  Hub is never locked for the whole copy (today's `snapshotDatabase` holds
  one transaction — "a sale saved meanwhile waits for it" — which is fine
  for a nightly backup and not fine for the Hub's counter at noon). The
  replay of everything after `S0` makes the copy exact, because applying a
  row is idempotent.
- The file is built like `snapshotDatabase` builds one: the live schema's own
  `CREATE` text, device tables left empty, device-bound settings left out.
- The swap reuses `RestoreJournal` (marker file, rename, roll back on any
  failure, `recover()` at the next start). A transfer that breaks resumes at
  the byte it stopped at; a snapshot older than the Hub's log floor is
  thrown away and started again.
- **Target** (to be measured on phones in 1.4a): under 1 minute for 50,000
  invoices on shop Wi-Fi, and never more than 100 ms of Hub write-lock at a
  time. Estimate from the desktop numbers: build 3–6 s, transfer 3–7 s at
  2–5 MB/s, decrypt + inflate 3–5 s, checks 5–10 s.

### 4.5 Applying rows

**On the Hub** (one transaction per batch; `paused = 1` set and cleared
*inside* it, G10):

1. Resolve identity → existing row or none. Resolve references → local ids.
   A missing nullable parent → NULL (the snapshot columns of a document
   already say what it was). A missing required parent cannot happen for a
   document (parents first); for anything else → reject (§6.6).
2. By class (§6): insert-if-absent, or merge.
3. Write the Hub's own log line by hand (origin device, `cols`, a
   `merged` flag) — the triggers are standing still.
4. Store the client's push cursor.

**On a client** the Hub's row is the truth: it replaces the local row —
except the columns of a row that has an unsent local change (its line is
still in the outbox); those are kept and pushed, and the Hub decides.

The frozen-ledger, closed-shift, users-never-deleted and barcode triggers are
not conditional on `paused` and therefore also bind the sync: it can insert
a ledger entry, never edit one.

### 4.6 Full reconcile (one generic tool, three uses)

For each sync table both sides exchange a digest of `(identity, row_version)`
in 256 buckets by the first byte of the id; only differing buckets are
listed in full (about 18 bytes a row; a few hundred KB for a typical day's
difference, ~5 MB worst case for a 50,000-invoice shop). Then: rows one side
lacks or has older are sent and merged by the ordinary rules.

Used when: (a) a client is behind the Hub's log floor **and** has an outbox;
(b) the Hub was restored from a backup (§12.2); (c) a client was promoted or
the Hub moved (§1.4–1.5). After a reconcile the client's pull cursor is the
Hub's head.

### 4.7 Retention of `change_log` and tombstones — proposed values

Today: 30 days / 20,000 lines everywhere, small on purpose. A line costs
~100 bytes today and **~36 bytes after schema 14** (measured, §14).

| Device | Rule | Reason |
|---|---|---|
| Standalone (never paired) | **Keep today's 30 days / 20,000 lines.** | Nobody reads it. |
| Client | Acknowledged lines and their tombstones are deleted **at once**. Unacknowledged lines are **never** dropped, by age or by size. One line per row still applies (masks are OR-ed, §6.2). A warning after 30 days or 50,000 unsent lines: "sync soon". | The outbox is the shop's unsent sales (G5). |
| Hub | Lines and tombstones are kept until **every active device** has pulled past them, bounded by **90 days and 250,000 lines** (≈ 9 MB). | A busy shop (300 sales a day, ~6 lines a sale) writes ~160,000 lines in 90 days. |

A device further behind than the Hub's floor:

```
 device offline > 90 days ──► connect ──► push the whole outbox (always possible:
                                          a push does not need the Hub's log)
                                      ──► has it local changes the Hub merged?
                                              yes → full reconcile (§4.6)
                                              no  → fresh snapshot (§4.4)
```

Either way nothing the device recorded is lost. A device not seen for 30
days is flagged in the device list; after 90 days it no longer holds the log
back.

---

## 5. Clocks

**Rule: order comes from the Hub's sequence. A date is never used to decide
what happened first between two devices' documents.** Dates are used for
three things only, and all three use *shop time*:

1. the date printed on a paper and the day a sale counts on in the
   statistics;
2. "which of two edits of the same column is newer" (§6.2);
3. licensing (already guarded by `clock_guard.dart`).

### 5.1 Shop time on a client

At every `HELLO` the client learns the Hub's time and stores
`offset = hub time − own wall clock` together with the device's running
clock (time since boot). Then:

```
 shopNow() = last known shop time + running time elapsed since then
             (never goes backwards; the wall clock is used only when the
              running clock was reset by a reboot, and then only if it
              agrees with the stored estimate within the tolerance —
              the same idea as PinClock and the license ClockGuard)
```

- Every stamp the triggers write (`created_at`, `updated_at`, `change_log.at`,
  `deleted_at`) uses `nowSql + local_state.clock_offset_ms`.
- Dart code that stamps stored data (the sale's `created_at`, the ledger's
  `recorded_at`, shifts) calls one `ShopClock.now()` instead of
  `DateTime.now()` (50 call sites in `lib/data/repositories` today; a test
  greps that none is left).
- An offset under 2 minutes is treated as 0 (no jitter).
- A device whose clock is more than 10 minutes off shows a quiet banner:
  "This phone's clock is 3 h off. Souqi uses the shop's time." Selling is
  **never** blocked for a clock reason.
- A device that cannot estimate shop time (rebooted, wall clock implausible,
  never synced since) marks its stamps `uncertain`; an uncertain edit loses
  every tie and is shown in the review list when it lost a sensitive column.

### 5.2 The Hub's own clock

The Hub is the reference, so its clock is the one that must be right:
- the license `ClockGuard` already notices a clock set back more than 48 h;
- at every `HELLO` the Hub compares: when most clients disagree with it by
  the same amount (> 10 min), the Hub shows "3 devices think it is 12:05 on
  6 Dec — check this device's date";
- the Hub clamps any incoming stamp that is more than 5 minutes ahead of its
  own time down to its own time. A stamp from "2030" therefore cannot win a
  merge for four years.

### 5.3 Why not full hybrid logical clocks or vector clocks

There is exactly one place where a total order is needed (the Hub), and it
has one: its sequence. A hybrid clock per device would add a column to every
row and buy nothing a star topology needs. The stamp used for column merges
is in effect a bounded hybrid clock: shop time, clamped by the Hub, with the
Hub's arrival order as the tie-break.

---

## 6. Conflict rules

### 6.1 The classes

| Class | Meaning | Conflict rule |
|---|---|---|
| **APPEND** | Written once, never edited. | None possible. Insert if the uuid is absent. |
| **OWNED** | Only one device may change the row (the one that made it / holds its lease). | None possible: single writer. The Hub refuses a change from anyone else. |
| **MUTABLE** | Anyone with permission edits. | Column-level merge, newest shop time wins (§6.2). Delete rules below. |
| **NATURAL** | The row *is* its key (`settings.key`, a product's price at a level). | Same merge, found by the key instead of the uuid (G9). |
| **HUB_ONLY** | Written on the Hub, copied down. | A client never changes them. |

| Table | Class | Notes |
|---|---|---|
| `invoices` | APPEND + OWNED transitions | The only later changes are the void columns and `renewal_undone` — under ownership or a correction lease (§6.3). |
| `invoice_items` | APPEND | Travel with their invoice. |
| `invoice_returns`, `invoice_return_items` | APPEND | Made under ownership or a lease. |
| `debt_transactions` | APPEND | The triggers already refuse anything else. A reversal needs ownership or a lease (one reversal per entry is a unique index). |
| `cash_movements` | APPEND | |
| `audit_log` | APPEND | `entity_id` is translated when `entity_type` names a sync table; ids inside `details` text stay the origin's (informational). |
| `shifts`, `shift_cash` | OWNED by the opening device | Inserted at opening, changed once at closing, then frozen by the existing triggers. `shift_cash` is found by (shift, currency). |
| `expenses` | MUTABLE | Edit/delete already need the PIN and an audit line. Delete wins over an edit. |
| `products`, `product_packages` | MUTABLE | Unique rules in §6.5. |
| `units`, `expense_categories`, `recurring_expenses` | MUTABLE | Presets are found by `is_preset` + name / `preset_key`. |
| `customers`, `customer_accounts` | MUTABLE | Never deleted (customers). Renewal dates: §6.7. |
| `users`, `roles` | MUTABLE | §10. "Deactivated" beats "active" in a tie. |
| `settings` | NATURAL (`key`), **shop-scope keys only** | §6.4. |
| `currencies` | NATURAL (`code`) | `rate_num`, `rate_den`, `rate_updated_at` merge as ONE group. Decimal places are frozen once used, as today. |
| `price_levels` | NATURAL (`id` 1–5) | Fixed slots. |
| `product_level_prices`, `package_level_prices`, `customer_prices` | NATURAL (parents' uuids) | The tombstone carries the key (`deleted_rows.natural_key`, filled by the delete trigger). |
| `voucher_batches` | HUB_ONLY | Loading codes is a Hub action (§8). |
| `voucher_codes` | OWNED by the lease holder | §8. |
| `archive_runs`, `archived_days` | HUB_ONLY | §12.4. |
| new `devices`, `review_items` | MUTABLE (Hub decides) | §15. |

### 6.2 Column-level merge (not row-level last-writer-wins)

Why not the simpler row-level rule: "update prices from sales" is ON by
default, so *selling* edits products. With whole-row last-writer-wins a sale
on Counter 2 that writes back a price would silently undo a barcode the
owner typed on the Hub a minute earlier. Account renewal dates, written by
every renewal sale, would do the same to an account's notes.

What makes it possible (G4): the update trigger adds a **bit mask of the
columns that changed** to its log line —
`cols = (NEW.name IS NOT OLD.name) | (NEW.price_minor IS NOT OLD.price_minor) << 1 | …`
— pure SQL, SQLite 3.9. Lines of the same row fold by OR-ing the masks.

```
 Hub applies a client's changed row R (client's pull cursor was P):

   Hub log has NO line for R after P (from another device)
        └─► nobody else touched it: take the client's row.        "applied"

   Hub log HAS lines for R after P, masks OR-ed = H; client mask = C
        ├─ columns in C and not in H  → client's value
        ├─ columns in H and not in C  → Hub's value stays
        └─ columns in both (a real conflict), column by column:
              newer shop-time stamp wins; equal or uncertain → Hub's stays
              the loser of a SENSITIVE column → review item (§6.6)   "merged"
```

Column groups merge as one unit where the parts make no sense alone: a
currency's rate (num, den, updated-at), a user's PIN (hash, salt), a
product's cost (amount, currency), an account's renewal dates.

Delete against edit: for catalog rows **delete wins**, and the edit that
lost becomes a review item with "Restore it?" (the client's row is kept in
the quarantine, §6.6). A sale that used the deleted product is still saved
from its snapshot, as the rule file already says.

When the Hub's log no longer reaches back to `P` (a device behind the floor):
the conservative rule — the Hub's row stays, every differing sensitive column
becomes a review item.

### 6.3 Documents: ownership, then leases

```
 invoice written on Counter 2
        │  not yet acknowledged by the Hub → PRIVATE to Counter 2:
        │  void / return / reverse here, offline, exactly as today
        ▼
 acknowledged by the Hub → SHARED:
        any device that wants to correct it asks the Hub first
        ── LEASE_REQ {invoice uuid, kind: VOID|RETURN|REVERSAL} ──►
           Hub: nobody else holds it? requester is fully pulled?
        ◄── GRANT ──   (the requester now has the newest copy of the
                        invoice, its returns, its ledger entry, its codes)
        the device runs the EXISTING repository method locally
        (InvoiceCorrectionRepository.voidInvoice / saveReturn,
         DebtRepository.reverse) → pushes at once → Hub releases the lease
```

- All the existing checks ("no void after a return", "one reversal per
  entry", "returnable quantity") run on a current copy, by one device at a
  time. Nothing is re-implemented as a server command, and the triggers
  stamp the right user and the right shift (the corrector's — the refund
  leaves *their* drawer).
- A lease is not released by a timer: if the device goes offline after the
  grant, the lease waits for its push. Others are told "being corrected on
  Counter 2". The Owner can break the lease of a revoked device.
- The Hub device takes leases too (locally, instantly).
- Without the Hub: corrections of shared documents wait; a wrong debt can
  meanwhile be put right with an ADJUSTMENT entry (append-only, always
  allowed).

### 6.4 Settings: shop-wide or this device

Three scopes, declared per key in `SettingsKeys` (today only
`deviceBoundKeys` exists):

| Scope | Synced | In a backup | Keys |
|---|---|---|---|
| **Shop** | yes | yes | `base_currency_code`, `invoice_language`, `shop_type`, `shop_name`, logo, header/footer, every "show …" switch of the invoice, `currency_display`, extra total currencies, country code, the selling switches, `void_max_age_days`, `auto_delete_days`, **the shop PIN and its recovery hash**, `admin_require_pin`, `pin_auto_lock_minutes`, all debt settings, the daily job's on/off, time and formats, payment QR (all of it), contacts, wholesale / profit / shifts switches, price-level print, A4 notes, region formats, legal & tax (all of it), `show_cashier_name`, shift rules, denominations, renewal/due settings, card printing options |
| **Device** | no | yes | `app_language`, every printer key (`printer_mac`, `printer_name`, `printer_languages`, `printer_offsets`, paper width, DPI, margins, dots override, feed, cut, image mode, chunk size/delay, TSPL flag, keep-connected), `base_font_size`, `output_mode`, `share_width_mm`, the four `doc_format_*`, report folder URI/name/kind, `last_new_item_unit_id`, `auto_delete_last_run_at`, `backup_last_at`, the four PIN lock-out counters, `pin_recovery_offer_shown`, `fatura_warning_shown`, `setup_done`, `price_check_enabled`, `show_cash_received`, `license_state` |
| **Device-bound** | no | no | `license_code` (as today) |

- The number prefix and device name already live in `local_state`.
- A joining device keeps its own device-scope rows; where it has none, it
  takes the Hub's values once as defaults (paper width, formats).
- Open choices: `app_language` (Q9), `base_font_size`, `doc_format_*`,
  `show_cash_received` could be argued either way; the defaults above are
  "what depends on the hardware in front of this cashier is the device's".
- The shop PIN is shop-scope on purpose: the Owner's PIN must open things on
  every device. Its lock-out counters are device-scope (as
  `user_pin_guards` already is).

### 6.5 Unique constraints across devices

The first row to **reach the Hub** keeps a unique value; the Hub repairs the
later one and sends the repaired row back to its origin.

| Constraint | What happens to the later row | Then |
|---|---|---|
| **Same product name** (normalized; not unique in the database, but the duplicate guard's meaning). Common: two cashiers both type "سكر" in type-to-sell. | Both rows exist (each device's lines point at its own). **Auto-merge** by the existing `ProductMergeRepository` rules when it is unambiguous: same kind, unit, currency **and equal price**, and the newcomer has no card stock. The older product is kept, the newcomer deactivated; audit `SYNC_AUTO_MERGE`. | Otherwise both stay active and a review item opens the existing "Merge duplicates" screen with the two prices. |
| **Barcode** (`idx_products_barcode`, `idx_packages_barcode`, the four cross-table triggers) | Applied with `barcode = NULL`. | Same normalized name → the auto-merge above (the survivor already has the barcode: the right outcome for "both scanned the same new packet"). Different names → review item "barcode 869… is on X and was also given to Y". |
| **Product short code** (`idx_products_code`) | Applied with `code = NULL`. | Review item. |
| **Package of a product** (`UNIQUE (product_id, unit_id)`) | Not inserted: the Hub answers `replaced_by(existing uuid)`; the client re-points its lines' `package_id` and drops its row. Columns merge into the existing row. | Silent unless a price differed (then a review item). |
| **Customer phone**, **account number** (indexes, not unique) | Both rows stay. | Review item "same phone on two customers". Merging customers is a new feature (the ledger's `customer_id` is frozen): deactivate one, move its accounts and special prices, and move its balance with two ADJUSTMENT entries. Proposed for 1.4c (Q12). |
| **Recurring expense, same month** (`idx_expenses_recurring`) | Applied without its recurring link. | Review item "rent recorded twice for 2026-12" — it may be a real double payment, so nothing is dropped. |
| **Card code** (`product_id, code_hash`) | Cannot happen: loading is Hub-only. | |
| **Receipt / invoice / return number** | Cannot happen (§7). | |
| **One reversal per entry**, **one open shift per user per device**, **one primary owner** | Cannot happen (lease; per device; the owner comes with the snapshot). | |

### 6.6 The review list and the quarantine

- **Review item** (`review_items`, synced, so the Owner can answer on any
  device): kind, the two rows, the two values, who and when, a suggested
  answer. Answered = kept as history. Kinds: duplicate product / barcode /
  code / customer / account, lost price / cost / credit-limit / rate /
  permission conflict, credit limit exceeded offline, double renewal, edit of
  a deleted row, late sale in an archived year, clock-uncertain edit, frozen
  code lease, rejected row.
- **Quarantine** (`sync_rejects`, Hub-local): a row the Hub could not apply
  at all (a CHECK the client's older app did not know, a required parent
  missing) is stored whole as JSON with the reason, never dropped, and shown
  as a review item with "Apply again" / "Discard". Documents (sales,
  payments, returns) are never quarantined: the Hub always finds a way to
  store a sale (a missing optional parent becomes NULL).

### 6.7 Account renewal dates

Two devices renew the same account offline. Both sales stand (the customer
paid twice). Each wrote "next due = +30 days" from the same starting date,
so a plain merge would give one month for two payments. Rule: when the Hub
applies a renewal invoice whose stored `prev_next_due_at` equals that of
another renewal it already holds for the account, it extends the account
from the later date (`next_due + renewal_days`), keeps both invoices'
"previous" snapshots consistent for a later void, and files a review item
"renewed twice (Counter 2, Hub) — now due 1 Mar".

---

## 7. Numbers

### 7.1 What the shop sees

Every device has its own series for invoices, returns, receipts and shifts:
`123` on the Hub (no prefix — its numbers look as they always did), `B-123`
on Counter 2, `C-123` on the tablet. Numbers never depend on the network,
never clash, and are never reused.

Rules, enforced by the Hub (the `devices` table):
- in a paired shop every client **must** have a prefix; the Hub may keep
  none; the Hub suggests the next free letter at pairing;
- a prefix ever used by a device is never given to another device (except
  the explicit "replace this device", §2.5);
- a device's counters never restart, also when its prefix changes — so
  (prefix, number) is unique for good.

### 7.2 What the database stores (G1, G13)

`invoice_no` is `UNIQUE` inline; SQLite cannot drop that without rebuilding
`invoices` — a table with 50,000 rows and four child tables, where the safe
procedure needs foreign keys switched off outside the upgrade transaction.
That is the riskiest migration this project could write. Instead:

```
 invoice_no (internal, unique in the shop) = device_no × 1,000,000,000 + series_no
 series_no  (what is printed)              = 1, 2, 3 … per device
 device_no  = 0 for the first Hub → its numbers are exactly today's numbers
```

- `counters.value` of a client starts at `device_no × 10⁹` and
  `counters.block_end` = `device_no × 10⁹ + 999,999,999` — the very purpose
  `block_end` was added for in schema 13. `CounterRepository.next` needs no
  change.
- The same for `return_no`, `receipt_no`, `shift_no`.
- The insert stamp becomes `series_no = NEW.invoice_no % 1000000000`.
- **One function shows a number**: `documentNumber` /
  `documentFileNumber` already are the only places that build one; they
  take `series_no`. The snapshot columns (`debt_transactions.invoice_no`,
  `voucher_codes.sold_invoice_no`, `invoice_returns.invoice_no`) keep
  storing the internal number and are shown through the same function
  (`% 10⁹`). On device 0 nothing changes, character for character.
- The archive's "search by number" searches `series_no` (a new index
  `idx_invoices_series`) and lists every device's match.
- The trial's "30 invoices" count is taken relative to the counter's base,
  and re-based when a device joins.

### 7.3 Z-reports

A shift belongs to the device that opened it (`opened_device_id`, one open
shift per user per device — already the schema). Every row it counts was
written on that device or under a lease by that device's user, so **a shift
can be opened, counted and closed entirely offline**, and its Z-report is
complete on its own device. The Hub's shift list shows all devices' shifts
as they sync; "over/short by user" sums them. A shift is closed on its own
device (closing it from another device is not in 1.4); a manager can file an
ADJUSTMENT against a closed shift from anywhere (append-only).

---

## 8. Card codes — never sold twice

### 8.1 The rule

**A code has exactly one owner at any moment: the Hub's pool, or one
device.** Only the owner can sell it. Ownership moves only by an explicit
two-step hand-over, never by a clock.

### 8.2 Hub-only allocation vs leased blocks

| | Hub-only (ask the Hub at each sale) | **Leased blocks (chosen)** |
|---|---|---|
| Sold twice? | No | No |
| Sells offline? | **No** — a card shop stops when the Hub sleeps | Yes, until the device's block is empty |
| Save is one tap, instant? | A network round trip in the sale transaction | Yes — local, as today |
| Stock stranded on a lost phone | None | The lost phone's block (small; §8.4) |

### 8.3 How a lease works

```
 HUB pool (reserved_device_id NULL)          Counter 2
   │  top-up at every sync when Counter 2 has fewer than half its target
   │── LEASE {product, codes: [uuid, plaintext…]} ─────►  encrypts each with ITS
   │   Hub sets reserved_device_id = Counter 2            OWN key, stores them
   │   in the same transaction                            in local `leased_codes`
   │◄── ack ─────────────────────────────────────────────
   │                                                      sells from `leased_codes`
   │◄── code row SOLD (invoice, snapshots) ──────────────  (same invoice transaction
   │   Hub checks: sender owns the code                     as today)
```

- **Target per device and product**: twice that device's best day of the
  last 14, at least 3, at most 50; earliest expiry first. The Owner can also
  hand over a number by hand ("give Counter 2 twenty").
- **Low shop stock**: the pool is shared in proportion to recent sales; the
  sale screen says "3 on this device · 9 in the shop".
- **Empty lease, Hub away**: the sale of that card is refused with "no cards
  on this device — connect to the Hub" (`InsufficientCodeStockException`
  already rolls the sale back).
- **G6 fix**: on a client, a sale takes only `reserved_device_id = this
  device`; `NULL` means "the Hub's pool" and is sellable on the Hub alone.
- **Void / return of a card sale** puts the code back into the *same
  device's* lease (or voids it), as `changeStatusIn` does today.

### 8.4 Giving a lease back; lost devices

- **Return of unused codes** (the owner pulls stock back, or a device is
  unpaired in order): the device first deletes its own copies and marks them
  released, then tells the Hub; only then does the Hub put them back in the
  pool. If the message is lost, the codes stay "with Counter 2" until it
  says so again — safe.
- **A lease is never taken back by a timer.** A phone whose clock stands
  still could otherwise sell a code the Hub had already handed to someone
  else. (Q6 offers a softer policy.)
- **Revoked or lost device**: its codes are frozen ("with a lost device").
  The Owner decides per device: **write off as VOID** (the safe default) or
  **return to stock** behind a warning — "if that phone still sells them,
  they will be sold twice" — PIN, audited.

### 8.5 Keys (G7) — clients never hold the shop's code key

- The Hub's `code_cipher` and `code_hash` are copied to every client as
  opaque bytes. Without the Hub's key (Android Keystore) they are worthless:
  AES-256-GCM, and the hash is keyed precisely so that a copied database
  cannot be brute-forced.
- A leased code travels as plaintext **inside the encrypted channel** and is
  re-encrypted at once with the client's own key. A stolen client therefore
  exposes its own lease and nothing else.
- Because the rows are everywhere, a promoted Hub has every code's latest
  status; it only needs the key, from any backup (§1.5).
- Hub-only, since they need the key: **loading codes** (the duplicate check
  is the keyed hash), **"was this card sold?"** lookup across the shop, and
  revealing a code sold on another device. A client asks the Hub for the
  last two over the channel (permission + audit on the Hub).

---

## 9. Debts and credit limits

### 9.1 Balances

A balance is `SUM(amount_base_minor × direction)` and is never stored. Entries
are append-only and found by uuid, so entries from five devices add up to the
same balance on every device, in any arrival order. This is the part of
Souqi that was already built for sync.

What a paper printed (`prev_balance_base_minor`, `new_balance_base_minor`,
a receipt's `balance_before_base_minor`) is the balance **as that device
knew it** — a snapshot of a document, as the schema already defines it. A
receipt printed offline can therefore show a balance that another device's
sale has since changed; reprints say the same as the original. The statement
is always computed fresh.

FIFO ageing sorts by date, then local id; two entries of one customer in the
same millisecond from two devices could tie differently on two devices. The
tie-break becomes (date, origin device number, origin sequence) so every
device ages identically.

### 9.2 Credit limit while offline

Risk: a customer with 100,000 of credit left buys on credit at three offline
counters — up to three times the limit.

Policy = one shop setting, `credit_offline_rule`:

| Value | Behaviour | |
|---|---|---|
| `WARN` | The limit is checked against the balance this device knows; the payment sheet shows "balance as of 14:02 — this phone is offline". | **Recommended default** |
| `STRICT` | When the last sync is older than N minutes (default 60), a sale on credit to a customer **with a limit** needs the override (manager PIN), logged `CREDIT_LIMIT_OVERRIDE` as today. | |
| `FORBID` | No credit sale to a customer with a limit while offline. | |

In every case: when the Hub applies a sale that takes a balance over its
limit, the sale stands (it happened), and the Owner gets a review item
"limit exceeded offline: Ahmad, by 40,000, Counter 2 + tablet" plus an audit
line. Cash sales and one-tap Save are not touched by any of this.

### 9.3 Reversals across devices

By §6.3: an entry not yet synced is reversed on its own device; a synced one
under a lease. The unique index "one reversal per entry" can therefore never
be hit by two devices. A RETURN entry still cannot be reversed on its own, as
today.

---

## 10. Users, PINs, permissions, shifts

- **Users and roles sync** (MUTABLE). Managing them needs the same
  permission as today, on any device; the change reaches online devices in
  about a second.
- **Deactivation and removal are biased to safety**: if either side of a
  merge says "inactive" or "removed", the result is inactive. When such a
  change arrives, that user's session on the device locks **at once**.
  An offline device learns it at its next sync — a risk the owner should
  know (it is bounded by the seat grant, §11.3).
- **PINs**: the salted hash syncs, so a user signs in with the same PIN on
  every device; a PIN changed on one device and on another while offline →
  the newer wins (hash + salt as one group). The **primary Owner's PIN is
  the shop PIN** (shop-scope settings rows, with its recovery code and the
  developer's reset), so it too works everywhere. The developer's PIN reset
  code is per device (signed for one request code), as today; the new PIN it
  sets then syncs.
- **Lock-outs stay per device** (`user_pin_guards`, the settings counters):
  wrong attempts on Counter 2 do not lock the user on the Hub. An attacker
  with N devices gets N × the attempts; accepted.
- **Permissions** are checked on the device, against its copy of the role.
  `MANAGER_OVERRIDE` works offline because the manager's hash is local.
  A role's `permissions` list merges as one value; a lost conflict is a
  review item.
- **The same user on two devices at once: allowed.** The schema already says
  "one open shift per user per device". Each device has its own drawer and
  its own shift; "By user" reports sum both. The sign-in screen shows a
  note: "also has a shift open on Counter 2 since 09:12" (from synced
  shifts — information, not a block). A stricter "one device per user" can
  only ever be a warning, because offline devices cannot know (Q11).
- **Who did it** travels: `created_by_user_id` / `updated_by_user_id` are
  references to `users` and are translated like any other; the name
  snapshots (`cashier_name`, `user_name`) are plain text.
- **The audit log** is append-only and syncs; its filter gains "device".

---

## 11. Licensing

### 11.1 What stays

One activation code per device, signed for that device's request code
(`deviceHashOf`). The app still holds only the public key. `license_code`
stays device-bound. Nothing about 1.0–1.3 codes changes; their vectors stay
pinned.

### 11.2 What is added: activation payload version 2

```
 version 1 fields (unchanged)                 + new in version 2
 kind, version, device, license id,             shop id      u32  (the developer's number
 features, issued, expires, shop name                              for this shop)
                                                max devices  u8   (1 = no pairing)
 new feature bit 16: "sync"
```

- Key generator: `souqi_keygen issue … --shop-id 1042 --devices 3`, once per
  request code, same shop id and count on each. **Every** code of a shop
  carries the count, so any licensed device can be made the Hub or promoted
  without a new code.
- A version-2 code is issued only for 1.4+ installs (1.3.0 rejects it with
  `UnsupportedLicenseVersion`, as designed). A new vectors file; the 1.3
  file is pinned as `license_vectors_1_3.json` in both projects.

### 11.3 How the Hub counts and limits

At pairing and at every `HELLO` the client presents its activation code. The
Hub checks: the developer's signature; the same `shop id`; not expired by
the Hub's guarded clock; the `sync` bit. Then:

```
 active devices (not revoked, Hub included)  ≤  max devices of the HUB's own code
```

- Over the limit → "this shop's license covers 3 devices"; revoke one or get
  new codes.
- The Hub answers every `HELLO` with a **seat grant**: "device D belongs to
  shop S, epoch E, until shop time T + 30 days". A paired client that has no
  valid grant (revoked, or away from the Hub for more than 30 days of
  guarded time) is treated like an expired license: it reads, exports and
  backs up everything, and does not sell. This is what makes revoking a
  stolen phone mean something although it is offline. (Q13: 30 days.)
- Feature masks stay per device. At pairing the Hub warns when the client's
  code lacks a feature the Hub has ("Counter 2 cannot open Debts"). Data of
  a feature a device lacks is still synced and stored; it is only not shown
  — the existing rule.
- The shop name on papers remains the license's; codes of one shop are
  issued with the same name, and a mismatch is shown at pairing.

### 11.4 Trial

- A **trial Hub** (7 days / 30 invoices) may pair **one** client, so sync
  can be tried before buying. When the trial ends, pairing new devices
  stops; sync of existing ones continues (data is never held back for a
  license reason).
- A **trial client** may join a licensed Hub when a seat is free; its own
  trial runs on (its own 7 days, its own invoices).
- An **unlicensed** device keeps syncing in both directions and keeps not
  selling. An unlicensed Hub still serves its clients.

---

## 12. Backup, daily report, daily summary, archive

### 12.1 Who runs what

| Job | Runs on | Notes |
|---|---|---|
| Daily backup (`.souqi`) | **Hub** | Carries the code key. Also offered on ONE client as a second copy (Q14) — cheap insurance against a lost Hub. |
| Manual backup | Any device | A client's file is marked "copy of <shop> from Counter 2, as of its last sync 14:02". |
| Daily debt report, daily summary | **Hub** | Each says which devices had not synced since when: "Counter 2: last synced 14:02 — its later sales are not in this report." |
| Retention sweep, delete one / a range | **Hub** | Tombstones flow to the clients, which delete with the triggers paused. |
| Archive a year | **Hub** | §12.4. |
| Restore | **Hub**, or an unpaired device | §12.2. |
| `compactIfDue`, housekeeping | Every device, by its role (§4.7) | |

The switches of these jobs are shop settings; a client simply does not
schedule them. On a promotion the new Hub takes them over and asks for its
own report folder (the folder grant is per device).

### 12.2 Restore in a paired shop

- **On a client**: refused while paired ("unpair first"). An unpaired phone
  that restores a shop backup is a standalone copy — and can then be made
  the Hub: the disaster path when no client survived.
- **On the Hub**: first the check of §1.5 — "Counter 2 synced at 14:02
  today; this backup is from yesterday 22:00. Take the data from Counter 2
  instead?" If the owner restores anyway: the **epoch goes up**, and every
  client **reconciles** (§4.6) at its next contact: every document the
  clients hold that the restored Hub lacks comes back (clients hold copies
  of each other's sales too); catalog rows take the higher version.
  Net effect: a Hub restore loses only what no client ever saw.
- Card codes after a Hub restore: statuses come back with the reconcile
  before the Hub sells or leases any code (the same guard as §1.5), so a
  code sold after the backup is not offered again.
- Schema 14's new ids: a backup from 1.3.0 gets new row ids when it is
  migrated. That is harmless — a restore is a new epoch in any case.

### 12.3 Tombstones and deletes

- Ordinary deletes (one invoice, a range, retention) leave tombstones; the
  Hub keeps them as long as its log (§4.7). A tombstone is ~39 bytes after
  schema 14 (~163 today): 50,000 of them are 1.9 MB instead of 7.8 MB.
- A client applies a tombstone with the triggers paused and never deletes a
  row that still has an unsent change — that row is pushed, and the Hub
  decides (§6.2).
- Cascade children still leave no tombstone (`cascadeParents`); each device
  cascades itself.

### 12.4 Archive a year

`removeChunk` already deletes paused, on purpose: "what tells another device
that the period is gone is the `archive_runs` row and the `archived_days`".
So:

```
 HUB: export → verify → archive_runs row → remove in chunks → completed_at
        │  (archive_runs and archived_days sync as HUB_ONLY rows)
        ▼
 CLIENT, on receiving a COMPLETED run: removes its own invoices of that
 period in chunks through the same HousekeepingController, paused, WITHOUT
 adding to archived_days (those sums came from the Hub) — and never an
 invoice it has not pushed yet.
```

- The invariant of `year_archive_test.dart` — statistics read the same
  before, during and after — must hold **on every device**. A client keeps
  both the live invoices and the Hub's `archived_days` until the run is
  completed; while a run is incomplete it ignores that run's
  `archived_days` (they would double-count). This needs its own test.
- **Before archiving**, the Hub lists devices that have not synced since
  the end of that year: "Counter 3 last synced 28 Dec — it may still hold
  sales of 2026. Archive anyway?"
- **A late sale** dated inside an archived year (a device offline over the
  new year, or one with a wrong clock) is stored live on the Hub — it is in
  no archive file — counted by the statistics as any live row, and filed as
  a review item.
- The `.souqi-archive` file lives where the Hub put it; clients open it
  through the file picker as today.

---

## 13. App version skew

`HELLO` carries: app version, **schema version**, protocol version (major.minor),
payload format.

| Hub | Client | Result |
|---|---|---|
| same schema, any app build | | Sync. |
| newer schema | older | The client is told "Update Souqi on this device (the Hub has 1.5.0)". It keeps selling; its outbox waits. After it updates, its own database migrates and the push goes on. |
| older schema | newer | The Hub refuses: "Update the Hub first". Same: nothing lost, sync waits. |
| different protocol major | | Refused with the same two messages. |

- Rows travel column for column, so **equal schema is the rule**; no
  per-version converters are written. The cost is that sync pauses during an
  upgrade — never that data is lost.
- **Upgrade order**: any; recommended Hub first, then clients, on the same
  day. The device list shows each device's version and marks stragglers.
- **Minimum**: 1.4.0 / schema 14 is the first version that can pair. A
  `min_app_version` shop setting lets the Hub refuse builds older than a
  known-bad one.
- **Optional (1.4d)**: the Hub offers its own APK to an out-of-date client
  over the LAN ("Install 1.5.0 from the Hub"). In a country where the
  developer's build travels by WhatsApp and USB this removes the main cause
  of version skew. Android checks the signature itself; it needs the
  "install unknown apps" permission, so it is the owner's call (Q17).

---

## 14. Storage: TEXT or compact ids — decided by measurement

### 14.1 The measurement

Synthetic database shaped like `invoices` + `invoice_items` (the real column
sets and indexes), 50,000 sales × 3 lines = 200,000 rows, one change-log line
per row, page size 4096, desktop SSD, SQLite 3.54 through `node:sqlite`.

| Identity | File | Sync overhead per sale | uuid indexes | change_log | 50,000 tombstones | Bulk insert | Deflated file |
|---|---|---|---|---|---|---|---|
| none (schema 12 shape) | 32.1 MB | — | — | — | — | 1.0 s | 6.8 MB |
| **TEXT uuid + TEXT device (today)** | **78.3 MB** | **970 B** | 9.5 MB | 20.1 MB | 7.8 MB | 4.3–6.2 s | 21.9 MB |
| BLOB(16) random + device number | 50.0 MB | 375 B | 5.3 MB | 7.1 MB | 1.9 MB | 3.3–3.9 s | 17.6 MB |
| **BLOB(16) time-ordered + device number** | **50.1 MB** | **378 B** | 5.4 MB | 7.1 MB | 1.9 MB | **1.9 s** | **14.4 MB** |
| (origin, sequence) integer pair | 42.7 MB | 223 B | 2.7 MB | 4.7 MB | 1.2 MB | 1.7 s | 10.5 MB |

Looking a row up by its id (what applying a pulled row does): 34–39 µs in
every variant — no difference.

This agrees with what was measured on the real schema on 2026-12-05
(~1,210 bytes per sale with the groundwork against ~470 without; deleting
50,000 invoices 5.9 s against 2.4 s).

### 14.2 Recommendation

**Change it now, in schema 14, before any device is paired:**

1. **`uuid` → 16-byte BLOB, time-ordered**: 6 bytes of time (42 bits of
   milliseconds, 7 bits a byte) + 10 random bytes (80 bits). Made in pure
   SQL on SQLite 3.9:
   `CAST(char((t>>35)&127, (t>>28)&127, (t>>21)&127, (t>>14)&127, (t>>7)&127, t&127) AS BLOB) || randomblob(10)`.
   New rows land at the end of the index instead of all over it: half the
   insert time of random ids and a file that compresses better (both
   measured). It should also mean fewer dirty index pages per sale on a
   phone — an inference from the layout, to be measured in 1.4a.
2. **`device_id` → the device number** (0, 1, 2 …; assigned by the Hub,
   unique in the shop, the same number that makes the document numbers of
   §7). One byte instead of 37.
3. **`change_log`**: table as a small number, uuid as BLOB, op as a number,
   device as a number, plus `cols`. ~36 bytes a line instead of ~100.
4. **`deleted_rows`**: the same, `WITHOUT ROWID`, plus `natural_key`.

Saved at 50,000 sales: **28 MB of 78 MB**; 61 % of the sync overhead; a
snapshot one third smaller on the wire.

Why not the integer pair, which is smaller still: its uniqueness depends on
device numbers being right forever. A Hub restored from an old backup would
hand out (0, 50001) a second time for a different sale, and the two would
silently be "the same row" on every device. A random id cannot collide
whatever goes wrong — worth 150 bytes a sale.

### 14.3 The migration (schema 13 → 14)

- No other device has ever seen a 1.3.0 uuid (there is no networking), so
  the ids can simply be **made anew**: per table, drop the uuid index, one
  `UPDATE … SET uuid = <time-ordered blob from created_at>, device_id = 0`,
  recreate the index. A handful of statements; no row passes through Dart.
- `change_log` and `deleted_rows` are emptied and recreated (the floor
  counter moves up: nobody had read them).
- The columns keep their names and their declared type (`TEXT`): SQLite
  stores a BLOB in a TEXT column as a BLOB, and a column type cannot be
  changed on 3.9. The comment in `SyncSchema` says so. (The alternative —
  new columns and dead old ones on 29 tables — costs a byte a row forever.)
- `trg_debt_identity_frozen` is dropped and recreated around the update
  (it rightly refuses a uuid change at any other time).
- All sync triggers are recreated anyway: new uuid expression, shop-time
  stamps (§5), `cols` mask (§6.2), FK-clear rule (§4.2).
- The usual migration test: a populated version-13 database upgrades with no
  row lost and equals a fresh install; plus timing at 50,000 invoices.

---

## 15. UI

Everything below exists only on a paired device, or under Settings → Devices
& sync for the Owner. A standalone shop sees one new settings tile.

### 15.1 Pairing

```
 HUB                                     NEW DEVICE
 ┌───────────────────────────┐           ┌───────────────────────────┐
 │ Add a device        2:00  │           │ Join a shop               │
 │   ▓▓▓▓▓▓▓▓▓▓▓▓▓           │           │  ┌─────────────────────┐  │
 │   ▓▓ QR ▓▓▓▓▓▓▓           │           │  │      camera         │  │
 │   ▓▓▓▓▓▓▓▓▓▓▓▓▓           │           │  └─────────────────────┘  │
 │ Scan this from the new    │           │ No camera? Type the code  │
 │ phone: Settings → Join    │           └───────────────────────────┘
 │ Seats: 2 of 3 used        │           ┌───────────────────────────┐
 └───────────────────────────┘           │ Join "Al-Noor Market"?    │
 ┌───────────────────────────┐           │ 51,204 invoices · 43 MB   │
 │ "Samsung A14" wants to    │           │ This phone's own data     │
 │ join.  Name [Counter 2 ]  │           │ (12 invoices) is replaced.│
 │        Prefix [B]         │           │ A backup is saved first.  │
 │   [Refuse]     [Allow]    │           │   [Cancel]      [Join]    │
 └───────────────────────────┘           └───────────────────────────┘
                                          Copying…  ███████░░  71 %
```

### 15.2 The status indicator — on every screen

One small chip, drawn once at `MaterialApp.builder` level (where the demo
banner sits), so no screen has to know about it:

| Chip | Meaning |
|---|---|
| ● green, "Synced" | Connected, nothing waiting. |
| ◐ turning | Sending / receiving. |
| ● amber, "Offline · 12" | Hub not reachable; 12 changes waiting. Selling goes on. |
| ● red, "Needs attention" | Removed from the shop / update needed / seat expiring / clock problem. |
| Hub only: "Hub · 3 of 4" | Devices connected. |

Tap → the sync sheet: last synced ("2 minutes ago", and the time), what is
waiting (12 sales, 1 payment), the Hub's name and address, "Sync now",
"Find the Hub", "Diagnostics". The chip never blocks a touch and is not on
printed or shared papers.

### 15.3 Devices & sync (Owner)

- **Device list**: name, prefix, role, last seen, app version, license state
  and seat, waiting changes, cards held. Actions: rename, change prefix,
  give / take back cards, revoke, replace, move the Hub here.
- **Needs review (n)**: the list of §6.6, also as a home card while it is
  not empty. Each item: what, where, when, the two values, the suggested
  answer, one tap to accept it.
- **This device**: role, shop, address and port, "Make this device the Hub",
  "Leave the shop", "Promote" (Owner PIN + a typed confirmation).
- **Diagnostics**: can I see the Hub? which step of §2.1 found it? round
  trip time, AP isolation hint, battery-killer hint, clock difference.

All new screens and dialogs join the existing matrices: three languages,
RTL, 360 × 640 at font 1.3, dialogs-close test.

---

## 16. Failure modes and testing

### 16.1 Failure modes

| Failure | Outcome by design |
|---|---|
| Connection drops mid-batch | The Hub's transaction either committed (cursor moved with it) or not. The retry is idempotent. |
| Acknowledgement lost | The client resends; the Hub answers "already applied". |
| App killed while applying a pull | Rows + cursor are one transaction. |
| App killed during the snapshot swap | `RestoreJournal.recover()` at the next start. |
| Duplicated / reordered / corrupted frame | AEAD fails → session closed → retry. |
| Phone date wrong | §5: shop time; order from the Hub. |
| Two devices, same new product / barcode / customer | §6.5. |
| Two devices correct the same invoice | Impossible (§6.3). |
| Same card on two devices | Impossible (§8). |
| Hub off for a week | Clients sell; outboxes grow; one sync later all is there. |
| Client off for four months | Push outbox, then reconcile or snapshot (§4.7). |
| Hub lost | Promote a client (§1.5). |
| Hub restored from an old backup | New epoch + reconcile (§12.2). |
| Two Hubs (split brain) | Higher epoch wins at first contact; the other reconciles as a client; codes guarded (§1.5). |
| Client stolen | Revoke: no sync, no sale after the grant ends, lease frozen. Its local data is as protected as any phone's today. |
| Router blocks device-to-device traffic | Diagnostics names it; use the Hub's hotspot. |
| Disk full on the Hub | The batch transaction fails → nothing acknowledged → clients keep everything. |
| Different app versions | §13. |

### 16.2 The in-process simulator

```
 test process
 ┌────────────┐  ┌────────────┐  ┌────────────┐
 │ device A   │  │ device B   │  │ device C   │   N real AppDatabase instances
 │ db + engine│  │ db + engine│  │ db + engine│   (sqflite_common_ffi, in memory),
 └─────┬──────┘  └─────┬──────┘  └─────┬──────┘   the REAL repositories and triggers
       └───────── FakeNetwork ─────────┘
        seeded: drop, duplicate, reorder, delay, cut mid-frame, flip a byte,
        partition, heal; per-device clock skew; crash-and-restart at named points
```

- The engine talks to a `SyncTransport` interface; the real one is a socket,
  the fake one is an in-memory pipe with faults. Noise runs for real over
  the fake pipe in a subset of the tests (and against the published vectors
  on its own).
- Devices act through the real repositories (`InvoiceRepository.save`,
  `DebtRepository`, `saveReturn`, `voidInvoice`, product edits, user edits,
  shifts), so the simulator tests the app, not a model of it.
- Time is injected (`ShopClock`), so "four months offline" takes a
  millisecond.

**Invariants checked after every heal** (the acceptance of each phase):

1. Convergence: every device's shop data equals the Hub's, compared by id
   and content (local ids, local tables, device settings left out).
2. No document lost: every invoice / return / ledger entry / payment ever
   saved on any device exists on the Hub exactly once.
3. Ledger: every customer's balance is the same on every device and equals
   the sum of what was recorded.
4. Cards: every code is on at most one invoice line in the whole shop;
   pool + leases + sold + void = loaded.
5. Numbers: (prefix, series number) is unique per document kind.
6. Statistics: sales, tax, returns and profit of every period are equal on
   every device (and equal before / during / after a year archive).
7. Idempotency: running the whole exchange again changes no row and no
   version.
8. Frozen things stayed frozen: no ledger row and no closed shift row has a
   version above its original.

### 16.3 Chaos tests

Random programs: 2–6 devices, 200–2,000 random actions, random faults,
random partitions, random crashes, random clock skew up to years; then heal
and check the eight invariants. The seed is printed; a failing seed becomes a
permanent regression test. The long chaos runs carry the tag `slow` and are
run by `tool/run_slow_suite.ps1 -Part chaos` (at least 200 seeds before a
customer gets a version whose sync changed); one fixed seed of each kind runs
in the normal suite. Targeted cases beside the random ones: each row of the
table in §16.1, each row of §6.5, the fuzz of the frame parser, snapshot at
50,000 invoices (timing and lock time), reconcile after a restore, promotion
with an unreachable old Hub.

### 16.4 Acceptance on real phones (per phase; the full list at 1.4d)

Three phones at least (one Android 7–9, one mid-range, one tablet), a cheap
router, and a hotspot.

1. Pair by QR on a router; by typed code; on the Hub's hotspot; on a
   client's hotspot.
2. Join a 50,000-invoice shop: time it; sell on the Hub during the copy and
   feel no pause.
3. Sell on all three at once for ten minutes; totals on the Hub match the
   three Z-reports.
4. Pull the Hub's plug mid-sale-rush; sell 30 more on each client; plug it
   back; everything arrives; numbers `B-…`, `C-…` are without gaps.
5. Hub screen off for an hour: clients still sync (foreground service).
   Repeat with the vendor's battery saver on.
6. Flight-mode a client for a day, change the same product's price on it and
   on the Hub; reconnect; see the review item.
7. Set a client's date to 2030 and to 2020; sell; the Hub shows today.
8. Sell the same card product on two offline clients until both leases are
   empty; no code twice; the third sale is refused politely.
9. Void on the Hub an invoice made on a client while that client is
   offline; then try to return it on the client — refused.
10. Revoke a client; it cannot sync; after the grant ends it cannot sell;
    its data is still readable and can be backed up.
11. Kill the Hub for good; promote a client; re-pair the other; nothing
    sold is missing; import the code key from a backup.
12. Restore yesterday's backup on the Hub; clients bring today back.
13. Archive a year on the Hub; statistics equal on all three before and
    after.
14. Update only the Hub to the next version; clients say "update"; update
    them; their waiting sales arrive.
15. Print from two phones to the same Bluetooth printer while syncing.
16. A full day in a real shop with the indicator watched: never red without
    a reason the cashier can read.

---

## 17. Phased plan

Each phase is a release a shop can use, with its own tests and its own
"what to test on a real device" list. Nothing in a phase is visible to a
shop that does not pair.

| Phase | What ships | What a paired shop can do | Not yet | Risk |
|---|---|---|---|---|
| **1.4a — foundations, pairing, catalog down** | Schema 14 (§14, `devices`, settings scopes, `cols`, FK-clear rule, composed counters, shop time). Transport + Noise + framing. Discovery, pairing, device list, revoke. Snapshot join. **Pull only**: clients receive catalog, customers, users, settings from the Hub. Status chip. Simulator skeleton + invariants 1, 7. License payload v2 + keygen `--devices`. | One catalog, one price list, one user list on every device. Clients sell cash with the Hub's prices; their sales stay on the client. | Client sales are not pushed. On clients: no new products from type-to-sell (lines only), no price write-back, catalog read-only, no credit, no card stock, no shifts. | **Medium–High.** The migration touches every row of every shop (mitigated: pure SQL, migration test at 50,000, a backup before upgrade). Android background and NSD behaviour vary by vendor. First use of our own framing. |
| **1.4b — sales up to the Hub** | Push. APPEND documents: invoices, lines, expenses, cash movements, audit. Catalog edits from clients with column merge, unique rules, auto-merge, review list. Per-device numbers on paper. Hub statistics and reports across devices. Retention by role. Chaos tests, invariants 2, 5, 6. | Every device sells cash; the Hub sees everything; type-to-sell and price write-back work everywhere. Void / return on the **device that made the sale**. | Credit sales, payments, card stock and shifts on clients. Corrections from another device. | **High.** This is where conflicts live. Mitigated by the simulator: no merge rule ships without its chaos seed. |
| **1.4c — debts, cards, shifts, corrections** | Ledger sync, offline credit policy, FIFO tie-break. Code leases, key separation, Hub-only loading. Shifts and Z-reports per device, "By user" across devices. Correction leases (void / return / reversal anywhere). Customer merge. Renewal rule. Invariants 3, 4, 8. | The whole app on every device. | Moving / promoting the Hub, restore and archive in a paired shop (Hub must not be restored or archived while paired — the app says so). | **High** for cards (money) and leases; **Medium** for the ledger (append-only by construction). |
| **1.4d — hardening** | Move the Hub, promote, replace a device. Full reconcile. Restore and year archive in a paired shop. Version skew messages, optional APK hand-over. Diagnostics. Seat grants enforced. Field acceptance (§16.4). Spike: Windows Hub. | Survives every row of §16.1. | Windows Hub (own release). | **Medium.** Rare paths, hard to exercise by hand — which is exactly what the simulator is for. |

Order inside 1.4a (so that the dangerous part is tested longest): schema 14
and its migration test first; then the engine against the simulator with no
network at all; then transport; then Android (service, NSD); then UI.

Rough size, as a guide for planning only: 1.4a and 1.4b are each about the
size of 1.3.0; 1.4c somewhat larger; 1.4d smaller.

---

## 18. Open questions for the owner

Each has a recommended default; the design above assumes it. Answering "as
recommended" to all is a valid review.

| # | Question | Recommended default | Why it matters |
|---|---|---|---|
| Q1 | A phone that already has its own sales joins a shop. Replace its data (after an automatic backup), or merge both? | **Replace.** No merge in 1.4. | Merging two histories doubles the conflict rules; a second phone is normally new. |
| Q2 | When the Hub is lost, may a client be promoted from its own copy? | **Yes**, Owner PIN + typed confirmation; codes guarded until the old Hub is declared lost. | It is the difference between losing seconds and losing a day. |
| Q3 | May cashiers' devices create products and change prices (type-to-sell, price write-back) as today? | **Yes** from 1.4b, merged and reviewed. | "No" is simpler but removes how shops actually enter products. |
| Q4 | Correcting (void / return / reversal) a sale that is already synced needs the Hub to be reachable. Acceptable? | **Yes.** | The alternative allows two devices to void and return the same invoice. |
| Q5 | Card codes: leased blocks per device (sells offline) or Hub-only (never offline)? | **Leases**, target 2 × best day, 3–50 per product and device. | Card shops are the ones that most need a second counter. |
| Q6 | A lost phone's cards: frozen until you decide (write off, or return to stock with a warning)? Or returned automatically after N days? | **Frozen until you decide.** | Automatic return is the only way a code could ever be sold twice. |
| Q7 | Loading card codes, and "was this card sold?" across the shop: Hub only? | **Hub only** (a client can ask the Hub for a lookup). | They need the shop's code key, which clients must not hold. |
| Q8 | Credit sales while offline to a customer with a limit: warn, require a manager, or forbid? | **Warn**, with a review item when the Hub finds the limit exceeded. | Risk: up to (devices × remaining credit) for a few customers, against refusing real sales. |
| Q9 | Is the app language one per shop or one per device? Printer, paper width, output mode and document formats? | **Per device**, all of them. Invoice language stays per shop. | A Turkish cashier and an Arabic owner; a phone without a printer. |
| Q10 | Number prefixes: the Hub keeps plain numbers (`123`), clients must have a prefix (`B-123`)? | **Yes.** | Keeps every existing shop's numbers unchanged. |
| Q11 | One user signed in on two devices at once? | **Allowed**, with a note on the sign-in screen. | A hard block cannot work offline. |
| Q12 | Two customers with the same phone made on two devices: only flag them, or build "merge customers" (moves accounts; balance moved by two adjustment entries)? | **Build it in 1.4c**; flag only until then. | The ledger never lets an entry change its customer. |
| Q13 | A paired client that has not met the Hub for 30 days stops selling (keeps its data). 30 days? | **30 days**, warning from day 20. | It is what makes revoking a stolen phone effective. Too short hurts a shop whose Hub is being repaired. |
| Q14 | A second daily backup on one client? | **Offered, off by default; recommended on.** | The Hub and its backup folder are often the same phone. |
| Q15 | Licensing: every device has its own code AND each code carries "max devices" and a shop id (new payload version 2, keygen `--devices N --shop-id`)? Price per device or per pack is yours. | **Yes.** | Lets any licensed device be the Hub; no new code needed to promote. |
| Q16 | The release build gets the INTERNET permission (needed for Wi-Fi sockets even with no internet). The app only ever connects to private addresses. Acceptable, and how should About say it? | **Yes**, with one line in About: "Souqi talks only to the devices of your own shop." | The first permission change since "100 % offline". |
| Q17 | The Hub hands its own APK to out-of-date clients over Wi-Fi? | **Yes, in 1.4d**, Owner-only. | Needs the "install unknown apps" permission on clients. |
| Q18 | Trial: may a trial Hub pair one client? | **Yes, one.** | Lets a shop try sync before buying seats. |
| Q19 | Deleting invoices, retention, archive and restore: Hub only? | **Yes.** | They are destructive or need the whole shop. |
| Q20 | Minimum Android for a **Hub** (clients stay at the app's minimum)? | **Android 8+ recommended, not enforced**; the diagnostics screen decides per phone. | Old phones are the likeliest to kill a background service. |

---

## Appendix A — schema 14 at a glance

New local tables (never synced, never in a backup): `sync_state` (client:
Hub key, cursors, epoch, seat grant), `sync_peers` (Hub: per device key,
cursors, last seen, versions), `sync_rejects` (Hub quarantine),
`leased_codes` (a device's own copies of its leased codes),
`correction_leases` (Hub).

New synced tables: `devices` (uuid, device_no, name, prefix, role, app and
schema version, paired/revoked, license id, last seen), `review_items`.

Changed: `local_state` + `device_no`, `role`, `shop_id`, `epoch`,
`clock_offset_ms`; `change_log` and `deleted_rows` recreated compact
(+ `cols`, `natural_key`, `origin`); `uuid` / `device_id` contents (§14);
all sync triggers recreated; `idx_invoices_series`; counters gain bases for
clients at pairing. **No existing table is rebuilt; no row is dropped.**

## Appendix B — messages

`HELLO`, `HELLO_OK`, `REFUSED{reason}`, `PUSH`, `PUSH_ACK`, `PULL`, `ROWS`,
`NOTIFY`, `SNAPSHOT_BEGIN`, `SNAPSHOT_CHUNK`, `SNAPSHOT_END`,
`RECONCILE_DIGEST`, `RECONCILE_LIST`, `LEASE_CODES`, `RELEASE_CODES`,
`LEASE_REQ`, `LEASE_GRANT`, `LEASE_RELEASE`, `CODE_LOOKUP`, `CODE_REVEAL`,
`REKEY` (Hub move), `PING`, `BYE`.

## Appendix C — how the numbers in §3.1 and §14 were made

Two scripts, kept in `tool/bench/` (see its README for how to run them);
neither touches a project file or the app's database:
- §14: `tool/bench/uuid_storage_bench.mjs` — a Node script (`node:sqlite`)
  that builds the five variants with the real column sets and indexes of
  `invoices` / `invoice_items`, 50,000 sales of 3 lines, and reads sizes
  from `dbstat`.
- §3.1: `tool/bench/crypto_bench.dart` — a Dart VM script using the
  project's own `package:cryptography`.

Desktop figures. They rank the options reliably; absolute phone timings are
to be measured in 1.4a on the slowest supported phone, and the targets in
§4.4 are the acceptance criteria.
