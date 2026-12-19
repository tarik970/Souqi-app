# Phone test: 1.4.6 — payments, connecting, who is signed in

The twelve fixes of 1.4.6 on **two phones**, about 40 minutes. The number in
brackets is the item of the fix list, so a step that fails names its item.
What 1.4.5 brought is in `docs/phone-test-1.4.5.md`, the multi-device
basics in `docs/phone-test-1.4.md`.

## What is needed

- **A** (the main device) and **B** (a counter that has joined it), same
  Wi-Fi, both on **1.4.6 (14)**.
- A license on A with users and shifts. On A: the Owner, a manager **Mona**
  and a cashier **Sami**, each with a PIN; "Use shifts" on.
- A customer **Ahmad** with a credit limit, who owes one unpaid invoice of
  **10,000**.

"Offline" = the phone's Wi-Fi is off. "Close the app" = swipe it away from
the recent apps.

## Updating

1. **[protocol]** Update A only and open both. *Expect:* each phone says
   the other needs the update, and both still sell. Update B. *Expect:*
   "Synced" within seconds, and what waited is on A once.

## Connecting (6)

2. **[6]** Leave A alone on the table, its screen off, the app not closed.
   Close the app on B and open it. *Expect:* "Synced" within a few seconds,
   **without touching A**. Do it five times.
3. **[6]** B open: Wi-Fi off, wait for "Offline", Wi-Fi on. *Expect:*
   "Synced" within seconds of the Wi-Fi coming back.
4. **[6]** Close the app on A, open B (*expect* "Offline" after it has
   looked), then open A. *Expect:* B is "Synced" within about 10 seconds
   without touching B.

## Payments (1, 2)

5. **[1]** On A and on B open "Record payment" for Ahmad, type **10,000** on
   both, and press Save on both at the same moment. *Expect:* one is
   saved; the other says "The customer owes nothing." or "The customer owes
   only …". Cancel there. Ahmad owes 0 on both phones.
6. **[1]** The invoice of 10,000 on both phones: *expect* it is shown as
   paid, nothing remaining, within seconds.
7. **[1]** Give Ahmad a new debt of 5,000. On B take 8,000. *Expect:* "The
   customer owes only 5,000", and the extra 3,000 is named as credit. "Save
   with credit": the receipt and the account on both phones show a credit
   of 3,000. Reverse the payment afterwards.
8. **[1]** B offline. *Expect* in B's payment form: "Balance as of …".
   Take the whole 5,000 on B, then the whole 5,000 on A. B online.
   *Expect on A:* "To review" shows 1 — Ahmad paid more than the debt —
   with "Refund 5,000" and "Keep as credit". Refund it: Ahmad's balance is
   0 on both phones.
9. **[2]** Take a payment on A and wait until B shows it. Open it on both,
   choose to reverse it on both, and confirm at the same moment. *Expect:*
   one succeeds; the other says "This payment was already reversed on
   «…»" (or that the other device is not finished with it) and shows **no**
   success. The account holds one reversal.

## Users (3, 7)

10. **[7]** Sami signs in on B. Close the app and open it. *Expect:* no
    question; Sami is signed in. The same after an hour.
11. **[7]** "Switch user". Close and open. *Expect:* "Who is selling?".
12. **[7]** Sami opens a shift, sells, and closes the shift. Close and open
    the app. *Expect:* "Who is selling?".
13. **[7]** The Owner signs in on B, closes and opens the app, and opens
    Settings. *Expect:* the Owner's PIN is asked. In Security switch "Ask
    who is selling every time" on; close and open. *Expect:* "Who is
    selling?". Switch it off again.
14. **[3]** Sami is signed in on B. On A switch Sami off. *Expect on B
    within seconds:* signed out, Sami is not on the list. Switch Sami on
    again; Sami signs in on B; change Sami's PIN on A. *Expect:* signed out;
    the old PIN does not work, the new one does.
15. **[3]** The same with B offline while A switches Sami off. *Expect:*
    signed out when B is online again.

## Credit, shifts, products (4, 8, 9, 10)

16. **[4]** On A: Settings → "Credit sales over the limit" → "Require a
    manager's approval". On B, connected, as Sami: a credit sale that takes
    Ahmad over the limit. *Expect:* a manager's approval is asked. The same
    on B offline, and as Sami on A. A sale within the limit asks nothing.
17. **[8]** Shifts on A: *expect* a "Z report" button on each closed shift,
    and "Z report per device" and "Z report for the whole shop" at the top.
    Each opens its report and prints.
18. **[9]** Products: delete a product that was sold (it is switched off
    instead), then menu → "Show inactive". *Expect:* "Re-enable" beside it
    in the list and in its form; one tap and it is offered at a sale on both
    phones.
19. **[10]** Switch off a product that has a barcode. Add a new product with
    that barcode. *Expect:* it says the barcode belongs to the deleted or
    switched-off product, by name; "Restore «…»" brings that product back.

## Other users' sales, the payments list (11, 12)

20. **[11]** Settings → Users → Roles → Cashier: switch "Returns" on, "What
    they see: invoices" is "Their own only". As Sami on B, look for an
    invoice of Mona's by its number. *Expect:* not found. Switch "Return or
    void other users' sales" on. *Expect:* the number finds it, the list
    does not show it, and a return of one item works.
21. **[12]** Debts → the payments button, on A. *Expect:* the payments of
    all customers with the sum; the filters by period, device and user
    change both. As Sami on B (payments: "Their own only"): only Sami's.

## Overnight (5)

22. **[5]** Leave both phones on the charger for a night with the daily
    backup on. *Expect* in the morning: a backup of the night, and no
    "database not checked" or "looks damaged" line in the error log. On a
    large shop (tens of thousands of invoices), set the daily report time two
    minutes ahead and go on selling through it: no Save waits noticeably
    (the backup may hold one up for a moment, the check never).
