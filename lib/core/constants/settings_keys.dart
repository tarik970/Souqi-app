/// Keys for the `settings` table, with code-level defaults.
///
/// Only `base_currency_code`, `app_language` and `invoice_language` are
/// seeded into the database by migration v1; every other key falls back to
/// [defaults] until the user changes it.
library;

abstract final class SettingsKeys {
  static const baseCurrencyCode = 'base_currency_code';
  static const appLanguage = 'app_language';
  static const invoiceLanguage = 'invoice_language';
  static const shopType = 'shop_type'; // GROCERY / CARDS / BOTH / WHOLESALE
  static const setupDone = 'setup_done';
  static const shopName = 'shop_name';

  /// The logo as a base64 PNG, already downscaled. Kept in the database (not
  /// as a loose file) so it travels with backup/restore.
  static const shopLogoBase64 = 'shop_logo_base64';

  // Paper / printer geometry. Millimetre values are decimal text ("3.5").
  static const paperWidthMm = 'paper_width_mm';
  static const printerDpi = 'printer_dpi';
  static const sideMarginMm = 'side_margin_mm';
  static const printableDotsOverride = 'printable_dots_override'; // '' = computed
  static const feedLines = 'feed_lines';
  static const cutPaper = 'cut_paper';
  static const printerMac = 'printer_mac';
  static const printerName = 'printer_name';

  // Printer compatibility (the printer diagnostics screen).
  /// The command language of each printer ever chosen, as a JSON object
  /// `{"<MAC address>": "ESCPOS" | "TSPL"}` — remembered per printer, so
  /// going back to an earlier printer brings its language back with it.
  static const printerLanguages = 'printer_languages';

  /// The calibration of each printer, the same way: a JSON object
  /// `{"<MAC address>": <dots>}` — how far the print is moved to the right
  /// (negative = left), a multiple of 8 within ±64. Missing = 0.
  static const printerOffsets = 'printer_offsets';

  /// How the picture is sent in ESC/POS: GS_V0 / ESC_STAR / GS_L.
  static const escPosImageMode = 'escpos_image_mode';

  /// Bytes written to the printer at a time (1024 / 512 / 256) and the
  /// pause between two writes in milliseconds (12 / 30 / 60).
  static const printChunkSize = 'print_chunk_size';
  static const printChunkDelayMs = 'print_chunk_delay_ms';

  /// '1' for the few TSPL firmwares where a 1 bit in BITMAP data is a black
  /// dot (the label test comes out white on black without it).
  static const tsplOneIsBlack = 'tspl_one_is_black';

  /// '1': the Bluetooth connection to the printer stays open between
  /// jobs (one phone only). '0' (the default): connect, print, let go,
  /// so a second phone can print on the same printer.
  static const keepPrinterConnected = 'keep_printer_connected';

  /// THE CASH DRAWER plugged into the receipt printer (app 2.0.5): '' = there
  /// is none (the default: nothing about a drawer is shown anywhere), else
  /// when the app opens it by itself — NEVER / CASH / ALL (`DrawerOpening`).
  static const cashDrawer = 'cash_drawer';

  // Invoice content.
  static const baseFontSize = 'base_font_size';
  static const headerText = 'header_text';
  static const footerText = 'footer_text';
  static const showItemCode = 'show_item_code';
  static const showUnit = 'show_unit';
  static const showUnitPrice = 'show_unit_price';
  static const showDateTime = 'show_date_time';
  static const showInvoiceNumber = 'show_invoice_number';
  static const showCustomerName = 'show_customer_name';
  static const showCustomerPhone = 'show_customer_phone';
  static const showAccountNumber = 'show_account_number';
  static const maskAccountNumber = 'mask_account_number';
  static const showPoweredBy = 'show_powered_by'; // one text line, no image

  /// How the sold items are laid out on the invoice: `list` (each item a
  /// name line and a "qty × price … total" line — what every version before
  /// 1.0.3 printed) or `table` (Item | Qty | Price | Total). The key name and
  /// its two values are shared with the 1.0.x hotfix line (1.0.3+4 wrote
  /// them first): never rename them. The SHOP's setting (in neither
  /// [printerKeys] nor [deviceKeys]): every device prints the same layout,
  /// each at its own paper width.
  static const invoiceItemsLayout = 'invoice_items_layout';

  // Debt lines on the invoice (only for a sale that left a debt or used a
  // credit balance; the two balances only with a customer attached).
  static const showPaidAmount = 'show_paid_amount';
  static const showRemainingAmount = 'show_remaining_amount';
  static const showPreviousBalance = 'show_previous_balance';
  static const showNewBalance = 'show_new_balance';
  static const currencyDisplay = 'currency_display'; // SYMBOL / CODE
  static const extraTotalCurrencies = 'extra_total_currencies'; // JSON list, max 2

  // Output / sharing.
  static const outputMode = 'output_mode'; // PRINT / SHARE / BOTH
  static const shareWidthMm = 'share_width_mm'; // '' = same as the paper
  static const defaultCountryCode = 'default_country_code';

  // Selling ("type-to-sell").
  /// An item typed during a sale becomes a product when the invoice is saved.
  static const saveNewItemsAsProducts = 'save_new_items_as_products';

  /// A unit price changed during a sale becomes the product's saved price.
  static const updateProductPriceFromSales = 'update_product_price_from_sales';

  /// The favorites bar is topped up with the best sellers of the last 30 days.
  static const autoFavorites = 'auto_favorites';

  /// Show the small "cash received" field under the total on the sale
  /// screen (it works out the change to give back). Off by default.
  static const showCashReceived = 'show_cash_received';

  /// Unit of the last new item typed into a sale: a unit id, '0' for
  /// "no unit", '' until the first one (then the preset "piece").
  static const lastNewItemUnitId = 'last_new_item_unit_id';

  // Archive / security.
  static const autoDeleteDays = 'auto_delete_days'; // '0' = off

  /// Epoch milliseconds of the last retention sweep. The sweep runs on app
  /// start at most once a day, and this is what 'already today' is read from.
  static const autoDeleteLastRunAt = 'auto_delete_last_run_at';

  /// An invoice can be voided while it is at most this many days old
  /// (default 30); '0' = no limit. Changed by the owner, behind the PIN.
  static const voidMaxAgeDays = 'void_max_age_days';

  /// Ask for the PIN before Settings, the Archive and the Statistics open
  /// (off by default). One session for the three, with the rules of every
  /// PIN session: it locks again after the "lock again after" time and at
  /// once in the background.
  static const adminRequirePin = 'admin_require_pin';

  /// `pbkdf2-sha256$<iterations>$<base64>`; '' = no PIN. See `pin_hash.dart`.
  static const pinHash = 'pin_hash';
  static const pinSalt = 'pin_salt'; // base64

  /// Wrong PIN attempts in a row, and the epoch milliseconds a lock-out ends
  /// at. In the database, so closing the app does not reset the count.
  static const pinFailedAttempts = 'pin_failed_attempts';
  static const pinLockedUntil = 'pin_locked_until';

  /// The one-time recovery code made with every new PIN, stored like the PIN
  /// itself: a salted hash, never the code. '' = none. Wrong recovery
  /// attempts have their own counter and lock-out, with the PIN's rules.
  static const pinRecoveryHash = 'pin_recovery_hash';
  static const pinRecoverySalt = 'pin_recovery_salt'; // base64
  static const pinRecoveryFailedAttempts = 'pin_recovery_failed_attempts';
  static const pinRecoveryLockedUntil = 'pin_recovery_locked_until';

  /// WHAT IS LEFT OF A LOCK-OUT, counted in time that really passed (app
  /// 1.4.5): a `LockTimer` (lib/core/security/lock_clock.dart) as JSON —
  /// how much of the lock is left and the readings of the phone's boot
  /// clock it was noted against; '' = no lock. These decide; the two
  /// `…_locked_until` moments above are still written, as an estimate on
  /// the wall clock, and are read only for a lock made before 1.4.5.
  static const pinLockTimer = 'pin_lock_timer';
  static const pinRecoveryLockTimer = 'pin_recovery_lock_timer';

  /// The same for the PINs of the shop's users, who have no settings rows
  /// of their own: one JSON object, user id → `LockTimer`, beside the local
  /// table `user_pin_guards` (which keeps the count of wrong attempts and
  /// whose row is what makes an entry here mean anything). It names row
  /// ids of this database, so it is not carried into a shop the device
  /// joins ([notCarriedIntoAShop]).
  static const pinUserLockTimers = 'pin_user_lock_timers';

  /// '1' once a PIN prompt has offered "create a recovery code now" to a PIN
  /// that has none (one chosen before recovery codes existed). The offer on
  /// the prompt is made once; the banner in the settings stays until a code
  /// exists.
  static const pinRecoveryOfferShown = 'pin_recovery_offer_shown';

  // Prepaid card codes on the invoice.
  /// Print a QR code of each sold card code under its digits.
  static const printCodeQr = 'print_code_qr';

  /// Print every sold card on its own slip (feed / cut between slips)
  /// instead of on the invoice itself.
  static const codesOnSeparateSlips = 'codes_on_separate_slips';

  // Customers / renewals.
  /// The "due in the next N days" window of the due-for-renewal list.
  static const dueSoonDays = 'due_soon_days';

  /// The WhatsApp renewal reminder. '' = the built-in text in the invoice
  /// language (Arabic or English).
  static const renewalReminderText = 'renewal_reminder_text';

  /// Minutes without a touch after which everything the PIN opened locks
  /// again: 1, 5 or 15. (It also locks at once when the app goes to the
  /// background.)
  static const pinAutoLockMinutes = 'pin_auto_lock_minutes';

  // Debt ledger.
  /// Days a new debt is given before it counts as overdue, for a customer
  /// without due days of their own.
  static const debtDefaultDueDays = 'debt_default_due_days';

  /// Ask for the PIN before the debtors list and a customer's account open.
  static const debtRequirePin = 'debt_require_pin';

  /// The WhatsApp debt reminder. '' = the built-in text in the invoice
  /// language (Arabic or English).
  static const debtReminderText = 'debt_reminder_text';

  // The daily debt report (phase 4e). Its STATUS (last run, outcome) is not
  // here: the background job keeps it on the Android side, see
  // `ReportPlatform.saveStatus`.
  static const debtReportEnabled = 'debt_report_enabled';

  /// Minutes after midnight, local time (1320 = 22:00).
  static const debtReportMinute = 'debt_report_minute';

  /// Comma-separated: XLSX, PDF. Never empty.
  static const debtReportFormats = 'debt_report_formats';

  /// The Storage Access Framework tree chosen with the folder picker, its
  /// name and kind (PHONE / REMOVABLE / CLOUD / OTHER). '' = Downloads.
  static const debtReportFolderUri = 'debt_report_folder_uri';
  static const debtReportFolderName = 'debt_report_folder_name';
  static const debtReportFolderKind = 'debt_report_folder_kind';

  /// How many days of reports stay in the folder.
  static const debtReportKeepDays = 'debt_report_keep_days';
  static const debtReportNotify = 'debt_report_notify';

  /// Epoch milliseconds of the last time the report was turned on; the
  /// catch-up rule owes no report from before it.
  static const debtReportEnabledAt = 'debt_report_enabled_at';

  // Backup (phase 5). The daily automatic backup is a second output of the
  // daily job above: same time, same folder, its own on/off and keep-N. Its
  // PASSWORD is not here — only a key derived from it, in the Keystore
  // (`autoBackupKeyName`): a backup must never carry what opens it.
  static const backupAutoEnabled = 'backup_auto_enabled';
  static const backupAutoKeepDays = 'backup_auto_keep_days';

  /// Epoch milliseconds; like [debtReportEnabledAt] for the catch-up rule.
  static const backupAutoEnabledAt = 'backup_auto_enabled_at';

  /// Epoch milliseconds of the last backup made in the app (by hand) or
  /// restored — for the "no backup for 7 days" reminder. The daily backup,
  /// made by the background engine that only reads the database, keeps its
  /// date in the job status instead.
  static const backupLastAt = 'backup_last_at';

  // Licensing (phase 5b). Neither key has a default: absent = none. Both are
  // COPIES — the Keystore holds the same (`LicenseStore`) — kept here so a
  // Keystore that loses its entries does not lose the activation.
  /// The activation code of THIS device. It is signed for one device hash,
  /// so a copy on another phone is worth nothing — and it never travels: a
  /// backup leaves it out and a restore keeps the phone's own
  /// ([deviceBoundKeys]).
  static const licenseCode = 'license_code';

  /// JSON: when the trial began (and the invoice counter then), the latest
  /// time ever seen (the clock guard), the newest license ever activated and
  /// the PIN reset codes already used. This one DOES travel with a backup:
  /// a trial that is used up stays used up after a restore.
  static const licenseState = 'license_state';

  // The payment QR ("رمز الدفع") printed after the totals. Changing what it
  // says goes behind the PIN and into the audit log (it is where customers
  // send money); see lib/features/invoice/payment_qr_settings.dart.
  static const paymentQrEnabled = 'payment_qr_enabled';

  /// The text read out of the shop's QR image: the code is drawn again from
  /// it at print time. '' when the image could not be read.
  static const paymentQrText = 'payment_qr_text';

  /// The fallback: the image itself, cropped and made black and white, as a
  /// base64 PNG — only when its code could not be read and the owner chose
  /// "use the image as is". Like the logo, it travels with backups.
  static const paymentQrImageBase64 = 'payment_qr_image_base64';

  /// The line above the code. NO DEFAULT on purpose: absent means "Scan to
  /// pay" in the invoice language; '' means no line.
  static const paymentQrCaption = 'payment_qr_caption';

  /// The line under the code (bank name, account holder); '' = none.
  static const paymentQrNote = 'payment_qr_note';

  /// ALWAYS / UNPAID (only when something is left to pay).
  static const paymentQrWhen = 'payment_qr_when';
  static const paymentQrOnReceipts = 'payment_qr_on_receipts';
  static const paymentQrOnStatements = 'payment_qr_on_statements';

  // Contact numbers: up to three "name: phone" lines.
  static const contactsEnabled = 'contacts_enabled';

  /// JSON list `[{"name": "...", "phone": "..."}]`, in print order.
  static const contacts = 'contacts';

  /// HEADER (under the header) / FOOTER (above the footer).
  static const contactsPosition = 'contacts_position';

  // Wholesale (app version 1.1.0). The three features are OPT-IN: on only
  // when the license has them AND the shop switched them on here — which
  // choosing the shop type "Wholesale" does. See `FeatureGate.applySwitches`
  // and lib/config/wholesale.dart.
  static const wholesalePriceLevels = 'wholesale_price_levels';
  static const wholesalePackages = 'wholesale_packages';
  static const wholesaleA4 = 'wholesale_a4';

  /// Print the price level's name on the invoice.
  static const showPriceLevel = 'show_price_level';

  /// The output format of each kind of document: THERMAL (the receipt
  /// printer, as always) or A4 (a PDF through the system print dialog).
  static const docFormatInvoice = 'doc_format_invoice';
  static const docFormatReturn = 'doc_format_return';
  static const docFormatReceipt = 'doc_format_receipt';
  static const docFormatStatement = 'doc_format_statement';

  /// The notes printed under the totals of an A4 invoice ('' = none) and
  /// whether the "Received by" signature lines are printed.
  static const a4Notes = 'a4_notes';
  static const a4SignatureLines = 'a4_signature_lines';

  // Region (app version 1.1.1). A country preset only FILLS these (and the
  // languages, the base currency, the country code): every one stays the
  // owner's to change. None has a row until it is chosen, so a shop from
  // before 1.1.1 keeps "automatic" — exactly what it always had.
  /// SY / TR / OTHER; '' = never chosen (a shop set up before 1.1.1).
  static const country = 'country';

  /// AUTO (by language) / COMMA_DOT (1,250.50) / DOT_COMMA (1.250,50).
  static const numberFormat = 'number_format';

  /// AUTO (by language) / DMY_SLASH (dd/MM/yyyy) / DMY_DOT (dd.MM.yyyy).
  static const dateFormat = 'date_format';

  /// AUTO (Monday for a Turkish app, Saturday otherwise) / SATURDAY /
  /// SUNDAY / MONDAY.
  static const weekStart = 'week_start';

  // Legal & tax (app version 1.1.1; Settings → Invoice → Legal & tax). All
  // of it is the shop's own text and choice: nothing here is hard-coded per
  // country. See lib/domain/models/legal_settings.dart.
  //
  // The texts are stored PER INVOICE LANGUAGE: the key below + '_' + the
  // language code ("doc_title_thermal_tr"). NO DEFAULT ROWS on purpose: an
  // absent row means "the built-in text of that language" (which may be
  // empty), '' means "no text".
  /// The title printed on top of the thermal receipt ("Bilgi Fişi").
  static const docTitleThermal = 'doc_title_thermal';

  /// The title of an A4 invoice ("Satış Belgesi").
  static const docTitleA4 = 'doc_title_a4';

  /// The legal line under every paper ("Bilgi Fişi — Mali değeri yoktur").
  static const legalFooterText = 'legal_footer_text';

  /// What the tax is called on paper ("KDV", "VAT").
  static const taxName = 'tax_name';

  /// '1' / '0'. NO DEFAULT ROW: absent = on for a Turkish invoice, off for
  /// the others.
  static const legalFooterEnabled = 'legal_footer_enabled';

  // The business's identity, printed in the header when filled.
  static const bizTaxNumber = 'biz_tax_number';
  static const bizTaxOffice = 'biz_tax_office';
  static const bizMersisNo = 'biz_mersis_no';
  static const bizTradeRegistryNo = 'biz_trade_registry_no';
  static const bizAddress = 'biz_address';

  /// Show the tax (KDV / VAT) on invoices. Off by default.
  static const taxEnabled = 'tax_enabled';

  /// The rates a product can have, in basis points, comma-separated.
  static const taxRatesBp = 'tax_rates_bp';

  /// The rate of a product that has none of its own, in basis points.
  static const taxDefaultRateBp = 'tax_default_rate_bp';

  /// '1' = prices include the tax (the default); '0' = it is added on top.
  static const taxPricesInclude = 'tax_prices_include';

  /// '1' once the "this app does not issue an official Fatura" warning was
  /// shown for a title containing that word.
  static const faturaWarningShown = 'fatura_warning_shown';

  // Profit & reports (app version 1.2.0).
  /// The shop's own switch of the opt-in feature `Feature.profit` (cost
  /// prices, profit reports, expenses): off until it is turned on in
  /// Settings → Profit & expenses. See `FeatureGate.applySwitches`.
  static const profitEnabled = 'profit_enabled';

  /// Warn on the sale screen when a line's price is below its cost.
  static const warnBelowCost = 'warn_below_cost';

  /// The daily summary notification (`Feature.dailySummary`): on/off, and
  /// since when (nothing is owed from before it — the catch-up rule). It
  /// runs at the daily job's time (`debt_report_minute`).
  static const dailySummaryEnabled = 'daily_summary_enabled';
  static const dailySummaryEnabledAt = 'daily_summary_enabled_at';

  /// Price check (free): the home tile and the sale screen's menu entry.
  /// Off by default — a shop that does not use it sees nothing of it.
  static const priceCheckEnabled = 'price_check_enabled';

  // Users & shifts (app version 1.3.0).
  /// Print the cashier's name on invoices, returns and receipts. Off by
  /// default.
  static const showCashierName = 'show_cashier_name';

  /// The shop's own switch of the opt-in feature `Feature.shifts` ("Use
  /// shifts"). See `FeatureGate.applySwitches`.
  static const shiftsEnabled = 'shifts_enabled';

  /// "Blind close": the expected amounts are not shown while the cash is
  /// counted.
  static const shiftBlindClose = 'shift_blind_close';

  /// A sale with no shift open: PROMPT (offer to open one when the sale
  /// screen opens) / FORBID (no sale without a shift).
  static const shiftNoShiftRule = 'shift_no_shift_rule';

  /// The banknotes offered when cash is counted by denomination, as JSON
  /// `{"SYP": [5000, 2000, …]}` in minor units; '' = the built-in lists
  /// (`defaultDenominations`).
  static const cashDenominations = 'cash_denominations';

  // Several devices in one shop (app version 1.4.0).
  /// How many days a paired device goes on selling without having met the
  /// Hub (7–60, default 30). The Owner can extend it on the device with the
  /// PIN. Declared in 1.4.0; enforced from the release that enforces seat
  /// grants (docs/sync-design.md, "Decisions", Q13).
  static const syncHubAbsenceDays = 'sync_hub_absence_days';
  static const int syncHubAbsenceDaysMin = 7;
  static const int syncHubAbsenceDaysMax = 60;

  /// What a CLIENT that is out of touch does with a sale ON CREDIT to a
  /// customer who has a credit limit (app 1.4.1; docs/sync-design.md §9.2,
  /// "Decisions" Q8) — it only knows the balance as of its last sync:
  /// [creditOfflineWarn] (default: the limit is checked against the balance
  /// this device knows, and the payment sheet says how old that is) or
  /// [creditOfflineStrict] ("require manager approval": once the last sync
  /// is older than [creditOfflineStaleMinutes], such a sale needs the same
  /// override as a sale over the limit).
  ///
  /// STRICT SINCE APP 1.4.6 ALSO MEANS: a credit sale OVER THE LIMIT needs a
  /// manager's approval on every device of the shop, connected or not
  /// (`PaymentSheet`). The shop's choice: one value for all its devices,
  /// changed on the main device.
  static const creditOfflineRule = 'credit_offline_rule';
  static const String creditOfflineWarn = 'WARN';
  static const String creditOfflineStrict = 'STRICT';
  static const int creditOfflineStaleMinutes = 60;

  /// CARD CODES ON THE OTHER DEVICES (app 1.4.2; docs/sync-design.md §8):
  /// how many codes of one card product the main device hands each device
  /// to sell on its own (1–200, default 10; refilled when the device holds
  /// fewer than half). 0 = none: cards are sold on the main device only.
  /// The shop's choice, changed on the main device.
  static const codeLeaseSize = 'code_lease_size';

  /// PRODUCTS AND PRICES ON THE OTHER DEVICES (app 1.4.5) — for a shop
  /// WITHOUT users, where no role can say it: '1' (default) = a counter adds
  /// products, edits them and changes their prices like the main device;
  /// '0' = products and prices are changed on the main device only (a
  /// counter still sells everything, and a new item typed at a sale is sold
  /// without becoming a product). The shop's choice, changed on the main
  /// device; in a shop with users each role's permissions decide instead.
  static const countersCatalog = 'counters_catalog';

  // Stock (app version 2.0.0, docs/inventory-design.md). All of it the
  // SHOP'S choice: made on the main device, the same on every device.
  /// The shop's own switch of the opt-in feature `Feature.inventory`. A
  /// sale writes stock movements while this is '1' — read in the sale's own
  /// transaction (`StockLedger.switchedOnAt`), whatever the licence of the
  /// device that sells.
  static const inventoryEnabled = 'inventory_enabled';

  /// Epoch milliseconds of the last time it was switched on. A count from
  /// before that moment does not count any more.
  static const inventorySince = 'inventory_since';

  /// "Other devices can receive, count and move stock" — for a shop WITHOUT
  /// users, where no role can say it ([countersCatalog]'s sibling): '1'
  /// (default) = a counter counts and writes off like the main device.
  static const countersStock = 'counters_stock';

  /// '1' once the owner was asked "Give managers the stock permissions?".
  static const inventoryRolesAsked = 'inventory_roles_asked';

  // Purchases and suppliers (app version 2.0.1). The SHOP'S choice too.
  /// The shop's own switch of `Feature.purchases`. While it is '1' (and
  /// [inventoryEnabled] is) the average cost of a product is what it costs,
  /// on every device (`AverageCosts`).
  static const purchasesEnabled = 'purchases_enabled';

  /// Epoch milliseconds of the last time it was switched on: a delivery
  /// from before that moment moved goods, and says nothing about the
  /// average any more.
  static const purchasesSince = 'purchases_since';

  /// "Tax on a purchase is part of the cost": '1', '0', or empty = by the
  /// country (no in Turkey, where a shop gets the KDV back; yes anywhere
  /// else).
  static const purchaseTaxInCost = 'purchase_tax_in_cost';

  /// HOW MANY DAYS AN ORDER SHOULD LAST (app 2.0.6): what was chosen last on
  /// this device's page "What to order".
  static const orderCoverDays = 'order_cover_days';

  /// '1' once the owner was asked to give the managers the permissions of
  /// buying.
  static const purchasesRolesAsked = 'purchases_roles_asked';

  // Warehouses, transfers, stocktakes (app version 2.0.2). The SHOP'S
  // choice too.
  /// The shop's own switch of `Feature.multiLocation`, beside
  /// [inventoryEnabled] (`LocationRepository.switchOn`). While it is not
  /// '1' every device sells from the shop, whatever `devices.location_id`
  /// says, and no screen names a location.
  static const multiLocationEnabled = 'multi_location_enabled';

  /// '1' once the owner was asked to give the managers the permissions of
  /// transfers and stocktakes.
  static const multiLocationRolesAsked = 'multi_location_roles_asked';

  /// THERMAL or A4: the papers of buying (this device's own choice, like
  /// the other papers').
  static const docFormatPurchase = 'doc_format_purchase';

  /// THERMAL or A4: the paper of a transfer (app version 2.0.5; this
  /// device's own choice too).
  static const docFormatTransfer = 'doc_format_transfer';

  // The activity log (app version 2.0.4): WHAT THE OWNER IS TOLD ABOUT. Each
  // is a limit as text, '' = off; the SHOP'S choice, made on the main device.
  /// This many voids by one user in a day.
  static const alertVoids = 'alert_voids';

  /// A discount of more than this many basis points of the sale / this much
  /// of the base currency (minor units).
  static const alertDiscountBp = 'alert_discount_bp';
  static const alertDiscountAmount = 'alert_discount_amount';

  /// Any sale below cost ('1').
  static const alertBelowCost = 'alert_below_cost';

  /// A drawer short of more than this (base currency, minor units; '0' = of
  /// anything).
  static const alertShortage = 'alert_shortage';

  /// A price changed and changed back within this many minutes.
  static const alertPriceBack = 'alert_price_back';

  /// A counter that went on selling after not reaching the main device for
  /// this many minutes.
  static const alertOffline = 'alert_offline';

  /// This many wrong PINs in a day, on one device.
  static const alertPin = 'alert_pin';

  /// "Alerts in the daily summary", '1' / '0'.
  static const alertInSummary = 'alert_in_summary';

  static const List<String> alertKeys = [
    alertVoids,
    alertDiscountBp,
    alertDiscountAmount,
    alertBelowCost,
    alertShortage,
    alertPriceBack,
    alertOffline,
    alertPin,
    alertInSummary,
  ];

  /// The newest line of the activity log this device's owner has seen the
  /// alerts of.
  static const activitySeen = 'activity_seen';

  /// "Notify me on this phone" (app 2.0.5): the alerts as notifications of
  /// THIS device, '1' / '0'; and the newest line of the log it was told of.
  static const alertNotify = 'alert_notify';
  static const alertNotified = 'alert_notified';

  /// Epoch milliseconds of this device's last daily check of its stock
  /// numbers against their movements (app 2.0.0).
  static const stockCheckedAt = 'stock_checked_at';

  /// "ASK FOR A PIN WHEN THE APP OPENS" (app 1.4.5; a setting of EACH
  /// DEVICE, off unless switched on): '1' = a shop without users starts
  /// behind the shop's PIN on this device, and goes behind it again when
  /// the app comes back after longer than the "lock again after" time.
  /// (A shop with users has [askWhoEveryTime] instead.)
  static const askPinOnOpen = 'ask_pin_on_open';

  /// "ASK WHO IS SELLING EVERY TIME" (app 1.4.6; a setting of EACH DEVICE,
  /// off unless switched on), for a shop WITH users. Off: whoever signed in
  /// on this device stays signed in — when the app is closed and opened
  /// again too — until they close their shift or somebody taps "Switch
  /// user". On ('1'): "Who is selling?" at every start and after the "lock
  /// again after" time. Either way a user who was stopped or removed, or
  /// got another PIN, is signed out (`UserSession.load`).
  static const askWhoEveryTime = 'ask_who_every_time';

  /// THIS PHONE HAS LEFT A SHOP AND STILL HOLDS ITS USERS AND ITS PIN (app
  /// 1.4.5; a note of this DEVICE): leaving keeps everything, so the phone
  /// goes on asking who is selling and for a PIN its holder may not know.
  /// Written by `DeviceRepository.leaveShop`; while it is set the app says
  /// so and offers "Reset users and PIN" (`left_shop.dart`). Empty = no
  /// notice; [leftShopNew] = the dialog after the start-over is still owed;
  /// [leftShopShown] = the card on the home screen and on Devices & sync;
  /// [leftShopQuiet] = hidden on the home screen, still on Devices & sync.
  static const leftShopNotice = 'left_shop_notice';
  static const String leftShopNew = 'new';
  static const String leftShopShown = 'on';
  static const String leftShopQuiet = 'quiet';

  /// Settings that belong to the DEVICE, not to the shop's data: a backup
  /// does not carry them and a restore does not replace them.
  static const List<String> deviceBoundKeys = [licenseCode];

  /// THE PRINTER IN FRONT OF THIS DEVICE (scope [SettingScope.printer]):
  /// which one, the language it speaks, its calibration, the paper in it
  /// and how fast it takes data. Another device has another printer.
  static const Set<String> printerKeys = {
    printerMac,
    printerName,
    printerLanguages,
    printerOffsets,
    paperWidthMm,
    printerDpi,
    sideMarginMm,
    printableDotsOverride,
    feedLines,
    cutPaper,
    escPosImageMode,
    printChunkSize,
    printChunkDelayMs,
    tsplOneIsBlack,
    keepPrinterConnected,
    cashDrawer,
  };

  /// THIS DEVICE AND WHOEVER HOLDS IT (scope [SettingScope.device]): the
  /// language of the app, how papers leave this device, where its reports
  /// go, what it remembers about itself (its last sweep, its last backup,
  /// its lock-out counters, its licence).
  static const Set<String> deviceKeys = {
    appLanguage,
    setupDone,
    baseFontSize,
    outputMode,
    shareWidthMm,
    docFormatInvoice,
    docFormatReturn,
    docFormatReceipt,
    docFormatStatement,
    docFormatPurchase,
    docFormatTransfer,
    activitySeen,
    alertNotify,
    alertNotified,
    debtReportFolderUri,
    debtReportFolderName,
    debtReportFolderKind,
    lastNewItemUnitId,
    autoDeleteLastRunAt,
    stockCheckedAt,
    orderCoverDays,
    // The automatic backup, the daily debt report and the daily summary
    // are JOBS OF ONE DEVICE: each writes into that device's own folder,
    // with a password in that device's own Keystore, at the hour its owner
    // chose. Switching one on at the Hub must not start it on a phone that
    // has neither folder nor password.
    backupAutoEnabled,
    backupAutoKeepDays,
    backupAutoEnabledAt,
    backupLastAt,
    debtReportEnabled,
    debtReportMinute,
    debtReportFormats,
    debtReportKeepDays,
    debtReportNotify,
    debtReportEnabledAt,
    dailySummaryEnabled,
    dailySummaryEnabledAt,
    pinFailedAttempts,
    pinLockedUntil,
    pinRecoveryFailedAttempts,
    pinRecoveryLockedUntil,
    pinLockTimer,
    pinRecoveryLockTimer,
    pinUserLockTimers,
    pinRecoveryOfferShown,
    faturaWarningShown,
    priceCheckEnabled,
    showCashReceived,
    licenseCode,
    licenseState,
    askPinOnOpen,
    askWhoEveryTime,
    leftShopNotice,
  };

  /// Of the device's own settings, those that hold something of ITS OLD
  /// database (a row id) or of its old shop: dropped, not carried over,
  /// when the device joins a shop and its data is replaced.
  static const Set<String> notCarriedIntoAShop = {
    lastNewItemUnitId,
    autoDeleteLastRunAt,
    stockCheckedAt,
    activitySeen,
    alertNotified,
    pinUserLockTimers,
    // (The shop it left; the one it joins brings its own users and PIN.)
    leftShopNotice,
  };

  /// WHOSE A SETTING IS (app 1.4.0). A key that is in neither list — every
  /// key of the shop's own choices, and every key a later version adds
  /// without saying otherwise — belongs to the SHOP: one value for all its
  /// devices.
  static SettingScope scopeOf(String key) => printerKeys.contains(key)
      ? SettingScope.printer
      : deviceKeys.contains(key)
          ? SettingScope.device
          : SettingScope.shop;

  /// The keys that never leave this device (device + printer), sorted: what
  /// the local table `local_setting_keys` holds, so that the sync triggers
  /// of `settings` know them (`SyncRepository.refreshLocalSettingKeys`).
  static List<String> get localKeys =>
      [...deviceKeys, ...printerKeys]..sort();

  /// Defaults applied when a key is missing from the table.
  static const Map<String, String> defaults = {
    baseCurrencyCode: 'SYP',
    appLanguage: 'ar',
    invoiceLanguage: 'ar',
    shopType: 'GROCERY',
    setupDone: '0',
    shopName: '',
    shopLogoBase64: '',
    paperWidthMm: '80',
    printerDpi: '203',
    // 80 mm paper prints 512 dots by default: with the brief's formula
    // round((80 - 2 × 7.5) × 203 / 25.4) = 519 → 512 dots. The whole 72 mm
    // head (3.5 mm → 576 dots) was cut off on a real printer; see
    // defaultSideMargin80Mm in print_geometry.dart, which this must match.
    // An 8 mm margin would land on 511 → 504, because 203 dpi is slightly
    // under 8 dots/mm.
    sideMarginMm: '7.5',
    printableDotsOverride: '',
    feedLines: '3',
    cutPaper: '0',
    printerMac: '',
    printerName: '',
    printerLanguages: '{}',
    printerOffsets: '{}',
    escPosImageMode: 'GS_V0',
    printChunkSize: '1024',
    printChunkDelayMs: '12',
    tsplOneIsBlack: '0',
    keepPrinterConnected: '0',
    cashDrawer: '',
    baseFontSize: '22',
    headerText: '',
    footerText: '',
    showItemCode: '0',
    showUnit: '1',
    showUnitPrice: '1',
    showDateTime: '1',
    showInvoiceNumber: '1',
    showCustomerName: '1',
    showCustomerPhone: '1',
    showAccountNumber: '1',
    maskAccountNumber: '0',
    showPoweredBy: '1',
    invoiceItemsLayout: 'list',
    showPaidAmount: '1',
    showRemainingAmount: '1',
    showPreviousBalance: '0',
    showNewBalance: '0',
    currencyDisplay: 'SYMBOL',
    extraTotalCurrencies: '[]',
    outputMode: 'PRINT',
    shareWidthMm: '',
    defaultCountryCode: '963',
    saveNewItemsAsProducts: '1',
    updateProductPriceFromSales: '1',
    autoFavorites: '1',
    showCashReceived: '0',
    lastNewItemUnitId: '',
    autoDeleteDays: '0',
    autoDeleteLastRunAt: '0',
    voidMaxAgeDays: '30',
    adminRequirePin: '0',
    pinHash: '',
    pinSalt: '',
    pinFailedAttempts: '0',
    pinLockedUntil: '0',
    pinRecoveryHash: '',
    pinRecoverySalt: '',
    pinRecoveryFailedAttempts: '0',
    pinRecoveryLockedUntil: '0',
    pinLockTimer: '',
    pinRecoveryLockTimer: '',
    pinUserLockTimers: '',
    pinRecoveryOfferShown: '0',
    printCodeQr: '0',
    codesOnSeparateSlips: '0',
    dueSoonDays: '3',
    renewalReminderText: '',
    pinAutoLockMinutes: '5',
    debtDefaultDueDays: '30',
    debtRequirePin: '0',
    debtReminderText: '',
    debtReportEnabled: '0',
    debtReportMinute: '1320',
    debtReportFormats: 'XLSX,PDF',
    debtReportFolderUri: '',
    debtReportFolderName: '',
    debtReportFolderKind: '',
    debtReportKeepDays: '30',
    debtReportNotify: '1',
    debtReportEnabledAt: '0',
    backupAutoEnabled: '0',
    backupAutoKeepDays: '7',
    backupAutoEnabledAt: '0',
    backupLastAt: '0',
    paymentQrEnabled: '0',
    paymentQrText: '',
    paymentQrImageBase64: '',
    paymentQrNote: '',
    paymentQrWhen: 'ALWAYS',
    paymentQrOnReceipts: '0',
    paymentQrOnStatements: '1',
    contactsEnabled: '0',
    contacts: '[]',
    contactsPosition: 'HEADER',
    wholesalePriceLevels: '0',
    wholesalePackages: '0',
    wholesaleA4: '0',
    showPriceLevel: '0',
    docFormatInvoice: 'THERMAL',
    docFormatReturn: 'THERMAL',
    docFormatReceipt: 'THERMAL',
    docFormatStatement: 'THERMAL',
    docFormatPurchase: 'THERMAL',
    docFormatTransfer: 'THERMAL',
    a4Notes: '',
    a4SignatureLines: '1',
    country: '',
    numberFormat: 'AUTO',
    dateFormat: 'AUTO',
    weekStart: 'AUTO',
    bizTaxNumber: '',
    bizTaxOffice: '',
    bizMersisNo: '',
    bizTradeRegistryNo: '',
    bizAddress: '',
    taxEnabled: '0',
    taxRatesBp: '0,100,1000,2000',
    taxDefaultRateBp: '2000',
    taxPricesInclude: '1',
    faturaWarningShown: '0',
    profitEnabled: '0',
    inventoryEnabled: '0',
    inventorySince: '',
    countersStock: '1',
    inventoryRolesAsked: '0',
    purchasesEnabled: '0',
    purchasesSince: '',
    purchaseTaxInCost: '',
    orderCoverDays: '7',
    purchasesRolesAsked: '0',
    multiLocationEnabled: '0',
    alertVoids: '3',
    alertDiscountBp: '2000',
    alertDiscountAmount: '',
    alertBelowCost: '1',
    alertShortage: '0',
    alertPriceBack: '30',
    alertOffline: '120',
    alertPin: '3',
    alertInSummary: '1',
    alertNotify: '1',
    multiLocationRolesAsked: '0',
    stockCheckedAt: '0',
    warnBelowCost: '0',
    dailySummaryEnabled: '0',
    dailySummaryEnabledAt: '0',
    priceCheckEnabled: '0',
    showCashierName: '0',
    shiftsEnabled: '0',
    shiftBlindClose: '0',
    shiftNoShiftRule: 'PROMPT',
    cashDenominations: '',
    syncHubAbsenceDays: '30',
    creditOfflineRule: creditOfflineWarn,
    codeLeaseSize: '10',
    countersCatalog: '1',
    askPinOnOpen: '0',
    askWhoEveryTime: '0',
  };
}

/// Whose a setting is, in a shop with several devices (app 1.4.0).
enum SettingScope {
  /// The shop's: the same on every device; it syncs, and only the Hub
  /// changes it in 1.4.0.
  shop,

  /// This device's: never leaves it. A device that joins a shop keeps its
  /// own.
  device,

  /// The printer's in front of this device: never leaves it.
  printer,
}
