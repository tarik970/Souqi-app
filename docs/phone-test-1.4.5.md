# Phone test: 1.4.5 — who is selling, permissions, lists and shifts across devices

Everything real phones showed on 1.4.4, one step per fix, on **two
phones**. Each step carries the letter and number of the item it checks
(**A1** … **C7**, as in the list the fixes were made from), so a step that
fails names its item.

The multi-device basics (pairing, uploads, cards, the review list, changing
the main device) are in `docs/phone-test-1.4.md`; they did not change. Run
this file first, and that one before a release to customers.

## What is needed

- Two Android phones on the same Wi-Fi: **A** (the main device) and **B**
  (a counter), both with the same build — **1.4.5 (13)**.
- A license on A with users and shifts, for at least two devices.
- A is the main device and B has joined it (steps 2–3 of
  `docs/phone-test-1.4.md`) — or start with Part 0 on a shop that already
  runs 1.4.4.
- On A: a few products with prices, one customer **Ahmad**, a shop PIN
  (**1234** in these steps). **No users yet** — Part 2 makes them.
- A receipt printer for the steps that print (a 58 mm one for step 69).

**Do not change a phone's date to hurry anything** — except in step 65,
which says how, on a phone that is already activated (licensing treats a
clock that went back as tampering during a trial). Steps that need minutes
say so.

How to make a phone "offline": turn its Wi-Fi off.

"Close the app" means: swipe it away from the recent apps.

---

## Part 0 — updating from 1.4.4 (only on a shop that runs 1.4.4)

1. **[protocol]** Update A to 1.4.5, leave B on 1.4.4, open both.
   *Expect on B:* "This phone and the main device have different versions
   of Souqi. Update Souqi on the older one…" — no error; B keeps selling
   ("N waiting"). *Expect on A:* Devices & sync names B and says it needs
   the update. A keeps selling.
2. **[protocol]** Update B and open it. *Expect:* connected within
   seconds; what waited is on A once; the line on A is gone.
3. **[A2]** If the shop already had users: sign in as each of them on A
   and on B. *Expect:* everybody does what they did on 1.4.4 — a cashier
   who took debt payments still takes them and still opens a customer's
   invoices; nobody is refused something they did yesterday, and nobody
   sees a page they did not see yesterday. On A: Settings → Users → Roles
   shows each role with its old switches on, now under headings, and
   "What they see in the lists" set to "The whole shop" ("Shifts": "Their
   own only" unless the role manages shifts).

---

## Part 1 — a shop WITHOUT users (A + B)

### What the main device switches on reaches a running counter (B6)

4. **[B6]** B is open on the home screen. On A: Settings → Shifts & cash
   drawer → "Use shifts" **on**. *Expect on B within seconds, without
   closing the app:* the shift card is on B's home screen.
5. **[B6]** On B: put two items in the cart of a sale and leave the sale
   open. On A: change something of the shop — the invoice footer text, or
   switch "Blind close" on. *Expect on B:* the cart still holds its two
   items, nothing jumped back to the home screen, and the change is in
   force (print or open the next invoice / close the shift to see it).

### The counter opens and sells without the Owner's PIN (A1, A2)

6. **[A1]** On B: close the app and open it again. *Expect:* the home
   screen at once. **No PIN.**
7. **[A2]** On B, one after the other — *expect no PIN question at any of
   them:* a cash sale (one tap on Save); a sale on credit to Ahmad; a sale
   with a part payment; a payment on Ahmad's debt; the invoices page; a
   return of one item; a void of an invoice; an expense; opening a shift,
   cash out with a reason, closing it with a count; a new customer.
8. **[A2]** On B: Settings. *Expect:* the PIN is asked (1234 opens it).
   Users, Backup, Devices & sync, deleting an invoice and the bulk price
   change are the Owner's part as well: each asks for the PIN unless it
   was entered a moment ago.
9. **[A2]** On B: show a card code in full, or reverse an entry in
   Ahmad's account. *Expect:* the PIN is asked, as on every device.
10. **[A2, B6]** On A: Settings → Security → "PIN to open settings,
    archive and statistics" **on**. *Expect on B within seconds:* the
    invoices page and the statistics now ask for the PIN. Switch it off
    again on A: *expect* B opens them without.

### Products from a counter (A2)

11. **[A2]** On B, in a sale: type the name of an item that does not
    exist, give it a price, add it, Save. *Expect:* the sale is saved, and
    **the item is now a product** — on B (Products) and, seconds later,
    on A.
12. **[A2, B6]** On A: Settings → "The shop's other devices" → "Other
    devices can add products and change prices" **off**. *Expect on B
    within seconds, without closing the app:* Products → "+" says it is
    switched off and where to switch it on; a new item typed at a sale is
    still sold, but is not saved as a product; everything else sells as
    before. Switch it **on** again on A; *expect* B adds products again.

### "Ask for a PIN when the app opens" (A1)

13. **[A1]** On B: Settings (PIN) → Security → "Ask for a PIN when the app
    opens" → on. Close the app and open it. *Expect:* "Enter the PIN to
    open the app"; a wrong PIN is refused; 1234 opens it.
14. **[A1]** With it on: press Home, wait one minute, come back.
    *Expect:* no PIN (a till does not lock between two customers). Leave
    it longer than the "Lock again after" time of Settings → Security
    (five minutes unless changed) and come back: *expect* the PIN.
15. **[A1]** Switch it off. *Expect:* the PIN is asked before it goes
    off; the app then opens without a PIN again. On A the switch is its
    own: it did not move when B's did.

---

## Part 2 — users and roles (A + B)

### "Who is selling?" (A1)

16. **[A1, B6]** B is on the home screen, with one item in the cart of an
    open sale. On A: Settings → Users: give the Owner a name; add **Sami**
    (Cashier, PIN 1111) and **Mona** (Manager, PIN 2222). *Expect on B
    within seconds, without closing the app:* "Who is selling?" with three
    tiles. **Nobody is signed in on B** — not the Owner either. On A the
    Owner, who made the users, stays signed in.
17. **[A1]** On B: Sami, PIN 1111. *Expect:* signed in; the item is still
    in the cart; a cash sale is one tap on Save. Close the app and open
    it: *expect* "Who is selling?" again — Sami's own PIN opens it, the
    Owner's PIN is not needed.
18. **[A1]** On B: "Switch user" → the Owner (PIN 1234) → Settings →
    Security. *Expect:* "Ask for a PIN when the app opens" is on and
    greyed ("This shop has users…").

### What a role may do (A2)

19. **[A2]** On A: Settings → Users → Roles → Cashier. *Expect:* the
    switches stand under ten headings (Selling … Settings, users, backup
    and devices). A shop that made its users on 1.4.5 has the new
    Cashier: on are "Sell for cash", "Open the invoices", "Open their own
    shift" and "Close their own shift and count the cash" — nothing else;
    under "What they see in the lists" every list says "Their own only". (A shop that had users
    before the update: see step 3; "Reset to defaults" gives it this
    Cashier.)
20. **[A2]** On B as Sami — *expect each of these to say a manager is
    needed, and "Ask a manager" with Mona's PIN 2222 to let that ONE
    action through:* a sale on credit; a discount; a payment on Ahmad's
    debt; a return; a void; an expense; a new customer; a new product.
    *Expect:* a cash sale never asks. After Mona's PIN, Sami is still the
    one signed in, and A's audit log names both for each.
21. **[A2, B6]** On A: Roles → Cashier → switch "Add customers" and "Sell
    with a part payment" on → Save. *Expect on B at Sami's next tap,
    without signing in again:* a new customer is saved unasked; a sale
    with a part payment goes through unasked; a sale fully on credit
    still asks a manager; changing the customer just made asks a manager
    ("Edit customers and special prices" is its own switch).
22. **[A2]** On A: Roles → Cashier → "Add products" on, "Change product
    prices" off → Save. On B as Sami: type a new item at the sale and
    save. *Expect:* it is a product on B and on A. Sami opens a product
    and tries to change its price: *expect* a manager is needed.
23. **[A2]** On A: Roles → "+" → a role "Night" with "Sell for cash",
    "Record expenses", and "Expenses: Their own only" → Save; give it to
    Sami. *Expect on
    B:* Sami records an expense unasked and sees only the expenses Sami
    recorded.
24. **[A2]** On A: open the new role, tap Save at the foot of the list
    with the name emptied. *Expect:* the page goes back up to the name
    and says it is required — Save never "does nothing".
25. **[A2]** On A: Roles → Cashier → "Reset to defaults" → Save; give
    Sami the Cashier role again. *Expect:* the switches of step 19.
26. **[A2]** On A, signed in as Mona (Manager): *expect* she sells with
    every form of payment, returns, voids, opens statistics; she is
    refused Settings, Users, Backup, Devices & sync, deleting an invoice
    and cost / profit.
27. **[A2]** On B as the Owner: Settings → Users. *Expect:* the lists are
    shown under the banner that says they are changed on the main device;
    nothing can be edited on a counter.

---

## Part 3 — lists say who and where (A + B)

Make some work first. On A, the Owner: two cash invoices; void one of
them. On B, Sami: one cash invoice, one on credit to Ahmad, one payment
from Ahmad, one expense (each with Mona's PIN where a manager is asked).
On B, Mona: a return of one item of Sami's cash invoice.

28. **[A3]** On A as the Owner: Invoices. *Expect:* every row names its
    device (B's rows by B's prefix or name) and its user. The voided
    invoice says who voided it.
29. **[A3]** On A: the filter bar under the status chips → device **B**.
    *Expect:* only B's invoices. → user **Sami**: only Sami's. The period
    chips still work with both. "Clear filters" clears all three.
30. **[A3]** On A: Invoices → Returns. *Expect:* the return, with B and
    Mona on it; the device and user filters work here too.
31. **[A3]** On A: Expenses. *Expect:* each row names its device and its
    user; **the bar has a device filter and a user filter** (1.4.4 had
    neither); the totals follow the filter.
32. **[A3]** On A: Customers → Ahmad → his account. *Expect:* the credit
    sale and the payment each name B and Sami; the filter bar narrows the
    list; the balance on top does not move when the list is narrowed.
33. **[A3]** On B as the Owner: Invoices and Expenses. *Expect:* **no
    device filter** (a counter lists what it holds), the user filter is
    there, rows still name their device and user.
34. **[A3]** On B as Sami (Cashier, "Their own only"): Invoices.
    *Expect:* only Sami's two invoices and the line "You see only what
    you recorded yourself."; no filter for users. Customers → Ahmad (give
    the Cashier "Open the customers" and "Open the debts" for this step):
    the list shows Sami's entries only, says so, and the balance is
    Ahmad's whole balance.
35. **[A3]** On B as Sami: Invoices → Sami's cash invoice → the return
    Mona recorded, listed under it. *Expect:* the return is listed, and a
    tap on it says "This return was recorded by another user…" instead of
    opening it. No invoice of another user can be opened from anywhere
    (a customer's page lists only what Sami sold to that customer).
36. **[A3]** On A: Roles → Cashier → "Invoices: This device only" → Save.
    On B as Sami: *expect* Mona's and Sami's invoices made on B, none of
    A's, and "You see only what was recorded on this device."
37. **[A3]** A phone that never joined a shop and has no users: Invoices,
    Expenses, a customer's account. *Expect:* exactly as in 1.4.4 — no
    bar, no device or user on any row.

---

## Part 4 — shifts across devices, Z reports (A + B)

Shifts are on (step 4). The Owner is signed in on A, Sami on B.

38. **[A4]** A has no shift open. On B: Sami opens a shift with a float.
    *Expect on A within seconds, nobody touching it:* the home card still
    says "No shift open" on its first line and under it **"Other open
    shifts: 1"** with B, Sami and the time.
39. **[A4]** On A: tap that part of the card. *Expect:* the list of
    shifts on "Open" and "All devices", with B's shift, its device and
    Sami's name.
40. **[A4]** On B: sell something for cash, then Cash in. On A: open B's
    shift from the list. *Expect:* the same expected cash as B shows.
41. **[A4]** On A: stay on the list of shifts. On B: close the shift with
    a count that is 500 short. *Expect on A:* the list does not go blank
    and does not jump; B's shift becomes a closed one, 500 short, with B
    and Sami on it. A's home card no longer says "Other open shifts".
42. **[A4]** On A: the Owner opens a shift, sells, closes it exact. Then
    Shifts → **"Z report"** (top right), period "Today". *Expect:* "All
    devices", two closed shifts, "By device" with a block for the main
    device and one for B, then "Shop total" whose expected / counted /
    over-short are the two blocks added up, and the two shifts listed
    under it.
43. **[A4]** In the Z report choose B's chip. *Expect:* only B's shift
    and the figures of step 41.
44. **[A4]** Print the Z report on the receipt printer, then Share.
    *Expect:* the strip is complete at the paper's width, nothing cut on
    either side, Arabic joined and right-to-left; Share offers a picture
    or a PDF.
45. **[A4]** On B: Sami opens a new shift and leaves it open. On A: Z
    report, "Today". *Expect:* "Still open: 1", the line "Open shifts are
    listed, but they are not in the totals.", and the totals of step 42
    unchanged.
46. **[A4]** On A: sign in as Sami (Cashier, shifts "Their own only").
    *Expect:* the list shows only Sami's shifts, no device chips, no user
    filter, and "You see only what you recorded yourself."; the Z report
    is of Sami's shifts only; a shift of the Owner cannot be opened.
47. **[A4]** On A: Roles → Manager → "Shifts: This device only" → Save;
    sign in as Mona on A. *Expect:* the list and the Z report hold only
    shifts opened on A; nothing of B on the home card.
48. **[A4]** On B as the Owner: the list of shifts and the Z report.
    *Expect:* only B's own shifts and the line that says a counter shows
    its own device; B never offers "All devices".
49. **[A4]** On B: the Owner signs in while Sami's shift is open on B.
    *Expect:* B's home card says "No shift open" and under it "Other open
    shifts: 1" with Sami and the time (no device named).

---

## Part 5 — reconnecting within seconds (A + B)

50. **[B5]** Both phones on the Wi-Fi, A open. Close the app on B and
    open it. *Expect:* the chip says "Connecting…" — **not "Offline"** —
    and "Synced" within about three seconds.
51. **[B5]** On B: Wi-Fi off. *Expect:* "Offline" after a few seconds; B
    sells (Save is one tap, at once). Wi-Fi on. *Expect:* "Synced" within
    seconds of the Wi-Fi being back, without touching the app; the sale
    is on A.
52. **[B5]** B is open and synced. Close the app on A, wait ten seconds,
    open A. *Expect on B:* "Synced" again within a few seconds of A being
    open.
53. **[B5]** B in the background for a minute, then back to the app.
    *Expect:* "Synced" at once or within two seconds.
54. **[B5]** If the router gives A a new address (restart the router, or
    forget and rejoin the Wi-Fi on A): *expect* B finds A again by itself
    within about ten seconds.

---

## Part 6 — a removed phone (A + B)

Have one sale on B that A has not received (sell on B with its Wi-Fi off).

55. **[B7]** B still offline. On A: Devices & sync → B → Remove. Turn B's
    Wi-Fi on. *Expect on B:* the card "This phone was removed…", its work
    is handed in (the sale is on A, on "To review"), and **"Leave the
    shop" is on that card** — no Settings, no PIN.
56. **[B7]** On B: "Leave the shop" → Leave. *Expect:* B is a phone on
    its own, its sales are still there. Then a dialog: **"This phone has
    left the shop"** — it says what the phone still holds of the shop
    (its users and the Owner's PIN) and offers "Reset users and PIN" /
    "Not now". *On a shop with no users, only a PIN:* it speaks of the PIN
    alone — no word about users or "who is selling" — and the button is
    "Remove the shop's PIN" (then "Back up and remove", "Remove now").
57. **[B7]** "Not now". *Expect:* the same on a card on the home screen;
    "Hide" takes it off the home screen, and it stays on Settings →
    Devices & sync.
58. **[B7]** "Reset users and PIN" → "Back up and reset". *Expect:* the
    shop's PIN is asked (1234); a wrong or cancelled PIN resets nothing
    and says who can do it. With the PIN: a backup password is asked, a
    full backup is written to `Download/Souqi/Backups`, its name is
    shown, and only "Reset now" goes on.
59. **[B7]** "Reset now". *Expect:* the app no longer asks who is selling
    and has no PIN; Settings opens without one; the sales, customers and
    products are all still there; Settings → Security → Audit log has one
    line "Users and PIN reset". The backup of step 58 restores the phone
    as it was, users and PIN included.
60. **[B7]** A removed phone that still has work it could not hand in
    (remove it while it is off and never let it reach A): "Leave the
    shop" on the card. *Expect:* it says what was not sent; "Leave
    anyway" asks for the PIN.
61. Join B to A's shop again (step 3 of `docs/phone-test-1.4.md`) before
    the next parts.

---

## Part 7 — sideways (one phone is enough)

Turn auto-rotate on and hold the phone sideways.

62. **[B8]** The sale screen with eight items in the cart. *Expect:* two
    panes — the cart beside the totals; **the cart scrolls**; Save is
    always visible; the search box is in the top bar; typing a name with
    the keyboard up still shows the suggestions. Tap a line: the quantity
    sheet has its number pad beside the form.
63. **[B8]** Walk through every screen sideways — Home, Products and a
    product's form, Customers and a customer's page and account, Debts, a
    payment, Invoices and an invoice, a return, Expenses and an expense,
    Shifts, a shift and the Z report, Card codes, Statistics, the daily
    summary, Settings and each of its pages (Users, a user, Roles and a
    role, Backup, Devices & sync, Invoice settings, Legal & tax, Region),
    "Who is selling?" and the PIN — with the keyboard up wherever there is
    a field. *Expect on each:* no yellow-and-black stripes, nothing cut
    off, and every field and button can be reached by scrolling. Open the
    dialogs and sheets met on the way: each fits or scrolls.
64. **[B8]** Turn back upright in the middle of a sale. *Expect:* the
    cart, the typed text and the open sheet are as they were.

---

## Part 8 — the earlier list (one phone unless said)

65. **[C1]** On a phone that is **activated** (not in its trial), with a
    PIN: enter a wrong PIN until it locks ("try again in …"). Move the
    phone's date one day forward. *Expect:* still locked, the same time
    left. Put the date back to automatic. Wait the time shown. *Expect:*
    it opens with the right PIN. Lock it again and restart the phone:
    *expect* still locked after the restart, for no longer than the full
    lock time.
66. **[C4]** Load a batch of 600 card codes (a file or pasted). Open the
    batch's codes. *Expect:* the head shows the true counts (600), the
    list goes on loading as it is scrolled, down to the last code; the
    600th can be sold or voided. Expired codes and an invoice with many
    codes read on with "Show more".
67. **[C5]** In Arabic, then Turkish, then English, look at counts beside
    nouns — the role list ("6 of 33"), "Other open shifts: 1 / 2 / 3 /
    11", a batch delete of 1, 2 and 11 codes, the backup password's
    minimum length. *Expect:* the noun agrees with the number in Arabic
    (singular, dual, plural), nothing reads "1 invoices".
68. **[C2]** On a phone in its **trial**: note "N of 30 invoices" in
    Settings → License; make a backup; sell three more; restore the
    backup. *Expect:* the count is N + 3, not N.
69. **[C6]** Invoice settings → Items layout → Table; font size at the
    largest; print an invoice with long names and prices in the millions
    on **58 mm**. *Expect:* the numbers are easy to read — as tall as in
    the list layout's lines — with the name on a line of its own where
    the columns are too narrow. On 80 mm the invoice prints as it did on
    1.4.4.
70. **[C3]** Only on a test phone whose data can be lost, and only with a
    file manager that can reach the app's database (a debug build, or
    skip this step): make a backup; damage the database file (overwrite
    its first kilobyte); open the app. *Expect:* a screen in the phone's
    language saying the shop's data file is damaged, with "Restore a
    backup", "Try again", "Share error log" and "Start with an empty
    shop"; the damaged file is kept beside the database under a name with
    the date; "Restore a backup" brings the shop back.
71. **[C7]** Nothing to do on a phone: the fix is step 50 — a fresh
    connection is not dropped and made again four seconds later.

---

## What to send back

For every step that did not do what *Expect* says: the step's number, the
phone (A or B), what it showed instead, and — from that phone — Settings →
About → **Share error log**. A screenshot helps for anything that looked
wrong on the screen (Part 7 above all).
