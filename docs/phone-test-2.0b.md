# Phone test: 2.0.1 (17), two phones

This version adds **purchases**: suppliers, deliveries, what the shop owes
them, and the average cost of each product. It also adds **product groups**.
Do the parts in order.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Same Wi-Fi.
- Use **test phones or a test shop only**. Do not use real shop data.
- A licence on A that has stock in it (`--features ...,stock`), and at least
  2 devices. A phone still in its trial has everything.
- The phones of the 2.0.0 test are fine, with stock switched on.
- Switch "Profit" and "Shifts" on in Settings (Parts 3 and 5 need them).
- Two real articles with barcodes (below: **Sugar** and **Tea**). Set the
  cost of Sugar to **100** and its price to **125**. Count Sugar as **10**.

"**Offline**" means the phone's Wi-Fi is off.

---

## Part 1: install, and nothing has changed

1. Before the update, print or share one invoice, the daily summary and the
   report of a closed shift on A. Keep them.
2. On B, go offline and sell one thing. Do not connect B again yet.
3. Install `releases/2.0.1+17/souqi-2.0.1+17-arm64.apk` **on A only**, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* A opens with its old data. Settings → About shows
   **2.0.1 (17)**.
4. Turn B's Wi-Fi on. *Expect:* B asks for the update. Both phones still
   sell.
5. Install the same file on B. *Expect:* B says "Synced", and the sale of
   step 2 is on A **once**.
6. Look at Home, a sale, the stock and the statistics. *Expect:* nothing new.
   Only Settings → Stock has a new switch, "Enter purchases", and it is off.
   The products have a new menu item, "Product groups".
7. Print or share the same three papers again. *Expect:* the same as in
   step 1.

---

## Part 2: switch it on, and the first delivery

8. On A: Settings → Stock → "Enter purchases". *Expect:* the app says that
   deliveries must not be entered as expenses any more. Say yes. *Expect:*
   Home has a new tile, "Purchases". After a few seconds B has it too.
9. On A: Purchases → "Suppliers" → "New supplier". Enter **Ahmad** and a phone
   number, and save.
10. Purchases → "Receive goods". Choose Ahmad. Scan Sugar, type **10** and the
    buying price **120**, and save the line.
11. Switch "Paid now" on and type **500**, "From the drawer". Press
    "Receive". *Expect:* a page "Changed costs": Sugar cost 100, now **110**,
    with a suggested selling price of **137.5**, rounded the way your prices
    are. Tap the suggestion. *Expect:* Sugar sells for it, on B as well.
12. Go back. *Expect:* the purchase, with "Still to pay: 700". Sugar is
    **20** in the stock on both phones.
13. Print the purchase as a receipt strip, then share it as A4. *Expect:* both
    are readable, with the supplier, the lines and the total.
14. Sell 1 Sugar on B, then look at the profit on A. *Expect:* it is counted
    with a cost of **110**.
15. Open Sugar in "Products". *Expect:* "Average cost" 110 and a button
    "Correct the cost".

### A draft

16. On B: "Receive goods", scan Tea, type 5, then press Back without
    receiving. *Expect:* the purchases on B show it as "Not received yet". The
    stock has not changed, and A does not show it.
17. Open it again on B and go on to Part 3.

---

## Part 3: offline, free goods, a missing count

18. Make B offline. In the open delivery choose Ahmad. Open the Tea line: 5
    pieces at 40, and **1** "Came free as well". Press "Receive". *Expect:* it
    is received at once, with a number of phone B.
19. Turn B's Wi-Fi on. *Expect:* A shows the purchase and 6 more Tea. The
    average cost of Tea is **33.33**: 200 for 6 pieces.
20. Receive a product that was never counted. *Expect:* the line asks what was
    on the shelf before. Type 3 and receive 10. *Expect:* the stock shows 13.
21. Only with a carton barcode: scan the carton. *Expect:* the line is in
    cartons, and the price can be typed per carton or per piece.
22. Receive something in dollars from a supplier. *Expect:* what you owe is
    shown in dollars, apart from the pounds.
23. Receive something from "Cash purchase (no supplier)". *Expect:* it is paid
    in full, and you owe nobody.

---

## Part 4: putting it right

24. On B, open the delivery of step 10 (it came from A) → menu → "Correct".
    Give a reason, change 10 to **12**, save. *Expect:* a new purchase with a
    new number and the **old date**. The old one is marked "Voided". Sugar has
    2 more on both phones.
25. On B, open the new one → "Send goods back" → 2 pieces. *Expect:* a paper
    to print, 2 fewer in the stock, and less is owed.
26. Now try to void it. *Expect:* refused, because goods were sent back.
27. Make a small purchase on A, paid from the drawer, and void it. *Expect:*
    its goods and its debt are gone, and the drawer has the money again.
28. On B, go offline and open a purchase that A already has → "Void".
    *Expect:* B says it needs the main device. Nothing happens.

### The same delivery twice

29. Make both phones offline. On both enter the same delivery from Ahmad with
    the supplier's invoice number **77**. Turn the Wi-Fi on again.
    *Expect:* both are there, and A asks on its review list whether it is the
    same delivery. Answer "One delivery". *Expect:* one of them is voided on
    both phones.

---

## Part 5: what we owe, and the drawer

30. Open a shift on A. Note "Expected" in the drawer.
31. Purchases → "Suppliers" → Ahmad → "Pay" → 200 from the drawer. *Expect:*
    a voucher to print, and 200 less is owed on both phones.
32. Look at the shift. *Expect:* a line "paid to suppliers" of 200, and 200
    less expected in the drawer.
33. Pay something "not from the drawer". *Expect:* the drawer stays as it is.
34. Pay a part of the dollar debt with pounds. *Expect:* the voucher shows both
    amounts.
35. Open the account → the menu of the last payment → cancel it. *Expect:* it
    is crossed out, and the debt is back.
36. Look at "To pay". *Expect:* the oldest first, and what is past its date is
    marked.
37. Print the "Supplier's statement". *Expect:* the last line is the same
    balance as on the screen.
38. Close the shift and look at its report and at the daily summary. *Expect:*
    both have the line for suppliers, and the sums are right.

---

## Part 6: the profit

39. Count Sugar **one lower** than the app says. *Expect:* Profit has a line
    for losses, with one Sugar at its average cost.
40. Stock → "Stock value". *Expect:* the total at average cost, and a line that
    compares the stock with what was bought and sold.
41. Open Sugar → "Correct the cost" → 130, with a reason. *Expect:* the average
    is 130 on both phones. The profit of old sales has not changed.

---

## Part 7: product groups

42. Products → menu → "Product groups" → "New group" → **Drinks**. Put Tea and
    two more products in it.
43. *Expect:* the products, the stock and the statistics have a row of groups
    at the top. Tap "Drinks". *Expect:* only those products.
44. Choose "Drinks" in the stock and press "Count". *Expect:* only the
    products of that group are counted.
45. Make both phones offline and create a group **Snacks** on both. Connect
    again. *Expect:* there is **one** group "Snacks".

---

## Part 8: who may do it (only in a shop with users)

46. Sign in as a cashier. *Expect:* no tile "Purchases".
47. Give the cashier the permission "receive goods", but not "see costs and
    profit". Receive something as the cashier. *Expect:* no price anywhere,
    and the purchase says "Prices missing".
48. Sign in as the owner. *Expect:* the tile has a number on it. Open that
    purchase → "Fill in the prices". *Expect:* after saving, the cost and the
    debt are right.

---

## Part 9: backup, and switching it off

49. Make a backup on A and restore it on A. *Expect:* the suppliers, the
    purchases and the balances are the same.
50. Settings → Stock → "Enter purchases" off. *Expect:* it asks first. Then
    the tile is gone on both phones, and the cost of Sugar is its last average.
    A sale works as before.
51. Switch it on again. *Expect:* the suppliers and their balances are still
    there.

---

## If something is wrong

Write down the step number, what you saw, and the time. On that phone open
Settings → About → "Share error log" and send it.
