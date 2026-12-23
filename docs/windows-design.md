# Souqi for Windows — the PC as main device and till (design)

Status: **DRAFT for the owner's decisions (2026-12-23). Nothing here is
built.** The questions are in §15, each with a recommendation; the text
assumes the recommendations. §16 is what the feasibility spike found.
Base: app 2.0.4+20, schema 16, sync protocol 11. Read with
`docs/sync-design.md` ("sync §n" below) and `docs/cloud-design.md`
("cloud §n").

Goal: a shop puts Souqi on the PC that is always on. The PC is the **main
device**, with a big screen, and also a **till**. Phones and tablets pair to
it exactly as they pair to a phone today. Later the PC is the natural place
for the link to Souqi Cloud.

Words used below:

| Word | Meaning |
|---|---|
| **Hub** | The shop's main device: the one device that orders every change (sync §1). |
| **Counter** | Any other device of the shop. |
| **Tray** | The small icons beside the Windows clock. |
| **MSIX** | The package format of the Microsoft Store. |
| **Installer** | A normal setup file that we hand out ourselves. |
| **SmartScreen** | The Windows check that shows "Windows protected your PC" for unknown programs. |
| **Raw printing** | Sending the printer's own commands (ESC/POS, TSPL) through Windows unchanged. |
| **Keyboard scanner** | A USB barcode scanner that types the code and presses Enter, like a keyboard. |

---

## 1. The design on one page

**It is worth building, and most of the app is already done.** The spike ran
the real app on Windows with one small change (another database library): it
opened, was set up in Arabic, and saved a sale (§16). What is missing is
everything we wrote ourselves for Android: printing, the licence's device
number, file folders, finding other devices, and staying awake. On Android
that is 3,657 lines of Kotlin.

**Not proven yet:** no Windows program was built. This PC lacks Microsoft's
C++ tools. Real windows, real printers, the firewall and pairing with a phone
were therefore not tried. That is phase W0, before anything is promised.

| | Decision | Why |
|---|---|---|
| D1 | **The same app, built for Windows.** Not a separate "Souqi Hub" program | One set of rules, texts and tests. The PC is a till too, so it needs every screen |
| D2 | **No change to the schema or the sync protocol** | Phones on the same version pair with the PC as they do with a phone |
| D3 | **Windows calls from Dart; C++ only in the window program** (tray, closing, one copy running) | Less to compile. Key storage already works this way |
| D4 | **All receipt and label printing goes through the printer installed in Windows** | One path covers USB and network printers |
| D5 | **The Hub keeps working with the window closed**, with a tray icon, and starts with Windows | A main device that stops when someone clicks X is not a main device |
| D6 | **The shop's data lives in one fixed folder that uninstalling does not empty** | A Store app's normal folder is deleted when the app is uninstalled (§3.8) |
| D7 | **Same licence features, no `windows` feature.** A PC takes one device seat | Nothing new for the customer to understand, no new codes for old customers |
| D8 | **Microsoft Store first choice, own installer beside it** | The Store solves signing, warnings and updates. It cannot be relied on in Syria yet |
| D9 | **The big-screen layout is built once, for tablets and PCs** | Same screen width, same work |

---

## 2. What works, what is missing, what is not offered

| Area | Works as it is | Needs a Windows part | Not offered on Windows |
|---|---|---|---|
| Selling, debts, stock, purchases, reports, users | All screens and rules, in three languages | | |
| Database | Schema, migrations, encryption of backups | Another SQLite library (tried) | |
| Sync | The engine, encryption, sockets | Finding devices, addresses, firewall | |
| Background | | Tray, start with Windows, keeping awake | |
| Receipts and labels | Making the bytes (ESC/POS, TSPL) | Sending them | Direct Bluetooth, at first |
| A4 | Making the PDF | Print window | |
| Barcode | Keyboard scanner code exists in four screens | Test on a real window; number pad (§3.5) | Scanning with the camera |
| Cash drawer | | New on **every** platform (§3.6) | |
| Files | Backup format, archive format | Folder and file pickers | |
| Notifications | | Tray messages | |
| Licence | The codes, the checks, the trial | Device number, check of the build | |
| WhatsApp | Text, through WhatsApp for Windows or the browser | Handing over a picture or PDF (§3.9) | Attaching a file to a named chat |
| Phone calls | | | The dial button is hidden |

About 206 English texts contain "phone" and 5 contain "Android". Those that
speak about *this device* need a wording that fits a PC. In Arabic and
Turkish too.

---

## 3. Area by area

### 3.1 Database

- `sqflite` has no Windows version. `sqflite_common_ffi`, which our tests
  already use, replaces it. The spike needed about 25 lines. The 127 files
  that import `sqflite` stay as they are.
- Our changed copy of `sqflite_android` only stops Android from deleting a
  damaged file. SQLite on Windows never does that.
- The quick check of the file and the direct SQL calls in Kotlin
  (`souqi/report`) need a Dart version. The damaged-database screens then
  work the same.
- **Only one Souqi may run.** A second click on the icon brings the first
  window to the front. Two copies on one file would mean two Hubs.
- **Windows shutting down** must be handled as a normal end. Otherwise the
  next start takes the last run for a crash and checks the whole file.
- **Never in OneDrive**, "Documents" or a network folder: a file that is
  copied while in use gets damaged. The app chooses the folder, not the user.

### 3.2 Sync: finding each other, and the firewall

The transport is ordinary TCP in Dart (port 48621, private addresses only,
only `lib/core/sync/lan.dart` opens sockets). It should run unchanged, but
no socket has been opened on Windows from the app itself yet.

**The firewall is the biggest practical risk of the whole project.** When a
program first listens on the network, Windows asks whether to allow it.
Microsoft's documentation says:
- If the user presses No or closes the question, *block* rules are made, and
  the question never comes back.
- If the user is not an administrator, block rules are made whatever they
  press.

The shop then sees "the phones cannot find the main device" with no cause. So:

1. **The installer makes the rule** (it runs as administrator): Souqi, TCP
   48621, only from the local network, for all network types. "All types"
   matters because Windows often treats a new Wi-Fi as "public".
2. **The Store package declares its rule** in its manifest. Microsoft offers
   this for such apps. The manifest cannot limit the rule to the local
   network; our own private-address check and the encryption do that.
3. **The connection check** (already in the app) gets a Windows line: "The
   Windows firewall is blocking Souqi", with a button that repairs it.
   Windows then asks for an administrator.

**Finding the main device.** Phones look for the same service name as today.
Windows 10 and later can announce and search for such services without extra
software (`DnsServiceRegister`, `DnsServiceBrowse`). If that fails in a shop,
the known ways remain: last known address, QR code, typed address.

**Which address to show.** A PC often has several: cable, Wi-Fi, VPN, virtual
machines. Today the fallback lists all private ones. On Windows the app must
prefer adapters that have a router and leave out virtual ones.

**A cable is better than Wi-Fi** for the main device. The setup page says so,
and advises a fixed address in the router.

**Pairing.**
- PC is the Hub: the phone scans the QR code on the PC's screen, as today.
- PC is a counter: it has no camera, so the user types the address and the
  26-character code. The app already offers this.
- **A shop that already has a phone as Hub:** pair the PC as a counter, then
  use "move the main device" (built in 1.4.3). No export, no re-entry.

### 3.3 Running in the background

| Situation | What happens |
|---|---|
| Window closed, PC is the Hub | The window hides, Souqi stays in the tray. The first time it says so |
| Window closed, PC is a counter or alone | Souqi ends |
| "Exit" in the tray menu, PC is the Hub | Asks: "The other devices will not sync until Souqi runs again" |
| Tray menu | Open · connected devices · last sync · Exit |
| PC starts | Souqi starts in the tray after the user signs in (on by default for a Hub, can be turned off) |
| PC not used for a while | Souqi asks Windows not to fall asleep while it is the Hub. The screen may go off |
| Someone presses the power button or closes a laptop | Windows sleeps anyway. No program can prevent that. The phones keep selling and sync later, as today |
| Windows restarts for an update at night | Souqi runs again only after someone signs in. Phones keep selling |

A Windows *service*, which runs before anyone signs in, is **not**
recommended. It would be a second program working on the same database, and
the Store makes it harder. The phones already work without the Hub for hours.

**PIN.** Hiding the window locks the PIN at once, as leaving the app does
today. Switching to another window does not lock it, because the window can
still be seen. The existing lock after 1, 5 or 15 minutes covers a PC that
was left alone.

**Daily report.** On Android the system wakes the app for it. On a PC a timer
inside the running app is enough. A report that was missed is made at the
next start.

### 3.4 Printing

**Receipts and labels.** The app already makes finished ESC/POS and TSPL
bytes. On Windows it hands them to the installed printer *raw*. This is an
old and stable Windows function. The user picks from the list of installed
printers.

| Connection | How | When |
|---|---|---|
| USB | Printer installed in Windows, raw printing | W1 |
| Network (cable or Wi-Fi) | The same, once it is added in Windows | W1 |
| Bluetooth | Through a printer or serial port set up in Windows. Not promised | By demand |

- **Finding the printer's language** (ESC/POS or TSPL) works today by asking
  the printer. Through Windows it usually cannot answer. The app goes by the
  known model name and otherwise prints a small test in both languages:
  "Which one is readable?"
- **"Printed" means less.** Windows accepts the job even if the printer has
  no paper. The app says "sent to the printer" and shows an error only if
  Windows reports one.
- The shop's **XP-365B** (TSPL, 608 dots, needs its own left offset) is the
  first test printer. Its Windows driver must let raw bytes through.
- One printer shared by several phones *through the PC* is a good later idea.
  It is not part of this plan.

**A4.** The app already makes the PDF. Windows has no ready function "print
this PDF". Recommended: our own small part that opens the Windows print
window and draws the PDF pages with the PDF reader built into Windows. If W0
shows problems, W1 opens the PDF in the default viewer and the user prints
there. "Save as PDF" is always offered.

### 3.5 Barcode scanners and number keys

- Four screens (sale, price check, purchase, stock count) already accept a
  keyboard scanner. The spike could not test it: its engine has no text
  input.
- **The quantity sheet does not accept digits from the keyboard.** Only the
  number pad on the screen works. On a PC that is the first thing a cashier
  will notice. It must be fixed in W1.
- The fix brings a danger: a scan while the sheet is open would type a
  13-digit quantity. Scanners type far faster than people, so the app must
  tell them apart by speed. A quick burst that ends with Enter is a scan,
  never a number. This needs its own tests.
- With the Arabic keyboard layout active, a scanner can type wrong
  characters. The app should read the physical key for digits. Test with a
  real scanner.

### 3.6 Cash drawer

**Souqi does not open a cash drawer today, on any platform.** The drawer is
normally plugged into the receipt printer, which opens it on a short ESC/POS
command. New, and for Android too:
- a switch per printer: "Open the drawer after a cash sale";
- a button "Open drawer" with its own permission and a line in the activity
  log;
- a test button, because printers differ in which of two pins they use.

Label printers in TSPL mode usually have no drawer socket. The setting is
offered for receipt printers only.

### 3.7 Camera

Not offered. The barcode package has no Windows version, a webcam reads
barcodes badly, and a USB scanner is cheap. Camera buttons are hidden, not
greyed out. Product pictures and the logo are chosen from a file. A QR code in
a picture file (payment QR, activation code) can be pasted as text instead.

### 3.8 Files, backups, and what uninstalling deletes

**A trap in the Store version.** Windows gives a Store app a private copy of
its usual folder (`AppData`) and **deletes it when the app is uninstalled**.
A shop that uninstalls "to fix a problem" would lose everything.

| What | Where | Why there |
|---|---|---|
| Database, app settings, key file | `C:\ProgramData\Souqi` | Not on Microsoft's list of redirected folders, so it should survive uninstalling and be the same for Store and installer. **To be tested in W0** |
| Automatic backups | `Documents\Souqi\Backups`, or a folder the shop chooses | Visible. May be copied by OneDrive, which is good here: backups are encrypted and complete files |
| Reports, PDFs | `Documents\Souqi\Reports` | Where people look |

- The setup asks for a **second backup place**: a USB stick or another disk.
  A PC fails as a whole, and a backup on the same disk goes with it. The
  message appears again as long as there is none.
- The folder is closed to other Windows users. The database itself is not
  encrypted, on a PC as on a phone, but a PC is easier to open.
- **Keys** are protected by Windows for one Windows user (this worked in the
  spike). If another user of the same PC starts Souqi, it says "This shop
  belongs to the Windows user X" and does not start an empty shop.
- If Windows is reinstalled, the keys are gone. A restore from backup then
  works as on a new phone: enter the activation code, pair again. How the
  keys for prepaid card codes come back is the same question as on a phone,
  with the same answer (backup password).

### 3.9 Notifications, WhatsApp, sharing

- Messages ("daily report is ready", "Counter 2 has not synced for a day")
  come from the tray icon. That works the same in both packages.
- WhatsApp: the text opens in WhatsApp for Windows or in the browser. A link
  cannot attach a file. For a receipt picture or a PDF the app uses the
  Windows share window, and offers "Copy picture", then Ctrl+V in the chat.

### 3.10 Licensing

**Which number identifies a PC?** On Android it is the system's device number.

| Source | Windows reinstalled | Weakness |
|---|---|---|
| Windows' own number (MachineGuid) | **Changes** | Same on PCs copied from one disk image |
| Mainboard number (SMBIOS UUID) | **Stays** | Empty or the same on some cheap boards |
| Disk number | Stays | Changes with a new disk, the most common repair |

Recommended: the **mainboard number**. If it is empty or a known dummy value,
Windows' own number. The app remembers which source it used and does not
switch later. The number goes through the same formula as today, with a
`windows` mark in front, so it never equals a phone's.

| What happens | Request code | What the shop does |
|---|---|---|
| Souqi reinstalled, new disk, new Windows | Same | Enters the old activation code again |
| New mainboard or another PC | New | Needs a new code from you, as for a replaced phone |
| Board without a usable number, new Windows | New | The same |

Request and activation codes keep their format. The key tool needs no change.

**Is this our build?** The app compares its Android signature with a known
fingerprint. On Windows there is no such answer, so **a Windows release would
call itself "modified" and refuse to sell** until this is replaced:
- Store version: check the package's identity, which Microsoft signs.
- Installer: check the program's signature **and** a list of checksums. The
  app's own code is in a separate file that the program's signature does not
  cover.

To be honest: a determined person can break this on a PC more easily than on
a phone. It stops casual copying, no more.

**The clock check** needs a "time since start" from Windows. That exists.

### 3.11 Updates

| | Store | Installer |
|---|---|---|
| How | Automatic | The shop runs the new setup file over the old one |
| Data | Kept | Kept |
| Warning | None | SmartScreen, see §5 |

**Automatic updates can stop the sync.** Devices with a different protocol or
schema refuse each other (sync §13), and phones are updated by hand. If the
Store updates the PC at night, every phone in the shop would wait the next
morning. They keep selling and nothing is lost, but it looks broken. So:

1. A release that changes schema or protocol goes to the Store only **after**
   the phone file has been handed out, at least one week later.
2. Between them the app says "A new version is coming, update the phones".
3. Best cure, later: the PC hands the phone file to the phones over the
   shop's network. Planned in sync §13, not built.

An older schema never opens a newer database (`NewerDatabaseException`), so
going back to an older version needs a backup.

---

## 4. The big screen

At 1366×768 today's screens work but look like a stretched phone: two huge
tiles on the home page, one line of text across the whole sale screen, no
product grid. Usable for W1, not something to sell as "Souqi for PC".

A tablet layout "for 1.5" was mentioned, but **nothing is written about it in
`docs/`**; the README says tablets keep the upright layout. This section can
serve as its plan.

**Width decides, not the device type:**

| Window width | Layout |
|---|---|
| Below 840 | Today's phone layout |
| 840 to 1200 | Products left, cart right. Menu as icons |
| Above 1200 | The same, with a wider grid and the menu with names |

Smallest window: 800×600. The app remembers size and position.

```text
┌──────┬──────────────────────────────────────────┬───────────────────────┐
│ Sale │ [F2 Search or scan…            ]          │ Invoice 1042   Ahmad ▾│
│ Debts│ All · Drinks · Cards · Cleaning · …      │ Cola 1.5 L    2  3.00 │
│ Stock│ ┌────────┐ ┌────────┐ ┌────────┐         │ Bread         1  0.50 │
│ …    │ │ Cola   │ │ Bread  │ │ Sugar  │         │                       │
│      │ │ 1.50   │ │ 0.50   │ │ 1.20   │         │ Discount         0.00 │
│      │ └────────┘ └────────┘ └────────┘         │ TOTAL            3.50 │
│      │                                          │ [F9 Debt] [F12 Cash]  │
└──────┴──────────────────────────────────────────┴───────────────────────┘
```

In Arabic everything is mirrored.

**Keys** (shown on the buttons, and listed with F1):

| Key | Does |
|---|---|
| Any letter or digit, or F2 | Search field |
| Enter | Takes the found product |
| Up, Down · + and − · Delete | Choose a cart line · change its quantity · remove it |
| F4 | Customer |
| F6 | Discount |
| F8 | Park this sale, open the next (not in the app today) |
| F9 | Sell on debt |
| F12, or Enter with an empty search field and a filled cart | Pay cash |
| Ctrl+P | Print the last receipt again |
| Esc | Back, or close the sheet |

- **Enter must not pay by accident.** A scanner ends every scan with Enter.
  Enter pays only if no scan came in the last moment, the search field is
  empty, and nothing else is open. F12 always pays. This keeps the one-tap
  cash sale that you asked for.
- F8 needs a "parked sale", which Souqi does not have today. It is a feature
  of its own; without it F8 stays unused.
- **Mouse:** pointer feedback, wheel, right click on a line for its menu, a
  visible scrollbar. Nothing may need swiping or long pressing.
- **Work:** the sale screen is one file of 3,260 lines. It must first be
  split into search, grid, cart and payment without changing anything, then
  put together in two ways. The first step is the risky one, and the existing
  tests guard it.
- After the sale screen: lists with details beside them (products, customers,
  invoices), then the home page. Reports and settings only get a sensible
  maximum width.

---

## 5. Handing it out

### 5.1 The two ways

| | Microsoft Store (MSIX) | Own installer |
|---|---|---|
| Registration | Free for persons and companies, if started at storedeveloper.microsoft.com | None |
| Signing | Microsoft signs, free | Ours to buy, about 150–300 USD a year |
| Warning at installation | None | Likely at first, even when signed |
| Updates | Automatic | By hand |
| Works offline, from a USB stick | No | Yes |
| Syria | **Uncertain** (§5.3) | Yes |
| Firewall rule | In the package | Set by the installer |

Both contain the same program and use the same data folder. A shop can change
from one to the other without a restore, but should not have both installed.
The app checks for that.

**Which Windows:** 10 (last version, 22H2) and 11, 64-bit. Flutter does not
support Windows 7 or 8, and 32-bit Windows is out. Microsoft ended normal
support for Windows 10 in October 2025, but many shops still have it.

### 5.2 SmartScreen, and what customers are told

Without a signature Windows shows a blue window: "Windows protected your PC".
The user must press "More info", then "Run anyway". With a signature the
window names us as the publisher, and it disappears after enough clean
installations. Microsoft speaks of weeks and hundreds of installs. Without a
signature **every version starts from zero again**.

Two points speak clearly for signing:
- On Windows 11 a feature called Smart App Control can block unsigned
  programs outright.
- The more expensive "EV" certificates no longer skip the warning. A normal
  "OV" certificate is enough.

Microsoft's own signing service (about 10 USD a month) is cheaper. It is open
to companies in the USA, Canada, the EU and the UK, and to private persons
only in the USA and Canada. Whether you can use it depends on where your
business is registered.

A page with pictures (Arabic, Turkish, English) goes with every setup file:
where it comes from, what the blue window looks like, what to press, and
"never install a Souqi that did not come from us". The setup file's checksum
is on it too.

### 5.3 What must be checked before we rely on the Store

| Question | What is known (2026-12-23) | How to settle it |
|---|---|---|
| **Can shops in Syria use the Store?** | News reports: it became reachable again in early September 2026, without a word from Microsoft. A volunteer tracker still listed it as blocked on 18 September. Syria is **not** on Microsoft's published list of markets, but that page dates from November 2024 | (1) Someone in Syria installs any free app from the Store. (2) After registering, see whether Syria can be chosen as a market. Both are needed |
| **Are our activation codes allowed?** | Yes, as far as the rules can be read. Rule 10.8.1: apps that are not games may use another secure payment service on a PC instead of Microsoft's. It says nothing about codes sold outside the app and typed in | Submit early (W0) with a small version, and explain the codes in the notes to the testers |
| What must the Store page say? | That a trial runs out and a licence is needed, with the price range (rules 10.1.1 and 10.8.4) | Write it with the first submission |
| **Which account?** | A **company account**: Microsoft wants it for anyone who publishes as part of their business. It asks for registration papers and an e-mail address on the business's own domain, not Gmail. A personal account cannot be changed into one later | Decide first (decision 9). Checking papers takes days |
| Does the data folder survive uninstalling? | Should, by Microsoft's description | Try it in W0 |
| What happens to an update while Souqi runs in the tray? | Not known | Try it in W4 with a test group |

---

## 6. Licence and price

- **Same features, no `windows` feature.** The three stock features taught us
  what a new feature costs: every existing customer needs a new code. Nothing
  in the PC version needs one.
- **A PC is one device.** It has its own request code and activation code, and
  it takes one of the shop's seats, exactly like a phone. The main device's
  licence says how many devices there may be. Trial: two devices, as today.
- **A PC that becomes the main device** needs an activation code with the
  shop's number of devices and features. The app says so *before* the move.
- If you want to earn more from PCs, ask a higher price for a code with a PC
  as main device. That is a price list, not a lock in the app.

---

## 7. The PC and the cloud, later

Cloud §3 needs a main device that is online often. A phone in a drawer is
not; a PC is. With W2 done, the cloud work gains:
- the link to the server stays open all day, without Android's battery limits;
- the nightly off-site backup is sent from the PC;
- the phones in the shop notice nothing.

What does not change: the server is still needed, because a PC behind a shop's
router cannot be reached from outside. A PC in the shop is **not** an off-site
backup. `wan.dart` stays the only file that talks to the internet. Souqi for
Windows itself uses no internet.

---

## 8. Phases

Each phase is something a shop can use, except W0. Sizes compare with app code
added in earlier releases: 1.4.4 about 2,200 lines, 1.4.2 about 4,100, 2.0.4
about 7,700, 1.4.3 about 17,600. They are estimates.

| Phase | What the shop gets | What is built | Not yet | Size | Risk |
|---|---|---|---|---|---|
| **W0 — Finish the spike** (no release) | — | C++ tools, a real build, a real window. Then five trials: print on the XP-365B, print an A4 page, pair a phone through the firewall, a keyboard scanner, a Store package that is uninstalled. Apply for the Store account | | Below 1.4.4, thrown away | Low. **Decides whether W1 is as big as stated** |
| **W1 — The PC sells** | Souqi on one PC: sales, receipts, labels, A4, scanner, backups. Installer for a few pilot shops | Database, folders, printing, licence, single copy, scanner and number keys, cash drawer (Android too), PC wording | Pairing. Big-screen layout | Between 1.4.2 and 2.0.4 | **Medium**: printers and drivers |
| **W2 — The PC is the main device** | Phones and tablets pair to the PC. The PC can take over from a phone, or be a counter | Finding devices, firewall, addresses, tray, start with Windows, staying awake, daily report | Big-screen layout | Like 1.4.2 | **High**: other people's networks and firewalls. The engine itself is not touched |
| **W3 — The big screen** | Products and cart side by side, F-keys, mouse. **Tablets get it too** | §4 | Several windows | Like 2.0.4, mostly rebuilding | **Medium**: the sale screen is what every customer uses |
| **W4 — The Store** | Install with one click, no warning, automatic updates | Package, firewall entry, identity check, update order | Phone file over the shop's network | Like 1.4.4 or smaller | **Medium**: depends on Microsoft |
| **Later** | Cloud link from the PC (cloud §15); phone updates from the PC; one printer for all phones | | | By demand | |

**Order.** W2 before W3, because a main device that is always on is the reason
to have a PC, and no other product decision waits for the layout. If tablets
are asked for first, W3 can go first; it needs nothing from W1 or W2.

**Tests.** The whole suite already runs on Windows, with the same SQLite that
the PC version will use. New: tests for the Windows parts behind the existing
interfaces, a check that a Windows Hub and an Android counter agree on every
message, and layout tests at three widths. Every release is also tried by
hand on Windows 10 and 11.

---

## 9. Risks

| Risk | Effect | What we do |
|---|---|---|
| Firewall blocks the phones | "Sync does not work", many support calls | Rule from the installer, repair button, connection check |
| The PC is on "public" Wi-Fi | The same | The rule covers all network types |
| PC asleep, off, or waiting for a sign-in | Phones do not sync until then | They keep selling. Clear text, tray, start with Windows |
| Printer driver changes or swallows raw bytes | Garbage or nothing on paper | W0 trial, list of tested printers, test print at setup |
| A disk dies; the PC was the only copy | The shop's data is lost | Second backup place asked for at setup; later the cloud |
| Virus or ransom software | The same, and the backup with it | A USB stick that is not always plugged in; later the cloud |
| Virus scanner takes Souqi for a threat | Program disappears | Signing; report false alarms to the maker |
| Many people use the PC | Someone reads or changes data | PIN lock, folder closed to other users, activity log |
| The Store updates the PC before the phones | Sync waits | Order of releases (§3.11) |
| The Store refuses us, or Syria is closed | No automatic updates there | The installer stays, permanently |
| Two platforms for one developer | Every release needs two builds and two trials | One code base; Windows parts behind the same interfaces |

---

## 10. Laws for whoever builds this

1. No schema change and no protocol change for the PC's sake.
2. The Android app behaves as before. Everything Windows-only sits behind an
   interface that already exists, or a new one with an Android side.
3. Only `lan.dart` opens sockets, on Windows too. Printing uses no sockets.
4. The app never starts an empty shop because it did not find the old one.
   It says what is missing.
5. Nothing in the program folder is written while the app runs.
6. The signing certificate never enters the project, like the licence's
   private key and the Android key file.
7. A button that cannot work on Windows is not shown.

---

## 11. Checked in the code

| Statement | Where |
|---|---|
| The database opens through one replaceable factory | `lib/main.dart`, `lib/data/db/app_database.dart` |
| All printing, sharing, folders and dialling behind one interface | `lib/core/platform/native_bridge.dart` |
| Without a platform side sync reports "nothing known" and goes on | `lib/core/sync/sync_platform.dart` |
| Address fallback takes every private address | `LanSockets.privateAddresses` in `lib/core/sync/lan.dart` |
| Pairing code can be typed | `lib/features/sync/join_shop_screen.dart` (`PairingOffer.fromTyped`) |
| A build with another signature counts as modified | `_checkIntegrity` in `lib/core/licensing/license_service.dart` |
| No code opens a cash drawer | no match in `lib/core/printing/` |
| The quantity sheet has no keyboard handling | `quantity_sheet.dart`; in all of `lib` only Enter is handled, in four places |
| Hiding the app locks the PIN; losing focus alone does not | `lib/features/security/pin_session.dart` |
| Keys are protected per Windows user | `flutter_secure_storage_windows` 4.2.2 |

## 12. Not checked

Raw printing, the Windows print window, tray, service discovery, the
mainboard number, `ProgramData` inside a Store package and every C++ part are
planned from Microsoft's documentation or general knowledge. None was tried.
W0 exists to close this list.

## 13. Outside sources (read 2026-12-23)

Microsoft, pages read directly:
[Store policies, in force since 2026-10-22](https://learn.microsoft.com/en-us/windows/apps/publish/store-policies) ·
[Developer account](https://learn.microsoft.com/en-us/windows/apps/publish/partner-center/open-a-developer-account) ·
[Store markets](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/market-selection) ·
[Code signing options](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/code-signing-options) ·
[SmartScreen reputation](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation) ·
[Ways to distribute](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/choose-distribution-path) ·
[How packaged apps run](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-behind-the-scenes) ·
[Package extensions: firewall, startup](https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/desktop-to-uwp-extensions) ·
[Firewall rules](https://learn.microsoft.com/en-us/windows/security/operating-system-security/network-security/windows-firewall/rules) ·
[DnsServiceRegister](https://learn.microsoft.com/en-us/windows/win32/api/windns/nf-windns-dnsserviceregister) ·
[SetThreadExecutionState](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setthreadexecutionstate) ·
[WritePrinter](https://learn.microsoft.com/en-us/windows/win32/printdocs/writeprinter) ·
[End of Windows 10](https://learn.microsoft.com/en-us/lifecycle/products/windows-10-home-and-pro)

Flutter: [Supported platforms](https://docs.flutter.dev/reference/supported-platforms)

Weaker sources, through search results only:
[The Media Line on the Store in Syria](https://themedialine.org/headlines/microsoft-store-gradually-returns-to-syria-after-years-of-restrictions/) ·
[Levant24, the same](https://levant24.com/en/article/microsoft-store-returns-to-syria-amid-digital-restrictions) ·
[unblocksyria.com](https://unblocksyria.com/en/services/microsoft-store) (volunteers; contradicts itself)

## 14. The spike's worktree

`D:\souqi-windows-spike`, branch `spike/windows`, made from 5eaa71f. Its
changes are not committed and are never merged. Logs and pictures:
`D:\souqi-14d-logs\windows-spike`. To remove it when W0 no longer needs it:
`git worktree remove --force D:/souqi-windows-spike`, then
`git branch -D spike/windows`.

---

## 15. Decisions for the owner

1. **Do we build Souqi for Windows?** — *Recommended: yes, but approve only
   W0 now.* W0 answers the questions that could still change the plan.

2. **Install Microsoft's C++ tools on this PC?** Visual Studio is there; the
   part "Desktop development with C++" with a Windows SDK and "C++ ATL" is
   missing. It takes several GB and needs an administrator. — *Recommended:
   yes.* Without it there is no Windows version.

3. **The full app, or a small "Hub only" program?** — *Recommended: the full
   app.* The PC is to be a till too.

4. **Order: main device (W2) before big screen (W3)?** — *Recommended: yes*,
   unless customers with tablets are waiting.

5. **Closing the window on the main device: keep running in the tray?** —
   *Recommended: yes, with a message the first time*, and start with Windows
   by default.

6. **Licence: a `windows` feature?** — *Recommended: no. Same features, one
   seat per PC.* A higher price for a PC as main device is possible without
   changing the app.

7. **What identifies a PC?** — *Recommended: the mainboard number, otherwise
   Windows' own number.* The code then survives a new disk and a new Windows.
   A new mainboard needs a new code. **This cannot be changed later without
   new codes for every PC.**

8. **Store, installer, or both?** — *Recommended: both, the installer first*
   (W1, for pilot shops), the Store in W4.

9. **Which Store account?** — *Recommended: a company account, applied for
   during W0.* You need business papers and an e-mail address on your own
   domain.

10. **Buy a certificate for the installer?** — *Recommended: yes, before the
    first shop outside the pilot.* About 150–300 USD a year. If your business
    is registered in the USA, Canada, the EU or the UK, use Microsoft's
    service for about 10 USD a month.

11. **Who tests the Store in Syria?** — *Recommended: ask one customer there
    to install any free app from it*, now, and tell me the result. Until
    then, plan on the installer for Syria.

12. **Which Windows versions?** — *Recommended: 10 (22H2) and 11, 64-bit.*

13. **The cash drawer: for Android as well?** — *Recommended: yes, in W1.*
    The command is the same, and the shops with phones get it too.

14. **Bluetooth printers on the PC?** — *Recommended: not promised.* USB or
    network. A PC printer stands on the counter anyway.

15. **Camera scanning on the PC?** — *Recommended: no.* A USB scanner.

16. **Does Enter pay?** — *Recommended: yes, with the guard in §4; F12 always
    pays.*

17. **Releases that change the sync: when do they reach the Store?** —
    *Recommended: at least one week after the phone file has been handed
    out.*

18. **Pilot shops for W1.** — *Recommended: two or three near you, one with
    the XP-365B, one with an ordinary receipt printer.* Keep the phone as
    main device until W2 has run a month.

---

## 16. What the spike found

Worktree `D:\souqi-windows-spike`, 2026-12-23, Flutter 3.50.0. "Run" means:
the app's real `main()` in Flutter's engine **without a window**
(`flutter-tester`), at 1366×768. It proves the app's own code, not the window,
the C++ parts or the devices.

| Area | Result | How sure |
|---|---|---|
| `flutter create --platforms=windows .` | Works. Adds `windows/`. It also raised versions in `pubspec.lock` (put back) and added a sample test (removed) | Done |
| `flutter build windows --debug` | **Fails after 3 seconds, the only build error:** "Unable to find suitable Visual Studio toolchain". C++ tools, CMake and Windows SDK are missing. **No program was built**, so later errors are still unknown | Done |
| App unchanged | Starts, then shows its own "Souqi could not open its data": `databaseFactory not initialized` | Run |
| **Smallest change to start** | `sqflite_common_ffi` as a normal dependency, one new file of about 25 lines, two lines in `main.dart` | Run |
| After that | Setup in Arabic, change to English, home, **sale screen**, new item, quantity sheet, **invoice 1 saved** with its receipt preview. A second start finds the same data | Run, database checked |
| `sqflite` | No Windows version; `sqflite_common_ffi` replaces it. Our `sqflite_android` copy is not used | Run |
| File paths (`path_provider`) | Work | Run |
| Key storage (`flutter_secure_storage`) | Works, protected by Windows per user. Its C++ part needs the extra "C++ ATL" | Run; C++ part read only |
| `share_plus`, `url_launcher`, `file_selector` | Have Windows versions in C++ | Read only |
| `jni` (comes with `path_provider`) | Is also built for Windows. Whether it then needs a Java kit is unknown | Not tried |
| `image_picker` | Has a Windows version: picks files, no camera | Read only |
| `mobile_scanner` (camera barcode) | **No Windows version** | Read |
| Printing and Bluetooth (our channel) | **Nothing on Windows** | Read |
| Licence: device number, signature (our channel) | **Nothing.** No request code. A release build would call itself "modified" and refuse to sell | Seen unanswered; code read |
| Daily report, notifications, folders, file pickers (our channel) | **Nothing.** The app starts and sells without them | Seen unanswered; code read |
| Background service | **Nothing.** The app takes it as "not needed" | Read |
| Network: finding devices, addresses | **Nothing** for finding. Addresses have a fallback that also takes VPN and virtual adapters. Sockets are plain Dart | Read, not tried |
| Permissions | None needed; the app already copes | Read |
| Keyboard scanner | **Undecided**: this engine has no text input | Tried, no result |
| Look at 1366×768 | Works, but stretched: two giant tiles, no product grid | Pictures |
| Real window, printers, firewall, pairing with a phone, Store package | **Not tested** | W0 |
