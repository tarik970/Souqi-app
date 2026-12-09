# Phone test: several devices in one shop (1.4.0 + 1.4.1 + 1.4.2 + 1.4.3)

One pass over everything the four phases built, on real phones, ordered so
that a failure points at one phase. Each step carries a tag:

| Tag | Phase | App | What it covers |
|---|---|---|---|
| **[a]** | 1.4a | 1.4.0 | pairing, the shop's data coming down, roles, the connection |
| **[b]** | 1.4b | 1.4.1 | a client's work going up, credit, reports by device, the rules of a paired shop |
| **[c]** | 1.4c | 1.4.2 | cards on clients, the review list, questions to the main device, the three fixes |
| **[d]** | 1.4d | 1.4.3 | a removed phone hands its work in, corrections on any device, accounts and renewals on counters, merged customers, a deleted product made again, cards handed by hand, "check the connection", checking everything again, archive and restore with devices, changing the main device |

A step that fails belongs to the phase of its tag. Stop at the first failure
of a part and note the step number: later steps build on earlier ones. Where
1.4.3 changed what an older step expects, the step says so ("since 1.4.3").

## What is needed

- Three Android phones on the same Wi-Fi: **A** (becomes the main device),
  **B** and **C** (counters). Part 1 needs only A and B. Part 6 needs a
  fourth phone **D** that holds nothing important (it is replaced into the
  shop).
- The same build — 1.4.3 (11) — on all of them, and a license for at least
  three devices on A. *If step 2 or 3 says "License for one device" or "no
  free place", it is the license, not a bug.*
- On A, before starting: a few products with prices; one **card product**
  ("sold from code stock") with **60 codes** loaded, and a second one with
  **6 codes**; one customer **Ahmad** with a phone number (for example
  0944123456) and a credit limit (for example 50,000); one **service
  product** with a renewal period (for accounts); a receipt printer if cards
  are to be printed.
- No PIN on A at the start. Step 42 sets one.
- B and C may hold old data: joining backs it up first.
- **Part 5 archives a year and restores a backup.** Do it only on a test
  shop, never on the shop's real data.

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
   nothing moves. **[d]** Units, currencies, users and the shop's settings
   are still greyed on B in 1.4.3; customers' **accounts** are not (step 24).
6. **[a]** Turn B's Wi-Fi off. *Expect:* chip "Offline" within about a
   minute; B still opens everything. Wi-Fi on: "Synced" again by itself.
7. **[a]** Close Souqi on A (swipe it away), wait a minute, open it.
   *Expect:* B goes "Offline", then finds A again without anybody tapping.
8. **[a]** Type the code instead of scanning: only if a camera is broken —
   "Type the code instead" with the address and code A shows.

### Check the connection

9. **[d]** On B, connected: Devices & sync → "Check the connection".
   *Expect:* the verdict "connected", an answer time of some tens of ms,
   "Found by: …", and that the two clocks agree (or a small difference with
   "Nothing to fix: times on receipts follow the main device"). Nothing on
   the page can change anything.
10. **[d]** "Copy the report", paste it into a chat. *Expect:* plain text;
    no customer, no price, no key, only the first 4 characters of the
    shop's id.
11. **[d]** Close Souqi on A, then check again on B. *Expect:* "not found"
    with the battery-saver hint that names the main device's notification.
    Open Souqi on A again. On A: "Check the connection". *Expect:* its
    addresses and port, "notification: on", and B "connected now, from
    192.168.…".
12. **[d]** *Optional, if a router with a guest network is at hand:* put A
    and B on the guest network with device isolation on. *Expect on B:*
    "The main device is on this Wi-Fi, but it cannot be reached." with the
    AP-isolation and hotspot hints; B still sells. Put both back on the
    main Wi-Fi.
13. **[d]** On B: Devices & sync → "Check everything against the main
    device". *Expect:* "Everything on this phone matches the main device."
    Wi-Fi off and try again: "Not connected to the main device…".

### A client's work going up

14. **[b]** Both connected. On B sell two products for cash, one tap on
    Save. *Expect on A within seconds:* the invoice, with its lines, once;
    its number carries B's prefix (for example "B-1" or "D1-1").
15. **[b]** B offline. Sell three more. *Expect on B:* the chip says "3
    waiting"; Devices & sync says "Waiting to upload: 3". Wi-Fi on.
    *Expect:* the count goes to 0 by itself; A has each of the three once.
16. **[b]** B offline, one sale, Wi-Fi on, and **force-stop Souqi on B**
    the moment the chip says "Syncing…". Open it again. *Expect:* the sale
    is on A exactly once.
17. **[b]** On A: Statistics. *Expect:* a device filter — "All devices", A,
    B — and B's sales under B. On B the same page says "This phone's
    figures only…".
18. **[b]** On B: open a shift, record an expense (2,000), close the shift
    with a count. *Expect on A:* the shift under B in the shift list, the
    expense under B in the expenses and in the profit report.
19. **[c] fix 2.** On A: edit that expense (2,000 → 2,500). *Expect:* with
    the device filter on **B** the expense is still listed, at 2,500 — and
    not under A. The audit log (A) has "expense edited", stamped with A and
    its user. On B after a sync: the same.

### Credit

20. **[b]** Both connected. On B sell to Ahmad on credit (10,000).
    *Expect:* Ahmad's balance is 10,000 on B and on A.
21. **[b]** On B take a payment from Ahmad (4,000), print the receipt.
    *Expect:* balance 6,000 on both; the receipt number carries B's prefix.
22. **[b]** B offline. Open a credit sale to Ahmad. *Expect:* the payment
    sheet says "Balance as of HH:MM — this device is offline". Save it.
    Wi-Fi on: the balance is the same on both.
23. **[b]** On A: Settings → "The shop's other devices" → "Credit sales on
    an offline device" → "Require a manager's approval". This rule looks at
    a device that has not synced **for over an hour**: leave B offline for
    an hour (or come back to this step later), then sell on credit to Ahmad
    on B. *Expect:* "…needs a manager's approval" and the PIN (after step
    42) before it saves. Put the rule back to "Warn only".

### Accounts and renewals on a counter

24. **[d]** B **offline**: open Ahmad → add an account on the service
    product, then renew it (a sale). *Expect:* nothing is greyed (before
    1.4.3 accounts and renewals were the main device's); Save does not wait;
    the due date moves on B at once. Wi-Fi on. *Expect on A:* the account,
    the renewal invoice and the same due date.
25. **[d]** On B void that renewal (connected). *Expect:* the account's due
    date goes back, on B and on A.

### Corrections

26. **[b]** B offline: make a sale and void it at once. *Expect:* allowed
    (the main device never saw it). Wi-Fi on: A gets the sale already
    voided.
27. **[b]** A sale of B's that is on A: with B **offline**, try to void it
    on B. *Expect:* refused with a sentence about connecting to the main
    device, before any reason or PIN is asked. Wi-Fi on: the void works
    and shows on A.
28. **[d]** *Since 1.4.3 (before: refused on a counter).* On B, connected,
    open an invoice that **A** made → Void. *Expect:* the reason dialog
    opens. Press Cancel. On A void the same invoice. *Expect:* it works (B
    let go of it when it cancelled).
29. **[d]** On B return part of another invoice of A's, connected.
    *Expect:* the return paper carries **B's** prefix and the refund comes
    out of B's drawer; A shows the return once.
30. **[d]** B offline: try to void or return an invoice of A's. *Expect:*
    "connect to the main device" at once — no reason, no PIN asked.
31. **[c]** The payment of step 21 (it is on A). On B, connected: open it
    in Ahmad's ledger → Reverse entry → reason → done. *Expect:* reversed
    on B and A, balance back to 10,000 + step 22. Then B **offline**, try
    to reverse another entry that is on A. *Expect:* "This entry is already
    on the main device. To reverse it, this device must be connected…".

### The number prefix (fix 1)

32. **[c] fix 1.** On B, **offline**: Settings → This device → Number
    prefix. *Expect:* no box opens; "The main device gives the prefix.
    Connect this device to the main device, then change it."
33. **[c] fix 1.** B connected: set the prefix to **K**. *Expect:* accepted;
    the next invoice on B is "K-…"; Devices & sync on A shows B with
    "Prefix K". Now on A: Settings → This device → try **K**. *Expect:*
    refused ("A device of the shop uses or has used K"). On B try A's own
    prefix (set A's to **M** first). *Expect:* refused the same way.

### Cards on a counter

34. **[c]** On A: Card stock. *Expect:* a card "Cards on each device" with
    A ("This device (main)": Sold / Left) and B ("Handed over: 10 · Sold: 0
    · Left: 10"), and "Cards handed at a time, per product: 10". On B: Card
    stock shows the shop's stock and "On this device: 10"; loading, voiding
    and "return to stock" are greyed (**[d]** still greyed in 1.4.3).
35. **[c]** B **offline**. Sell 3 cards of the first product, print.
    *Expect:* Save does not wait; the receipt prints three codes that are
    among the codes loaded on A; "On this device: 7".
36. **[c]** Wi-Fi on. *Expect on A:* the three codes are sold, on B's
    invoice; B's line says "Sold: 3 · Left: 7". Nothing more is handed yet
    (7 of 10 is not under half). Sell 3 more on B (4 left). *Expect within
    seconds, connected:* B is back to 10 ("Handed over" grows by 6).
37. **[d]** *A wrong card sold on a counter.* B **offline**: sell 1 card,
    then void that sale with "back to stock". *Expect:* the void is allowed
    offline (B's own sale, not yet on A); the card is sellable on B again at
    once ("On this device" grows by 1), and never on A. Sell 1 more card on
    B and **return** it "as used". *Expect, after Wi-Fi on:* that code is
    void on A and B and never sold again.
38. **[c]** B offline. Sell cards until none is left. *Expect:* the sale
    screen says "None on this device" on the product, and a scan or a tap
    says "…no cards left on this device. More come when it reaches the main
    device." — not "out of stock". A can still sell the same product.
    Wi-Fi on: B has 10 again.
39. **[c]** On A: "Change how many" → 5. *Expect:* B is topped up to 5 from
    now on (it keeps what it already holds). → "None": B is handed no more;
    put it back to 10.
40. **[c]** On A: B's menu in "Cards on each device" → "Take its cards
    back" → confirm. *Expect:* B, connected, drops to "On this device: 0"
    within seconds; A's own "Left" grows by that many; B's line says "Cards
    taken back — it is handed none". → "Give it cards again": B has 10
    again within seconds, **without** reconnecting.
41. **[d]** *Cards by hand.* On A: B's menu → "Hand it cards…" → the first
    card product, 5 → "Hand over" → PIN (once one is set). *Expect:* "5
    cards handed to «B»…"; B, connected, has 5 more within seconds, without
    reconnecting; the audit log on A has the hand-over. Ask for more than A
    holds: *Expect:* "Handed to «B»: … of the … asked for — the main device
    had no more."

### The PIN

42. **[a][b]** On A set a PIN (Settings → security). *Expect on B after a
    sync:* the same PIN opens what asks for one; B cannot change it
    ("…chosen on the main device").

---

## Part 2 — three phones (A + B + C)

43. **[a]** Add C like step 3. *Expect:* "Devices in use: 3 of 3"; C has its
    own prefix; C gets a block of 10 cards **[c]**. A fourth phone is
    refused with "no free place" (only if one is at hand).
44. **[b]** B and C both sell at the same time, three sales each, one of
    them offline. *Expect on A:* six invoices, each once, B's and C's
    numbers never mixed up; the device filter separates them.

### What two devices decided differently — the review list

For each of these, look at A's Home afterwards: a card **"To review"** with
a count; it opens the list (also under Devices & sync).

45. **[b][c]** *Two prices.* B offline: change the price of "Tea" to 2,000.
    On A, a minute later: change it to 2,500. B online. *Expect:* 2,500
    everywhere (the later change). **[c]** "To review": "«Tea» was changed
    on two devices … What lost: Price 2,000", device B. "Put back what
    lost" → 2,000 on every device; the line leaves the list.
46. **[c]** *One barcode, two products.* B and C offline: each creates a
    new product with the **same** barcode. Both online. *Expect:* both
    products exist; one has no barcode; the list says which, with "Give it
    to this one". **[d]** Repeat with the **same name, unit and kind** on
    both: *Expect:* one product only, nothing on the list.
47. **[b][c]** *Over the limit from two devices.* Ahmad's limit 50,000. B
    and C offline: each sells him 30,000 on credit (each is within the
    limit as that phone knows it). Both online. *Expect:* both sales stand;
    balance on every device is the sum; the list says "«Ahmad» is over the
    credit limit — Balance … · Limit …", with "OK" only.
48. **[c]** *Deleted here, sold there.* B offline: delete product "Sugar".
    C: sell "Sugar". Both online. *Expect:* the sale stands; "Sugar" is
    back on B, switched off; the list says "«Sugar» was deleted here and
    sold on another device" with "Put it on sale again".
49. **[c][d]** *Deleted on the main device, sold on a counter.* C offline.
    A deletes product "Salt". C sells "Salt". C online. *Expect:* the sale
    is on A with its name and price; "Salt" stays deleted; the list says
    "«Salt» was sold after it was deleted" **[d]** with "Bring «Salt»
    back". Tap it. *Expect:* one "Salt" on every device, and C's sale is
    under it.
50. **[d]** *Made again instead.* Repeat 49 with "Pepper", but instead of
    "Bring it back", make "Pepper" again on A **with the same barcode**.
    *Expect:* the review line closes by itself; one "Pepper" on every
    device with C's sale under it.
51. **[c]** Tap "Keep" on one line and "Put back" on another. *Expect:* the
    count on Home goes down each time; the audit log on A has "Review list:
    decision" for both.

### The same customer twice

52. **[d]** C offline: add a customer "Abu Ali" with phone **0944 123
    456** (Ahmad's number, typed differently). Sell to Abu Ali on credit
    (5,000). C online. *Expect on A:* "To review": "The same customer
    twice?" — "«Abu Ali» was added with the phone number … «Ahmad» already
    has that number." with "They are one — merge" and "They are two
    people".
53. **[d]** Before tapping: C offline again, sell to Abu Ali on credit once
    more (1,000). Now on A tap "They are one — merge" → PIN. *Expect:*
    "Merged into «Ahmad»…"; Ahmad owes his balance + 5,000 on all three
    phones; Abu Ali is switched off and owes 0; Abu Ali's invoices and
    account are under Ahmad. C online: *Expect:* the 1,000 lands on
    **Ahmad** too, on every phone.
54. **[d]** On A take a payment from Ahmad (2,000). Then open Abu Ali (or
    Ahmad) → "Undo merge" → the question → PIN. *Expect:* "The merge was
    undone."; Abu Ali owes 6,000 again; Ahmad owes what he owed before the
    merge minus the 2,000 he paid after it ("Payments taken from «Ahmad»
    since then stay with «Ahmad»"); the same on all three phones.

### One account renewed on two devices

55. **[d]** B and C offline: both renew the **same** account of Ahmad's.
    Both online. *Expect:* both invoices stand; the account is paid two
    periods ahead (one per payment), the same on every phone; "To review":
    "Account renewed on two devices" with "OK" only.
56. **[d]** On A void one of the two renewals. *Expect:* one period comes
    off, on every phone.

### One ledger entry, two devices

57. **[c]** A takes a payment from Ahmad (5,000); B and C are connected and
    have it. On **B**: open it → Reverse entry — and leave the reason box
    open. On **C**: try to reverse the same entry. *Expect on C, at once:*
    "«B» is not finished with this entry…" — no reason asked, no PIN,
    nothing left waiting. On **A**: try it too. *Expect:* refused the same
    way.
58. **[c]** On B press Cancel. On C try again. *Expect:* now it works; the
    entry is reversed once on all three phones and Ahmad's balance is the
    same on all three. On B try once more: the entry shows as reversed (or
    "This entry was already reversed on another device").

### One invoice, two devices

59. **[d]** A cash sale on A. On **B** tap Void and stop at the
    confirmation. On **C** tap Void on the same invoice. *Expect on C, at
    once:* "«B» is not finished with this invoice…". On **A** too, before
    any dialog. Confirm on B. *Expect:* voided on all three within seconds;
    C now says it is voided already.
60. **[d]** A credit sale to Ahmad on C; void it on **B** (connected).
    *Expect:* Ahmad's balance drops once, the same on all three.
61. **[d]** A card sale on B; void it on **C** with "back to stock".
    *Expect:* after C syncs the card is in **A's** stock (not B's, not
    C's); no counter sells it twice.
62. **[d]** On B, connected, return a card line of a sale **C** made, "as
    used". *Expect:* that code is void on every phone and never sold again.

### The last cards

63. **[c]** The second card product has 6 codes. *Expect on A's card
    stock:* A, B and C each hold a share of the 6, and the shares add up
    to 6. B and C offline: both sell that product until "None on this
    device". A sells its own. *Expect, all online:* **6 sold in all, never
    7**; on A's code list every code of that product is sold exactly once,
    each with one invoice number.

### Removing a device, and a lost one

64. **[b][c]** C connected, everything uploaded. On A: Devices & sync → C →
    "Remove from the shop". *Expect:* the plain question; after "Remove", C
    says it was removed; **[c]** on A the cards C held are A's again (A's
    "Left" grows, nothing is frozen, "To review" does not grow).
65. **[a]** C: "Leave the shop", then join again (step 3). It gets a block
    of cards again.
66. **[b][d]** C offline with two sales and an expense not sent. On A
    remove C. *Expect (since 1.4.3):* the question says that what C has not
    sent **is not lost** — "the next time that phone reaches the main
    device it hands it in, and it shows under 'To review'" — and the tick
    "I understand: until that phone reaches the main device again, what it
    has not sent is not in the shop's books." Remove.
67. **[d]** *The removed phone hands in.* C Wi-Fi on. *Expect on C:* the
    banner "This phone was removed from the shop" — first handing in, then
    "… records were handed in to the main device. Nothing was lost."; C
    stops trying to connect. *Expect on A:* the two sales and the expense
    once, under C; "To review" has each of them ("Received from a removed
    device") and one card "OK for all of «C»". Tap it: all clear in one
    tap.
68. **[d]** On C try to sell. *Expect:* refused: "This phone was removed
    from the shop. Use it on its own (Leave the shop) or join the shop
    again." Everything can still be opened and printed. C → Leave the shop:
    *Expect:* no warning about lost work. Join again (step 3).
69. **[c][d]** *A lost device.* C **offline** (it holds 10 cards). On A
    remove C. *Expect:* the question also says the cards C holds are
    frozen. Remove. *Expect on A:* "To review" +1: "Cards frozen with
    «C»"; Card stock shows C as "removed" with "Frozen: 10"; A cannot sell
    those 10.
70. **[c][d]** On C, still offline: sell 2 cards. Wi-Fi on. *Expect on C:*
    it hands in (step 67), the 2 card sales with it. *Expect on A:*
    "Frozen: 8"; the 2 are sold, under C, with C's invoice numbers.
71. **[d]** On A: "To review" → "Cards frozen with «C»" → "Decide…".
    *Expect (since 1.4.3):* the dialog **starts on "Keep frozen"**, and
    before any PIN it says plainly: «C» handed in everything and can no
    longer sell these cards. Press confirm with "Keep frozen": nothing
    moves. Open it again, choose "Release to this device", confirm → PIN.
    *Expect:* the 8 are A's and can be sold. **On another run, release
    before C comes back:** the dialog shows the double-sale warning ("If
    «C» still sells this card, the card released here and sold again is
    sold twice…") in place of the "handed in" sentence.
72. **[c][d]** *Optional — a card sold twice is found.* Repeat 69 with a
    fresh C; **release first** (step 71), sell all of A's cards of that
    product on A, sell one on the offline C, then bring C back. *Expect on
    A:* "To review": "A card of «…» was sold twice — Invoices … and …" —
    **once**, even if C's connection is cut and it tries again; both sales
    stand.
73. **[d]** *Optional — removed while holding an invoice.* On B open Void
    on an invoice of A's (do not confirm). On A remove B. *Expect:* A can
    void that invoice itself at once.
74. **[b][c]** C joined again, connected, holding cards: on **C** "Leave the
    shop". *Expect:* it leaves without a warning; on A the cards it held
    are A's again. With an unsent sale on C instead: "Not everything is on
    the main device" and the way to upload first.

### The main device restarts

75. **[c]** While B is selling cards: force-stop Souqi on A; B sells 4 more
    cards and a credit sale; open Souqi on A. *Expect:* B reconnects by
    itself, everything arrives once, B's block is filled again.
76. **[a][c]** On A: "Stop sharing" with devices still in the shop.
    *Expect:* "Remove the other devices first". (After removing all, the
    question names how many cards are frozen with removed devices and what
    stopping means for them. Only do this at the very end.)

---

## Part 3 — updating from 1.4.2 (only if a phone still runs 1.4.2)

77. **[d]** A on 1.4.3, B still on 1.4.2, paired. *Expect on B:* "This
    phone and the main device have different versions of Souqi. Update
    Souqi on the older one…" — no error, and B keeps selling ("N waiting").
    *Expect on A:* Devices & sync names B: "«B» needs the update: it has
    Souqi 1.4.2, this device has 1.4.3…". A keeps selling. The other way
    round (A on 1.4.2, B on 1.4.3): *Expect on B:* "…Update Souqi on the
    main device…".
78. **[d]** Update B to 1.4.3 and open it. *Expect:* connected within a
    minute; what waited is on A once; the line on A is gone.
79. **[d]** Joining with a 1.4.2 phone at a 1.4.3 main device: "…different
    versions of Souqi. Update Souqi on the older one and try again. Nothing
    on this phone was changed."

---

## Part 4 — needs days: leave it running

80. **[b]** On A: Settings → "The shop's other devices" → "Stop selling
    without the main device" → 7 days. Sync C, then keep C away from the
    shop's Wi-Fi. *Expect on C from day 4:* a line on Home and on the sale
    screen, "3 days left: connect this device to the main device".
81. **[c] fix 3.** Tap "Hide for today". Force-stop Souqi on C and open it
    again. *Expect:* still hidden that day. *Next day:* the line is back
    ("2 days left").
82. **[b]** Day 7: C's sale screen is the page "Selling is stopped on this
    device"; everything can still be opened and printed. "Owner: allow 7
    more days" → PIN → C sells again.
83. **[c]** Bring C back to the Wi-Fi. *Expect on A:* "To review": "«C»
    kept selling without the main device — It was allowed to sell until
    …", with who approved it.
84. **[d]** *A device away longer than the main device keeps its log* (90
    days — only if it happens by itself; never change dates). When such a
    phone comes back: *Expect:* no "join again"; it shows "checking…"
    briefly, keeps selling meanwhile, and its unsent sales arrive once.

---

## Part 5 — archive and restore with devices (a test shop only)

85. **[d]** A, B, C paired; all sell in the year to archive. C **offline**
    sells one more (dated in that year). On A: Year archive → archive that
    year. *Expect:* before it starts, a list of the devices not heard from
    since that year ended, naming C ("… holds unsent sales"); choose to
    archive anyway; the run finishes on A.
86. **[d]** Statistics and profit for that year on A and B: the **same
    figures**. On B, once it says "Synced": its own copy of that year's
    invoices is gone, the figures unchanged. On B's Year archive screen:
    "Years are archived on the main device…".
87. **[d]** C Wi-Fi on. *Expect on A:* "To review": "Sale of … arrived after
    the archive" — kept as an ordinary invoice, counted once; the figures
    are still equal on all three.
88. **[d]** On A make a backup. Then sell items and cards on B and C.
89. **[d]** On A restore that backup. *Expect:* first a warning with the
    backup's time and when B and C last synced ("Everything the other
    devices hold comes back from them…"); "Restore anyway". *Expect
    afterwards:* A is still the main device; Devices & sync still lists B
    and C.
90. **[d]** Try to sell a card on A. *Expect:* refused with a sentence that
    names B and C ("No card is sold or handed out on this device until
    these devices have connected once…"); Card stock shows the same.
91. **[d]** Let B and C sync. *Expect:* their sales made after the backup
    are back on A once; the card banner goes; cards sell again; A's next
    invoice number is higher than any it gave before the restore.
92. **[d]** On A try to restore a backup of **another** shop: *Expect:*
    "This backup is from another shop… Nothing was changed." On B try any
    restore: *Expect:* refused while it is in the shop.

---

## Part 6 — changing the main device (do it last)

93. **[d]** *Move.* A main, B and C connected. On A: Devices & sync → B's
    row → "Move the main device here" → PIN. *Expect:* B becomes the main
    device, A a device of the shop by itself, C follows **without**
    scanning anything. Sell on all three: every sale on B once; totals
    equal everywhere.
94. **[d]** Start another move (B → A) and tap "Cancel the move" before it
    finishes. *Expect:* "The move was cancelled. This phone is still the
    main device."
95. **[d]** *Promote.* B is the main device. Switch B **off** for good.
    On A: "Make this phone the main device" → the dialog shows how old A's
    copy is → type **MAIN** → PIN. *Expect:* "This phone is the main device
    now." On C: "Connect to the new main device" → scan A's "Add a device"
    code; on A confirm C by its name. *Expect:* "This phone now follows
    «A»"; C keeps its data, its number and its sales. (Variant: make a
    phone the main device right after another one joined, before the two
    ever synced: the follow works the same way, by the code and the
    confirmation.)
96. **[d]** On A: Card stock shows B's cards **locked**. "Import the card
    key" → choose a backup made on B → its password. *Expect:* "… cards can
    be sold again." (Without a backup: "Write them off" → the cards are
    void and the audit log says so.)
97. **[d]** Switch B on again. *Expect within about a minute on B:* "«A» is
    the main device now" — it serves nobody and sells no cards. Tap "Make
    this phone a device of the shop". *Expect:* B syncs as a counter; what B
    recorded alone arrives on A once; A gets B's cards — also cards loaded on B
    alone (switch it on away from the shop's Wi-Fi first and load some),
    which then sell on A. (Variant: before
    switching B on, restore an older backup on B: the same — B still yields,
    never two main devices.)
98. **[d]** *Replace.* On A: C's row → "Replace with a new phone" → PIN →
    scan with phone **D**. *Expect:* D has C's name and prefix; D's next
    invoice number is C's last + 1,000; C is listed as removed. Switch C on
    with one unsent sale: *Expect:* it hands it in (step 67).
99. **[d]** Steps 93–98 once more at the smallest phone size with the
    largest font, in Arabic and in Turkish: every text and button
    reachable.

---

## If something fails

Write down: the step number, which phone, what it said (a photo of the
screen), and whether "Sync now" changed anything. Then Settings → About →
"Share error log" on **both** phones involved — and on a counter, Devices &
sync → "Check the connection" → "Copy the report". A step tagged **[a]**
means 1.4.0's part is at fault, **[b]** 1.4.1's, **[c]** 1.4.2's, **[d]**
1.4.3's; a step with two tags says which half of the step belongs to which.
