# Souqi Cloud — sync over the internet, off-site backup, owner's view (design)

Status: **DRAFT for the owner's decisions (2026-12-19). Nothing here is
built.** The questions are in §17, each with a recommendation; the text
assumes the recommendations.
Base: app 1.4.7+15, schema 14, sync protocol 7. Read with
`docs/sync-design.md`, whose "What building … settled" sections are the truth
about what exists; "sync §n" below means a section of that file.

Goal: an OPTIONAL paid add-on, so that distributors in the field sync with
the shop, the owner sees the shop from home, one owner can run several
branches, and there is a backup outside the building.

Words used below:

| Word | Meaning |
|---|---|
| **Hub** | The shop's main device, as in 1.4: the one device that orders every change. |
| **Counter** | Any other device of the shop (sync-design says "client"). |
| **Field device** | A counter that works away from the shop: a distributor's phone. |
| **Server** | The new program. It runs on a rented machine, the customer's own, or a PC. |
| **Live link** | A counter and the Hub talking at the same moment, through the server. |
| **Mailbox** | Sealed parcels the server keeps until the other side fetches them. |
| **Published log** | The Hub's change log, sealed and stored on the server in order. |
| **Board** | A small sealed summary of the shop for the owner's phone and browser. |
| **Recovery sheet** | A printed page with the secret that opens the shop's data when every phone is gone. |
| **Cloud pass** | The signed monthly code that says "this shop has cloud until …". |

---

## 0. The design on one page

```
 DISTRIBUTOR (mobile data)                                   OWNER AT HOME
 ┌────────────────┐                                        ┌───────────────┐
 │ full copy,     │                                        │ phone (board  │
 │ sells offline  │                                        │ or full copy) │
 └───────┬────────┘                                        │ browser(board)│
         │ dials out                                       └───────┬───────┘
         ▼                                                         ▼ dials out
 ┌──────────────────────────────── SERVER ─────────────────────────────────┐
 │  passes bytes between devices · keeps sealed parcels, sealed backups    │
 │  HAS NO KEY: cannot read, change or invent anything                     │
 └───────────────────────────────────▲─────────────────────────────────────┘
                                     │ dials out
 SHOP (Wi-Fi, as today)     ┌────────┴────────┐
   counter ◄──── LAN ──────►│       HUB       │◄──── LAN ────► counter
                            │ orders, merges, │
                            │ leases cards    │
                            └─────────────────┘
```

| # | Decision | Why |
|---|---|---|
| C1 | **The Hub stays in the shop. The server is a blind relay plus mailbox**, not a Hub. | A Hub must read the data to merge it. "The server cannot read a shop's data" (requirement 4) therefore rules out a server that is the Hub. §2 |
| C2 | **Two paths, one engine.** Both ends online: the 1.4 session, unchanged, through the server. Otherwise: sealed parcels. | The first path is nearly free to build. The second makes it useful when the shop's internet or phone is off. |
| C3 | **The server never holds the only copy of anything.** A device keeps its unsent work until the HUB has confirmed it, never because the server has it. | The server can burn down, be replaced or be moved, and nothing is lost. |
| C4 | **Every device dials out.** Nothing in the shop listens to the internet. | Works behind any router and any mobile operator. No port forwarding. |
| C5 | **LAN first.** In the shop, devices talk directly as today. | Speed, data cost, and the shop works without internet. |
| C6 | **TLS outside, Noise to the server, sealed end to end inside.** | TLS gets through networks; only the last layer is trusted with the shop's data. |
| C7 | **Four separate shop keys** (shop, backup, view, recovery). | A counter must not open the card-code keys; a browser must not open the database. §5 |
| C8 | **The browser sees the board, not the database.** Read-only. | A web page is the weakest place for a key, so it gets the smallest key. |
| C9 | **A branch is its own shop with its own Hub.** The owner's view joins them. | A branch must keep working when its internet is down. |
| C10 | **A separate cloud pass per SHOP**, not a new bit in the activation code. | The lifetime activation is never touched by a monthly payment. |
| C11 | **Off by default, per shop and per device.** Off = not one connection outside the shop, proven by the test that proves it today. | Requirement 1. |
| C12 | **The server is written in Dart**, stored as one folder per shop. | The real server runs inside the existing simulator and chaos tests. §3 |

**What this design does not give**, so nobody promises it:

- The Hub must be online sometimes. Until it is, a distributor's sales are
  safe on the server but not yet in the shop's figures.
- If every phone AND the recovery sheet are lost, the data is gone. We
  cannot open it. That is what "the server cannot read it" means.
- A field device holds a full copy of the shop (all customers, debts, cost
  prices), as every counter does today. Roles hide screens, not data. §13

---

## 1. The requirements and where they are met

| Requirement | Where |
|---|---|
| 1. Offline as today; the sale never waits; a switch, OFF by default | §4.1, §4.5 |
| 2. Any country, any provider, one program, address can change | §3, §4.6 |
| 3. Reuse the 1.4 design; Hub or relay? | §2 |
| 4. Each shop's own key; browser; revoke; rotate; all devices lost | §5, §8, §13 |
| 5. `cloud` with an expiry date, the rest lifetime | §9 |
| 6. Van stock later, not now | §7.3 |

---

## 2. Architecture: is the server the Hub, or a relay?

### 2.1 The four options

| | A. Server is the Hub | B. Live relay only | **C. Relay + mailbox (recommended)** | D. Always-on Hub on a PC the customer owns |
|---|---|---|---|---|
| Server can read the shop | **Yes, all of it** | No | No | The PC can; it is the customer's own device |
| Works while the Hub phone is off | Yes | **No** | Uploads and downloads yes; merging waits | Yes |
| Card-code key | Must be on the server | Stays on the Hub | Stays on the Hub | On the PC |
| App update that changes the protocol or the database | Server and every phone **together** | Server not affected | Server not affected | PC is one more device to update |
| Off-site backup | Built in | No | Yes, sealed | Only if the PC is elsewhere |
| A hacked server exposes | Every shop on it, in plain text | Connection times | Connection times, sizes | One shop |
| Work to build | Largest: the engine as a service, plus accounts, rights, migrations | Smallest | Medium | Medium; a Windows Hub was already planned (sync §1.6) |

### 2.2 Why not A

It is the obvious answer, and it fails on three points:

1. **Privacy.** To merge a price, refuse a duplicate barcode or check a
   credit limit, the Hub reads the rows. Encrypting the disk does not help:
   the key has to be in the server's memory.
2. **Cards.** The Hub hands out card codes, so it needs the key that opens
   them. Today that key never leaves the Hub's Keystore. A server holding
   the card stock of many shops is worth attacking.
3. **Updates.** "Equal schema is the rule" (sync §13). With one server for
   many shops, every shop would have to update on the day the server does.
   Phones that update by APK and WhatsApp will not.

### 2.3 Why not B alone

It needs the distributor and the Hub online at the same moment. With power
cuts and weak mobile data that is often false. It is a good first step, and
§15 builds it as one.

### 2.4 C in detail: what goes through a live link and what through the mailbox

| Action of a field device | Hub online | Hub offline |
|---|---|---|
| Sell, return or void own unsent paper, take a payment, print | Local, as today | Local, as today |
| Send own work | Live push (as on the LAN) | Sealed parcel; the Hub takes it later |
| Receive the shop's changes | Live pull | Published log, up to the Hub's last time online |
| Card-code refill | As on the LAN | Arrives with the Hub's next answer in the mailbox |
| Void, return or reverse a paper the Hub already has | Live question (`claim`) | Refused: "needs the main device", as today |
| "What does the customer owe right now?" (`pay`) | Live; after 5 s its own books, as today | Its own books, "Balance as of …", as today |
| First join, reconcile, hand-in of a removed device, moving the Hub | Live | Waits |

Everything in the last column already has a screen and a rule in 1.4,
because a counter without its Hub is already a normal case. This design adds
no new way to be offline.

### 2.5 Why the engine can stay as it is

- The engine speaks to a `SyncLink` and knows nothing of the network
  (`lib/core/sync/link.dart`). `NoiseLink` runs over any `BytePipe`. The
  live link is **a new `BytePipe`** that goes through the server; handshake,
  hello, push, pull and questions are the same code.
- A parcel going up is **the same batch** (`from`, `upTo`, rows) the Hub
  takes today. The Hub accepts a batch only if it starts exactly where the
  last one ended, so a parcel that comes twice, late, or after the same rows
  arrived live changes nothing.
- A parcel in the mailbox looks to the engine like **an upload whose answer
  was lost**: the device still holds its lines. 1.4 already handles that
  everywhere it matters, including "the maker may not know the Hub has it"
  (`sure:<N>`), which keeps a second device from correcting that paper.

### 2.6 D is not a competitor

A Hub on a PC is still a device of the shop and would use server C like any
phone. It suits a shop with a computer that is always on, and it fixes C's
one weakness (the Hub phone is off). It is offered as a later phase, not as
a condition. It is never installed on a machine *we* rent unless the
customer accepts in writing that such a machine can read the shop's data.

---

## 3. The server program

### 3.1 What it does

1. Knows which device keys belong to which shop, and nothing else about them.
2. Connects two devices of one shop (live link).
3. Stores and hands out sealed parcels, the published log, shop copies,
   backups and the board.
4. Checks the cloud pass: the developer's signature and the expiry date.
5. Serves the browser page (§8) and a health page.

It does not merge, count, search, send e-mail or push messages.

### 3.2 Stack

| | **Dart (recommended)** | Go | Node.js |
|---|---|---|---|
| Runs inside our simulator and chaos tests | **Yes, the real server code** | No, a separate process | No |
| Shares code with the app (Noise, frames, licence check, parcel format) | **Yes** | Rewritten, kept equal by test vectors | Rewritten |
| Single file | Nearly: program + SQLite library in one folder | Yes | No |
| HTTPS certificates | By a small proxy beside it (Caddy) | Built in | Proxy |
| Second language to maintain | No | Yes | Yes |

The first row decides. The 1.4 faults that mattered were found by seeded
chaos runs, not by reading. A server that cannot take part in them would be
the least tested piece of the whole product.

To confirm in the first spike: building the Linux version on the
developer's Windows PC together with the SQLite library. The Docker image
avoids the question, because it is built inside Linux.

### 3.3 What is delivered

- **Docker image** + a compose file of two containers: the server, and Caddy
  for the HTTPS certificate. This is the normal way on any rented machine.
- **A zip for Windows and Linux** (program, SQLite library, one settings
  file) for a PC or a machine without Docker.
- The same program in both. Settings: folder for data, address, port,
  certificate mode, who may register shops, limits per shop.

### 3.4 Storage

```
 data/
   server.db                 server key, invitations, shop list (ids only)
   shops/<shop id>/
     shop.db                 SQLite: device keys, positions, small parcels
     files/                  shop copies, backups (sealed, 1 MB pieces)
```

- **One folder per shop.** Moving, exporting or deleting a shop is moving or
  deleting a folder. A fault in one shop's file cannot touch another shop.
- The shop id on the server is a hash of the app's random `shop_id`. No name
  and no phone number is asked for or stored.
- A parcel is answered "stored" only after it is written to the disk.
- Limits per shop (space, devices, parcels per minute), so one shop cannot
  fill the machine.

### 3.5 Where it can run, honestly

| | Rented machine | Customer's own server | PC in the shop |
|---|---|---|---|
| Distributors reach it | Yes | Yes, if it has a public address | **Only** with a public address and port forwarding, or a tunnel. Many connections have no public address of their own. |
| Counts as off-site backup | Yes | If it stands elsewhere | **No.** Same fire, same thief. |
| Owner's browser | Yes | Yes, with a domain or a certificate for its address | At the shop only, unless reachable |
| Who looks after it | We do | The customer's IT person | The customer |

A PC in the shop is supported, but alone it solves neither the field nor the
backup. The app must say so when the address entered is a private one:
"This server is only reachable in the shop."

### 3.6 Choosing a region

- The QR carries a **name** (`shop1.example.com`), not a number, so the
  machine behind it can change without scanning anything.
- Test from the customer's own networks (both mobile operators, shop Wi-Fi)
  **before** renting: is it reachable, and how fast? Some providers and
  payment services still do not serve every country; that is their own rule
  and it changes.
- The shop's customers' names and phone numbers are personal data even when
  sealed. In Turkey and the EU the region can matter legally. One question
  for a lawyer before the first Turkish customer (§17, Q16).

---

## 4. Transport over the internet

### 4.1 The switch, and the promise "never connects to the internet"

Two switches, both off:

1. **The shop's** — on the Hub: Settings → Devices & sync → Souqi Cloud.
   Owner, PIN, audit line.
2. **This device's** — "Use the cloud when away from the shop". Offered on
   when a device is paired as a field device or as the owner's phone, and
   off for an ordinary counter, which then never goes online at all.

How the promise stays checkable:

- `lib/core/sync/lan.dart` does not change: private addresses only.
- **One** new file may connect outside, for example
  `lib/core/sync/wan.dart`. It connects only to the server address stored at
  enrolment, only while both switches are on, and it listens to nothing.
- `test/sync/no_internet_test.dart` gets two halves. Cloud off: exactly
  today's test, still no connection and no name lookup. Cloud on: the one
  stored address and nothing else.
- No new package: `dart:io` has TLS and WebSocket. No new Android
  permission: `INTERNET` is there since 1.4.0.

The text in About, per device:

| Switches | Text |
|---|---|
| Off | "Souqi only talks to devices in your shop; it never connects to the internet." (unchanged) |
| On | "Souqi Cloud is on: this phone also talks to your shop's server, «address». What it sends is locked with your shop's key; the server cannot read it." |

The project brief says "100 % offline. No server, no internet". When 3.0a
starts, that line of `.cursor/rules/souqi.mdc` changes to "offline by
default; the cloud is an opt-in add-on (docs/cloud-design.md)".

### 4.2 Getting through networks

- All connections go **out** to port 443 as HTTPS/WebSocket. Home routers,
  mobile operators and most filters let that through.
- The connection uses whichever network the phone has. (The LAN part stays
  tied to the Wi-Fi, as today.)
- Direct phone-to-phone connections over the internet (hole punching) are
  not used: they fail on many mobile networks, need a relay anyway, and save
  only a little traffic.

### 4.3 The three layers

```
 ┌ TLS 1.3 (WebSocket, port 443) ───────────────── gets through networks
 │ ┌ Noise KK, device ↔ server ──────────────────── who is calling, which shop
 │ │ ┌ sealed for the shop ──────────────────────── the server cannot open this
 │ │ │   live:    Noise KK, device ↔ Hub (the 1.4 handshake)
 │ │ │   stored:  parcels, §5.3
```

- **Middle layer:** the existing `NoiseLink`. The server's public key is in
  the enrolment QR; the device's key is the one it already has. A false
  certificate therefore gives an attacker nothing to read or imitate.
- **Certificate:** a normal public one by default. For a machine without a
  domain: a certificate for the bare IP address (Let's Encrypt issues these
  since January 2026, valid about six days, renewed automatically), or a
  self-made one whose fingerprint is in the QR. The browser view needs a
  public certificate; the app does not.

### 4.4 Bad mobile data

| Problem | Answer |
|---|---|
| The connection drops all the time | Nothing depends on one connection. Parcels are numbered; the next attempt asks "what do you have from me?" and goes on from there. |
| Half a parcel arrived | It does not exist. A parcel counts only when whole and on the disk. |
| Slow upload | Smaller batches on mobile data (about 64 KB). Own work first, then the shop's changes, backups last and by default on Wi-Fi only. |
| Reconnecting | 1 s, doubling to 60 s, with a random part so that all phones do not return at the same second. At once when the network changes or the app opens. |
| A dead connection that looks alive | A ping about every 45 s in the foreground (20 s on the LAN stays). To be tuned on real operators. |
| The first copy of a big shop | A stored file in 1 MB pieces, continued where it stopped. (On the LAN a broken copy starts over.) |
| App closed right after a sale | A background job (WorkManager, already used) sends the waiting parcels. It does **not write** the database, because the background engine never may; the app books the answers when it next opens. |

Data use, **estimated** with a throw-away script over the app's own column
lists (Appendix A): a sale of three lines is about 0.5 KB in a large batch
and 1.2 KB alone. A shop with 300 sales a day costs each online device very
roughly **10–20 MB a month**, plus one first copy (about 14 MB for a shop
with 50,000 invoices, sync §4.4).

### 4.5 The sale

Unchanged: the sale writes its rows and log lines in one local transaction
and is finished. The cloud sender is another reader of the same log. The
existing rule "nothing runs long on the database while the shop sells" holds
for it too: sealing and sending happen outside the database's thread, and
shop copies and backups are made from the still copy of the file (1.4.7).

### 4.6 Moving to another server

The owner enters or scans the new address on the **Hub**:

1. The Hub registers the shop on the new server with the same keys and the
   same cloud pass, and uploads a fresh shop copy and backup.
2. It leaves a notice on the old server, **signed by the Hub**, with the new
   address and key. Devices that come by check the signature and follow.
3. A device that missed it (the old server is dead) learns the address on
   the shop's Wi-Fi, or by scanning the Hub's QR once.
4. Every device starts again from the last position the **Hub** confirmed.
   What was lying on the old server is simply sent again.

Older backups can be copied too: the operator moves the shop's folder. It is
sealed, so nobody has to be trusted with it.

---

## 5. Keys and privacy

### 5.1 The keys

| Key | Opens | Who has it |
|---|---|---|
| **Device key** (exists) | Proves which device is calling | Each device, in its Keystore |
| **Hub signing key** | Nothing. Proves "the Hub said this" | Hub; everybody has the public half |
| **Shop key** | Published log, shop copies | Every active device of the shop |
| **Backup key** | Backups, with the card-code keys inside | **Hub only**, and the recovery sheet |
| **View key** | The board | Hub, owner's phone, linked browsers |
| **Recovery secret** | The backup key and the shop key, stored locked on the server | **Paper.** On no device, not with us |

Why the backup key is separate: the 1.4 rule is that a counter never holds
the shop's card-code key. A backup contains that key, so a counter must not
be able to open a backup.

All are random 256-bit keys made on the Hub, except the recovery secret
(128 bits, written as 26 characters like today's pairing code).

### 5.2 How a device gets the shop key

- **In the shop:** over the encrypted LAN session, with the greeting.
- **By remote pairing:** inside the pairing handshake, which runs end to end
  through the server.
- **After a rotation:** in a parcel locked for that one device.

Never through the server in a readable form, and never in a backup of a
counter.

### 5.3 What a parcel looks like

```
 readable by the server          locked
 ┌─────────────────────────────┬──────────────────────────────────────────┐
 │ shop id · kind · device no. │ rows / answers / copy / backup           │
 │ epoch · key version ·       │ (deflated, then ChaCha20-Poly1305 with a │
 │ positions from…to · size    │  fresh key per parcel)                   │
 └─────────────────────────────┴──────────────────────────────────────────┘
   the readable part is covered by the lock: changing it breaks the parcel
```

| Kind | From → to | Locked with | Notes |
|---|---|---|---|
| `up` | device → Hub | A key only these two can make (from their device keys) | Other counters cannot read it or fake it. |
| `box` | Hub → one device | The same | Confirmations, card secrets, new keys, "you were removed". |
| `log` | Hub → all | Shop key, **signed by the Hub**, each linked to the one before | The server cannot drop, swap or reorder one unnoticed. |
| `copy` | Hub → all | Shop key, signed | For joining, and for devices far behind. |
| `backup` | Hub → recovery | Backup key | §10 |
| `board` | Hub → viewers | View key (AES-256-GCM, which browsers have built in) | §8 |

The published log is written **once for the whole shop**, not once per
device, because the Hub's upload is the narrowest pipe. Today the Hub leaves
out a device's own rows when it reads for that device; with one log for all,
the device leaves them out itself, by the same rule. This is the one change
to the engine's reading side, and it gets its own chaos runs.

### 5.4 What the server can and cannot see

| Sees | Does not see |
|---|---|
| How many devices, their numbers, which one is the Hub | Names of the shop, devices, users, customers |
| When each is online, its IP address (so roughly where) | Products, prices, sales, debts, cards |
| How much data, how often — roughly how busy the shop is | What a parcel contains |

This must be in the customer text too. "The server cannot read your data" is
true; "the server knows nothing" is not.

What a **hacked** server can do: be switched off, delete parcels, hold them
back. It cannot read or invent. Deleting costs only time (C3), except for
old backups; that is why the rented machine is itself copied elsewhere
(§11.2). Holding back shows up as "main device last seen at …".

### 5.5 Removing a device, and the lost phone

On the Hub, as today: Devices → Remove. Then:

1. The server closes that device's door, except for **one** hand-in of its
   unsent work (the 1.4.3 rule: money never vanishes). Its cards freeze.
2. **A new shop key** is made and sent to each remaining device in its own
   `box`. Everything from now on uses it.
3. A new shop copy is published and the log before it is dropped from the
   server.
4. If the owner's phone or a browser was removed, the view key changes too.

What removal cannot do: erase what the phone already holds. It keeps a
readable copy of the shop as of its last sync, as in 1.4, protected by the
phone's own lock. Two things shorten the risk: it stops selling after
`sync_hub_absence_days`, and an optional "erase the shop's data on this
phone after its hand-in" for a phone reported stolen (Q10). That works only
if the thief lets it go online.

### 5.6 Changing keys

| When | What changes |
|---|---|
| A device is removed | Shop key |
| A browser or owner's phone is removed | View key |
| The recovery sheet is lost or seen by somebody | New sheet, new backup key, new shop key. Backups from before are deleted from the server as soon as the first new one is checked. |
| The owner asks ("New keys") | All but the device keys |

Changing the shop key costs one fresh shop copy of upload (up to about
14 MB), so it is done with the removal but waits for a good connection.
Until then the removed device is already locked out by the server; the new
key protects against a removed device **together with** a hacked server.

### 5.7 The owner loses devices

| What is lost | What to do | What is gone |
|---|---|---|
| A counter or distributor's phone | Remove it | Its sales made since it was last online |
| The Hub; other devices are left | "Make this device the main device", as today. **New:** scanning the recovery sheet there also brings the card-code key back (from the last backup) and tells all field devices to follow, without visiting them | Seconds to minutes, if the Hub was online |
| **All devices; the sheet exists** | New phone → "Get my shop back from the cloud" → scan the sheet. It fetches the last shop copy and the log after it, becomes the Hub with a higher epoch, and needs a new activation code (a licence belongs to a phone) | What no phone had sent |
| The sheet; devices exist | Hub → "New recovery sheet" (PIN) | Nothing |
| **All devices and the sheet** | **Nothing can be done, by anybody** | Everything |

The last line decides how the switch is built: turning the cloud on **does
not finish** until the sheet is printed, shared or saved and the owner has
typed its last four characters back. The Hub reminds once after a month
("Do you still have the sheet?") and once a year. Recommended to customers:
two sheets, two buildings.

How a new phone gets in: the sheet's QR holds the server's address, the
shop's id and the recovery secret. A key pair is made from the secret, and
the server has known its public half since the switch-on. So the new phone
can prove that it holds the sheet without showing the secret to the server.

Whoever finds the sheet and can reach the server can read the shop. The
sheet says so, and every device shows a notice when it is used.

After "all devices lost", cards that lost phones had in hand stay frozen
until the Owner decides, exactly as for one lost phone in 1.4.2.

---

## 6. Enrolment and pairing

### 6.1 Connecting a shop to a server (once)

1. Whoever runs the server makes an **invitation**: a QR with the address,
   the server's key and a one-time code.
2. On the Hub: Souqi Cloud → scan it (or type address and code).
3. The Hub registers the shop: id, keys, cloud pass.
4. Recovery sheet (§5.7).
5. First shop copy and first backup go up; the screen shows the progress.

Without an invitation a server takes no new shop, so a stranger who finds it
cannot use it.

### 6.2 Adding a field device

**In the shop (recommended, and the normal case):** exactly today's "Add a
device" over the Wi-Fi. The Hub's answer now also carries the server's
address and the shop key. The owner picks what it is: counter, field device
or owner's phone.

**From far away** (the owner is in the shop, the distributor is not):

1. The Hub shows a code that also contains the server's address (a version 2
   of the pairing QR; version 1 allows only private addresses).
2. The owner sends it as a picture. It works once, for 30 minutes.
3. The distributor scans it. **Both phones show the same six digits**; the
   owner compares them in a phone call and then presses "Add".

The comparison is needed because a picture sent by chat can be seen by
others. In the shop the code is read from the Hub's own screen and no
comparison is needed. A field device takes a place in "max devices" like any
other, from the Hub's own licence.

### 6.3 "Stop selling without the main device" for field devices

Today a counter that has not met the Hub for 7–60 days stops selling. A
distributor may not see the shop's Wi-Fi for weeks. So **a signed word of
the Hub from the mailbox counts as a meeting**: the published log and an
hourly "I am here" carry the Hub's time and the list of active devices. The
time is inside the signature, so an old message cannot be replayed to keep a
removed phone selling.

---

## 7. Several branches, field distributors

### 7.1 Branches: two models

| | One shop, branches are devices | **Each branch its own shop (recommended)** |
|---|---|---|
| Branch without internet | Each phone sells alone; its two phones do not see each other | The branch works completely, on its own Wi-Fi |
| Corrections, cards, pairing | Need the Hub in the other building | Local |
| Figures per branch | By device filter | Natural: its own ledger, shifts, reports |
| One catalogue | Automatic | Needs a new feature (below) |
| One customer, one debt across branches | Yes | No: one account per branch |
| New engine work | None | None for the basics |

A Hub above several Hubs, or merging two ledgers, is rejected: it would
reopen every conflict rule of 1.4 for a rare need.

**Rule of thumb for customers:** a place with one phone (a kiosk, a van) is
a field device of the main shop. A place with two or more devices, its own
cash drawer or its own manager is a branch.

### 7.2 What "one owner, several branches" gives

1. **Together on one screen** (3.0d): the owner's phone and browser hold the
   view key of each branch and show them side by side, with a total. Totals
   are added per base currency; nothing is converted silently.
2. **One catalogue** (3.0e): one branch is "the head shop" and publishes
   products, packages, barcodes and price levels. A branch's Hub takes them
   in as ordinary changes of its own, so its counters need nothing new. A
   branch may keep its own price if the owner allows it. A new branch starts
   as a copy of the head shop's catalogue without its sales; an existing one
   is matched by barcode, and the rest goes on the review list.

Not planned: moving goods between branches (that is stock, 2.0), customers
and debts shared by branches, users shared by branches.

### 7.3 Van stock later (not designed here)

Three things kept open so that 2.0 fits without touching the cloud:

- **The server does not know what a row is.** New tables and documents pass
  through as they are; only the app's own sync spec learns them.
- **A device is not a place.** The kind of a device (counter, field, owner)
  is kept apart from any later "location", so a van can change its phone,
  and a phone its van.
- **A rule that already works offline exists.** Card codes belong to exactly
  one device, are handed over explicitly and never taken back by a clock.
  Goods loaded on a van can follow the same idea.

Until then a distributor sells, collects and prints in the field, and the
app does not know what is in the van.

---

## 8. The owner's view

### 8.1 On the owner's phone

- **First (3.0b): the full app as a field device.** Best protected, works
  offline, and nearly free: a counter already holds the whole shop. One
  change is needed: today a counter shows only its own figures and says the
  shop's are on the main device (`report_device.dart`). A device paired as
  "owner's phone" may show the whole shop's, always with "as of 14:02".
- **Later (3.0d): the board**, for several branches at once, or for an owner
  who does not want the whole database on the phone.

### 8.2 The board

The Hub writes it whenever figures change, at most every few seconds:

- today, yesterday, this month: net sales, returns, discounts, payments
  received; profit only if the owner switches it on for the board;
- by device and by user; open shifts and expected cash;
- what customers owe in total, the largest debtors, due renewals;
- the latest 100 invoices with their lines; low card stock (numbers, never
  codes); how many items wait for review;
- per device: last seen, version, unsent work; date of the last backup.

The figures come from the app's own report code on the Hub, so the board
cannot disagree with the app, and the browser computes nothing.

### 8.3 In the browser: how it gets the key

```
 BROWSER                                        OWNER'S PHONE (or the Hub)
 opens https://«server»/
 makes a key pair for this browser
 shows it as a QR  ───────── camera ─────────►  scans, owner's PIN,
                                                "Let this browser see the shop?"
                   ◄── view key, locked for ──  12 hours / 30 days
                       this browser's key (through the server)
 opens the board
```

- No password, no account. Nothing to guess, phish or reset. The server
  passes a locked envelope.
- The key is kept in the browser's own key store, marked not exportable.
  "Linked browsers" on the phone lists and ends them; ending one changes the
  view key.
- Needs a browser from early 2025 or later (the built-in key exchange
  arrived last in Chrome, with version 133).

**The honest limit.** The page itself comes from the server. Somebody who
takes over the server could change the page and catch the view key of the
next person who opens it. No web page can prevent this. The design limits
the damage: the view key opens the board, never the database, the backups,
the customers' full list or the cards. An owner who does not accept this
uses the phone.

### 8.4 Read-only first

Yes, and by design: a browser holds no key that could write. If one thing is
ever added, it should be answering the review list, from the **phone**.
Changing prices from home is already possible on the owner's phone, which is
a full device with a PIN and an audit log.

---

## 9. Licence and subscription

### 9.1 Why not simply a new feature bit

The activation code has **one** expiry date for everything, belongs to **one
phone**, and "all" in the key generator switches on every bit. A monthly
code would put the customer's lifetime licence at risk on every renewal and
would have to be typed on every phone.

### 9.2 The cloud pass

A second kind of signed code, beside activation (starts with "A") and PIN
reset ("P"). It starts with **"C"**:

| Field | Note |
|---|---|
| kind, version | kind byte `0x60`, a new one; no old code changes meaning |
| cloud request code | 80 bits made from the shop's id, shown on the Hub, like today's request code |
| pass id, issued, expires | |
| limits | field devices, storage, browsers |

- Signed offline with the **same developer key** by `souqi_keygen cloud …`.
  The private key stays on the developer's laptop, never on a server.
- **Per shop, not per phone:** entered once on the Hub, or put on the server
  by us and fetched by the Hub by itself. A renewal then needs nothing from
  the customer.
- It survives a new Hub, a new phone and a new server, because the shop's id
  does.
- The app shows it as `Feature.cloud`, which asks the pass and not the
  licence mask. `license_codec.dart` stays shared and byte-identical in both
  projects; the 1.4 vectors are pinned as with every release.
- The Hub and the server both check it. On the customer's own server the
  pass is still needed: what is sold is the feature, not our machine. A
  determined person could patch a server they own; the app's check remains.

### 9.3 What happens when it expires

| Time | Cloud | The app |
|---|---|---|
| 14 days before | Works | Notice for the Owner on the Hub. Never on a cashier's screen |
| Expiry day + 7 days | Still works | Notice: "ends on …" |
| After that | Stops: no live link, no parcels, no new backups, no board | **Everything local works**: selling, printing, sync in the shop's Wi-Fi, local backups. The chip says "Cloud paused" |
| Any time | The owner can still **fetch** the last backup and shop copy | Data is never held back for a licence reason, as today |
| 90 days after | A server **we** run deletes the sealed data, after three notices on the Hub. The customer's own server never deletes by itself | Phones lose nothing, ever |
| Renewed | Everything waiting goes up by itself | |

**One thing the customer must be told.** A distributor who never comes to
the shop loses the Hub when the cloud stops. Their phone then stops selling
after the limit in §6.3 (30 days by default), like any counter that has not
met the Hub. The notice on the Hub must say it: "3 field phones will stop
selling on … unless they come to the shop's Wi-Fi."

Trial: the same pass, issued for 30 days. No automatic trial; somebody has
to set up the server anyway.

---

## 10. Backups and restore

### 10.1 Why today's file cannot simply be uploaded

A `.souqi` backup protects the card keys with the password, but **the
database inside it is not encrypted** (*until app 2.0.0 — since then the
whole database is sealed with the backup password, backup format 2*). That is fine in the owner's own
folder and not on a server. So the whole file is locked with the backup key
before it leaves the phone.

### 10.2 What is stored

| | Made | Used for |
|---|---|---|
| Shop copy + published log | Continuously | Getting back to a few seconds ago |
| Backup | Every night by the daily job, and by hand | Getting back to an **earlier day** (a mistake, a damaged database) |

- Kept: 7 daily, 4 weekly, 12 monthly. For a very large shop (14 MB each)
  that is about 330 MB; a normal shop is far below 100 MB.
- **No device can delete a backup**, also not the Hub. A thief with the
  unlocked Hub cannot destroy them. Only "Delete my shop from the server"
  does: with the recovery sheet, after a delay of 7 days.
- The local backup in `Download/Souqi/Backups` stays. Cloud is the second
  copy, not the only one.
- Made from the still copy of the file, so no sale waits. Uploaded in 1 MB
  pieces, on Wi-Fi only unless the owner allows mobile data.

### 10.3 Restoring

- **On the Hub:** a list "From the cloud" beside "From a file". Then the
  existing paired restore: a higher epoch, and every device brings back what
  is newer.
- **On a new phone after losing everything:** §5.7.
- **A counter never restores**, as today.

### 10.4 A backup nobody has tried is not a backup

"Check the cloud backup" on the Hub fetches the newest one, opens it, runs
the database check, compares the counts and throws it away. It runs by
itself once a month. The result is on the Hub and on the board: "Backup from
last night, checked on 3 March."

---

## 11. Running it

### 11.1 Updating the server

- The server has its **own** version number. A new app protocol or database
  version does not concern it, because it cannot read either. This is the
  largest practical gain of the blind server.
- Rule: **the server is updated first and accepts every app of the last 12
  months.** Phones in the field cannot be updated on a date.
- An update is one command (`docker compose pull` and `up`): a short break,
  in which nobody notices anything but the chip. Its own database migrates
  forward only, after copying itself aside.

**Phones are the harder part.** Two devices with different sync protocols do
not talk (sync §13). In the shop that is solved in minutes; a distributor
300 km away sells on but does not sync until updated. So:

- cloud releases change the protocol as rarely as possible;
- the Hub shows "2 field phones have the old version" **before** it is
  updated itself, with the advice to update those first;
- parcels made by an older version wait and are made again after the update.
  Nothing is lost;
- for APK customers the server could offer the signed APK to its phones
  (the open Q17 of sync-design; here Q12).

### 11.2 What we must run for a rented server

| Task | How |
|---|---|
| Machine, domain, certificate | One small Linux machine; the certificate renews itself |
| Security updates | Automatic, with a restart at night |
| Copy of the machine's data | Nightly to a **second provider**. It is sealed, so any cheap storage will do |
| Is it up? | An outside check every minute, with a message to us |
| Is it healthy? | A status page for us: disk, certificate days left, errors, shops whose Hub has not been seen for 3 days, passes ending soon. Numbers only |
| Try a restore | Once a quarter: the whole server, on a fresh machine |
| Cloud passes | Issue, put on the server, note payments |
| Support | "Check the connection" in the app gets a cloud part: server reachable, certificate, pass, last word of the Hub |
| When we are ill or away | The shops go on selling. They do not sync from outside. Say this in the contract instead of promising 24/7 |

One machine for many small shops is the normal case. A shop that wants its
own machine gets the same program and pays for the machine.

### 11.3 When a server is gone

Set up a new one, point the name to it, copy the data back. Even **without**
the copy: each Hub and each device fills the empty server again (C3). Only
the history of old backups would be missing.

---

## 12. What it costs

Prices as found on 2026-12-19, mostly on comparison sites; check before
ordering, they rose twice in 2026. Example: a small European machine with 2
cores, 4 GB and 40 GB disk, about **€7 a month** with address and automatic
backups. With a copy at a second provider and the domain I calculate with
**€12 a month fixed**; the last two are my estimates.

Space per shop: a very large one (50,000 invoices) about 400 MB with all
backups; a normal one well under 100 MB. Roughly 30 GB of the disk can be
used.

| Shops on one machine | Fixed cost per shop and month | Remark |
|---|---|---|
| 1 | €12.00 | Or about €7–8 for its own machine, copied only by the provider |
| 5 | €2.40 | |
| 20 | €0.60 | |
| 75 | €0.16 | Only very large shops: the disk is full about here |

Traffic does not matter (300 sales a day is under half a megabyte per
device and day).

So the machine is not the cost. **Your time is**: setting up, renewals,
phone calls, updates. Note it for the pilot customers before fixing a price.
A price per shop with a few field devices included, and a surcharge per
further device or branch, follows that effort better than a price per
gigabyte.

---

## 13. Security risks

| Risk | What the design does | What remains |
|---|---|---|
| Server hacked or seized | Holds only locked data; cannot invent rows | Connection times, sizes, IP addresses; a break in service |
| Provider reads the disk | The same | The same |
| Hacked server changes the browser page | View key opens only the board | The board of owners who open the page meanwhile (§8.3) |
| A distributor leaves with the customer list | Removal, new key, stops selling | **The copy already on the phone.** Cost prices and all debts are in it. Roles hide screens, not data |
| A stolen phone | The same; optional erase on next contact | Its data, if the phone's own lock is broken |
| A removed device works together with the server | New shop key after each removal | What it had before |
| A dishonest counter fakes a message of the Hub | The log is signed by the Hub | — |
| The server shows an old state | Positions only go up; the Hub's time is signed | A **newly** linked browser could see an old board, with its old time on it |
| Recovery sheet found or photographed | Useless without reaching the server; use is announced on all devices; new sheet in one step | A quick finder reads the shop |
| Recovery sheet lost, then all phones | Reminders, two sheets | Total loss, by design |
| Strangers flood the server | Invitations only, limits per shop and address; three failed handshakes close the door for 30 s, as on the LAN | A large attack takes the server down; shops go on selling |
| Our own signing key stolen | Already today's risk (laptop only) | Forged passes cost money, not data |
| A fault in our own encryption code | Existing Noise with published test vectors; parcel format with fixed vectors; standard algorithms from the library already used | **An outside review of §5 before paying customers** (Q15) |

The distributor row deserves a decision. A real "field copy" without costs,
other people's debts or expenses is possible, but not small: the engine
assumes that two copies with equal stamps are equal rows, and checks it.
Recommended: ship without it, say it openly, and build it only if a
wholesaler asks (Q9).

---

## 14. What can go wrong, and tests

| Failure | Result |
|---|---|
| Server down for a week | Field devices sell; the shop syncs on its Wi-Fi; afterwards everything goes up once |
| Hub off for a week | Uploads wait, sealed; downloads stop at the Hub's last word; corrections of shared papers wait |
| Parcel twice, late, or also sent live | No change: a batch counts only at its exact position |
| Server loses its disk | Everything is sent again from what the Hub confirmed |
| Server restored from yesterday | The same. Its positions are never believed over the Hub's |
| Hub moved or replaced while parcels wait | The sender still has the work and locks it again for the new Hub |
| Two Hubs after "make this the main device" | As in 1.4: the higher epoch wins. Devices follow a Hub whose key they know or which the recovery sheet has signed; **the server never decides who the Hub is** |
| Wrong clock on the server | Affects only the pass, with 7 days of grace |

Tests, in the existing style:

- **The real server in the simulator**: the same devices, with the server as
  a third party that can be slow, cut off, emptied, rolled back to
  yesterday, or dishonest (swaps, repeats, holds back, changes bytes).
- The chaos runs get cloud steps: field devices that are never on the LAN,
  LAN and cloud changing in mid-batch, a Hub that sleeps for days, a server
  move, a key change, a lost-everything recovery. The **money law**, the two
  card laws and "all devices equal after healing" stay the judges.
- New law: **the server's folder contains no readable shop data.** A test
  fills a shop with known names, phones and codes and searches the whole
  folder for them.
- Cloud off: `no_internet_test` as it is today.
- On real phones: two mobile operators, changing between Wi-Fi and mobile
  data in mid-upload, a long day with the Hub's screen off, an Android 7
  phone (very old phones may not know today's certificate issuers; the
  fingerprint in the QR is the way out).

---

## 15. Phases

Each phase is a release a customer can use, and with the cloud off nobody
sees anything of it. Sizes are relative to the releases already made.

| Phase | What the customer gets | What is built | Not yet | Size, risk |
|---|---|---|---|---|
| **Spike** (no release) | — | Server skeleton in the simulator; live link over two real mobile operators; Linux build from Windows; a Hub with the screen off for a night | | Small. Decides whether C2 holds in practice |
| **3.0a — Off-site backup** | "My shop is safe if the shop burns down." Nightly sealed backup, restore on a new phone, recovery sheet, monthly check | Server, switch, `wan.dart`, invitation, cloud pass, keys (§5.1) and parcel format, About text | Any sync | About half of a 1.4 phase. **Low**: the engine is not touched |
| **3.0b — Connected from outside** | Distributors sync from anywhere **while the main device is online**. The owner's phone shows the whole shop from home | Live link, remote pairing, kinds of device, removal with key change, owner's figures on a counter, connection check | Sync while the Hub is off | Like 1.4.3 or smaller. **Medium**: real networks |
| **3.0c — The mailbox** | Field phones send and receive **also while the main device is off**. Joining over a poor connection | Parcels, published log, confirmations, background sending, §6.3 | | Like 1.4b. **High**: new paths into the engine; the long chaos runs belong here |
| **3.0d — The owner's board** | The shop in a browser; several branches on one screen | Board, linked browsers, web page | Changes from the browser | Medium. Low risk for the data |
| **3.0e — One catalogue for all branches** | Products and prices kept once | Head shop's catalogue, own prices per branch | Stock between branches | Medium |
| **Later, each on its own** | Main device on a Windows PC; "field copy" without costs; APK updates from the server | | | By demand |

Why backup first although the wholesaler asks for distributors: it puts the
server, the pass, the keys and our own operation to the test with the part
that cannot harm a sale. The keys are the part that can never be changed
easily later.

Sell the field feature only from **3.0c** on. In 3.0b it depends on the shop
phone being online, and a distributor who fails to sync on the first evening
will not try again. 3.0b goes to the pilot customer.

**Relation to 2.0 (stock):** independent. 3.0a–3.0c can come before or after
it. With both, the chaos runs must include both.

---

## 16. Selling the subscription: Google Play or APK

Policies as read on 2026-12-19; they changed several times in 2025 and 2026.
Read the current text before publishing.

| | **APK + codes (today's way)** | App on Google Play |
|---|---|---|
| Subscription sold **inside** the app | Our pass, no commission | Must use Google Play's billing, apart from special programmes in some regions |
| Google's share | None | For subscriptions 10 %, plus 5 % when Google's billing is used (US, UK, EEA since 30 June 2026); other regions follow their own dates |
| Subscription sold **outside**, only used in the app | Normal | Allowed ("consumption-only"): the app may say that plans are available elsewhere, but may not link or lead to our payment |
| Customers in Syria | Works | By the reports found, Syria is not among the places where Play sells paid content. Confirm in Google's own list |
| Cash, bank transfer, yearly deal | Works | Not through Play's billing |

**Recommendation:** sell the cloud pass outside, for every edition. Do not
build Google's billing. If a Play edition comes, it is "consumption-only":
it shows the state of the cloud ("active until …") and a field for a code,
with no price, no "buy" button and no link to a payment.

Two warnings that concern the whole app, not only the cloud:

1. **The signing key.** Play signs apps itself and makes a **new key** by
   default. Souqi's request codes and its seal check depend on the key. With
   a new one, every phone shows another request code and the app calls itself
   "not sealed" and does not sell. When creating the Play app, choose to
   provide the existing key, **before** the first release; later it cannot
   be changed simply.
2. **The activation screen.** It asks for a code and offers "Send on
   WhatsApp" to us. In a Play edition Google may read this as leading to a
   purchase outside. Have this checked before planning on Play at all.

**Also for APKs:** Google is introducing identity checks for developers whose
apps are installed outside Play. They began in four countries in September
2026 and are announced worldwide for 2027; installing directly is said not
to be covered yet. Register as a developer and register the package name and
key early (Q14). It costs little and protects every existing customer.

---

## 17. Decisions for the owner

"As recommended" to all is a valid answer.

1. **The server as a blind relay and mailbox, with the Hub staying in the
   shop?** (§2) — *Recommended: yes.* A server that is itself the Hub could
   read every shop's data, and every app update would become an event for
   all shops at once.

2. **The recovery sheet: if all phones and the sheet are lost, nobody can
   recover the data, also not us?** (§5.7) — *Recommended: yes, with the
   strict switch-on step and two sheets.* The alternative is that we keep a
   spare key. Then "we cannot read your data" is no longer true.

3. **Are the card-code keys part of the cloud backup?** (§5.1, §10) —
   *Recommended: yes*, locked with the backup key that only the Hub and the
   sheet have. Without them, a lost Hub means loading all unsold cards
   again.

4. **The order: backup (a), live link (b), mailbox (c), board and browser
   (d), common catalogue (e)?** (§15) — *Recommended: yes*, with 3.0b only
   for a pilot customer and the sale of the field feature from 3.0c.

5. **Before or after stock (2.0)?** — *Recommended: 3.0a–3.0c first if a
   wholesaler is waiting for field sync*, otherwise 2.0 first. Technically
   both work. Please say what your wholesaler needs first: sync, or van
   stock.

6. **A branch is its own shop, joined only in the owner's view?** (§7) —
   *Recommended: yes.* The price: a customer who buys in two branches has
   two accounts.

7. **The browser shows the board only, read-only?** (§8) — *Recommended:
   yes.* Changes from home are made on the owner's phone.

8. **The owner's phone shows the whole shop's figures although it is not the
   main device?** (§8.1) — *Recommended: yes*, only for a device paired as
   "owner's phone", always with the time of the figures.

9. **Distributors carry a full copy of the shop, including cost prices and
   all debts?** (§13) — *Recommended: accept it at first and tell the
   customer.* Build the reduced "field copy" when a paying customer needs
   it. **Built in app 2.0.7, on the shop's Wi-Fi** (docs/inventory-design.md,
   "What building 2.0e settled"): no costs, suppliers, purchases or stock of
   other places. Customers and what they owe are still on it.

10. **Erase the shop's data on a phone reported stolen, after its hand-in?**
    (§5.5) — *Recommended: yes, as the Owner's choice at removal, off by
    default*, behind the PIN and only for field devices.

11. **The cloud pass: monthly, 7 days of grace, sealed data deleted from our
    server 90 days after the end?** (§9.3) — *Recommended: yes*, and offer 3
    and 12 months too: fewer renewals, less work. You wrote "data stays". On
    the phones it stays for ever; please confirm the 90 days for our server.

12. **May the server hand the new APK to field phones?** (§11.1) —
    *Recommended: yes, but after 3.0c*, only in the APK edition, only for
    the Owner to start. It needs the permission to install apps, and a Play
    edition must not have it.

13. **Who may run a server?** — *Recommended: both, we or the customer, with
    the same pass price.* Offer a PC in the shop only together with the
    explanation in §3.5.

14. **Sell outside Play, and register for Google's developer verification
    now?** (§16) — *Recommended: yes to both.*

15. **Have the encryption (§5) reviewed by an outside expert?** —
    *Recommended: yes, after 3.0a is written and before it is sold.* It is
    the one part where a mistake is invisible in tests.

16. **Region and contract.** — *Recommended:* start with one region that
    your first customers reach well, measured on their own networks. Prepare
    one page for customers (what the server sees, what we do not promise,
    what happens at the end), and ask a lawyer about the Turkish
    data-protection law before the first Turkish customer.

17. **One shared machine for small shops, or one per customer?** (§12) —
    *Recommended: shared*; an own machine at the customer's cost.

18. **The server in Dart?** (§3.2) — *Recommended: yes*, because the real
    server can then run in our chaos tests. The spike confirms it or not.

19. **The name.** — *Recommended: "Souqi Cloud", and in Arabic and Turkish a
    plain description beside it* ("sync and backup over the internet"),
    because shop owners may read "cloud" as "my data is with somebody else".

---

## Appendix A — how the numbers were made

- **Bytes per sale:** a throw-away script, not kept. It read the column
  names of `invoices`, `invoice_items` and `debt_transactions` from the
  migrations, filled them with plausible values (every third sale on
  credit), wrote them in the shape of the sync's JSON rows and deflated
  them: 1,246 B for one sale alone, 555 B in a batch of 10, 487 B in a batch
  of 30. An estimate, not a measurement of the app. Measure in the spike.
- **Per month:** 300 sales × 30 days × 0.5–1.2 KB = 5–11 MB, plus pings and
  overhead.
- **Size of a shop copy or backup:** sync §4.4 and §14 (50,000 invoices,
  about 14 MB deflated).
- **Backups:** 23 kept × 14 MB = about 330 MB; with the log and one shop
  copy about 400 MB.

## Appendix B — checked in the code for this design

| Statement | Where |
|---|---|
| The engine depends only on `SyncLink`; Noise runs over any `BytePipe` | `lib/core/sync/link.dart`, `noise_link.dart`, `byte_pipe.dart` |
| Only private addresses, in one file, with a test | `lib/core/sync/lan.dart`, `test/sync/no_internet_test.dart` |
| The pairing QR refuses public addresses (so a version 2 is needed) | `lib/core/sync/pairing_code.dart` |
| A first copy starts over after a cut | `client_session.dart`, `hub_session.dart`: `snapshotRequest` has no position |
| The database in a `.souqi` file is not encrypted | `lib/core/backup/backup_file.dart`, `archive_file.dart` |
| A counter's reports show only its own work | `lib/features/reports/report_device.dart` |
| "Last met the main device" comes from three times in `sync_state` | `lib/data/repositories/hub_absence_repository.dart` |
| One expiry date for the whole activation code; 16 feature bits used | `lib/core/licensing/license_codec.dart` |
| For a later Hub without Flutter: the engine, the repositories and the database code import no Flutter. Many import `package:sqflite`, which re-exports the pure-Dart `sqflite_common`; key storage, platform calls and the licence service need a replacement | `lib/data/sync`, `lib/data/repositories`, `lib/data/db`, `lib/core/sync` |

## Appendix C — outside sources (read 2026-12-19, through search results)

Google and Android:
[Payments policy explained](https://support.google.com/googleplay/android-developer/answer/10281818) ·
[Payments policy](https://support.google.com/googleplay/android-developer/answer/9858738) ·
[Google Play, Q2 2026 (fees)](https://google.play/the-latest/2026-q2/) ·
[Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756) ·
[Places for distribution](https://support.google.com/googleplay/android-developer/answer/10532353) ·
[Developer verification](https://android-developers.googleblog.com/2026/03/android-developer-verification-rolling-out-to-all-developers.html) ·
[Doze and battery exemption](https://developer.android.com/training/monitoring-device-state/doze-standby) ·
[Time limits of foreground services](https://developer.android.com/develop/background-work/services/fgs/timeout)

Server and browser:
[Let's Encrypt: certificates for IP addresses](https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability) ·
[X25519 in browsers](https://caniuse.com/mdn-api_subtlecrypto_derivebits_x25519) ·
[`dart compile`](https://dart.dev/tools/dart-compile) ·
[SQLite for Dart](https://pub.dev/documentation/sqlite3/latest/)

Weaker sources, not from the companies themselves:
server prices ([bitdoze](https://www.bitdoze.com/hetzner-cloud-cost-optimized-plans/),
[ployz](https://ployz.dev/blog/hetzner-pricing)) and
[Syria on Google Play](https://support.google.com/googleplay/thread/478812390/request-review-of-google-play-access-and-syria-country-support)
(a forum post). One price source also said the cheapest machine could not be
ordered at the time.
