# Porting "Items layout" (List / Table) from 1.0.3+4 into the main line

Status: **ported to main in 1.4.4.** A 1.0.3 shop that chose "Table" keeps
its table when it updates to 1.4.4 or later (test/data/items_layout_upgrade_test.dart).
The rest of this file is kept as the history of the port: what was brought
over, as planned.

What main did beyond the hotfix (1.4.4):

- **Turkish**: headers Ürün | Miktar | Fiyat | Tutar, Barlow measured and
  drawn, numbers in the paper's region format (1.250,50).
- **Return and void papers** (§8, the owner's decision: yes): the return
  (`ReturnView`) prints Item | Qty | Refund (it has no unit price) when the
  setting says Table; the voided invoice is `InvoiceView` with its stamp, so
  it follows too. `InvoiceItemsTable` takes `ItemsTableRow`s (name, code,
  `InvoiceLineText`) instead of `InvoiceItem`s for that.
- **A shop setting with `HubOnly`**: greyed on a counter, pinned to the shop
  scope in test/data/sync_foundation_14_test.dart; a simulator test
  (test/sync/sync_items_layout_test.dart) has the main device change it and
  the counter read it on its next sync.
- **The `PaperPair` fix** (last section below): a value is never broken
  inside a word or number any more — the label wraps into the room the value
  leaves, or the value takes a line of its own; every pair that fitted
  before is drawn exactly as before (pixel-compared in
  test/features/invoice_items_layout_test.dart).

Original status: built and released on the 1.0.x hotfix line only. This file
says what to bring over, so that a shop that chose "Table" on 1.0.3 keeps its
table when it updates to a main-line version.

## Where it came from

- Branch `hotfix/1.0.x`, started at tag `v1.0.2+3` (commit `7b8287b`, the
  commit 1.0.2+3 was released from). Never merged into main, and it must not
  be: the branch is 1.0.x code (schema 9, no Turkish, no sync).
- `7e7dbcc` — the feature and its tests. `822f3db` — version 1.0.3+4.
- See the whole change with
  `git diff v1.0.2+3 hotfix/1.0.x -- lib test README.md`.
- 1.0.3+4 has version code 4, below every main-line code (main is at 11), so
  the customer can install any later main version over it. Code 4 is also
  the code of 1.1.0+4: the two APKs are not upgrades of each other — never
  hand 1.1.0+4 to the 1.0.3 customer.

## The contract (keep it exactly)

| | |
|---|---|
| Settings key | `invoice_items_layout` (`SettingsKeys.invoiceItemsLayout`) |
| Values | `list` / `table`, lower case |
| Default | `list` — also when the row is missing |
| Anything else | read as `list` (`InvoiceItemsLayout.fromDb`) |
| Written | only when the owner changes it (the notifier writes changed keys only), so a shop that never touched it has no row |
| Schema | none — one row of the existing `settings` table |

Until main reads the key, a 1.0.3 shop that updates to main keeps the row
(nothing in main deletes unknown settings rows; a backup carries it too) but
prints the list again. Once a main version with this port is installed, its
table comes back without the owner doing anything. Say so in the release
notes of whichever main version the customer gets first.

## What to port

### 1. `lib/core/constants/settings_keys.dart`

- `static const invoiceItemsLayout = 'invoice_items_layout';` with the doc
  comment from the hotfix (it says the name and values are shared).
- `invoiceItemsLayout: 'list'` in `defaults`.
- **Scope: the shop's.** Do not put it in `printerKeys` or `deviceKeys`: what
  the invoice shows is a shop choice, like `show_unit` and
  `invoice_language`, and the table fits whatever paper each device has
  (it is planned for the printable width). Being in neither list already
  makes it shop scope (`SettingsKeys.scopeOf`); add it to the pinned
  examples in `test/data/sync_foundation_14_test.dart`
  (`(SettingsKeys.invoiceItemsLayout, SettingScope.shop)`) so nobody moves it
  by accident. Consequence: on a client the control is greyed (step 4).
  If the owner prefers it per device (a 58 mm counter printing a list while
  the main device prints a table), it goes in `deviceKeys` instead — that is
  a decision for the owner, not a default.

### 2. `lib/domain/models/invoice_settings.dart`

Copy from the hotfix:

- `enum InvoiceItemsLayout { list('list'), table('table') }` with `db` and
  `fromDb` (unknown → `list`).
- Field `itemsLayout` (default `InvoiceItemsLayout.list`), in `fromMap`,
  `toMap` and `copyWith`.

### 3. `lib/features/invoice/invoice_items_table.dart` (new file)

Copy the file from the hotfix as it is (`git show
7e7dbcc:lib/features/invoice/invoice_items_table.dart`). It has no 1.0.x
dependency beyond `InvoiceItem`, `InvoiceLineText` and
`InvoiceSettings.minFontSize`, which main has. What it does:

- `planItemsTable` shares the printable width out BEFORE drawing, measuring
  with `TextPainter` in the paper's own styles. In order: every number on one
  line at full size while the item column keeps 30 % of the width; else the
  number cells wrap between number and unit / currency (as few as possible);
  else the item column shrinks to its header and its widest word (at most
  half the table); else the numbers get smaller, not below
  `InvoiceSettings.minFontSize`; only past that may a long word of a name
  break at the end of its cell, and the numbers get as small as it takes.
  A number is never cut, clipped or broken.
- `InvoiceItemsTable` draws a Flutter `Table` (column order follows the
  ambient direction = the INVOICE language: Item at the right in Arabic) with
  Item | Qty | Price | Total; Price is left out when unit prices are hidden;
  the item code sits before the name when codes are shown; the texts are
  `describeInvoiceLine`'s own (unit with the quantity, money in the shop's
  format, cross-currency lines with their currencies).
- `_GridBorder` paints the lines as whole-dot rectangles with antialiasing
  off (frame, column lines, a double line under the header, a line between
  items) — thickness 2 dots, 3 from base font 28, like `PaperRule`.

On main, check only that the styles handed in are InvoiceView's `body` /
`bold`: main's carry `fontFamilyFor(language)` and
`fontFallbackFor(language)` (Barlow first for Turkish), and the measuring
must use exactly the styles the cells are drawn with.

### 4. `lib/features/invoice/invoice_view.dart`

Same three edits as the hotfix (main's file has the same structure there):

- `itemsOnly` parameter (draws only the items, in the same frame — for the
  small preview).
- Build the line texts once (`describeInvoiceLine` per item), then either
  `InvoiceItemsTable(...)` or the existing `_ItemBlock`s. List must stay
  pixel for pixel what it is today.
- After the table, a gap of the rule's height instead of the dashed rule
  (the table closes itself with its frame). List keeps its rule.

Thermal print (ESC/POS raster and TSPL), the shared PNG and the image PDF all
go through `InvoiceView`, so they follow without further change.

### 5. Settings screen (`invoice_settings_screen.dart`) and preview

- "Items layout" in the Content section, right after the base font size.
  On main put the `SegmentedButton<InvoiceItemsLayout>`
  (`ValueKey('invoice-items-layout')`) in the tile's **subtitle**, as
  wide as the tile — the reason main moved the language segments there:
  Turkish labels do not fit beside a title on a phone.
- Wrap it in `HubOnly` (a shop setting: greyed on a client with "Changed on
  the main device only").
- Under it the small preview: `InvoicePaperPreview(itemsOnly: true,
  maxWidth: 240)` of `buildSampleInvoice` at the real paper width
  (`ValueKey('invoice-items-layout-preview')`). Add the `itemsOnly`
  pass-through to `InvoicePaperPreview`.
- When the invoice goes out on A4 (`usesA4(settings, DocumentKind.invoice)`),
  add one hint line under the control: the setting is for the receipt
  printer; A4 invoices are always a table. (New ARB key, three languages.)

### 6. Strings (ARB, three languages)

| key | en | ar (as shipped in 1.0.3) | tr (proposal — have it checked) |
|---|---|---|---|
| `invoiceItemsLayoutLabel` | Items layout | شكل المنتجات بالفاتورة | Ürünlerin görünümü |
| `invoiceItemsLayoutList` | List | قائمة | Liste |
| `invoiceItemsLayoutTable` | Table | جدول | Tablo |
| `invoiceTableItem` | Item | الصنف | Ürün |
| `invoiceTableQty` | Qty | الكمية | Miktar |
| `invoiceTablePrice` | Price | السعر | Fiyat |
| `invoiceTableTotal` | Total | المجموع | Tutar |

Keep the Arabic exactly as shipped (the customer has seen it). Add them with
the collision-refusing script, then `flutter gen-l10n` and
`dart run tool/gen_translation_table.dart` (arb_parity_test fails when the
table is stale). The A4 hint of step 5 is an eighth key.

### 7. A4

Not relevant to the setting: `buildA4Invoice` (lib/features/a4/
a4_documents.dart) already prints a table (No | Item | Unit | Qty | Price |
Total) through `A4Kit.table`, and `usesA4` keeps A4 off the thermal pipeline.
Leave A4 alone; only the hint above.

### 8. Other papers — a decision for the owner

1.0.3 changes the INVOICE only. The return paper (`ReturnView`,
lib/features/returns/return_paper.dart) still lists its lines the old way;
receipts, statements, the shift report and card slips have no item lines.
Whether a return should follow the setting is for the owner to decide;
if yes, `InvoiceItemsTable` takes the return lines' `InvoiceLineText` as
they are.

## Tests to port

Copy `test/features/invoice_items_layout_test.dart` from the hotfix and
extend it for what main has:

- Load Barlow as well as Tajawal in `setUpAll` (Turkish papers draw Barlow
  first), and add Turkish to the language matrix: Item at the LEFT, Turkish
  headers, and the numbers in Turkish format (`1.250,50` when the region
  format is automatic) — set `RegionFormats` for the case and end with
  `tearDown(RegionFormats.reset)`.
- Keep the matrix: ar / en / tr × 58 mm (384 dots) and 80 mm (512 dots),
  custom widths (304, 448, 576, 640), a long name, a large quantity
  (12,345.5 kg) and a large price (98,765,432); the largest font on 58 mm
  with absurd amounts; ordinary amounts on 58 mm staying at full size and on
  one line. The checks: table exactly as wide as the printable width, column
  order by language, every text inside the table, no number broken or
  clipped, totals under the table.
- The outputs: solid table lines edge to edge in the 1-bit printer image,
  ESC/POS (`GS v 0`, width / 8) and TSPL (`SIZE`, `BITMAP`) jobs, share PNG
  width, PDF — and List drawing no such lines.
- The setting: key/values pinned, default list, unknown → list, no row
  written unless changed, read back after a restart.
- Settings screen: switching updates both previews and the row; in all three
  languages; the 360 × 640 / font 1.3 matrices (turkish_layout_test,
  layout_overflow_test); on a client the control is HubOnly
  (hub_only_layout_test).
- An upgrade test: a schema-9 database (what 1.0.3 writes) holding
  `invoice_items_layout = table` migrates to the current schema and the
  invoice still renders as a table.
- With a paired shop: the Hub changes the setting, a client's next sync
  prints a table (it is a shop setting).

Run the whole suite afterwards (`flutter test --concurrency=1`, ~2–2.5 h at
1.4.3, in the background with a log outside Temp).

## Seen while building it, not fixed in 1.0.3 (no other fixes on a hotfix)

`PaperPair` lets a long amount break inside the number on a narrow line: at
base font 40 on 80 mm, with amounts in the hundreds of millions, "Subtotal"
printed `417,985,72` / `1`. It is in the totals under the items, so List and
Table alike, and main has the same `PaperPair`. Worth a look when this is
ported (the `ConstrainedBox` gives the label 62 % of the line even when the
value then has no room).
