# Phone test: 2.0.2 (18), two phones

This version adds **several places**: warehouses and vans, sending goods
between them, and **stocktakes** that several people count at the same time.
Do the parts in order.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Same Wi-Fi.
- Use **test phones or a test shop only**. Do not use real shop data.
- A licence on A that has stock in it (`--features ...,stock`), and at least
  2 devices. A phone still in its trial has everything.
- The phones of the 2.0.1 test are fine, with stock and purchases switched
  on. Switch "Profit" on in Settings (Part 8 needs it).
- Two real articles with barcodes (below: **Sugar** and **Tea**). Count Sugar
  as **100** and Tea as **50** in the shop. Give Sugar a cost.

"**Offline**" means the phone's Wi-Fi is off.

---

## Part 1: install, and nothing has changed

1. Before the update, print or share on A: one invoice, one purchase, the
   daily summary and the stock value. Keep them.
2. On B, go offline and sell one Sugar. Do not connect B again yet.
3. Install `releases/2.0.2+18/souqi-2.0.2+18-arm64.apk` **on A only**, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* A opens with its old data. Settings → About shows
   **2.0.2 (18)**.
4. Turn B's Wi-Fi on. *Expect:* B asks for the update. Both phones still
   sell.
5. Install the same file on B. *Expect:* B says "Synced", and the sale of
   step 2 is on A **once**.
6. Look at Home, a sale, the stock and the purchases. *Expect:* nothing new.
   Only Settings → Stock has a new switch, "Several places", and it is off.
7. Print or share the same four papers again. *Expect:* the same as in
   step 1, with no word about a place.

---

## Part 2: switch it on, and make the places

8. On A: Settings → Stock → "Several places". *Expect:* the app explains it.
   Press "Use". (In a shop with users it then asks whether managers get the
   new permissions. Say yes.)
9. Tap "Places". *Expect:* only "The shop".
10. "New place" → name **Store**, kind "Warehouse". *Expect:* "Receive with
    confirmation" is **off**. Switch "Empty now" on. Save.
11. "New place" → name **Van 1**, kind "Van". *Expect:* "Receive with
    confirmation" is **on**. Switch "Empty now" on. Save.
12. Try a third place called **store**. *Expect:* refused: another place has
    this name.
13. On B: Stock. *Expect:* after a few seconds a row of places at the top
    (the shop, Store, Van 1), an arrow icon for transfers and a menu with
    "Stocktakes" and "Places report".
14. On B: Settings → Stock → "Places". *Expect:* the three places, but no
    "New place": places are made on the main device.

---

## Part 3: where each phone sells from

15. On A: Places → "Where each device sells from" → B → **Van 1**.
16. On B sell 1 Tea. *Expect:* the sale is saved at once, as always.
17. On A: Stock → choose "Van 1" at the top. *Expect:* Tea is **−1** there.
    In "The shop", Tea is still 50.
18. On A: Places → Van 1 → switch "In use" off. *Expect:* refused, and the
    message names phone B.
19. Set B back to "The shop". Sell 1 Tea on B. *Expect:* Tea is 49 in the
    shop.

---

## Part 4: send goods to the store (one step)

20. On A: Stock → arrow icon → "Send goods". From **The shop**, to
    **Store**. Scan Sugar, type **30**, then "Send 1 products".
    *Expect:* at once Sugar is **70** in the shop and **30** in the store,
    on both phones after a few seconds. The transfer says "Moved".
21. Open it → paper icon. Print it, then send it by WhatsApp.
    *Expect:* "Transfer …", from, to, "Sugar 30", **no price anywhere**, and
    two lines to sign: "Handed over by" and "Received by".

---

## Part 5: send goods to the van, receive them

22. On A: send **20 Sugar** and **5 Tea** from the shop to **Van 1**.
    *Expect:* the shop loses them at once; the transfer says "On the way";
    the arrow icon on B has a **1** on it.
23. On B: open it → "Receive". Type **18** Sugar and **5** Tea. Save.
    *Expect:* the van has 18 Sugar and 5 Tea. The transfer says "Received,
    part still on the way", with "on the way 2".
24. On B: "Came later" → **1**. Then "Lost" → **1**. *Expect:* the van has
    19; nothing is on the way; the transfer says "Received". A write-off
    "Lost on the way" of 1 Sugar is in the van.
25. Send **10 Sugar** to the van. On B: "Receive" → type **12**. *Expect:*
    the van takes in 12, and the shop loses 2 more. A has a line on its
    review list ("To review"): more came than was sent.
26. Send **3 Tea** to the van. On A: "Cancel the transfer". *Expect:* the 3
    Tea are back in the shop. On B the transfer says "Cancelled" and has no
    "Receive".

### Received twice

27. Send **4 Sugar** to the van. Wait until B has it. Turn **both** phones
    offline.
28. On A and on B: open it → "Receive" → **4**. Turn the Wi-Fi on again.
    *Expect:* the van has **4 more, not 8**. A's review list says the
    transfer was received twice and which phone's paper did not count.
29. Send **2 Tea** to the van. With both phones online, receive it on A.
    Then at once receive it on B. *Expect:* B refuses within 5 seconds:
    "Already done … on" phone A.

### Forgotten

30. Send **1 Sugar** to the van and do not receive it. Come back to this
    step after **3 days** (do the other parts meanwhile). *Expect:* Home on
    A shows "1 transfers not received for 3 days". Tap it, receive the
    transfer, and the card goes.

---

## Part 6: "Take from" and low stock

31. On B (selling from the shop): put Sugar in the cart. *Expect:* a chip
    "Take from". Choose **Store** and save. *Expect:* the store has one
    Sugar less, the shop has not. The next sale takes from the shop again.
32. On A: Sugar → minimum in the shop **80**. Stock → filter "Low".
    *Expect:* Sugar shows "Store: 29 → move …" under it.

---

## Part 7: a stocktake on two phones

33. On A: Stock → menu → "Stocktakes" → "New stocktake". Place **The shop**,
    "Everything", "Hide what there should be" on. "Start counting".
34. On A: "Count". Scan Sugar, type **40**. Scan Sugar again, type **30**.
    *Expect:* both lines are listed; Sugar counted so far 70.
35. Tap the 30 line → count it again → **31**. *Expect:* the 30 line is
    marked replaced; Sugar counted so far 71.
36. On B: open the same stocktake (B sees it after a few seconds) → "Count".
    Scan Tea, type **48**. Then turn B **offline** and count Sugar **5**.
37. On A: count Tea **1**. Sell 1 Tea. Count Tea **2** again.
38. On A: "Review and apply". *Expect:*
    - "Devices that have not reported": phone B, with when it was last heard.
    - "Counted by two devices": Tea, with A's and B's numbers.
    - "Sold while it was being counted": Tea, with the times.
    - Differences, largest value first (with values only if you see costs).
39. Turn B online. Wait until it says "Synced". Back on A: review again.
    *Expect:* B is no longer in "not reported"; Sugar includes B's 5.
40. For Tea choose "Only" phone B. Press "Apply" and confirm. *Expect:* Sugar
    and Tea have the counted numbers on both phones. The stocktake says
    "Applied". "Count" is gone.
41. Turn B offline, open the stocktake on B and try to count. *Expect:* B
    still has it open and takes the line. Turn B online. *Expect:* A's
    review list says lines were counted after the stocktake was finished.
    The stock does not change.

### A part

42. "New stocktake" → "Groups" → choose a group (or "A list" → Sugar only).
    Count one product, review. *Expect:* "not counted" lists only the
    products of that part.

---

## Part 8: reports per place

43. On A: Stock → menu → "Places report". *Expect:* the stock and value of
    the shop, Store and Van 1 ("On the way" only while something is on it),
    movements by type for 7 / 30 / 90 days, and the losses — the "Lost on
    the way" of step 24 under Van 1.
44. The same on B. *Expect:* the same numbers, with "as of" the last sync.

---

## Part 9: purchases and a place

45. On A: Purchases → "Receive goods". *Expect:* a field "Place". Choose
    **Store**, receive 10 Sugar. *Expect:* the store has 10 more, the shop
    not. The purchase paper says "Place: Store".
46. Open that purchase → "Correct". Change a number, then go back without
    saving. Open the purchase → "Correct" again. *Expect:* the correction is
    still there as you left it.
47. Delete a product that is in a group, on A only, while B is offline and
    sells it. Connect B. On A's review list → "Bring it back". *Expect:* the
    product is back **in its group**.

---

## Part 10: who may do it (only in a shop with users)

48. Sign in as a cashier. *Expect:* no "Take from" on the sale screen; the
    stock shows only the place of this phone; "Send goods" and "New
    stocktake" ask for a manager first.
49. Roles → Cashier → give "Send and receive goods between places".
    *Expect:* "Take from" and "Send goods" appear for the cashier.
50. On B as a manager: a stocktake → "Review and apply". *Expect:* B says
    this is done on the main device.

---

## Part 11: switching it off

51. Make a backup on A and restore it on A. *Expect:* places, transfers and
    stocktakes are all there.
52. Settings → Stock → "Several places" off. *Expect:* it asks first. Then
    no screen names a place; B sells from the shop again; the papers look as
    in step 1.
53. Switch it on again. *Expect:* the places, B's van and the transfers are
    still there.

---

## If something is wrong

Write down the step number, what you saw, and the time. On that phone open
Settings → About → "Share error log" and send it.
