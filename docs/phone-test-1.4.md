# Phone test: several devices in one shop (1.4.0 + 1.4.1 + 1.4.2)

One pass over everything the three phases built, on real phones, ordered so
that a failure points at one phase. Each step carries a tag:

| Tag | Phase | App | What it covers |
|---|---|---|---|
| **[a]** | 1.4a | 1.4.0 | pairing, the shop's data coming down, roles, the connection |
| **[b]** | 1.4b | 1.4.1 | a client's work going up, credit, reports by device, the rules of a paired shop |
| **[c]** | 1.4c | 1.4.2 | cards on clients, the review list, questions to the main device, the three fixes |

A step that fails belongs to the phase of its tag. Stop at the first failure
of a part and note the step number: later steps build on earlier ones.

## What is needed

- Three Android phones on the same Wi-Fi: **A** (becomes the main device),
  **B** and **C** (counters). Part 1 needs only A and B.
- The same build — 1.4.2 (10) — on all three, and a license for at least
  three devices on A. *If step 2 or 3 says "License for one device" or "no
  free place", it is the license, not a bug.*
- On A, before starting: a few products with prices; one **card product**
  ("sold from code stock") with **60 codes** loaded, and a second one with
  **6 codes**; one customer **Ahmad** with a credit limit (for example
  50,000); a receipt printer if cards are to be printed.
- No PIN on A at the start. Step 31 sets one.
- B and C may hold old data: joining backs it up first.

**Do not change a phone's date to hurry anything.** Putting the date back
afterwards looks like a clock that was turned back, which licensing treats
as tampering. The one test that needs days (Part 4) is left running.

How to make a phone "offline" in these steps: turn its Wi-Fi off (not
airplane mode on A, which would also stop the main device).

---

## Part 1 — two phones: the basics (A + B)

### Pairing and the shop's data coming down

1. **[a]** On B, before anything: Settings shows one new tile, "Devices &
   sync" → "This phone works on its own". Nothing else is new.
2. **[a]** On A: Settings → Devices & sync → "Make this phone the main
   device" → confirm. *Expect:* "This phone is the main device", an address
   ("The other phones reach it at …"), a notification that stays, "Devices
   in use: 1 of 3".
3. **[a]** On A: "Add a device" (a QR code with a countdown). On B: Devices
   & sync → "Join a shop" → "Scan the code". *Expect on B:* "Replace this
   phone's data?" → "Back up and join" → the backup file is named and is in
   Download/Souqi/Backups. *Expect on A:* "Add «…» to this shop?" → "Add".
   *Expect on B:* progress to "This phone joined the shop"; products,
   prices, customers and invoices are A's.
4. **[a]** On A change a price and add a product. *Expect on B within a few
   seconds:* both are there. The chip on B's Home says "Synced"; A's says
   "Main device · 1 connected".
5. **[a]** On B: Settings. *Expect:* the shop's settings are greyed under
   "Changed on the main device only"; printer, language and backup of this
   phone are open. A tap on a greyed row says where it is changed and
   nothing moves.
6. **[a]** Turn B's Wi-Fi off. *Expect:* chip "Offline" within about a
   minute; B still opens everything. Wi-Fi on: "Synced" again by itself.
7. **[a]** Close Souqi on A (swipe it away), wait a minute, open it.
   *Expect:* B goes "Offline", then finds A again without anybody tapping.
8. **[a]** Type the code instead of scanning: only if a camera is broken —
   "Type the code instead" with the address and code A shows.

### A client's work going up

9. **[b]** Both connected. On B sell two products for cash, one tap on
   Save. *Expect on A within seconds:* the invoice, with its lines, once;
   its number carries B's prefix (for example "B-1" or "D1-1").
10. **[b]** B offline. Sell three more. *Expect on B:* the chip says "3
    waiting"; Devices & sync says "Waiting to upload: 3". Wi-Fi on.
    *Expect:* the count goes to 0 by itself; A has each of the three once.
11. **[b]** B offline, one sale, Wi-Fi on, and **force-stop Souqi on B**
    the moment the chip says "Syncing…". Open it again. *Expect:* the sale
    is on A exactly once.
12. **[b]** On A: Statistics. *Expect:* a device filter — "All devices", A,
    B — and B's sales under B. On B the same page says "This phone's
    figures only…".
13. **[b]** On B: open a shift, record an expense (2,000), close the shift
    with a count. *Expect on A:* the shift under B in the shift list, the
    expense under B in the expenses and in the profit report.
14. **[c] fix 2.** On A: edit that expense (2,000 → 2,500). *Expect:* with
    the device filter on **B** the expense is still listed, at 2,500 — and
    not under A. The audit log (A) has "expense edited", stamped with A and
    its user. On B after a sync: the same.

### Credit

15. **[b]** Both connected. On B sell to Ahmad on credit (10,000).
    *Expect:* Ahmad's balance is 10,000 on B and on A.
16. **[b]** On B take a payment from Ahmad (4,000), print the receipt.
    *Expect:* balance 6,000 on both; the receipt number carries B's prefix.
17. **[b]** B offline. Open a credit sale to Ahmad. *Expect:* the payment
    sheet says "Balance as of HH:MM — this device is offline". Save it.
    Wi-Fi on: the balance is the same on both.
18. **[b]** On A: Settings → "The shop's other devices" → "Credit sales on
    an offline device" → "Require a manager's approval". This rule looks at
    a device that has not synced **for over an hour**: leave B offline for
    an hour (or come back to this step later), then sell on credit to Ahmad
    on B. *Expect:* "…needs a manager's approval" and the PIN (after step
    31) before it saves. Put the rule back to "Warn only".

### Corrections

19. **[b]** B offline: make a sale and void it at once. *Expect:* allowed
    (the main device never saw it). Wi-Fi on: A gets the sale already
    voided.
20. **[b]** A sale of B's that is on A: with B **offline**, try to void it
    on B. *Expect:* refused with a sentence about connecting to the main
    device, before any reason or PIN is asked. Wi-Fi on: the void works
    and shows on A.
21. **[b]** On B open an invoice that **A** made and try to void or return
    it. *Expect:* "This invoice was made on another device. It is voided or
    returned on the main device."
22. **[c]** The payment of step 16 (it is on A). On B, connected: open it
    in Ahmad's ledger → Reverse entry → reason → done. *Expect:* reversed
    on B and A, balance back to 10,000 + step 17. Then B **offline**, try
    to reverse another entry that is on A. *Expect:* "This entry is already
    on the main device. To reverse it, this device must be connected…".

### The number prefix (fix 1)

23. **[c] fix 1.** On B, **offline**: Settings → This device → Number
    prefix. *Expect:* no box opens; "The main device gives the prefix.
    Connect this device to the main device, then change it."
24. **[c] fix 1.** B connected: set the prefix to **K**. *Expect:* accepted;
    the next invoice on B is "K-…"; Devices & sync on A shows B with
    "Prefix K". Now on A: Settings → This device → try **K**. *Expect:*
    refused ("A device of the shop uses or has used K"). On B try A's own
    prefix (set A's to **M** first). *Expect:* refused the same way.

### Cards on a counter

25. **[c]** On A: Card stock. *Expect:* a card "Cards on each device" with
    A ("This device (main)": Sold / Left) and B ("Handed over: 10 · Sold: 0
    · Left: 10"), and "Cards handed at a time, per product: 10". On B: Card
    stock shows the shop's stock and "On this device: 10"; loading, voiding
    and "return to stock" are greyed.
26. **[c]** B **offline**. Sell 3 cards of the first product, print.
    *Expect:* Save does not wait; the receipt prints three codes that are
    among the codes loaded on A; "On this device: 7".
27. **[c]** Wi-Fi on. *Expect on A:* the three codes are sold, on B's
    invoice; B's line says "Sold: 3 · Left: 7". Nothing more is handed yet
    (7 of 10 is not under half). Sell 3 more on B (4 left). *Expect within
    seconds, connected:* B is back to 10 ("Handed over" grows by 6).
28. **[c]** B offline. Sell cards until none is left. *Expect:* the sale
    screen says "None on this device" on the product, and a scan or a tap
    says "…no cards left on this device. More come when it reaches the main
    device." — not "out of stock". A can still sell the same product.
    Wi-Fi on: B has 10 again.
29. **[c]** On A: "Change how many" → 5. *Expect:* B is topped up to 5 from
    now on (it keeps what it already holds). → "None": B is handed no more;
    put it back to 10.
30. **[c]** On A: B's menu in "Cards on each device" → "Take its cards
    back" → confirm. *Expect:* B, connected, drops to "On this device: 0"
    within seconds; A's own "Left" grows by that many; B's line says "Cards
    taken back — it is handed none". → "Give it cards again": B has 10
    again within seconds, **without** reconnecting.

### The PIN

31. **[a][b]** On A set a PIN (Settings → security). *Expect on B after a
    sync:* the same PIN opens what asks for one; B cannot change it
    ("…chosen on the main device").

---

## Part 2 — three phones (A + B + C)

32. **[a]** Add C like step 3. *Expect:* "Devices in use: 3 of 3"; C has its
    own prefix; C gets a block of 10 cards **[c]**. A fourth phone is
    refused with "no free place" (only if one is at hand).
33. **[b]** B and C both sell at the same time, three sales each, one of
    them offline. *Expect on A:* six invoices, each once, B's and C's
    numbers never mixed up; the device filter separates them.

### What two devices decided differently — the review list

For each of these, look at A's Home afterwards: a card **"To review"** with
a count; it opens the list (also under Devices & sync).

34. **[b][c]** *Two prices.* B offline: change the price of "Tea" to 2,000.
    On A, a minute later: change it to 2,500. B online. *Expect:* 2,500
    everywhere (the later change). **[c]** "To review": "«Tea» was changed
    on two devices … What lost: Price 2,000", device B. "Put back what
    lost" → 2,000 on every device; the line leaves the list.
35. **[c]** *One barcode, two products.* B and C offline: each creates a
    new product with the **same** barcode. Both online. *Expect:* both
    products exist; one has no barcode; the list says which, with "Give it
    to this one".
36. **[b][c]** *Over the limit from two devices.* Ahmad's limit 50,000. B
    and C offline: each sells him 30,000 on credit (each is within the
    limit as that phone knows it). Both online. *Expect:* both sales stand;
    balance on every device is the sum; the list says "«Ahmad» is over the
    credit limit — Balance … · Limit …", with "OK" only.
37. **[c]** *Deleted here, sold there.* B offline: delete product "Sugar".
    C: sell "Sugar". Both online. *Expect:* the sale stands; "Sugar" is
    back on B, switched off; the list says "«Sugar» was deleted here and
    sold on another device" with "Put it on sale again".
38. **[c]** *Deleted on the main device, sold on a counter.* C offline. A
    deletes product "Salt". C sells "Salt". C online. *Expect:* the sale is
    on A with its name and price; "Salt" stays deleted; the list says "«Salt»
    was sold after it was deleted".
39. **[c]** Tap "Keep" on one line and "Put back" on another. *Expect:* the
    count on Home goes down each time; the audit log on A has "Review list:
    decision" for both.

### One ledger entry, two devices

40. **[c]** A takes a payment from Ahmad (5,000); B and C are connected and
    have it. On **B**: open it → Reverse entry — and leave the reason box
    open. On **C**: try to reverse the same entry. *Expect on C, at once:*
    "«B» is not finished with this entry…" — no reason asked, no PIN,
    nothing left waiting. On **A**: try it too. *Expect:* refused the same
    way.
41. **[c]** On B press Cancel. On C try again. *Expect:* now it works; the
    entry is reversed once on all three phones and Ahmad's balance is the
    same on all three. On B try once more: the entry shows as reversed (or
    "This entry was already reversed on another device").

### The last cards

42. **[c]** The second card product has 6 codes. *Expect on A's card
    stock:* A, B and C each hold a share of the 6, and the shares add up
    to 6. B and C offline: both sell that product until "None on this
    device". A sells its own. *Expect, all online:* **6 sold in all, never
    7**; on A's code list every code of that product is sold exactly once,
    each with one invoice number.

### Removing a device, and a lost one

43. **[b][c]** C connected, everything uploaded. On A: Devices & sync → C →
    "Remove from the shop". *Expect:* the plain question; after "Remove", C
    says it was removed; **[c]** on A the cards C held are A's again (A's
    "Left" grows, nothing is frozen, "To review" does not grow).
44. **[a]** C: "Leave the shop", then join again (step 3). It gets a block
    of cards again.
45. **[b]** C offline with one unsent sale. On A remove C. *Expect:* the
    warning that it could not be asked / what would be lost, the tick "I
    understand…", "Remove anyway". **Do not remove yet — cancel.** C
    online, sale uploaded.
46. **[c]** *A lost device.* C **offline** (it holds 10 cards). On A remove
    C. *Expect:* the question also says "Unsold cards «C» still holds: 10.
    They are frozen — nobody sells them — until you decide about them in
    Card stock." Remove anyway. *Expect on A:* "To review" +1: "Cards
    frozen with «C»"; Card stock shows C as "removed" with "Frozen: 10";
    A cannot sell those 10.
47. **[c]** On C, still offline: sell 2 cards. Wi-Fi on. *Expect on C:*
    "This phone was removed from the shop…". *Expect on A:* "Frozen: 8";
    the 2 are sold, under C, with C's invoice numbers; the audit log has
    "Card sales of a removed device recorded".
48. **[c]** On A: "To review" → "Cards frozen with «C»" → "Release to this
    device". *Expect:* a plain question, then the **PIN**; afterwards the 8
    are A's and can be sold; the audit log has "Frozen cards released to
    the main device". (Try "Keep frozen" first on another run: PIN, an
    audit line, nothing moves, and the release is still offered in Card
    stock.)
49. **[c]** *Optional — a card sold twice is found.* Repeat 46 with a fresh
    C; **release first**, sell all of A's cards of that product on A, sell
    one on the offline C, then bring C back. *Expect on A:* "To review": "A
    card of «…» was sold twice — Invoices … and …".
50. **[b][c]** C joined again, connected, holding cards: on **C** "Leave the
    shop". *Expect:* it leaves without a warning; on A the cards it held
    are A's again. With an unsent sale on C instead: "Not everything is on
    the main device" and the way to upload first.

### The main device restarts

51. **[c]** While B is selling cards: force-stop Souqi on A; B sells 4 more
    cards and a credit sale; open Souqi on A. *Expect:* B reconnects by
    itself, everything arrives once, B's block is filled again.
52. **[a][c]** On A: "Stop sharing" with devices still in the shop.
    *Expect:* "Remove the other devices first". (After removing all, the
    question names how many cards are frozen with removed devices and what
    stopping means for them. Only do this at the very end.)

---

## Part 3 — updating from 1.4.1 (only if the phones still run 1.4.1)

53. **[c]** A on 1.4.2, B still on 1.4.1, paired. *Expect on B:* "This
    phone and the main device have different versions of Souqi. Update
    Souqi on the older one…" — no error, and B keeps selling ("N waiting").
    The other way round (A on 1.4.1, B on 1.4.2): the same sentence on B.
54. **[c]** Update B to 1.4.2 and open it. *Expect:* connected within a
    minute; what waited is on A once; B keeps the prefix it had (unless
    another device had the same one: then the first to connect keeps it
    and the other gets a free one); B gets its block of cards.
55. **[c]** Joining with a 1.4.1 phone at a 1.4.2 main device: "…different
    versions of Souqi. Update Souqi on the older one and try again. Nothing
    on this phone was changed."

---

## Part 4 — needs days: leave it running

56. **[b]** On A: Settings → "The shop's other devices" → "Stop selling
    without the main device" → 7 days. Sync C, then keep C away from the
    shop's Wi-Fi. *Expect on C from day 4:* a line on Home and on the sale
    screen, "3 days left: connect this device to the main device".
57. **[c] fix 3.** Tap "Hide for today". Force-stop Souqi on C and open it
    again. *Expect:* still hidden that day. *Next day:* the line is back
    ("2 days left").
58. **[b]** Day 7: C's sale screen is the page "Selling is stopped on this
    device"; everything can still be opened and printed. "Owner: allow 7
    more days" → PIN → C sells again.
59. **[c]** Bring C back to the Wi-Fi. *Expect on A:* "To review": "«C»
    kept selling without the main device — It was allowed to sell until
    …", with who approved it.

---

## If something fails

Write down: the step number, which phone, what it said (a photo of the
screen), and whether "Sync now" changed anything. Then Settings → About →
"Share error log" on **both** phones involved. A step tagged **[a]** means
1.4.0's part is at fault, **[b]** 1.4.1's, **[c]** 1.4.2's; a step with two
tags says which half of the step belongs to which.
