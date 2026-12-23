# Phone test: 2.0.4 (20), two phones

This version adds the **activity log**: who did what, when, on which phone.
It also adds **alerts** for the owner, and a way to void a purchase whose
rest will never arrive. Do the parts in order.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Same Wi-Fi.
- Use **test phones or a test shop only**. Do not use real shop data.
- A licence on A for at least 2 devices, with users, stock and purchases. A
  phone still in its trial has everything.
- Three users: you, the **owner** (below: **Rami**), a manager (**Mona**) and
  a cashier (**Sami**), each with a PIN of their own.
- Two articles: **Tea** (price 5,000, cost 4,000) and **Sugar**. One customer,
  **Ahmad**.
- Shifts switched on (Part 5 needs them).

"**Offline**" means the phone's Wi-Fi is off. "**The log**" is Settings →
Security → "Activity log".

---

## Part 1: install, and nothing is lost

1. Before the update, open the old audit log on A. Note its newest two lines.
2. On B, go offline and sell one Tea. Do not connect B again yet.
3. Install `releases/2.0.4+20/souqi-2.0.4+20-arm64.apk` **on A only**, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* A opens with its old data. Settings → About shows
   **2.0.4 (20)**. With a very long log the first start can take a moment
   longer.
4. Turn B's Wi-Fi on. *Expect:* B asks for the update. Both phones still
   sell.
5. Install the same file on B. *Expect:* B says "Synced", and the sale of
   step 2 is on A **once**.
6. On A: open the log. *Expect:* it asks for Rami's PIN if somebody else is
   signed in. The two lines of step 1 are still there. A note at the end of
   the list says since when everything is recorded.

---

## Part 2: everything is written down

Do these on A, signed in as **Mona**. Then open the log as Rami.

7. Sell 1 Tea to Ahmad, unpaid. *Expect:* saving is as fast as before.
8. Sell 1 Tea with a discount of 1,500. (That is more than 20 %, and it is
   below the cost. If the app asks for the owner's PIN, enter it.)
9. Change the price of Tea to 6,000.
10. Change Ahmad's phone number.
11. Take a payment of 2,000 from Ahmad.
12. Void the sale of step 8, with the reason "test".
13. Settings (enter Rami's PIN if asked) → Invoice: change a line at the foot
    of the invoice.
14. Lock the app and type a **wrong** PIN for Mona once, then the right one.
15. Sign in as Rami and open the log. *Expect:* a line for every one of the
    steps 7 to 14, the newest on top, each with **Mona**, the phone and the
    time.
16. Tap the line of step 9. *Expect:* "Before 5,000, After 6,000", and a
    button that opens Tea.
17. Tap the line of step 10. *Expect:* the old and the new phone number.
18. Tap the line of step 14. *Expect:* the PIN that was typed is **nowhere**.
19. Look for a way to change or delete a line. *Expect:* there is none, for
    the owner either.

---

## Part 3: finding something

20. In the search box type **ahmad**. *Expect:* only lines about Ahmad.
21. Type the number of one invoice. *Expect:* the lines of that invoice.
22. Clear the search. Tap the chip **Mona**. *Expect:* only her lines.
23. Tap the filter icon → Type "Voids & returns" → "Show". *Expect:* only the
    void of step 12.
24. Filter again: Product **Tea**, amount from **1,000** to **7,000**.
    *Expect:* only lines about Tea in that range.
25. Tap "Open the invoice" on a sale. *Expect:* that invoice opens.
26. Clear the filter and scroll down fast. *Expect:* more lines come by
    themselves, without a stop.
27. Tap the share icon → "Export to Excel", and send the file to yourself.
    Then "Export to PDF". *Expect:* both files have the same lines as the
    screen, and the amounts can be added up in Excel.

---

## Part 4: from the counter

28. Put B offline. As **Sami** on B: sell 2 Tea, void the sale, type a wrong
    PIN once.
29. On A: open the log. *Expect:* nothing of this yet.
30. Turn B's Wi-Fi on and wait for "Synced". *Expect on A:* all of it, with
    **Sami**, phone B, and the time it **was done**, not the time it arrived.
31. Filter by device B. *Expect:* only what was done on B.

---

## Part 5: alerts

32. On A as Rami: Home → the alerts card (or Settings → Security → "Alerts")
    → open the limits. *Expect:* voids 3, discount 20 %, below cost on, cash
    short above 0, price changed back within 30 minutes, main device not
    reached for 120 minutes, wrong PINs 3.
33. As Sami on B: sell and void **three** times.
34. As Sami on B: open a shift with 10,000, close it and count 5,000.
35. As Mona on A: change the price of Tea to 7,000 and back to 6,000.
36. Wait for "Synced", sign in as Rami on A. *Expect:* a card on Home, "… things
    to look at".
37. Tap it. *Expect:* "3 voids by Sami…", "Cash short by 5,000…", "Price of
    Tea changed and changed back…", and the discount and the sale below cost
    of step 8.
38. Tap one alert. *Expect:* the lines of the log it is about.
39. Go back to Home. *Expect:* the card is gone until something new happens.
40. Open the daily summary and press "Share as text". *Expect:* at the end a
    part "Alerts" with the same sentences. Send it by WhatsApp and read it
    there.
41. Switch "Sales below cost" off in the limits. *Expect:* that alert is gone
    from the list and from the summary.

---

## Part 6: who may read it

42. As **Mona** look at Home. *Expect:* no "Activity log" there. (After the
    update **nobody but the owner** has it.) Open Settings with Rami's PIN →
    Security → "Activity log". *Expect:* it asks for Rami's PIN again.
43. As Rami: Settings → Security → Users → roles → Manager → switch "View the
    activity log" on. "Activity log: whose" → **Only the user Sami**. Save.
44. As Mona look at Home. *Expect:* a new tile "Activity log". Open it: only
    Sami's lines, and a note that this is a part of the log. Export it: the
    file has only Sami's lines too.
45. As Rami change it to **Only the device …** (B). *Expect:* Mona sees what
    was done on B and nothing of A.
46. Set it to **Everything**. *Expect:* Mona sees all of it.
47. As Sami look at Home. *Expect:* no "Activity log".

---

## Part 7: a purchase that waits for its rest

This is hard to bring about on purpose. Try it once; if step 50 does not show
the message, go on to Part 8.

48. On B, connected: Purchases → receive a delivery of about 40 different
    articles.
49. The moment it is saved, turn B's Wi-Fi off. Turn B off.
50. On A open that purchase → menu → "Void". *Expect, if only a part arrived:*
    "A part of this purchase has not arrived", the name of phone B, and two
    buttons: "Wait" and "Void anyway".
51. Press "Wait". *Expect:* nothing has changed.
52. Void → "Void anyway". *Expect:* it asks for **Rami's PIN**, also when it
    was typed a moment ago; Mona's PIN is not enough. Then a warning that this
    cannot be undone, and a reason.
53. Confirm. *Expect:* the purchase is voided. Stock and what you owe are as
    before the delivery. The log has a line with the name of phone B.
54. Turn B on again. *Expect:* after "Synced" the stock on A is **still** the
    one from before the delivery, and the purchase is voided on both.

---

## Part 8: backup and archive

55. On A make a backup. Restore it on A. *Expect:* the whole log is there, and
    a new line says that a backup was restored.
56. If the test shop has a year that can be archived: archive it. *Expect:*
    the log still has the lines of that year. "Open the invoice" on one of
    them says that the document is in an archived year.

---

## If something is wrong

Write down the step number, what you saw, and the time. On that phone open
Settings → About → "Share error log" and send it.
