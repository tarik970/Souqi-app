# Souqi 2.0 — inventory, purchases, several stock locations (design)

Status: **approved (2026-12-19; "Owner's decisions" at the end). Phase 2.0a
is built (app 2.0.0+16, schema 15, protocol 8), phase 2.0b (app 2.0.1+17,
schema 15, protocol 9) and phase 2.0c (app 2.0.2+18, schema 15, protocol
10; 2.0.3+19 only mends, 2.0.4+20 adds "Void anyway", §8.3; 2.0.5+21 builds most of what was left
over), phase 2.0d (app 2.0.6+22, schema 17, protocol 13) and phase 2.0e (app
2.0.7+23, schema 18, protocol 14); what building them settled is in the last
six sections, and where the text disagrees with them they are right.** Scale
labels (§13.3) are not built.
Base of the design: app 1.4.7+15, schema 14, sync protocol 7. Read with
`docs/sync-design.md` ("sync §n" below) and `docs/cloud-design.md`
("cloud §n").

Goal: complete stock keeping for groceries, card shops and wholesalers, made
from the first day for several devices and for distributors' vans. A shop that
does not switch it on sees nothing new.

Words used below:

| Word | Meaning |
|---|---|
| **Location** | A place that holds goods: the shop floor, a warehouse, later a van. |
| **Movement** | One line "so much of this product came to / left this location". Written once, never changed. |
| **Stock** | The sum of the movements of a product at a location. Nobody types it into a field. |
| **Count** | "I counted 37 at 11:00." The only statement about stock that beats the sum (§6). |
| **On the way** | Goods sent from one location and not yet received at the other. |
| **Main device / counter** | As in 1.4 (sync-design says Hub / client). |
| **Base unit** | The product's own unit (piece, kg). Packages convert to it, as today. |

---

## 0. The design on one page

```
  purchase ──► +   ┌───────────────────────────────┐   ──► − sale
  return   ──► +   │  stock_movements              │   ──► − purchase return
  transfer in  ► + │  append-only, one row per     │   ──► − transfer out
  count    ──► ±   │  product and document line    │   ──► − damage, expiry, own use
                   └──────────────┬────────────────┘
                                  │ added up by the database itself
                                  ▼
              stock_levels / stock_costs  (this device's own, never synced,
                                           can be thrown away and rebuilt)
```

| # | Decision | Why |
|---|---|---|
| I1 | **Stock has its own ledger**, `stock_movements`, built like the debt ledger: never edited, never deleted, triggers refuse. | Invoices can be deleted and years archived; stock must not change when they go. §2 |
| I2 | **Every movement has a location**, also in a shop with one. "On the way" is a location too. | Requirement 1. No quantity is ever nowhere. §3 |
| I3 | **A count wins over every movement dated before it, also one that arrives later.** The main device writes the correction by itself. | It is what makes a stocktake right while a counter is offline. §6 |
| I4 | **One moving average cost per product for the whole shop**, changed only by purchases and by correcting the cost by hand. Every device works it out from the same rows in the same order. | Transfers never change a cost; all devices agree without sending costs around. §7 |
| I5 | **The average is kept in the product's own cost currency.** | A shop that buys in dollars keeps its cost in dollars when the lira moves, as since 1.2. §7.2 |
| I6 | **A sale keeps the cost it was saved with.** A purchase entered late changes the average, not yesterday's profit. | The rule since 1.2.0. The difference is shown, not hidden. §7.5 |
| I7 | **What we owe a supplier is kept per currency**, never converted. | A debt of 1,000 USD stays 1,000 USD. §8.4 |
| I8 | **Selling asks nobody.** Below zero = a quiet note. A location can forbid it; offline this is only as good as what the device knows. | Requirement 8; Save stays one tap. §9 |
| I9 | **Card codes keep their own stock** and are shown in the same lists. | A code is one thing with one owner; a quantity is not. §12 |
| I10 | **Three licence bits** (`inventory`, `purchases`, `multiLocation`), opt-in, off. | §14 |
| I11 | **A van is a location whose device belongs to a distributor.** Nothing else. | §16 |

**What this design does not give**, so nobody promises it:

- Two devices that cannot see each other can both sell the last piece. No
  offline system can prevent that. The app finds it afterwards and says so.
- Stock is only as good as the counts. Goods that are stolen, broken or
  given away without an entry show up at the next count, not before.
- Expiry dates are estimated per product, not followed packet by packet
  (§11.3).
- It is not bookkeeping: no double entry, no tax returns.

---

## 1. The requirements and where they are met

| # | Requirement | Where |
|---|---|---|
| 1 | Locations from day one | §3 |
| 2 | Stock = sum of append-only movements; offline; merges | §2, §5, §6 |
| 3 | Thousandths of the base unit, packages, integer money, multi-currency cost | §2.2, §7 |
| 4 | Suppliers, purchases, balances, payments, returns, papers | §8, §13 |
| 5 | Moving average across locations and devices, offline; profit uses it | §7 |
| 6 | Stocktake, full and partial, several devices, review | §6 |
| 7 | Low-stock alerts per location, reorder per supplier | §11 |
| 8 | Selling never waits; below zero | §9 |
| 9 | Transfers with send and receive | §10 |
| 10 | Existing shops: opening stock, optional use | §4 |
| 11 | Card codes | §12 |
| 12 | Permissions | §15 |
| — | Schema, migration, sync, performance, phases | §17, §5, §18, §19 |

---

## 2. The ledger

### 2.1 Why a table of its own

| | Add up the documents | One "quantity" field | **Own ledger (recommended)** |
|---|---|---|---|
| Two offline devices | Adds up | **The last one wins; sales are lost** | Adds up |
| Invoice deleted or year archived | **Stock jumps up** | Fine | Fine: the movement stays |
| "Why is it 37?" | Many tables to search | No answer | One list |
| Extra storage | None | None | About 160 bytes a line (measured, §18) |

The debt ledger has worked this way since phase 4d, also across devices.
Stock takes over its rules: rows are written once, a correction is a new row,
a deleted invoice only clears a link, the number of the paper stays as text.

### 2.2 What a movement says

| Field | Note |
|---|---|
| `type` | §2.3 |
| `moved_at` | When it happened, in shop time. Decides the order. `created_at` is when it was written |
| `location_id`, `product_id` | |
| `qty_thousandths` | Signed, in the **base unit**: 2 cartons of 12 sold = −24000 |
| `base_unit_name` | Snapshot, so a later change of unit is noticed |
| `counted_thousandths` | Only on a count: what was counted |
| `unit_cost_e6`, `cost_currency_code` | Only on a cost entry (§7) |
| `value_base_minor` | What it was worth in base currency at that moment, by the cost this device knew. NULL = cost unknown |
| `reason`, `note` | Damage, expired, own use, theft, other |
| `doc_no` + one link | Invoice, return, purchase, purchase return, transfer, stocktake; `reverses_id` |

Package lines use what exists: `base_qty_thousandths` on sales and returns,
`baseQuantityThousandths` and `returnedBaseQuantityThousandths` for the
conversion. No second implementation.

### 2.3 The types

| Type | Sign | Written by |
|---|---|---|
| `OPENING` | ± | The first count of a product at a location |
| `SALE`, `SALE_VOID`, `RETURN` | − + + | The sale, the void, the customer's return |
| `PURCHASE`, `PURCHASE_VOID`, `PURCHASE_RETURN` | + − − | §8 |
| `TRANSFER_OUT`, `TRANSFER_IN` | − + | §10 |
| `COUNT`, `COUNT_FIX` | ± | A count; the main device's correction to it (§6) |
| `WRITE_OFF` | − | Damage, expiry, theft, own use |
| `MERGE` | ± | "Merge duplicates" moves the stock to the kept product |
| `COST` | 0 | The cost was set by hand |
| `REVERSAL` | ± | Cancels a write-off |

The list is checked by a **trigger, not by a CHECK**. The debt ledger had to
be rebuilt twice because SQLite cannot change a CHECK.

### 2.4 Which products count

- Goods: yes. Services: no. Both can be changed per product
  (`products.track_stock`, empty = by kind). A shop that sells scratch cards
  as plain pieces switches it on for them.
- A product sold from code stock: never here (§12).
- A typed line that is not saved as a product: no movement.

### 2.5 Voids and returns

- **Void** = "this sale never happened". Its movement carries the **date of
  the sale**. If the shelf was counted in between, that count already saw the
  goods, and the rule of §6 keeps the count right.
- **Return** = "the goods came back today". It carries today's date and goes
  to the location the sale left, unless the seller picks another.
- On a return each line has "back on the shelf" (default) or "damaged". The
  second writes the return and a write-off, so the loss is visible.

### 2.6 The numbers on screen

`stock_levels` (per product and location: quantity, last count, last sale)
and `stock_costs` (per product: average cost) are tables of **this device
only**. A trigger adds every new movement to `stock_levels`, also one the
sync writes. They are never sent, never in a backup, and no screen can edit
them. A nightly check compares them with the sum and rebuilds what differs.

This is a step away from "a balance is never stored". The reason is the sale
screen: it needs the stock of a line at once. By adding up, the best seller
took 4 ms on a desktop, the cached number 0.1 ms (§18).

---

## 3. Locations

| Kind | How many | Note |
|---|---|---|
| `SHOP` | One, made when inventory is switched on | With one location the app never mentions locations |
| `WAREHOUSE` | Any number | Needs `multiLocation` |
| `VAN` | One per distributor | Later, §16. The kind exists from the start |
| `TRANSIT` | One, hidden | "On the way" |

- Locations are made on the **main device** only. They are switched off,
  never deleted.
- **Not made by the database upgrade.** In a shop with three phones each
  phone upgrades its own database; each would make its own "Shop". The row is
  made by the main device together with the switch, and travels.
- **Where a device sells from** is set per device on the main device
  (`devices.location_id`; empty = the shop). It is a link from the device to
  the place, so a van can change its phone and a phone its van (cloud §7.3).
- Each invoice has **one** location (`invoices.location_id`). A seller with
  the permission can change it for one sale ("Take from: Warehouse 2").
  Mixing two locations in one invoice is not offered.
- A movement keeps its location for ever. Moving a device to another location
  changes nothing in the past.

---

## 4. Starting: existing shops

### 4.1 Nothing happens by itself

After the update the shop sees one new page under Settings ("Stock"), and
only with a licence that has it. While it is off, no movement is written and
no sale does any extra work.

### 4.2 Not counted yet

Switching it on does **not** show thousands of products with stock 0. Every
product is "not counted yet" until somebody counts it at that location.

| | Not counted yet | Counted |
|---|---|---|
| Sales write movements | Yes | Yes |
| Shown | "–" | The number |
| Warnings, low stock, "forbid below zero" | Never | Yes |
| Average cost from purchases | Yes | Yes |

So a grocery can keep stock for its 200 important products and ignore the
other 4,000, for ever. Nothing nags.

### 4.3 Counting the opening stock

A page made for speed, for the camera and for a hardware scanner:

1. Scan → the product appears with the number pad open → type → next scan.
   Nothing else to tap.
2. Or "+1 per scan" for small things.
3. A carton's barcode counts as 12 pieces.
4. Unknown barcode → name and price (the dialog the sale already has) → the
   new product is counted at once.
5. No barcode → search, or walk through the list of what is not counted yet.
6. The same product again (second shelf) → "Already 24. Add or replace?"
7. The cost, only for people who may see costs, filled in from the product.

Each line takes effect **at once**. The shop goes on selling, several phones
count at the same time, and the work can stop for a week. A line shows how
far it is: "312 of 1,840 counted".

**Delivery of a product never counted:** the receiving page has an optional
field "in the shop before this delivery". Filled in, the product is counted.
Left empty, it stays "not counted yet", and nothing is blocked.

A new shop with empty shelves: "Everything not counted is 0".

### 4.4 Switching it off again

Hides everything, deletes nothing. The main device writes the current
averages into the products' cost field, so profit goes on as in 1.2.
Switched on again, every product is "not counted yet", because sales in
between wrote nothing. The old numbers are offered as a starting point.

---

## 5. Several devices

### 5.1 What fits the 1.4 engine as it is

- Movements, purchases, transfers and supplier entries are documents: written
  once, found by their id, added up. Two devices never conflict over them.
- A paper goes up whole: the movements of a sale travel in the batch of the
  sale (new entries in `SyncOutbox._parts`).
- The sale writes its movements in its own transaction and is finished.

### 5.2 Who writes what

| Rows | Counter may write | Main device only |
|---|---|---|
| Movements, purchases, purchase returns, supplier payments, transfers, receipts, count lines | Yes, offline, by permission | |
| Suppliers | Yes, like customers | |
| Locations, minimum levels, where a device sells from, applying a stocktake, settings | | Yes |

**A counter follows its shop.** Whether a sale writes movements is decided by
the **shop's setting**, read in the sale's transaction, not by the counter's
own licence. Otherwise a counter with an old code would sell without taking
anything from stock. (1.4.5 settled the same question for users.)

**A counter that did not know yet.** If a sale arrives without its movements
because the counter had not heard of the switch, the main device writes them.

### 5.3 One event, one row

The id of a movement that can exist only once is **calculated** from the line
it belongs to (a hash of the invoice line's id and "sale" / "void"; the same
for returns). If two devices both write it, they write the **same** row, and
the second changes nothing. The debt ledger needed `twin:` keys for this,
because its reversals have random ids.

This uses two rules that exist: the insert trigger keeps an id it is given,
and for written-once rows the main device's copy wins. To be proven in the
simulator before anything is built on it.

### 5.4 Conflicts

| What happens | Result | Review list |
|---|---|---|
| Two devices sell the last piece | Both sales stand, stock −1 | Only where selling below zero is forbidden |
| A sale arrives dated before a count | The count stays right (§6.2) | Only if the count changes by more than a limit, one item per stocktake |
| Two people count the same product | The later count wins | Within one stocktake: shown before applying |
| Two devices receive the same transfer | The first stands, the second is reversed | Yes |
| Cancelled at one end, received at the other | The same | Yes |
| The same delivery entered twice (same supplier and supplier's invoice number) | Both stand | Yes: "Same delivery twice?" with Void |
| Two new suppliers with one phone or name | Both stand | Yes, as with customers |
| A purchase voided on two devices | Cannot happen: the main device's yes first (`claim`, new kind) | |
| A product deleted on the main device and moved on a counter | As with sales: the movement waits for the product (`ProductRevival`) | Yes, the item that exists |
| A product's unit changed while a counter used the old one | Movement kept, not counted | Yes: "Count «X» again" |
| A removed phone hands in its work | Taken like its sales; late movements follow §6.2 | One item per document |

### 5.5 Protocol and versions

Protocol **8**. Version 1.4 and 2.0 devices refuse each other with "update
the app", as at every step. Each goes on selling and nothing is lost. For a
shop with distributors this matters: update the far phones first (cloud
§11.1). To keep such steps rare, schema 15 holds the tables of 2.0a to 2.0c
at once (§17).

Places in the engine that list documents by name and need the new ones: the
paper's parts (`sync_outbox.dart`), three lists of number counters
(`shop_copy.dart`, `reconcile.dart`, `hub_change.dart`), the hand-in of
removed devices (`hand_in.dart`), "product in use" (`sync_receiver.dart`),
links of a re-made product (`product_revival.dart`), and the review list.

---

## 6. Counting

### 6.1 The problem

```
 10:00  Counter 2 (offline) sells 3.          The main device does not know.
 11:00  The shelf is counted: 37.             The books say 40, so −3 is written.
 12:00  Counter 2 sells 2 more.
 13:00  Counter 2 connects. Both sales arrive: −3 and −2.

 Plain adding up: 40 − 3 − 3 − 2 = 32.   In the shop: 37 − 2 = 35.
```

The three pieces were already gone when the shelf was counted. Without a
rule, every stocktake in a shop with an offline phone would be wrong.

### 6.2 The rule

> For the **latest count** of a product at a location, at time T with
> quantity C: all movements up to T must add up to exactly C.

After every batch it takes in, the main device checks this for the products
the batch touched. If the sum is not C, it writes **one** `COUNT_FIX` dated T
with the difference. In the example: the sum up to 11:00 is 34, so +3 is
written, and the stock is 35.

- The missing 3 also disappear from the loss report: they were sold, not
  lost.
- Nothing has to remember which movements the count "had seen". The check can
  run twice, after a restore or on a new main device, and only writes when
  something is wrong.
- Only the main device (or a phone on its own) writes it. A counter shows its
  own sum until the correction comes back, usually a second later.
- The same rule covers two counts made apart, a void of a sale from before
  the count, and an old phone handing in weeks of work.

**The limit:** T comes from the counting phone's clock in shop time, which is
good to a few seconds once the phone has met the main device. A sale in the
same minute as the count of the same product can land on the wrong side.

### 6.3 Quick count

Product page → "I counted …", or the page of §4.3. Any device, offline, at
once, one product at a time. This is also how a single mistake is put right.
Changing a product's base unit asks for a quick count in the new unit in the
same step, so old quantities in the old unit stop mattering.

### 6.4 Stocktake: many products, several people, a review

1. **Open** one: location, name, everything or a part (a supplier's goods, a
   shelf, a list). Choose whether the people counting see the expected
   number. Recommended: hidden.
2. **Count** on any number of devices, also offline. Each line keeps product,
   quantity, time, person, device and an optional "where" (fridge, back
   room). Lines of one product are **added**, because the same thing stands
   in two places. A mistake is replaced, not edited.
3. **Review** on the main device:

| Group | Shown as |
|---|---|
| Matches | A number only |
| Differences | Expected, counted, difference, value; largest value first; "count again" |
| Counted by two devices | "24 + 24. The same shelf twice?" → add / keep one |
| Sold while it was being counted | "2 sold between 10:00 and 10:10" → before / after |
| Not counted (full stocktake) | Leave as it is / set to 0 |
| Devices that have not reported | "Counter 2: last heard 09:12" |

4. **Apply**: one transaction, one `COUNT` movement per product, dated at that
   product's own last counting time. The shop does not have to close.
5. Lines that arrive after that are a review item: "Counted after the
   stocktake was finished".

A stocktake is never edited after applying. A wrong line is counted again.

---

## 7. Cost

### 7.1 The rule

```
 A purchase of q units that cost K in total (after §7.4):

                  max(stock, 0) × old average + K
   new average = ─────────────────────────────────
                       max(stock, 0) + q

 stock = of the whole shop: all locations and what is on the way
```

| Event | Effect on the average |
|---|---|
| Purchase | The formula |
| Purchase voided | Worked out again as if it had never been there |
| Purchase return | Worked out again with the smaller quantity of that purchase |
| Cost set by hand | Starts again from that value |
| Sale, customer's return, transfer, count, write-off | **None** |

- **Stock zero or below zero:** the new average is simply the price of this
  purchase. A minus never produces a nonsense cost.
- **No purchase yet:** the product's own cost from 1.2 is the start. Unknown
  stays unknown, never 0.
- Kept to a millionth of a minor unit, worked out with BigInt, rounded once
  per step. A sale rounds once more, for its whole line, so cheap pieces do
  not lose their cents.

### 7.2 Which currency

The average is kept in the product's **cost currency**, the field that exists
since 1.2. A purchase in another currency is converted at the rates of the
day of the purchase, which are stored on it. The sale converts to the base
currency at the rate of the day of the sale, exactly as today.

If the average were kept in lira, a shop that buys in dollars would show
large profits after every fall of the lira and then not be able to refill its
shelves. Such a shop should choose USD as the cost currency. A product
without one takes the currency of its first purchase.

### 7.3 Across devices, and offline

The average is **not sent**. It is a result, like a customer's balance. Every
device reads the product's purchases and stock in one fixed order
(`moved_at`, then the row's id) and gets the same number.

```
                                                  average    stock
 counted 100 kg, cost 10,000                       10,000      100
 purchase 50 kg at 13,000 into the warehouse       11,000      150
 sale of 30 kg                     cost 330,000    11,000      120
 moved 40 kg shop → warehouse                      11,000      120
 Counter 2, offline since morning, sells 20 kg
   it still knows 10,000           cost 200,000    11,000      100
 purchase 100 kg at 12,000                         11,500      200
```

- **Offline** a device uses the last average it can work out. Its sale keeps
  that cost.
- **A purchase entered late or on an offline phone** takes its place by date.
  The average after it is worked out again on every device. Only that product
  is read again.
- Normally the new purchase is the last event, and the formula is applied
  once without reading anything back.

### 7.4 What a purchase costs

Price of the line − its share of the discount + its share of transport and
other costs, divided by **all** pieces that came, also the free ones.

Example: 10 cartons of 12 and 1 carton free for 84.00 USD, on a purchase of
200.00 USD with 10.00 USD transport. Share of transport 4.20, so 88.20 USD for
132 pieces = 0.668 USD each.

Shares are handed out cumulatively, as the invoice discount is today, so they
add up to the cent.

### 7.5 Profit

- `SaleCosting` asks one place for the cost: the average if there is one,
  otherwise the product's cost as today. Everything after it (snapshot,
  returns, coverage, archived days) stays as it is.
- With purchases on, the product form shows "Average cost" without a field.
  "Correct the cost" writes a `COST` entry with a reason. The bulk cost change
  does the same. Package costs come from the average.
- **Losses reduce the net profit** on a line of their own: write-offs and
  count differences, at average cost (Q7).
- **Cost differences.** In the example the stock is worth 2,300,000, but
  opening + purchases − cost of sales says 2,320,000. The missing 20,000 are
  the 20 kg sold at the old cost. The stock report shows this as one line. It
  is not part of the profit (Q3).
- **Buying goods is not an expense.** The profit already counts the cost of
  what was sold. A shop that enters deliveries as expenses today would count
  them twice. The app says so when purchases are switched on, and again if
  transport is entered on a purchase.

---

## 8. Purchases and suppliers

### 8.1 Suppliers

Name, phone, address, notes, usual currency, days until delivery, active.
Never deleted. One row is made with the switch: **"Cash purchase (no
supplier)"**, for the market in the morning. It cannot be bought from on
credit.

### 8.2 Receiving goods

- Scan or search, quantity in cartons or pieces, price per carton or piece
  (the app shows the other), free quantity, expiry date (optional).
- Supplier's invoice number and date, location, currency, discount,
  transport, tax, "paid now".
- **A draft is kept on this phone** while the list grows. A call or a dead
  battery does not cost 200 lines. The draft is not stock.
- "Receive" writes everything in one transaction: purchase, movements, what
  we owe, what was paid. Works offline. The number comes from the device's own
  series (`B-12`).
- **Prices that changed** are listed afterwards: old cost, new cost, today's
  margin, and a selling price that keeps the margin. One tap per product or
  for all. Needs `editPrices`.
- **A worker who may not see costs** receives without price fields. The
  purchase is marked "prices missing"; the average and the debt wait until
  somebody with the permission fills them in.

### 8.3 Correcting

A saved purchase is never edited.

- **Void**: entered by mistake. Stock and debt go back, dated as the purchase.
  Refused once something of it was returned. Needs the main device's yes once
  the main device has it, like an invoice (`claim`).
- **Not before all of it is here** (owner's decision, app 2.0.3). A purchase
  is many rows on the way; a connection that ends between them, or a promote,
  leaves a part of it on the main device. Voided or corrected then, it would
  take back what is there and not what comes later. So both are refused with
  "Waiting for the rest of this purchase from «device»", before anything is
  typed, and work once everything has arrived. Sending goods back is not
  refused. How the app knows: `docs/sync-design.md`, "What building 2.0.3
  settled".
- **"Void anyway"** (owner's decision, app 2.0.4), for a device that never
  comes back: on the main device only, with the owner's PIN every time, a
  warning, a reason and a line in the activity log that names the device. What
  is here is taken back. If more of the purchase arrives after all, it is
  taken back as it comes, so such a purchase keeps no goods, no debt and no
  payment. "Correct" is still refused; receive the goods again instead.
- **Correct**: void and a new one with the same lines, in one step and with
  the same date. This is also how missing prices are filled in.
- **Purchase return**: goods go back to the supplier today, up to what was
  bought, at the price paid. Less debt, or money back.

Stock may go below zero by this. It warns and never refuses: the paper is
right, the count was not.

### 8.4 What we owe

A ledger of its own, `supplier_transactions`, with the rules of the debt
ledger: purchase, payment, purchase return, opening balance, adjustment,
reversal, refund. The existing ledger is not reused: its rows need a
customer, and it is kept in the base currency.

- **One balance per currency.** "We owe: 1,000 USD and 250,000 SYP." A total
  in the base currency is shown as "about", at today's rate.
- A payment in another currency stores both amounts: what left the drawer and
  how much debt it paid.
- Oldest purchases are paid first (the existing FIFO function). Due dates
  show on a list "To pay".
- **Cash from the drawer.** A payment marked "from the drawer" belongs to the
  open shift, stamped by the trigger like a drawer expense. Expected cash gets
  one more term, "− paid to suppliers", in the shift, the Z report and the
  daily summary. Closed shifts do not change.
- Transport paid to somebody else in cash is a payment to "Cash purchase", so
  there is only one way out of the drawer for goods.
- Somebody who is customer **and** supplier has two accounts (Q15).

---

## 9. Selling

### 9.1 Nothing in the way

Save stays one tap. The sale reads one small row per line from
`stock_levels`, on this device. It never asks another device.

### 9.2 Below zero

| Setting per location | What the seller sees | Save |
|---|---|---|
| **Warn** (default) | A quiet note under the line, like "below cost": "Only 3 left", "Stock will be −2" | One tap, as always |
| **Forbid** | The line is marked. Save says which product is short | Refused, or a manager's PIN (`sellBelowStock`, logged) |
| Off | Nothing | One tap |

A product that was not counted yet never warns and is never refused.

### 9.3 What "forbid" means offline

It compares with **what this device knows**:

| Situation | How exact |
|---|---|
| Only one device sells from the location (a van, a small shop) | **Exact**, also offline |
| Several devices, connected | Exact but for two sales in the same second or so |
| Several devices, one offline | Each checks its own copy. Both may sell the last one |

When both have sold it, both sales stand and the main device puts
"«X»: 2 more sold than there were" on the review list. A sale is never undone.
The settings page says this in one sentence when "Forbid" is chosen.

Handing out stock to devices in blocks, as with card codes, would be exact.
It is rejected for goods: a till would refuse bread that lies on the shelf,
because the bread belongs to the other till.

---

## 10. Transfers

```
 SEND (device A)                              RECEIVE (device B)
 shop −48, on the way +48      ──────►        on the way −48, warehouse +48
```

- **Send** writes the document and the first pair of movements. The goods are
  "on the way": out of the shop, not yet in the warehouse, still in the total.
- **Receive** is a document of its own, with the quantities that really came.
  Neither side changes the other's rows. Both work offline.
- **Without confirmation** (a switch per warehouse, for one person who carries
  the box across the yard): one step, one pair, nothing on the way.

| Case | What happens |
|---|---|
| 48 sent, 45 received | 3 stay on the way and are listed: "came later" / "never left" (back to the sender) / "lost" (write-off) |
| 48 sent, 50 received | 50 are taken in; the sender's stock is corrected by 2, and the sender is told |
| Cancelled before receiving | Back to the sender |
| Received twice on two offline phones | §5.4 |
| Not received for 3 days | Reminder on the home page of the main device |

A connected device asks the main device before receiving ("already received
on «Tablet»"), five seconds at most, then goes by its own copy, like a
customer's payment since 1.4.6.

A transfer never changes a cost. Its paper shows no prices, has two signature
lines, and can be sent by WhatsApp.

---

## 11. Alerts, ordering, expiry

### 11.1 Low stock

- Minimum and "fill up to" per product **and location** (`stock_rules`),
  typed by hand or taken from sales.
- Home card and a filter in the stock list. One line in the daily summary.
  No pop-up and nothing on the sale screen but the note of §9.2.
- A warehouse that still has it is named first: "Shop: 2 left. Warehouse: 96
  → move 24". Only then is it something to buy.

### 11.2 What to order

Per supplier, for the whole shop:

```
 to order = fill up to − (stock everywhere + on the way + already ordered)
            rounded up to whole cartons
 suggested "fill up to" = sold per day (last 30 days)
                          × (days until delivery + days to cover)
```

The supplier is the one it was last bought from, or the one chosen on the
product. The list can be changed, then sent by WhatsApp, printed or saved. A
sent order is kept, so "already ordered" is known and receiving starts from
its lines. "Sold per day" is worked out over the days a product was in stock,
so one that was often out is suggested higher; the page says on how many days
it was out (since 2.0.7).

### 11.3 Expiry

Asking at the till which packet was sold would cost a tap per item, so it is
not asked. The date is written at the **purchase line** (or at a count) and
the app estimates:

> Assume the oldest goods are sold first. What is left is then from the
> latest deliveries.

"Expires soon" lists product, date, how many are probably left and their
value. "Write off" opens with that quantity; the person corrects it. The
estimate is for the whole shop, not per location.

---

## 12. Card codes

**Recommended: keep them separate, show them together.**

| | Goods | Card codes |
|---|---|---|
| What is in stock | A quantity | Single secrets |
| Sold twice? | Found out and corrected later | Must never happen |
| Rule | Movements that add up | One owner per code, handed out by the main device |

Writing movements for codes as well would be a second truth about the same
cards, and the day the two differ nobody knows which is right. So:

- The stock list, value, low stock and ordering show code products beside
  goods. Their number comes from `voucher_codes`.
- A purchase may contain a code product. It writes debt and cost and **no
  movement**. "Load the codes now" opens the existing page with product, count
  and cost filled in, and links batch and purchase. If fewer codes are loaded
  than bought, the purchase says so. Loading stays on the main device.
- Their cost stays the batch's cost per card, not the average.
- `products.low_stock_threshold` stays for codes.

---

## 13. Papers, barcodes, scales

### 13.1 Papers

All through the two ways that exist (receipt strip, or A4 with `Feature.a4`):

| Paper | Language | Prices |
|---|---|---|
| Purchase, purchase return, payment to a supplier, supplier statement, order | Invoice language | Yes (an order: optional) |
| Transfer | App language | No |
| Counting list, stocktake result, stock list | App language | Only with `viewCostProfit` |

Print, share as picture or PDF, WhatsApp, save: as sales. Customers' papers do
not change.

### 13.2 Barcodes

The barcode of a product or package is found by the same function as at the
sale. "One barcode, one thing to sell" stays.

### 13.3 Scale labels

Today's code does not know them. A label such as `21 00042 01250 C` carries
the item (00042) and the weight (1.250 kg) or the price.

- One shop setting: first two digits, length of the item number, weight or
  price, decimals. Tested by scanning a label in the settings.
- A barcode that a product really has always comes first.
- With a price on the label the line total is **exactly** that price, and the
  quantity is worked out from it.
- Works for the sale, the price check, receiving and counting. It is part of
  `barcode`, also without inventory.

Goods sold by weight never end at exactly 0. A count within a small tolerance
(a setting, 2 % at first) is listed under "Matches", but its difference is
still written.

---

## 14. Licence and switches

| Feature | Bit | Gives | Needs |
|---|---|---|---|
| `inventory` | 16 | Stock, counting, write-offs, low stock, reports | — |
| `purchases` | 17 | Suppliers, purchases, balances, average cost, orders | `inventory` |
| `multiLocation` | 18 | Warehouses, transfers, vans | `inventory` |

- All opt-in: licensed **and** switched on. Off by default, also in a trial.
- A new bundle `stock` in the key generator holds the three. `standard` stays
  what it is. `all` includes them. Existing codes get nothing; the shop needs
  a new code.
- No separate bit for vans. A van needs `multiLocation` and, for the field,
  the cloud pass.
- `licenseFeatureBits` and the vectors change in both projects. The vectors
  of 1.4 are pinned as `license_vectors_1_4.json`.
- After the licence ends: reading and printing lists stays possible, new
  entries stop, as everywhere else.

Groceries, suggested: `inventory` + `purchases`. Wholesalers: all three. Card
shops: usually none, or `purchases` for what they owe.

---

## 15. Permissions

| Permission | Allows | Manager | Cashier |
|---|---|---|---|
| `viewStock` | Stock list and product history | ✓ | – |
| `receivePurchases` | Receive goods, return them, void a purchase | ✓ | – |
| `manageSuppliers` | Add and edit suppliers, opening balance, adjustment | ✓ | – |
| `paySuppliers` | Pay a supplier, see what we owe | ✓ | – |
| `transferStock` | Send and receive | ✓ | – |
| `countStock` | Count in a stocktake, opening stock | ✓ | – |
| `approveStocktake` | Review and apply | ✓ | – |
| `adjustStock` | Quick count of one product, write-offs | ✓ | – |
| `sellBelowStock` | Sell where it is forbidden | ✓ | – |
| `viewCostProfit` (exists) | Costs, stock value, purchase prices | – | – |

- The ✓ are for new Manager roles. A role somebody has today gets **nothing**
  by itself; the owner is asked once, when switching on: "Give managers the
  stock permissions?"
- **A Manager does not see costs by default**, as today. Such a Manager
  receives goods without prices (§8.2), and somebody with `viewCostProfit`
  adds them. `paySuppliers` shows balances and payments, not the prices on a
  purchase. Most owners will want to give their Manager `viewCostProfit`
  together with the stock permissions; the question at switching on offers it.
- A new list scope `stock`: all locations, or only this device's.
- Roles get the mark `@v2.2`, as 1.4.6 did with `@v2.1`.
- In a shop without users a counter is an open till. One setting, like the one
  for the catalogue: "Other devices can receive, count and move stock". On.
- Written to the audit log: voided purchase, write-off, applied stocktake,
  cost set by hand, sale below zero by a manager, changes of locations and
  settings.

---

## 16. Vans

### 16.1 What a van needs and where it already is

| Need | Already in the design |
|---|---|
| Its own stock | A location of kind `VAN` |
| The phone sells from it | `devices.location_id` |
| Loading in the morning | Transfer shop → van; the distributor receives on their phone |
| Selling far away, offline | The sale writes movements at the van; they go up with the sale |
| No selling what is not in the van | "Forbid" is exact, because one phone sells from it (§9.3) |
| Goods brought back in the evening | Transfer van → shop; the shop receives and counts |
| Checking the van | Stocktake of that location |
| Damaged on the road | Write-off at the van |
| Money of the day | The shift and drawer of that phone, since 1.3 |
| Prepaid cards | Blocks of codes, since 1.4.2 |
| A new phone for the van | Assign the location to the new phone |
| A lost phone | The van's stock is known up to its last contact; the rest by hand-in or count |
| Profit per van | `invoices.location_id` |

### 16.2 What the cloud changes

Nothing in this document. The server does not know what a row is (cloud
§7.3): movements and transfers travel in the same parcels as sales. 3.0c makes
them arrive during the day instead of in the evening.

**So vans do not have to wait for the cloud.** Loading and unloading happen
at the shop, on its Wi-Fi. A distributor who starts and ends the day there
needs only `multiLocation` (Q12).

### 16.3 What is added then

Screens, no tables: "Load van" from yesterday's sales, "End of day" on one
page (sold, collected, brought back, missing), and the owner's view of all
vans, always with the time of the last contact.

**Built in 2.0.7 together with the reduced "field copy" of cloud Q9:** a phone
marked as a distributor's never gets costs, profit, suppliers, purchases or the
stock of other places ("What building 2.0e settled"). A device that is not
marked still holds a full copy of the shop.

---

## 17. Data model and migration

### 17.1 New tables, schema 15

Numbers are for `SyncSchema.tableNo`; the highest possible is 62.

| No. | Table | Rows are | Counter writes |
|---|---|---|---|
| 31 | `stock_locations` | changeable | – |
| 32 | `stock_rules` (key: product + location) | changeable | – |
| 33 | `suppliers` | changeable | ✓ |
| 34 | `stock_movements` | written once | ✓ |
| 35 | `stocktakes` | changed by the main device only after opening | ✓ opens |
| 36 | `stocktake_lines` | written once | ✓ |
| 37, 38 | `stock_transfers`, `stock_transfer_items` | written once | ✓ |
| 39, 40 | `transfer_receipts`, `transfer_receipt_items` | written once | ✓ |
| 41, 42 | `purchases`, `purchase_items` | written once but for the void | ✓ |
| 43, 44 | `purchase_returns`, `purchase_return_items` | written once | ✓ |
| 45 | `supplier_transactions` | written once | ✓ |

Only on this device: `stock_levels`, `stock_costs` (empty in a backup, rebuilt
after a restore and after joining), `stock_drafts` (kept in a backup).

**Schema 17 (2.0d):** `purchase_orders` and `purchase_order_items` (46, 47),
written once but for the cancelling, by counters too. **Schema 18 (2.0e):**
`archived_stock` and `archived_costs` (48, 49; §18.3), written by the main
device; `devices.field_copy` and `local_state.field_copy` (§16.3);
`archive_runs.stock_cut`.

### 17.2 New columns

| Column | Empty means |
|---|---|
| `products.track_stock` | By kind |
| `products.supplier_id` | Last bought from |
| `invoices.location_id` | Inventory was off |
| `devices.location_id` | The shop |
| `voucher_batches.purchase_item_id` | Loaded without a purchase |
| `shift_cash.suppliers_minor` | Nothing paid to suppliers |

Every path that saves a product must carry the two new columns. The cost
needed the same care in 1.2 (`ProductRepository._toRow`).

### 17.3 Rules in the database

- `stock_movements` and `supplier_transactions`: no delete, no update, except
  a link emptied because its invoice or return was deleted, and a product link
  emptied or filled again (`ProductRevival`).
- Type, sign and location are checked by one trigger: a location always,
  except on a `COST` entry.
- The trigger that fills `stock_levels` does not use `INSERT OR IGNORE`:
  inside a trigger SQLite takes the conflict rule of the outer statement.
- A product with movements cannot be deleted, only switched off.
- Indexes: one covering index (product, time, location, type, quantity) and
  small partial ones on the invoice and return links. Without those, deleting
  invoices becomes slow, as measured with card codes in phase 4c.

### 17.4 Migration 14 → 15

- New, empty tables; six columns with `ALTER TABLE … ADD COLUMN`, all empty;
  the triggers of the five changed tables made again. No existing row is
  touched, so it should take about as long in a shop with 50,000 invoices as
  in an empty one.
- New columns come last, so the column bits in unsent lines of a counter keep
  their meaning.
- **No row is made by the migration** (§3).

Tests, beside the usual one (a populated version 14 equals a fresh install, no
row lost): a counter with unsent work, written by 1.4.7 itself, uploads all of
it after the update; a 1.4 backup restores into 2.0; a shop that never
switches on prints and reports the same, character for character.

A 2.0 backup cannot be restored on 1.4, as at every step.

---

## 18. Performance

### 18.1 Measured

A throw-away script (Appendix A) with 50,000 products and 500,000 movements,
on a desktop. I expect a phone to be 3 to 5 times slower, the estimate used since
phase 4d. To be measured on the slowest phone in 2.0a.

| What | Time |
|---|---|
| Stock of one product (35,000 movements): cached / added up | 0.1 ms / 4 ms |
| Stock of all 50,000 products, cached | 72 ms |
| Low-stock list | 6 ms |
| Not sold for 60 days | 115 ms |
| Sold per product, last 30 days | 180 ms |
| Product history, first page | 0.5 ms |
| Three movements more in a sale | + 1.7 ms |
| Reading one best seller again for its average | 64 ms |
| All averages from the beginning | 1.6 s |
| Rebuilding `stock_levels` | 1.1 s |

The first try of the script had another index: the last two lines then took
10 s and 8 s. That is why §17.3 names the index exactly.

### 18.2 Size

158 bytes a movement with its indexes, and about 37 bytes in the change log
until it is sent. 500,000 movements are 79 MB. A shop with 300 sales of 3
lines a day adds 328,500 a year, about 52 MB, and reaches 500,000 after a year
and a half. The first copy for a new device grows with it.

### 18.3 Archiving a year

Archiving today removes the invoices. The movements stay, so the stock stays
right from 2.0a on, but the space does not come back. Since 2.0e the archive also
removes the movements **of the invoices it removes** (sale, void, return), in
the same transaction, and adds them up in `archived_stock` per product and
location. The average at the end of the year is kept in `archived_costs`, and
later calculations start there.

Purchases, counts, losses and transfers are never removed: they are few and
the reports need them. Counters follow as they do today (`ArchiveMirror`).
Removing 285,000 rows took 14 s on the desktop in one piece, so it must run in
the small steps the archive already uses.

### 18.4 Rules kept

Nothing long runs on the database while the shop sells. Rebuilding is done in
blocks of a few hundred products. All SQL runs on SQLite 3.9.

---

## 19. Reports and phases

### 19.1 Reports

| Report | Shows |
|---|---|
| Stock and value | Per location, on the way, cards; products below zero listed apart and not subtracted |
| Stock on a date | The same for a past day |
| Movements | Per product with running stock; per period by type |
| Losses | By reason, person, location; count differences |
| Slow movers | In stock, not sold for 30 / 60 / 90 days, by value |
| Expires soon | §11.3 |
| Purchases | By supplier, product, period; price history of a product |
| What we owe | Per supplier and currency, by age |
| Stock and cost check | Opening + purchases − cost of sales − losses, cost differences, closing |

Excel through the existing writer. The main device shows the whole shop; a
counter shows the same with "as of 14:02", because stock has no meaning for
one device alone. There are no product groups in Souqi, so nothing is "by
group" (Q14).

### 19.2 Phases

Each phase is a release a shop can use. Sizes are relative to releases already
made.

| Phase | What the shop gets | What is built | Size, risk |
|---|---|---|---|
| **2.0a — Stock** | "How many are left?" Opening count by scanning, quick counts, write-offs, warnings, minimum levels, stock value, on all devices | Schema 15, ledger, caches, §6.2, switches, licence bits, permissions, protocol 8, chaos | Like 1.4b. **High**: the sale and the sync are touched |
| **2.0b — Purchases** | Receive goods, suppliers, what we owe, average cost, new selling prices, drawer | §7, §8, papers, shift formula | Like 1.2.0 with the debt ledger. **Medium**: money, but known patterns |
| **2.0c — Warehouses and stocktake** | Several locations, transfers, stocktake with many people and a review | §3, §6.4, §10 | Like 1.3.0. **Medium** |
| **2.0d — Ordering** | What to order, orders, expiry, slow movers, scale labels | §11, §13.3, reports | Smaller. **Low** |
| **2.0e — Vans and archive** | Load van, end of day on the shop's Wi-Fi; archiving frees the space | §16.3, §18.3 | Medium; the archive part **high** |
| **with cloud 3.0c** | The same vans, live from the field | Nothing here | — |

Order inside 2.0a: the ledger and its migration, then the simulator with the
goods law below, then the sale, then the screens.

2.0a alone already answers the question most groceries ask. 2.0b before 2.0c,
because a single shop needs purchases and not locations. For a wholesaler with
two warehouses the two can change places: 2.0c does not depend on 2.0b.

### 19.3 Tests

In the style that exists, plus one new law for the chaos runs.

**The goods law**, checked whenever all devices are connected and quiet:

1. Every device has the same stock and the same average for every product.
2. Stock = last count + everything after it.
3. `stock_levels` equals the sum of the movements.
4. What was sent = received + on the way + lost + returned to the sender.
5. Every document moved its goods exactly once, whatever was sent twice.
6. What is owed to every supplier is the same everywhere and equals what was
   recorded.

New chaos steps: offline counts and late sales, two counts of one product,
purchases dated in the past, voided purchases, transfers received twice or
cancelled meanwhile, hand-in of a device with stock work, a new main device, a
restore, an archived year. At least 200 seeds before a customer gets it, as
the project's rules say. New screens join the matrices for three languages,
small phones, sideways and dialogs.

---

## 20. Decisions for the owner

"As recommended" to all is a valid answer.

1. **Stock as its own ledger, with one row per sale line?** (§2) —
   *Recommended: yes.* It costs about 52 MB a year in a busy shop. Nothing
   else survives deleted invoices and offline phones.

2. **One average cost per product for the whole shop, kept in the product's
   cost currency?** (§7) — *Recommended: yes.* The alternatives: an average
   per location (a transfer then changes costs), or always in the base
   currency (wrong profit when the lira moves).

3. **A purchase entered late does not change the profit of sales already
   made; the difference is one line in the stock report?** (§7.5) —
   *Recommended: yes.* Changing past profits would break the rule that a sale
   keeps what it was saved with.

4. **What we owe suppliers is kept per currency?** (§8.4) — *Recommended:
   yes.* It differs from the customers' ledger, which is in the base currency.
   A dollar debt must not melt in lira.

5. **Below zero: warn by default, "forbid" per location, not exact between
   two devices that cannot see each other?** (§9) — *Recommended: yes*, and
   "forbid" as the default for vans, where it is exact.

6. **A stocktake is applied only on the main device; quick counts of single
   products everywhere, at once?** (§6) — *Recommended: yes.* The main device
   is the only one that sees what every phone counted.

7. **Do losses (damage, expiry, theft, count differences) reduce the net
   profit?** (§7.5) — *Recommended: yes, on a line of their own.* Without it
   the profit looks better than it is. A shop that enters such losses as
   expenses today must stop doing so.

8. **Card codes stay separate and are only shown in the same lists?** (§12) —
   *Recommended: yes.*

9. **Receiving goods and paying suppliers on every device, by permission?**
   (§5.2) — *Recommended: yes.* Deliveries arrive at the back door, not at the
   main device. Locations and minimum levels stay on the main device.

10. **One location per invoice?** (§3) — *Recommended: yes.* A customer who
    takes goods from two warehouses gets two invoices, or a transfer first. If
    your wholesaler does this daily, tell me before 2.0a: a location per line
    is easy now and hard later.

11. **Three licence bits, sold as one bundle `stock`, not part of `standard`;
    and a counter follows its shop whatever its own code says?** (§5.2, §14) —
    *Recommended: yes to both.* The price is yours.

12. **Vans already in 2.0e on the shop's Wi-Fi, before the cloud?** (§16.2) —
    *Recommended: yes, if a wholesaler's distributors come to the shop morning
    and evening.* It tests vans with real goods before the cloud is ready.

13. **First 2.0 or first the cloud?** (cloud Q5) — *Recommended: 2.0a and 2.0b
    first*, because every grocery can use them and only wholesalers need the
    field. If a paying wholesaler waits for field sync, the cloud first. Please
    do not build both at once: each needs its own long chaos runs.

14. **Product groups (drinks, dairy …)?** — *Recommended: not in 2.0, but
    decide soon.* Today there are none. Stocktakes and reports by group are a
    common wish; until then a part is chosen by supplier or by list.

15. **Somebody who is customer and supplier: two accounts?** (§8.4) —
    *Recommended: yes at first.* Setting one off against the other can come
    later as a pair of entries.

16. **Expiry dates estimated ("oldest sold first"), without asking at the
    till?** (§11.3) — *Recommended: yes.* Exact batches are for pharmacies and
    would cost a tap per item.

17. **Tax on purchases: part of the cost?** (§7.4) — *Recommended: a switch on
    the purchase, "part of the cost" by default, off by default in the Turkish
    preset*, where shops usually get it back. Ask an accountant before the
    first Turkish customer.

18. **Transfers: confirmation by the receiver on by default?** (§10) —
    *Recommended: on for vans, off for a warehouse beside the shop.* The owner
    can change it per location.

19. **Returned goods go back on the shelf by default?** (§2.5) —
    *Recommended: yes, with "damaged" one tap away.*

20. **Extras, each small: scale labels, label printing on the XP-365B for
    goods without a barcode, opening stock from an Excel file?** —
    *Recommended: scale labels in 2.0d* (do you have a customer with such a
    scale? I need a photo of one label); *label printing and Excel only when a
    customer asks.*

21. **Archiving also removes old sale movements, but only from 2.0e?**
    (§18.3) — *Recommended: yes.* The first shop needs the space after a year
    at the earliest.

---

## Appendix A — how the numbers in §18 were made

A throw-away Node script (`node:sqlite`, SQLite 3.54), not kept in the
project. It opened only its own file, in a temporary folder.

- 50,000 products, each with one opening count. 450,000 further movements over
  500 days: 90 % sales, 5 % purchases, 5 % transfers. Few products sell a lot;
  the best seller has 35,438 movements.
- The columns of §2.2, the sync columns, a trigger that writes id and log
  line, the trigger for `stock_levels`, and the indexes of §17.3.
- Times are the best of five runs, or of one run for the long ones. "+ 1.7 ms"
  is the middle value of 3,000 transactions with and without three movements,
  on a file without disk flushing. The real save does more around it.
- Laptop, Intel i7-11800H, SSD. It ranks the options; it is not a phone.
- The per-year figures: 300 × 3 × 365 = 328,500 movements × 158 bytes.

The examples in §6.1, §7.3 and §7.4 were calculated, not estimated.

## Appendix B — checked in the code for this design

| Statement | Where |
|---|---|
| 30 synced tables, numbers up to 30 used, 62 possible | `lib/data/db/sync_schema.dart` |
| The insert trigger keeps an id the insert brings | the same, `triggers` |
| A new column takes the next bit | the same, `mergeColumns` |
| Parts of a paper are a fixed list | `lib/data/sync/sync_outbox.dart`, `_parts` |
| Three places list the number counters | `shop_copy.dart`, `reconcile.dart`, `hub_change.dart` |
| "Product in use" looks at invoice lines, batches and accounts | `lib/data/sync/sync_receiver.dart`, `_productInUse` |
| The cost of a sale is read inside its transaction, in one class | `lib/data/repositories/sale_costing.dart` |
| `cost_basis` has a CHECK with three values, so an average is stored as one of them | `migration_v12.dart` |
| Base quantities exist on sale and return lines | `migration_v10.dart`, `lib/domain/models/pricing.dart` |
| Feature bits 0–15 are used; the mask has 32 | `lib/core/licensing/license_codec.dart` |
| Expected cash has seven terms | `lib/domain/models/shift.dart`, `CashFlow` |
| A void requires that nothing was returned; a return has its own lines | `lib/data/repositories/invoice_correction_repository.dart` |
| Merging duplicates deactivates a product and moves no quantity | `lib/data/repositories/product_merge_repository.dart` |
| Nothing in the app reads scale labels | search through `lib/` |
| An archived year folds invoices per day, not per product | `lib/data/repositories/year_archive_repository.dart` |

---

## Owner's decisions (2026-12-19)

**Approved.** Where this section and the text above disagree, this section is
right.

| Questions | Decision |
|---|---|
| Q1–Q9, Q11–Q13, Q15–Q19, Q21 | **As recommended.** |
| **Q10 — changed** | **A location per invoice LINE in the database**: `invoice_items.location_id`, empty = the invoice's location. The same for return lines (`invoice_return_items.location_id`, empty = the location of the sale line). Mixing locations in one invoice later needs no schema change. **The screens stay at one location per invoice for now.** |
| **Q14 — changed** | **Product groups (categories) come in 2.0b.** Schema 15 already reserves what they need (a table of groups and a link on the product), so 2.0b needs no migration for them. |
| **Q20 — changed** | **Opening stock from an Excel file comes in 2.0d.** Scale labels only when a customer asks. (Label printing: as recommended, only when a customer asks.) |

Also decided with them:

- **Before 2.0a: a `.souqi` backup encrypts the whole database** with the
  backup password, not only the card-code keys. Older backups without this
  still restore.
- 2.0a is built first and alone. Order: ledger and migration, the simulator
  with the goods law (§19.3), the sale, the screens. The calculated ids of
  §5.3 are proven in the simulator before anything is built on them.

---

## What building 2.0a settled (app 2.0.0)

**What 2.0a writes:** locations (one, "the shop"), minimum levels, and the
movements `OPENING`, `COUNT`, `COUNT_FIX`, `SALE`, `SALE_VOID`,
`RETURN`, `WRITE_OFF`, `MERGE` and `REVERSAL`. Every other table of
schema 15 is empty.

Where the code differs from the text above, or the text left it open:

- **§3, the place is made by the switch**, on the main device, with an id
  calculated from the shop's. A phone that is later replaced cannot make a
  second one.
- **§5.2, the main device completes papers.** A counter that had not heard
  of the switch sells without movements. The main device writes them, under
  the ids the counter would have used. The chaos runs found the other half:
  a main device that had been REPLACED while away, and had switched stock on
  there, hands its switch in — and the new main device already held sales
  without a place. So when the switch or a place arrives from another
  device, or a device takes over as main, every sale and return since
  `inventory_since` that names no place is completed (seed 20011). What the
  main device already HELD when it switched stock on was sold before the
  switch, also when a clock that ran ahead dated it later: it names no
  place and moves nothing (seed 20015).
- **A void is final, and a sale that stands has its goods out.** An old main
  device that comes back can neither un-void a sale nor bring back the goods
  of a sale the shop kept (seeds 21095 and 21168; `docs/sync-design.md`).
- **§19.3, the goods law** excuses the void of a sale from before the LAST
  switch-on, voided while stock was off; "before" is what the main device
  held at that moment, not what the sale's clock says (seed 23043).
- **§6.2, goods that waited for their sale**: movements that arrived before
  their sale and got in later, during a compare, are checked against the
  count like any others (seed 24002).
- **§4.2, low stock** is: counted, and at or under the minimum; without a
  minimum at or under zero. A product nobody counted is never low.
- **§6.2, "I counted" is always the latest count** at the moment it is
  written, also when the shop's clock has just been put back.
- **§5.4, a changed unit**: the review item "Count «X» again" is not raised
  when the product has been counted in the new unit since. On the device that
  changes the unit, the count is asked in the same step (§6.3).
- **§9.2, "Forbid" in a shop without users** asks for the shop's PIN. A shop
  without a PIN cannot sell below zero there, and the message names the
  product and how many there are.
- **§13, a damaged return** writes both movements, back in and written off,
  so the history and the loss figures of 2.0b can tell it from a theft.
- **§14, the ledger follows the shop's setting and not the licence of the
  device.** A counter whose code has no stock shows none of it and still
  moves the goods it sells; otherwise one old code would falsify the shop's
  numbers.
- **§15**: 2.0a has four permissions — see the stock, count, adjust (one
  count, write-offs, minimums), sell below what there is. The others come
  with their screens. Costs and the stock value stay behind "see costs and
  profit". The once-only question "Give managers the stock permissions?" is
  asked when stock is switched on.
- **The daily check** (§5.2) runs when the app starts, once a day, in blocks
  of 300 products, each a transaction of its own.
- **The daily summary's line** is how many are low NOW, so it is only on
  today's summary.

Not in 2.0a although the text above mentions it near: the losses line of the
profit report, the average cost and everything of §7 and §8, product groups
(all 2.0b); lists narrowed to what a role may see of the stock; the cost
history; and, after switching stock off and on again, offering the old
numbers as a starting point — everything is simply counted again.

---

## What building 2.0b settled (app 2.0.1)

**What 2.0b writes:** `suppliers`, `purchases` + `purchase_items`,
`purchase_returns` + items, `supplier_transactions`, `product_groups`,
`stock_costs` (this device's own), the movements `PURCHASE`,
`PURCHASE_VOID`, `PURCHASE_RETURN` and `COST`, and the drafts of
deliveries in `stock_drafts`. **No schema change**: schema 15 had everything.
**Protocol 9** (`docs/sync-design.md`).

Where the code differs from the text above, or the text left it open:

- **§4.4, purchases are a switch of their own** ("Enter purchases", setting
  `purchases_enabled`), under the stock switch and with it off. Product
  groups need only stock.
- **§7.3, since when the average counts.** It exists only while stock AND
  purchases are on, and only what was written down after
  `purchases_since` counts. It starts from the product's own cost. Switched
  off, the last average becomes the product's own cost; switched on again, it
  starts anew.
- **§7.3, the average is never sent.** Every device works it out from the same
  movements in the same order, and marks a product `stale` when a batch
  brought something about it. One step forward is taken without reading
  everything back; the chaos runs compare that with the average worked out
  from nothing.
- **§7.4, what one piece cost is stored with the movement**, in the product's
  cost currency, so every device uses the rate of the device that received.
- **§7.3, "Correct the cost"** is for the base unit. A package with a price
  of its own keeps the cost it has.
- **§7.5, losses** are write-offs and what a count found missing, at the
  average of that moment. A first count is not a loss. The line exists only
  with purchases on, so nobody's profit changes with the update.
- **§7.5, the check** compares, for counted products with a known cost, the
  stock at cost with what came in and went out. The difference is one line of
  the stock value and no part of the profit.
- **§8.2, a purchase of another day** is dated that day at the present time of
  day. "In the shop before this delivery" counts a product that was never
  counted, one moment before the delivery.
- **§8.2, nobody needs to see prices to receive.** Without "see costs and
  profit" there are no price fields, no totals and no "paid now"; the purchase
  says "prices missing" and Home has a number on the tile for whoever can fill
  them in. Such a purchase brings goods, no cost and no debt.
- **§8.3, a void takes the payment back as well**: what was paid from the
  drawer is back in the drawer of the open shift. A correction that leaves the
  payment as it was leaves its entry alone.
- **§8.3, refused once goods were sent back**: such a purchase can be neither
  voided nor corrected. Sending goods back again is possible up to what came.
- **§8.3, a purchase is corrected with the main device's yes** (claim `pur`),
  as an invoice is. A payment or an opening balance is cancelled without: its
  reversal has a calculated id, so two devices write one.
- **§8.4, transport paid to somebody else** is bought and paid on the built-in
  cash supplier: part of the cost, not of the debt.
- **§8.4, the built-in "Cash purchase"** has no account. Whatever is bought or
  sent back there is money at once, and its balance is always nothing.
- **§9.3, twice the same**: a delivery with the same supplier's number from
  another device, and a supplier with the same phone or name, are asked about
  on the review list. "It is one" voids the newer purchase, or switches the
  newer supplier off; accounts are not merged.
- **§13.1, the papers** have no line for the location (there is one place) and
  no prices for whoever may not see costs.
- **§15**: three permissions — receive goods (also return, correct and void),
  manage suppliers (also opening balance and corrections), pay suppliers (also
  see what is owed). The role mark is `@v2.3`. The question "Give managers the
  purchase permissions?" is asked when purchases are switched on.
- **Groups (Q14)**: one level. The same name on two devices is one group
  (calculated id). A group is switched off, never deleted.
- **§19.3**: point 5 for purchases and point 6, what is owed, are
  `test/sync/purchase_sim.dart`, in every chaos run that keeps stock.

Not in 2.0b: the location on a purchase (one place until 2.0c), joining two
suppliers into one account, groups inside groups, and a draft of a correction
(the purchase itself is still there).

## What building 2.0c settled (app 2.0.2)

**What 2.0c writes:** warehouses and vans in `stock_locations` (and the
hidden "on the way"), `devices.location_id`, `stock_transfers` + items,
`transfer_receipts` + items, `stocktakes` + `stocktake_lines`, the movements
`TRANSFER_OUT` / `TRANSFER_IN` and `COUNT` with `stocktake_id`, the
write-off reason `LOST`, and the place of a sale ("take from") and of a
purchase. **No schema change**: schema 15 had every table and column.
**Protocol 10** (`docs/sync-design.md`).

Where the code differs from the text above, or the text left it open:

- **§3, several places are a switch of their own** (Settings → Stock →
  "Several locations", setting `multi_location_enabled`), on the main device,
  under the stock switch. Switched on it makes "on the way" (its id is
  calculated from the shop's, so two main devices make one) and asks once
  whether the managers get the new permissions. Switched off, every device
  sells from the shop again, whatever place it was given; goods on the way
  stay on the way, and nothing is deleted. **With it off nothing changes**:
  no screen, paper or report shows a place.
- **§3, a place is switched off, never deleted**, and not while a device sells
  from it (the refusal names the device). The shop and "on the way" are never
  switched off. Two places may not have the same name (letters and spaces as
  `normalizeName` reads them).
- **§3, a new place may start empty** ("the rest is zero" at once), so that
  what is sent there is counted from the first transfer. Otherwise it is "not
  counted" like any place, until it is counted.
- **Q18, "receive with confirmation"** is a switch per place: on for a new van,
  off for a new warehouse. It is read when a transfer is SENT: changing it
  later does not change transfers on their way. A new van also forbids
  selling below zero.
- **§3, "take from"** is a chip on the sale screen, for a seller with
  "Transfer stock", when there are two places or more. It is for ONE sale and
  goes back to the device's own place after Save. The repository honours it
  only while several places are on and the place is switched on; the sale
  button reads nothing more than before. The per-line place stays for later.
- **§10, the transfer paper** is a receipt-printer paper in the APP language
  (it goes with the goods, not to a customer): from, to, the lines in the
  unit they were sent in, no price, the note, two lines to sign ("handed
  over" / "taken over"). Printed, shared or sent by WhatsApp like every other
  paper. No A4 yet.
- **§10, what became of a transfer** is a paper of its own (`transfer_receipts`).
  "Received" and "Cancelled" say the first word, and only one of them stands.
  After a short "received", what is still on the way is resolved line by line:
  came later, never left (back to the sender), lost (written off on the way,
  reason `LOST`). Each at most what is still on the way. **Sent = received +
  on the way + lost + returned**, per line, on every device.
- **§10, more received than sent** is taken in; the difference leaves the
  sender. The main device puts it on the review list.
- **§10 and §5.4, received twice**: the paper that reached the main device
  first stands. Another first word (a second "received", "cancelled" at one
  end while "received" at the other, more than was still on the way) is taken
  back with the exact opposite of its movements, and the owner sees it on the
  review list with the device that wrote it. Before receiving or cancelling, a
  connected device asks the main device (5 s at most, message `xfer`) and
  takes everything it has; with no answer it goes by its own copy.
- **§10, not received for 3 days**: a card on the home screen of the main
  device while something of a transfer to a place that confirms is still on
  the way.
- **§6.4, a stocktake is opened on the main device** (by someone with "Approve
  stocktakes"), for one place: everything, a group, a supplier's goods, a
  shelf or a list of products. A part is kept as uuids, so it means the same
  on every device. The expected numbers are hidden by default.
- **§6.4, counting** is the counting screen in "stocktake" mode, on any
  device, also offline. Every number is a new line ADDED to the product's
  lines; "where" (fridge, back room) is optional. A mistake is replaced by a
  new line that names it (`replaces_id`). A line is refused once the
  stocktake is applied or cancelled on that device.
- **§6.4, the review** (main device): matches as a number; differences with
  expected, counted, difference and — for who may see costs — the value,
  largest first; "count again" is a sentence under them (on the device that
  counted it, the line is tapped and replaced by a new one); counted by two devices → add them / keep
  one device's; sold while counting → counted before / after (the count is
  dated at the first or the last line); not counted → leave / set to 0 (a
  shelf has no "not counted": nobody knows what is on it); devices not heard
  from for 5 minutes, with when they were last heard.
- **§6.4, apply** is one transaction on the main device: one `COUNT` per
  product, dated at its own line, then the rule of a count. Applied or
  cancelled is final on every device. **Lines that arrive afterwards** — the
  lines of such a stocktake in a batch — are one question on the review list
  per stocktake while it waits; nothing is applied by itself. (Not decided
  by the counting phone's clock: a phone set wrong would hide them.)
- **§11.1, low stock names the place that still has it**: on the stock list
  (filter "low"), "Store: 96 → move 24". Another place counts when it is
  counted and has more than its own minimum; "move" is what fills this place
  to its "fill to" (or twice its minimum), at most what the other can spare.
- **§19, reports per place**: Stock → menu → "Stock per place": the stock and
  its value of every place ("on the way" while something is on it), the
  movements of a period by kind and the losses (write-offs not taken back,
  and what counting found) by reason, person and place. Values only for who
  may see costs. The main device shows every place; a counter says "as of"
  its last sync.
- **§15**: "Transfer stock" (send, receive, cancel, what became of it, "take
  from"), "Approve stocktakes" (open, review, apply, cancel — on the main
  device), "Count stock" counts in a stocktake. The list scope of the stock:
  every place or only this device's (the cashier's default). Mark `@v2.4`;
  the role editor shows them only while several places are on. "Approve
  stocktakes" is part of the owner's area (`ownerAreaPermissions`, like
  deleting invoices): never on a counter, and with users a PIN entered too
  long ago is asked again before a stocktake is opened or applied.
- **2.0b leftovers**: a purchase is received at a place of the shop's choice
  (the device's own by default), and its papers name the place while several
  places are on. A correction that is not finished is kept as a draft, like a
  delivery, and opens where it was left (the claim is asked for again). A
  deleted product that is brought back from the review list goes back into
  its group when the group is still there.
- **§19.3**: point 4, the transfer law, and point 7, an applied stocktake
  counts each product once, are `test/sync/place_sim.dart`, in the even chaos
  seeds that keep stock.

Not in 2.0c: a place per invoice line on the screen (the column is there), an
A4 transfer paper, opening a stocktake on a counter, a "count again" button
(these four came with 2.0.5), transfers between vans and their phones' own
routes (2.0d), and a stocktake of "on the way".

## What building 2.0.5 settled

Schema 16 as before, protocol 12.

- **§3, "take from" per line.** The quantity sheet has a chip "From: …" for a
  seller with "Transfer stock", for goods only. Empty = where the sale takes
  from. The line in the cart names the place when it is another one. Save
  still reads nothing more than before.
- **§10, the transfer paper in A4** is a choice of the device like the other
  A4 papers: the app language, no prices, two lines to sign on the last page.
- **§6.4, a stocktake may be opened on every device** by someone with "Approve
  stocktakes"; the review, "Apply" and "Cancel" stay on the main device.
- **§6.4, "Count again"** is a button in the review, at every difference and at
  every product two devices counted. It asks for the new number; that takes
  the place of everything counted for the product.
- **§7.3, the cost of a package.** A carton and its pieces are the same goods,
  so there is ONE average, per base unit, and a package costs the average ×
  what it holds. A second average for the package would let the same goods
  cost two things, and a sale by the piece and one by the carton would show
  different profits. What was missing is the way to TYPE it: "Correct the
  cost" now asks "the cost of": the piece, or one of the packages. 1,000 for a
  carton of 12 writes one `COST` entry of 83.333333 for the piece, kept to a
  millionth, so a sold carton costs exactly 1,000. It is also on the page of
  the package.
- **§8.3, "Correct anyway"** for a purchase that still waits for a part: the
  owner's PIN every time, a reason, a line in the log, like "Void anyway". A
  complete purchase could be corrected since 2.0.1 (its menu → "Correct").
- **§8.4, "It is one supplier"** on the review list, and "Merge with another
  supplier" in the menu of an account, now merge the two accounts: every
  currency, purchases, goods sent back and products. It can be undone
  (docs/sync-design.md, "What building 2.0.5 settled").

## What building 2.0d settled (app 2.0.6)

Schema 17, protocol 13. Not in it, as decided: scale labels.

**What to order (§11.2)**

- **"Fill up to"** is the sum of what is typed for the product's places. When
  nothing is typed it is the larger of the suggestion from sales and twice the
  minimum. The setting "Should last after it comes" (3, 7, 14, 30 days) belongs
  to the device. A supplier without delivery days counts as 1 day.
- **Days out of stock do not count (changed in 2.0.7).** 30 sold in 30 days with
  10 days of empty shelf is 1.5 per day, not 1. A product that was often out is
  suggested higher, never lower. The line says "Out of stock on 10 of 30 days".
  - Out of stock means that **no place** of the shop had any. Hours are added
    up and rounded to days.
  - A day on which it was sold although the books said zero counts as a day
    with goods: they were there, only not received yet.
  - A product that is new divides by its own days, at least 7, less the days it
    was out. It never divides by less than one day.
  - Products sold from card codes: the same, from the dates of the codes.
- **Places below zero** count as 0 there, so they hide nothing at another
  place, and the line says "count it first".
- **Never counted** = not suggested, because nobody knows what is there. It can
  be added to an order by hand.
- **The carton** is the package it was last bought in, else the largest one.
- **Prices** are on an order only when somebody who sees costs switches them
  on. They are the last ones paid. An order has one currency, the one most of
  its products were bought in; the others stay without a price and are never
  converted.

**Orders**

- An order moves no stock and writes no debt. **What is still open is never
  stored**: it is what was ordered less what the purchases that stand brought
  for that line (`purchase_items.order_item_id`). So a purchase that is voided
  opens the line again, on every device, by itself.
- Receiving from an order is a normal delivery that starts with its open
  lines. What is taken off the list stays open.
- Any device orders and cancels, connected or not. Cancelling is final. When
  part has come it cancels the rest.
- An order's number is of the device's own series, like every paper.

**Expiry (§11.3)**

- The date is on a purchase line and on a count, also a stocktake line. When a
  second shelf is added to a count, only what was counted there carries the
  date (`stock_movements.dated_thousandths`).
- A dated count takes the place of what older deliveries say about as many
  goods.
- "Write off" is per place: the estimate is for the whole shop, so the dialog
  names the places that have some, the fullest first.

**Reports (§19.1)**: expires soon, slow movers, stock on a past date, purchases
by supplier / product / month, price history, what we owe by age. Each goes to
Excel. Values need "See costs and profit", what is owed needs "Pay suppliers".
On a counter every report says as of when.

- "Stock on a past date" is valued with the average cost of that day at
  today's exchange rates.
- Purchases in other currencies are added up at the rate each was saved with.

**Import from Excel (Q20)**

- On the main device, for shops that keep stock. A row is matched by barcode,
  then code, then name. An empty cell changes nothing. The headers are
  understood in all three languages.
- **What it never changes** on a product the shop has: the unit, the currency
  of its prices, and stock that was counted already. The first two are errors
  in the preview; the last is said and left out.
- A row with an error is left out, the others are imported. New groups and
  suppliers are made by name.
- **A sale never waits.** The rows go in 10 at a time, each step a transaction
  of its own. If the app is closed half-way, the page offers to go on or to
  take back what is there.
- **Undo** covers the whole import, also days later, but only the last one.
  New products are deleted; one with stock or sales is switched off instead.
  Changed products go back to what they were, except where somebody changed
  them again since. An opening count is taken back by a movement that names it:
  the product is "not counted yet" again.
- At most 20,000 rows. Measured on the test PC: see README, "2.0.6".

**Merging duplicate products (2.0.7)** moves the lines of open orders to the
product that is kept. A line keeps its name, unit, quantity and price, because
that is what the supplier was sent. Lines that came whole or were cancelled
stay. An order that another device wrote for the merged product while it was
offline counts for the kept one.

Not in 2.0d: scale labels, and more than one import to undo.

## What building 2.0e settled (app 2.0.7)

Schema 18, protocol 14. No new permission. Without vans, distributor's phones
and archiving nothing changes for a shop.

**Vans (§16)**

- **Nothing of their own is stored.** A van is a place of kind `VAN`, loading
  it is a transfer, its sales are the invoices that name its place. Nobody
  sells below zero there unless the owner changes it. That is exact, because
  one phone sells from it.
- **Load van** starts from today's sales, from the sales of the van's last
  working day (after a day off "yesterday" sold nothing) or from the last load.
  The list can be changed; each line says what the van has and what the sender
  has. The goods are in the van when the distributor has received them.
- **End of day** shows today, by the phone's own date: sales, cash collected,
  and every product with loaded, sold, back, damaged and missing. All goods go
  back unless "Stays in the van" is chosen; one tap changes a single product.
  - It is one transaction: damaged goods are written off, a difference is a
    count with the name of the person, the rest is a transfer to the shop.
  - The shop always receives and counts it, also a shop that otherwise moves
    goods in one step.
  - It can only be ended when every load was received. A product that was
    never counted in the van and that nobody says anything about stays
    uncounted.
  - It needs "move stock", for damaged goods also "adjust stock", for a
    difference also "count stock".
- **Expected cash is hidden** when the shop hides it until the shift is closed.
  Shift and drawer are those of the phone, as before.
- **The owner's view** shows each van with its phone and the last contact.
  Everything on it is as of then. Profit per van needs "See costs and profit";
  it takes off what was damaged and missing at the van, not the expenses.

**The field copy (§16.3)**

The owner marks a device as a distributor's phone when it is added, or later on
the main device. The app offers it when a phone is given a van.

| It never gets | It keeps |
|---|---|
| Suppliers, purchases, orders, what the shop owes, recurring expenses | Products, packages and selling prices |
| Costs, everywhere: products, sold lines, card batches, movements, archived days | Customers and what they owe |
| Stock, counts, transfers and minimum levels of other places | Invoices, **all of them**, without costs |
| The activity log and expenses of other devices, the cash in their drawers | Names of users, roles and places; which shifts there were |

- **On that phone** there is no profit, no suppliers and no purchases, for the
  Owner too. A stock list shows its own place. "Sell below cost" cannot be
  warned about, because the phone does not know the cost.
- **What it sells still has a cost**: the main device adds it when the sale
  arrives.
- **A device that is made one** first sends everything it has. Then it forgets
  the rest in small steps, so a sale never waits. Its file is rewritten at the
  next start of the app, which ends the traces of what was deleted earlier.
  That needs free storage of twice the database; without it the traces stay in
  unused parts of the file, where no screen shows them.
- **It never becomes the main device**, because it does not hold the whole
  shop. If the main device is lost, use another device or a backup. The owner
  can give it the whole shop again; it may become the main device after it
  has synced.
- **Given another van**, it forgets the old one and gets the new one at the
  next contact.
- **Its backup** is not a backup of the shop. The backup page says so; restoring
  one is not refused.
- **When the main device was lost just after a change** and the new one had not
  heard of it: a phone made a distributor's stays one. A phone that had just
  got the whole shop again becomes a distributor's phone once more, and the
  owner switches it again.

**Archiving a year (§18.3)**

- With an invoice go its sale, void and return movements. `archived_stock` keeps
  their sum per product and place, how many were sold and when last. **Stock =
  movements + archived sums**, on every device.
- **A movement dated after the period stays**, for example a return in January
  of a sale in December. So the average cost and "stock on a past date" stay
  exact from the end of the archived year on.
- **The average cost** of the year's end is written first, before anything is
  removed. Later calculations start there.
- It runs in the small steps of the archive. Closed half-way, it goes on at the
  next start.
- **It is refused** while a stocktake that was started in the period is open.
- **What cannot be told any more**: stock on a day before the end of the
  archived year. The report starts after it, and the list of movements says
  that sales and returns before it were archived. Archived days are not split
  per van.
- A year that was archived before 2.0.7 keeps its movements.

**Not in 2.0e:** vans live from the field (cloud 3.0c), and a map or a route.
