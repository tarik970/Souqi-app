# Phone test: 1.4.7 (15), two phones

One list for everything: the basics, the 12 items of 1.4.6 (never tried on
phones) and the 3 new fixes. Do the parts in order. Part 5 wipes phone B, so
it is last.

A number in square brackets, like **[7]**, is the item of the 1.4.6 fix list.

## What you need

- **Phone A**, the main device, and **phone B**, the counter. Same Wi-Fi.
- Use **test phones or a test shop only**. Do not use real shop data.
- A licence on A with users, shifts, card codes, A4 (wholesale) and at least
  2 devices. A phone still in its trial has all of these.
- A PC with a USB cable, for Part 5 only.

"**Offline**" means the phone's Wi-Fi is off.
"**Close the app**" means swipe it away from the recent apps.

---

## Part 1: install

1. Install `releases/1.4.7+15/souqi-1.4.7+15-arm64.apk` on both phones, over
   the old version. (If a phone refuses it, use the `-universal.apk`.)
   *Expect:* both open with their old data. Settings → About shows
   **1.4.7 (15)**.
2. Only if the two phones were already paired: open both on the same Wi-Fi.
   *Expect:* B says "Synced". 1.4.6 and 1.4.7 work together. A phone with
   1.4.5 or older says that it needs the update.

---

## Part 2: the basics

### Pairing

3. If B is already in the shop: on B, Settings → Devices & sync → "Leave the
   shop". *Expect:* B says it works on its own.
4. On A: add two products with prices. Give one of them a barcode. Add a
   product **Scratch card** (a card / service product) and switch on "Sold
   from code stock". In "Card stock", load 20 codes into it ("Load codes" →
   "Paste", one code per line). *Expect:* the stock shows 20.
5. On A: Settings → Devices & sync → "Make this phone the main device" (skip
   if it is already). *Expect:* a notification that stays.
6. On A: "Add a device". On B: Devices & sync → "Join a shop" → "Scan the
   code" → "Back up and join". On A: "Add". *Expect:* B says "This phone
   joined the shop", shows A's products, and its Home says "Synced".

### Selling offline, then uploading

7. Make B offline. Sell three things for cash. *Expect:* each Save is
   immediate; B says "3 waiting".
8. Turn B's Wi-Fi on. *Expect:* the count goes to zero by itself. A has each
   of the three invoices **once**, with B's number prefix.

### Cards

9. On B open "Card stock". *Expect:* "On this device: 10".
10. Make B offline and sell 2 Scratch cards. Open the invoice. *Expect:* Save
    is immediate, two codes are on the paper, and B says "On this device: 8".
11. Turn B's Wi-Fi on. *Expect on A:* those two codes are sold, on B's
    invoice, and no code is sold twice.

---

## Part 3: the 12 items of 1.4.6

### Set up (once)

12. On A: Settings → Security → Users. Set the Owner's PIN, then add **Mona**
    (Manager) and **Sami** (Cashier), each with a PIN. In "Roles and
    permissions" → Cashier, switch on: "Sell on credit", "Sell with a part
    payment", "Open the debts", "Take debt payments", "Open the customers".
    Leave "Returns" off. *Expect:* after a few seconds B asks "Who is
    selling?".
13. On A: Settings → Shifts & cash drawer → "Use shifts". Add a customer
    **Ahmad** with a credit limit of **20,000**, and sell him 10,000 on
    credit. *Expect on A and B:* Ahmad owes 10,000.

### Connecting [6]

14. **[6]** Put A on the table, screen off, app not closed. On B, close the
    app and open it. *Expect:* "Synced" within a few seconds, without
    touching A. Do this five times.
15. **[6]** With B open: Wi-Fi off, wait for "Offline", Wi-Fi on. *Expect:*
    "Synced" within seconds.
16. **[6]** Close the app on A. Open B (*expect:* "Offline" after it has
    looked). Now open A. *Expect:* B says "Synced" within about 10 seconds,
    without touching B.

### Payments [1] [2]

17. **[1]** Sign in on B as Mona. On A and on B open "Record payment" for
    Ahmad, type **10,000** on both, and press Save on both at the same
    moment. *Expect:* one is saved. The other says "The customer owes
    nothing." or "The customer owes only …". Press Cancel there. Ahmad owes 0
    on both phones.
18. **[1]** Open that invoice of 10,000 on both phones. *Expect:* "Paid in
    full".
19. **[1]** Sell Ahmad 5,000 on credit. On B take 8,000. *Expect:* "The
    customer owes only 5,000". Press "Save with credit". *Expect:* both
    phones show Ahmad with a credit of 3,000. Then reverse that payment.
    *Expect:* Ahmad owes 5,000 again.
20. **[1]** Make B offline and open "Record payment" for Ahmad. *Expect:* it
    says "Balance as of …". Take 5,000 on B, then take 5,000 on A. Turn B's
    Wi-Fi on. *Expect on A:* "To review" says Ahmad paid more than the debt,
    with "Refund 5,000" and "Keep as credit". Press "Refund 5,000". Ahmad
    owes 0 on both phones.
21. **[2]** Sell Ahmad 2,000 on credit and take a payment of 2,000 on A. Wait
    until B shows it. On both phones open that payment, start to reverse it,
    and confirm on both at the same moment. *Expect:* one succeeds. The other
    says it was already reversed, or that the other device is not finished
    with it, and shows **no** success message. The account has one reversal.

### Who is signed in [7] [3]

22. **[7]** Sign in on B as Sami. Close the app and open it. *Expect:* no
    question; Sami is still signed in.
23. **[7]** Press "Switch user". Close and open. *Expect:* "Who is selling?".
24. **[7]** Sign in as Sami, open a shift, sell something, close the shift.
    Close and open the app. *Expect:* "Who is selling?".
25. **[7]** Sign in on B as the Owner. Close and open, then open Settings.
    *Expect:* the Owner's PIN is asked. In Security switch on "Ask who is
    selling every time". Close and open. *Expect:* "Who is selling?". Switch
    it off again.
26. **[3]** Sign in on B as Sami. On A switch Sami off (Users). *Expect on B
    within seconds:* Sami is signed out and is not in the list. Switch Sami
    on again, sign in on B, then change Sami's PIN on A. *Expect:* B signs
    Sami out; the old PIN fails and the new one works.
27. **[3]** Make B offline, with Sami signed in. On A switch Sami off. Turn
    B's Wi-Fi on. *Expect:* B signs Sami out. Then switch Sami on again on A.

### Credit, shifts, products [4] [8] [9] [10]

28. **[4]** On A: Settings → "The shop's other devices" → "Credit sales over
    the limit" → "Require a manager's approval". On B as Sami, sell Ahmad
    **25,000** on credit. *Expect:* a manager's approval is asked. Cancel.
    Try the same with B offline, and as Sami on A. *Expect:* asked every
    time.
29. **[4]** On B as Sami sell Ahmad 1,000 on credit. *Expect:* nothing extra
    is asked.
30. **[8]** On A, as the Owner: tap the shift card on Home, then the history
    button at the top. *Expect:* a "Z report" button on each closed shift,
    and "Z report per device" and "Z report for the whole shop" at the top.
    Each one opens a report that can be printed or shared.
31. **[9]** On A delete a product that has been sold (it is switched off
    instead). In Products, menu → "Show inactive". *Expect:* "Re-enable" next
    to it, in the list and in its form. Press it. The product can be sold
    again on both phones.
32. **[10]** Switch off the product that has a barcode. Add a new product with
    the same barcode. *Expect:* it says the barcode belongs to the deleted or
    switched-off product, and names it. "Restore «…»" brings it back.

### Other users' sales and the payments list [11] [12]

33. **[11]** As Mona on A, sell something and write down the invoice number.
    As Owner on A: Roles and permissions → Cashier: switch "Returns" on, and
    under "What they see in the lists" set invoices to "Their own only". As
    Sami on B, search for Mona's invoice number. *Expect:* not found.
34. **[11]** Switch on "Return or void other users' sales" for Cashier.
    *Expect:* Sami finds it by its number, it is still not in Sami's list,
    and a return of one item works.
35. **[12]** On A: Debts → the payments button. *Expect:* every customer's
    payments and their sum. The period, device and user filters change both.
36. **[12]** Set payments to "Their own only" for Cashier. As Sami on B open
    the same list. *Expect:* only Sami's payments.

### Overnight [5]

The night itself is step 40, in Part 4: it uses the same backup.

---

## Part 4: the new fixes

### A4 Z report

37. On A: Settings → Wholesale → switch on "A4 documents". Open "Z report for
    the whole shop" (as in step 30). *Expect:* below the receipt buttons,
    "On A4 paper", "Print (A4)" and "Share as PDF".
38. Press "Share as PDF" and open the file. Then press "Print (A4)".
    *Expect:* an A4 page titled "Z report" with the period, the drawer figures
    per currency and a "By device" table. The numbers are the same as on the
    screen. Arabic text, if any, reads correctly. Print (A4) opens Android's
    print window. Do the same for "Z report per device" and for one closed
    shift.

### A sale during the automatic backup

39. On A: Settings → Backup & restore → switch on "Daily automatic backup",
    set a password (write it down), and set "Time of day" 2 minutes from now.
    Then sell one item after another, without stopping, for 5 minutes.
    *Expect:* no Save ever waits or shows an error. Afterwards the screen
    says "Last daily backup: …" with today's time. If Android did not run it
    yet, close the app, open it and start selling at once: it runs then.
40. **[5]** Leave both phones on the charger for a night, with the daily
    backup still on. *Expect in the morning:* a backup from the night, and no
    "database not checked" or "looks damaged" line in the error log (Settings
    → About → "Share error log").

A small shop is backed up in under a second, so a wait would be hard to see.
The more invoices A has, the more this test proves.

---

## Part 5: the recovery screen (last: it wipes phone B)

**Why a special build:** Android does not let anyone touch the database of the
normal app. Only a **debug build** allows it. So the commands below cannot
damage a real shop by accident: on the normal app they answer
"package not debuggable" and change nothing.

**What is lost on B:** everything Souqi holds on it.

### Prepare

41. On B: Devices & sync → "Leave the shop". On A: Devices & sync, check that
    B is gone (remove it if not).
42. On B switch on USB debugging: Android Settings → About phone → tap "Build
    number" 7 times → Developer options → "USB debugging". Unplug phone A and
    connect only B to the PC. In PowerShell, in `D:\Souqi`:

    ```powershell
    $adb = "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe"
    & $adb devices
    ```

    *Expect:* one phone, marked `device`. (Accept the question on B first.)
43. Uninstall Souqi from B (hold the icon → Uninstall). Then:

    ```powershell
    & $adb install "releases\1.4.7+15-DEBUG\souqi-1.4.7+15-debug.apk"
    ```

    *Expect:* `Success`. The debug build is slower than the normal one; that
    is normal.
44. On B open Souqi and set up a new shop. Add one product and sell it twice.
45. On B: Settings → Backup & restore → switch on "Daily automatic backup",
    set a password, set "Time of day" 2 minutes from now, and wait until
    "Last daily backup: …" shows. (If it does not, close and open the app.)
46. Sell one more item. This sale is **not** in the backup. Note its number.

### Damaged at start

47. In PowerShell:

    ```powershell
    & $adb shell am force-stop com.souqi.souqi
    & $adb shell "run-as com.souqi.souqi cp databases/souqi.db databases/before-damage.db"
    & $adb shell "run-as com.souqi.souqi dd if=/dev/zero of=databases/souqi.db bs=100 count=1 conv=notrunc"
    ```

    The second line keeps a copy. The third wipes the first 100 bytes.
48. Open Souqi on B. *Expect:* "The shop's data file is damaged". It says
    under what name the damaged file was kept. Under "Restore a backup" it
    shows "Last daily backup: …" and "That backup is in: …" with the folder.
49. Press "Try again". *Expect:* "The file is still damaged."
50. Press "Restore a backup", choose the file from that folder and type the
    password. *Expect:* the app restarts with the shop. The two sales are
    there; the sale of step 46 is not.

### Damaged while the app is running

51. Close Souqi, open it again, and **stay on the Home screen**. Then:

    ```powershell
    & $adb shell "run-as com.souqi.souqi dd if=/dev/zero of=databases/souqi.db bs=4096 seek=1 count=400 conv=notrunc"
    & $adb shell "run-as com.souqi.souqi dd if=/dev/urandom of=databases/souqi.db bs=1 seek=24 count=4 conv=notrunc"
    ```

    The first wipes everything after the first page. The second makes the app
    read the file again, not its memory of it. Run both.
52. On B open the invoices list, then Statistics, then Products. *Expect:* at
    one of them, or even before, the app goes to "The shop's data file is
    damaged" by itself. No crash, no white screen.
53. Press "Restore a backup" and restore as in step 50. *Expect:* the shop is
    back.

### Start empty

54. Repeat step 47. On the recovery screen press "Start with an empty shop".
    *Expect:* a second question, and "Start empty" works only after ticking
    "I understand: the shop starts empty". Press it. *Expect:* a new, empty
    shop.

### Put B back

55. Uninstall Souqi from B, install the normal APK (step 1), and join the shop
    again (step 6). If B had its own activation code, enter the same code
    again. Switch USB debugging off.

---

## If something fails

Write down the step number, which phone, and what the screen said (a photo).
Then Settings → About → "Share error log" on the phones involved, and on a
counter also Devices & sync → "Check the connection" → "Copy the report".
