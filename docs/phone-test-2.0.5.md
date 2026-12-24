# Phone test: 2.0.5, 2.0.6 and 2.0.7 (23), two phones

This one list covers everything since 1.4.7 that was never tried on a phone:

- **stock** (2.0.0), **purchases and suppliers** (2.0.1), **several places,
  transfers and stocktakes** (2.0.2), the **activity log and alerts** (2.0.4)
- what is new in 2.0.5: the cash drawer, keyboards and scanners,
  notifications, and some smaller things
- what is new in 2.0.6: what to order, orders, expiry dates, stock reports
  and products from Excel (session 12)
- and what is new in 2.0.7: vans, a distributor's phone that does not get the
  costs, and archiving a year with its stock (session 13).

It replaces the lists `phone-test-2.0a`, `2.0b`, `2.0c` and `2.0.4`. You do
not need those any more.

There are **thirteen sessions**. Do them in this order, because each one uses
what the one before left behind. You can stop after any session and go on
another day.

**Already started with 2.0.5 or 2.0.6?** Go on with it. Before session 12
install 2.0.7 on both phones: step 153.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Both have
  **1.4.7** and are connected to each other. Same Wi-Fi.
- **Test phones or a test shop only.** Do not use real shop data. Some steps
  delete things or sell more than there is.
- A licence on A for at least 2 devices, with everything in it. A phone still
  in its trial has everything.
- Three real articles with barcodes, called **Sugar**, **Tea** and **Oil**
  here, sold by the piece. Give Sugar the price **125** and the cost **100**.
- One of them with a **package**: Tea has a "Carton" of **12** pieces. If you
  have a real carton with its own barcode, use that barcode.
- One customer, **Ali**.
- "Profit" and "Shifts" switched on in Settings.
- For session 3: the receipt printer with the cash drawer plugged into it, a
  USB or Bluetooth keyboard, and a barcode scanner in keyboard mode. Without
  one of them, skip its steps and note that.
- For session 12: a PC with Excel (or an app on the phone that edits Excel
  files), and WhatsApp on A.

**Words used here**

- "**Offline**" means the phone's Wi-Fi is off.
- "**⋮**" is the menu at the top of a page.
- "**The log**" is Settings → Security → "Activity log".
- *Expect:* is what you should see. If you see something else, write down the
  step number, what you saw and the time, and go on.

---

## Session 1: the update from 1.4.7

1. On A, print or share one invoice, the daily summary and the report of a
   closed shift. **Keep them.**
2. Turn B offline and sell one Tea on B. Do not connect B again yet.
3. Install `releases/2.0.7+23/souqi-2.0.7+23-arm64.apk` **on A only**, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* A opens with its old data. Settings → About shows
   **2.0.7 (23)**.
4. Turn B's Wi-Fi on. *Expect:* B says that the app has to be updated. Both
   phones still sell.
5. Install the same file on B. *Expect:* B says "Synced", and the sale of
   step 2 is on A **once**.
6. Look at Home, the sale page, a return and the products on A. *Expect:*
   nothing new. Settings has a new section "Stock", and it is off.
7. Print or share the three papers of step 1 again. *Expect:* exactly the
   same as before.
8. On A, make a backup with a password (Settings → Backup & restore). Copy
   the file to a PC, rename it to `.zip` and open it. *Expect:* you see a date
   and some numbers, but no product or customer name in any file.
9. Restore that backup on A. First type a wrong password. *Expect:* it is
   refused and nothing changes. With the right password everything is there.

---

## Session 2: stock

### Switch it on and count

10. On A: Settings → Stock → "Keep stock". *Expect:* Home has a tile "Stock",
    and after a few seconds B has it too.
11. Open "Stock" on A. *Expect:* every product says "Not counted yet".
    Services and scratch cards are not in the list.
12. Sell one Sugar. *Expect:* no note on the line, and "Save" is one tap.
13. On A: Stock → "Count". Scan Sugar, type **20**, then scan Tea. *Expect:*
    the second scan saves Sugar. Type **24** for Tea and save.
14. Scan Sugar again. *Expect:* "already 20", with "Add" and "Replace". Choose
    "Add", type **5** and save. *Expect:* 25.
15. Choose "+1 per scan" and scan Oil four times. Save. *Expect:* 4.
16. Choose "Type the number" again. Scan the carton barcode of Tea, or pick
    Tea and choose "Carton". Type **2**. *Expect:* it says that this is 24
    pieces. Save. *Expect:* "already 24". Choose "Replace". *Expect:* 24.
17. Look at "Stock" on B. *Expect:* Sugar 25, Tea 24, Oil 4.

### Sell

18. Sell 2 Sugar on B. *Expect:* 23 on both phones.
19. Sell 30 Tea on A. *Expect:* the line says "Only 24 left". Saving is still
    **one tap**. Tea is now **−6**, and "Stock" has a filter "Below zero (1)".
20. Void that sale. *Expect:* Tea is 24 again on both phones.
21. Sell 3 Oil, then return all 3 from the invoice as "Damaged". *Expect:*
    the money goes back as always, and Oil stays at **1**.
22. Turn B offline. Sell the last Oil on A **and** on B. *Expect:* both save
    at once. Turn B's Wi-Fi on. *Expect:* both sales are there and Oil is
    **−1** on both phones.

### A count while a phone is offline (the most important step here)

23. On A, count Sugar as **40** (open Sugar → "I counted…"). Wait until B
    shows 40.
24. Turn B offline and sell **3** Sugar on B.
25. Now 37 are really on the shelf. On A, count Sugar as **37**.
26. Sell **2** more Sugar on B, still offline.
27. Turn B's Wi-Fi on. *Expect after a few seconds:* **35** on both phones,
    not 32.

### Forbid, write off, minimum

28. Set a PIN on A if there is none (Settings → Security). Then Settings →
    Stock → "Selling more than in stock" → "Forbid". Wait until B has it.
29. On B, sell 50 Tea. *Expect:* it asks for the PIN and names Tea. Without
    the PIN nothing is saved.
30. On B, sell 1 Sugar. *Expect:* nothing is asked. Then set "Warn" again
    on A.
31. On A, open Tea → "Write off" → 2, "Expired". *Expect:* 2 fewer. Tap
    "Cancel the write-off" on that line. *Expect:* they are back.
32. On A, open Tea → "Minimum" → a number above what is there. *Expect:* Home
    says "Low stock" on both phones.

---

## Session 3: cash drawer, keyboard, scanner

### The drawer

Connect the receipt printer to phone A, with the drawer plugged into it.

33. On A: Settings → "Invoice & printing" → the printer → "Open the drawer".
    *Expect:* the choices "No drawer", "Never by itself", "On every cash
    sale" and "On every sale". At first it is "No drawer".
34. Look at the ⋮ menu of the sale page. *Expect:* nothing about a drawer yet.
35. Choose "**On every cash sale**". Sell 1 Sugar and save. *Expect:* the
    drawer opens. "Save" is as fast as before.
36. Sell 1 Sugar to Ali **on credit**. *Expect:* the drawer stays shut.
37. Choose "**On every sale**" and do step 36 again. *Expect:* it opens.
38. Choose "**Never by itself**" and sell for cash. *Expect:* it stays shut.
39. On the sale page: ⋮ → "Open the drawer". *Expect:* it opens, and a message
    says that the printer was told to open it.
40. Turn the printer off, choose "On every cash sale" again and sell. *Expect:*
    the sale is saved at once. A few seconds later a message says that the
    drawer did not open. Turn the printer on again.
41. Open the log. *Expect:* "Cash drawer opened" for steps 35, 37 and 39, each
    with the user or phone and the time. The first two name the invoice, the
    third says "Without a sale". There is no line for step 40.
42. Set the "Printer language" to "Label (TSPL)". *Expect:* the drawer setting
    says that this is not possible in label mode. **Set it back** to "Receipt
    (ESC/POS)".

If your printer is a dual one, like the Xprinter XP-365B, it has to be
switched to receipt mode itself. In label mode it cannot open a drawer.

### A keyboard

Connect the USB or Bluetooth keyboard to phone A.

43. Sell Sugar and open its line in the cart. Without touching the screen,
    type **12**, Backspace, the decimal key, **5**, Enter. *Expect:* the
    quantity is **1.5** and the line is in the cart.
44. Do the same with the comma key and with the point key. *Expect:* both work
    as the decimal separator.
45. Set a discount on the sale with the keyboard, then Enter. *Expect:* it is
    taken over.
46. Lock the app and type the PIN on the keyboard. *Expect:* it opens.
47. Stock → "Count": type a number on the keyboard and press Enter. *Expect:*
    it is saved.
48. Try the keyboard wherever else you type a number: a customer's payment,
    an expense, opening a shift, a return. *Expect:* digits, Backspace and the
    decimal key work everywhere. In the payment fields Enter only closes the
    keyboard; saving money needs a tap.

### A scanner in keyboard mode

Connect the scanner to phone A.

49. Open a new sale and **do not tap anything**. Scan Sugar. *Expect:* it is
    in the cart.
50. Scan Tea and then Sugar quickly. *Expect:* Tea once, Sugar twice, no
    digits in a field.
51. Open the line of Sugar and type 3. Do not close it. Scan Tea. *Expect:*
    Sugar is taken over with 3, and Tea comes next. The barcode is **not** in
    the quantity.
52. Scan something the shop does not have. *Expect:* the same question as with
    the camera.
53. Open the price check and scan. *Expect:* the price is shown.
54. Stock → "Count": scan. *Expect:* the product is chosen.

### The phone on its side

55. On the smaller phone, set the system font to large. Give Oil a very long
    name, for example "Sunflower oil 5 L, imported, large family pack". Turn
    the phone on its side, open a sale and type the first letters. *Expect:*
    above the keyboard you can read "+ Add" and the **whole** name of the
    first product found.

---

## Session 4: purchases

### Switch it on, the first delivery

56. On A: Settings → Stock → "Enter purchases". *Expect:* it says that
    deliveries must no longer be entered as expenses. Say yes. *Expect:* Home
    has a tile "Purchases", after a few seconds on B too.
57. Count Sugar as **10**. Purchases → "Suppliers" → "New supplier" →
    **Ahmad**, with a phone number.
58. Purchases → "Receive goods". Choose Ahmad. Scan Sugar, type **10** and the
    buying price **120**, and save the line.
59. Switch on "Paid now", type **500**, "From the drawer". Tap "Receive".
    *Expect:* a page "Changed costs". Sugar cost 100 and now costs **110**. A
    selling price is suggested (137.5, rounded the way your prices are). Tap
    it. *Expect:* Sugar sells for it, on B too.
60. Go back. *Expect:* the purchase says "Still to pay: 700", and Sugar is
    **20** on both phones.
61. Print the purchase on the receipt printer, then share it as A4. *Expect:*
    both are easy to read.
62. Sell 1 Sugar on B and look at the profit on A. *Expect:* its cost is
    counted as **110**.

### A draft, and offline

63. On B: "Receive goods", scan Tea, type 5, then go Back without receiving.
    *Expect:* B lists it as "Not received yet". The stock has not changed.
64. Turn B offline. Open that draft, choose Ahmad. Tea: **5** pieces at **40**
    and **1** under "Came free as well". Tap "Receive". *Expect:* it is
    received at once.
65. Turn B's Wi-Fi on. *Expect:* A has the purchase and 6 more Tea.
66. Receive something in dollars. *Expect:* what you owe is shown in dollars,
    apart from the pounds.
67. Receive something from "Cash purchase (no supplier)". *Expect:* it is paid
    in full, and you owe nobody.

### Put it right

68. On B, open the delivery of step 58 → ⋮ → "Correct". Give a reason, change
    10 to **12** and save. *Expect:* a new purchase with a new number and the
    **old date**. The old one says "Voided". Sugar has 2 more on both phones.
    (This is how a complete purchase is corrected.)
69. Open the new one → "Send goods back" → 2. *Expect:* a paper to print, 2
    fewer in the stock, and you owe less.
70. Try to void that purchase. *Expect:* refused, because goods were sent
    back.
71. Make a small purchase on A, paid from the drawer, and void it. *Expect:*
    goods and debt are gone, and the money is back in the drawer.
72. Turn B offline and open a purchase that A already has → "Void".
    *Expect:* B says it needs the main device. Nothing happens. Connect B.
73. Turn both phones offline. On both, enter the same delivery from Ahmad with
    the "Supplier's invoice number" **77**. Turn the Wi-Fi on. *Expect:* A's
    review list asks whether it is the same delivery. Answer "One delivery".
    *Expect:* one of the two is voided on both phones.

### A purchase that waits for its rest

This is hard to bring about on purpose. Try it once. If step 75 shows no
message, go on to session 5.

74. On B, connected: receive a delivery of about 40 different articles. The
    moment it is saved, turn B's Wi-Fi off and switch B off.
75. On A, open it → ⋮ → "Correct". *Expect, if only a part arrived:* "A part
    of this purchase has not arrived", the name of phone B, and the buttons
    "Wait" and "Correct anyway". ("Void" shows "Void anyway" instead.)
76. "Correct anyway". *Expect:* the **owner's PIN**, also when it was typed a
    moment ago, then a warning. Change something and save. *Expect:* the
    corrected purchase stands, and the log has a line with the name of B.
77. Switch B on and connect it. *Expect:* after "Synced" the stock on A does
    not change any more, and the old purchase is voided on both phones.

---

## Session 5: suppliers, money and costs

78. Open a shift on A and note what should be in the drawer. Purchases →
    "Suppliers" → Ahmad → "Pay" → **200**, "From the drawer". *Expect:* a
    voucher to print, and you owe 200 less on both phones. The shift says 200
    less in the drawer.
79. Pay something that is not from the drawer. *Expect:* the drawer stays as
    it is.
80. Pay part of the dollar debt with pounds. *Expect:* the voucher shows both
    amounts.
81. Cancel the last payment (its menu in the account). *Expect:* it is crossed
    out and the debt is back.
82. Open "To pay". *Expect:* what is due first is on top.
83. Print the "Supplier's statement". *Expect:* its last balance is the one on
    the screen.
84. Close the shift. *Expect:* its report and the daily summary have a line
    for suppliers, and the sums are right.

### The cost, by the piece and by the carton

85. Products → Sugar. *Expect:* "Average cost" and a button "Correct the
    cost". Correct it to **130**, with a reason. *Expect:* 130 on both phones.
    The profit of old sales has not changed.
86. Products → Tea → its Carton. *Expect:* "Cost of one package", which is 12
    times the average, and "Correct the cost".
87. Tap it. *Expect:* it asks for the cost of the carton. Type **1,000**.
    *Expect:* below it, about 83 for one piece. Give a reason and save.
    *Expect:* the carton now costs exactly **1,000**.
88. Sell 1 carton of Tea and look at the profit of that invoice. *Expect:* the
    cost is **1,000**.

### One supplier added twice

89. Add a supplier **Ahmad Market**, with no phone number. Receive something
    from it for 300 pounds, unpaid, and something in dollars, unpaid.
90. Note what you owe Ahmad. Open Ahmad Market → ⋮ → "Merge with another
    supplier" → Ahmad. *Expect:* a question that says what moves. Confirm.
91. *Expect:* you are on Ahmad's page. You owe the 300 pounds **and** the
    dollars there now. The purchases are listed under Ahmad. "Ahmad Market" is
    no longer offered when you receive goods, on B too.
92. On Ahmad's page: "Undo merge". *Expect:* both suppliers owe and have
    exactly what they had before step 90.
93. Wait until B says "Synced", then turn B offline. On A, merge the two
    again. On B, which has not heard of it, receive something from **Ahmad
    Market**. Turn B's Wi-Fi on. *Expect:* that purchase and its debt are on
    Ahmad's page too.

---

## Session 6: product groups

94. Products → ⋮ → "Product groups" → new group **Drinks**, with Tea and two
    more products. *Expect:* products, stock and statistics have a row of
    groups at the top. "Drinks" shows only those products.
95. Choose "Drinks" in the stock and tap "Count". *Expect:* only products of
    that group are counted.
96. Turn both phones offline, make a group **Snacks** on both, and connect
    again. *Expect:* there is **one** group "Snacks".

---

## Session 7: several places

Before you start: count Sugar as **100** and Tea as **50** on A.

97. On A: Settings → Stock → "Several places" → "Use". Then "Places" → "New
    place": **Store**, "Warehouse", "Empty now" on. Another one: **Van 1**,
    "Van", "Empty now" on. *Expect:* "Receive with confirmation" is off for
    the store and on for the van. B has the places after a few seconds.
98. Places → "Where each device sells from" → B → **Van 1**. Sell 1 Tea on B.
    *Expect:* it asks for the PIN, because the van is empty and a new van does
    not sell what it does not have. Type it. *Expect:* Tea is **−1** in the
    van and still 50 in the shop. Set B back to "The shop".

### Send and receive

99. On A: Stock → the arrow icon → "Send goods", from the shop to **Store**,
    **30** Sugar. *Expect:* at once 70 in the shop and 30 in the store. The
    transfer says "Moved".
100. Open it → the paper icon and print it on the receipt printer. *Expect:*
     from, to, the goods, **no price**, and two lines to sign.
101. Settings → "Invoice & printing" → "Document format" → Transfers → **A4**.
     Open the paper again and print or share it. *Expect:* a clean A4 page
     with the same content, no price, and both lines to sign.
102. On A: send **20** Sugar and **5** Tea to **Van 1**. *Expect:* "On the
     way". On B the arrow icon has a **1**.
103. On B: open it → "Receive" → **18** Sugar and **5** Tea. *Expect:*
     "Received, part still on the way".
104. On B: "Came later" → **1**, then "Lost" → **1**. *Expect:* 19 Sugar in
     the van, nothing on the way.
105. Send **3** Tea to the van, then on A "Cancel the transfer". *Expect:* the
     3 Tea are back in the shop, and B can no longer receive them.
106. Send **4** Sugar to the van and wait until B has it. Turn **both** phones
     offline and receive all 4 **on both**. Turn the Wi-Fi on. *Expect:* the
     van has **4 more, not 8**. A's review list says which phone did not
     count.
107. Send **1** Sugar to the van and do **not** receive it. Look at Home on A
     again after **3 days**. *Expect:* "1 transfer not received for 3 days".

### Take from

108. On B, put Sugar in the cart. Tap the place chip ("Take from"), choose
     **Store** and save. *Expect:* the store has 1 less, the shop does not.
     The next sale takes from the shop again.
109. **One line from somewhere else:** put Sugar **and** Tea in the cart. Open
     the line of Sugar, tap "From: …" and choose **Store**. Leave Tea as it
     is. *Expect:* the line of Sugar names the store. Save. *Expect:* Sugar
     went from the store, Tea from the shop. The invoice page names the store
     for Sugar. The printed invoice names no place.
110. Return that Sugar. *Expect:* it goes back to the **store**.
111. On A, set the minimum of Sugar in the shop to 80. Stock → "Low".
     *Expect:* it says how many the store has and how many to move.
112. Purchases → "Receive goods" → "Place" → **Store**, 10 Sugar. *Expect:*
     the store has 10 more, and the paper names the place.
113. Stock → ⋮ → "Places report". *Expect:* stock and value of every place,
     the movements, and the Sugar that was lost in step 104.

---

## Session 8: stocktakes

114. **On B** (the counter): Stock → ⋮ → "Stocktakes" → "New stocktake".
     *Expect:* a note that every device can count and that the main device
     applies it. Place "The shop", "Everything", "Start counting".
     *Expect:* A lists it after a few seconds.
115. On B: "Count" → Sugar **40**, then Sugar again **30**. *Expect:* both
     lines are listed. Tap the 30 and count it again as **31**. *Expect:* the
     30 is crossed out.
116. On A: open the same stocktake → "Count" → Tea **48**. On B count Tea
     **47**.
117. On B: look for "Review and apply". *Expect:* B says that this is done on
     the main device.
118. Turn B offline and count Oil **5** on B. On A: "Review and apply".
     *Expect:* "Devices that have not reported" names B. "Counted by two
     devices" shows Tea with both numbers.
119. **Count again:** tap "Count again" at Tea and type **50**. *Expect:* Tea
     is no longer under "Counted by two devices". It counts as 50.
120. Turn B's Wi-Fi on and wait for "Synced". *Expect:* Oil is in the review,
     and Tea is still 50.
121. Tap "Count again" at a difference (Sugar) and type **70**. *Expect:* the
     difference changes at once.
122. "Apply" and confirm. *Expect:* both phones have the counted numbers: Tea
     50, Sugar 70, Oil 5. The stocktake says "Applied".
123. New stocktake on A → "Groups" → **Drinks**. Count one product and review.
     *Expect:* "not counted" names only products of that group. Cancel it.

---

## Session 9: users, permissions and the activity log

You need three users with a PIN each: you as the **owner**, a manager
**Mona** and a cashier **Sami** (Settings → Security → Users).

### Everything is written down

124. On A as Mona: sell 1 Tea with a big discount, change a price, change
     Ali's phone number, take a payment from Ali, void one sale. Lock the app
     and type one wrong PIN for Mona.
125. Open the log as the owner. *Expect:* one line for each of these, the
     newest on top, with Mona, the phone and the time. The wrong PIN itself is
     **nowhere**.
126. Tap the line of the price. *Expect:* the old and the new price, and a
     button that opens the product.
127. Look for a way to change or delete a line. *Expect:* there is none.
128. Search for **Ali**. Then filter by Mona, and by "Voids & returns".
     *Expect:* only fitting lines each time.
129. Export the list to Excel and to PDF. *Expect:* the same lines as on the
     screen.
130. Turn B offline. As Sami on B: sell, void it, type a wrong PIN. Turn the
     Wi-Fi on. *Expect on A:* all of it, with Sami, phone B and the time it
     **was done**.

### Who may do what

131. As Sami: open a sale → ⋮ → "Open the drawer". *Expect:* a manager or the
     owner is asked for. Give the cashier's role "Open the cash drawer without
     a sale". *Expect:* now it opens, and the log names Sami. A cash sale
     opens the drawer without this permission too.
132. As Sami: look at Home. *Expect:* no "Purchases" and no "Activity log",
     and the stock only as the role allows.
133. Give Sami "Receive goods" but not "see costs". Receive something as Sami.
     *Expect:* no price anywhere. As the owner, open it → "Fill in the
     prices". *Expect:* cost and debt are right afterwards.
134. As Sami: open the line of a product in the cart. *Expect:* no "From: …".
     Give the role "Send and receive goods between places". *Expect:* now it
     is there.
135. As the owner: give the manager's role "View the activity log" → "Only
     the user Sami". Sign in as Mona. *Expect:* she sees Sami's lines only.
     Change it to "Everything". *Expect:* she sees all.

### Alerts and notifications

136. As the owner on A: Settings → Security → "Alerts". *Expect:* limits for
     voids, discounts, cash short and so on, and "Notify me on this phone",
     switched on. If a line there says that notifications are blocked, tap it
     and allow them.
137. Put A on the table with Souqi in the background. As Sami on B, sell and
     void **three** times. *Expect:* after a few seconds a notification on A
     that names Sami and the three voids.
138. Tap it. *Expect:* after the PIN, if it is asked, the lines of the log it
     is about.
139. Make Sami void a fourth sale. *Expect:* the notification changes. There
     are not two of them.
140. Sign in as Sami **on A** and make another alert on B. *Expect:* the
     notification only says how many things there are to look at, without a
     name or an amount. On the lock screen it never says more than that.
141. Sign in as Mona **on B** (she may see the log since step 135). On A, sign
     in as Sami, then sell and void three times. *Expect:* a notification on
     B.
142. Switch "Notify me on this phone" off on A and make another alert.
     *Expect:* no notification on A. The card on Home and the list are still
     there. Switch it on again. *Expect:* nothing old is notified.
143. Look at the daily summary. *Expect:* at its end the same alerts.

---

## Session 10: backup, archive, switching off

144. On A make a backup and restore it on A. *Expect:* suppliers, purchases,
     places, transfers, stocktakes and the whole log are there. The log has a
     new line about the restore.
145. Restore an **old** backup made with 1.4. *Expect:* it opens, and "Keep
     stock" is off. Then restore the backup of step 144 again.
146. Settings → Stock → "Several places" off. *Expect:* it asks first. After
     that no screen names a place, and B sells from the shop.
147. "Enter purchases" off. *Expect:* the tile is gone on both phones. The
     cost of Sugar is its last average.
148. "Keep stock" off. *Expect:* the sale says nothing about stock.
149. Print the three papers of step 1 again. *Expect:* they look as they did
     then.
150. Switch all three on again. *Expect:* suppliers, balances, places and
     transfers are still there. Every product is "Not counted yet".

---

## Session 11: a normal day

151. Use both phones for one day like in the shop: with printer, drawer and
     scanner, with B offline for an hour. *Expect:* saving is always one tap,
     and in the evening both phones show the same stock, the same debts and
     the same cash.
152. Restart both phones and open Souqi. *Expect:* "Synced" after a few
     seconds, and nothing is asked again.

---

## Session 12: ordering, expiry, reports, Excel (new in 2.0.6)

### The update

153. *Only if the phones still have 2.0.5 or 2.0.6:* install
     `releases/2.0.7+23/souqi-2.0.7+23-arm64.apk` on A. *Expect:* B says that
     the app has to be updated, and both still sell. Install it on B.
     *Expect:* "Synced", and Settings → About shows **2.0.7 (23)** on both.

### What to order

154. Count again (session 10 left every product "Not counted yet"): Sugar
     **5**, Tea **30**, Oil **3**. All in the shop.
155. Stock → Sugar → "Minimum": minimum **10**, "Fill up to" **60**.
     *Expect:* the line shows both numbers.
156. Stock → Oil → "Supplier of this product" → your supplier from session 4.
     Give Oil the minimum **10** and leave "Fill up to" empty.
157. Purchases → "What to order". *Expect:* your suppliers with the number of
     products, and what was never counted is not there.
158. Open the supplier of Oil. *Expect:* Oil with at least **17** (twice the
     minimum, less 3). Under it: how many are there, and how many were sold in
     30 days.
159. Change "Should last after it comes" from 7 to **30** days and open the
     supplier again. *Expect:* products that sell well ask for more.
     *Expect also:* a product that was at 0 for some days says "Out of stock on
     … of 30 days", and how many were sold in how many days in stock.
160. Open the supplier of Tea, or add Tea with the search field: **2** cartons.
     *Expect:* "= 24 piece" below it.
161. Tap Sugar and change the number. Go back without saving. *Expect:* it asks
     first.

### An order

162. Make an order with Sugar **20** and Tea **2 cartons**, and tap "Send or
     print". Send it to yourself by WhatsApp, print it on the receipt printer,
     then as A4. *Expect:* clean papers with the supplier, a number and the
     goods, **without prices**.
163. Make another order and switch on "Show prices on the order". *Expect:* the
     last prices and "Estimated total" are on the paper.
164. Purchases → "What to order" again. *Expect:* what you ordered is taken off
     the suggestion ("already ordered").
165. On B, offline: make a small order. Turn the Wi-Fi on. *Expect:* it is on A,
     and its number has B's letter.
166. On A: Purchases → "Orders" → the order of step 162 → receive it, but only
     **12** Sugar and no Tea. *Expect:* "Partly received", "12 of 20 came", and
     stock goes up by 12.
167. Receive again from the same order. *Expect:* it starts with **8** Sugar and
     the Tea. Go back without saving.
168. Void the purchase of step 166 (its menu). *Expect:* the order says "Nothing
     came yet", and Sugar is down by 12.
169. Cancel the order. *Expect:* it is under "Cancelled", and "What to order"
     suggests the goods again.

### Expiry

170. Receive **6** Oil with an expiry date **10 days** from today, and **6** more
     with a date in **6 months**.
171. Stock → ⋮ → "Expires soon". *Expect:* Oil with the first date and "About …
     left". With "All" both dates are there.
172. Sell 4 Oil. *Expect:* the number of the **first** date is smaller.
173. Tap the line. *Expect:* "Write off" opens with that number and the reason
     "Expired". Change it to 1 and save. *Expect:* one less in stock.
174. Stock → Sugar → count it, and choose an expiry date in the same dialog.
     *Expect:* Sugar is on "Expires soon".

### Reports

175. Stock → ⋮ → "Stock reports". Open every one: "Slow movers", "Stock on a
     past date" (yesterday), "Purchases of a period", "Price history of a
     product", "What we owe, by age". *Expect:* the numbers fit what you did.
176. Export one of them to Excel and open it on the PC. *Expect:* the same
     lines, amounts are numbers, and in Arabic the sheet runs from right to
     left.
177. Open "What we owe, by age" and compare it with "To pay". *Expect:* the same
     total.
178. On B sign in as Sami. *Expect:* no value and no purchase price in any
     report, also not in the Excel file.

### Products from Excel

179. On A make a **backup** first.
180. Products → ⋮ → "Import products from Excel" → "Save the template". Open the
     file on the PC.
181. Fill in five new products: name, barcode, price, unit. Give **three** of
     them stock too. Write one barcode that starts with **0**. Add a row for **Sugar** with a new price.
     Add two wrong rows: one with the barcode of another row, one with the unit
     "xyz".
182. Copy the file to A and choose it. *Expect:* 5 new, 1 changed, 2 errors, and
     each error says what is wrong. The barcode still has its 0. Nothing has
     changed in Products yet.
183. Import. *Expect:* the five products with price and stock, the new price of
     Sugar, and the same on B after a moment. The log has **one** line for the
     import.
184. Sell one of the three with stock on B.
185. Back on the import page: "Take the whole import back". *Expect:* the two
     without stock are gone. The three with stock are switched off (not
     deleted, because their count stays in the history), and the sale is still
     there. Sugar has its old price.
186. If you have a price list with **thousands** of products: import it, and sell
     on A **while it runs**. *Expect:* saving a sale is as fast as always. Close
     the app in the middle and open the page again. *Expect:* it offers to go
     on. Afterwards take it back.

---

## Session 13: vans, a distributor's phone, archiving a year (new in 2.0.7)

**A is the shop, B is the distributor.** Both on the shop's Wi-Fi, both
"Synced". You need "Several places" on and the place **Van 1** of session 7.

### Before you start

187. On A count Sugar **100**, Tea **50** and Oil **20** in the shop. Every one
     of them needs a cost (receive one of each if it has none).
188. On A: Stock → Van 1 → "Count" everything in it as **0**. (If something is
     still on the way to it, receive it first.)
189. On A look at Settings → Devices & sync. *Expect:* B is an ordinary device.

### B becomes a distributor's phone

190. **On B, offline:** sell 1 Tea. Leave the Wi-Fi off.
191. On A: Settings → Stock → Places → "Where each device sells from" → B →
     **Van 1**. *Expect:* the app offers to make B a distributor's phone and
     says what it forgets and what it keeps. Say yes.
192. Turn B's Wi-Fi on and wait for "Synced". *Expect:* the sale of step 190 is
     on A. On B: **no** Purchases, no suppliers, no profit, no cost at any
     product, also when you sign in as the Owner.
193. On B open Stock. *Expect:* only Van 1. The stock of the shop and of the
     Store is nowhere.
194. On B open a customer with a debt, and an old invoice of A. *Expect:* both
     are there, without a cost or a profit.
195. On B open the activity log as the Owner. *Expect:* only what was done on B.
196. On B: Settings → Devices & sync. *Expect:* it says that this is a
     distributor's phone, and that it cannot become the main device. On A, B
     has "Distributor's phone" under its name.
197. On B: Settings → Backup & restore. *Expect:* a note that this backup is not
     enough to bring the shop back.
198. Close Souqi on B completely and open it again. *Expect:* everything as
     before, and "Synced".

### Load the van

199. On A: Home → "Vans" → Van 1. *Expect:* B's name, "last contact" a moment
     ago, and "The van is empty".
200. "Load van" → "Today's sales" and then "Yesterday's sales". *Expect:* a list
     from the sales of that day, or "There is nothing to fill in".
201. Set the list to **20** Sugar, **10** Tea and **5** Oil. *Expect:* each line
     says how many are in the van and how many the sender has. Send it.
202. On B: Home. *Expect:* "A load waits for you to receive it". Try to sell a
     Sugar **before** you receive it. *Expect:* it asks for the PIN, because
     the van is empty. Do not sell.
203. Receive everything on B. *Expect:* B has 20, 10 and 5. A has 80, 40 and 15
     in the shop (or what it had, less the load).

### A day on the road

204. **Turn B's Wi-Fi off** for the whole part. If shifts are on, open one on B.
205. On B sell **8** Sugar for cash, **3** Tea on credit to Ali, and take a
     payment from Ali. *Expect:* each sale is saved in one tap.
206. Try to sell **20** Sugar on B. *Expect:* refused without the PIN: there are
     12. Do not sell.
207. Return **1** Sugar on B. *Expect:* 13 Sugar in the van.
208. On A open "Vans" → Van 1. *Expect:* the figures of before the drive, and
     the time of the last contact.
209. On A receive goods from a supplier, and change the **selling** price of Oil.

### End of day

210. On B, still offline: Home → "End of day". *Expect:* how much was sold and
     the cash collected (or a note to count the cash first), and every product
     with loaded, sold and "should be".
211. Leave "Goes back" on. Tap Sugar: **2** damaged, **10** go back, so **1** is
     missing. Leave Tea (7) and Oil (5) as they are.
212. "End the day". *Expect:* it says what goes back, what is written off and
     that one product has a difference. Confirm. *Expect:* the van is empty.
     "Shift and drawer" leads to the shift.
213. Turn B's Wi-Fi on. *Expect:* the new price of Oil is on B. **The supplier
     and the purchase of step 209 are not.**
214. On A open "Vans". *Expect:* "Goods brought back wait to be received".
     Receive **10** Sugar, **7** Tea but only **4** Oil. *Expect:* the missing
     Oil stays "on the way" until you say "Lost" or "Came later".
215. On A: Van 1 → today. *Expect:* sales, returned, cash, "Damaged and missing"
     and, with costs, the profit of the van after losses. The invoices of B
     have a cost on A.
216. On A, the activity log: *Expect:* "Van: end of day" once, with B's user.
217. The next morning: "Load van" → "Last load". *Expect:* the goods of
     step 201.

### Back to an ordinary phone

218. On A: Settings → Devices & sync → B → "Give it the whole shop again".
     *Expect:* it asks, and says what B gets.
219. Wait for "Synced" on B. *Expect:* costs, profit, suppliers, purchases and
     every place are back, also the purchase of step 209. The costs of B's own
     sales are the same as on A.
220. Make it a distributor's phone again. **While it says it is syncing, close
     Souqi on B** and open it again. *Expect:* it finishes, and there are no
     costs and no suppliers.
221. *Only if you have a third phone:* add it with the switch "Distributor's
     phone" on. *Expect:* it has no suppliers and no costs from the first
     second.

### Merging products with an open order

222. On A make a second product with the name **sugar** and order **10** of it.
     Then merge the two (Products → ⋮ → "Merge duplicates"). *Expect:* the open order
     names the Sugar that you kept, and "What to order" counts the 10.

### Archiving a year

You need sales of a past year. The phones have some if you used them last year.
If not, skip this part and note it.

223. On A write down the stock of Sugar, Tea and Oil in every place, their
     costs, and the profit of last year. Make a backup.
224. Settings → "Archive old years" → last year. **While it runs, sell on A.**
     *Expect:* saving a sale is as fast as always.
225. Compare with step 223. *Expect:* the same stock, the same costs, the same
     profit.
226. Wait for "Synced" on B. *Expect:* the same stock on B, and the old invoices
     are gone there too.
227. Stock → ⋮ → "Stock reports" → "Stock on a past date" → a day of last year.
     *Expect:* it says that it cannot be told, because the sales were archived.
     A day of this year works.
228. On A, start the archive of another past period and close Souqi in the
     middle. Open it again. *Expect:* it goes on, and the stock is right.

---

## If something is wrong

Write down the step number, what you saw, and the time. On that phone open
Settings → About → "Share error log" and send it.
