# Phone test: 2.0.0 (16), two phones

This version adds **stock**: how many of each product are left. It also locks
the whole backup file with its password. Do the parts in order.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Same Wi-Fi.
- Use **test phones or a test shop only**. Do not use real shop data.
- A licence on A that has stock in it (`--features ...,stock`), and at least
  2 devices. A phone still in its trial has everything.
- Three real articles with barcodes (below: **Sugar**, **Tea**, **Oil**), and
  a carton with a barcode of its own if you have one.

"**Offline**" means the phone's Wi-Fi is off.
"**Close the app**" means swipe it away from the recent apps.

---

## Part 1: install, and nothing has changed

1. Before the update, print or share one invoice and the daily summary on A.
   Keep them.
2. On B, go offline and sell one thing. Do not connect B again yet.
3. Install `releases/2.0.0+16/souqi-2.0.0+16-arm64.apk` **on A only**, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* A opens with its old data. Settings → About shows
   **2.0.0 (16)**.
4. Turn B's Wi-Fi on. *Expect:* B asks for the update. Both phones still
   sell.
5. Install the same file on B. *Expect:* B says "Synced", and the sale of
   step 2 is on A **once**.
6. On A, look at Home, the sale page, a return, and the products. *Expect:*
   nothing new anywhere. Only Settings has a new section, "Stock", and it is
   off.
7. Print or share the same invoice and the daily summary again. *Expect:* the
   same papers as in step 1.

---

## Part 2: switch it on and count

8. On A: Settings → Stock → "Keep stock". *Expect:* Home has a new tile,
   "Stock". After a few seconds B has it too.
9. Open "Stock" on A. *Expect:* every product shows "–" and "Not counted
   yet". Services and scratch cards are not in the list.
10. Sell one Sugar. *Expect:* no note on the line, one tap on Save.
11. On A: Stock → "Count". Scan Sugar, type **20**, then scan Tea.
    *Expect:* Sugar is saved by the second scan, with nothing to tap. Type
    **10** for Tea and press "Save".
12. Scan Sugar again. *Expect:* "already 20", with "Add" and "Replace". Press
    "Add", type **5**, "Save". *Expect:* 25.
13. Choose "+1 per scan". Scan Oil four times, then press "Save".
    *Expect:* 4.
14. Scan a barcode the shop does not have. *Expect:* the same question as at
    the sale: a new product, or a product you have. Make a new one and count
    it.
15. Only with a carton barcode: scan the carton and type 2. *Expect:* it
    says how many pieces that is, and adds them up in pieces.
16. Type a number and press the Back button instead of "Save". *Expect:* the
    number is saved.
17. Look at "Stock" on B. *Expect:* the same numbers as on A.
18. On B: Stock → "Count". Count one product. *Expect:* A shows it within
    seconds.

---

## Part 3: selling

19. On B, sell 2 Sugar. *Expect:* 23 on both phones.
20. On A, sell 30 Tea. *Expect:* the line says "Only 10 … left". Save is
    still **one tap**. Tea is now **−20**, and "Stock" has a chip
    "Below zero (1)".
21. Void that sale. *Expect:* Tea is 10 again on both phones.
22. Sell 3 Oil, then return all 3 from the invoice. For the return choose
    "Damaged". *Expect:* the money is given back as always, and Oil stays at
    **1**.
23. Open Oil in "Stock". *Expect:* the history shows the count, the sale, the
    return and the write-off, each with how many were left.

### The last piece, sold twice

24. Make B offline. On both phones sell the last Oil. *Expect:* both phones
    save at once.
25. Turn B's Wi-Fi on. *Expect:* both invoices are there, and Oil is **−1**
    on both phones.

### Forbid

26. On A: Settings → Stock → "Selling more than in stock" → "Forbid". Set a
    shop PIN first if there is none (Settings → Security). Wait until B has
    it.
27. On B, sell 50 Tea. *Expect:* the PIN is asked, and it names Tea. Without
    the PIN nothing is saved. With it the sale goes through.
28. On B, sell 1 Sugar. *Expect:* nothing is asked.
29. Set it back to "Warn".

---

## Part 4: the count that is right although a phone was offline

30. Count Sugar as **40** on A. Wait until B shows 40.
31. Make B offline. Sell **3** Sugar on B.
32. Now imagine the shelf: the three are gone, 37 are there. On A, open Sugar
    → "I counted…" → **37**.
33. Sell **2** more Sugar on B, still offline.
34. Turn B's Wi-Fi on. *Expect after a few seconds:* **35** on both phones,
    not 32.

---

## Part 5: write-offs, minimum, unit

35. On A open Tea → "Write off" → 2, "Expired". *Expect:* two fewer. Press
    "Cancel the write-off" on that line. *Expect:* they are back.
36. On A open Tea → "Minimum" → a number above what is left. *Expect:* Tea is
    red in the list, and Home says "Low stock" on both phones. The daily
    summary has the line "Products low in stock".
37. On A edit Sugar and change its unit from piece to box. *Expect:* the app
    asks you to count it in the new unit at once.
38. Only with "Profit" switched on: Stock → the button at the top → "Stock
    value". *Expect:* a total at cost; products without a cost are counted
    separately.

---

## Part 6: who may do it

39. On A: Settings → "Other devices can count stock" off. On B try to count.
    *Expect:* it is refused and says where to switch it on. B still sells.
    Switch it on again.
40. Only in a shop with users: sign in on B as a cashier. *Expect:* no
    "Stock" tile. Set "Forbid", then sell more than there is. *Expect:* a
    manager is asked. Roles → the group "Stock" has four new permissions.

---

## Part 7: the backup

41. On A make a backup (Settings → Backup & restore) with a password. Copy
    the file to a PC, rename it to `.zip` and open it. *Expect:* you can see
    the date and the number of rows, but no product or customer name can be
    read in any file.
42. Restore that backup on A. *Expect:* a wrong password is refused and
    changes nothing. With the right one everything is there, also the stock.
43. Restore an **old** backup, made with 1.4. *Expect:* it restores. "Keep
    stock" is off and nothing is counted.

---

## Part 8: switch it off

44. On A: Settings → Stock → "Keep stock" off. *Expect:* it asks first. Then
    the tile is gone on both phones, and the sale says nothing about stock.
45. Switch it on again. *Expect:* everything is "Not counted yet", because
    nobody subtracted what was sold in between.

---

## If something is wrong

Write down the step number, what you saw, and the time. On that phone open
Settings → About → "Share error log" and send it.
