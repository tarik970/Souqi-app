// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Souqi';

  @override
  String get navSale => 'Sale';

  @override
  String get navProducts => 'Products';

  @override
  String get navArchive => 'Archive';

  @override
  String get navStats => 'Statistics';

  @override
  String get navSettings => 'Settings';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get edit => 'Edit';

  @override
  String get add => 'Add';

  @override
  String get fieldRequired => 'This field is required';

  @override
  String get activeLabel => 'Active';

  @override
  String get setupWelcome => 'Welcome to Souqi';

  @override
  String get setupIntro =>
      'Choose the app language and your shop type. You can change both later in Settings.';

  @override
  String get setupLanguage => 'App language';

  @override
  String get languageArabic => 'العربية';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageTurkish => 'Türkçe';

  @override
  String get setupShopType => 'Shop type';

  @override
  String get shopTypeGrocery => 'Grocery';

  @override
  String get shopTypeCards => 'Cards & subscriptions';

  @override
  String get shopTypeBoth => 'Both';

  @override
  String get setupStart => 'Start';

  @override
  String get searchProductsHint => 'Search by name or code';

  @override
  String get filterAll => 'All';

  @override
  String get filterGoods => 'Goods';

  @override
  String get filterServices => 'Cards & services';

  @override
  String get addProduct => 'Add product';

  @override
  String get editProduct => 'Edit product';

  @override
  String get productName => 'Name';

  @override
  String get productCode => 'Code (optional)';

  @override
  String get productCodeTaken => 'This code is already used';

  @override
  String get productKind => 'Type';

  @override
  String get kindGoods => 'Goods';

  @override
  String get kindService => 'Card / service';

  @override
  String get productUnit => 'Unit';

  @override
  String get productPrice => 'Price';

  @override
  String get invalidPrice => 'Invalid price';

  @override
  String get productCurrency => 'Price currency';

  @override
  String get favoriteLabel => 'Favorite';

  @override
  String get requiresAccount => 'Requires customer account';

  @override
  String get requiresAccountHint =>
      'A sale of this item must be linked to a customer\'s card or account number';

  @override
  String get showInactive => 'Show inactive';

  @override
  String get inactiveBadge => 'Inactive';

  @override
  String get deleteProductTitle => 'Delete product?';

  @override
  String deleteProductMessage(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get productDeactivatedMessage =>
      'This product is used in invoices or as an account\'s default package, so it was deactivated instead of deleted.';

  @override
  String get noProducts => 'No products yet';

  @override
  String get unitsTitle => 'Units';

  @override
  String get addUnit => 'Add unit';

  @override
  String get editUnit => 'Edit unit';

  @override
  String get unitName => 'Unit name';

  @override
  String get presetBadge => 'Preset';

  @override
  String get deleteUnitTitle => 'Delete unit?';

  @override
  String deleteUnitMessage(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String unitInUse(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count products use',
      one: '1 product uses',
    );
    return 'Cannot delete: $_temp0 this unit';
  }

  @override
  String get settingsCurrencies => 'Currencies & exchange rates';

  @override
  String get showPoweredBy => 'Show \"Powered by Souqi\" on invoices';

  @override
  String get poweredByFooter => 'Powered by Souqi';

  @override
  String get aboutTitle => 'About Souqi';

  @override
  String get aboutTagline => 'Souqi — Sales & invoicing system';

  @override
  String versionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get currenciesTitle => 'Currencies';

  @override
  String get addCurrency => 'Add currency';

  @override
  String get editCurrency => 'Edit currency';

  @override
  String get currencyCode => 'Code (e.g. USD)';

  @override
  String get currencyCodeExists => 'This code already exists';

  @override
  String get currencyNameAr => 'Arabic name';

  @override
  String get currencyNameEn => 'English name';

  @override
  String get currencySymbol => 'Symbol';

  @override
  String get currencyDecimals => 'Decimal places';

  @override
  String get exchangeRate => 'Exchange rate';

  @override
  String rateHint(String code, String base) {
    return '1 $code = ? $base';
  }

  @override
  String rateDisplay(String code, String value, String base) {
    return '1 $code = $value $base';
  }

  @override
  String get invalidRate => 'Invalid exchange rate';

  @override
  String rateUpdatedAt(String date) {
    return 'Rate updated: $date';
  }

  @override
  String get rateNeverUpdated => 'Rate not set yet';

  @override
  String get updateRate => 'Update rate';

  @override
  String get baseBadge => 'Base';

  @override
  String get setAsBase => 'Set as base currency';

  @override
  String get baseChangeTitle => 'Change base currency?';

  @override
  String baseChangeWarning(String code) {
    return 'All totals and statistics use the base currency. Exchange rates of the other currencies must be entered again against $code.';
  }

  @override
  String get baseChangeLocked =>
      'The base currency is locked because invoices or debts already exist.';

  @override
  String get cannotDisableBase => 'The base currency cannot be disabled.';

  @override
  String get saleFavorites => 'Favorites';

  @override
  String get saleFavoritesHint =>
      'Starred products and your best sellers appear here as one-tap buttons';

  @override
  String get saleSearchHint => 'Type an item name or code';

  @override
  String get cartEmpty => 'Cart is empty';

  @override
  String get cartEmptyHint => 'Type an item name to sell it, or tap a favorite';

  @override
  String get noMatchingProducts => 'No matching products';

  @override
  String codeNotFound(String code) {
    return 'No item with code $code';
  }

  @override
  String get invoiceCurrency => 'Invoice currency';

  @override
  String get subtotalLabel => 'Subtotal';

  @override
  String get discountLabel => 'Discount';

  @override
  String get totalLabel => 'Total';

  @override
  String itemsCount(int count) {
    return 'Items: $count';
  }

  @override
  String get quantityLabel => 'Quantity';

  @override
  String get unitPriceLabel => 'Unit price';

  @override
  String get unitPriceThisSaleOnly =>
      'This sale only — the saved product price does not change';

  @override
  String get lineTotalLabel => 'Line total';

  @override
  String get addToCart => 'Add';

  @override
  String get updateLine => 'Update';

  @override
  String get clearCartTitle => 'Clear cart?';

  @override
  String get clearCartMessage => 'All items in this sale will be removed.';

  @override
  String get clearCart => 'Clear cart';

  @override
  String get removeLine => 'Remove';

  @override
  String get invalidQuantity => 'Invalid quantity';

  @override
  String get quantityMustBePositive => 'Quantity must be greater than zero';

  @override
  String get discountTitle => 'Invoice discount';

  @override
  String get discountTypeAmount => 'Amount';

  @override
  String get discountTypePercent => 'Percent';

  @override
  String get discountNone => 'No discount';

  @override
  String get invalidDiscount => 'Invalid discount';

  @override
  String get discountCappedNote => 'The discount cannot exceed the subtotal.';

  @override
  String get quickItemTitle => 'Quick item';

  @override
  String get quickItemHint => 'Sold once, without saving a product';

  @override
  String get quickItemName => 'Item name';

  @override
  String get saveAsProduct => 'Save as a product too';

  @override
  String get unitOptional => 'Unit (optional)';

  @override
  String get unitNone => 'No unit';

  @override
  String get ratesTitle => 'Exchange rates';

  @override
  String rateNeeded(String code) {
    return 'Set the exchange rate for $code before saving this sale';
  }

  @override
  String get secondaryTotalTitle => 'Secondary total';

  @override
  String get secondaryTotalNone => 'None';

  @override
  String get done => 'Done';

  @override
  String addNewItem(String name) {
    return 'Add «$name»';
  }

  @override
  String get newItemDontSave => 'Don\'t save as a product';

  @override
  String get newItemMore => 'More';

  @override
  String get newItemLess => 'Less';

  @override
  String get unitPriceUpdatesProduct =>
      'A changed price is also saved to the product when the invoice is saved';

  @override
  String get cartNewProduct => 'New product';

  @override
  String get cartPriceWillUpdate => 'New price will be saved';

  @override
  String get sectionSelling => 'Selling';

  @override
  String get settingSaveNewItems => 'Save new items as products';

  @override
  String get settingSaveNewItemsHint =>
      'An item typed during a sale is saved when its invoice is saved';

  @override
  String get settingUpdatePrices => 'Update product price from sales';

  @override
  String get settingUpdatePricesHint =>
      'A price changed during a sale becomes the product\'s saved price';

  @override
  String get settingAutoFavorites => 'Automatic favorites';

  @override
  String get settingAutoFavoritesHint =>
      'After your starred products, the favorites bar shows the best sellers of the last 30 days';

  @override
  String get invoiceSavedTitle => 'Invoice saved';

  @override
  String invoiceNoLabel(String no) {
    return 'Invoice no. $no';
  }

  @override
  String get printInvoice => 'Print';

  @override
  String get sharePdf => 'Share as PDF';

  @override
  String get newSale => 'New sale';

  @override
  String get backToHome => 'Back to home';

  @override
  String get setupPrinterQuestion => 'Do you have a receipt printer?';

  @override
  String get setupPrinterYes => 'Yes, I print invoices';

  @override
  String get setupPrinterNo => 'No, I share them (image / WhatsApp)';

  @override
  String get invoiceSettingsTitle => 'Invoice & printing';

  @override
  String get previewTitle => 'Preview';

  @override
  String get sectionOutput => 'After saving a sale';

  @override
  String get outputModePrint => 'Print';

  @override
  String get outputModeShare => 'Share';

  @override
  String get outputModeBoth => 'Print + Share';

  @override
  String get outputModeHint =>
      'Sets the main button after a sale is saved. The other actions stay in the menu.';

  @override
  String get sectionPrinter => 'Bluetooth printer';

  @override
  String get printerNone => 'No printer selected';

  @override
  String get choosePrinter => 'Choose printer';

  @override
  String get forgetPrinter => 'Forget this printer';

  @override
  String get pairedDevicesTitle => 'Paired devices';

  @override
  String get noPairedDevices =>
      'No paired devices. Pair the printer in the phone\'s Bluetooth settings first (the PIN is usually 0000 or 1234), then come back.';

  @override
  String get openBluetoothSettings => 'Bluetooth settings';

  @override
  String get openAppSettings => 'App settings';

  @override
  String get refresh => 'Refresh';

  @override
  String get testPrint => 'Test print';

  @override
  String get feedLinesLabel => 'Blank lines after printing';

  @override
  String get cutPaperLabel => 'Cut the paper after printing';

  @override
  String get cutPaperHint => 'Only for printers with a cutter';

  @override
  String get sectionPaper => 'Paper';

  @override
  String get paperWidthLabel => 'Paper width';

  @override
  String paperWidthPreset(String mm) {
    return '$mm mm';
  }

  @override
  String get paperCustom => 'Custom';

  @override
  String get paperWidthMmLabel => 'Paper width (mm)';

  @override
  String get printerDpiLabel => 'Printer resolution (DPI)';

  @override
  String get sideMarginLabel => 'Side margin (mm)';

  @override
  String printableWidthInfo(String dots, String mm) {
    return 'Printable width: $dots dots ($mm mm)';
  }

  @override
  String get advancedSection => 'Advanced';

  @override
  String get printableDotsOverrideLabel => 'Printable width (dots)';

  @override
  String get printableDotsOverrideHint =>
      'Leave empty to compute it from the paper width, margin and DPI';

  @override
  String get invalidNumber => 'Invalid number';

  @override
  String get sectionShop => 'Shop details';

  @override
  String get shopNameLabel => 'Shop name';

  @override
  String get logoLabel => 'Logo';

  @override
  String get logoHint => 'A simple dark logo on a white background prints best';

  @override
  String get pickLogo => 'Choose image';

  @override
  String get removeLogo => 'Remove';

  @override
  String get logoError => 'This image could not be read';

  @override
  String get headerTextLabel => 'Header text';

  @override
  String get footerTextLabel => 'Footer text';

  @override
  String get sectionContent => 'Invoice content';

  @override
  String get invoiceLanguageLabel => 'Invoice language';

  @override
  String get baseFontSizeLabel => 'Font size';

  @override
  String get showItemCodeLabel => 'Item code';

  @override
  String get showUnitLabel => 'Unit';

  @override
  String get showUnitPriceLabel => 'Unit price';

  @override
  String get showDateTimeLabel => 'Date and time';

  @override
  String get showInvoiceNumberLabel => 'Invoice number';

  @override
  String get showCustomerNameLabel => 'Customer name';

  @override
  String get showCustomerPhoneLabel => 'Customer phone';

  @override
  String get showAccountNumberLabel => 'Account / card number';

  @override
  String get maskAccountLabel => 'Hide all but the last 4 digits';

  @override
  String get sectionCurrency => 'Currencies on the invoice';

  @override
  String get currencyDisplayLabel => 'Write the currency as';

  @override
  String get currencyDisplaySymbol => 'Symbol';

  @override
  String get currencyDisplayCode => 'Code';

  @override
  String get extraCurrenciesLabel => 'Also show the total in';

  @override
  String get extraCurrenciesHint =>
      'Up to 2 currencies. The exchange rate used is printed under the total.';

  @override
  String get extraCurrenciesNone =>
      'Set the exchange rate of another currency to use this.';

  @override
  String get sectionSharing => 'Sharing';

  @override
  String get shareWidthLabel => 'Width of the shared image';

  @override
  String get shareWidthSameAsPaper => 'Same as the paper';

  @override
  String get shareWidthMmLabel => 'Share width (mm)';

  @override
  String get defaultCountryCodeLabel => 'Default country code';

  @override
  String defaultCountryCodeHint(String code) {
    return 'For sending on WhatsApp: a number typed as 09… is sent to +$code 9…';
  }

  @override
  String get invoiceCustomerLabel => 'Customer';

  @override
  String get invoicePhoneLabel => 'Phone';

  @override
  String get invoiceAccountLabel => 'Account no.';

  @override
  String get sampleItemSugar => 'Sugar';

  @override
  String get sampleItemTea => 'Tea';

  @override
  String get sampleItemPackage => 'Internet package 100 GB';

  @override
  String get sampleUnitKg => 'kg';

  @override
  String get sampleUnitBox => 'box';

  @override
  String get sampleCustomerName => 'Ahmad';

  @override
  String get shareInvoice => 'Share';

  @override
  String get shareAsImage => 'Share as image';

  @override
  String get sendOnWhatsApp => 'Send on WhatsApp';

  @override
  String get saveImageToPhone => 'Save image to phone';

  @override
  String get savePdfToPhone => 'Save PDF to phone';

  @override
  String get moreActions => 'More';

  @override
  String get printSent => 'Sent to the printer';

  @override
  String savedToPhone(String path) {
    return 'Saved to $path';
  }

  @override
  String get whatsAppNotInstalled =>
      'WhatsApp is not installed — opening the share menu instead';

  @override
  String get whatsAppUnsupported =>
      'Could not open the chat directly — opening the share menu instead';

  @override
  String get whatsAppChooseTitle => 'Send with';

  @override
  String get whatsAppRegular => 'WhatsApp';

  @override
  String get whatsAppBusiness => 'WhatsApp Business';

  @override
  String get whatsAppPhoneTitle => 'WhatsApp number';

  @override
  String get whatsAppPhoneHint => 'e.g. 0944 123 456';

  @override
  String get invalidPhone => 'Invalid phone number';

  @override
  String get send => 'Send';

  @override
  String get errorNoPrinter =>
      'No printer selected. Choose one in Settings → Invoice & printing.';

  @override
  String get errorBluetoothUnsupported => 'This device has no Bluetooth.';

  @override
  String get errorBluetoothOff => 'Bluetooth is off. Turn it on and try again.';

  @override
  String get errorBluetoothPermission =>
      'Souqi is not allowed to use Bluetooth. Allow \"Nearby devices\" in the app settings.';

  @override
  String errorPrinterUnreachable(String name) {
    return 'Cannot reach the printer $name. Another phone may be printing on it — wait a moment and try again. Otherwise check that it is switched on, close by and paired.';
  }

  @override
  String get errorPrinterWrite =>
      'The connection to the printer dropped while printing. Try again.';

  @override
  String get errorStoragePermission =>
      'Souqi is not allowed to save files. Allow storage access in the app settings.';

  @override
  String errorOutputUnknown(String detail) {
    return 'Something went wrong: $detail';
  }

  @override
  String get storageTitle => 'Storage';

  @override
  String get storageInvoiceCount => 'Invoices stored';

  @override
  String get storageDatabaseSize => 'Database size';

  @override
  String get optimizingStorage => 'Optimizing…';

  @override
  String sizeInBytes(String size) {
    return '$size B';
  }

  @override
  String sizeInKilobytes(String size) {
    return '$size KB';
  }

  @override
  String sizeInMegabytes(String size) {
    return '$size MB';
  }

  @override
  String get archiveSearchProductHint => 'Product sold';

  @override
  String get archiveSearchCustomerHint => 'Customer, phone or card number';

  @override
  String get archiveInvoiceNoHint => 'Invoice no.';

  @override
  String get archiveFilters => 'Filters';

  @override
  String get archiveClearFilters => 'Clear filters';

  @override
  String get periodAll => 'All';

  @override
  String get periodToday => 'Today';

  @override
  String get periodYesterday => 'Yesterday';

  @override
  String get periodThisWeek => 'This week';

  @override
  String get periodThisMonth => 'This month';

  @override
  String get periodCustom => 'Custom';

  @override
  String periodRangeLabel(String from, String to) {
    return '$from — $to';
  }

  @override
  String get archiveNoInvoices => 'No invoices yet';

  @override
  String get archiveNoMatches => 'No invoice matches these filters';

  @override
  String archiveItemsLabel(String count) {
    return 'Items: $count';
  }

  @override
  String archiveMatchCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    return '$_temp0 · $total';
  }

  @override
  String get archiveDeleteRange => 'Delete these invoices';

  @override
  String get archiveDeleteRangeTitle => 'Delete invoices?';

  @override
  String archiveDeleteRangeMessage(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    return '$_temp0 totalling $total will be deleted. Products, invoice numbering and sold card codes are kept.';
  }

  @override
  String get archiveDeleteWholeArchive =>
      'No date range is set, so this deletes EVERY invoice in the archive.';

  @override
  String get archiveDeleteRangeEmpty => 'There are no invoices in this range.';

  @override
  String archiveDeletedMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count invoices deleted',
      one: '1 invoice deleted',
    );
    return '$_temp0';
  }

  @override
  String get deleteInvoiceTitle => 'Delete invoice?';

  @override
  String deleteInvoiceMessage(String number) {
    return 'Invoice $number will be deleted. Products and sold card codes are kept, and the number is never reused.';
  }

  @override
  String invoiceDeletedMessage(String number) {
    return 'Invoice $number deleted';
  }

  @override
  String get invoiceNotFound => 'This invoice is no longer in the archive.';

  @override
  String get invoiceCopyMark => 'COPY';

  @override
  String get invoiceCopyNotice =>
      'Anything printed or shared from here is marked as a copy.';

  @override
  String get sectionArchive => 'Archive';

  @override
  String get settingAutoDelete => 'Auto-delete old invoices';

  @override
  String get settingAutoDeleteHint =>
      'Invoices older than this are deleted on the first launch of each day. Products, invoice numbering and sold card codes are kept.';

  @override
  String get retentionOff => 'Off';

  @override
  String retentionDays(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'After $days days',
      one: 'After 1 day',
    );
    return '$_temp0';
  }

  @override
  String get retentionCustom => 'Custom…';

  @override
  String get retentionCustomTitle => 'Delete invoices older than';

  @override
  String get retentionCustomHint => 'Days';

  @override
  String retentionNotice(int nCount, int nDays, String count, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return 'Deleted $_temp0 older than $_temp1';
  }

  @override
  String statsBaseCurrencyNote(String code) {
    return 'All amounts in $code, at the exchange rate stored with each invoice.';
  }

  @override
  String get statsTotalSales => 'Total sales';

  @override
  String get statsInvoiceCount => 'Invoices';

  @override
  String get statsAverageInvoice => 'Average invoice';

  @override
  String get statsTotalDiscounts => 'Discounts';

  @override
  String statsPreviousValue(String value) {
    return 'Previous period: $value';
  }

  @override
  String statsTrendUp(String percent) {
    return 'Up $percent%';
  }

  @override
  String statsTrendDown(String percent) {
    return 'Down $percent%';
  }

  @override
  String get statsTrendFlat => 'Unchanged';

  @override
  String get statsTrendNew => 'New — there was none in the previous period';

  @override
  String get statsTrendGone => 'None in this period';

  @override
  String get statsTopBySales => 'Top 10 by number of sales';

  @override
  String get statsTopByAmount => 'Top 10 by amount';

  @override
  String statsSalesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count sales',
      one: '1 sale',
    );
    return '$_temp0';
  }

  @override
  String get statsUnsavedItemBadge => 'not a product';

  @override
  String get statsNoData => 'No sales in this period';

  @override
  String get statsByCurrency => 'Sales by invoice currency';

  @override
  String get statsShowByCurrency => 'Break down by invoice currency';

  @override
  String get debugTools => 'Developer tools (debug build)';

  @override
  String get debugSeedInvoices => 'Create test invoices';

  @override
  String get debugSeedTitle => 'How many invoices?';

  @override
  String get debugSeedHint =>
      'Spread over the last 365 days, for performance testing';

  @override
  String debugSeedDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test invoices created',
      one: '1 test invoice created',
    );
    return '$_temp0';
  }

  @override
  String get archiveCounting => 'Counting…';

  @override
  String get archiveDeletingTitle => 'Deleting invoices';

  @override
  String get archiveDeletingHint => 'Keep the app open until this finishes.';

  @override
  String progressCount(String done, String total) {
    return '$done of $total';
  }

  @override
  String archiveDeletePartial(int n, String deleted, String remaining) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$deleted invoices',
      one: '1 invoice',
    );
    return '$_temp0 deleted, $remaining still there. Try again.';
  }

  @override
  String archiveDeleteFailed(String detail) {
    return 'The cleanup stopped: $detail';
  }

  @override
  String get housekeepingBusy => 'Another cleanup is still running.';

  @override
  String get debugSeedingTitle => 'Creating test invoices';

  @override
  String get archiveDeleteNeedsNoSearch =>
      'Clear the search to delete a period';

  @override
  String get navCustomers => 'Customers';

  @override
  String get navDue => 'Due for renewal';

  @override
  String get customerName => 'Name';

  @override
  String get customerPhone => 'Phone (optional)';

  @override
  String get notesLabel => 'Notes';

  @override
  String get addCustomer => 'Add customer';

  @override
  String get editCustomer => 'Edit customer';

  @override
  String get newCustomer => 'New customer';

  @override
  String get searchCustomersHint => 'Search by name or phone';

  @override
  String get noCustomers => 'No customers yet';

  @override
  String get deactivate => 'Deactivate';

  @override
  String get reactivate => 'Reactivate';

  @override
  String get deactivateCustomerTitle => 'Deactivate customer?';

  @override
  String deactivateCustomerMessage(String name) {
    return '\"$name\" will no longer appear in the search or in the due list. Their invoices and accounts are kept, and you can reactivate them at any time.';
  }

  @override
  String get customerNotFound => 'This customer is no longer there';

  @override
  String get callCustomer => 'Call';

  @override
  String get whatsAppCustomer => 'WhatsApp';

  @override
  String get cannotDial => 'Could not open the phone dialer';

  @override
  String get whatsAppChatNotInstalled =>
      'WhatsApp is not installed on this phone';

  @override
  String get whatsAppChatFailed => 'Could not open the WhatsApp chat';

  @override
  String get accountsTitle => 'Cards & accounts';

  @override
  String get addAccount => 'Add card / account';

  @override
  String get editAccount => 'Edit card / account';

  @override
  String get noAccounts => 'No cards or accounts yet';

  @override
  String accountsCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString cards / accounts',
      one: '1 card / account',
      zero: 'No cards',
    );
    return '$_temp0';
  }

  @override
  String get accountNumberLabel => 'Card / account number';

  @override
  String get accountLabelLabel => 'Type (e.g. internet card, ADSL line)';

  @override
  String get accountProviderLabel => 'Provider';

  @override
  String get accountPackageLabel => 'Default package';

  @override
  String get accountNoPackage => 'None';

  @override
  String get accountRenewalDaysLabel => 'Renewal period (days)';

  @override
  String get accountRenewalDaysHint => 'e.g. 30. Leave empty for no schedule.';

  @override
  String get accountLastRenewalLabel => 'Last renewal';

  @override
  String get accountNextDueLabel => 'Next due date';

  @override
  String get accountNextDueHint =>
      'Last renewal + period. You can also set it by hand.';

  @override
  String get accountNotSet => 'Not set';

  @override
  String get clearDate => 'Clear';

  @override
  String get accountDuplicateTitle => 'Number already registered';

  @override
  String accountDuplicateMessage(String number, String customer) {
    return '$number is already registered with the same provider for: $customer. Save it anyway?';
  }

  @override
  String get saveAnyway => 'Save anyway';

  @override
  String get firstAccountSection => 'First card / account (optional)';

  @override
  String get historyTitle => 'Purchases & renewals';

  @override
  String get noHistory => 'No invoices yet';

  @override
  String get showMore => 'Show more';

  @override
  String get customerInvoiceCount => 'Invoices';

  @override
  String get customerTotalSpent => 'Total';

  @override
  String get customerLastPurchase => 'Last purchase';

  @override
  String historyMoreItems(String count) {
    return '+$count more';
  }

  @override
  String get quickSearchHint => 'Customer, phone or card number';

  @override
  String quickSearchEmpty(String query) {
    return 'No customer or card matches \"$query\"';
  }

  @override
  String get quickSearchPrompt =>
      'Type a name, a phone number or a card / account number';

  @override
  String get renew => 'Renew';

  @override
  String packageLabel(String name) {
    return 'Package: $name';
  }

  @override
  String lastRenewalLabel(String date) {
    return 'Last renewal: $date';
  }

  @override
  String dueOverdueBy(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Overdue by $daysString days',
      one: 'Overdue by 1 day',
    );
    return '$_temp0';
  }

  @override
  String get dueToday => 'Due today';

  @override
  String dueInDays(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Due in $daysString days',
      one: 'Due tomorrow',
    );
    return '$_temp0';
  }

  @override
  String get dueOk => 'OK';

  @override
  String get dueNoDate => 'No due date';

  @override
  String dueSectionOverdue(String count) {
    return 'Overdue ($count)';
  }

  @override
  String dueSectionToday(String count) {
    return 'Due today ($count)';
  }

  @override
  String dueSectionSoon(int days, String count) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Due in the next $daysString days ($count)',
      one: 'Due tomorrow ($count)',
    );
    return '$_temp0';
  }

  @override
  String get dueEmpty => 'Nothing is due for renewal';

  @override
  String dueSeeAll(String count) {
    return 'See all ($count)';
  }

  @override
  String get sendReminder => 'Remind on WhatsApp';

  @override
  String get sectionCustomers => 'Customers & renewals';

  @override
  String get settingDueSoonDays => 'Due-soon window';

  @override
  String get settingDueSoonDaysHint =>
      'Accounts due within this many days are listed under \"Due for renewal\"';

  @override
  String daysCount(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$daysString days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get settingReminderText => 'Renewal reminder message';

  @override
  String get settingReminderTextHint =>
      'Opened in the customer\'s WhatsApp chat from the due list. You can still edit it there before sending.';

  @override
  String get reminderDialogTitle => 'Reminder message';

  @override
  String reminderPlaceholdersHint(String placeholders) {
    return 'These are replaced for each customer: $placeholders';
  }

  @override
  String get reminderResetDefault => 'Use default';

  @override
  String reminderDefaultText(String name, String account, String date) {
    return 'Hello $name, this is a reminder that your subscription ($account) is due for renewal on $date.';
  }

  @override
  String get saleCustomerChip => 'Customer';

  @override
  String get saleCustomerRemove => 'Remove customer';

  @override
  String accountRequiredMessage(String name) {
    return '\"$name\" must be linked to a customer\'s card or account';
  }

  @override
  String get chooseAccount => 'Choose account';

  @override
  String get customerPickerTitle => 'Choose customer';

  @override
  String newCustomerNamed(String text) {
    return 'New customer \"$text\"';
  }

  @override
  String newCustomerWithPhone(String text) {
    return 'New customer with phone $text';
  }

  @override
  String newCustomerWithAccount(String text) {
    return 'New customer with card no. $text';
  }

  @override
  String packageChangedNotice(String name) {
    return 'This renewal sold \"$name\", which is not the account\'s default package.';
  }

  @override
  String get makeDefaultPackage =>
      'Make this the default package for this account';

  @override
  String get defaultPackageUpdated => 'Default package updated';

  @override
  String get renewNewSaleTitle => 'Start a new sale?';

  @override
  String get renewNewSaleMessage =>
      'There are items in the current sale. Starting the renewal will remove them.';

  @override
  String get renewNoPackage =>
      'This account has no default package. Add the item to sell.';

  @override
  String get statsRenewals => 'Renewals';

  @override
  String get statsTopPackages => 'Top packages';

  @override
  String get statsTopCustomers => 'Sales per customer';

  @override
  String statsInvoicesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    return '$_temp0';
  }

  @override
  String get debugSeedCustomers => 'Create test customers';

  @override
  String get debugSeedCustomersHint =>
      'Each with 2 cards / accounts, for testing the quick search and the due list';

  @override
  String debugSeedCustomersDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test customers created',
      one: '1 test customer created',
    );
    return '$_temp0';
  }

  @override
  String get debugSeedingCustomersTitle => 'Creating test customers';

  @override
  String get sectionSecurity => 'Security';

  @override
  String get pinLockTitle => 'PIN lock';

  @override
  String get pinNotSet => 'No PIN set';

  @override
  String get pinIsSet => 'A PIN is set';

  @override
  String get pinSetTitle => 'Choose a PIN';

  @override
  String get pinChangeTitle => 'New PIN';

  @override
  String get pinSetIntro =>
      'The PIN protects card codes and other sensitive actions. Use 4 to 6 digits.';

  @override
  String get pinNeededIntro =>
      'A PIN is needed here and none is set yet. Choose one now: 4 to 6 digits.';

  @override
  String get pinNewLabel => 'PIN';

  @override
  String get pinConfirmLabel => 'Repeat the PIN';

  @override
  String get pinInvalid => 'The PIN must be 4 to 6 digits';

  @override
  String get pinMismatch => 'The two PINs are not the same';

  @override
  String get pinEnterTitle => 'Enter the PIN';

  @override
  String get pinLabel => 'PIN';

  @override
  String pinWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attempts left',
      one: '1 attempt left',
      zero: 'No attempts left',
    );
    return 'Wrong PIN. $_temp0';
  }

  @override
  String pinLocked(String time) {
    return 'Too many wrong attempts. Try again in $time.';
  }

  @override
  String get pinConfirmAction => 'Continue';

  @override
  String get pinForgetWarning =>
      'Next you will get a recovery code: the only way back in if the PIN is forgotten.';

  @override
  String get pinChangeAction => 'Change PIN';

  @override
  String get pinRemoveAction => 'Remove PIN';

  @override
  String get pinRemoveTitle => 'Remove the PIN?';

  @override
  String get pinRemoveMessage =>
      'Without a PIN, whoever holds this phone can choose a new one and then reveal or reprint card codes.';

  @override
  String get pinSaved => 'PIN saved';

  @override
  String get pinRemoved => 'PIN removed';

  @override
  String get pinReasonReprint =>
      'This invoice carries card codes. Printing or sharing it again needs the PIN and is marked as a copy.';

  @override
  String get pinReasonCodes => 'Card codes are protected by the PIN.';

  @override
  String get auditLogTitle => 'Activity log';

  @override
  String get auditLogHint => 'Who did what, when and on which device';

  @override
  String get auditEmpty => 'Nothing was recorded in this period';

  @override
  String get loadMore => 'Show more';

  @override
  String get auditCodeImport => 'Codes loaded';

  @override
  String get auditCodeReveal => 'Code shown on screen';

  @override
  String get auditCodeLookup => 'Search by code';

  @override
  String get auditCodeVoid => 'Code voided';

  @override
  String get auditCodeRestore => 'Code returned to stock';

  @override
  String get auditCodeExport => 'Codes exported';

  @override
  String get auditCodeExpiryChange => 'Expiry date changed';

  @override
  String get auditBatchDelete => 'Batch deleted';

  @override
  String get auditInvoiceReprint => 'Invoice with codes printed again';

  @override
  String get auditPinSet => 'PIN set';

  @override
  String get auditPinChange => 'PIN changed';

  @override
  String get auditPinRemove => 'PIN removed';

  @override
  String auditDetailFound(String count) {
    return '$count found';
  }

  @override
  String auditDetailReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String cardsCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count cards',
      one: '1 card',
    );
    return '$_temp0';
  }

  @override
  String serialLabel(String serial) {
    return 'S/N $serial';
  }

  @override
  String get navCardStock => 'Card stock';

  @override
  String get stockAvailable => 'Available';

  @override
  String get stockSold => 'Sold';

  @override
  String get stockVoid => 'Void';

  @override
  String get stockExpired => 'Expired';

  @override
  String stockCount(String count) {
    return 'In stock: $count';
  }

  @override
  String get stockOut => 'Out of stock';

  @override
  String stockLowWarning(String name, String count) {
    return '$name: only $count left';
  }

  @override
  String stockOutWarning(String name) {
    return '$name: out of stock';
  }

  @override
  String get cardStockEmpty =>
      'No product is sold from code stock yet. Open a card / service product and turn on \"Sold from code stock\".';

  @override
  String get cardStockLookup => 'Find a card by its code';

  @override
  String get expiredCodesTitle => 'Expired codes';

  @override
  String expiredCodesNotice(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$count expired codes are not being sold. Decide what to do with them.',
      one: '1 expired code is not being sold. Decide what to do with it.',
    );
    return '$_temp0';
  }

  @override
  String get expiredEmpty => 'No expired codes';

  @override
  String get batchesTitle => 'Batches';

  @override
  String get batchAdd => 'Load codes';

  @override
  String get batchEmpty => 'No codes loaded yet';

  @override
  String batchCostEach(String amount) {
    return 'Cost $amount each';
  }

  @override
  String batchExpires(String date) {
    return 'Valid until $date';
  }

  @override
  String get batchDelete => 'Delete batch';

  @override
  String get batchDeleteTitle => 'Delete this batch?';

  @override
  String batchDeleteMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Its $count unsold codes will be deleted for good.',
      one: 'Its 1 unsold code will be deleted for good.',
    );
    return '$_temp0';
  }

  @override
  String get batchDeleteBlocked =>
      'This batch has sold codes and cannot be deleted.';

  @override
  String batchDeleted(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count codes deleted',
      one: '1 code deleted',
    );
    return '$_temp0';
  }

  @override
  String get batchShowCodes => 'Show the codes';

  @override
  String get batchChangeExpiry => 'Change expiry date';

  @override
  String get expiryChanged => 'Expiry date changed';

  @override
  String get exportCodes => 'Export unsold codes';

  @override
  String get exportWarning =>
      'The file holds the codes in the clear. Anyone who gets it can use the cards.';

  @override
  String get exportShare => 'Share the file';

  @override
  String get exportSave => 'Save to phone';

  @override
  String exportDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count codes exported',
      one: '1 code exported',
    );
    return '$_temp0';
  }

  @override
  String get exportNothing => 'No unsold codes to export';

  @override
  String get addBatchTitle => 'Load codes';

  @override
  String get loadMethodPaste => 'Paste';

  @override
  String get loadMethodFile => 'File';

  @override
  String get loadMethodScan => 'Scan';

  @override
  String get pasteLabel => 'Codes';

  @override
  String get pasteHint => 'One card per line';

  @override
  String get pickFile => 'Choose a .txt or .csv file';

  @override
  String get fileReadFailed => 'The file could not be read';

  @override
  String get columnsLabel => 'Each line holds';

  @override
  String get columnsCodeOnly => 'Code';

  @override
  String get columnsSerialCode => 'Serial, code';

  @override
  String get columnsCodeSerial => 'Code, serial';

  @override
  String importToAdd(String count) {
    return '$count to add';
  }

  @override
  String importAdded(String count) {
    return '$count added';
  }

  @override
  String importDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicates skipped',
      one: '1 duplicate skipped',
    );
    return '$_temp0';
  }

  @override
  String importEmpty(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count empty lines',
      one: '1 empty line',
    );
    return '$_temp0';
  }

  @override
  String importInvalid(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines without a code',
      one: '1 line without a code',
    );
    return '$_temp0';
  }

  @override
  String get importHeaderSkipped => 'heading line left out';

  @override
  String get batchExpiryLabel => 'Expiry date (optional)';

  @override
  String get noExpiry => 'No expiry';

  @override
  String batchCostLabel(String currency) {
    return 'Cost per card, $currency (optional)';
  }

  @override
  String get saveBatch => 'Save the batch';

  @override
  String get nothingToAdd => 'Nothing new to add';

  @override
  String get scanStart => 'Scan cards with the camera';

  @override
  String get scanTitle => 'Scan cards';

  @override
  String scanCount(String count) {
    return '$count scanned';
  }

  @override
  String get scanDuplicate => 'Already scanned';

  @override
  String get scanHint =>
      'Point the camera at the QR code or barcode on the card';

  @override
  String get scanCameraError =>
      'The camera could not be opened. Allow camera access for Souqi in the phone settings.';

  @override
  String scannedCards(String count) {
    return 'Scanned cards: $count';
  }

  @override
  String get clearScanned => 'Clear';

  @override
  String get codesTitle => 'Card codes';

  @override
  String get codesMaskedNote =>
      'Codes are hidden on screen. They are printed and shared in full.';

  @override
  String get codeStatusAvailable => 'In stock';

  @override
  String get codeStatusSold => 'Sold';

  @override
  String get codeStatusVoid => 'Void';

  @override
  String get codeStatusExpired => 'Expired';

  @override
  String get codeReveal => 'Show the code';

  @override
  String get codeVoid => 'Void';

  @override
  String get codeReturn => 'Return to stock';

  @override
  String get codeRevealedTitle => 'Card code';

  @override
  String get codeUnreadable => 'This code cannot be read on this device.';

  @override
  String get voidCodeTitle => 'Void this code?';

  @override
  String get voidCodeMessage =>
      'The card will count as neither sold nor in stock. This is written to the activity log.';

  @override
  String get returnCodeTitle => 'Return this code to stock?';

  @override
  String get returnCodeMessage =>
      'The card becomes available for sale again. This is written to the activity log.';

  @override
  String get reasonLabel => 'Reason';

  @override
  String get codeVoided => 'Code voided';

  @override
  String get codeReturned => 'Code returned to stock';

  @override
  String get voidExpiredAction => 'Void them';

  @override
  String get voidExpiredTitle => 'Void the expired codes?';

  @override
  String voidExpiredMessage(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count expired codes',
      one: '1 expired code',
    );
    return '$_temp0 of \"$name\" will be voided.';
  }

  @override
  String expiredVoided(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count codes voided',
      one: '1 code voided',
    );
    return '$_temp0';
  }

  @override
  String get batchCodesTitle => 'Codes of the batch';

  @override
  String get lookupTitle => 'Find a card';

  @override
  String get lookupHint => 'Type or paste the full code';

  @override
  String get lookupAction => 'Search';

  @override
  String get lookupNotFound => 'No card with this code';

  @override
  String lookupSoldOn(String date) {
    return 'Sold on $date';
  }

  @override
  String lookupCustomer(String name) {
    return 'Customer: $name';
  }

  @override
  String lookupAccount(String number) {
    return 'Account: $number';
  }

  @override
  String get lookupOpenInvoice => 'Open the invoice';

  @override
  String get lookupInvoiceDeleted =>
      'The invoice itself was deleted from the archive';

  @override
  String codeStockOnly(String count) {
    return 'Only $count in stock';
  }

  @override
  String codeStockShort(String name, String wanted, String available) {
    return '\"$name\": $wanted wanted, $available in stock';
  }

  @override
  String get codeStockUnreadable =>
      'The card codes cannot be read on this device, so nothing was sold.';

  @override
  String codeStockWholeCards(String name) {
    return '\"$name\" is sold in whole cards';
  }

  @override
  String get soldFromCodeStock => 'Sold from code stock';

  @override
  String get soldFromCodeStockHint =>
      'Each sale takes a card code from the loaded stock and prints it on the invoice';

  @override
  String get lowStockThresholdLabel => 'Warn when stock falls to';

  @override
  String get lowStockThresholdHint => 'Empty = no warning';

  @override
  String get manageStock => 'Card stock of this product';

  @override
  String get sectionCardCodes => 'Card codes';

  @override
  String get printCodeQrLabel => 'Print a QR code of each card code';

  @override
  String get codesSeparateSlipsLabel => 'Print each card on a separate slip';

  @override
  String get codesSeparateSlipsHint =>
      'The printer feeds (and cuts) between slips. A shared image or PDF always holds everything.';

  @override
  String get invoiceSerialLabel => 'S/N';

  @override
  String invoiceExpiryLabel(String date) {
    return 'Valid until $date';
  }

  @override
  String get invoiceCodeUnreadable => 'Code unavailable on this device';

  @override
  String get statsCardsSold => 'Cards sold';

  @override
  String statsCardsProfit(String amount) {
    return 'Profit $amount';
  }

  @override
  String statsCardsProfitPartial(String amount, String count) {
    return 'Profit $amount (on the $count with a known cost)';
  }

  @override
  String get debugSeedCards => 'Create test card codes';

  @override
  String get debugSeedCardsHint =>
      'Two card products with made-up codes, one batch near expiry, for testing card sales';

  @override
  String debugSeedCardsDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test codes created',
      one: '1 test code created',
    );
    return '$_temp0';
  }

  @override
  String get batchSaveFailed =>
      'The batch could not be saved. Nothing was added.';

  @override
  String get importPreviewTitle => 'Preview (first 5)';

  @override
  String get recoveryCodeTitle => 'Recovery code';

  @override
  String get recoveryCodeIntro =>
      'If the PIN is ever forgotten, this code is the only way to choose a new one. It is shown once, now. Print it or save it, and keep it away from this phone.';

  @override
  String get recoveryCodeSaved => 'I saved it';

  @override
  String get recoveryPrint => 'Print';

  @override
  String get recoveryShare => 'Share';

  @override
  String get recoverySlipTitle => 'PIN recovery code';

  @override
  String get recoverySlipHint =>
      'Keep this safe. With this code the PIN can be reset.';

  @override
  String get pinForgot => 'Forgot PIN?';

  @override
  String get recoveryEnterTitle => 'Reset the PIN';

  @override
  String get recoveryEnterIntro =>
      'Enter the recovery code you were given when the PIN was chosen.';

  @override
  String get recoveryEnterIntroSigned =>
      'Enter the recovery code you were given when the PIN was chosen, or a reset code from the developer.';

  @override
  String get recoveryInvalid => 'A recovery code has 12 letters and digits';

  @override
  String recoveryWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attempts left',
      one: '1 attempt left',
      zero: 'No attempts left',
    );
    return 'Wrong recovery code. $_temp0';
  }

  @override
  String get recoveryRefused => 'This code is not valid';

  @override
  String get auditPinRecover => 'PIN reset with the recovery code';

  @override
  String get auditPinResetSigned => 'PIN reset with a developer code';

  @override
  String get recoveryMissingTitle => 'This PIN has no recovery code';

  @override
  String get recoveryMissingMessage =>
      'If the PIN is forgotten there will be no way back in.';

  @override
  String get recoveryCreateNow => 'Create a recovery code now';

  @override
  String get recoveryCreateArmed =>
      'Enter the PIN. The recovery code is shown next.';

  @override
  String get auditRecoveryCodeCreate => 'Recovery code created';

  @override
  String get debtsTitle => 'Debts';

  @override
  String get debtorsTitle => 'Debtors';

  @override
  String get accountTab => 'Account';

  @override
  String get customerDetailsTab => 'Details';

  @override
  String get balanceLabel => 'Balance';

  @override
  String balanceOwes(String amount) {
    return 'Owes $amount';
  }

  @override
  String balanceCredit(String amount) {
    return 'Credit $amount';
  }

  @override
  String get balanceSettled => 'No balance';

  @override
  String get creditLimitLabel => 'Credit limit';

  @override
  String get lastPaymentLabel => 'Last payment';

  @override
  String get neverPaid => 'No payment yet';

  @override
  String get overdueBadge => 'Overdue';

  @override
  String overdueAmount(String amount) {
    return 'Overdue: $amount';
  }

  @override
  String oldestDebtAge(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return 'Oldest debt: $_temp0';
  }

  @override
  String get oldestDebtToday => 'Oldest debt: today';

  @override
  String get overLimitBadge => 'Over limit';

  @override
  String get recordPayment => 'Record payment';

  @override
  String get addDebt => 'Add debt';

  @override
  String get openingBalance => 'Opening balance';

  @override
  String get adjustment => 'Adjustment';

  @override
  String get accountStatement => 'Account statement';

  @override
  String get sendDebtReminder => 'Remind on WhatsApp';

  @override
  String get debtReminderNoPhone => 'This customer has no phone number';

  @override
  String entryInvoice(String no) {
    return 'Invoice $no';
  }

  @override
  String entryReceipt(String no) {
    return 'Receipt $no';
  }

  @override
  String get entryPayment => 'Payment';

  @override
  String get entryManualDebt => 'Debt';

  @override
  String entryReversalOf(String what) {
    return 'Reversal: $what';
  }

  @override
  String get entryReversed => 'Reversed';

  @override
  String get ledgerEmpty => 'No entries yet';

  @override
  String get ledgerNoMatch => 'No entries match the filter';

  @override
  String get ledgerDebit => 'Debit';

  @override
  String get ledgerCredit => 'Credit';

  @override
  String get dateLabel => 'Date';

  @override
  String get descriptionLabel => 'Description';

  @override
  String get typeFilterDebts => 'Debts';

  @override
  String get typeFilterPayments => 'Payments';

  @override
  String get typeFilterOther => 'Other';

  @override
  String invoiceDeletedNote(String no) {
    return 'Invoice $no was deleted from the archive. The debt stays in the account.';
  }

  @override
  String get openInvoice => 'Open invoice';

  @override
  String get viewReceipt => 'Receipt';

  @override
  String get reverseEntry => 'Reverse entry';

  @override
  String get reverseTitle => 'Reverse this entry?';

  @override
  String get reverseMessage =>
      'The entry stays in the ledger, struck through, and a reversal entry cancels it. This cannot be undone.';

  @override
  String get reasonRequired => 'Enter the reason';

  @override
  String get pinReasonReverse => 'Enter the PIN to reverse a ledger entry.';

  @override
  String get pinReasonAdjustment => 'Enter the PIN to adjust a balance.';

  @override
  String get pinReasonCreditLimit =>
      'Enter the PIN to sell over the credit limit.';

  @override
  String get pinReasonDebtAccess => 'Enter the PIN to open the debts.';

  @override
  String get entryReversedSnack => 'Entry reversed';

  @override
  String dueOnLabel(String date) {
    return 'Due $date';
  }

  @override
  String get paymentMethodLabel => 'Payment method';

  @override
  String get methodCash => 'Cash';

  @override
  String get methodTransfer => 'Transfer';

  @override
  String get methodOther => 'Other';

  @override
  String get amountLabel => 'Amount';

  @override
  String get amountInvalid => 'Enter an amount greater than zero';

  @override
  String get payFullBalance => 'Pay full balance';

  @override
  String get paymentCurrencyLabel => 'Currency';

  @override
  String paymentRateLabel(String base, String code) {
    return 'Rate: $base per 1 $code';
  }

  @override
  String paymentCountsAs(String amount) {
    return 'Counts as $amount';
  }

  @override
  String paymentOverBalance(String amount) {
    return 'More than the balance: the customer will have a credit of $amount.';
  }

  @override
  String get noteOptional => 'Note (optional)';

  @override
  String get receiptTitle => 'Payment receipt';

  @override
  String receiptNoLabel(String no) {
    return 'Receipt no. $no';
  }

  @override
  String get receiptReceivedFrom => 'Received from';

  @override
  String get receiptAmountLabel => 'Amount paid';

  @override
  String get receiptPaidAs => 'Received as';

  @override
  String get receiptMethodLabel => 'Method';

  @override
  String get receiptNoteLabel => 'Note';

  @override
  String get receiptReversedMark => 'CANCELLED';

  @override
  String get previousBalanceLabel => 'Previous balance';

  @override
  String get newBalanceLabel => 'New balance';

  @override
  String get paperOwes => 'owes';

  @override
  String get paperCredit => 'credit';

  @override
  String get statementOpening => 'Balance brought forward';

  @override
  String get statementClosing => 'Closing balance';

  @override
  String get statementTotalDebits => 'Total debits';

  @override
  String get statementTotalCredits => 'Total credits';

  @override
  String get statementNoEntries => 'No entries in this period';

  @override
  String get statementWholeAccount => 'Whole account';

  @override
  String get statementLast30 => 'Last 30 days';

  @override
  String statementUntil(String date) {
    return 'Until $date';
  }

  @override
  String get debtorsTotalOutstanding => 'Total outstanding';

  @override
  String debtorsOwingCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count customers owe',
      one: '1 customer owes',
    );
    return '$_temp0';
  }

  @override
  String debtorsCreditTotal(String amount) {
    return 'We owe customers: $amount';
  }

  @override
  String get agingTitle => 'Debts by age';

  @override
  String get aging0to30 => '0–30 days';

  @override
  String get aging31to60 => '31–60 days';

  @override
  String get aging61to90 => '61–90 days';

  @override
  String get agingOver90 => 'Over 90 days';

  @override
  String get sortLabel => 'Sort';

  @override
  String get sortByAmount => 'Largest amount';

  @override
  String get sortByOldest => 'Oldest debt';

  @override
  String get sortByLastPayment => 'Longest since a payment';

  @override
  String get filterOverdue => 'Overdue';

  @override
  String get filterOverLimit => 'Over limit';

  @override
  String get filterCreditBalances => 'Credit balances';

  @override
  String get debtorsEmpty => 'Nobody owes anything';

  @override
  String get debtorsNoMatch => 'No matching customers';

  @override
  String lastPaymentOn(String date) {
    return 'Last payment $date';
  }

  @override
  String get paymentSheetTitle => 'Payment';

  @override
  String get payFull => 'Paid in full';

  @override
  String get payPartial => 'Partial';

  @override
  String get payCredit => 'On credit';

  @override
  String get amountPaidLabel => 'Amount paid';

  @override
  String remainingAsDebt(String amount) {
    return 'Goes on the account: $amount';
  }

  @override
  String get cashReceivedLabel => 'Cash received (optional)';

  @override
  String changeDue(String amount) {
    return 'Change to give back: $amount';
  }

  @override
  String get cashShort => 'Less than the amount to pay';

  @override
  String get customerRequiredForDebt => 'Choose a customer to sell on credit';

  @override
  String get chooseCustomer => 'Choose customer';

  @override
  String get changeCustomer => 'Change';

  @override
  String useCreditBalance(String amount) {
    return 'Use credit balance ($amount)';
  }

  @override
  String toPayNow(String amount) {
    return 'To pay now: $amount';
  }

  @override
  String get dueDateLabel => 'Due date';

  @override
  String get creditLimitWarningTitle => 'Over the credit limit';

  @override
  String creditLimitWarning(
    String balance,
    String sale,
    String newBalance,
    String limit,
  ) {
    return 'Balance $balance + this sale $sale = $newBalance. The limit is $limit.';
  }

  @override
  String get overrideAndSave => 'Override and save';

  @override
  String get creditLimitConfirmTitle => 'Sell over the limit?';

  @override
  String get creditLimitBlocked =>
      'This sale would take the customer over their credit limit.';

  @override
  String get partialInvalid => 'Enter an amount smaller than the amount to pay';

  @override
  String salePaidLine(String paid, String remaining) {
    return 'Paid $paid · on account $remaining';
  }

  @override
  String get invoicePaidLabel => 'Paid';

  @override
  String get invoiceFromCreditLabel => 'From credit balance';

  @override
  String get invoiceRemainingLabel => 'Remaining (debt)';

  @override
  String get debtLinesSection => 'Debt lines';

  @override
  String get debtLinesHint =>
      'Paid and remaining are printed only on a sale that was not paid in full; the balances only when the invoice has a customer.';

  @override
  String get showPaidAmount => 'Amount paid';

  @override
  String get showRemainingAmount => 'Remaining (debt) amount';

  @override
  String get showPreviousBalance => 'Customer\'s previous balance';

  @override
  String get showNewBalance => 'Customer\'s new balance';

  @override
  String get debtSettingsSection => 'Debts';

  @override
  String get defaultDueDaysLabel => 'Days to pay';

  @override
  String get defaultDueDaysHint =>
      'A new debt counts as overdue after this many days, unless the customer has their own.';

  @override
  String get debtRequirePinTitle => 'PIN to open debts';

  @override
  String get debtRequirePinSubtitle =>
      'Ask for the PIN before the debtors list and a customer\'s account. Selling on credit never asks.';

  @override
  String get debtReminderTitle => 'Debt reminder message';

  @override
  String get debtReminderHint =>
      'The text WhatsApp opens with when you remind a customer of their balance';

  @override
  String debtReminderDefaultText(
    String name,
    String shop,
    String balance,
    String lastPayment,
  ) {
    return 'Hello $name, a reminder from $shop: your balance is $balance. Last payment: $lastPayment. Thank you.';
  }

  @override
  String get customerCreditLimitLabel => 'Credit limit (optional)';

  @override
  String get customerDueDaysLabel => 'Days to pay (optional)';

  @override
  String customerDueDaysHint(String days) {
    return 'Empty = the shop\'s default ($days)';
  }

  @override
  String deactivateWithBalanceMessage(String name, String balance) {
    return '\"$name\" has an open balance: $balance. Deactivating hides them from the search; the balance stays in the debtors list.';
  }

  @override
  String deleteCarriesDebt(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$count of these invoices carry debts. The debts are not deleted: they stay in the customers\' accounts.',
      one: '1 of these invoices carries a debt. The debt is not deleted: it stays in the customer\'s account.',
    );
    return '$_temp0';
  }

  @override
  String get deleteInvoiceCarriesDebt =>
      'This invoice carries a debt. The debt is not deleted: it stays in the customer\'s account.';

  @override
  String get statsOutstandingNow => 'Outstanding now';

  @override
  String get statsNewDebt => 'New debt';

  @override
  String get statsCollected => 'Collected';

  @override
  String get statsCollectionRate => 'Collection rate';

  @override
  String get statsTopDebtors => 'Top debtors';

  @override
  String homeDebtsOverdue(String count) {
    return '$count overdue';
  }

  @override
  String get homeDebtsNoOverdue => 'Nobody overdue';

  @override
  String get debtLockedMessage => 'Debts are protected by the PIN.';

  @override
  String get unlock => 'Unlock';

  @override
  String get openingBalancesTitle => 'Opening balances';

  @override
  String get openingBalancesIntro =>
      'Moving from a paper notebook: enter what each customer owes, one after another.';

  @override
  String openingExistingBalance(String balance) {
    return 'Existing customer · $balance';
  }

  @override
  String get openingOwesToggle => 'Owes the shop';

  @override
  String get openingCreditToggle => 'Shop owes them';

  @override
  String get openingDateLabel => 'Date (optional)';

  @override
  String get openingAddedNew => 'New customer';

  @override
  String get openingAddedExisting => 'Existing customer';

  @override
  String openingSessionTotal(String count) {
    return '$count entered';
  }

  @override
  String get openingNameRequired => 'Enter the customer\'s name';

  @override
  String openingPickedCustomer(String name) {
    return 'Adding to $name';
  }

  @override
  String get manualDebtNoteHint => 'What is it for? (optional)';

  @override
  String get adjustmentIncrease => 'Increase the debt';

  @override
  String get adjustmentDecrease => 'Decrease the debt';

  @override
  String get entrySaved => 'Saved';

  @override
  String get auditDebtReversal => 'Ledger entry reversed';

  @override
  String get auditDebtAdjustment => 'Balance adjusted';

  @override
  String get auditCreditLimitOverride => 'Credit limit overridden';

  @override
  String get seedDebtsTitle => 'Seed debt ledger (debug)';

  @override
  String get seedDebtsSubtitle =>
      '5,000 customers and 200,000 ledger entries, to try the debtors list at full size';

  @override
  String seedingDebts(String done, String total) {
    return 'Writing ledger entries: $done / $total';
  }

  @override
  String get pinAutoLockTitle => 'Lock again after';

  @override
  String get pinAutoLockHint =>
      'What the PIN opens — the debts, the activity log, card codes — locks again after this long without a touch, and at once when you leave the app.';

  @override
  String minutesCount(int minutes) {
    final intl.NumberFormat minutesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutesString minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String get saleCreditButton => 'Credit / Partial';

  @override
  String get settingCashReceived => 'Cash received field';

  @override
  String get settingCashReceivedHint =>
      'Show a small \"cash received\" field under the total that works out the change to give back';

  @override
  String get cashReceivedTitle => 'Cash received';

  @override
  String cashReceivedValue(String amount) {
    return 'Received $amount';
  }

  @override
  String changeShort(String amount) {
    return 'Change $amount';
  }

  @override
  String get cashReceivedClear => 'Clear';

  @override
  String get printerLanguageLabel => 'Printer language';

  @override
  String get printerLanguageReceipt => 'Receipt (ESC/POS)';

  @override
  String get printerLanguageReceiptHint => 'Receipt printers — most printers';

  @override
  String get printerLanguageTspl => 'Label (TSPL)';

  @override
  String get printerLanguageTsplHint =>
      'Label printers, or a dual printer left in label mode';

  @override
  String get printerLanguageHint =>
      'Not sure? Keep Receipt. If nothing prints, try both in Printer diagnostics.';

  @override
  String get cutPaperTsplHint => 'Not sent in label mode (TSPL)';

  @override
  String get printerDiagnosticsTitle => 'Printer diagnostics';

  @override
  String get printerDiagnosticsSubtitle =>
      'Nothing prints, or it prints garbage? Find the settings that work.';

  @override
  String get diagLanguageSection =>
      'Which language does the printer understand?';

  @override
  String get diagLanguageIntro =>
      'Print both tests. The one that comes out readable is the printer\'s language.';

  @override
  String get testReceiptMode => 'Test receipt mode (ESC/POS)';

  @override
  String get testLabelMode => 'Test label mode (TSPL)';

  @override
  String get diagLanguageHint =>
      'If only the label test prints, choose Label (TSPL), or switch the printer to receipt mode (see its manual).';

  @override
  String get diagDidItPrint => 'Did this test print?';

  @override
  String get diagPrintedUseThis => 'Printed — use this';

  @override
  String get diagDidNotPrint => 'Did not print';

  @override
  String get diagWorks => 'This one printed';

  @override
  String get diagWorksInUse => 'This one printed — in use';

  @override
  String get diagNotPrinted => 'This one did not print';

  @override
  String get diagImageModeSection => 'Image mode (ESC/POS)';

  @override
  String get diagImageModeHint =>
      'For a receipt printer that connects but prints nothing or garbage: test each mode and keep the one that prints.';

  @override
  String imageModeDefault(String mode) {
    return '$mode (default)';
  }

  @override
  String imageModeEscStar(String mode) {
    return '$mode (24-dot, line by line)';
  }

  @override
  String testImageMode(String mode) {
    return 'Test $mode';
  }

  @override
  String get diagCompatSection => 'Compatibility';

  @override
  String get diagChunkSizeLabel => 'Chunk size (bytes)';

  @override
  String get diagChunkDelayLabel => 'Delay between chunks (ms)';

  @override
  String get diagCompatHint =>
      'If long receipts stop halfway or lose lines, try smaller chunks and a longer delay.';

  @override
  String get tsplOneIsBlackLabel => 'Swap black and white (label mode)';

  @override
  String get tsplOneIsBlackHint =>
      'Turn on if the label test prints white text on a black background.';

  @override
  String widthTooWideWarning(String dots, String paper, String head) {
    return 'The image is $dots dots wide, but the print head for $paper mm paper is usually $head dots. A wider image is cut off or prints garbage.';
  }

  @override
  String widthUseHead(String head) {
    return 'Use $head dots';
  }

  @override
  String get printerTestSlipTitle => 'Print test';

  @override
  String get diagCalibrationSection => 'Position on the paper';

  @override
  String get diagCalibrationHint =>
      'Print the calibration test: a frame with a ruler along the top, LEFT at one end and RIGHT at the other. Both ends of the frame must be on the paper. If one side is cut off, move the print away from it with the arrows. If it is still cut off, make it narrower with −. Each tap prints the test again.';

  @override
  String get calibrationTest => 'Calibration test';

  @override
  String horizontalOffsetValue(String offset) {
    return 'Horizontal offset: $offset dots';
  }

  @override
  String printableWidthValue(String dots) {
    return 'Printable width: $dots dots';
  }

  @override
  String get calibrationShiftLeft => 'Move the print left';

  @override
  String get calibrationShiftRight => 'Move the print right';

  @override
  String get calibrationNarrower => 'Narrower';

  @override
  String get calibrationWider => 'Wider';

  @override
  String get calibrationReceiptNote =>
      'In receipt mode (ESC/POS) the print can only be moved to the right: an offset below 0 changes nothing.';

  @override
  String printerCalibrationInfo(String dots, String offset) {
    return 'Width $dots dots · offset $offset';
  }

  @override
  String get reportTitle => 'Debt report';

  @override
  String get reportSheetSummary => 'Summary';

  @override
  String get reportSheetDebtors => 'Debtors';

  @override
  String get reportSheetMovements => 'Today\'s movements';

  @override
  String get reportSheetBalances => 'All balances';

  @override
  String get reportGeneratedAt => 'Generated';

  @override
  String get reportShop => 'Shop';

  @override
  String get reportCurrency => 'Currency';

  @override
  String get reportTotalOutstanding => 'Total outstanding';

  @override
  String get reportDebtorsCount => 'Number of debtors';

  @override
  String get reportOverdueCount => 'Overdue debtors';

  @override
  String get reportCreditBalances => 'Credit balances (owed to customers)';

  @override
  String get reportAgingHeading => 'Age of the unpaid debt';

  @override
  String get reportCollectedToday => 'Collected today';

  @override
  String get reportNewDebtToday => 'New debt today';

  @override
  String get reportColCustomer => 'Customer';

  @override
  String get reportColPhone => 'Phone';

  @override
  String get reportColBalance => 'Balance';

  @override
  String get reportColOldestUnpaid => 'Oldest unpaid';

  @override
  String get reportColOverdue => 'Overdue';

  @override
  String get reportColTime => 'Written at';

  @override
  String get reportColDate => 'Date';

  @override
  String get reportColEntry => 'Entry';

  @override
  String get reportColDebit => 'Debit (owes more)';

  @override
  String get reportColCredit => 'Credit (owes less)';

  @override
  String get reportColReceiptNo => 'Receipt no.';

  @override
  String get reportColInvoiceNo => 'Invoice no.';

  @override
  String get reportColMethod => 'Method';

  @override
  String get reportColNote => 'Note';

  @override
  String get reportColStatus => 'Status';

  @override
  String get reportColActive => 'Active';

  @override
  String get reportYes => 'Yes';

  @override
  String get reportNo => 'No';

  @override
  String get reportReversed => 'Reversed';

  @override
  String get reportStatusOwes => 'Owes';

  @override
  String get reportStatusCredit => 'Credit';

  @override
  String get reportStatusSettled => 'Settled';

  @override
  String get reportNoDebtors => 'No customer owes anything.';

  @override
  String reportPageOf(String page, String pages) {
    return 'Page $page of $pages';
  }

  @override
  String get debtReportTitle => 'Daily debt report';

  @override
  String get debtReportIntro =>
      'Every day Souqi saves a file of all debts by itself — on this phone or in a folder you choose. Nothing is ever sent from the app.';

  @override
  String get debtReportOff => 'Off';

  @override
  String get debtReportTimeLabel => 'Time of day';

  @override
  String get debtReportTimeHint =>
      'Around this time: battery saving can delay it.';

  @override
  String get debtReportFormatsLabel => 'Formats';

  @override
  String get debtReportFormatXlsx => 'Excel (.xlsx)';

  @override
  String get debtReportFormatPdf => 'PDF';

  @override
  String get debtReportFormatNeedOne => 'Keep at least one format.';

  @override
  String get debtReportFolderLabel => 'Destination folder';

  @override
  String get debtReportFolderDownloads =>
      'Download/Souqi/Reports (on this phone)';

  @override
  String get debtReportFolderWhy =>
      'Choose a folder on an SD card, a USB drive or a cloud app (e.g. Google Drive): that is what keeps the debts safe if the phone breaks or is lost.';

  @override
  String get debtReportFolderOnPhone =>
      'This stays on the phone: if the phone breaks or is lost, the reports go with it.';

  @override
  String get debtReportFolderKindPhone => 'On this phone';

  @override
  String get debtReportFolderKindRemovable => 'SD card / USB drive';

  @override
  String get debtReportFolderKindCloud => 'Cloud app';

  @override
  String get debtReportChooseFolder => 'Choose folder';

  @override
  String get debtReportUseDownloads => 'Use Downloads';

  @override
  String get debtReportFolderChanged => 'Folder changed';

  @override
  String get debtReportKeepLabel => 'Keep reports of';

  @override
  String get debtReportKeepHint =>
      'The reports of the last days that have one stay; older ones are deleted from the folder. Only Souqi\'s own report files are ever deleted.';

  @override
  String get debtReportNotifyLabel => 'Notify me when ready';

  @override
  String get debtReportNotifyHint =>
      'A notification with Share and Open folder.';

  @override
  String get debtReportNotificationsBlocked =>
      'Notifications are turned off for Souqi in the phone\'s settings.';

  @override
  String get debtReportAllowNotifications => 'Allow';

  @override
  String get debtReportBatteryTitle => 'Battery saving may delay the report';

  @override
  String get debtReportBatteryHint =>
      'To save battery, Android can hold work back for hours. Exempting Souqi lets the report be made close to its time. Souqi does nothing else in the background.';

  @override
  String get debtReportBatteryButton => 'Exempt Souqi';

  @override
  String get debtReportBatteryOk =>
      'Souqi is exempt from battery optimization.';

  @override
  String get debtReportBatteryLater => 'Not now';

  @override
  String get debtReportRunNow => 'Create report now';

  @override
  String get debtReportRunning => 'Creating the report…';

  @override
  String get debtReportBusy => 'A report is already being made.';

  @override
  String debtReportRunDone(String location) {
    return 'Report saved to $location';
  }

  @override
  String debtReportRunFallback(String location) {
    return 'The folder is not available — saved to $location instead';
  }

  @override
  String debtReportRunFailed(String reason) {
    return 'The report could not be saved: $reason';
  }

  @override
  String debtReportLastOk(String when) {
    return 'Last report: $when ✓';
  }

  @override
  String debtReportLastFallback(String when) {
    return 'Last report: $when — saved to Downloads (folder not available)';
  }

  @override
  String debtReportLastFailed(String reason) {
    return 'Failed: $reason';
  }

  @override
  String get debtReportNever => 'No report yet';

  @override
  String debtReportNext(String when) {
    return 'Next report: $when';
  }

  @override
  String debtReportToday(String time) {
    return 'today $time';
  }

  @override
  String debtReportYesterday(String time) {
    return 'yesterday $time';
  }

  @override
  String debtReportTomorrow(String time) {
    return 'tomorrow $time';
  }

  @override
  String get debtReportProblemFolder => 'folder not available';

  @override
  String get debtReportProblemWrite => 'the file could not be written';

  @override
  String get debtReportProblemUnknown => 'unexpected error';

  @override
  String get debtReportShare => 'Share';

  @override
  String get debtReportOpenFolder => 'Open folder';

  @override
  String get debtReportFilesGone =>
      'The report files are no longer on this phone. Create the report again.';

  @override
  String get debtReportFolderCannotOpen =>
      'No app on this phone can open the folder.';

  @override
  String get debtReportFolderPickFailed =>
      'The folder picker could not be opened.';

  @override
  String get pinReasonDebtReport =>
      'The report holds customers\' names, phones and balances. Enter the PIN.';

  @override
  String get auditDebtReportOn => 'Daily debt report turned on';

  @override
  String get auditDebtReportOff => 'Daily debt report turned off';

  @override
  String get auditDebtReportFolder => 'Debt report folder changed';

  @override
  String auditDetailFolder(String name) {
    return 'Folder: $name';
  }

  @override
  String get debtReportChannelName => 'Debt reports';

  @override
  String get debtReportNoticeReady => 'Debt report ready';

  @override
  String debtReportNoticeReadyText(int count, String amount) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString debtors, $amount outstanding',
      one: '1 debtor, $amount outstanding',
      zero: 'No customer owes anything',
    );
    return '$_temp0';
  }

  @override
  String get debtReportNoticeFallback => 'Debt report saved to Downloads';

  @override
  String debtReportNoticeFallbackText(String location) {
    return 'The chosen folder is not available (its permission was removed, or the SD card or USB drive is not there). The report was saved to $location instead. Choose the folder again in Settings → Debts → Daily debt report.';
  }

  @override
  String get debtReportNoticeFailed => 'Debt report failed';

  @override
  String debtReportNoticeFailedText(String reason) {
    return '$reason. Open Settings → Debts → Daily debt report to try again.';
  }

  @override
  String get auditPriceBulkChange => 'Prices changed in bulk';

  @override
  String get auditPriceBulkUndo => 'Bulk price change undone';

  @override
  String get auditBackupCreate => 'Backup created';

  @override
  String get auditBackupRestore => 'Backup restored';

  @override
  String get auditBackupAutoOn => 'Daily backup turned on';

  @override
  String get auditBackupAutoOff => 'Daily backup turned off';

  @override
  String get auditBackupPasswordChange => 'Daily backup password changed';

  @override
  String auditDetailProducts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return '$_temp0';
  }

  @override
  String auditDetailSkipped(String count) {
    return '$count left alone';
  }

  @override
  String auditDetailBackupDate(String date) {
    return 'Backup of $date';
  }

  @override
  String auditDetailInvoices(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    return '$_temp0';
  }

  @override
  String get productBarcode => 'Barcode (optional)';

  @override
  String get productBarcodeHint =>
      'Type it, scan it with the camera, or use a barcode scanner';

  @override
  String get productBarcodeTaken => 'Another product already has this barcode';

  @override
  String get scanBarcodeTitle => 'Scan barcode';

  @override
  String get scanBarcodeHint => 'Hold the barcode in front of the camera';

  @override
  String get newProductWithBarcode => 'New product with this barcode';

  @override
  String barcodeUnknown(String code) {
    return 'No product has the barcode $code. What is it called?';
  }

  @override
  String get bulkTitle => 'Change prices';

  @override
  String get bulkWhich => 'Which products';

  @override
  String get bulkScopeAll => 'All products';

  @override
  String get bulkScopeCurrency => 'Products priced in one currency';

  @override
  String get bulkScopeSelected => 'Products I choose';

  @override
  String bulkChosen(String count) {
    return '$count chosen';
  }

  @override
  String get bulkChooseFirst => 'Choose the products first';

  @override
  String get bulkSelectAllShown => 'Tick all shown';

  @override
  String get bulkSelectNone => 'Untick all';

  @override
  String get bulkRaise => 'Raise';

  @override
  String get bulkLower => 'Lower';

  @override
  String get bulkPercentLabel => 'By how much (percent)';

  @override
  String get bulkPercentInvalid =>
      'Enter a percentage, e.g. 10 or 7.5 (lowering: less than 100)';

  @override
  String get bulkRounding => 'Round the new prices';

  @override
  String get bulkRoundNone => 'No rounding';

  @override
  String bulkRoundNearest(String step) {
    return 'To the nearest $step';
  }

  @override
  String get bulkRoundingHint =>
      'In the smallest unit of each product\'s own currency: for SYP, to the nearest 500 pounds; for USD, to the nearest 500 cents (5.00).';

  @override
  String get bulkPreview => 'Preview';

  @override
  String bulkPreviewCount(String changing, String total) {
    return 'Prices that change: $changing of $total';
  }

  @override
  String bulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'Apply to $_temp0';
  }

  @override
  String bulkApplied(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'New prices saved for $_temp0';
  }

  @override
  String get bulkFailed =>
      'The prices could not be changed. Nothing was changed.';

  @override
  String get bulkUndo => 'Undo';

  @override
  String bulkLast(int n, String percent, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'Last change: $percent on $_temp0';
  }

  @override
  String bulkUndone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'The old prices are back for $_temp0';
  }

  @override
  String bulkUndoneSkipped(int n, String restored, String skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$restored products',
      one: '1 product',
    );
    return 'The old prices are back for $_temp0. Changed again since and left as they are: $skipped';
  }

  @override
  String get pinReasonBulkPrice =>
      'Enter the PIN to change many prices at once.';

  @override
  String get pinReasonBackup =>
      'Enter the PIN to back up or change the backup settings.';

  @override
  String get pinReasonBackupPassword =>
      'Enter the PIN to change the daily backup password.';

  @override
  String get pinReasonRestore =>
      'Enter the PIN to replace all data with the backup.';

  @override
  String get backupSection => 'Backup';

  @override
  String get backupTitle => 'Backup & restore';

  @override
  String get backupNever => 'No backup yet';

  @override
  String backupLast(String when) {
    return 'Last backup: $when';
  }

  @override
  String get backupReminderNever => 'This shop has never been backed up';

  @override
  String get backupReminderOld => 'No backup in the last 7 days';

  @override
  String get backupReminderHint =>
      'If the phone is lost, broken or reset, everything in it is gone. Make a backup and keep it off the phone.';

  @override
  String get backupCreateSection => 'Make a backup';

  @override
  String get backupCreateHint =>
      'One .souqi file with everything: invoices, products, customers, debts, card codes, settings and the logo. The whole file is encrypted and opens only with the backup password.';

  @override
  String get backupCreateButton => 'Create backup';

  @override
  String get backupCreateTitle => 'Backup password';

  @override
  String get backupCreateIntro =>
      'Choose a password for this backup. It is needed to restore it, on this phone or another one.';

  @override
  String get backupPasswordLabel => 'Backup password';

  @override
  String get backupPasswordAgain => 'The same password again';

  @override
  String backupPasswordMin(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'At least $count characters',
      one: 'At least 1 character',
    );
    return '$_temp0';
  }

  @override
  String backupPasswordTooShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The password needs at least $count characters',
      one: 'The password needs at least 1 character',
    );
    return '$_temp0';
  }

  @override
  String get backupPasswordMismatch => 'The two passwords are not the same';

  @override
  String get backupPasswordWarning =>
      'If you forget this password, NOTHING in the backup can ever be restored — nobody can recover it. Write it down and keep it away from the phone.';

  @override
  String get backupPasswordShow => 'Show the password';

  @override
  String get backupPasswordHide => 'Hide the password';

  @override
  String get backupPasswordOk => 'Continue';

  @override
  String get backupWhereTitle => 'Where should the backup go?';

  @override
  String get backupToShare => 'Share';

  @override
  String get backupToShareHint => 'WhatsApp, Telegram, e-mail, Google Drive…';

  @override
  String get backupToPhone => 'Save to phone';

  @override
  String get backupToPhoneHint => 'Download/Souqi/Backups';

  @override
  String get backupToFolder => 'The daily report folder';

  @override
  String get backupCreating => 'Making the backup…';

  @override
  String get backupCreateFailed =>
      'The backup could not be made. Nothing was changed.';

  @override
  String backupSavedTo(String where) {
    return 'Backup saved to $where';
  }

  @override
  String get backupSaveFailed => 'The backup file could not be saved there';

  @override
  String get backupStorageDenied => 'Saving needs the storage permission';

  @override
  String get backupFolderUnavailable =>
      'The folder is not available (its permission was removed, or the card or drive is out). Choose it again, or save to the phone.';

  @override
  String get backupPreparing => 'Preparing the password…';

  @override
  String get backupKeystoreFailed =>
      'The phone\'s secure storage did not answer. Try again.';

  @override
  String get restoreSection => 'Restore';

  @override
  String get restoreHint =>
      'Replaces ALL data on this phone with a backup file — from this phone or another one. The current data is kept until the restore has fully worked.';

  @override
  String get restoreButton => 'Restore from a backup file';

  @override
  String get restoreTitle => 'Restore this backup?';

  @override
  String get restoreChecking => 'Checking the file…';

  @override
  String get restorePickFailed => 'The file could not be opened';

  @override
  String get restoreNext => 'Next';

  @override
  String get restoreCorruptTitle => 'Not a usable backup';

  @override
  String get restoreCorruptText =>
      'This file is not a Souqi backup, or it is damaged (cut short while copying, for example). Nothing was changed.';

  @override
  String get restoreTamperedText =>
      'The password is right, but the file was changed after the backup was made. It is not restored. Nothing was changed.';

  @override
  String get restoreNewerTitle => 'Backup from a newer version';

  @override
  String restoreNewerText(String version) {
    return 'This backup was made by a newer version of Souqi ($version). Update the app on this phone first, then restore it. Nothing was changed.';
  }

  @override
  String get backupWrongPassword =>
      'Wrong password. Nothing was changed — try again.';

  @override
  String backupInfoDate(String date) {
    return 'Made on $date';
  }

  @override
  String backupInfoApp(String version) {
    return 'App version $version';
  }

  @override
  String backupInfoInvoices(String count) {
    return 'Invoices: $count';
  }

  @override
  String backupInfoCustomers(String count) {
    return 'Customers: $count';
  }

  @override
  String backupInfoProducts(String count) {
    return 'Products: $count';
  }

  @override
  String backupInfoCodes(String count) {
    return 'Card codes: $count';
  }

  @override
  String backupInfoDebts(String count) {
    return 'Debt entries: $count';
  }

  @override
  String get restoreConfirmTitle => 'Replace all data?';

  @override
  String get restoreConfirmWarning =>
      'Everything on this phone now — every invoice, product, customer, debt, card code and setting — is replaced by the backup. This cannot be undone.';

  @override
  String get restoreConfirmCheck =>
      'I understand: the current data on this phone will be replaced';

  @override
  String get restoreConfirmButton => 'Replace all data';

  @override
  String get restoreRunning => 'Restoring… Do not close the app.';

  @override
  String get restoreBusy =>
      'The daily report or backup is being made right now. Try again in a minute.';

  @override
  String get restoreDoneTitle => 'Backup restored';

  @override
  String get restoreDoneText =>
      'The shop\'s data is now the backup\'s. The PIN is the one of the backup. On a different phone: choose the daily report folder again, set the daily backup password again, and choose the printer again.';

  @override
  String get restoreFailedTitle => 'The restore did not work';

  @override
  String get restoreFailedText =>
      'The data on this phone was kept as it was. Nothing was changed.';

  @override
  String get backupAutoTitle => 'Daily automatic backup';

  @override
  String get backupAutoIntro =>
      'Every day, together with the daily report: one backup file in the same folder, protected by its own password.';

  @override
  String backupAutoLast(String when) {
    return 'Last daily backup: $when';
  }

  @override
  String get backupAutoNoKey =>
      'The password for daily backups is not set on this phone, so none are made.';

  @override
  String get backupAutoSetPassword => 'Set the daily backup password';

  @override
  String get backupAutoChangePassword => 'Change the daily backup password';

  @override
  String get backupAutoPasswordIntro =>
      'Set once; the daily backups use it without asking. Only a key made from it is kept, in the phone\'s secure storage — never the password itself.';

  @override
  String get backupAutoPasswordChanged =>
      'Password changed. The next daily backup uses it; older backups keep their old password.';

  @override
  String get backupAutoSharedHint =>
      'The same time as the daily debt report: one run makes both.';

  @override
  String get backupAutoOnPhoneWarning =>
      'The backups stay on this phone and are lost with it. Choose an SD card, a USB drive or a cloud folder.';

  @override
  String get backupAutoKeepLabel => 'Keep how many daily backups';

  @override
  String get backupAutoKeepHint =>
      'Older daily backups are deleted from the folder. Backups made by hand are never deleted.';

  @override
  String get backupNoticeFallback => 'Daily backup saved to Downloads';

  @override
  String backupNoticeFallbackText(String location) {
    return 'The chosen folder is not available. The backup was saved to $location instead. Choose the folder again in Settings → Backup & restore.';
  }

  @override
  String get backupNoticeFailed => 'Daily backup failed';

  @override
  String backupNoticeFailedText(String reason) {
    return '$reason. Open Settings → Backup & restore to make one by hand.';
  }

  @override
  String get licenseTitle => 'Activation';

  @override
  String get licenseStatusLicensed => 'Activated';

  @override
  String get licenseStatusTrial => 'Trial version';

  @override
  String get licenseStatusUnlicensed => 'Not activated';

  @override
  String licenseShopLine(String shop) {
    return 'Licensed to: $shop';
  }

  @override
  String licenseExpiresLine(String date) {
    return 'Valid until $date';
  }

  @override
  String get licenseLifetime => 'Lifetime license';

  @override
  String licenseIdLine(String id) {
    return 'License no. $id';
  }

  @override
  String get licenseFeaturesLabel => 'Included';

  @override
  String get licenseFeatureDebt => 'Debt ledger';

  @override
  String get licenseFeatureCustomers => 'Customers';

  @override
  String get licenseFeatureAccounts => 'Cards & renewals';

  @override
  String get licenseFeatureVouchers => 'Card code stock';

  @override
  String get licenseFeatureBarcode => 'Barcodes';

  @override
  String get licenseFeatureDiscount => 'Discounts';

  @override
  String get licenseFeatureMultiCurrency => 'Multiple currencies';

  @override
  String get licenseFeatureDailyReport => 'Daily debt report';

  @override
  String get licenseFeatureBackup => 'Backup & restore';

  @override
  String licenseTrialLeft(
    int nDays,
    int nInvoices,
    String days,
    String invoices,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices invoices',
      one: '1 invoice',
    );
    return 'Left in the trial: $_temp0 or $_temp1, whichever ends first. Every feature is on.';
  }

  @override
  String get licenseReasonTrialDays => 'The 7-day trial has ended.';

  @override
  String get licenseReasonTrialInvoices =>
      'The 30 invoices of the trial are used up.';

  @override
  String licenseReasonExpired(String date) {
    return 'The license expired on $date.';
  }

  @override
  String get licenseReasonWrongDevice =>
      'The activation stored with this data belongs to another phone. This phone needs an activation code of its own.';

  @override
  String get licenseReasonModified =>
      'This copy of Souqi was modified and is not the original app. Install the original app to sell again.';

  @override
  String get licenseReasonUnsealed =>
      'This build has no signing fingerprint yet (developer: fill in expectedSigningCertSha256). Only debug builds run without it.';

  @override
  String get licenseLockedNote =>
      'Selling, printing and new debt entries are locked. Your data is safe: the archive, the customers\' balances, backups and the daily report keep working.';

  @override
  String get licenseRequestTitle => 'Request code';

  @override
  String get licenseRequestHint =>
      'Send this code to the developer to receive the activation code of this phone.';

  @override
  String get licenseRequestUnavailable =>
      'This phone could not be identified. Close the app, open it again and retry.';

  @override
  String licenseRequestMessage(String code) {
    return 'Souqi — activation request\nRequest code: $code';
  }

  @override
  String get licenseCopy => 'Copy';

  @override
  String get licenseCopied => 'Request code copied';

  @override
  String get licenseShareFailed =>
      'Could not open WhatsApp or the share menu. Copy the code instead.';

  @override
  String get licenseEnterTitle => 'Activation code';

  @override
  String get licenseEnterHint =>
      'Paste the code you received, or scan its QR code. Spaces, dashes and line breaks do not matter.';

  @override
  String get licensePaste => 'Paste';

  @override
  String get licenseScan => 'Scan QR';

  @override
  String get licenseActivate => 'Activate';

  @override
  String licenseActivatedFor(String shop) {
    return 'Activated for $shop';
  }

  @override
  String get licenseErrorNotConfigured =>
      'This build cannot accept activation codes yet (it has no public key).';

  @override
  String get licenseErrorMalformed =>
      'This is not a complete activation code. Paste the whole code.';

  @override
  String get licenseErrorPinReset =>
      'This is a PIN reset code, not an activation code. Enter it under \"Forgot PIN?\".';

  @override
  String get licenseErrorNewer => 'This code needs a newer version of Souqi.';

  @override
  String get licenseErrorSignature =>
      'This code is not valid. Make sure it was copied completely.';

  @override
  String get licenseErrorWrongDevice =>
      'This code was issued for another phone. Send the request code shown above.';

  @override
  String get licenseErrorExpired => 'This code has already expired.';

  @override
  String get licenseErrorOlder =>
      'A newer activation is already in place on this phone.';

  @override
  String get licenseBrowse => 'Browse my data (read-only)';

  @override
  String get licenseClockWarning =>
      'The phone\'s date went back. Set the correct date and time. Until then the trial and the license are counted from the latest date this phone has shown.';

  @override
  String licenseBannerTrial(
    int nDays,
    int nInvoices,
    String days,
    String invoices,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices invoices',
      one: '1 invoice',
    );
    return 'Trial version — $_temp0 / $_temp1 left';
  }

  @override
  String get licenseBannerLocked => 'Not activated — selling is locked';

  @override
  String get licenseNeededTitle => 'Activation needed';

  @override
  String get licenseNeededSell => 'Selling is locked until Souqi is activated.';

  @override
  String get licenseNeededPrint =>
      'Printing and sharing are locked until Souqi is activated.';

  @override
  String get licenseNeededDebt =>
      'New debts and payments are locked until Souqi is activated. Balances stay readable.';

  @override
  String get licenseActivatedTitle => 'Souqi is activated';

  @override
  String get licenseActivatedText =>
      'Thank you. Everything your license includes is now on.';

  @override
  String get invoiceTrialLine => 'Trial version';

  @override
  String get shopNameFromLicense =>
      'From your activation. It cannot be changed here.';

  @override
  String get auditLicenseActivate => 'Souqi activated';

  @override
  String get recoveryRequestIntro =>
      'Lost the recovery code too? Send this phone\'s request code to the developer and enter the reset code you receive:';

  @override
  String licenseBannerEnding(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'The license ends in $days days',
      one: 'The license ends in 1 day',
      zero: 'The license ends today',
    );
    return '$_temp0. Ask the developer for a new activation code.';
  }

  @override
  String get printerDetecting => 'Checking the printer…';

  @override
  String printerDetectedProfile(String model) {
    return 'Known printer ($model): its tested settings are used.';
  }

  @override
  String printerDetectedAnswered(String language) {
    return 'The printer answered: $language.';
  }

  @override
  String get printerDetectedSilent =>
      'The printer did not answer, so Receipt (ESC/POS) is used. If nothing prints, choose Label (TSPL).';

  @override
  String get printerDetectUnreachable =>
      'The printer could not be reached right now. Its language will be checked at the first print.';

  @override
  String get printerDetectButton => 'Detect the printer\'s language';

  @override
  String get diagAdvancedSubtitle =>
      'Position on the paper, and switches almost no printer needs';

  @override
  String get auditBarcodeDedup => 'Duplicate barcodes cleared (app update)';

  @override
  String get aboutVersion => 'Version';

  @override
  String get aboutBuildNumber => 'Build number';

  @override
  String get aboutSupportSection => 'Support';

  @override
  String get errorLogShare => 'Share error log';

  @override
  String get errorLogShareHint =>
      'Technical details of what went wrong on this phone, to send to the developer. Nothing is sent by itself.';

  @override
  String get errorLogNone => 'No errors recorded';

  @override
  String errorLogCount(String count) {
    return 'Errors recorded: $count';
  }

  @override
  String get errorLogShareFailed => 'Could not open the share menu.';

  @override
  String get startupFailedTitle => 'Souqi could not open its data';

  @override
  String get startupFailedBody =>
      'Your data has not been deleted: it is still on this phone. Close the app completely and open it again, or tap Try again. If this keeps happening, send the error log to the developer.';

  @override
  String get startupFailedNewerData =>
      'This data was saved by a newer version of Souqi than the one installed. Install the latest version of the app. Your data is still on this phone.';

  @override
  String get retry => 'Try again';

  @override
  String get loadErrorMessage =>
      'This page could not be loaded. Go back and open it again. If it keeps happening, send the error log from Settings → About Souqi.';

  @override
  String get saleSaveFailed =>
      'The sale could not be saved. Nothing was recorded and the cart is as it was. Try again; if it keeps happening, send the error log from Settings → About Souqi.';

  @override
  String get saveFailedGeneric =>
      'Could not be saved. Nothing was recorded. Try again.';

  @override
  String get errorSeeLog =>
      'the details are in the error log (Settings → About Souqi)';

  @override
  String get currencyDecimalsLocked =>
      'The decimal places cannot be changed: this currency already has prices, invoices or debts stored in it, and every one of those amounts would be read differently.';

  @override
  String get retentionConfirmTitle => 'Delete old invoices?';

  @override
  String retentionConfirmMessage(
    int nCount,
    int nDays,
    String count,
    String days,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0 older than $_temp1 will be deleted now, and older invoices will be deleted every day from now on. This cannot be undone. Products, invoice numbering and sold card codes are kept.';
  }

  @override
  String rateSuspicious(String entered, String current) {
    return '$entered is very different from the current rate ($current). A comma or a dot is read as a decimal point: type 13500, not 13,500. If $entered is right, tap Save again.';
  }

  @override
  String get invoiceVoidMark => 'VOID';

  @override
  String get invoiceVoidedOnLabel => 'Voided on';

  @override
  String invoiceVoidedOn(String date) {
    return 'Voided on $date';
  }

  @override
  String get invoiceVoidedSnack => 'Invoice voided';

  @override
  String get voidInvoice => 'Void invoice';

  @override
  String voidInvoiceTitle(String no) {
    return 'Void invoice $no?';
  }

  @override
  String get voidReasonQuestion => 'Why is it being voided?';

  @override
  String get voidReasonWrongItems => 'Wrong items';

  @override
  String get voidReasonWrongPrice => 'Wrong price';

  @override
  String get voidReasonCustomerCancelled => 'Customer cancelled';

  @override
  String get voidReasonDuplicate => 'Duplicate';

  @override
  String get voidReasonOther => 'Other';

  @override
  String voidCodesQuestion(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Its $countString card codes',
      one: 'Its card code',
    );
    return '$_temp0';
  }

  @override
  String get voidCodesVoid => 'Void the codes';

  @override
  String get voidCodesToStock => 'Return them to stock';

  @override
  String get voidCodesVoidHint =>
      'For cards that were printed or handed over: they can never be sold again.';

  @override
  String get voidCodesToStockHint =>
      'Only if the customer never received them: they go back on sale.';

  @override
  String get voidConfirmIntro => 'This is what will happen:';

  @override
  String get voidEffectKept =>
      'The invoice stays in the archive, marked VOID. Its number is never used again.';

  @override
  String voidEffectDebt(String amount, String customer) {
    return 'The debt of $amount is reversed on the account of $customer.';
  }

  @override
  String voidEffectCredit(String amount) {
    return '$amount taken from the customer\'s credit balance is given back to it.';
  }

  @override
  String voidEffectCash(String amount) {
    return 'Give $amount back to the customer.';
  }

  @override
  String voidEffectCodesVoid(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString card codes are voided.',
      one: '1 card code is voided.',
    );
    return '$_temp0';
  }

  @override
  String voidEffectCodesStock(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString card codes go back to stock.',
      one: '1 card code goes back to stock.',
    );
    return '$_temp0';
  }

  @override
  String voidEffectRenewal(String account, String date) {
    return 'Account $account: the renewal is undone. It is due again on $date.';
  }

  @override
  String voidEffectRenewalNone(String account) {
    return 'Account $account: the renewal is undone. It has no due date again.';
  }

  @override
  String voidEffectRenewalKept(String account) {
    return 'Account $account: a later renewal is in force, so its dates stay as they are.';
  }

  @override
  String get voidAlready => 'This invoice is already void.';

  @override
  String get voidHasReturns =>
      'This invoice has returns. Return what is left of it instead of voiding it.';

  @override
  String voidTooOld(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'This invoice is more than $daysString days old',
      one: 'This invoice is more than 1 day old',
    );
    return '$_temp0 and can no longer be voided. The limit is in Settings → Archive.';
  }

  @override
  String get pinReasonVoid => 'Enter the PIN to void an invoice.';

  @override
  String get pinReasonReturn => 'Enter the PIN to save a return.';

  @override
  String get pinReasonVoidAge =>
      'Enter the PIN to change the age limit for voiding invoices.';

  @override
  String get pinReasonAdminAccess =>
      'Enter the PIN to open settings, the archive and statistics.';

  @override
  String get settingVoidAge => 'Voiding invoices';

  @override
  String get settingVoidAgeHint =>
      'An invoice can be voided while it is no older than this. Returns have no limit.';

  @override
  String get voidAgeNoLimit => 'No limit';

  @override
  String get returnTitle => 'Return';

  @override
  String get returnsTitle => 'Returns';

  @override
  String returnNoLabel(String no) {
    return 'Return no. $no';
  }

  @override
  String returnFromInvoice(String no) {
    return 'From invoice $no';
  }

  @override
  String get returnItems => 'Return items';

  @override
  String get returnItemsTitle => 'Return items';

  @override
  String returnItemsHint(String no) {
    return 'Invoice no. $no — tap a line and type how much comes back.';
  }

  @override
  String get returnNothingLeft =>
      'Everything on this invoice was already returned.';

  @override
  String get returnAll => 'Return all';

  @override
  String returnLineLeft(String sold, String left) {
    return 'Sold $sold · Returnable $left';
  }

  @override
  String returnLineDone(String sold) {
    return 'Sold $sold · fully returned';
  }

  @override
  String get returnRefundTotal => 'Refund total';

  @override
  String get returnRefundMethod => 'Refund method';

  @override
  String get refundMethodCash => 'Cash';

  @override
  String get refundMethodDebt => 'Off the customer\'s debt';

  @override
  String get refundMethodCredit => 'Customer credit';

  @override
  String get refundCashBack => 'Back in cash';

  @override
  String get returnReasonOptional => 'Reason (optional)';

  @override
  String get returnConfirmTitle => 'Confirm the return';

  @override
  String get returnConfirmAction => 'Save return';

  @override
  String get returnChanged =>
      'This invoice changed in the meantime. Check the quantities again.';

  @override
  String get returnNotFound => 'This return no longer exists.';

  @override
  String get viewReturn => 'Return document';

  @override
  String get continueAction => 'Continue';

  @override
  String deleteInvoiceHasReturns(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Its $countString return documents are deleted with it.',
      one: 'Its return document is deleted with it.',
    );
    return '$_temp0';
  }

  @override
  String get archiveStatusAll => 'All';

  @override
  String get archiveStatusVoided => 'Voided';

  @override
  String get archiveHasReturns => 'Has returns';

  @override
  String get archiveNoReturns => 'No returns in this period.';

  @override
  String archiveReturnsCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count returns',
      one: '1 return',
    );
    return '$_temp0 · $total given back';
  }

  @override
  String get statsNetSales => 'Net sales';

  @override
  String get statsSalesBeforeReturns => 'Sales before returns';

  @override
  String statsReturnsCount(String count) {
    return 'Returns ($count)';
  }

  @override
  String get auditInvoiceVoid => 'Invoice voided';

  @override
  String get auditInvoiceReturn => 'Return saved';

  @override
  String get auditVoidAgeLimit => 'Void age limit changed';

  @override
  String get auditAdminLockOn =>
      'PIN for settings, archive and statistics turned on';

  @override
  String get auditAdminLockOff =>
      'PIN for settings, archive and statistics turned off';

  @override
  String get adminRequirePinTitle =>
      'PIN to open settings, archive and statistics';

  @override
  String get adminRequirePinSubtitle =>
      'Ask for the PIN before these three open. Selling never asks.';

  @override
  String get adminLockedMessage => 'This screen is protected by the PIN.';

  @override
  String get paymentQrSection => 'Payment QR';

  @override
  String get paymentQrSwitch => 'Print a payment QR';

  @override
  String get paymentQrSwitchHint =>
      'A QR code the customer scans to send you money: the code of your bank, wallet or payment app.';

  @override
  String get paymentQrReplace => 'Replace';

  @override
  String get paymentQrRemove => 'Remove';

  @override
  String get paymentQrFromText =>
      'Read from the image: printed as a clean, sharp code';

  @override
  String get paymentQrFromImage => 'The image as it is: it may not scan';

  @override
  String get paymentQrTooDense =>
      'This code holds a lot of text: on this paper its squares come out very small and it may not scan.';

  @override
  String get paymentQrSourceTitle => 'Where is the QR code?';

  @override
  String get paymentQrSourceGallery => 'Photo gallery';

  @override
  String get paymentQrSourceFile => 'Files';

  @override
  String get paymentQrSourceCamera => 'Take a photo';

  @override
  String get paymentQrConfirmTitle => 'Use this payment code?';

  @override
  String get paymentQrConfirmHint =>
      'This is how it will be printed. The code says:';

  @override
  String get paymentQrUse => 'Use this code';

  @override
  String get paymentQrNotReadTitle => 'No QR code could be read';

  @override
  String get paymentQrNotReadBody =>
      'No QR code could be read from this image. Try a sharper picture with the whole code in it, or use the image as it is.';

  @override
  String get paymentQrUseImage => 'Use the image as is';

  @override
  String get paymentQrUseImageWarning =>
      'It will be printed in plain black and white and may not scan. Test it with a phone before relying on it.';

  @override
  String get paymentQrChooseAnother => 'Choose another';

  @override
  String get paymentQrNotAnImage => 'This file is not an image.';

  @override
  String get paymentQrPickError => 'The image could not be opened.';

  @override
  String get paymentQrCaptionLabel => 'Line above the code';

  @override
  String get paymentQrNoteLabel => 'Line under the code';

  @override
  String get paymentQrNoteHint =>
      'For example the bank name or the account holder';

  @override
  String get paymentQrDefaultCaption => 'Scan to pay';

  @override
  String get paymentQrTextNone => 'None';

  @override
  String get paymentQrWhenLabel => 'Where it appears';

  @override
  String get paymentQrWhenAlways => 'On every invoice';

  @override
  String get paymentQrWhenUnpaid =>
      'Only when something is left to pay (credit / partial)';

  @override
  String get paymentQrOnReceipts => 'Also on payment receipts';

  @override
  String get paymentQrOnStatements => 'Also on account statements';

  @override
  String get pinReasonPaymentQr => 'Changing the payment QR';

  @override
  String get paymentQrImageKind => 'image';

  @override
  String get auditPaymentQrSet => 'Payment QR set';

  @override
  String get auditPaymentQrRemove => 'Payment QR removed';

  @override
  String get auditPaymentQrOn => 'Payment QR turned on';

  @override
  String get auditPaymentQrOff => 'Payment QR turned off';

  @override
  String get auditPaymentQrText => 'Payment QR text changed';

  @override
  String get contactsSection => 'Contact numbers';

  @override
  String get contactsSwitch => 'Print contact numbers';

  @override
  String get contactsHint =>
      'Up to 3 names with a phone number, one line each.';

  @override
  String get contactsEmpty => 'No numbers yet.';

  @override
  String get contactsAdd => 'Add a number';

  @override
  String get contactsMax => '3 numbers at most.';

  @override
  String get contactsPositionLabel => 'Where they are printed';

  @override
  String get contactsPositionHeader => 'Under the header';

  @override
  String get contactsPositionFooter => 'Above the footer';

  @override
  String get contactMoveUp => 'Move up';

  @override
  String get contactMoveDown => 'Move down';

  @override
  String get contactAddTitle => 'Add a contact number';

  @override
  String get contactEditTitle => 'Edit the contact number';

  @override
  String get contactNameLabel => 'Name (optional)';

  @override
  String get contactPhoneLabel => 'Phone number';

  @override
  String get contactPhoneInvalid => 'Enter a phone number';

  @override
  String get pendingItemInSale => 'New item in this sale';

  @override
  String productNameTaken(String name) {
    return 'A product with this name already exists: «$name»';
  }

  @override
  String get mergeDuplicatesTitle => 'Merge duplicates';

  @override
  String get mergeDuplicatesHint =>
      'Products whose names are the same once spelling is ignored (أ/ا, ة/ه, ى/ي, a leading ال; ş/s, ç/c, ğ/g, ı/i, ö/o, ü/u). Pick the one to keep in each group: it takes the others\' barcode, code, star and customer packages, and the others are deactivated. Past invoices stay exactly as they are.';

  @override
  String get mergeDuplicatesEmpty => 'No duplicate products.';

  @override
  String get mergeKeep => 'Keep';

  @override
  String get mergeAction => 'Merge';

  @override
  String mergeTimesSold(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Sold $count×',
      zero: 'Never sold',
    );
    return '$_temp0';
  }

  @override
  String mergeConfirmTitle(String name) {
    return 'Merge into «$name»?';
  }

  @override
  String mergeConfirmMessage(String name) {
    return 'The other products of this group are deactivated. Their barcode, code, star and customer packages move to «$name» where it has none. Past invoices are not changed.';
  }

  @override
  String mergeDone(String name) {
    return 'Merged into «$name»';
  }

  @override
  String mergeBlockedStock(int n, String name, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count cards',
      one: '1 card',
    );
    return '«$name» still has $_temp0 in stock. Keep that one, or sell its cards first. Nothing was merged.';
  }

  @override
  String get mergeFailed =>
      'The products could not be merged. Nothing was changed.';

  @override
  String get pinReasonMergeProducts =>
      'Enter the PIN to merge duplicate products.';

  @override
  String get auditProductMerge => 'Duplicate products merged';

  @override
  String get scanBarcodeFrameHint =>
      'Hold the barcode inside the frame and keep still. Tap the picture to focus; turn on the light if it is dark.';

  @override
  String get scanTorchOn => 'Turn the light on';

  @override
  String get scanTorchOff => 'Turn the light off';

  @override
  String get barcodeUnknownTitle => 'Unknown barcode';

  @override
  String get barcodeUnknownHint =>
      'No product has this barcode yet. Compare it with the digits under the bars, then name the new product or link the code to a product you already have.';

  @override
  String get barcodeNewProductName => 'Name of the new product';

  @override
  String get barcodeLinkExisting => 'Link to an existing product';

  @override
  String get barcodeNewProduct => 'New product';

  @override
  String get barcodeLinkPickTitle => 'Which product has this barcode?';

  @override
  String get barcodeReplaceTitle => 'Replace the barcode?';

  @override
  String barcodeReplaceMessage(String name, String oldCode, String newCode) {
    return '“$name” already has the barcode $oldCode. A product can have only one barcode, so keeping both is not possible.\n\nReplace it with $newCode?';
  }

  @override
  String get barcodeReplace => 'Replace';

  @override
  String barcodeBelongsTo(String code, String name) {
    return 'The barcode $code already belongs to “$name”.';
  }

  @override
  String get productPickerHint => 'Search by name or code';

  @override
  String get productPickerEmpty => 'No product found';

  @override
  String get productPickerNoBarcode => 'No barcode yet';

  @override
  String productPickerBarcode(String code) {
    return 'Barcode: $code';
  }

  @override
  String get newItemSavedWithBarcode => 'Saved as a product with this barcode';

  @override
  String get printerBusyRetrying =>
      'The printer is busy with another device — retrying…';

  @override
  String get printCancelled => 'Printing cancelled.';

  @override
  String get keepPrinterConnectedLabel =>
      'Keep printer connected (single phone only)';

  @override
  String get keepPrinterConnectedHint =>
      'Saves about a second per print. Leave it off if more than one phone prints on this printer: while one phone holds the connection, the others cannot print.';

  @override
  String get licenseFeaturePriceLevels => 'Price levels (wholesale)';

  @override
  String get licenseFeaturePackages => 'Packages (carton, pack…)';

  @override
  String get licenseFeatureA4 => 'A4 documents';

  @override
  String get shopTypeWholesale => 'Wholesale';

  @override
  String get wholesaleSection => 'Wholesale';

  @override
  String get wholesaleSwitchPriceLevels => 'Price levels';

  @override
  String get wholesaleSwitchPriceLevelsHint =>
      'Retail, wholesale, distributor: a price for each, a default level for each customer, and special prices.';

  @override
  String get wholesaleSwitchPackages => 'Packages';

  @override
  String get wholesaleSwitchPackagesHint =>
      'Sell by carton or pack as well as by piece, each with its own barcode and price.';

  @override
  String get wholesaleSwitchA4 => 'A4 documents';

  @override
  String get wholesaleSwitchA4Hint =>
      'Invoices, returns, receipts and account statements as A4 pages (PDF).';

  @override
  String get wholesaleLevelsSettings => 'Price level settings';

  @override
  String get customerLevelLabel => 'Price level';

  @override
  String customerLevelNotInUse(String name) {
    return '$name (not in use)';
  }

  @override
  String customerLevelLine(String name) {
    return 'Price level: $name';
  }

  @override
  String get customerAddressLabel => 'Address';

  @override
  String get customerAddressHint => 'Printed on A4 documents';

  @override
  String get specialPricesTitle => 'Special prices';

  @override
  String get specialPricesNone => 'No special prices';

  @override
  String specialPricesCount(String count) {
    return 'Products with a special price: $count';
  }

  @override
  String specialPricesPrecedence(String retail) {
    return 'The special price comes first, then the customer\'s price level, then $retail.';
  }

  @override
  String get specialPricesEmpty =>
      'This customer has no special prices. Add one for a product they buy at an agreed price.';

  @override
  String get specialPriceAdd => 'Add special price';

  @override
  String get specialPricePickProduct => 'Choose a product';

  @override
  String get specialPriceDialogTitle => 'Special price';

  @override
  String get specialPriceUnitLabel => 'Unit or package';

  @override
  String get specialPriceBaseUnit => 'Base unit';

  @override
  String get specialPriceRemove => 'Remove special price';

  @override
  String specialPriceRemoveMessage(String name) {
    return 'Remove the special price of «$name» for this customer? They pay the price of their level again.';
  }

  @override
  String get specialPricePinReason => 'Changing a customer\'s special prices';

  @override
  String get specialPriceAuditSet => 'Special price set';

  @override
  String get specialPriceAuditRemove => 'Special price removed';

  @override
  String get a4InvoiceTitle => 'Invoice';

  @override
  String get a4ColNo => '#';

  @override
  String get a4ColItem => 'Item';

  @override
  String get a4ColUnit => 'Unit';

  @override
  String get a4ColQty => 'Qty';

  @override
  String get a4ColUnitPrice => 'Unit price';

  @override
  String get a4ColTotal => 'Total';

  @override
  String get a4ColRefund => 'Refund';

  @override
  String get a4ColDescription => 'Description';

  @override
  String get a4AddressLabel => 'Address';

  @override
  String get a4PriceLevelLabel => 'Price level';

  @override
  String get a4PeriodLabel => 'Period';

  @override
  String get a4PrintedOnLabel => 'Printed on';

  @override
  String get a4CardCodesTitle => 'Card codes';

  @override
  String get a4ReceivedBy => 'Received by';

  @override
  String get a4Seller => 'Seller';

  @override
  String get a4Print => 'Print (A4)';

  @override
  String get a4PrintUnavailable =>
      'This phone has no print service. Share or save the PDF instead.';

  @override
  String get a4OutputNotice =>
      'Goes out as an A4 page (PDF): any WiFi or USB printer through the phone\'s print dialog. Below is the same content as a receipt strip.';

  @override
  String get a4SectionTitle => 'Document format';

  @override
  String get a4SectionHint =>
      'Thermal: the receipt printer and the invoice picture, as always. A4: a PDF page for any WiFi or USB printer, through the phone\'s print dialog.';

  @override
  String get docFormatThermal => 'Thermal';

  @override
  String get docFormatA4 => 'A4';

  @override
  String get docKindInvoice => 'Invoices';

  @override
  String get docKindReturn => 'Returns';

  @override
  String get docKindReceipt => 'Payment receipts';

  @override
  String get docKindStatement => 'Account statements';

  @override
  String get a4NotesSettingLabel => 'Notes on A4 invoices';

  @override
  String get a4NotesSettingHint =>
      'Printed under the totals of every A4 invoice: terms, bank details, return policy.';

  @override
  String get a4SignatureLinesLabel => 'Signature lines';

  @override
  String get a4SignatureLinesHint =>
      '“Received by” and “Seller” at the end of A4 documents';

  @override
  String get a4SamplePrint => 'Print an A4 sample';

  @override
  String get showPriceLevelLabel => 'Show the price level';

  @override
  String newItemAlsoRetail(String level, String retail) {
    return 'Price is for «$level». Also set it as the «$retail» price';
  }

  @override
  String get salePriceLevel => 'Price level';

  @override
  String get cartManualPrice => 'Manual price';

  @override
  String get cartSpecialPrice => 'Special price';

  @override
  String get invoicePriceLevelLabel => 'Price level';

  @override
  String get priceLevelsTitle => 'Price levels';

  @override
  String priceLevelsIntro(String retail) {
    return 'A product can have a price at each level. $retail is the price every product has; a product with no price at another level sells at the $retail price, or at that level\'s rule.';
  }

  @override
  String get priceLevelEditTitle => 'Price level';

  @override
  String get priceLevelNameAr => 'Name in Arabic';

  @override
  String get priceLevelNameEn => 'Name in English';

  @override
  String get priceLevelAlwaysOn => 'Always on: the price every product has';

  @override
  String get priceLevelRuleLabel =>
      'A product with no price at this level sells at';

  @override
  String priceLevelRuleSame(String retail) {
    return '$retail price';
  }

  @override
  String priceLevelRuleLower(String retail) {
    return '$retail − %';
  }

  @override
  String priceLevelRuleHigher(String retail) {
    return '$retail + %';
  }

  @override
  String get priceLevelRulePercent => 'Percent';

  @override
  String priceLevelRuleSummary(String rule) {
    return 'No own price: $rule';
  }

  @override
  String get priceLevelPinReason => 'Enter the PIN to change the price levels.';

  @override
  String get priceLevelAuditChange => 'Price level changed';

  @override
  String get priceLevelRoundingLabel => 'Round calculated prices';

  @override
  String get priceLevelRoundingHint =>
      'For the prices the app works out itself: a price level\'s rule, and a package priced as unit price × quantity.';

  @override
  String get priceLevelPricesTitle => 'Prices by level';

  @override
  String priceLevelPriceLabel(String level) {
    return '$level price';
  }

  @override
  String priceLevelEmptyFallback(String price) {
    return 'Empty = $price';
  }

  @override
  String get packagesTitle => 'Packages';

  @override
  String get packagesHint =>
      'Sell the same product by the carton, the pack or the box — each with its own barcode and price.';

  @override
  String get packageAdd => 'Add package';

  @override
  String get packageEditTitle => 'Package';

  @override
  String get packageNeedsUnit =>
      'Choose the product\'s unit first: a package is counted in it.';

  @override
  String packageLimitReached(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'A product can have up to $count packages',
      one: 'A product can have 1 package at most',
    );
    return '$_temp0';
  }

  @override
  String get packageUnitLabel => 'Package (a unit: carton, pack, box)';

  @override
  String get packageUnitNew => 'New unit';

  @override
  String get packageUnitTaken =>
      'This product already has a package of this unit';

  @override
  String get packageUnitIsBase =>
      'One of the packages below is named after this unit';

  @override
  String packageFactorLabel(String unit) {
    return 'How many $unit in one';
  }

  @override
  String get packageFactorInvalid =>
      'Enter a quantity above zero (3 decimals at most)';

  @override
  String get packageBarcodeLabel => 'Package barcode (optional)';

  @override
  String packageBarcodeTaken(String owner) {
    return 'This barcode belongs to «$owner»';
  }

  @override
  String get packageBarcodeSameProduct =>
      'This barcode is already on this product or on another of its packages';

  @override
  String get packagePriceTitle => 'Package price';

  @override
  String get packagePriceComputed => 'Unit price × quantity';

  @override
  String get packagePriceOwn => 'Its own price';

  @override
  String get packageRoundPrice => 'Round the calculated price';

  @override
  String packageRoundNoStep(String code) {
    return 'No rounding step is set for $code (Currencies → edit the currency)';
  }

  @override
  String packageExample(
    String one,
    String unit,
    String factor,
    String baseUnit,
  ) {
    return '$one $unit = $factor $baseUnit';
  }

  @override
  String packageExampleWithPrice(String example, String price) {
    return '$example · price $price';
  }

  @override
  String get packageMoveUp => 'Move up';

  @override
  String get packageMoveDown => 'Move down';

  @override
  String get packageRemove => 'Remove package';

  @override
  String get bulkLevelTitle => 'Which price';

  @override
  String get bulkLevelHintRetailPackages =>
      'Also changes the prices given to packages. A package priced as unit price × quantity follows its product.';

  @override
  String bulkLevelHintOther(String level, String retail) {
    return 'Changes only the prices that were set for $level. A product with no $level price follows the $retail price.';
  }

  @override
  String bulkLevelApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count prices',
      one: '1 price',
    );
    return 'Apply to $_temp0';
  }

  @override
  String bulkLevelApplied(String count) {
    return 'New prices saved: $count';
  }

  @override
  String bulkLevelLast(String level) {
    return 'Price level: $level';
  }

  @override
  String get packagesRemoveTitle => 'Remove the packages?';

  @override
  String packagesRemoveBody(String count) {
    return 'This product has packages ($count). A card / service is sold without packages: saving it as one removes them, with their barcodes and prices.';
  }

  @override
  String get packagesRemoveConfirm => 'Remove and save';

  @override
  String get docTitleThermalDefault => 'Information receipt';

  @override
  String get docTitleA4Default => 'Sales document';

  @override
  String get legalFooterDefault =>
      'Information receipt — not a fiscal document';

  @override
  String get taxNameDefault => 'VAT';

  @override
  String get legalTaxOfficeLabel => 'Tax office';

  @override
  String get legalTaxNumberLabel => 'Tax no.';

  @override
  String get legalTaxNumberField => 'Tax number';

  @override
  String get legalMersisLabel => 'MERSIS no.';

  @override
  String get legalTradeRegistryLabel => 'Trade registry no.';

  @override
  String get legalAddressLabel => 'Address';

  @override
  String percentValue(String value) {
    return '$value%';
  }

  @override
  String taxBaseLine(String rate) {
    return 'Taxable $rate';
  }

  @override
  String taxAmountLine(String name, String rate) {
    return '$name $rate';
  }

  @override
  String taxTotalLine(String name) {
    return 'Total $name';
  }

  @override
  String get legalSettingsTitle => 'Legal & tax';

  @override
  String get legalSettingsSubtitle =>
      'Document titles, legal footer, tax identity, VAT';

  @override
  String get legalNotOfficialNote =>
      'Souqi documents are not official fiscal documents; check with your accountant.';

  @override
  String get legalTextsLanguage => 'Texts for invoices in';

  @override
  String get legalTextsLanguageHint =>
      'Each text below is kept separately for each invoice language.';

  @override
  String get legalTitlesSection => 'Document title';

  @override
  String get legalTitleThermal => 'Thermal receipt';

  @override
  String get legalTitleA4 => 'A4 document';

  @override
  String get legalTitlesHint =>
      'Souqi does not issue official invoices (e-Fatura / e-Arşiv). Choose a title that does not say it does.';

  @override
  String get legalFooterSection => 'Legal footer';

  @override
  String get legalFooterSwitch => 'Print the legal footer line';

  @override
  String get legalFooterSwitchHint =>
      'On invoices and return documents. On by default for Turkish invoices.';

  @override
  String get legalFooterText => 'Footer text';

  @override
  String get legalFooterPinReason => 'Change the legal footer';

  @override
  String get legalIdentitySection => 'Business identity';

  @override
  String get legalIdentityHint =>
      'All optional. What you fill in is printed under the shop name.';

  @override
  String get legalTextNone => 'Not printed';

  @override
  String get legalTextEmptyHint => 'Leave empty to print nothing.';

  @override
  String get faturaWarningTitle => 'Not an official invoice';

  @override
  String get faturaWarningMessage =>
      'Souqi does not issue official e-Fatura or e-Arşiv documents. A paper titled “Fatura” from this app is not an official invoice. Check with your accountant before using this title.';

  @override
  String get faturaWarningOk => 'I understand';

  @override
  String get auditLegalFooterChange => 'Legal footer changed';

  @override
  String get taxSection => 'Tax (VAT)';

  @override
  String get taxSwitch => 'Show tax on invoices';

  @override
  String get taxSwitchHint =>
      'Each invoice shows the taxable amount and the tax per rate. Off: invoices print as before.';

  @override
  String get taxNameLabel => 'Name of the tax on papers';

  @override
  String get taxPricesInclude => 'Prices include tax';

  @override
  String get taxPricesIncludeOn =>
      'The price you enter is what the customer pays.';

  @override
  String get taxPricesIncludeOff => 'The tax is added on top of your prices.';

  @override
  String get taxDefaultRate => 'Default rate';

  @override
  String get taxDefaultRateHint =>
      'For products without a rate of their own. A product\'s rate is set in its form.';

  @override
  String get taxRatesLabel => 'Rates';

  @override
  String get taxRatesHint => 'The rates a product can be given.';

  @override
  String get taxAddRate => 'Add rate';

  @override
  String get taxRateFieldLabel => 'Rate';

  @override
  String get taxRateInvalid => 'Enter a rate between 0 and 100';

  @override
  String get productTaxRateLabel => 'Tax rate';

  @override
  String productTaxRateDefault(String rate) {
    return 'Default ($rate)';
  }

  @override
  String get productTaxRateHintIncluded => 'The price includes this tax.';

  @override
  String get productTaxRateHintExcluded => 'This tax is added to the price.';

  @override
  String statsSalesExTax(String name) {
    return 'Net sales excluding $name';
  }

  @override
  String statsTaxTotal(String name) {
    return '$name in sales';
  }

  @override
  String get regionTitle => 'Region';

  @override
  String get regionSubtitle =>
      'Country, number and date format, first day of the week';

  @override
  String get regionCountryLabel => 'Country';

  @override
  String get regionPresetNote =>
      'A country only fills in defaults. You can change each of them at any time.';

  @override
  String get countrySyria => 'Syria';

  @override
  String get countryTurkey => 'Turkey';

  @override
  String get countryOther => 'Other';

  @override
  String regionApplyTitle(String country) {
    return 'Use the defaults of $country?';
  }

  @override
  String get regionApplyMessage =>
      'The app language, the invoice language, the date format, the first day of the week and the phone country code are set to the usual ones for this country. The base currency is changed only if the shop has no products, sales or debts yet.\n\nNothing you have saved is changed, and you can change each setting afterwards.';

  @override
  String get regionApplyButton => 'Use defaults';

  @override
  String regionCurrencyKept(String code) {
    return 'The base currency stays $code: it cannot be changed once the shop has products, sales or debts.';
  }

  @override
  String get regionFormatsSection => 'Numbers and dates';

  @override
  String get regionNumberFormat => 'Number format';

  @override
  String get regionNumberFormatHint =>
      'Automatic follows the language: the app language on screens, the invoice language on papers. When you type, both 1.250,50 and 1250.50 are understood.';

  @override
  String get regionDateFormat => 'Date format';

  @override
  String get regionWeekStart => 'First day of the week';

  @override
  String get regionWeekStartHint =>
      'Used by “This week” in the archive and the statistics.';

  @override
  String regionAutomatic(String sample) {
    return 'Automatic ($sample)';
  }

  @override
  String get debugExportTranslations => 'Export translations';

  @override
  String debugExportTranslationsHint(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count texts as one CSV: key, Arabic, English, Turkish',
      one: '1 text as one CSV: key, Arabic, English, Turkish',
    );
    return '$_temp0';
  }

  @override
  String get debugExportTranslationsFailed =>
      'Could not export the translations';

  @override
  String get licenseFeatureProfit => 'Profit & expenses';

  @override
  String get licenseFeatureDailySummary => 'Daily summary';

  @override
  String get auditCostBulkChange => 'Costs changed in bulk';

  @override
  String get auditCostBulkUndo => 'Bulk cost change undone';

  @override
  String get auditExpenseEdit => 'Expense edited';

  @override
  String get auditExpenseDelete => 'Expense deleted';

  @override
  String get auditArchiveYear => 'Old invoices archived';

  @override
  String get auditDailySummaryOn => 'Daily summary turned on';

  @override
  String get auditDailySummaryOff => 'Daily summary turned off';

  @override
  String auditDetailWas(String amount) {
    return 'was $amount';
  }

  @override
  String get expenseCategoryRent => 'Rent';

  @override
  String get expenseCategoryElectricity => 'Electricity';

  @override
  String get expenseCategorySalaries => 'Salaries';

  @override
  String get expenseCategoryTransport => 'Transport';

  @override
  String get expenseCategoryOther => 'Other';

  @override
  String get profitTitle => 'Profit';

  @override
  String get profitOpenReport => 'Profit report';

  @override
  String get profitSectionOverview => 'Overview';

  @override
  String get profitSectionProducts => 'Products';

  @override
  String get profitSectionCustomers => 'Customers';

  @override
  String get profitSectionBelowCost => 'Sold below cost';

  @override
  String get profitNetSales => 'Net sales';

  @override
  String get profitNetSalesHint => 'After discounts and returns, without tax.';

  @override
  String get profitCogs => 'Cost of goods sold';

  @override
  String get profitGross => 'Gross profit';

  @override
  String get profitMargin => 'Margin';

  @override
  String profitMarginValue(String percent) {
    return 'Margin $percent';
  }

  @override
  String get profitExpenses => 'Expenses';

  @override
  String get profitNet => 'Net profit';

  @override
  String get profitNetHint => 'Gross profit less the expenses of the period.';

  @override
  String profitCoverage(String percent) {
    return 'Profit covers $percent of sales. Items without a cost are left out.';
  }

  @override
  String get profitNoCost =>
      'No cost is known for what was sold in this period. Enter the cost of your products to see the profit.';

  @override
  String get profitArchivedNote => 'Includes archived days.';

  @override
  String get profitStatsArchivedNote =>
      'Includes archived days. The tables of products and customers only count the invoices still on this phone.';

  @override
  String get profitByDay => 'By day';

  @override
  String get profitByMonth => 'By month';

  @override
  String get profitByKind => 'By kind';

  @override
  String get profitMostProfitable => 'Most profitable products';

  @override
  String get profitSortProfit => 'Profit';

  @override
  String get profitSortMargin => 'Margin';

  @override
  String get profitSortSales => 'Sales';

  @override
  String get profitCostUnknown => 'Cost unknown';

  @override
  String profitRowSales(String amount) {
    return 'Sales $amount';
  }

  @override
  String profitRowCost(String amount) {
    return 'Cost $amount';
  }

  @override
  String profitRowCovers(String percent) {
    return 'profit covers $percent of its sales';
  }

  @override
  String get profitNoBelowCost =>
      'Nothing was sold below its cost in this period.';

  @override
  String get profitBelowCostHint =>
      'Lines that earned less than they cost, after their share of the invoice discount and without tax.';

  @override
  String profitBelowEarned(String amount) {
    return 'Earned $amount';
  }

  @override
  String profitBelowLoss(String amount) {
    return 'Loss $amount';
  }

  @override
  String get profitInvoiceShow => 'Show profit';

  @override
  String get profitInvoiceTitle => 'Profit of this invoice';

  @override
  String get profitInvoiceNoData =>
      'No cost data: this invoice was saved before profit was tracked.';

  @override
  String get profitInvoiceVoided => 'A voided invoice makes no profit.';

  @override
  String profitInvoiceUnknownLines(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count lines without a cost are left out',
      one: '1 line without a cost is left out',
    );
    return '$_temp0';
  }

  @override
  String get profitInvoiceAfterReturns => 'After what was returned from it.';

  @override
  String get profitMonthNetTitle => 'Net profit this month';

  @override
  String get profitChartTitle => 'Net profit by month';

  @override
  String get profitChartHint => 'The last twelve months. Tap a month.';

  @override
  String get expensesTitle => 'Expenses';

  @override
  String get expenseAdd => 'Add expense';

  @override
  String get expenseRecordMenu => 'Record expense';

  @override
  String get expenseEditTitle => 'Edit expense';

  @override
  String get expenseCategoryLabel => 'Category';

  @override
  String get expenseFromDrawer => 'Paid from the cash drawer';

  @override
  String get expenseFromDrawerHint => 'Taken off the day\'s expected cash';

  @override
  String get expenseDrawerMark => 'From the drawer';

  @override
  String get expenseSaved => 'Expense saved';

  @override
  String get expenseDeleted => 'Expense deleted';

  @override
  String get expenseDeleteTitle => 'Delete this expense?';

  @override
  String expenseDeleteMessage(String category, String amount) {
    return '$category — $amount. The deletion is written to the activity log.';
  }

  @override
  String get expensePinReasonEdit => 'Enter the PIN to edit an expense.';

  @override
  String get expensePinReasonDelete => 'Enter the PIN to delete an expense.';

  @override
  String expenseRateNeeded(String code) {
    return 'Set the exchange rate for $code first (Settings → Currencies)';
  }

  @override
  String get expenseNoneInPeriod => 'No expenses in this period';

  @override
  String get expenseTotalLabel => 'Total expenses';

  @override
  String expenseDrawerTotal(String amount) {
    return 'From the drawer: $amount';
  }

  @override
  String get expenseByCategory => 'By category';

  @override
  String get expensePrevMonth => 'Previous month';

  @override
  String get expenseNextMonth => 'Next month';

  @override
  String get expenseChooseDates => 'Choose dates';

  @override
  String get expenseThisMonth => 'This month';

  @override
  String get expenseCategoriesTitle => 'Expense categories';

  @override
  String get expenseCategoryAdd => 'Add category';

  @override
  String get expenseCategoryRename => 'Rename';

  @override
  String get expenseCategoryNameLabel => 'Category name';

  @override
  String get expenseCategoryNameRequired => 'Enter a name';

  @override
  String get expenseCategoryNameExists =>
      'There is already a category with this name';

  @override
  String expenseCategoryPresetHint(String name) {
    return 'Leave empty to use the built-in name ($name)';
  }

  @override
  String get expenseCategoryHidden => 'Hidden';

  @override
  String expenseCategoryDeleteTitle(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get expenseCategoryInUseTitle => 'This category is in use';

  @override
  String get expenseCategoryInUseMessage =>
      'It has expenses, so it cannot be deleted. You can hide it: it will no longer be offered for new expenses.';

  @override
  String get expenseCategoryHide => 'Hide';

  @override
  String get expenseRecurringTitle => 'Monthly expenses';

  @override
  String get expenseRecurringAdd => 'Add monthly expense';

  @override
  String get expenseRecurringEdit => 'Edit monthly expense';

  @override
  String get expenseRecurringEmpty =>
      'No monthly expenses. Add the rent or the salaries and Souqi reminds you every month — it records nothing by itself.';

  @override
  String get expenseRecurringDayLabel => 'Day of the month';

  @override
  String get expenseRecurringDayHint =>
      'In a shorter month the last day stands in.';

  @override
  String expenseRecurringLine(String day, String amount) {
    return 'Day $day of every month · $amount';
  }

  @override
  String get expenseRecurringActive => 'Remind me every month';

  @override
  String get expenseRecurringPaused => 'Paused';

  @override
  String get expenseRecurringSaved => 'Monthly expense saved';

  @override
  String get expenseRecurringDeleteTitle => 'Delete this monthly expense?';

  @override
  String get expenseRecurringDeleteMessage =>
      'The expenses already recorded from it stay.';

  @override
  String get expenseDueTitle => 'Monthly expenses due';

  @override
  String expenseDueLine(String category, String amount) {
    return '$category — $amount is due this month';
  }

  @override
  String get expenseDueRecord => 'Record';

  @override
  String get expenseDueChange => 'Change amount';

  @override
  String expenseDueRecorded(String category) {
    return '$category recorded';
  }

  @override
  String expenseDueCount(String count) {
    return 'Monthly expenses due: $count';
  }

  @override
  String get expenseDueOpen => 'Open';

  @override
  String get costLabel => 'Cost';

  @override
  String get costHelper =>
      'Optional — what one unit costs you. Used for the profit reports; leave it empty if you don\'t know it.';

  @override
  String get costCurrencyLabel => 'Cost currency';

  @override
  String get costInvalid => 'Enter a cost, or leave it empty';

  @override
  String get costHidden => 'The cost is hidden';

  @override
  String get costShow => 'Show';

  @override
  String get costUnknown => 'Cost unknown';

  @override
  String get costBelowPrice => 'The price is below this cost';

  @override
  String costProfitHint(String amount, String percent) {
    return 'Profit per unit: $amount ($percent)';
  }

  @override
  String get costPackageLabel => 'Cost of one package';

  @override
  String costPackageHelper(String currency) {
    return 'In $currency. Leave it empty to count the unit cost × the quantity.';
  }

  @override
  String costPackageEmptyFallback(String amount) {
    return 'Empty = $amount (unit cost × quantity)';
  }

  @override
  String get costBelowWarning => 'Below cost';

  @override
  String get costSettingsSwitchHint =>
      'Cost prices, profit reports and the shop\'s expenses. While it is off, none of it is shown.';

  @override
  String get costSettingsWarn => 'Warn when selling below cost';

  @override
  String get costSettingsWarnHint =>
      'A quiet note on the line in the sale screen. It never stops the sale.';

  @override
  String get costBulkTitle => 'Change costs';

  @override
  String get costBulkHint =>
      'Raises or lowers the saved costs — when the supplier\'s prices change, for example. Sales already made keep the cost they were saved with.';

  @override
  String get costBulkScopeCurrency => 'Products whose cost is in one currency';

  @override
  String get costBulkRounding => 'Round the new costs';

  @override
  String costBulkPreviewCount(String changing, String total) {
    return 'Costs that change: $changing of $total';
  }

  @override
  String costBulkWithoutCost(String count) {
    return 'Without a cost (left as they are): $count';
  }

  @override
  String get costBulkNone =>
      'No product in this choice has a cost yet. Enter costs in the product page first.';

  @override
  String costBulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count costs',
      one: '1 cost',
    );
    return 'Apply to $_temp0';
  }

  @override
  String costBulkApplied(String count) {
    return 'New costs saved: $count';
  }

  @override
  String get costBulkFailed =>
      'The costs could not be changed. Nothing was changed.';

  @override
  String costBulkLast(String percent, String count) {
    return 'Last change: $percent · costs: $count';
  }

  @override
  String costBulkUndone(String count) {
    return 'The old costs are back: $count';
  }

  @override
  String costBulkUndoneSkipped(String restored, String skipped) {
    return 'The old costs are back: $restored. Changed again since and left as they are: $skipped';
  }

  @override
  String get costPinReasonBulk => 'Enter the PIN to change many costs at once.';

  @override
  String get priceCheckTitle => 'Price check';

  @override
  String get priceCheckSettingHint =>
      'Scan or type a product to see its prices without selling it: a tile on the home screen and an item in the sale menu';

  @override
  String get priceCheckSearchHint => 'Scan, or type a name or code';

  @override
  String get priceCheckIdle => 'Scan a product to see its price';

  @override
  String get priceCheckIdleHint => 'Nothing is sold from this screen.';

  @override
  String priceCheckNotFound(String query) {
    return 'No product found for $query';
  }

  @override
  String get priceCheckNoPrice => 'No price set';

  @override
  String get priceCheckAllPrices => 'All prices';

  @override
  String priceCheckPackageContains(
    String package,
    String quantity,
    String unit,
  ) {
    return '$package = $quantity $unit';
  }

  @override
  String priceCheckCustomerPrice(String name) {
    return 'Price for $name';
  }

  @override
  String priceCheckCustomerLevel(String level) {
    return 'Price level: $level';
  }

  @override
  String get priceCheckCounterMode => 'Price checker mode';

  @override
  String get priceCheckCounterStartMessage =>
      'This phone will show prices only, on the whole screen — for customers at the counter. Nothing else of the app can be opened until you tap Exit.';

  @override
  String get priceCheckCounterStartPin => 'Leaving asks for the PIN.';

  @override
  String get priceCheckCounterStart => 'Start';

  @override
  String get priceCheckCounterExit => 'Exit';

  @override
  String get priceCheckExitPinReason =>
      'Enter the PIN to leave the price checker.';

  @override
  String get priceCheckCounterPrompt => 'Scan the barcode to see the price';

  @override
  String get priceCheckScanCamera => 'Scan with the camera';

  @override
  String get dailySummaryTitle => 'Daily summary';

  @override
  String get dailySummaryToday => 'Today';

  @override
  String dailySummaryNoticeText(
    String day,
    String sales,
    String profit,
    String cash,
  ) {
    return '$day: sales $sales, profit $profit, cash $cash';
  }

  @override
  String dailySummaryNoticeTextNoProfit(String day, String sales, String cash) {
    return '$day: sales $sales, cash $cash';
  }

  @override
  String get dailySummarySales => 'Sales';

  @override
  String get dailySummaryReturns => 'Returns';

  @override
  String get dailySummaryNetSales => 'Net sales';

  @override
  String get dailySummaryInvoices => 'Invoices';

  @override
  String get dailySummaryGrossProfit => 'Gross profit';

  @override
  String dailySummaryMargin(String percent) {
    return 'Margin $percent%';
  }

  @override
  String dailySummaryProfitCoverage(String percent) {
    return 'Profit covers $percent% of sales';
  }

  @override
  String get dailySummaryProfitUnknown => 'Cost unknown';

  @override
  String get dailySummaryExpenses => 'Expenses';

  @override
  String get dailySummaryExpectedCash => 'Expected cash in drawer';

  @override
  String get dailySummaryCashSales => 'Cash sales';

  @override
  String get dailySummaryCashPayments => 'Debt payments in cash';

  @override
  String get dailySummaryCashRefunds => 'Cash refunds';

  @override
  String get dailySummaryCashExpenses => 'Expenses from the drawer';

  @override
  String get dailySummaryCashHint =>
      'Cash sales − cash refunds − expenses paid from the drawer + debt payments in cash. Count the drawer and compare.';

  @override
  String get dailySummaryDebts => 'Debts';

  @override
  String get dailySummaryNewDebt => 'New debt';

  @override
  String get dailySummaryCollected => 'Payments collected';

  @override
  String get dailySummaryTopProducts => 'Top products';

  @override
  String get dailySummaryNoSales => 'No sales on this day';

  @override
  String get dailySummaryLoadFailed => 'The summary could not be loaded';

  @override
  String get dailySummaryShare => 'Share';

  @override
  String get dailySummaryShareText => 'Share as text';

  @override
  String get dailySummaryShareImage => 'Share as image';

  @override
  String get dailySummaryPreviousDay => 'Previous day';

  @override
  String get dailySummaryNextDay => 'Next day';

  @override
  String get dailySummarySettingTitle => 'Daily summary notification';

  @override
  String dailySummarySettingOn(String time) {
    return 'Every day at $time: sales, profit and cash';
  }

  @override
  String dailySummarySettingOnNoProfit(String time) {
    return 'Every day at $time: sales and cash';
  }

  @override
  String get dailySummarySettingOff => 'Off';

  @override
  String get dailySummarySettingHint =>
      'The lock screen shows only the title. Nothing is sent anywhere.';

  @override
  String get dailySummarySettingTime => 'Time of day';

  @override
  String get dailySummarySettingTimeHint =>
      'One time for the summary, the daily debt report and the automatic backup.';

  @override
  String get dailySummaryOpenToday => 'Open today\'s summary';

  @override
  String get dailySummaryPinReason =>
      'The summary shows the shop\'s sales, profit and cash. Enter the PIN.';

  @override
  String get expenseCategoryRequired => 'Choose a category';

  @override
  String get expenseCategoryShown => 'Offered for new expenses';

  @override
  String get demoBanner => 'DEMO';

  @override
  String get demoBannerLeave => 'Back to my data';

  @override
  String get demoPaperMark => 'DEMO';

  @override
  String get demoPaperLine => 'Demo mode — not a real document';

  @override
  String get demoTileTitle => 'Demo mode';

  @override
  String get demoTileHint =>
      'Try the app with sample data. Your own data is not touched.';

  @override
  String get demoTileLeave => 'Leave demo mode';

  @override
  String get demoTileLeaveHint => 'Go back to your own data.';

  @override
  String get demoSheetIntro =>
      'A separate demo shop opens with a year of sample sales, customers, debts and expenses. Nothing you do there is kept, and your real data stays exactly as it is.';

  @override
  String get demoSheetStart => 'Start the demo';

  @override
  String get demoSheetPreparing => 'Preparing the demo shop…';

  @override
  String get demoStartFailed => 'The demo could not be started.';

  @override
  String get demoLicenseButton => 'Try the demo';

  @override
  String get demoSettingsNote =>
      'Backup, activation, archiving and the daily reports are switched off in demo mode.';

  @override
  String get archiveYearTitle => 'Archive old years';

  @override
  String get archiveYearTileHint =>
      'Move a past year\'s invoices into an encrypted file, or open an archive file';

  @override
  String get archiveYearIntro =>
      'Archiving writes the invoices of a past year, with their returns, into an encrypted file and then removes them from this phone, so the app stays light. Debts, customers, products and sold cards are never removed, and the statistics and the profit keep the totals of the archived days.';

  @override
  String get archiveYearChoose => 'Years that can be archived';

  @override
  String get archiveYearNoYears =>
      'There is no past year with invoices. The current year is never archived.';

  @override
  String archiveYearRowFacts(int n, String invoices, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$invoices invoices · $total',
      one: '1 invoice · $total',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearCustom => 'Another period…';

  @override
  String get archiveYearCustomHint =>
      'Choose the first and the last day yourself';

  @override
  String archiveYearRefusedCurrent(String date) {
    return 'The current year cannot be archived. Choose a period that ends before $date.';
  }

  @override
  String get archiveYearRefusedEmpty => 'There are no invoices in this period.';

  @override
  String get archiveYearRefusedPending =>
      'An earlier archive has not finished removing its invoices. Finish it first.';

  @override
  String get archiveYearRefusedChanged =>
      'The invoices of this period changed while the file was being written. Nothing was removed — try again.';

  @override
  String get archiveYearRefusedStocktake =>
      'A stocktake that was started in this period is still open. Finish or cancel it first.';

  @override
  String archiveYearConfirmTitle(String label) {
    return 'Archive $label?';
  }

  @override
  String archiveYearConfirmFacts(
    String invoices,
    String returns,
    String total,
  ) {
    return 'Invoices: $invoices · Returns: $returns · Sales: $total';
  }

  @override
  String get archiveYearConfirmWarning =>
      'They are written to an encrypted file and then REMOVED from this phone. Without that file and its password they can never be seen again.';

  @override
  String get archiveYearConfirmKeeps =>
      'Debts, customers, products and sold cards stay. The statistics and the profit keep these totals.';

  @override
  String get archiveYearConfirmCheck =>
      'I will keep the file and its password safe';

  @override
  String get archiveYearConfirmButton => 'Archive';

  @override
  String get archiveYearPinReason => 'Enter the PIN to archive old invoices.';

  @override
  String get archiveYearPasswordTitle => 'Archive password';

  @override
  String get archiveYearPasswordIntro =>
      'Choose a password for the archive file. It is needed to open the archive later, on this phone or another one.';

  @override
  String get archiveYearPasswordWarning =>
      'If you forget this password, the archived invoices can NEVER be opened again — nobody can recover it. Write it down and keep it away from the phone.';

  @override
  String get archiveYearDestinationTitle => 'Where should the archive file go?';

  @override
  String get archiveYearWriting => 'Writing and checking the archive file…';

  @override
  String get archiveYearWriteFailed =>
      'The archive file could not be written. Nothing was removed.';

  @override
  String get archiveYearVerifyFailed =>
      'The archive file did not read back correctly. Nothing was removed — try again.';

  @override
  String get archiveYearSaveFailed =>
      'The archive file could not be saved there. Nothing was removed.';

  @override
  String archiveYearRemovingTitle(String label) {
    return 'Archiving $label';
  }

  @override
  String get archiveYearRemovingHint =>
      'The file is saved. Its invoices are now being removed from this phone — keep the app open until this finishes.';

  @override
  String get archiveYearRemoveFailed =>
      'The removal stopped before the end. The file is saved; the rest is removed the next time the app is opened.';

  @override
  String archiveYearDoneTitle(String label) {
    return '$label is archived';
  }

  @override
  String archiveYearDoneText(String invoices) {
    return 'Invoices moved to the file: $invoices';
  }

  @override
  String archiveYearDoneSavedTo(String where) {
    return 'Saved to $where';
  }

  @override
  String get archiveYearDoneKeep =>
      'Copy this file somewhere safe as well (a computer, a memory card). It opens only with its password.';

  @override
  String get archiveYearShareFile => 'Share the file';

  @override
  String get archiveYearPendingTitle => 'An archive is not finished';

  @override
  String archiveYearPendingText(int n, String label, String left) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$label: the file is saved, and $left of its invoices are still on this phone.',
      one:
          '$label: the file is saved, and 1 of its invoices is still on this phone.',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearPendingContinue => 'Finish now';

  @override
  String get archiveYearRunsTitle => 'Archived periods';

  @override
  String archiveYearRunFacts(String invoices, String total, String date) {
    return 'Invoices: $invoices · $total · $date';
  }

  @override
  String get archiveFileOpen => 'Open an archive file';

  @override
  String get archiveFileOpenHint =>
      'Read-only: look up, print or share archived invoices';

  @override
  String get archiveFileUnlockTitle => 'Open the archive';

  @override
  String get archiveFilePasswordLabel => 'Archive password';

  @override
  String get archiveFileOpening => 'Opening the archive…';

  @override
  String get archiveFileCorruptTitle => 'Not a usable archive';

  @override
  String get archiveFileCorruptText =>
      'This file is not a Souqi archive, or it is damaged (cut short while copying, for example).';

  @override
  String get archiveFileNewerTitle => 'Archive from a newer version';

  @override
  String archiveFileNewerText(String version) {
    return 'This archive was made by a newer version of Souqi ($version). Update the app on this phone first, then open it.';
  }

  @override
  String get archiveFileWrongPassword => 'Wrong password — try again.';

  @override
  String archiveFileViewerTitle(String label) {
    return 'Archive $label';
  }

  @override
  String get archiveFileReadOnly =>
      'Read-only archive file. Nothing in it can be changed, voided or returned.';

  @override
  String get archiveFileCopyNotice =>
      'Anything printed or shared from here is marked ARCHIVE and COPY.';

  @override
  String get archiveFilePaperMark => 'ARCHIVE';

  @override
  String archiveFileInfoPeriod(String from, String to) {
    return 'Period: $from – $to';
  }

  @override
  String archiveFileInfoCounts(String invoices, String returns) {
    return 'Invoices: $invoices · Returns: $returns';
  }

  @override
  String archiveFileInfoTotal(String total) {
    return 'Sales: $total';
  }

  @override
  String archiveFileInfoShop(String name) {
    return 'Shop: $name';
  }

  @override
  String get archiveFileSearchHint => 'Invoice no., customer or product';

  @override
  String get archiveFileFilterDates => 'Filter by date';

  @override
  String get archiveFileClearDates => 'All dates';

  @override
  String get usersTitle => 'Users';

  @override
  String get roleOwner => 'Owner';

  @override
  String get roleManager => 'Manager';

  @override
  String get roleCashier => 'Cashier';

  @override
  String get permSell => 'Sell for cash';

  @override
  String get permDiscount => 'Give a discount';

  @override
  String get permChangePrice => 'Change a price while selling';

  @override
  String get permSellBelowCost => 'Sell below cost';

  @override
  String get permSellOnCredit => 'Sell on credit';

  @override
  String get permDebtPayments => 'Take debt payments';

  @override
  String get permDebtAdjust =>
      'Write debts by hand (manual debt, opening balance, reversal)';

  @override
  String get permReturns => 'Returns';

  @override
  String get permVoidInvoices => 'Void invoices';

  @override
  String get permDeleteInvoices => 'Delete invoices and archive a year';

  @override
  String get permViewCostProfit => 'See cost and profit';

  @override
  String get permViewStatistics => 'See the statistics';

  @override
  String get permViewArchive => 'Open the invoices';

  @override
  String get permManageProducts => 'Edit and delete products';

  @override
  String get permBulkPriceCost => 'Bulk price and cost changes';

  @override
  String get permManageCustomers => 'Edit customers and special prices';

  @override
  String get permCardCodes => 'Card codes (reveal, void, load)';

  @override
  String get permExpenses => 'Record expenses';

  @override
  String get permShifts => 'Open their own shift';

  @override
  String get permCashInOut => 'Cash in and cash out';

  @override
  String get permManageShifts =>
      'Close other people\'s shifts, see the expected cash, correct a shift';

  @override
  String get permSettings => 'Settings';

  @override
  String get permBackupRestore => 'Backup, restore and archive files';

  @override
  String get permManageUsers => 'Manage users and permissions';

  @override
  String get userLoginTitle => 'Who is selling?';

  @override
  String userLoginPin(String name) {
    return 'PIN of $name';
  }

  @override
  String get userLoginBack => 'Another user';

  @override
  String get userSwitch => 'Switch user';

  @override
  String get overrideTitle => 'Not allowed';

  @override
  String overrideMessage(String user, String action) {
    return '$user does not have this permission: $action';
  }

  @override
  String get overrideOwnerOnly => 'Only the owner can do this.';

  @override
  String get overrideHint =>
      'A manager or the owner can allow it this once with their PIN.';

  @override
  String get overrideAskManager => 'Ask a manager';

  @override
  String get overrideApprover => 'Who allows it';

  @override
  String get overrideAllow => 'Allow';

  @override
  String get auditUserCreate => 'User added';

  @override
  String get auditUserUpdate => 'User changed';

  @override
  String get auditUserPinSet => 'User PIN changed';

  @override
  String get auditUserDeactivate => 'User deactivated';

  @override
  String get auditUserActivate => 'User activated';

  @override
  String get auditUserRemove => 'User removed';

  @override
  String get auditRoleChange => 'Permissions changed';

  @override
  String get auditManagerOverride => 'Allowed by a manager';

  @override
  String get auditShiftOpen => 'Shift opened';

  @override
  String get auditShiftClose => 'Shift closed';

  @override
  String get auditCashIn => 'Cash in';

  @override
  String get auditCashOut => 'Cash out';

  @override
  String get auditShiftAdjustment => 'Closed shift corrected';

  @override
  String get auditShiftSettings => 'Shift settings changed';

  @override
  String get auditDeviceIdentity => 'Device name or number prefix changed';

  @override
  String get licenseFeatureUsers => 'Users & permissions';

  @override
  String get licenseFeatureShifts => 'Shifts & cash drawer';

  @override
  String get usersSettingsHint =>
      'Who uses the app, their PINs and what each one may do';

  @override
  String usersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count users',
      one: '1 user',
      zero: 'No users',
    );
    return '$_temp0';
  }

  @override
  String get usersPinReason => 'Enter the PIN to manage the users.';

  @override
  String get usersOwnerIntro =>
      'The first user is the owner. The owner signs in with the shop\'s PIN — the PIN you use today keeps working.';

  @override
  String get usersOwnerName => 'Owner\'s name';

  @override
  String get usersSingleNote =>
      'The app asks who is using it only when two or more users can sign in. Until then nothing changes.';

  @override
  String get usersAdd => 'Add user';

  @override
  String get usersRoles => 'Roles and permissions';

  @override
  String get usersStopped => 'Stopped';

  @override
  String get usersShopPin => 'Shop PIN';

  @override
  String get usersSignedIn => 'Signed in';

  @override
  String get usersOwnerOnly => 'Only an owner can change an owner.';

  @override
  String get usersPinRemoveRefused =>
      'The owner signs in with this PIN, so it cannot be removed while the shop has other users.';

  @override
  String get usersPinOwners => 'The owner signs in with it';

  @override
  String get userFormNew => 'New user';

  @override
  String get userFormEdit => 'Edit user';

  @override
  String get userFormName => 'Name';

  @override
  String get userFormNameTaken => 'Another user already has this name';

  @override
  String get userFormRole => 'Role';

  @override
  String get userFormActive => 'Can sign in';

  @override
  String get userFormActiveHint =>
      'Switch off to stop this user without removing them';

  @override
  String get userFormColor => 'Tile colour';

  @override
  String get userFormInitials => 'Letters on the tile (optional)';

  @override
  String get userFormNewPin => 'New PIN';

  @override
  String userFormPinTitle(String name) {
    return 'New PIN for $name';
  }

  @override
  String get userFormOwnerPin =>
      'The owner signs in with the shop PIN. Change it in Settings → Security → PIN lock.';

  @override
  String get userFormOwnerLocked =>
      'The owner cannot be stopped, removed or given another role.';

  @override
  String get userFormRemove => 'Remove user';

  @override
  String userFormRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get userFormRemoveMessage =>
      'They will no longer be able to sign in. Everything they did keeps their name.';

  @override
  String get userFormSelf =>
      'You are signed in as this user: ask another user to do this.';

  @override
  String get userFormRemoved => 'User removed';

  @override
  String get roleEditNew => 'New role';

  @override
  String get roleEditAdd => 'Add role';

  @override
  String get roleEditName => 'Role name';

  @override
  String get roleEditOwnerNote =>
      'The owner may do everything. This role cannot be changed.';

  @override
  String get roleEditPermissions => 'Permissions';

  @override
  String get roleEditDiscountMax => 'Largest discount (%)';

  @override
  String get roleEditDiscountHint => '100 = no limit';

  @override
  String get roleEditDiscountInvalid => 'Enter a number from 0 to 100';

  @override
  String get roleEditReset => 'Reset to defaults';

  @override
  String get roleEditDelete => 'Delete role';

  @override
  String roleEditDeleteTitle(String name) {
    return 'Delete the role \"$name\"?';
  }

  @override
  String get roleEditInUse =>
      'Users still have this role. Give them another role first.';

  @override
  String roleEditSummary(int allowed, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$allowed of $total permissions',
      one: '$allowed of 1 permission',
    );
    return '$_temp0';
  }

  @override
  String get roleEditAll => 'Everything';

  @override
  String get shiftTitle => 'Shift';

  @override
  String get shiftsTitle => 'Shifts';

  @override
  String get shiftNone => 'No shift open';

  @override
  String shiftOpenSince(String time) {
    return 'Open since $time';
  }

  @override
  String shiftNumber(String number) {
    return 'Shift $number';
  }

  @override
  String get shiftOpenAction => 'Open shift';

  @override
  String get shiftOpenTitle => 'Open a shift';

  @override
  String get shiftOpeningCash => 'Opening cash';

  @override
  String shiftOpeningCashIn(String currency) {
    return 'Opening cash ($currency)';
  }

  @override
  String get shiftOpeningHint =>
      'The cash that is in the drawer now. Leave it empty for none.';

  @override
  String get shiftAlreadyOpen => 'A shift is already open.';

  @override
  String get shiftOpened => 'Shift opened';

  @override
  String get shiftCloseAction => 'Close shift';

  @override
  String get shiftCloseTitle => 'Close the shift';

  @override
  String get shiftCashIn => 'Cash in';

  @override
  String get shiftCashOut => 'Cash out';

  @override
  String get shiftReasonRequired => 'Write the reason';

  @override
  String get shiftCashInSaved => 'Cash in recorded';

  @override
  String get shiftCashOutSaved => 'Cash out recorded';

  @override
  String get shiftHistory => 'All shifts';

  @override
  String get shiftStatusOpen => 'Open';

  @override
  String get shiftStatusClosed => 'Closed';

  @override
  String get shiftExpected => 'Expected';

  @override
  String get shiftCounted => 'Counted';

  @override
  String get shiftDifference => 'Over / short';

  @override
  String shiftOver(String amount) {
    return 'Over $amount';
  }

  @override
  String shiftShort(String amount) {
    return 'Short $amount';
  }

  @override
  String get shiftExact => 'Exact';

  @override
  String shiftCountedIn(String currency) {
    return 'Counted cash ($currency)';
  }

  @override
  String get shiftCountByNotes => 'Count by notes';

  @override
  String get shiftCountAsAmount => 'Type the total';

  @override
  String shiftCountTotal(String amount) {
    return 'Total $amount';
  }

  @override
  String shiftCountRequired(String currency) {
    return 'Count the cash in $currency';
  }

  @override
  String get shiftCountInvalid => 'Enter what was counted (0 for none)';

  @override
  String get shiftCloseConfirmTitle => 'Close the shift?';

  @override
  String get shiftCloseConfirmBody =>
      'A closed shift cannot be changed. A mistake found later is recorded as an adjustment.';

  @override
  String get shiftClosedMessage => 'Shift closed';

  @override
  String get shiftBlindNote =>
      'Blind close: the expected cash is shown once the count is confirmed.';

  @override
  String get shiftNoteLabel => 'Note';

  @override
  String get shiftTotalDifference => 'Total over / short';

  @override
  String get shiftReportTitle => 'Shift report';

  @override
  String get shiftReportUser => 'Cashier';

  @override
  String get shiftReportOpened => 'Opened';

  @override
  String get shiftReportClosed => 'Closed';

  @override
  String get shiftReportClosedBy => 'Closed by';

  @override
  String get shiftReportCreditSales => 'Of which on credit';

  @override
  String get shiftReportDiscounts => 'Discounts';

  @override
  String get shiftReportVoids => 'Voided invoices';

  @override
  String get shiftReportPayments => 'Debt payments';

  @override
  String get shiftReportMovements => 'Cash in and out';

  @override
  String get shiftReportAdjustments => 'Adjustments';

  @override
  String get shiftReportBlind => 'Blind close';

  @override
  String shiftReportWithCount(String label, String count) {
    return '$label ($count)';
  }

  @override
  String get shiftReportA4 => 'On A4 paper';

  @override
  String get shiftAdjustAction => 'Adjustment';

  @override
  String get shiftAdjustTitle => 'Correct this shift';

  @override
  String get shiftAdjustMore => 'More cash than counted';

  @override
  String get shiftAdjustLess => 'Less cash than counted';

  @override
  String get shiftAdjustSaved => 'Adjustment recorded';

  @override
  String get shiftAdjustedDifference => 'Over / short after adjustments';

  @override
  String shiftApprovedBy(String name) {
    return 'Allowed by $name';
  }

  @override
  String get shiftFilterEveryone => 'Everyone';

  @override
  String get shiftListEmpty => 'No shifts here';

  @override
  String get shiftNoUser => 'Shop';

  @override
  String get shiftSaleBanner => 'No shift is open';

  @override
  String get shiftSalePromptBody =>
      'Open a shift now, or save this sale without one.';

  @override
  String get shiftSaleForbidBody =>
      'A sale cannot be saved without an open shift.';

  @override
  String get shiftSaleWithout => 'Sell without a shift';

  @override
  String get shiftSettingsUse => 'Use shifts';

  @override
  String get shiftSettingsUseHint =>
      'Open a shift with the cash in the drawer, count it when closing, and see what is over or short.';

  @override
  String get shiftSettingsBlind => 'Blind close';

  @override
  String get shiftSettingsBlindHint =>
      'The expected cash is not shown until the count is confirmed.';

  @override
  String get shiftSettingsNoShift => 'Selling with no shift open';

  @override
  String get shiftNoShiftPrompt => 'Ask to open one';

  @override
  String get shiftNoShiftForbid => 'Do not allow the sale';

  @override
  String get shiftSettingsDenominations => 'Notes and coins for counting';

  @override
  String get shiftSettingsDenominationsHint =>
      'What is offered when the drawer is counted by notes.';

  @override
  String get shiftDenominationsAdd => 'Add a note or coin';

  @override
  String shiftDenominationsValue(String currency) {
    return 'Value ($currency)';
  }

  @override
  String get shiftDenominationsReset => 'Back to the defaults';

  @override
  String get shiftDenominationsEmpty =>
      'No notes: this currency is counted as one amount.';

  @override
  String get shiftDenominationInvalid => 'Enter a value greater than zero';

  @override
  String get shiftDenominationExists => 'Already in the list';

  @override
  String get shiftDailyOpenNow => 'still open';

  @override
  String gateDiscountLimit(String percent) {
    return 'Your limit: $percent%';
  }

  @override
  String gateDiscountOver(String percent) {
    return 'Above your limit ($percent%). A manager must allow it.';
  }

  @override
  String get gateDiscountNeedsManager => 'A manager must allow a discount.';

  @override
  String gateDiscountDetail(String percent) {
    return 'Discount $percent%';
  }

  @override
  String get userReportTitle => 'By user';

  @override
  String get userReportNoUser => 'No user';

  @override
  String get userReportEmpty => 'Nothing recorded in this period';

  @override
  String userReportReturns(String count, String amount) {
    return 'Returns: $count · $amount';
  }

  @override
  String userReportDiscounts(String count, String amount) {
    return 'Discounts: $count · $amount';
  }

  @override
  String userReportVoids(String count, String amount) {
    return 'Voided: $count · $amount';
  }

  @override
  String userReportShifts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count shifts',
      one: '1 shift',
    );
    return '$_temp0';
  }

  @override
  String userReportOver(String amount) {
    return 'Over: $amount';
  }

  @override
  String userReportShort(String amount) {
    return 'Short: $amount';
  }

  @override
  String get userReportBalanced => 'Cash matched';

  @override
  String get userReportArchivedNote =>
      'Archived invoices are not in this table';

  @override
  String auditUserBy(String name) {
    return 'By $name';
  }

  @override
  String get auditUserFilterAll => 'All users';

  @override
  String auditUserRole(String role) {
    return 'Role: $role';
  }

  @override
  String auditUserApprovedBy(String name) {
    return 'Allowed by $name';
  }

  @override
  String auditUserFor(String name) {
    return 'User: $name';
  }

  @override
  String auditUserShiftNo(String no) {
    return 'Shift $no';
  }

  @override
  String auditUserClosedBy(String name) {
    return 'Closed by $name';
  }

  @override
  String auditUserOpening(String amounts) {
    return 'Opening cash: $amounts';
  }

  @override
  String auditUserDifference(String amounts) {
    return 'Over/short: $amounts';
  }

  @override
  String get auditUserBlind => 'Blind close';

  @override
  String get auditUserRoleAdded => 'New role';

  @override
  String get auditUserRoleDeleted => 'Role deleted';

  @override
  String auditUserPermsOn(String list) {
    return 'Allowed: $list';
  }

  @override
  String auditUserPermsOff(String list) {
    return 'No longer allowed: $list';
  }

  @override
  String auditUserDiscountMax(String percent) {
    return 'Max discount: $percent%';
  }

  @override
  String get auditUserOwnerOnly => 'Owner-only action';

  @override
  String get shiftSettingsCloseFirst => 'Close the open shift first';

  @override
  String get deviceTitle => 'This device';

  @override
  String get deviceTileHint => 'Its name and the prefix of its numbers';

  @override
  String get deviceName => 'Device name';

  @override
  String get deviceNameHint => 'For example: Counter 1';

  @override
  String get deviceNameNone => 'No name';

  @override
  String get deviceNameHelp =>
      'A name of your choice, to tell this phone from the shop\'s other ones.';

  @override
  String get devicePrefix => 'Number prefix';

  @override
  String get devicePrefixNone => 'None';

  @override
  String get devicePrefixHelp =>
      'Up to 4 Latin letters or digits, for example B. It goes before the numbers of the new invoices, returns and receipts of this phone: B-123. Numbers already given do not change. Leave it empty for numbers without a prefix.';

  @override
  String get devicePrefixInvalid => 'Latin letters and digits only, 4 at most';

  @override
  String devicePrefixExample(String example) {
    return 'New numbers: $example';
  }

  @override
  String get deviceId => 'Device ID';

  @override
  String get deviceIdCopy => 'Copy';

  @override
  String get deviceIdCopied => 'Device ID copied';

  @override
  String get deviceCashierLabel => 'Cashier';

  @override
  String get deviceShowCashierName => 'Cashier name';

  @override
  String get auditDeviceHub => 'Sharing between devices turned on or off';

  @override
  String get auditDevicePair => 'Device added to the shop';

  @override
  String get auditDeviceRevoke => 'Device removed from the shop';

  @override
  String get auditDeviceJoin => 'This device joined a shop';

  @override
  String get auditDeviceLeave => 'This device left the shop';

  @override
  String get hubOnlyMessage =>
      'This is changed on the main device only. Open it there.';

  @override
  String get hubOnlyCredit =>
      'Debts are kept on the main device: a sale on credit, a part payment or a refund onto the account is made there. This device sells for cash, paid in full.';

  @override
  String get hubOnlyRenewal =>
      'A customer\'s card or account is renewed — or its renewal taken back — on the main device.';

  @override
  String get hubOnlyCardStock =>
      'Card stock is managed on the main device: codes are loaded, voided and returned to stock there.';

  @override
  String get hubOnlyOtherDevice =>
      'This invoice was made on another device. It is voided or returned on the main device.';

  @override
  String get hubOnlyDeleteInvoices =>
      'Invoices are deleted on the main device only. This device keeps the copy the main device sends it.';

  @override
  String get hubOnlyBanner => 'Changed on the main device only';

  @override
  String get pairedNoRestore =>
      'This device shares its data with other devices of the shop. A backup cannot be restored here: the other devices would never learn of it. First remove the other devices (or make this device leave the shop), then restore.';

  @override
  String get pairedNoArchive =>
      'This device shares its data with other devices of the shop. A year cannot be archived here: the other devices would keep its invoices. First remove the other devices (or make this device leave the shop), then archive.';

  @override
  String get syncHubNoticeTitle => 'Souqi — main device';

  @override
  String get syncHubNoticeText =>
      'The shop\'s other devices sync with this phone over the Wi-Fi.';

  @override
  String get syncHubNoticeChannel => 'Devices & sync';

  @override
  String get syncDevicesTitle => 'Devices & sync';

  @override
  String get syncPinReason => 'Enter the PIN to manage the shop\'s devices.';

  @override
  String get syncTileAlone => 'This phone works on its own';

  @override
  String get syncTileHub => 'This phone is the main device';

  @override
  String get syncTileClient =>
      'This phone gets the shop\'s data from the main device';

  @override
  String get syncLanOnlyNote =>
      'Souqi only talks to devices in your shop; it never connects to the internet.';

  @override
  String get syncAloneTitle => 'Use Souqi on several phones';

  @override
  String get syncAloneIntro =>
      'One phone is the shop\'s main device: it holds the shop\'s data. The other phones show that data and sell for cash. Everything stays on the shop\'s Wi-Fi.';

  @override
  String get syncMakeHub => 'Make this phone the main device';

  @override
  String get syncMakeHubHint =>
      'For the phone that holds the shop\'s products, prices and customers.';

  @override
  String get syncJoinShop => 'Join a shop';

  @override
  String get syncJoinShopHint =>
      'For a second phone: it gets the shop\'s data from the main device.';

  @override
  String get syncOneDeviceTitle => 'License for one device';

  @override
  String get syncOneDeviceText =>
      'This shop\'s license is for one device. To use Souqi on more phones, ask for a license for more devices.';

  @override
  String get syncMakeHubConfirmTitle => 'Make this phone the main device?';

  @override
  String get syncMakeHubConfirmText =>
      'Nothing on this phone changes: it keeps all its data. The shop\'s other phones will get their data from it. While it shares, a notification stays on.';

  @override
  String get syncMakeHubConfirm => 'Make main device';

  @override
  String get syncNeedsLocalNetwork =>
      'Souqi needs the phone\'s permission to reach devices on the shop\'s Wi-Fi. Allow it, then try again.';

  @override
  String syncHubListening(String address) {
    return 'The other phones reach it at $address';
  }

  @override
  String get syncHubNoWifi =>
      'No Wi-Fi: connect this phone to the shop\'s Wi-Fi or turn on its hotspot.';

  @override
  String get syncNotRunning =>
      'Syncing is not running. Close Souqi and open it again.';

  @override
  String syncHubConnected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices are connected now',
      one: '1 device is connected now',
      zero: 'No other device is connected now',
    );
    return '$_temp0';
  }

  @override
  String syncSeats(int used, int max) {
    return 'Devices in use: $used of $max';
  }

  @override
  String get syncSeatsFull =>
      'Every device of your license is in use. Remove a device to add another.';

  @override
  String get syncDevicesSection => 'Devices of the shop';

  @override
  String get syncThisDevice => 'This device';

  @override
  String get syncMainDevice => 'Main device';

  @override
  String get syncDeviceRemoved => 'Removed';

  @override
  String get syncDeviceNoName => 'Device without a name';

  @override
  String syncDeviceNo(int number) {
    return 'Device $number';
  }

  @override
  String syncDevicePrefix(String prefix) {
    return 'Prefix $prefix';
  }

  @override
  String syncDeviceApp(String version) {
    return 'Souqi $version';
  }

  @override
  String syncLastSeen(String when) {
    return 'Last seen $when';
  }

  @override
  String get syncNeverSeen => 'Not seen yet';

  @override
  String get syncAgoNow => 'just now';

  @override
  String syncAgoMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String syncAgoHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String syncAgoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: 'yesterday',
    );
    return '$_temp0';
  }

  @override
  String get syncRemoveDevice => 'Remove from the shop';

  @override
  String syncRemoveConfirmTitle(String name) {
    return 'Remove «$name» from the shop?';
  }

  @override
  String get syncRemoveConfirmText =>
      'It stops syncing. What it sold stays on it. Its place is free again for another device.';

  @override
  String get syncRemoveConfirm => 'Remove';

  @override
  String syncRemovedDone(String name) {
    return '«$name» was removed from the shop.';
  }

  @override
  String get syncAddDevice => 'Add a device';

  @override
  String get syncAddNeedsWifi =>
      'To add a device, connect this phone to the shop\'s Wi-Fi or turn on its hotspot.';

  @override
  String get syncKeepReachableTitle => 'Keep the main device reachable';

  @override
  String get syncKeepReachableText =>
      'The other phones only get changes while Souqi runs on this phone, so its notification must stay on. If the phone has a battery saver that closes apps, exempt Souqi from it.';

  @override
  String get syncStopSharing => 'Stop sharing';

  @override
  String get syncStopSharingHint =>
      'This phone works on its own again, with all its data.';

  @override
  String get syncStopBlockedTitle => 'Remove the other devices first';

  @override
  String syncStopBlockedText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count other devices are still part of the shop. Remove them from the shop first, then stop sharing.',
      one: '1 other device is still part of the shop. Remove it from the shop first, then stop sharing.',
    );
    return '$_temp0';
  }

  @override
  String get syncStopConfirmTitle => 'Stop sharing?';

  @override
  String get syncStopConfirmText =>
      'This phone keeps all its data and works on its own again. No other phone can get the shop\'s data from it until you make it the main device again.';

  @override
  String syncClientHub(String name) {
    return 'Main device: $name';
  }

  @override
  String syncHubAddress(String address) {
    return 'Address: $address';
  }

  @override
  String get syncStateSearching => 'Looking for the main device on the Wi-Fi…';

  @override
  String get syncStateConnecting => 'Connecting to the main device…';

  @override
  String get syncStateSyncing => 'Getting the shop\'s changes…';

  @override
  String get syncStateUpToDate => 'Up to date with the main device.';

  @override
  String get syncStateOffline =>
      'The main device cannot be reached now. This phone keeps selling and tries again by itself. Check that both phones are on the shop\'s Wi-Fi.';

  @override
  String get syncProblemRemoved =>
      'This phone was removed from the shop on the main device, so it no longer gets changes. To use it in the shop again: leave the shop, then join again.';

  @override
  String get syncProblemNotKnown =>
      'The main device does not know this phone. It may have been set up again, or it stopped sharing. Leave the shop, then join again.';

  @override
  String get syncProblemBehind =>
      'This phone was away for too long and missed too many changes. Leave the shop, then join again to get a fresh copy.';

  @override
  String get syncProblemUpdate =>
      'This phone and the main device have different versions of Souqi. Update Souqi on the older one, then tap “Sync now”.';

  @override
  String get syncProblemRechecking => 'Asking the main device again…';

  @override
  String syncLastSynced(String ago, String time) {
    return 'Last synced $ago ($time)';
  }

  @override
  String get syncNeverSynced => 'Not synced yet';

  @override
  String syncWaitingRows(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes are waiting to be applied',
      one: '1 change is waiting to be applied',
    );
    return '$_temp0';
  }

  @override
  String get syncNow => 'Sync now';

  @override
  String get syncLeaveShop => 'Leave the shop';

  @override
  String get syncLeaveShopHint =>
      'This phone works on its own again and keeps what it has.';

  @override
  String get syncLeaveConfirmTitle => 'Leave the shop?';

  @override
  String get syncLeaveConfirmText =>
      'This phone keeps the copy of the shop it has now and the sales it made. It becomes a phone on its own again and no longer gets changes from the main device.';

  @override
  String get syncLeaveConfirm => 'Leave';

  @override
  String get syncAddScanHint =>
      'On the other phone open Settings → Devices & sync → Join a shop, and scan this code.';

  @override
  String get syncAddTypedTitle => 'Or type it in on the other phone';

  @override
  String get syncAddressLabel => 'Address';

  @override
  String get syncPortLabel => 'Port';

  @override
  String get syncCodeLabel => 'Code';

  @override
  String syncAddExpiresIn(String time) {
    return 'This code works for $time more, for one device.';
  }

  @override
  String get syncAddExpired => 'This code is over. Make a new one.';

  @override
  String get syncAddUsed =>
      'This code was used, but no device was added. Make a new one to try again.';

  @override
  String syncAddCopying(String name) {
    return 'Sending the shop\'s data to «$name»… Keep both phones open.';
  }

  @override
  String syncAddNotAdded(String name) {
    return '«$name» was not added.';
  }

  @override
  String syncAddAdded(String name) {
    return '«$name» was added to the shop.';
  }

  @override
  String get syncNewCode => 'New code';

  @override
  String syncApproveTitle(String name) {
    return 'Add «$name» to this shop?';
  }

  @override
  String syncApproveTitleModel(String name, String model) {
    return 'Add «$name» ($model) to this shop?';
  }

  @override
  String get syncApproveText =>
      'It gets a copy of the shop\'s data and can sell for cash. Only add a phone you know.';

  @override
  String get syncApproveAdd => 'Add';

  @override
  String get syncApproveDeny => 'Don\'t add';

  @override
  String get syncJoinIntro =>
      'On the main device open Settings → Devices & sync → Add a device. Then scan the code it shows.';

  @override
  String get syncJoinScan => 'Scan the code';

  @override
  String get syncJoinType => 'Type the code instead';

  @override
  String get syncJoinTypeHint =>
      'Type what the main device shows under the code.';

  @override
  String get syncJoinPortHint =>
      'Leave empty unless the main device shows another one';

  @override
  String get syncJoinNotACode =>
      'This is not the main device\'s code. Scan the code shown under “Add a device”.';

  @override
  String get syncJoinTypedInvalid =>
      'Check the address and the code: something is not right.';

  @override
  String get syncJoinConfirmTitle => 'Replace this phone\'s data?';

  @override
  String get syncJoinConfirmText =>
      'Joining REPLACES this phone\'s data with the shop\'s. First a full backup of this phone is made and saved to Download/Souqi/Backups. Cancel keeps everything.';

  @override
  String get syncJoinBackUpAndJoin => 'Back up and join';

  @override
  String get syncJoinBackupSavedTitle => 'The backup is saved';

  @override
  String get syncJoinBackupSavedText =>
      'Everything that was on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Continue” replaces this phone\'s data with the shop\'s; Cancel keeps everything.';

  @override
  String get syncJoinBackupFailed =>
      'The backup could not be made, so this phone did not join. Nothing was changed.';

  @override
  String get syncJoinProgressTitle => 'Joining the shop';

  @override
  String get syncJoinStepAsking => 'Waiting for “Add” on the main device';

  @override
  String get syncJoinStepCopying => 'Getting the shop\'s data';

  @override
  String syncJoinStepCopyingPercent(int percent) {
    return 'Getting the shop\'s data — $percent%';
  }

  @override
  String get syncJoinStepChecking => 'Checking the copy';

  @override
  String get syncJoinStepReplacing => 'Replacing this phone\'s data';

  @override
  String get syncJoinKeepOpen =>
      'Keep both phones open and close to each other.';

  @override
  String get syncJoinFailNotFound =>
      'The main device did not answer. The code may be wrong or over, or the two phones are not on the same Wi-Fi. Nothing on this phone was changed.';

  @override
  String get syncJoinFailDeclined =>
      'The main device did not add this phone. Nothing on this phone was changed.';

  @override
  String get syncJoinFailFull =>
      'The shop has no free place for another device. Remove a device on the main device, or ask for a license for more devices. Nothing on this phone was changed.';

  @override
  String get syncJoinFailVersion =>
      'This phone and the main device have different versions of Souqi. Update Souqi on the older one and try again. Nothing on this phone was changed.';

  @override
  String get syncJoinFailLost =>
      'The connection was lost before the shop\'s data arrived. Nothing on this phone was changed. Keep both phones close and try again.';

  @override
  String get syncJoinFailOther =>
      'Joining did not work. Nothing on this phone was changed.';

  @override
  String get syncJoinAlreadyPaired => 'This phone already belongs to a shop.';

  @override
  String get syncJoinedTitle => 'This phone joined the shop';

  @override
  String syncJoinedText(String shop) {
    return 'This phone now shows the data of «$shop» and sells for cash. What it held before is in the backup in Download/Souqi/Backups.';
  }

  @override
  String get syncJoinedTextNoName =>
      'This phone now shows the shop\'s data and sells for cash. What it held before is in the backup in Download/Souqi/Backups.';

  @override
  String get syncJoinFailedTitle => 'Joining did not work';

  @override
  String get syncJoinFailedText =>
      'This phone\'s data could not be replaced, so everything was put back as it was. Nothing was lost.';

  @override
  String get syncChipSynced => 'Synced';

  @override
  String get syncChipSyncing => 'Syncing…';

  @override
  String get syncChipOffline => 'Offline';

  @override
  String get syncChipAttention => 'Needs attention';

  @override
  String syncChipHub(int count) {
    return 'Main device · $count connected';
  }

  @override
  String get syncAddConnecting => 'A phone is asking to join…';

  @override
  String get auditLinkRepair => 'Old links in the log cleared (app update)';

  @override
  String auditDetailLinks(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count links',
      one: '1 link',
    );
    return '$_temp0';
  }

  @override
  String get hubOnlyCardCodes =>
      'This device sells the cards the main device hands it. Stock is loaded and managed on the main device.';

  @override
  String get hubOnlySettingsDetail =>
      'The greyed settings belong to the whole shop. This device\'s own settings — printer, language, backup — are changed here.';

  @override
  String get hubOnlyPinChoose =>
      'The shop\'s PIN is chosen on the main device. Set one there first.';

  @override
  String get hubOnlyPinForgot =>
      'Forgot the PIN? It is reset on the main device.';

  @override
  String get reportDeviceAll => 'All devices';

  @override
  String reportDeviceRemoved(String device) {
    return '$device (removed)';
  }

  @override
  String reportDeviceLine(String device) {
    return 'Device: $device';
  }

  @override
  String get reportDeviceOwnNote =>
      'This phone\'s figures only. The whole shop\'s figures are on the main device.';

  @override
  String get reportDeviceShiftsNote =>
      'This phone\'s shifts only. The shifts of every device are on the main device.';

  @override
  String get reportDeviceBalancesNote =>
      'Balances of the whole shop, as this phone last received them from the main device.';

  @override
  String get reportDeviceDebtorsNote =>
      'Customers with entries made on this device. Each balance is the customer\'s full balance in the shop.';

  @override
  String get reportDeviceDebtStatsNote =>
      'New debt and payments are this device\'s. What customers owe is the whole shop\'s.';

  @override
  String get reportDeviceArchivedNote =>
      'Archived days are not counted when one device is chosen.';

  @override
  String get auditSyncConflict => 'Two devices changed the same thing';

  @override
  String get auditSyncDuplicate => 'Barcode or code already in use — left out';

  @override
  String get auditSyncDropped =>
      'Not kept: it belonged to something deleted on the main device';

  @override
  String get auditSyncOverLimit =>
      'Credit sale on another device went over the limit';

  @override
  String get auditHubAbsenceExtend =>
      'Selling extended without the main device';

  @override
  String get auditBackupHandover =>
      'Automatic backup handed over to the main device';

  @override
  String get auditDeviceUnsentLost =>
      'A device left with work that was not uploaded';

  @override
  String get hubOnlyNeedsHub =>
      'This sale is already on the main device. To correct or void it, this device must be connected to the main device right now (same Wi-Fi).';

  @override
  String syncUpChipWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count waiting',
      one: '1 waiting',
    );
    return '$_temp0';
  }

  @override
  String syncUpWaitingToUpload(int count) {
    return 'Waiting to upload: $count';
  }

  @override
  String get syncUpAllOnHub => 'Everything is on the main device';

  @override
  String syncUpLastUpload(String ago, String time) {
    return 'Last complete upload $ago ($time)';
  }

  @override
  String syncUpDevicePending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count waiting to upload',
      one: '1 waiting to upload',
    );
    return '$_temp0';
  }

  @override
  String get syncUpDeviceAllUploaded => 'Everything uploaded';

  @override
  String get syncUpDeviceUnknown =>
      'Uploads not known yet — update Souqi on that device';

  @override
  String syncUpDeviceHeld(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records arrived incomplete and wait for the rest',
      one: '1 record arrived incomplete and waits for the rest',
    );
    return '$_temp0';
  }

  @override
  String get syncUpChecking => 'Checking what this device still has to send…';

  @override
  String syncUpRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records on «$name» have not reached the main device. If you remove the device now, they will not be in the shop\'s books.',
      one:
          '1 record on «$name» has not reached the main device. If you remove the device now, it will not be in the shop\'s books.',
    );
    return '$_temp0';
  }

  @override
  String syncUpRemoveHeard(String when) {
    return 'The device was last heard from $when; anything it sold since is not counted here and would be lost too.';
  }

  @override
  String get syncUpRemoveNotConnected =>
      'The device is not connected now; anything it sold since it last synced is not counted here and would be lost too.';

  @override
  String syncUpRemoveUnknown(String name) {
    return 'It is not known how much on «$name» has not reached the main device. If you remove the device now, whatever it has not sent will not be in the shop\'s books.';
  }

  @override
  String syncUpRemoveNotHere(String name) {
    return '«$name» is not connected now, so it cannot be asked. When it was last heard from, it had sent everything.';
  }

  @override
  String get syncUpLostTick =>
      'I understand: what has not reached the main device is lost to the shop.';

  @override
  String get syncUpRemoveAnyway => 'Remove anyway';

  @override
  String get syncUpLeaveBlockedTitle => 'Not everything is on the main device';

  @override
  String syncUpLeaveUnsent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records have not reached the main device yet. If this phone leaves the shop now, they will not be in the shop\'s books.',
      one: '1 record has not reached the main device yet. If this phone leaves the shop now, it will not be in the shop\'s books.',
    );
    return '$_temp0';
  }

  @override
  String get syncUpLeaveHow =>
      'Bring this phone onto the shop\'s Wi-Fi near the main device and tap “Sync now”. It can leave as soon as everything has arrived.';

  @override
  String get syncUpLeaveAllSent =>
      'Everything has reached the main device now. This phone can leave the shop.';

  @override
  String get syncUpLeaveAnyway => 'Leave anyway';

  @override
  String get syncUpLeavePinReason =>
      'Enter the PIN to leave the shop without uploading everything.';

  @override
  String get syncUpEntryNeedsHub =>
      'This entry is already on the main device. To reverse it, this device must be connected to the main device right now (same Wi-Fi).';

  @override
  String get hubAbsenceBlockedTitle => 'Selling is stopped on this device';

  @override
  String hubAbsenceBlocked(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'This device has not reached the main device for $days days.',
      one: 'This device has not reached the main device for 1 day.',
      zero: 'This device has not reached the main device for too long.',
    );
    return '$_temp0 Connect it to the shop\'s Wi-Fi, or ask the owner.';
  }

  @override
  String get hubAbsenceBlockedDetail =>
      'Nothing is lost: everything on this device can still be opened, printed and backed up, and what it has not sent yet goes to the main device as soon as the two connect.';

  @override
  String hubAbsenceExtendAction(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Owner: allow $days more days',
      one: 'Owner: allow 1 more day',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceExtendReason =>
      'Enter the PIN to let this device sell without the main device.';

  @override
  String get hubAbsenceExtendConfirmTitle => 'Let this device go on selling?';

  @override
  String hubAbsenceExtendConfirm(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          'This device will sell for $days more days without the main device.',
      one: 'This device will sell for 1 more day without the main device.',
    );
    return '$_temp0 This is written to the activity log.';
  }

  @override
  String get hubAbsenceExtendConfirmYes => 'Allow';

  @override
  String hubAbsenceExtendDone(String date) {
    return 'This device may sell until $date.';
  }

  @override
  String hubAbsenceCountdown(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days days left: connect this device to the main device.',
      one: '1 day left: connect this device to the main device.',
      zero: 'Last day: connect this device to the main device today, or it stops selling.',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceDismiss => 'Hide for today';

  @override
  String get hubAbsenceSettingsSection => 'The shop\'s other devices';

  @override
  String get hubAbsenceSettingTitle => 'Stop selling without the main device';

  @override
  String get hubAbsenceSettingHint =>
      'A device that has not reached the main device for this long stops selling until it connects again. The owner can allow more days on that device.';

  @override
  String get creditOfflineRuleTitle => 'Credit sales over the limit';

  @override
  String get creditOfflineRuleHint =>
      'When a sale takes a customer over their credit limit — on every device, connected or not. With approval, a device that has not synced for over an hour also asks for every credit sale to a customer with a limit.';

  @override
  String get creditOfflineRuleWarn => 'Warn only';

  @override
  String get creditOfflineRuleStrict => 'Require a manager\'s approval';

  @override
  String creditOfflineBalanceAsOf(String time) {
    return 'Balance as of $time — this device is offline';
  }

  @override
  String get creditOfflineBalanceUnknown =>
      'This device is offline — the balance may be out of date';

  @override
  String get creditOfflineApprovalNotice =>
      'This device has not synced for over an hour. A sale on credit to this customer needs a manager\'s approval.';

  @override
  String get creditOfflineApproveAndSave => 'Approve and save';

  @override
  String get creditOfflinePinReason =>
      'Enter the PIN to sell on credit while this device is offline.';

  @override
  String get creditOfflineConfirmTitle => 'Sell on credit while offline?';

  @override
  String get auditDetailOfflineRule => 'Offline device: approved';

  @override
  String auditDetailUntil(String date) {
    return 'until $date';
  }

  @override
  String get clientJobsReportNote =>
      'The daily debt report is made on the main device, which has the whole shop\'s figures. It does not run on this device.';

  @override
  String get clientJobsSummaryNote =>
      'The daily summary comes from the main device, which has the whole shop\'s figures. It does not run on this device.';

  @override
  String get clientJobsRunsOnMain => 'Runs on the main device';

  @override
  String get clientJobsBackupNote =>
      'Automatic backup runs on the main device. This device backs itself up only while it holds sales the main device has not received.';

  @override
  String clientJobsBackupWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count waiting for the main device — backup still on',
      one: '1 waiting for the main device — backup still on',
    );
    return '$_temp0';
  }

  @override
  String get clientJobsBackupDone =>
      'All uploaded to the main device — automatic backup is off here';

  @override
  String devicePrefixTaken(String prefix) {
    return 'A device of the shop uses or has used $prefix. Choose a different one.';
  }

  @override
  String leaseNoneHere(String name) {
    return '$name: no cards left on this device. More come when it reaches the main device.';
  }

  @override
  String leaseShortHere(String name, String wanted, String available) {
    return '\"$name\": $wanted wanted, $available on this device';
  }

  @override
  String get leaseNoneHereShort => 'None on this device';

  @override
  String leaseHere(String count) {
    return 'On this device: $count';
  }

  @override
  String get hubOnlyBeingCorrected =>
      'Another device of the shop is not finished with this entry. Try again once that device has connected.';

  @override
  String get auditCodeLease => 'Cards handed to a device';

  @override
  String get auditCodeLeaseReturn => 'Cards returned by a device';

  @override
  String get auditCodeLeaseRecall =>
      'Handing cards to a device stopped or resumed';

  @override
  String get auditCodeLeaseFrozen => 'Cards frozen with a removed device';

  @override
  String get auditCodeLeaseRelease =>
      'Frozen cards released to the main device';

  @override
  String get auditCodeLeaseKeep => 'Frozen cards kept frozen';

  @override
  String get auditCodeLateSale => 'Card sales of a removed device recorded';

  @override
  String get auditCodeSoldTwice => 'A card was sold twice';

  @override
  String get auditSyncProductKept =>
      'Deleted product kept: sold on another device';

  @override
  String get auditSyncSoldDeleted =>
      'Sale of a product deleted on the main device';

  @override
  String get auditReviewDecision => 'Review list: decision';

  @override
  String get devicePrefixNeedsHub =>
      'The main device gives the prefix. Connect this device to the main device, then change it.';

  @override
  String get reverseHeldElsewhere =>
      'Another device is not finished with this entry. Try again once it has connected to the main device.';

  @override
  String reverseHeldBy(String name) {
    return '«$name» is not finished with this entry. Try again once it has connected to the main device.';
  }

  @override
  String get reverseAlreadyDone =>
      'This entry was already reversed on another device.';

  @override
  String syncStopCodesText(String count) {
    return 'Cards frozen with removed devices: $count. They become cards of this phone again. If one of those devices is still selling, the same card would be sold twice.';
  }

  @override
  String syncRemoveCodesText(String count, String name) {
    return 'Unsold cards «$name» still holds: $count. They are frozen — nobody sells them — until you decide about them in Card stock.';
  }

  @override
  String get reviewFieldName => 'Name';

  @override
  String get reviewFieldPrice => 'Price';

  @override
  String get reviewFieldCost => 'Cost';

  @override
  String get reviewFieldLimit => 'Credit limit';

  @override
  String get reviewFieldBarcode => 'Barcode';

  @override
  String get reviewFieldCode => 'Code';

  @override
  String get reviewFieldPhone => 'Phone';

  @override
  String get reviewFieldOther => 'other details';

  @override
  String get reviewListSeparator => ', ';

  @override
  String get reviewNameless => '(no name)';

  @override
  String reviewConflictTitle(String label) {
    return '«$label» was changed on two devices';
  }

  @override
  String reviewConflictText(String fields) {
    return 'The later change was kept. What lost: $fields.';
  }

  @override
  String get reviewConflictRestore => 'Put back what lost';

  @override
  String reviewDuplicateTitle(String label) {
    return '«$label» was saved without a value';
  }

  @override
  String reviewDuplicateText(String field, String value) {
    return '$field $value is already used by another one, so this one went without it.';
  }

  @override
  String get reviewDuplicateRestore => 'Give it to this one';

  @override
  String reviewOverLimitTitle(String customer) {
    return '«$customer» is over the credit limit';
  }

  @override
  String reviewOverLimitText(String balance, String limit) {
    return 'Credit sales from more than one device added up. Balance: $balance · Limit: $limit';
  }

  @override
  String reviewProductKeptTitle(String name) {
    return '«$name» was deleted here and sold on another device';
  }

  @override
  String get reviewProductKeptText =>
      'The product was kept so that the sale stands, and switched off.';

  @override
  String get reviewProductKeptRestore => 'Put it on sale again';

  @override
  String reviewSoldDeletedTitle(String name) {
    return '«$name» was sold after it was deleted';
  }

  @override
  String get reviewSoldDeletedText =>
      'The sale stands. The product is no longer in the catalog.';

  @override
  String reviewExtendTitle(String name) {
    return '«$name» kept selling without the main device';
  }

  @override
  String reviewExtendText(String date) {
    return 'It was allowed to sell until $date.';
  }

  @override
  String reviewApprovedBy(String name) {
    return 'Approved by $name.';
  }

  @override
  String reviewFrozenTitle(String name) {
    return 'Cards frozen with «$name»';
  }

  @override
  String leaseFrozenText(String count) {
    return 'It was removed before it could be reached. Cards it held: $count. They are frozen because it may have sold some of them.';
  }

  @override
  String get leaseRelease => 'Release to this device';

  @override
  String get leaseKeepFrozen => 'Keep frozen';

  @override
  String reviewTwiceTitle(String name) {
    return 'A card of «$name» was sold twice';
  }

  @override
  String reviewTwiceText(String first, String second) {
    return 'Invoices $first and $second. The first sale stands in the books; settle the second with the customer.';
  }

  @override
  String get leaseReleaseTitle => 'Release the frozen cards?';

  @override
  String get leaseKeepTitle => 'Keep the cards frozen?';

  @override
  String leaseReleaseText(String name) {
    return 'They become cards of this device again and can be sold. If «$name» sold some of them while it was away, those cards would be sold twice — the app tells you if that device is heard from again. Release them only if the device is lost for good or was reset.';
  }

  @override
  String leaseKeepText(String name) {
    return 'Nobody sells them. If «$name» is heard from again, the cards it sold are recorded as sold. You can release the rest later from Card stock.';
  }

  @override
  String get leasePinReason =>
      'Enter the PIN to decide about the frozen cards.';

  @override
  String get leaseReleasedSnack => 'The cards are back in this device\'s stock';

  @override
  String get leaseKeptSnack => 'The cards stay frozen';

  @override
  String get reviewTitle => 'To review';

  @override
  String get reviewHomeText =>
      'What the app decided when the devices\' work met';

  @override
  String get reviewEmpty =>
      'Nothing to review.\n\nWhen two devices change the same thing, what the app decided is listed here.';

  @override
  String get reviewIntro =>
      'What the app decided on its own when the devices\' work met. Keep it as it is, or put back what lost.';

  @override
  String get reviewKeptSnack => 'Kept as it is';

  @override
  String get reviewRestoredSnack => 'Put back. It goes to every device.';

  @override
  String get reviewGoneSnack =>
      'It is not there any more. Removed from the list.';

  @override
  String get reviewRefusedSnack =>
      'Could not be put back: the value is in use elsewhere.';

  @override
  String reviewDeviceLine(String name) {
    return 'Device: $name';
  }

  @override
  String get reviewSeen => 'OK';

  @override
  String get reviewKeep => 'Keep';

  @override
  String leaseTakeBackTitle(String name) {
    return 'Take the cards back from «$name»?';
  }

  @override
  String get leaseTakeBackText =>
      'The cards it has not sold return to this device the next time it connects, and it is handed no more until you give it cards again. Until it connects it can still sell the ones it holds.';

  @override
  String get leaseTakeBack => 'Take its cards back';

  @override
  String get leaseTakeBackSnack =>
      'Its unsold cards come back when it connects';

  @override
  String get leaseGiveAgainSnack => 'It is handed cards again when it connects';

  @override
  String get leaseDevicesTitle => 'Cards on each device';

  @override
  String get leaseThisDevice => 'This device (main)';

  @override
  String get leaseRemovedTag => 'removed';

  @override
  String leaseCountsHub(String sold, String free) {
    return 'Sold: $sold · Left: $free';
  }

  @override
  String leaseCounts(String leased, String sold, String free) {
    return 'Handed over: $leased · Sold: $sold · Left: $free';
  }

  @override
  String leaseFrozenCount(String count) {
    return 'Frozen: $count';
  }

  @override
  String get leaseHeldNote => 'Cards taken back — it is handed none';

  @override
  String get leaseGiveAgain => 'Give it cards again';

  @override
  String get leaseSizeNone => 'No cards are handed to the other devices';

  @override
  String leaseSizeLabel(String count) {
    return 'Cards handed at a time, per product: $count';
  }

  @override
  String get leaseSizeChange => 'Change how many';

  @override
  String get leaseSizeOptionNone => 'None';

  @override
  String get leaseSizeHint =>
      'A connected device gets more when it has sold half. It sells the cards it holds without the network.';

  @override
  String get diagConnTitle => 'Check the connection';

  @override
  String get diagConnHint =>
      'Shows whether the shop\'s devices can reach each other and what stands in the way. It changes nothing.';

  @override
  String get diagConnAgain => 'Check again';

  @override
  String get diagConnCopy => 'Copy the report';

  @override
  String get diagConnCopied =>
      'The report was copied. Paste it into a message to support.';

  @override
  String get diagConnChecking => 'Checking…';

  @override
  String get diagConnSearching => 'Looking for the main device on the Wi-Fi…';

  @override
  String get diagConnReadOnly => 'This page only looks. It changes nothing.';

  @override
  String get diagConnClientOk => 'This device is connected to the main device.';

  @override
  String get diagConnNoWifi => 'This device is not on a Wi-Fi.';

  @override
  String get diagConnNoWifiHint =>
      'Connect it to the shop\'s Wi-Fi — the same one the main device is on — or to the main device\'s hotspot.';

  @override
  String get diagConnNoPermission =>
      'Souqi is not allowed to reach devices on the Wi-Fi.';

  @override
  String get diagConnNoPermissionHint =>
      'In the phone\'s settings open Apps → Souqi → Permissions and allow “Nearby devices”.';

  @override
  String get diagConnBlocked =>
      'The main device is on this Wi-Fi, but it cannot be reached.';

  @override
  String get diagConnBlockedHint =>
      'The router does not let devices talk to each other (often called AP isolation / guest network). Use the main Wi-Fi, not the guest one.';

  @override
  String get diagConnBlockedHotspot =>
      'Another way: turn on the hotspot of the main device and connect this device to it.';

  @override
  String get diagConnNotFound => 'The main device was not found on this Wi-Fi.';

  @override
  String get diagConnNotFoundHint =>
      'Check that the main device is on, that Souqi is open on it, and that both devices are on the same Wi-Fi (not the guest one).';

  @override
  String diagConnBatteryHint(String notice) {
    return 'If the notification “$notice” is gone on the main device, a battery saver has closed Souqi there. Open Souqi on it again and exempt it from battery saving.';
  }

  @override
  String get diagConnStranger =>
      'A device answers at the main device\'s address, but it is not this shop\'s main device.';

  @override
  String get diagConnStrangerHint =>
      'The main device may have another address now: this device goes on looking by itself. If the main device was set up again, this device has to leave the shop and join it again.';

  @override
  String get diagConnKeepsSelling =>
      'This device keeps selling. What it sells is sent as soon as the main device is reached.';

  @override
  String get diagConnSlow =>
      'The Wi-Fi between the two devices is slow. Syncing takes longer; nothing is lost. Moving closer to the router helps.';

  @override
  String get diagConnHubOk => 'The other devices can reach this device.';

  @override
  String get diagConnHubNobody =>
      'No other device is connected right now. On a device that should be, open “Check the connection”: it says what stands in the way.';

  @override
  String get diagConnServiceOff =>
      'The notification that keeps this device reachable is off.';

  @override
  String get diagConnServiceOffHint =>
      'Android or a battery saver stopped it. With the screen off the other devices cannot reach this device. Close Souqi and open it again, then exempt Souqi from battery saving in the phone\'s settings.';

  @override
  String diagConnFactWifi(String address) {
    return 'Address on the Wi-Fi: $address';
  }

  @override
  String get diagConnFactNoWifi => 'Wi-Fi: not connected';

  @override
  String get diagConnFactHotspot => 'This device runs the hotspot.';

  @override
  String diagConnFactGateway(String address) {
    return 'Router: $address';
  }

  @override
  String diagConnFactAt(String address) {
    return 'Connected at $address';
  }

  @override
  String diagConnFactLastAt(String address) {
    return 'Last reached at $address';
  }

  @override
  String diagConnFactFoundBy(String how) {
    return 'Found by: $how';
  }

  @override
  String get diagConnStepLastKnown => 'Last address';

  @override
  String get diagConnStepNsd => 'Announcement on the Wi-Fi';

  @override
  String get diagConnStepGateway => 'Hotspot address';

  @override
  String get diagConnStepProbe => 'Search of the network';

  @override
  String get diagConnStepManual => 'Typed address';

  @override
  String diagConnRoundTrip(String ms) {
    return 'Answer time: $ms ms';
  }

  @override
  String get diagConnNoAnswer =>
      'The main device did not answer the test in time. It may be busy; check again in a moment.';

  @override
  String get diagConnClockSame => 'The two clocks agree.';

  @override
  String diagConnClockAhead(String time) {
    return 'This device\'s clock is $time ahead of the main device\'s.';
  }

  @override
  String diagConnClockBehind(String time) {
    return 'This device\'s clock is $time behind the main device\'s.';
  }

  @override
  String get diagConnClockMeaning =>
      'Nothing to fix: times on receipts follow the main device.';

  @override
  String diagConnDurSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seconds',
      one: '1 second',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String diagConnVersions(String mine, String hub) {
    return 'Souqi on this device: $mine · on the main device: $hub';
  }

  @override
  String diagConnVersionMine(String version) {
    return 'Souqi on this device: $version';
  }

  @override
  String diagConnPhone(String model, String sdk) {
    return 'Phone: $model, Android API $sdk';
  }

  @override
  String get diagConnSearchTitle => 'What the last search found';

  @override
  String get diagConnNoSearch => 'No search has finished yet.';

  @override
  String diagConnTryAnswered(String how, String address) {
    return '$how ($address): answered';
  }

  @override
  String diagConnTryNoAnswer(String how, String address) {
    return '$how ($address): no answer';
  }

  @override
  String diagConnTryRefused(String how, String address) {
    return '$how ($address): answered, but is not this shop\'s main device';
  }

  @override
  String get diagConnWalkNothing =>
      'Search of the network: no address answered';

  @override
  String get diagConnSectionSync => 'Sync';

  @override
  String diagConnHubAddresses(String addresses) {
    return 'Addresses: $addresses';
  }

  @override
  String diagConnHubPort(String port) {
    return 'Port: $port';
  }

  @override
  String get diagConnNoticeOn => 'The notification that keeps it reachable: on';

  @override
  String get diagConnNoticeOff =>
      'The notification that keeps it reachable: off';

  @override
  String get diagConnBatteryOk => 'Battery saving: Souqi is exempt';

  @override
  String get diagConnBatteryRisk =>
      'Battery saving: Souqi is not exempt — the phone may close it with the screen off';

  @override
  String get diagConnAnnounced => 'Announced on the Wi-Fi: yes';

  @override
  String get diagConnNotAnnounced =>
      'Announced on the Wi-Fi: no — the devices find this one by its address';

  @override
  String diagConnDevConnectedFrom(String address) {
    return 'Connected now, from $address';
  }

  @override
  String get diagConnDevConnected => 'Connected now';

  @override
  String diagConnDevSeenFrom(String when, String address) {
    return 'Last seen $when, from $address';
  }

  @override
  String diagConnSkewDeviceOlder(String name, String theirs, String mine) {
    return '«$name» needs the update: it has Souqi $theirs, this device has $mine. Update Souqi on that device. Both keep selling; its sales arrive after the update.';
  }

  @override
  String diagConnSkewHubOlder(String name, String theirs, String mine) {
    return '«$name» has a newer Souqi ($theirs); this device has $mine. Update Souqi on this device. Both keep selling; its sales arrive after the update.';
  }

  @override
  String diagConnSkewUnknown(String name) {
    return '«$name» has another version of Souqi and cannot sync. Update Souqi on both devices. Both keep selling meanwhile.';
  }

  @override
  String diagConnSkewUpdateThis(String hub, String mine) {
    return 'The main device has Souqi $hub; this device has $mine. Update Souqi on this device. It keeps selling; its sales go up after the update.';
  }

  @override
  String diagConnSkewUpdateMain(String mine, String hub) {
    return 'This device has Souqi $mine; the main device has $hub. Update Souqi on the main device. Both keep selling; this device\'s sales go up after the update.';
  }

  @override
  String get diagConnReportTitle => 'Souqi — connection check';

  @override
  String get diagConnReportRoleMain => 'Role: main device';

  @override
  String diagConnReportRoleCounter(String number) {
    return 'Role: device $number of the shop';
  }

  @override
  String diagConnReportShop(String prefix) {
    return 'Shop: $prefix…';
  }

  @override
  String corrHeldBy(String name) {
    return '«$name» is not finished with this invoice. Try again once it has connected to the main device.';
  }

  @override
  String get corrHeldElsewhere =>
      'Another device is not finished with this invoice. Try again once it has connected to the main device.';

  @override
  String corrBusyBy(String name) {
    return '«$name» is not finished with this invoice. Try again once it has connected to this device.';
  }

  @override
  String get corrBusy =>
      'Another device of the shop is not finished with this invoice. Try again once that device has connected.';

  @override
  String get prodHandMenu => 'Hand it cards…';

  @override
  String prodHandTitle(String name) {
    return 'Hand cards to $name';
  }

  @override
  String get prodHandProduct => 'Card';

  @override
  String prodHandHas(String count) {
    return 'On the main device: $count';
  }

  @override
  String get prodHandCount => 'How many';

  @override
  String get prodHandHint =>
      'The cards are that device\'s at once: the main device no longer sells them, and the device gets them the next time it is reached.';

  @override
  String get prodHandHeld =>
      'Its cards were taken back. Handing it cards gives it cards again.';

  @override
  String get prodHandConfirm => 'Hand over';

  @override
  String prodHandTooMany(String count) {
    return 'The main device has only $count';
  }

  @override
  String get prodHandEnterNumber => 'Enter how many';

  @override
  String get prodHandNone => 'The main device has no cards it could hand over.';

  @override
  String prodHandDone(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count cards handed to $name.',
      one: '1 card handed to $name.',
    );
    return '$_temp0 It gets them the next time it is reached.';
  }

  @override
  String prodHandShort(String name, String given, String asked) {
    return 'Handed to $name: $given of the $asked asked for — the main device had no more.';
  }

  @override
  String get prodHandNothing =>
      'No cards were handed over: the main device has none left.';

  @override
  String get prodAuditHand => 'Cards handed to a device by hand';

  @override
  String prodAuditAsked(String count) {
    return 'Asked for: $count';
  }

  @override
  String get prodAuditGivenAgain => 'It is handed cards again';

  @override
  String get prodAuditRelinked => 'Sales of a deleted product linked';

  @override
  String prodAuditLines(String count) {
    return 'Lines linked: $count';
  }

  @override
  String get prodAuditMade => 'The product was made again';

  @override
  String get prodAuditOnSaleAgain => 'Put on sale again';

  @override
  String get prodAuditTwin =>
      'Two devices made the same product — it is one product';

  @override
  String get prodBringBack => 'Bring it back';

  @override
  String get prodSoldDeletedText =>
      'The sale stands, without a product. “Bring it back” puts the product in the catalog again and links what was sold of it.';

  @override
  String prodBroughtBackSnack(String name) {
    return '«$name» is back. Its sales are linked to it, on every device.';
  }

  @override
  String get reconAuditReconcile =>
      'A device checked everything against the main device';

  @override
  String reconAuditRows(String up, String down) {
    return 'Sent to the main device: $up · taken from it: $down';
  }

  @override
  String get reconStateChecking =>
      'Checking everything against the main device… This phone keeps selling meanwhile.';

  @override
  String get custTwinTitle => 'The same customer twice?';

  @override
  String custTwinByPhone(String name, String phone, String other) {
    return '«$name» was added with the phone number $phone. «$other» already has that number.';
  }

  @override
  String custTwinByName(String name) {
    return '«$name» was added again: a customer with this name and no phone number is already here.';
  }

  @override
  String get custTwinMerge => 'They are one — merge';

  @override
  String get custTwinKeep => 'They are two people';

  @override
  String custRenewedTwiceTitle(String account) {
    return 'Renewed on two devices: $account';
  }

  @override
  String custRenewedTwiceText(
    String customer,
    String first,
    String second,
    String date,
  ) {
    return '$customer: invoices $first and $second both renewed it while the devices were apart. Both sales stand, and it is now paid until $date.';
  }

  @override
  String custRenewedTwiceTextNoDate(
    String customer,
    String first,
    String second,
  ) {
    return '$customer: invoices $first and $second both renewed it while the devices were apart. Both sales stand.';
  }

  @override
  String custMergedSnack(String name) {
    return 'Merged into «$name». It can be undone on the customer\'s page.';
  }

  @override
  String custMergeNoteInto(String name) {
    return 'Merged with «$name»';
  }

  @override
  String custMergeNoteFrom(String name) {
    return 'Merged from «$name»';
  }

  @override
  String get custMergeNoteUndo => 'Merge undone';

  @override
  String get custMergePinReason => 'Merging customers';

  @override
  String custMergedIntoBanner(String name) {
    return 'Merged into «$name». Everything of this customer is there now.';
  }

  @override
  String custAbsorbedLine(String name) {
    return '«$name» was merged into this customer.';
  }

  @override
  String get custUndoMerge => 'Undo merge';

  @override
  String get custUndoMergeTitle => 'Undo the merge?';

  @override
  String custUndoMergeText(String name, String other) {
    return '«$name» becomes a customer of its own again and gets back what was moved to «$other»: accounts, invoices and the balance. Payments taken from «$other» since then stay with «$other».';
  }

  @override
  String get custUndoneSnack => 'The merge was undone.';

  @override
  String custUndoBlocked(String name) {
    return '«$name» was itself merged into another customer since. Undo that merge first.';
  }

  @override
  String get custUndoNothing => 'There is no merge to undo here any more.';

  @override
  String get custAuditTwin => 'Same customer on two devices';

  @override
  String get custAuditMerge => 'Customers merged';

  @override
  String get custAuditMergeUndo => 'Customer merge undone';

  @override
  String get custAuditDoubleRenewal => 'Account renewed on two devices';

  @override
  String custAuditMergedOne(String name) {
    return 'merged in: «$name»';
  }

  @override
  String custAuditOutOf(String name) {
    return 'taken out of «$name»';
  }

  @override
  String custAuditSameAs(String name) {
    return 'may be «$name»';
  }

  @override
  String get custAuditLate => 'arrived after the merge';

  @override
  String custAuditPaidUntil(String date) {
    return 'now paid until $date';
  }

  @override
  String get handinRemovedRefusal =>
      'This phone was removed from the shop. Use it on its own (Leave the shop) or join the shop again.';

  @override
  String get handinBannerTitle => 'This phone was removed from the shop';

  @override
  String handinBannerWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records are still only on this phone. Connect to the main device once more to hand them in.',
      one: '1 record is still only on this phone. Connect to the main device once more to hand it in.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerFinish =>
      'Connect to the main device once more so that it takes whatever this phone has not sent.';

  @override
  String handinBannerDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records were handed in to the main device. Nothing was lost.',
      one: '1 record was handed in to the main device. Nothing was lost.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerDoneNone =>
      'The main device has everything this phone recorded. Nothing was lost.';

  @override
  String handinBannerStranded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records are only on this phone: the main device no longer takes anything from it. They are still here — make a backup of this phone and tell the owner.',
      one: '1 record is only on this phone: the main device no longer takes anything from it. It is still here — make a backup of this phone and tell the owner.',
    );
    return '$_temp0';
  }

  @override
  String get handinLeaveHow =>
      'Connect to the main device first — it takes everything this phone has not sent. Bring this phone onto the shop\'s Wi-Fi near the main device and tap “Sync now”.';

  @override
  String get handinDeviceWaiting =>
      'What it has not sent comes in when it reaches the main device again.';

  @override
  String handinDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'It is handing in: $count documents received so far.',
      one: 'It is handing in: 1 document received so far.',
    );
    return '$_temp0';
  }

  @override
  String handinDeviceDone(String when) {
    return 'It handed in everything on $when.';
  }

  @override
  String handinRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records on «$name» have not reached the main device. They are not lost: the next time that phone reaches the main device it hands them in, and they show under “To review”.',
      one:
          '1 record on «$name» has not reached the main device. It is not lost: the next time that phone reaches the main device it hands it in, and it shows under “To review”.',
    );
    return '$_temp0';
  }

  @override
  String handinRemoveUnknown(String name) {
    return 'It is not known how much on «$name» has not reached the main device. Whatever it has not sent is not lost: the next time that phone reaches the main device it hands it in.';
  }

  @override
  String handinRemoveHeard(String when) {
    return 'The device was last heard from $when; anything it sold since is not counted here — it is handed in too.';
  }

  @override
  String get handinRemoveNotConnected =>
      'The device is not connected now; anything it sold since it last synced is not counted here — it is handed in too.';

  @override
  String get handinRemoveText =>
      'It stops syncing and can no longer sell in the shop. The next time it reaches the main device it hands in everything it has not sent — once — and is then closed. Its place is free again for another device.';

  @override
  String get handinRemoveTick =>
      'I understand: until that phone reaches the main device again, what it has not sent is not in the shop\'s books.';

  @override
  String handinReviewSale(String number) {
    return 'Invoice $number';
  }

  @override
  String handinReviewReturn(String number) {
    return 'Return $number';
  }

  @override
  String handinReviewVoid(String number) {
    return 'Invoice $number voided';
  }

  @override
  String handinReviewPayment(String number) {
    return 'Payment receipt $number';
  }

  @override
  String get handinReviewDebt => 'Debt ledger entry';

  @override
  String get handinReviewReversal => 'Debt ledger entry reversed';

  @override
  String handinReviewExpense(String label) {
    return 'Expense: $label';
  }

  @override
  String handinReviewExpenseEdited(String label) {
    return 'Expense edited: $label';
  }

  @override
  String handinReviewExpenseDeleted(String label) {
    return 'Expense deleted: $label';
  }

  @override
  String handinReviewShift(String number) {
    return 'Shift $number';
  }

  @override
  String handinReviewCards(String number) {
    return 'Cards sold on invoice $number';
  }

  @override
  String get handinReviewOther => 'Record of a removed device';

  @override
  String get handinReviewBody => 'Received from a removed device.';

  @override
  String get handinFactVoided => 'voided on that device';

  @override
  String get handinFactOpen => 'still open';

  @override
  String get handinFactChanged => 'changed on that device';

  @override
  String handinGroupText(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documents received from «$device», a removed device.',
      one: '1 document received from «$device», a removed device.',
    );
    return '$_temp0';
  }

  @override
  String handinOkAll(String device) {
    return 'OK for all of «$device»';
  }

  @override
  String handinOkAllSnack(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documents marked as seen',
      one: '1 document marked as seen',
    );
    return '$_temp0';
  }

  @override
  String handinConflictTitle(String label) {
    return '«$label» was changed on a removed device';
  }

  @override
  String handinConflictText(String fields) {
    return 'The change was not applied. What that device had: $fields.';
  }

  @override
  String get handinConflictRestore => 'Use that device\'s values';

  @override
  String handinFrozenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cards are frozen.',
      one: '1 card is frozen.',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRisk(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'If «$name» still sells these $count cards, every card released here and sold again is sold twice. Release them only when you are sure that phone will never sell again (it is in your hands, or it handed everything in).',
      one:
          'If «$name» still sells this 1 card, the card released here and sold again is sold twice. Release it only when you are sure that phone will never sell again (it is in your hands, or it handed everything in).',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRetired(String name) {
    return '«$name» handed in everything and can no longer sell these cards.';
  }

  @override
  String get handinFrozenKeepHint =>
      'Nobody sells them. You can release them later from Card stock.';

  @override
  String get handinFrozenReleaseHint =>
      'They become cards of this device again and can be sold.';

  @override
  String get handinFrozenDecide => 'Decide…';

  @override
  String get handinAuditHandedIn => 'Received from a removed device';

  @override
  String get handinAuditDeviceHandIn =>
      'A removed device handed in its unsent work';

  @override
  String get handinAuditUnsent =>
      'Device removed with work not sent yet — it comes in when the device connects again';

  @override
  String handinAuditDocuments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documents',
      one: '1 document',
    );
    return '$_temp0';
  }

  @override
  String handinAuditRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records',
      one: '1 record',
    );
    return '$_temp0';
  }

  @override
  String get handinAuditUnfinished =>
      'added to the shop again before it had handed in everything';

  @override
  String handinAuditNotPlaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records could not be placed',
      one: '1 record could not be placed',
    );
    return '$_temp0';
  }

  @override
  String prodBringBackName(String name) {
    return 'Bring «$name» back';
  }

  @override
  String get auditHubMove => 'The main device moved to another device';

  @override
  String get auditHubPromote => 'A device became the main device';

  @override
  String get auditDeviceReplace => 'A device was replaced by a new phone';

  @override
  String get auditDeviceField =>
      'A device was made a distributor\'s phone, or an ordinary one again';

  @override
  String get fieldOn => 'Distributor\'s phone';

  @override
  String get fieldOff => 'Ordinary device';

  @override
  String get fieldNoFigures =>
      'This is a distributor\'s phone: costs, profit and suppliers are only on the main device.';

  @override
  String get fieldSwitchHint =>
      'Costs, profit, suppliers, purchases and the stock of other places never reach it.';

  @override
  String get fieldMakeButton => 'Make it a distributor\'s phone';

  @override
  String fieldMakeTitle(String name) {
    return 'Make «$name» a distributor\'s phone?';
  }

  @override
  String get fieldMakeText =>
      'It forgets costs, profit, suppliers, purchases, the stock of other places and what others did, and never gets them again.\n\nIt keeps the products and their selling prices, the customers and what they owe, the invoices without their costs, and the names of users and places.\n\nIt happens when it is next connected, after it has sent everything it has.';

  @override
  String get fieldMakeConfirm => 'Distributor\'s phone';

  @override
  String get fieldStopButton => 'Give it the whole shop again';

  @override
  String fieldStopTitle(String name) {
    return 'Give «$name» the whole shop again?';
  }

  @override
  String get fieldStopText =>
      'When it is next connected it gets costs, profit, suppliers, purchases and the stock of every place.';

  @override
  String get fieldStopConfirm => 'Give it everything';

  @override
  String fieldChanged(String name) {
    return 'Saved. It takes effect when «$name» is connected.';
  }

  @override
  String fieldNoMove(String name) {
    return '«$name» is a distributor\'s phone and does not hold the whole shop, so it cannot become the main device. Give it the whole shop first and wait until it has synced.';
  }

  @override
  String get fieldNoPromote =>
      'A distributor\'s phone cannot become the main device: it does not hold the whole shop. If the main device is lost, use another device of the shop or a backup.';

  @override
  String get fieldNote =>
      'Distributor\'s phone: it holds the products and their selling prices, the customers and what they owe, the invoices without their costs, and the stock of its own place only. No costs, no profit, no suppliers.';

  @override
  String get fieldBackupNote =>
      'A backup of a distributor\'s phone is not enough to bring the shop back: it has no costs, suppliers or purchases. The complete backup is the main device\'s.';

  @override
  String get vanTitle => 'Vans';

  @override
  String get vanNone => 'No vans yet. Add one under Places in the settings.';

  @override
  String get vanNoPhone => 'No phone sells from it';

  @override
  String vanContact(String device, String when) {
    return '$device · last contact $when';
  }

  @override
  String vanContactNever(String device) {
    return '$device · not connected yet';
  }

  @override
  String get vanAsOf =>
      'Everything here is as of the last contact. What was sold since then appears when the phone is on the shop\'s Wi-Fi.';

  @override
  String get vanEmpty => 'The van is empty';

  @override
  String vanLoadsWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count loads not received in the van',
      one: '1 load not received in the van',
    );
    return '$_temp0';
  }

  @override
  String vanBackWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: 'Goods brought back $count times wait to be received',
      one: 'Goods brought back wait to be received',
    );
    return '$_temp0';
  }

  @override
  String get vanLoad => 'Load van';

  @override
  String get vanLoadHint =>
      'Choose what the list starts from, or search and scan products.';

  @override
  String get vanFillToday => 'Today\'s sales';

  @override
  String get vanFillYesterday => 'Yesterday\'s sales';

  @override
  String vanFillDay(String day) {
    return 'Sales of $day';
  }

  @override
  String get vanFillLast => 'Last load';

  @override
  String get vanFillNothing => 'There is nothing to fill in.';

  @override
  String vanLineHave(String van, String shop) {
    return 'in the van $van · at the sender $shop';
  }

  @override
  String get vanOpenStock => 'Stock of the van';

  @override
  String vanFigInvoices(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count invoices',
      one: '1 invoice',
      zero: 'No invoices',
    );
    return '$_temp0';
  }

  @override
  String get vanFigSold => 'Sold';

  @override
  String get vanFigReturns => 'Returned by customers';

  @override
  String get vanFigCash => 'Cash collected';

  @override
  String get vanFigCashToday => 'Cash collected today';

  @override
  String get vanFigCashHidden =>
      'Count the cash first: the expected amount is shown after the shift is closed.';

  @override
  String get vanFigLosses => 'Damaged and missing';

  @override
  String get vanFigNet => 'Profit of the van after losses';

  @override
  String get vanFigNetHint =>
      'Without expenses: those belong to the whole shop.';

  @override
  String get vanDayTitle => 'End of day';

  @override
  String get vanDayWaiting =>
      'Receive the load first: what is not received is not in the van\'s stock.';

  @override
  String get vanDayGoods => 'What is left in the van';

  @override
  String get vanDayAllBack => 'Goes back';

  @override
  String get vanDayAllStays => 'Stays in the van';

  @override
  String get vanDayTo => 'Goes back to';

  @override
  String get vanDayHint =>
      'Look at the goods and tap every product that is damaged or not as listed.';

  @override
  String get vanDayNothing => 'There are no goods in the van.';

  @override
  String vanDayShould(String qty) {
    return 'should be $qty';
  }

  @override
  String get vanDayUncounted => 'not counted in the van yet';

  @override
  String vanDayLoaded(String qty) {
    return 'loaded $qty';
  }

  @override
  String vanDaySold(String qty) {
    return 'sold $qty';
  }

  @override
  String vanDayBackQty(String qty) {
    return 'back $qty';
  }

  @override
  String vanDayStaysQty(String qty) {
    return 'stays $qty';
  }

  @override
  String vanDayDamagedQty(String qty) {
    return 'damaged $qty';
  }

  @override
  String vanDayMissingQty(String qty) {
    return 'missing $qty';
  }

  @override
  String vanDayExtraQty(String qty) {
    return 'extra $qty';
  }

  @override
  String get vanDayBackField => 'Goes back to the shop';

  @override
  String get vanDayDamagedField => 'Damaged';

  @override
  String get vanDayStaysField => 'Stays in the van';

  @override
  String get vanDayFinish => 'End the day';

  @override
  String get vanDayConfirm => 'End the day?';

  @override
  String vanDayConfirmBack(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other:
          '$count products go back; the shop counts them when it receives them.',
      one: '1 product goes back; the shop counts it when it receives it.',
      zero: 'Nothing goes back to the shop.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmDamaged(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products with damaged goods: written off.',
      one: '1 product with damaged goods: written off.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products with a difference: recorded with your name.',
      one: '1 product with a difference: recorded with your name.',
    );
    return '$_temp0';
  }

  @override
  String get vanDayDone => 'The van\'s day is ended.';

  @override
  String get vanDayDoneBack =>
      'The goods are on their way to the shop, which receives and counts them.';

  @override
  String get vanDayToShift => 'Shift and drawer';

  @override
  String vanHomeLoad(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count loads wait for you to receive them',
      one: 'A load waits for you to receive it',
    );
    return '$_temp0';
  }

  @override
  String get auditCodeKeyImport => 'Card key taken over from a backup';

  @override
  String get auditHubRestore => 'Backup restored on the main device';

  @override
  String get auditSyncLateSale => 'Sale arrived for an archived year';

  @override
  String get archCounterNotice =>
      'Years are archived on the main device. When it has archived one, this device removes its own copy of that year by itself, once it has received everything — never a sale it has not sent.';

  @override
  String archBehindTitle(String year) {
    return 'Devices that may still hold sales of $year';
  }

  @override
  String archBehindLine(String name, String when) {
    return '«$name» last synced $when.';
  }

  @override
  String archBehindNever(String name) {
    return '«$name» has never synced.';
  }

  @override
  String archBehindUnsent(String name) {
    return '«$name» still has records to send.';
  }

  @override
  String archBehindHint(String year) {
    return 'A sale of $year that arrives after the archive is kept as an ordinary invoice, counted in the statistics and shown on the review list. To have it in the archive, connect those devices first.';
  }

  @override
  String get archBehindGo => 'Archive anyway';

  @override
  String archWaitsCorrection(String count) {
    return 'Invoices of this period that another device is correcting right now: $count. They are archived as soon as that correction arrives.';
  }

  @override
  String archLateSaleTitle(String year) {
    return 'Sale of $year arrived after the archive';
  }

  @override
  String archLateSaleText(
    String number,
    String amount,
    String device,
    String year,
  ) {
    return 'Invoice $number ($amount) was made on «$device» in $year, which is already archived. It is kept as an ordinary invoice and counted in the statistics; it is in no archive file.';
  }

  @override
  String archLateChangeText(String device, String number, String year) {
    return '«$device» changed invoice $number of $year after that year was archived. The change was not applied: the archive keeps the invoice as it was.';
  }

  @override
  String get archRestoreTitle => 'Restore on the main device';

  @override
  String archRestoreBackupAt(String when) {
    return 'This backup is from $when.';
  }

  @override
  String archRestoreWitness(String name, String when) {
    return '«$name» synced $when.';
  }

  @override
  String get archRestoreExplain =>
      'Everything the other devices hold comes back from them after the restore; what only this device had since the backup is lost. This device stays the main device. Until every device has connected once, it sells and hands out no card.';

  @override
  String get archRestoreGo => 'Restore anyway';

  @override
  String get archForeignBackup =>
      'This backup is from another shop. The main device of this shop restores only a backup of this shop. Nothing was changed.';

  @override
  String archCardsWait(String devices) {
    return 'No card is sold or handed out on this device until these devices have connected once since the backup was restored: $devices. The cards they sold must come back first. A device that will never come back can be removed in Devices & sync.';
  }

  @override
  String archAuditBackupOf(String date) {
    return 'Backup of $date';
  }

  @override
  String archAuditAwaited(String count) {
    return 'Devices to compare: $count';
  }

  @override
  String archAuditLateYear(String year) {
    return 'Archived year $year';
  }

  @override
  String get archAuditNotApplied => 'Change not applied';

  @override
  String get reconCheckButton => 'Check everything against the main device';

  @override
  String get reconCheckHint =>
      'Compares every record on this phone with the main device and takes what differs. Nothing this phone has not sent is touched, and it keeps selling meanwhile.';

  @override
  String get reconCheckNotConnected =>
      'Not connected to the main device. Tap “Sync now”, then try again.';

  @override
  String get reconCheckSame =>
      'Everything on this phone matches the main device.';

  @override
  String reconCheckDone(String count) {
    return 'Checked. Records put right on this phone: $count';
  }

  @override
  String get handinFactGone => 'deleted on this device before';

  @override
  String get handinReviewGoneBody =>
      'Received from a removed device, which changed it after it was deleted here. It was not put back; what that device held is kept in the activity log.';

  @override
  String get hubmPromoteButton => 'Make this phone the main device';

  @override
  String get hubmPromoteHint =>
      'Only when the main device is lost or broken for good. This phone carries on with the copy it has.';

  @override
  String get hubmPromoteTitle => 'Make this phone the main device?';

  @override
  String hubmPromoteText(String hub) {
    return '«$hub» will no longer be the main device. The other devices connect to this phone: each one scans its code once. What only «$hub» had and never sent stays on it, and comes here if it is ever switched on again.';
  }

  @override
  String hubmCopyFrom(String when) {
    return 'This phone\'s copy of the shop is from $when.';
  }

  @override
  String get hubmCopyUnknown =>
      'This phone has never had everything from the main device.';

  @override
  String get hubmPromoteWord => 'MAIN';

  @override
  String hubmTypeToConfirm(String word) {
    return 'Type $word to confirm';
  }

  @override
  String get hubmPromoteConfirm => 'Make it the main device';

  @override
  String get hubmPromoted => 'This phone is the main device now.';

  @override
  String get hubmFollowButton => 'Connect to the new main device';

  @override
  String get hubmFollowHint =>
      'When another phone was made the main device: scan the code it shows under Devices & sync → Add a device. This phone keeps its data and its number.';

  @override
  String hubmFollowDone(String name) {
    return 'This phone now follows «$name».';
  }

  @override
  String get hubmFollowOtherShop => 'This code is of another shop.';

  @override
  String get hubmFollowTyped =>
      'Scan the code with the camera: a typed code cannot say which device it is.';

  @override
  String get hubmFollowItself => 'This is this phone\'s own code.';

  @override
  String hubmCardsLockedTitle(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cards of «$name» are locked',
      one: '1 card of «$name» is locked',
    );
    return '$_temp0';
  }

  @override
  String hubmCardsLockedText(String name) {
    return 'They were encrypted with the old main device\'s key. Bring the key from a backup of «$name», or write the cards off. Until then nobody sells them.';
  }

  @override
  String get hubmImportKey => 'Import the card key';

  @override
  String hubmImportKeyHint(String name) {
    return 'Choose a backup made on «$name» and type its password. Only the card key is taken from it; nothing else changes.';
  }

  @override
  String hubmImportKeyRisk(String name) {
    return 'Only if «$name» will never sell again: a card it still sells would then be sold twice.';
  }

  @override
  String get hubmImportPick => 'Choose the backup';

  @override
  String get hubmImportConfirm => 'Import';

  @override
  String hubmImportWrongKey(String name) {
    return 'This backup does not hold the key of these cards. Choose a backup made on «$name».';
  }

  @override
  String get hubmImportNoKey => 'This backup holds no card key.';

  @override
  String hubmImportDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cards can be sold again.',
      one: '1 card can be sold again.',
    );
    return '$_temp0';
  }

  @override
  String get hubmImportFailed =>
      'The backup could not be read. Check the file and the password.';

  @override
  String get hubmWriteOff => 'Write them off';

  @override
  String hubmWriteOffTitle(String name) {
    return 'Write off the cards of «$name»?';
  }

  @override
  String hubmWriteOffText(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count unsold cards are marked void for good. Do this only when no backup of «$name» exists.',
      one:
          '1 unsold card is marked void for good. Do this only when no backup of «$name» exists.',
    );
    return '$_temp0';
  }

  @override
  String get hubmWriteOffConfirm => 'Write off';

  @override
  String hubmWriteOffDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cards written off.',
      one: '1 card written off.',
    );
    return '$_temp0';
  }

  @override
  String hubmReplacedTitle(String name) {
    return '«$name» is the main device now';
  }

  @override
  String hubmReplacedText(String name) {
    return 'This phone no longer serves the other devices and sells no cards. Make it a device of the shop: everything it has that «$name» lacks goes there, and its cards with it.';
  }

  @override
  String get hubmDemoteButton => 'Make this phone a device of the shop';

  @override
  String hubmDemoted(String name) {
    return 'This phone is a device of the shop now. It checks everything against «$name».';
  }

  @override
  String hubmHandOverWaiting(String name) {
    return 'The cards of this phone go to «$name» once it has connected.';
  }

  @override
  String get hubmMoveButton => 'Move the main device here';

  @override
  String hubmMoveTitle(String name) {
    return 'Make «$name» the main device?';
  }

  @override
  String hubmMoveText(String name) {
    return 'Both phones stay on. «$name» takes everything, the cards and the list of devices, and becomes the main device; this phone becomes a device of the shop. Devices that are connected now follow by themselves; the others scan the new code once.';
  }

  @override
  String get hubmMoveConfirm => 'Move';

  @override
  String hubmMoveNotConnected(String name) {
    return '«$name» must be connected right now.';
  }

  @override
  String hubmMoving(String name) {
    return 'Moving the main device to «$name»… No card is sold here meanwhile.';
  }

  @override
  String get hubmMoveCancel => 'Cancel the move';

  @override
  String get hubmMoveCancelled =>
      'The move was cancelled. This phone is still the main device.';

  @override
  String hubmCardsWait(String name) {
    return 'No card is sold on this phone now: its cards go to «$name».';
  }

  @override
  String get hubmReplaceButton => 'Replace with a new phone';

  @override
  String hubmReplaceTitle(String name) {
    return 'Replace «$name» with a new phone?';
  }

  @override
  String hubmReplaceText(String name) {
    return 'The new phone gets the name and the number prefix of «$name», and its paper numbers go on 1,000 above the last one of «$name». «$name» is removed: if it is ever switched on again, it still hands in what it never sent.';
  }

  @override
  String get hubmReplaceConfirm => 'Show the code';

  @override
  String hubmReplacing(String name) {
    return 'The new phone replaces «$name». Scan this code on it.';
  }

  @override
  String hubmAuditStep(String step) {
    return 'Step: $step';
  }

  @override
  String get hubmStepStarted => 'move started';

  @override
  String get hubmStepCancelled => 'move cancelled';

  @override
  String get hubmStepTookOver => 'took over';

  @override
  String get hubmStepDemoted => 'became a device of the shop';

  @override
  String get hubmStepFollow => 'follows the new main device';

  @override
  String hubmAuditCopyAt(String when) {
    return 'Copy of the shop from: $when';
  }

  @override
  String hubmAuditCards(String count) {
    return 'Cards: $count';
  }

  @override
  String get auditCodeWriteOff => 'Cards of an old main device written off';

  @override
  String get hubmFollowUnknownTitle => 'This phone does not know that device';

  @override
  String hubmFollowUnknownText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. $count records of this phone were never sent: they will not reach the shop. They stay in the backup this phone makes when it joins.',
      one: 'It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. 1 record of this phone was never sent: it will not reach the shop. It stays in the backup this phone makes when it joins.',
      zero: 'It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. This phone has sent everything: nothing is lost.',
    );
    return '$_temp0';
  }

  @override
  String get hubmFollowTaken =>
      'The main device has another phone under this phone\'s number. Leave the shop, then join again with its code.';

  @override
  String get hubmFollowRemoved =>
      'This phone was removed from the shop on the main device.';

  @override
  String get custUndoAfterHandOver =>
      'It can be undone here once the former main device has connected again.';

  @override
  String get invoiceItemsLayoutLabel => 'Items layout';

  @override
  String get invoiceItemsLayoutList => 'List';

  @override
  String get invoiceItemsLayoutTable => 'Table';

  @override
  String get invoiceTableItem => 'Item';

  @override
  String get invoiceTableQty => 'Qty';

  @override
  String get invoiceTablePrice => 'Price';

  @override
  String get invoiceTableTotal => 'Total';

  @override
  String get invoiceItemsLayoutA4Hint =>
      'For the receipt printer. Invoices that go out on A4 are always a table.';

  @override
  String get invoiceTableRefund => 'Refund';

  @override
  String get hubrBannerTitle => 'This phone was replaced as the main device';

  @override
  String hubrBannerWaiting(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$device» is the main device now. $count records of this phone wait to be handed in to it — keep this phone on the shop\'s Wi-Fi.',
      one:
          '«$device» is the main device now. 1 record of this phone waits to be handed in to it — keep this phone on the shop\'s Wi-Fi.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerFinish(String device) {
    return '«$device» is the main device now. This phone hands in what is left as soon as it reaches it.';
  }

  @override
  String hubrBannerDone(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Everything is handed in to «$device»: $count records. This phone is retired.',
      one:
          'Everything is handed in to «$device»: 1 record. This phone is retired.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerDoneNone(String device) {
    return '«$device» already had everything of this phone. This phone is retired.';
  }

  @override
  String hubrBannerStranded(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$device» retired this phone, but $count records could not be placed there and are still only here. Nothing was deleted — make a backup of this phone and tell the owner.',
      one:
          '«$device» retired this phone, but 1 record could not be placed there and is still only here. Nothing was deleted — make a backup of this phone and tell the owner.',
    );
    return '$_temp0';
  }

  @override
  String get hubrRefusal =>
      'This phone was replaced as the main device; it takes no new work. Reading, printing and sharing still work. To use it again, join the shop as a new device.';

  @override
  String get hubrWaitingTitle => 'Another device is the main device now';

  @override
  String get hubrWaitingText =>
      'This phone takes no new work. It hands in what it has not sent as soon as it reaches the new main device — keep it on the shop\'s Wi-Fi.';

  @override
  String hubrHandInText(String device) {
    return 'This phone takes no new work. Everything it has that «$device» lacks is handed in there once; then this phone is retired.';
  }

  @override
  String get hubrHandInButton => 'Hand in now';

  @override
  String get hubrDeviceWaiting =>
      'Replaced as the main device — it hands in its unsent work when it connects.';

  @override
  String hubrDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Replaced as the main device — handing in: $count documents received so far.',
      one: 'Replaced as the main device — handing in: 1 document received so far.',
    );
    return '$_temp0';
  }

  @override
  String hubrDeviceDone(String when) {
    return 'Replaced as the main device — it handed in everything and was retired on $when.';
  }

  @override
  String hubrDeleteKeptTitle(String invoice) {
    return 'Invoice $invoice kept';
  }

  @override
  String hubrDeleteKeptText(String invoice, String device) {
    return 'Invoice $invoice was deleted on «$device» while it was away; it is kept here.';
  }

  @override
  String hubrDeleteKeptReturns(String returns) {
    return 'Its returns there did not reach the shop: $returns — check the money.';
  }

  @override
  String hubrDeleteKeptReturn(String number, String amount) {
    return 'return $number, $amount refunded';
  }

  @override
  String get hubrDeleteIt => 'Delete it';

  @override
  String get hubrDeleteKeptConfirm =>
      'It goes on every device, with its items and the returns this phone has. Ledger entries stay, without the link.';

  @override
  String get hubrAuditDeleteKept =>
      'Invoice deleted on another device was kept';

  @override
  String get prmPermSellPartial => 'Sell with a part payment';

  @override
  String get prmPermViewDebts => 'Open the debts';

  @override
  String get prmPermViewCustomers => 'Open the customers';

  @override
  String get prmPermAddCustomers => 'Add customers';

  @override
  String get prmPermAddProducts => 'Add products';

  @override
  String get prmPermEditPrices => 'Change product prices';

  @override
  String get prmPermManageExpenses => 'Edit and delete expenses';

  @override
  String get prmPermManageDevices => 'Devices & sync';

  @override
  String get prmPermCloseShift => 'Close their own shift and count the cash';

  @override
  String get prmGroupSelling => 'Selling';

  @override
  String get prmGroupInvoices => 'Invoices, returns and voids';

  @override
  String get prmGroupDebts => 'Debts and payments';

  @override
  String get prmGroupCustomers => 'Customers';

  @override
  String get prmGroupProducts => 'Products and prices';

  @override
  String get prmGroupCards => 'Card codes';

  @override
  String get prmGroupExpenses => 'Expenses';

  @override
  String get prmGroupShifts => 'Shifts and the cash drawer';

  @override
  String get prmGroupReports => 'Statistics and profit';

  @override
  String get prmGroupAdmin => 'Settings, users, backup and devices';

  @override
  String get prmScopeTitle => 'What they see in the lists';

  @override
  String get prmScopeHint =>
      'For each list: the whole shop, only the device they work on, or only what they recorded themselves.';

  @override
  String get prmScopeInvoices => 'Invoices';

  @override
  String get prmScopeReturns => 'Returns';

  @override
  String get prmScopePayments => 'Debt payments';

  @override
  String get prmScopeShifts => 'Shifts';

  @override
  String get prmScopeExpenses => 'Expenses';

  @override
  String get prmScopeAll => 'The whole shop';

  @override
  String get prmScopeDevice => 'This device only';

  @override
  String get prmScopeOwn => 'Their own only';

  @override
  String get prmScopeNoteOwn => 'You see only what you recorded yourself.';

  @override
  String get prmScopeNoteDevice =>
      'You see only what was recorded on this device.';

  @override
  String get prmAppLockTitle => 'Enter the PIN to open the app';

  @override
  String get prmAskPinOnOpenTitle => 'Ask for a PIN when the app opens';

  @override
  String get prmAskPinOnOpenSubtitle =>
      'On this device only. Off: the app opens straight away and only the protected parts ask for the PIN.';

  @override
  String get prmCountersCatalogTitle =>
      'Other devices can add products and change prices';

  @override
  String get prmCountersCatalogSubtitle =>
      'Off: products and their prices are changed on the main device only. The other devices go on selling everything.';

  @override
  String get prmCountersCatalogUsers =>
      'This shop has users: the role of each user decides (\"Add products\", \"Change product prices\").';

  @override
  String get prmCountersCatalogOff =>
      'Adding products and changing their prices is switched off for this device. It is switched on on the main device: Settings → The shop\'s other devices.';

  @override
  String get prmOpenCounterNote =>
      'This shop has no users: this device sells, takes payments and records returns and expenses without a PIN. Settings, backup and devices ask for the shop\'s PIN.';

  @override
  String get sfxChipConnecting => 'Connecting…';

  @override
  String get sfxLeftTitle => 'This phone has left the shop';

  @override
  String get sfxLeftText =>
      'It still holds the shop\'s users and the owner\'s PIN: it goes on asking who is selling, and asks for that PIN in protected places.';

  @override
  String get sfxLeftResetHint =>
      '“Reset users and PIN” lets this phone start fresh: a full backup is made first, then the users and the PIN are removed. Sales and all other data stay.';

  @override
  String get sfxLeftNeedsPin =>
      'It needs the shop owner\'s PIN. Without it nothing is changed: the shop\'s owner can do it on this phone. To use the phone for something else entirely, clear Souqi\'s data in Android\'s settings (Apps → Souqi → Storage).';

  @override
  String get sfxResetAction => 'Reset users and PIN';

  @override
  String get sfxLeftLater => 'Not now';

  @override
  String get sfxLeftHide => 'Hide';

  @override
  String get sfxLeftHidden =>
      'Hidden here. It stays in Settings → Devices & sync.';

  @override
  String get sfxResetConfirmTitle => 'Reset users and PIN?';

  @override
  String get sfxResetConfirmText =>
      'First a full backup of this phone is made and saved to Download/Souqi/Backups. Then every user except the owner is removed, and the PIN and its recovery code are cleared. Sales, customers and everything else stay.';

  @override
  String get sfxResetPinReason =>
      'Enter the shop owner\'s PIN to reset the users and the PIN.';

  @override
  String get sfxResetBackupSavedText =>
      'Everything on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Reset now” removes the users and the PIN; Cancel changes nothing.';

  @override
  String get sfxResetNow => 'Reset now';

  @override
  String get sfxResetNothingTitle => 'Nothing was changed';

  @override
  String get sfxResetBackupFailed =>
      'The backup could not be made, so the users and the PIN were not reset.';

  @override
  String get sfxResetDone =>
      'The users and the PIN were reset. This phone does not ask who is selling and has no PIN.';

  @override
  String get sfxAuditUsersPinReset => 'Users and PIN reset';

  @override
  String sfxAuditUsersRemoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count users removed',
      one: '1 user removed',
      zero: 'No user removed',
    );
    return '$_temp0';
  }

  @override
  String get sfxAuditPinCleared => 'PIN cleared';

  @override
  String get grdDamagedTitle => 'The shop\'s data file is damaged';

  @override
  String get grdDamagedBody =>
      'Souqi checked its data file on this phone and found it damaged, so it did not open it. Nothing was deleted: the damaged file was put aside exactly as it is.';

  @override
  String grdDamagedKept(String name) {
    return 'Kept on this phone as «$name». Souqi never deletes it; it goes only when the app or its data is removed.';
  }

  @override
  String grdDamagedReason(String reason) {
    return 'For the developer: $reason';
  }

  @override
  String get grdDamagedRestore => 'Restore a backup';

  @override
  String get grdDamagedRestoreHint =>
      'Choose a Souqi backup file (.souqi). The shop comes back as it was when that backup was made. This phone\'s licence stays.';

  @override
  String grdDamagedLatestWhere(String where) {
    return 'That backup is in: $where';
  }

  @override
  String get grdDamagedRetryHint => '“Try again” checks the file once more.';

  @override
  String get grdDamagedStill => 'The file is still damaged.';

  @override
  String get grdDamagedStartEmpty => 'Start with an empty shop';

  @override
  String get grdStartEmptyTitle => 'Start with an empty shop?';

  @override
  String get grdStartEmptyText =>
      'Souqi will open as on a new phone: no products, no customers, no invoices, no debts. The damaged file stays put aside, but the app cannot read it again. If there is a backup, restore it instead.';

  @override
  String get grdStartEmptyCheck => 'I understand: the shop starts empty';

  @override
  String get grdStartEmptyConfirm => 'Start empty';

  @override
  String get grdDamagedCounterNote =>
      'This phone was a counter of a shop. What it sold and had not yet sent to the main device is only in the damaged file. Start empty and join the shop again (Settings → Devices & sync → Join a shop) — or restore a backup made on this phone: it then works on its own, with its data up to that backup.';

  @override
  String get grdDamagedMainNote =>
      'This phone was the shop\'s main device. Safest: on one of the other devices open Settings → Devices & sync and choose “Make this phone the main device”, then start empty here and join the shop again. If you restore a backup here instead, this phone works on its own and the other devices have to join it again.';

  @override
  String get grdLostTitle => 'The shop\'s data file is gone';

  @override
  String get grdLostBody =>
      'The file that held the shop\'s data on this phone is no longer there — Android removes a data file it finds damaged. The data can come back only from a backup.';

  @override
  String get sfxLeftKeep => 'Keep users and PIN';

  @override
  String get sfxLeftKept =>
      'Nothing was changed. This notice will not be shown again.';

  @override
  String get sfxResetBackUpAndReset => 'Back up and reset';

  @override
  String lstUserRemoved(String name) {
    return '$name (removed)';
  }

  @override
  String lstVoidedBy(String name) {
    return 'Voided by $name';
  }

  @override
  String get lstFilterDeviceTip => 'Filter by device';

  @override
  String get lstFilterUserTip => 'Filter by user';

  @override
  String get lstFactDevice => 'Device';

  @override
  String get lstFactUser => 'Recorded by';

  @override
  String get lstRefusedInvoiceOwn =>
      'This invoice was recorded by another user. You can open only the invoices you recorded yourself.';

  @override
  String get lstRefusedInvoiceDevice =>
      'This invoice was recorded on another device. On this device you can open only its own invoices.';

  @override
  String get lstRefusedReturnOwn =>
      'This return was recorded by another user. You can open only the returns you recorded yourself.';

  @override
  String get lstRefusedReturnDevice =>
      'This return was recorded on another device. On this device you can open only its own returns.';

  @override
  String get lstRefusedReceiptOwn =>
      'This payment was recorded by another user. You can open only the payments you recorded yourself.';

  @override
  String get lstRefusedReceiptDevice =>
      'This payment was recorded on another device. On this device you can open only its own payments.';

  @override
  String get lstLedgerBalanceNote =>
      'The balance is the customer\'s full balance in the shop. The list shows only part of its entries.';

  @override
  String get lstDeleteNeedsNoFilter =>
      'Choose all devices and all users to delete a period';

  @override
  String shxOtherOpen(String count) {
    return 'Other open shifts: $count';
  }

  @override
  String shxOtherOpenMore(String count) {
    return 'More: $count';
  }

  @override
  String get shxNotYours => 'This shift is not among the shifts you can see.';

  @override
  String get shxZTitle => 'Z report';

  @override
  String get shxZClosedShifts => 'Closed shifts';

  @override
  String get shxZOpenShifts => 'Still open';

  @override
  String get shxZOpenNote =>
      'Open shifts are listed, but they are not in the totals.';

  @override
  String get shxZByOpening => 'A shift counts on the day it was opened.';

  @override
  String get shxZByDevice => 'By device';

  @override
  String get shxZDevice => 'Device';

  @override
  String get shxZShopTotal => 'Shop total';

  @override
  String get shxZShiftList => 'Shifts in this report';

  @override
  String shxZNotListed(String count) {
    return 'Shifts not listed here: $count';
  }

  @override
  String get shxZEmpty => 'No shifts in this period';

  @override
  String get sfxLeftTextPin =>
      'It still has the shop owner\'s PIN, and asks for it in protected places.';

  @override
  String get sfxLeftTextQuiet =>
      'It still holds the shop\'s users and the owner\'s PIN. It does not ask who is selling, but asks for that PIN in protected places.';

  @override
  String get sfxLeftTextUsers =>
      'It still holds the shop\'s users: it goes on asking who is selling.';

  @override
  String get sfxLeftTextUsersQuiet =>
      'It still holds the shop\'s users. It does not ask who is selling.';

  @override
  String get sfxLeftResetHintPin =>
      '“Remove the shop\'s PIN” lets this phone start fresh: a full backup is made first, then the PIN and its recovery code are removed. Sales and all other data stay.';

  @override
  String get sfxResetActionPin => 'Remove the shop\'s PIN';

  @override
  String get sfxLeftKeepPin => 'Keep the PIN';

  @override
  String get sfxResetConfirmTitlePin => 'Remove the shop\'s PIN?';

  @override
  String get sfxResetConfirmTextPin =>
      'First a full backup of this phone is made and saved to Download/Souqi/Backups. Then the PIN and its recovery code are cleared. Sales, customers and everything else stay.';

  @override
  String get sfxResetBackUpAndRemove => 'Back up and remove';

  @override
  String get sfxResetPinReasonPin =>
      'Enter the shop owner\'s PIN to remove it from this phone.';

  @override
  String get sfxResetBackupSavedTextPin =>
      'Everything on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Remove now” removes the PIN; Cancel changes nothing.';

  @override
  String get sfxResetNowPin => 'Remove now';

  @override
  String get sfxResetBackupFailedPin =>
      'The backup could not be made, so the PIN was not removed.';

  @override
  String get sfxResetDonePin =>
      'The PIN was removed. This phone has no PIN now.';

  @override
  String get fixAuditOverpaid => 'Payment larger than the debt';

  @override
  String fixOverpaidTitle(String customer) {
    return '«$customer» paid more than the debt';
  }

  @override
  String fixOverpaidText(String paid, String extra) {
    return 'Two devices took a payment without knowing of each other. The last payment was $paid; $extra of it is more than the customer owed and is now the customer\'s credit.';
  }

  @override
  String fixOverpaidRefund(String amount) {
    return 'Refund $amount';
  }

  @override
  String get fixOverpaidKeep => 'Keep as credit';

  @override
  String get fixOverpaidNote => 'Overpayment refunded';

  @override
  String fixOverpaidRefunded(String amount) {
    return 'Give $amount back to the customer. The account is corrected.';
  }

  @override
  String fixPaymentReversedOn(String device) {
    return 'This payment was already reversed on «$device».';
  }

  @override
  String fixEntryReversedOn(String device) {
    return 'This entry was already reversed on «$device».';
  }

  @override
  String get fixPayOverTitle => 'More than the customer owes';

  @override
  String fixPayOwesOnly(String amount) {
    return 'The customer owes only $amount.';
  }

  @override
  String get fixPayOwesNothing => 'The customer owes nothing.';

  @override
  String fixPayHasCredit(String amount) {
    return 'The customer owes nothing and already has a credit of $amount.';
  }

  @override
  String fixPayExtraCredit(String paid, String extra) {
    return 'This payment is $paid. The extra $extra becomes the customer\'s credit.';
  }

  @override
  String get fixPaySaveCredit => 'Save with credit';

  @override
  String get fixInvoicePaid => 'Paid in full';

  @override
  String fixInvoiceRemaining(String left, String total) {
    return 'Remaining $left of $total';
  }

  @override
  String fixInvoiceUnpaid(String left) {
    return 'Not paid yet: $left';
  }

  @override
  String get fixPayChecking => 'Checking the balance…';

  @override
  String get fixAskWhoTitle => 'Ask who is selling every time';

  @override
  String get fixAskWhoSubtitle =>
      'On this device only. Off: whoever signed in stays signed in until they close their shift or tap “Switch user”. Protected places still ask for the PIN again.';

  @override
  String get fixOwnPinTitle => 'Your PIN again';

  @override
  String get fixOwnPinText =>
      'You signed in a while ago. This part of the app asks for your PIN again.';

  @override
  String get fixZPerDevice => 'Z report per device';

  @override
  String get fixZWholeShop => 'Z report for the whole shop';

  @override
  String get fixProductEnable => 'Re-enable';

  @override
  String fixProductEnabled(String name) {
    return '«$name» is on sale again.';
  }

  @override
  String get fixProductOffNote =>
      'This product is switched off: it is not offered at a sale.';

  @override
  String fixBarcodeOfInactive(String name) {
    return 'This barcode belongs to the deleted or switched-off product «$name».';
  }

  @override
  String fixProductRestore(String name) {
    return 'Restore «$name»';
  }

  @override
  String get fixPermCorrectOthers => 'Return or void other users\' sales';

  @override
  String get fixOthersHint =>
      'To return or void another user\'s sale, search for its invoice number.';

  @override
  String get fixPaymentsTitle => 'Payments';

  @override
  String get fixPaymentsTotal => 'Received';

  @override
  String fixPaymentsCount(int count, String shown) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$shown payments',
      one: '1 payment',
      zero: 'No payments',
    );
    return '$_temp0';
  }

  @override
  String get fixPaymentsEmpty => 'No payments in this period.';

  @override
  String get stkAuditWriteOff => 'Goods written off';

  @override
  String get stkAuditWriteOffCancel => 'Write-off cancelled';

  @override
  String get stkAuditSettings => 'Stock settings changed';

  @override
  String get stkAuditRestZero => 'Everything not counted set to 0';

  @override
  String get stkAuditBelowZero =>
      'Sold more than in stock, allowed by a manager';

  @override
  String get stkAuditOversold => 'More sold than there was';

  @override
  String get stkAuditCountAgain => 'A product must be counted again';

  @override
  String stkReviewOversoldTitle(String name) {
    return '«$name»: more sold than there was';
  }

  @override
  String stkReviewOversoldText(String qty) {
    return '$qty more sold than there was. The sales stay as they are. Count the product on the shelf.';
  }

  @override
  String stkReviewCountAgainTitle(String name) {
    return 'Count «$name» again';
  }

  @override
  String stkReviewCountAgainText(String old, String unit) {
    return 'Another device recorded it in «$old»; its unit is now «$unit». The number may be wrong until you count it.';
  }

  @override
  String stkHandInCount(String name, String qty) {
    return 'Count of «$name»: $qty';
  }

  @override
  String stkHandInWriteOff(String name, String qty) {
    return 'Write-off of «$name»: $qty';
  }

  @override
  String stkHandInOther(String name) {
    return 'Stock movement of «$name»';
  }

  @override
  String get stkReasonDamaged => 'Damaged';

  @override
  String get stkReasonExpired => 'Expired';

  @override
  String get stkReasonOwnUse => 'Own use';

  @override
  String get stkReasonTheft => 'Theft';

  @override
  String get stkReasonOther => 'Other';

  @override
  String get stkFactOn => 'Stock switched on';

  @override
  String get stkFactOff => 'Stock switched off';

  @override
  String get stkBelowWarn => 'Warn';

  @override
  String get stkBelowForbid => 'Forbid';

  @override
  String get stkBelowOff => 'No warning';

  @override
  String stkFactBelow(String mode) {
    return 'Selling more than in stock: $mode';
  }

  @override
  String get stkFactCountersOn => 'Other devices count stock';

  @override
  String get stkFactCountersOff => 'Other devices do not count stock';

  @override
  String get licenseFeatureInventory => 'Stock';

  @override
  String get licenseFeaturePurchases => 'Suppliers & purchases';

  @override
  String get licenseFeatureMultiLocation => 'Several locations';

  @override
  String get stkPermView => 'Open the stock list and a product\'s history';

  @override
  String get stkPermCount => 'Count the opening stock';

  @override
  String get stkPermAdjust =>
      'Count one product, write goods off, set minimums';

  @override
  String get stkPermSellBelow =>
      'Sell more than there is where it is forbidden';

  @override
  String get stkTitle => 'Stock';

  @override
  String get stkSettingsUse => 'Keep stock';

  @override
  String get stkSettingsUseHint =>
      'How many of each product are left. Every product starts as “not counted yet”; nothing changes at the sale until you count it.';

  @override
  String get stkSwitchOffTitle => 'Switch stock off?';

  @override
  String get stkSwitchOffText =>
      'The numbers are hidden, nothing is deleted. If you switch it on again later, everything must be counted again, because sales in between are not subtracted.';

  @override
  String get stkSwitchOff => 'Switch off';

  @override
  String get stkSettingsBelowZero => 'Selling more than in stock';

  @override
  String get stkForbidOffline =>
      'Each device goes by the numbers it knows: without a connection two devices may both sell the last piece. Both sales stand, and the main device tells you.';

  @override
  String get stkSettingsCounters => 'Other devices can count stock';

  @override
  String get stkSettingsCountersHint =>
      'For a shop without users. With users, the roles decide.';

  @override
  String get stkCountersOff =>
      'Counting stock is switched off for this device. It is switched on on the main device: Settings → Stock.';

  @override
  String get stkRestZero => 'Everything not counted is 0';

  @override
  String get stkRestZeroHint =>
      'For a new shop with empty shelves, or at the end of the first count.';

  @override
  String stkRestZeroText(String count) {
    return 'Products not counted yet: $count. They get the number 0. What you counted stays as it is.';
  }

  @override
  String get stkRestZeroNone => 'Every product is counted.';

  @override
  String stkRestZeroDone(String count) {
    return 'Products set to 0: $count';
  }

  @override
  String get stkSetZero => 'Set to 0';

  @override
  String get stkAskRolesTitle => 'Give managers the stock permissions?';

  @override
  String get stkAskRolesText =>
      'The roles you have get nothing new by themselves. Managers could then see the stock, count, write goods off and sell more than there is.';

  @override
  String get stkAskRolesCosts => 'Also see costs and the stock value';

  @override
  String get stkAskRolesYes => 'Give them';

  @override
  String get stkAskRolesNo => 'No';

  @override
  String stkProgress(String counted, String total) {
    return '$counted of $total counted';
  }

  @override
  String stkFilterLow(String count) {
    return 'Low ($count)';
  }

  @override
  String stkFilterNotCounted(String count) {
    return 'Not counted ($count)';
  }

  @override
  String stkFilterBelow(String count) {
    return 'Below zero ($count)';
  }

  @override
  String get stkNotCounted => 'Not counted yet';

  @override
  String stkMinimumIs(String qty) {
    return 'Minimum $qty';
  }

  @override
  String get stkListEmpty => 'No products here';

  @override
  String get stkCountAction => 'Count';

  @override
  String get stkInStock => 'In stock';

  @override
  String stkCountedOn(String date) {
    return 'Counted $date';
  }

  @override
  String stkLastSale(String date) {
    return 'Last sold $date';
  }

  @override
  String get stkICounted => 'I counted…';

  @override
  String get stkWriteOff => 'Write off';

  @override
  String get stkMinimum => 'Minimum';

  @override
  String get stkMinimumHint =>
      'The app tells you when this many or fewer are left.';

  @override
  String get stkMinimumNone => 'None: tells you at 0';

  @override
  String get stkMinimumRemove => 'No minimum';

  @override
  String get stkHistory => 'History';

  @override
  String get stkHistoryEmpty => 'Nothing yet';

  @override
  String stkLeft(String qty) {
    return '$qty left';
  }

  @override
  String get stkLeftArchived => 'Archived year';

  @override
  String get stkMoveOpening => 'First count';

  @override
  String get stkMoveCount => 'Count';

  @override
  String get stkMoveCountFix => 'Correction of a count';

  @override
  String get stkMoveSale => 'Sale';

  @override
  String get stkMoveSaleVoid => 'Sale voided';

  @override
  String get stkMoveReturn => 'Return';

  @override
  String get stkMovePurchase => 'Purchase';

  @override
  String get stkMovePurchaseVoid => 'Purchase voided';

  @override
  String get stkMovePurchaseReturn => 'Returned to the supplier';

  @override
  String get stkMoveTransferOut => 'Moved to another place';

  @override
  String get stkMoveTransferIn => 'Moved from another place';

  @override
  String get stkMoveWriteOff => 'Write-off';

  @override
  String get stkMoveMerge => 'Products merged';

  @override
  String get stkMoveCost => 'Cost changed';

  @override
  String get stkMoveReversal => 'Write-off cancelled';

  @override
  String get stkMoveOther => 'Stock movement';

  @override
  String get stkCancelWriteOff => 'Cancel the write-off';

  @override
  String stkCancelWriteOffText(String qty) {
    return '$qty goes back into the stock.';
  }

  @override
  String get stkCancelled => 'Cancelled';

  @override
  String get stkCountTitle => 'How many are there?';

  @override
  String stkCountNow(String qty) {
    return 'In the app now: $qty';
  }

  @override
  String get stkCountedLabel => 'Counted';

  @override
  String get stkQtyInvalid => 'Enter a number';

  @override
  String get stkHowMany => 'How many';

  @override
  String get stkReason => 'Why';

  @override
  String get stkNote => 'Note (optional)';

  @override
  String get stkCountTitlePage => 'Count stock';

  @override
  String get stkCountHint =>
      'Scan a product, type how many, scan the next one.';

  @override
  String get stkModeType => 'Type the number';

  @override
  String get stkModeOne => '+1 per scan';

  @override
  String get stkSaveScan => 'Save, scan next';

  @override
  String get stkNotThisOne => 'Not this one';

  @override
  String stkAlreadyTitle(String name, String qty) {
    return '«$name»: already $qty';
  }

  @override
  String get stkAlreadyText =>
      'Add what you count now to it (a second shelf), or replace it?';

  @override
  String get stkAlreadyAdd => 'Add';

  @override
  String get stkAlreadyReplace => 'Replace';

  @override
  String stkAddsTo(String qty) {
    return 'Added to $qty';
  }

  @override
  String stkPerPackage(String package, String qty) {
    return 'In $package: each = $qty';
  }

  @override
  String stkIsInAll(String qty) {
    return '= $qty';
  }

  @override
  String get stkCountedJustNow => 'Counted just now';

  @override
  String get stkNextUncounted => 'Not counted yet';

  @override
  String get stkAllCounted => 'Every product is counted';

  @override
  String stkNotTracked(String name) {
    return 'The stock of «$name» is not kept. Change that on the product\'s page.';
  }

  @override
  String get stkNotFound => 'No product with this name or barcode';

  @override
  String stkSavedLine(String name, String qty) {
    return '«$name»: $qty';
  }

  @override
  String stkCostOne(String currency) {
    return 'Cost of one ($currency)';
  }

  @override
  String get stkValueTitle => 'Stock value';

  @override
  String get stkValueTotal => 'Value at cost';

  @override
  String stkValueUnknown(String count) {
    return 'Without a cost, not in the total: $count';
  }

  @override
  String get stkValueBelow => 'Below zero: count these again';

  @override
  String get stkValueBelowHint =>
      'These numbers are a mistake, not goods. They are not subtracted.';

  @override
  String get stkValueEmpty => 'Nothing is counted yet';

  @override
  String stkValueDevice(String time) {
    return 'As this device knows it, $time';
  }

  @override
  String stkHomeLow(String count) {
    return 'Low stock: $count';
  }

  @override
  String stkOnlyLeft(String qty) {
    return 'Only $qty left';
  }

  @override
  String stkWillBe(String qty) {
    return 'Stock will be $qty';
  }

  @override
  String stkShortLine(String name, String qty) {
    return '$name: $qty in stock';
  }

  @override
  String stkForbidden(String items) {
    return 'Not enough in stock. $items';
  }

  @override
  String stkPinReason(String items) {
    return 'Sell more than in stock. $items';
  }

  @override
  String get stkReturnShelf => 'Back on the shelf';

  @override
  String get stkReturnDamaged => 'Damaged';

  @override
  String get stkTrack => 'Keep the stock of this product';

  @override
  String get stkUnitChangedTitle => 'Count it in the new unit';

  @override
  String stkUnitChangedText(String qty, String unit) {
    return 'The stock was $qty. The unit is «$unit» now, so the old number is not right any more.';
  }

  @override
  String get stkSummaryLow => 'Products low in stock';

  @override
  String get costAverage => 'Average cost';

  @override
  String get costAverageHelper =>
      'Worked out from your purchases. Sales already made keep the cost they were sold with.';

  @override
  String get costCorrect => 'Correct the cost';

  @override
  String get costCorrectText =>
      'From now on the average starts again from this cost. What you already sold does not change.';

  @override
  String get costCorrectReason => 'Why?';

  @override
  String get costCorrectReasonRequired => 'Write why';

  @override
  String get docKindPurchase => 'Purchases and suppliers';

  @override
  String get grpAll => 'All groups';

  @override
  String get grpNone => 'No group';

  @override
  String get grpField => 'Group';

  @override
  String get grpNew => 'New group';

  @override
  String get grpRename => 'Rename the group';

  @override
  String get grpName => 'Name of the group';

  @override
  String get grpNameRequired => 'Enter a name';

  @override
  String get grpTitle => 'Product groups';

  @override
  String grpTaken(String name) {
    return 'There is already a group called «$name»';
  }

  @override
  String get grpEmpty =>
      'No groups yet. Put products together — drinks, cleaning, phones — and look at one group at a time in the products, the stock and the reports.';

  @override
  String grpProducts(String count) {
    return 'Products: $count';
  }

  @override
  String get grpOffBadge => 'Switched off';

  @override
  String get grpSwitchOff => 'Switch off';

  @override
  String get grpSwitchOn => 'Switch on';

  @override
  String get grpUntickAll => 'Untick all shown';

  @override
  String get grpTickAll => 'Tick all shown';

  @override
  String grpNowIn(String name) {
    return 'Now in «$name»';
  }

  @override
  String get profitLosses => 'Losses';

  @override
  String get profitLossesHint =>
      'Goods written off, and goods missing when you counted, at their cost';

  @override
  String get profitNetHintLosses =>
      'Gross profit less the expenses and the losses of the period.';

  @override
  String get shiftCashSuppliers => 'Paid to suppliers';

  @override
  String get dailySummaryCashHintSuppliers =>
      'Cash sales − cash refunds − expenses and payments to suppliers from the drawer + debt payments in cash. Count the drawer and compare.';

  @override
  String get stkCheckTitle => 'Where the value comes from';

  @override
  String get stkCheckEven => 'Everything adds up';

  @override
  String stkCheckDiffers(String amount) {
    return 'Cost differences: $amount';
  }

  @override
  String get stkCheckOpening => 'First counts';

  @override
  String get stkCheckPurchases => 'Purchases';

  @override
  String get stkCheckSales => 'Cost of what was sold';

  @override
  String get stkCheckLosses => 'Losses';

  @override
  String get stkCheckOther => 'Other';

  @override
  String get stkCheckExpected => 'Should be worth';

  @override
  String get stkCheckNow => 'Is worth now';

  @override
  String get stkCheckHint =>
      'A difference is normal: goods sold before a purchase was entered keep the cost known at that moment, and costs are rounded. It is not part of the profit.';

  @override
  String get purTitle => 'Purchases';

  @override
  String get purSuppliers => 'Suppliers';

  @override
  String get purReceiveGoods => 'Receive goods';

  @override
  String get purToPay => 'To pay';

  @override
  String get purCashSupplier => 'Cash purchase (no supplier)';

  @override
  String purWeOwe(String amount) {
    return 'We owe $amount';
  }

  @override
  String purTheyOwe(String amount) {
    return 'They owe us $amount';
  }

  @override
  String purPaidInFull(String amount) {
    return 'Paid in full: $amount';
  }

  @override
  String purPayAll(String amount) {
    return 'All of it: $amount';
  }

  @override
  String purAllOfIt(String amount) {
    return 'All of it: $amount';
  }

  @override
  String get purPaidWith => 'Paid with';

  @override
  String get purHandedOver => 'Handed over';

  @override
  String get purFromDrawer => 'From the drawer';

  @override
  String get purFromDrawerHint => 'It leaves the cash of the open shift';

  @override
  String get purEntryPurchase => 'Purchase';

  @override
  String get purEntryPayment => 'Payment';

  @override
  String get purEntryReturn => 'Goods sent back';

  @override
  String get purEntryOpening => 'Balance at the start';

  @override
  String get purEntryAdjustment => 'Correction';

  @override
  String get purEntryReversal => 'Cancelled';

  @override
  String get purEntryRefund => 'Money back from the supplier';

  @override
  String get purEntryOther => 'Other entry';

  @override
  String get purErrVoided => 'This purchase is already voided.';

  @override
  String get purErrReturned =>
      'Goods of this purchase were sent back, so it can no longer be voided or corrected.';

  @override
  String get purErrTooMuch => 'More than came and is still there to send back';

  @override
  String get purErrNothing => 'Enter how many came';

  @override
  String get purErrCash =>
      'A cash purchase has no supplier to owe: pay all of it now.';

  @override
  String get purErrPaidTooMuch => 'More than the purchase costs';

  @override
  String get purErrSupplierGone =>
      'This supplier is no longer there. Choose another.';

  @override
  String purErrGone(String name) {
    return '«$name» is no longer there. Remove the line and add it again.';
  }

  @override
  String purErrNoRate(String currency) {
    return '$currency has no exchange rate yet. Set it under Settings → Currencies.';
  }

  @override
  String purErrWaiting(String device) {
    return 'Waiting for the rest of this purchase from $device';
  }

  @override
  String get purErrEntry => 'This entry cannot be cancelled.';

  @override
  String get purErrNotFound => 'This purchase is not on this device.';

  @override
  String get purFactOn => 'Switched on';

  @override
  String get purFactOff => 'Switched off';

  @override
  String get purFactTaxIn => 'Tax is part of the cost';

  @override
  String get purFactTaxOut => 'Tax is not part of the cost';

  @override
  String purReviewDeliveryTitle(String supplier) {
    return '«$supplier»: the same delivery twice?';
  }

  @override
  String purReviewDeliveryText(String doc, String other) {
    return 'Purchases $doc and $other carry the same supplier\'s number and the same amount. If it is one delivery, void one of them: its goods and what you owe go back.';
  }

  @override
  String get purReviewVoidOne => 'One delivery: void this one';

  @override
  String get purReviewTwo => 'Two deliveries';

  @override
  String get purReviewVoidNote => 'Entered twice';

  @override
  String purReviewSupplierTitle(String name) {
    return '«$name» was added twice';
  }

  @override
  String get purReviewSupplierText =>
      'Two devices made a supplier with this name or phone. If it is one, everything of the newer one goes to the older one: purchases, products and what you owe. It can be undone.';

  @override
  String get purReviewOneSupplier => 'It is one — merge';

  @override
  String get purReviewTwoSuppliers => 'They are two';

  @override
  String purHandInPurchase(String doc, String supplier) {
    return 'Purchase $doc from «$supplier»';
  }

  @override
  String purHandInVoid(String doc, String supplier) {
    return 'Purchase $doc from «$supplier» voided';
  }

  @override
  String purHandInReturn(String doc, String supplier) {
    return 'Goods sent back $doc to «$supplier»';
  }

  @override
  String purHandInEntry(String amount, String supplier) {
    return '$amount on the account of «$supplier»';
  }

  @override
  String get purNewSupplier => 'New supplier';

  @override
  String get purEditSupplier => 'Edit the supplier';

  @override
  String get purUsualCurrency => 'Usual currency';

  @override
  String get purDeliveryDays => 'Days until a delivery comes';

  @override
  String purDeliversIn(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Delivers in $nString days',
      one: 'Delivers in 1 day',
    );
    return '$_temp0';
  }

  @override
  String get purSupplierActive => 'In use';

  @override
  String get purSupplierActiveHint =>
      'Switched off, the supplier is not offered any more; the account stays.';

  @override
  String purSameSupplierTitle(String name) {
    return 'Is it «$name»?';
  }

  @override
  String get purSameSupplierText =>
      'A supplier with this name or phone is already there.';

  @override
  String get purSameSupplierNo => 'No, add a new one';

  @override
  String get purSameSupplierYes => 'Yes, use it';

  @override
  String get purNoSuppliers => 'No suppliers yet';

  @override
  String get purPickSupplier => 'Choose the supplier';

  @override
  String get purChooseSupplier => 'Choose the supplier first';

  @override
  String get purSearchSupplier => 'Search by name or phone';

  @override
  String purAbout(String amount) {
    return 'About $amount in all';
  }

  @override
  String get purShowInactive => 'Show the switched-off ones';

  @override
  String get purSwitchedOff => 'Switched off';

  @override
  String get purNothingToPay => 'Nothing to pay';

  @override
  String purOf(String amount) {
    return 'of $amount';
  }

  @override
  String purWasDue(String date) {
    return 'Was due $date';
  }

  @override
  String purDue(String date) {
    return 'Due $date';
  }

  @override
  String get purCancelDrawer =>
      'The entry stays on the account, struck through, and a second one cancels it. It was paid from the drawer: the amount counts as back in the drawer of the open shift.';

  @override
  String get purCashHint =>
      'For what you buy without a supplier, such as at the market. It is always paid at once, so nothing is owed here.';

  @override
  String get purOweNothing => 'Nothing is owed';

  @override
  String get purPay => 'Pay';

  @override
  String get purAccount => 'Account';

  @override
  String get purCorrectBalance => 'Correct the balance';

  @override
  String purNumber(String no) {
    return 'Purchase $no';
  }

  @override
  String purPaidAs(String amount) {
    return 'Paid as $amount';
  }

  @override
  String get purPayWhichDebt => 'Which debt is paid';

  @override
  String purMoreThanOwed(String amount) {
    return '$amount more than you owe. It stays on the account in your favour.';
  }

  @override
  String get purOweThem => 'We owe them';

  @override
  String get purOweUs => 'They owe us';

  @override
  String get purOweMore => 'We owe more';

  @override
  String get purOweLess => 'We owe less';

  @override
  String get purNoDate => 'None';

  @override
  String get purSameDeliveryTitle => 'Is this delivery entered already?';

  @override
  String purSameDeliveryText(
    String doc,
    String supplier,
    String no,
    String day,
  ) {
    return 'Number $doc of «$supplier» is on purchase $no of $day.';
  }

  @override
  String get purSameDeliveryBack => 'Go back';

  @override
  String get purSameDeliveryAnyway => 'Receive it anyway';

  @override
  String get purRemoveLine => 'Remove the line';

  @override
  String get purPiece => 'piece';

  @override
  String purPriceOf(String unit) {
    return 'Price per $unit';
  }

  @override
  String get purBuyingPrice => 'Buying price';

  @override
  String purIsFor(String price, String unit) {
    return '= $price per $unit';
  }

  @override
  String get purFree => 'Came free as well';

  @override
  String get purLineDiscount => 'Discount on this line';

  @override
  String get purExpires => 'Expiry date';

  @override
  String get purShelfBefore => 'On the shelf before this delivery';

  @override
  String get purShelfHint =>
      'This product is not counted yet. Enter what you had before, and it is counted. Leave it empty to count it later.';

  @override
  String get purCorrectTitle => 'Correct the purchase';

  @override
  String get purAddProduct => 'Scan or search a product';

  @override
  String purNewProduct(String name) {
    return 'New product «$name»';
  }

  @override
  String get purDocNo => 'Supplier\'s invoice number';

  @override
  String get purCurrency => 'Currency';

  @override
  String get purNoLines => 'Nothing on the list yet. Scan or search what came.';

  @override
  String get purSameDay => 'The corrected purchase keeps its date';

  @override
  String get purDay => 'Day it came';

  @override
  String get purToday => 'Today';

  @override
  String get purMoreCosts =>
      'Invoice date, due date, discount, transport, tax, note';

  @override
  String get purMorePlain => 'Invoice date, due date, note';

  @override
  String get purPaidNow => 'Paid now';

  @override
  String get purPaidNowHint =>
      'All or a part. What is left is owed to the supplier.';

  @override
  String get purSaveCorrection => 'Save the correction';

  @override
  String get purReceive => 'Receive';

  @override
  String get purDiscount => 'Discount';

  @override
  String get purTransport => 'Transport';

  @override
  String get purTransportElsewhere => 'Transport was paid to somebody else';

  @override
  String get purTransportElsewhereHint =>
      'It is part of what the goods cost, but you do not owe it to the supplier.';

  @override
  String get purTransportApart => 'Transport, paid apart';

  @override
  String get purNotAnExpense =>
      'Do not enter it as an expense too: it is already part of the cost.';

  @override
  String get purTax => 'Tax';

  @override
  String get purTaxInCost => 'Tax is part of the cost';

  @override
  String get purTaxInCostHint =>
      'Switch it off if you get the tax on purchases back';

  @override
  String get purTaxNotInCost => 'not in the cost';

  @override
  String get purDocDay => 'Date on the supplier\'s invoice';

  @override
  String get purSomePricesMissing =>
      'Some prices are missing. They can be filled in later.';

  @override
  String purFreeCount(String qty) {
    return '+ $qty free';
  }

  @override
  String purExpiresOn(String date) {
    return 'Expires $date';
  }

  @override
  String get purPriceMissing => 'No price';

  @override
  String get purPaperPurchase => 'Goods received';

  @override
  String get purPaperReturn => 'Goods sent back';

  @override
  String purPaperPurchaseNo(String no) {
    return 'Purchase $no';
  }

  @override
  String purPaperReturnNo(String no) {
    return 'Goods sent back $no';
  }

  @override
  String purPaperFromPurchase(String no) {
    return 'From purchase $no';
  }

  @override
  String purPaperFree(String qty) {
    return '+ $qty free';
  }

  @override
  String get purPaperSupplier => 'Supplier';

  @override
  String get purPaperCashBack => 'Money back';

  @override
  String get purPaperRest => 'Still owed';

  @override
  String get purPaperOffDebt => 'Taken off the debt';

  @override
  String get purPaperVoucher => 'Payment to a supplier';

  @override
  String purPaperVoucherNo(String no) {
    return 'Voucher $no';
  }

  @override
  String get purPaperPaidTo => 'Paid to';

  @override
  String get purPaperPaidAs => 'Paid as';

  @override
  String get purPaperStatement => 'Supplier\'s statement';

  @override
  String purVoidTitle(String no) {
    return 'Void purchase $no?';
  }

  @override
  String get purVoidText =>
      'Its goods are taken off the stock again and you no longer owe it. The purchase stays on the list, marked voided.';

  @override
  String get purVoidTextPaid =>
      'Its goods are taken off the stock again and you no longer owe it. The payment made with it is cancelled too: what came from the drawer counts as back in the drawer.';

  @override
  String get purVoid => 'Void';

  @override
  String get purReasonPrices => 'Prices filled in';

  @override
  String get purCorrectText =>
      'The old purchase is voided and the corrected one takes its place, with the same date.';

  @override
  String get purCorrect => 'Correct';

  @override
  String get purVoidedBadge => 'Voided';

  @override
  String get purPricesMissingBadge => 'Prices missing';

  @override
  String get purReturnedBadge => 'Goods sent back';

  @override
  String get purReturnGoods => 'Send goods back';

  @override
  String get purCorrectedBy => 'Show the corrected purchase';

  @override
  String get purCorrects => 'Show the purchase it corrects';

  @override
  String purUnpaid(String amount) {
    return 'Still to pay: $amount';
  }

  @override
  String get purFillPrices => 'Fill in the prices';

  @override
  String purChangedCosts(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString costs changed',
      one: '1 cost changed',
    );
    return '$_temp0';
  }

  @override
  String purCodesMissing(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Load the codes of $nString cards',
      one: 'Load the code of 1 card',
    );
    return '$_temp0';
  }

  @override
  String get purSentBack => 'Sent back';

  @override
  String purCameBack(String amount) {
    return '$amount came back';
  }

  @override
  String purReturnedCount(String qty) {
    return '$qty sent back';
  }

  @override
  String purCostsEach(String amount) {
    return 'Cost of one: $amount';
  }

  @override
  String purNoMoreThan(String amount) {
    return 'No more than $amount';
  }

  @override
  String get purNothingLeft => 'Nothing of this purchase is left to send back';

  @override
  String purReturnWorth(String amount) {
    return 'Worth $amount';
  }

  @override
  String get purPaidBack => 'The supplier gave money back';

  @override
  String get purPaidBackHint => 'Otherwise you simply owe that much less';

  @override
  String get purCashGivesBack =>
      'A cash purchase has no account, so the money comes back at once.';

  @override
  String get purToDrawer => 'Put into the drawer';

  @override
  String get purSendBack => 'Send back';

  @override
  String purLeftToReturn(String qty) {
    return 'Up to $qty';
  }

  @override
  String get purHowManyBack => 'How many go back';

  @override
  String get purSellingPrice => 'Selling price';

  @override
  String get purChangedTitle => 'Changed costs';

  @override
  String get purNoChanges => 'No cost changed';

  @override
  String get purChangedHint =>
      'The suggested price keeps the margin you had. Nothing changes until you tap it.';

  @override
  String purCostWas(String cost) {
    return 'Cost $cost';
  }

  @override
  String purCostNow(String cost) {
    return 'Now $cost';
  }

  @override
  String purPriceToday(String price) {
    return 'Sells for $price';
  }

  @override
  String purMarginLeft(String percent) {
    return 'Margin now $percent';
  }

  @override
  String purPriceSet(String price) {
    return 'Price is $price now';
  }

  @override
  String purSetPrice(String price) {
    return 'Sell for $price';
  }

  @override
  String get purOtherPrice => 'Another price';

  @override
  String get purNoPurchases =>
      'No purchases yet. Tap «Receive goods» when a delivery comes.';

  @override
  String get purNothingFound => 'Nothing found';

  @override
  String get purSearchHint => 'Supplier, number or product';

  @override
  String purFilterMissing(String count) {
    return 'Prices missing ($count)';
  }

  @override
  String get purDraft => 'Not received yet';

  @override
  String purLineCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString products',
      one: '1 product',
      zero: 'No products',
    );
    return '$_temp0';
  }

  @override
  String get purDraftDelete => 'Throw this delivery away?';

  @override
  String get purDraftDeleteText =>
      'What was typed in is deleted. Nothing was received yet.';

  @override
  String get purAskRolesTitle => 'Give managers the purchase permissions?';

  @override
  String get purAskRolesText =>
      'The roles you have get nothing new by themselves. Managers could then receive goods, keep the suppliers and pay them.';

  @override
  String get purSettingsUse => 'Enter purchases';

  @override
  String get purSettingsUseHint =>
      'Suppliers, deliveries, what you owe them, and the average cost of each product';

  @override
  String get purOnTitle => 'Enter purchases from now on?';

  @override
  String get purOnText =>
      'From now on the cost of a product comes from what you buy. It starts from the cost it has today.';

  @override
  String get purOnExpenses =>
      'Do not enter deliveries as expenses any more. The profit already counts the cost of what you sell, so they would be counted twice.';

  @override
  String get purOffTitle => 'Stop entering purchases?';

  @override
  String get purOffText =>
      'Purchases and suppliers are hidden, nothing is deleted. Each product keeps the average cost it has now as its cost.';

  @override
  String get purSwitchOn => 'Switch on';

  @override
  String get purSwitchOff => 'Switch off';

  @override
  String get purPermReceive => 'Receive goods, send them back, void a purchase';

  @override
  String get purPermSuppliers => 'Add and edit suppliers, correct what is owed';

  @override
  String get purPermPay => 'See what is owed to suppliers and pay them';

  @override
  String get purAuditVoid => 'Purchase voided';

  @override
  String get purAuditReturn => 'Goods sent back to a supplier';

  @override
  String get purAuditReversal => 'Supplier entry cancelled';

  @override
  String get purAuditAdjustment => 'Supplier balance corrected';

  @override
  String get purAuditCostSet => 'Cost corrected';

  @override
  String get purAuditSettings => 'Purchases setting changed';

  @override
  String get purAuditSameDelivery => 'One delivery perhaps entered twice';

  @override
  String get purAuditSameSupplier => 'One supplier perhaps added twice';

  @override
  String get locUnknown => 'Unknown place';

  @override
  String get locOnTheWay => 'On the way';

  @override
  String get locShop => 'Shop';

  @override
  String get locNameTaken => 'Another place has this name.';

  @override
  String get locNoName => 'Type a name.';

  @override
  String locInUse(String names) {
    return 'A device sells from this place: $names. Give it another place first.';
  }

  @override
  String get locFixed => 'This place cannot be changed this way.';

  @override
  String get locAskRolesTitle => 'Give managers the permissions for places?';

  @override
  String get locAskRolesText =>
      'The roles you have get nothing new by themselves. Managers could then send and receive goods between places and apply stocktakes.';

  @override
  String get locSettingsUse => 'Several places';

  @override
  String get locSettingsUseHint =>
      'Warehouses and vans, transfers between them, stocktakes with several people';

  @override
  String get locPlacesTitle => 'Places';

  @override
  String get locPlacesHint =>
      'Warehouses, vans, and where each device sells from';

  @override
  String get locOnTitle => 'Use several places?';

  @override
  String get locOffTitle => 'Stop using several places?';

  @override
  String get locOnText =>
      'You can then add warehouses and vans, choose where each device sells from, send goods between places and count with several people. Until you add a place, nothing changes.';

  @override
  String get locOffText =>
      'Every device sells from the shop again and no screen names a place. Nothing is deleted; goods on the way stay on the way.';

  @override
  String get locSwitchOn => 'Use';

  @override
  String get locSwitchOff => 'Stop';

  @override
  String get locAdd => 'New place';

  @override
  String get locSwitchedOff => 'Switched off';

  @override
  String get locNeedsReceiptShort => 'Receives with confirmation';

  @override
  String get locOneStepShort => 'Receives in one step';

  @override
  String get locDevicesTitle => 'Where each device sells from';

  @override
  String get locDevicesHint =>
      'A sale takes its goods from this place. Nothing in the past moves.';

  @override
  String get locKindShop => 'The shop';

  @override
  String get locKindVan => 'Van';

  @override
  String get locKindWarehouse => 'Warehouse';

  @override
  String get locName => 'Name';

  @override
  String get locNeedsReceipt => 'Receive with confirmation';

  @override
  String get locNeedsReceiptHint =>
      'Goods sent here stay \"on the way\" until somebody here says what came. Off: they arrive at once (a warehouse beside the shop).';

  @override
  String get locEmptyNow => 'Empty now';

  @override
  String get locEmptyNowHint =>
      'Every product starts at 0 here; nothing to count';

  @override
  String get locActive => 'In use';

  @override
  String get locActiveHint =>
      'Switched off, the place keeps its history and is offered nowhere';

  @override
  String get locTakeFrom => 'Take from';

  @override
  String locTakeFromPlace(String place) {
    return 'From: $place';
  }

  @override
  String get locChoose => 'Choose a place';

  @override
  String get sttClosed =>
      'This stocktake is finished. Nothing more is counted in it.';

  @override
  String get sttWhere => 'Where (optional)';

  @override
  String get sttWhereHint => 'Fridge, back room…';

  @override
  String get sttCountHintHidden =>
      'Scan or search, then type how many you see. Lines of one product are added up. The main device compares them later.';

  @override
  String get sttCountHint =>
      'Scan or search, then type how many you see. Lines of one product are added up.';

  @override
  String get sttMyLines =>
      'Counted on this device — tap a mistake to count it again';

  @override
  String sttExpected(String qty) {
    return 'There should be $qty';
  }

  @override
  String get xfrTitle => 'Transfers';

  @override
  String get xfrSend => 'Send goods';

  @override
  String xfrSendCount(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'Send $_temp0';
  }

  @override
  String get xfrWaiting => 'Waiting';

  @override
  String get xfrNone => 'No transfers yet.';

  @override
  String get xfrNoneWaiting => 'Nothing is on the way.';

  @override
  String get xfrFrom => 'From';

  @override
  String get xfrTo => 'To';

  @override
  String get xfrAddHint => 'Search or scan the products to send.';

  @override
  String get xfrHowMany => 'How many to send?';

  @override
  String xfrThereIs(String qty) {
    return 'There: $qty';
  }

  @override
  String get xfrQty => 'Quantity';

  @override
  String get xfrStatusMoved => 'Moved';

  @override
  String get xfrStatusOnTheWay => 'On the way';

  @override
  String get xfrStatusShort => 'Received, part still on the way';

  @override
  String get xfrStatusReceived => 'Received';

  @override
  String get xfrStatusCancelled => 'Cancelled';

  @override
  String get xfrKindReceived => 'Received';

  @override
  String get xfrKindLater => 'Came later';

  @override
  String get xfrKindReturned => 'Never left';

  @override
  String get xfrKindLost => 'Lost';

  @override
  String get xfrKindCancelled => 'Cancelled';

  @override
  String get xfrRefusedPlaces => 'Choose two different places that are in use.';

  @override
  String get xfrRefusedEmpty => 'Add at least one product.';

  @override
  String xfrAlreadyDone(String what, String device) {
    return 'Already done: \"$what\" on $device.';
  }

  @override
  String get xfrRefusedTooMuch => 'More than is still on the way.';

  @override
  String get xfrRefusedNotOpen =>
      'Nothing can be said about this transfer now.';

  @override
  String xfrSaved(String what) {
    return 'Saved: $what';
  }

  @override
  String get xfrReceive => 'Receive';

  @override
  String get xfrCancel => 'Cancel the transfer';

  @override
  String get xfrCancelTitle => 'Cancel this transfer?';

  @override
  String get xfrCancelText =>
      'Nothing was received: everything goes back to the place it was sent from.';

  @override
  String xfrSentQty(String qty) {
    return 'Sent $qty';
  }

  @override
  String xfrReceivedQty(String qty) {
    return 'received $qty';
  }

  @override
  String xfrWayQty(String qty) {
    return 'on the way $qty';
  }

  @override
  String xfrExtraQty(String qty) {
    return 'extra $qty';
  }

  @override
  String xfrBackQty(String qty) {
    return 'back $qty';
  }

  @override
  String xfrLostQty(String qty) {
    return 'lost $qty';
  }

  @override
  String get xfrPapers => 'What became of it';

  @override
  String get xfrUndone => 'did not count: said twice';

  @override
  String get xfrReceiveHint =>
      'Type what really came. What is missing stays on the way; more than was sent is taken in.';

  @override
  String get xfrLaterHint => 'What of the rest came after all?';

  @override
  String get xfrReturnedHint =>
      'What of the rest never left? It goes back to the sender.';

  @override
  String get xfrLostHint => 'What of the rest is lost? It is written off.';

  @override
  String get xfrPaperTitle => 'Transfer';

  @override
  String xfrPaperNo(String no) {
    return 'Transfer $no';
  }

  @override
  String get xfrPaperLines => 'Products';

  @override
  String get xfrPaperHandedOver => 'Handed over by';

  @override
  String get xfrPaperTakenOver => 'Received by';

  @override
  String xfrHomeForgotten(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count transfers',
      one: '1 transfer',
    );
    return '$_temp0 not received for 3 days';
  }

  @override
  String get sttTitle => 'Stocktakes';

  @override
  String get sttNew => 'New stocktake';

  @override
  String get sttNone =>
      'No stocktakes yet. A stocktake lets several people count, and the main device compares before anything changes.';

  @override
  String sttDefaultName(String date) {
    return 'Stocktake of $date';
  }

  @override
  String get sttStatusOpen => 'Open — counting';

  @override
  String get sttStatusApplied => 'Applied';

  @override
  String get sttStatusCancelled => 'Cancelled';

  @override
  String get sttScopeAll => 'Everything';

  @override
  String get sttScopeGroup => 'Groups';

  @override
  String get sttScopeSupplier => 'A supplier\'s goods';

  @override
  String get sttScopeShelf => 'A shelf';

  @override
  String get sttScopeList => 'A list';

  @override
  String get sttName => 'Name (optional)';

  @override
  String get sttNameHint => 'End of year, drinks…';

  @override
  String get sttPlace => 'Place';

  @override
  String get sttWhat => 'What is counted';

  @override
  String get sttShelf => 'Shelf';

  @override
  String get sttShelfHint =>
      'Whatever is found there is counted; nothing is \"not counted\".';

  @override
  String get sttHide => 'Hide what there should be';

  @override
  String get sttHideHint =>
      'Recommended: people count what they see, not what the app says';

  @override
  String get sttStart => 'Start counting';

  @override
  String sttAt(String place) {
    return 'At: $place';
  }

  @override
  String sttSize(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return '$_temp0 to count';
  }

  @override
  String sttLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count lines counted',
      one: '1 line counted',
    );
    return '$_temp0';
  }

  @override
  String get sttHidden =>
      'The people counting do not see what there should be.';

  @override
  String get sttShown => 'The people counting see what there should be.';

  @override
  String sttClosedAt(String time) {
    return 'Finished $time';
  }

  @override
  String get sttCount => 'Count';

  @override
  String get sttReview => 'Review and apply';

  @override
  String get sttCancel => 'Cancel the stocktake';

  @override
  String get sttCancelTitle => 'Cancel this stocktake?';

  @override
  String get sttCancelText =>
      'Nothing it counted takes effect. It cannot be opened again.';

  @override
  String get sttReplaceTitle => 'Count it again';

  @override
  String sttReplaceWas(String qty) {
    return 'The line said $qty. The new number takes its place.';
  }

  @override
  String sttMatches(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products match',
      one: '1 product matches',
    );
    return '$_temp0';
  }

  @override
  String get sttMatchesTitle => 'Match';

  @override
  String sttTotalDifference(String amount) {
    return 'Differences worth $amount';
  }

  @override
  String get sttQuietDevices => 'Devices that have not reported';

  @override
  String sttDifferences(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count differences, largest value first',
      one: '1 difference',
    );
    return '$_temp0';
  }

  @override
  String sttDifferenceLine(String expected, String counted) {
    return 'There should be $expected, counted $counted';
  }

  @override
  String get sttCountAgainHint =>
      'Not sure about a number? Go and look, then tap \"Count again\" and enter it: it replaces the mistake.';

  @override
  String get sttTwice => 'Counted by two devices';

  @override
  String sttTwiceLine(String counts) {
    return '$counts. The same shelf twice?';
  }

  @override
  String get sttAddThem => 'Add them up';

  @override
  String sttKeepOne(String device, String qty) {
    return 'Only $device: $qty';
  }

  @override
  String sttDeviceNo(String no) {
    return 'Device $no';
  }

  @override
  String get sttSoldMeanwhile => 'Sold while it was being counted';

  @override
  String sttSoldLine(String qty, String from, String to) {
    return '$qty sold between $from and $to';
  }

  @override
  String get sttCountedAfter => 'Counted after the sales';

  @override
  String get sttCountedBefore => 'Counted before the sales';

  @override
  String sttMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products not counted',
      one: '1 product not counted',
    );
    return '$_temp0';
  }

  @override
  String get sttMissingZero => 'Set them to 0';

  @override
  String get sttMissingZeroHint => 'Off: they stay as they are';

  @override
  String get sttApply => 'Apply';

  @override
  String get sttApplyTitle => 'Apply the stocktake?';

  @override
  String sttApplyText(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products get',
      one: '1 product gets',
    );
    return '$_temp0 the counted number. The stocktake is never changed afterwards; a wrong number is counted again.';
  }

  @override
  String get sttApplyQuiet =>
      'Some devices have not reported yet. What they counted offline will arrive late and go to the review list.';

  @override
  String sttApplied(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return 'Applied: $_temp0';
  }

  @override
  String get sttEmpty => 'Nothing was counted yet.';

  @override
  String locElsewhere(String place, String qty) {
    return '$place: $qty';
  }

  @override
  String locElsewhereMove(String place, String qty, String move) {
    return '$place: $qty → move $move';
  }

  @override
  String get locReportTitle => 'Places report';

  @override
  String get locReport7 => '7 days';

  @override
  String get locReport30 => '30 days';

  @override
  String get locReport90 => '90 days';

  @override
  String get locReportNothing => 'Nothing yet.';

  @override
  String get locReportStock => 'Stock and value per place';

  @override
  String locReportProducts(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return '$_temp0';
  }

  @override
  String locReportBelowZero(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products',
      one: '1 product',
    );
    return '$_temp0 below zero, not subtracted';
  }

  @override
  String locReportNoCost(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products without a cost',
      one: '1 product without a cost',
    );
    return '$_temp0';
  }

  @override
  String get locReportPeriod => 'Period and place';

  @override
  String get locReportAllPlaces => 'All places';

  @override
  String get locReportMoves => 'Movements by type';

  @override
  String locReportLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0';
  }

  @override
  String get locReportLosses => 'Losses';

  @override
  String get locReportCountDifference => 'Count difference';

  @override
  String get locAuditPlaces => 'Places';

  @override
  String get locAuditStocktakeApplied => 'Stocktake applied';

  @override
  String get locAuditStocktakeCancelled => 'Stocktake cancelled';

  @override
  String get locAuditTransferTwice => 'Transfer said twice';

  @override
  String get locAuditTransferExtra => 'More received than sent';

  @override
  String get locAuditLateCount => 'Counted after a stocktake';

  @override
  String get locFactOn => 'Several places on';

  @override
  String get locFactOff => 'Several places off';

  @override
  String locFactAdded(String name) {
    return 'New place: $name';
  }

  @override
  String locFactReceiptOn(String name) {
    return '$name: receives with confirmation';
  }

  @override
  String locFactReceiptOff(String name) {
    return '$name: receives in one step';
  }

  @override
  String locFactActive(String name) {
    return '$name in use';
  }

  @override
  String locFactInactive(String name) {
    return '$name switched off';
  }

  @override
  String locFactDevice(String device, String place) {
    return '$device sells from $place';
  }

  @override
  String locFactZeroed(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count products set to 0',
      one: '1 product set to 0',
    );
    return '$_temp0';
  }

  @override
  String locHandInTransfer(String doc) {
    return 'Transfer $doc';
  }

  @override
  String locHandInReceipt(String what, String transfer) {
    return '$what of transfer $transfer';
  }

  @override
  String locHandInStocktake(String name, int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return 'Stocktake $name: $_temp0';
  }

  @override
  String get locPermTransfer => 'Send and receive goods between places';

  @override
  String get locPermApprove => 'Review and apply stocktakes';

  @override
  String get locScopeStock => 'Stock of';

  @override
  String get locReasonLost => 'Lost on the way';

  @override
  String locReviewTwiceTitle(String transfer) {
    return 'Transfer $transfer was said twice';
  }

  @override
  String locReviewTwiceText(String what, String device) {
    return '\"$what\" on $device came after the first word and did not count. Look at the goods if both were meant.';
  }

  @override
  String locReviewExtraTitle(String transfer) {
    return 'More came with transfer $transfer than was sent';
  }

  @override
  String locReviewExtraText(String goods, String from) {
    return '$goods. It was taken off $from.';
  }

  @override
  String locReviewLateTitle(String name) {
    return 'Counted after stocktake $name was finished';
  }

  @override
  String locReviewLateText(int nCount, String count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0 from $device did not count. Count the product again if the number is wrong.';
  }

  @override
  String get purPlace => 'Place';

  @override
  String get purWaitHint =>
      'If it never comes back, the owner can void or correct this purchase anyway — on the main device.';

  @override
  String get purAnywayTitle => 'A part of this purchase has not arrived';

  @override
  String purAnywayText(String device) {
    return '$device still has the rest of this purchase. If that device is only switched off or away, wait: turn it on near the main device and it brings the rest by itself.\n\nIf it is lost or broken and never comes back, you can void the purchase anyway. The owner\'s PIN is needed.';
  }

  @override
  String get purAnywayWait => 'Wait';

  @override
  String get purAnywayDo => 'Void anyway';

  @override
  String purAnywayWarning(String device) {
    return 'The whole purchase is voided: goods that arrived leave the stock, and nothing of it is owed or paid any more. If $device comes back after all, what it still brings of this purchase is taken back too. This cannot be undone. It is written to the activity log.';
  }

  @override
  String get purAuditVoidAnyway =>
      'Purchase voided without waiting for the rest';

  @override
  String purAuditMissingFrom(String device) {
    return 'missing: $device';
  }

  @override
  String get ownerPinReason => 'Only the owner may do this.';

  @override
  String get actPerm => 'View the activity log';

  @override
  String get actScopeLabel => 'Activity log: whose';

  @override
  String get actScopeAll => 'Everything';

  @override
  String get actScopeOwn => 'Only what they did themselves';

  @override
  String actScopeDevice(String device) {
    return 'Only the device $device';
  }

  @override
  String actScopeUser(String name) {
    return 'Only the user $name';
  }

  @override
  String get actScopeNote => 'You see a part of the log.';

  @override
  String get actNotAllowed => 'You are not allowed to open the activity log.';

  @override
  String get actSale => 'Sale';

  @override
  String get actSaleDiscount => 'Discount given';

  @override
  String get actSaleBelowCost => 'Sold below cost';

  @override
  String get actInvoiceDelete => 'Invoices deleted';

  @override
  String get actPriceChange => 'Price changed';

  @override
  String get actCostChange => 'Cost changed';

  @override
  String get actProductCreate => 'Product added';

  @override
  String get actProductEdit => 'Product changed';

  @override
  String get actProductOff => 'Product switched off';

  @override
  String get actProductOn => 'Product switched on again';

  @override
  String get actProductDelete => 'Product deleted';

  @override
  String get actCustomerCreate => 'Customer added';

  @override
  String get actCustomerEdit => 'Customer changed';

  @override
  String get actCustomerOff => 'Customer removed from the list';

  @override
  String get actCustomerOn => 'Customer back on the list';

  @override
  String get actDebtPayment => 'Debt payment received';

  @override
  String get actDebtAdd => 'Debt entered by hand';

  @override
  String get actExpenseAdd => 'Expense recorded';

  @override
  String get actStockCount => 'Stock counted';

  @override
  String get actStocktakeOpen => 'Stocktake started';

  @override
  String get actPurchaseReceive => 'Goods received';

  @override
  String get actTransferSend => 'Transfer sent';

  @override
  String get actTransferReceive => 'Transfer: goods arrived';

  @override
  String get actTransferLost => 'Transfer: goods lost on the way';

  @override
  String get actTransferReturned => 'Transfer: goods never left';

  @override
  String get actTransferCancel => 'Transfer cancelled';

  @override
  String get actVanDayEnd => 'Van: end of day';

  @override
  String actFactVanBack(String count) {
    return 'products back to the shop: $count';
  }

  @override
  String actFactVanDamaged(String count) {
    return 'products damaged: $count';
  }

  @override
  String actFactVanMissing(String count) {
    return 'products with a difference: $count';
  }

  @override
  String get actSupplierPayment => 'Supplier paid';

  @override
  String get actSupplierSave => 'Supplier added or changed';

  @override
  String get actSignIn => 'Signed in';

  @override
  String get actSignOut => 'Signed out';

  @override
  String get actPinFailed => 'Wrong PIN entered';

  @override
  String get actSettingChange => 'Setting changed';

  @override
  String get actRateChange => 'Exchange rate changed';

  @override
  String get actCurrencyChange => 'Currency changed';

  @override
  String actFactItems(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String actFactUnpaid(String amount) {
    return 'on account: $amount';
  }

  @override
  String actFactOffline(String time) {
    return 'main device not reached for $time';
  }

  @override
  String actFactSoldFor(String amount) {
    return 'sold for $amount';
  }

  @override
  String actFactCost(String amount) {
    return 'cost $amount';
  }

  @override
  String actFactPercent(String percent) {
    return '$percent %';
  }

  @override
  String actFactPaidIn(String amount) {
    return 'paid: $amount';
  }

  @override
  String actFactCounted(String amounts) {
    return 'Counted: $amounts';
  }

  @override
  String actFactAttempts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count wrong attempts in a row',
      one: '1 wrong attempt in a row',
    );
    return '$_temp0';
  }

  @override
  String actFactLocked(String time) {
    return 'locked for $time';
  }

  @override
  String get actFactRecovery => 'recovery code';

  @override
  String get actFactIdle => 'nobody touched the app';

  @override
  String get actFactNew => 'new';

  @override
  String get actFactCorrects => 'replaces an older purchase';

  @override
  String get actFactVoided => 'it was voided';

  @override
  String actFactOf(String date) {
    return 'of $date';
  }

  @override
  String actFactAccount(String number) {
    return 'Account $number';
  }

  @override
  String actFactPlace(String name) {
    return 'Place: $name';
  }

  @override
  String get actFieldActive => 'In use';

  @override
  String get actFieldLowStock => 'Warn when cards are at or under';

  @override
  String get actFieldMinStock => 'Minimum stock';

  @override
  String get actFieldNeedsAccount => 'Asks for a card or account number';

  @override
  String get actFieldFromCodes => 'Sold from the card stock';

  @override
  String get actFieldTracked => 'Stock is kept';

  @override
  String get actFieldDueDays => 'Days to pay';

  @override
  String get actFieldNextDue => 'Next renewal';

  @override
  String get actFieldDeliveryDays => 'Days until a delivery';

  @override
  String get actFieldNameAr => 'Arabic name';

  @override
  String get actFieldNameEn => 'English name';

  @override
  String get actFieldRound => 'Prices are rounded to';

  @override
  String get actFieldFactor => 'How many it holds';

  @override
  String get actListUnit => 'Unit';

  @override
  String get actListExpenseCategory => 'Expense category';

  @override
  String get actListRecurring => 'Monthly expense';

  @override
  String get actListGroup => 'Product group';

  @override
  String get actValueOn => 'on';

  @override
  String get actValueOff => 'off';

  @override
  String get actValueNone => '(empty)';

  @override
  String get actValueAuto => 'by its type';

  @override
  String get actValuePicture => 'a picture';

  @override
  String get actKindSales => 'Sales';

  @override
  String get actKindVoids => 'Voids & returns';

  @override
  String get actKindDiscounts => 'Discounts & below cost';

  @override
  String get actKindPrices => 'Prices & costs';

  @override
  String get actKindProducts => 'Products';

  @override
  String get actKindCustomers => 'Customers';

  @override
  String get actKindDebts => 'Debts & payments';

  @override
  String get actKindCash => 'Shifts, cash & expenses';

  @override
  String get actKindStock => 'Stock';

  @override
  String get actKindPurchases => 'Purchases & suppliers';

  @override
  String get actKindCards => 'Card codes';

  @override
  String get actKindDeletes => 'Deletes';

  @override
  String get actKindSignIns => 'Sign-ins & PINs';

  @override
  String get actKindUsers => 'Users & permissions';

  @override
  String get actKindSettings => 'Settings & licence';

  @override
  String get actKindDevices => 'Devices & sync';

  @override
  String get actKindBackups => 'Backups';

  @override
  String get actSearchHint => 'Search: name, number, reason…';

  @override
  String get actFilter => 'Filter';

  @override
  String get actFilterClear => 'Clear the filter';

  @override
  String get actFilterType => 'Type';

  @override
  String get actFilterUser => 'User';

  @override
  String get actFilterDevice => 'Device';

  @override
  String get actFilterProduct => 'Product';

  @override
  String get actFilterCustomer => 'Customer';

  @override
  String get actFilterAny => 'All';

  @override
  String get actFilterMin => 'Amount from';

  @override
  String get actFilterMax => 'Amount to';

  @override
  String get actFilterShow => 'Show';

  @override
  String get actEmptyFiltered => 'Nothing in the log fits this filter.';

  @override
  String actSince(String date) {
    return 'Every sale and change is in this log since $date. Before that it has only the sensitive actions.';
  }

  @override
  String get actDetailsTitle => 'Activity';

  @override
  String get actDetailWho => 'Who';

  @override
  String get actDetailWhere => 'Device';

  @override
  String get actDetailWhen => 'When';

  @override
  String get actDetailWhat => 'Details';

  @override
  String get actDetailChanged => 'What changed';

  @override
  String get actDetailBefore => 'Before';

  @override
  String get actDetailAfter => 'After';

  @override
  String get actDetailNoUser => 'No user was signed in';

  @override
  String get actDetailFixed =>
      'Lines of this log cannot be changed or deleted.';

  @override
  String get actOpenInvoice => 'Open the invoice';

  @override
  String get actOpenReturn => 'Open the return';

  @override
  String get actOpenCustomer => 'Open the customer';

  @override
  String get actOpenProduct => 'Open the product';

  @override
  String get actOpenPurchase => 'Open the purchase';

  @override
  String get actOpenSupplier => 'Open the supplier';

  @override
  String get actOpenTransfer => 'Open the transfer';

  @override
  String get actOpenStocktake => 'Open the stocktake';

  @override
  String get actOpenShift => 'Open the shift';

  @override
  String get actOpenReceipt => 'Open the receipt';

  @override
  String get actOpenGone =>
      'This document is no longer on this device: it was deleted, or it is in an archived year (Settings → Archive a year).';

  @override
  String get actExport => 'Export';

  @override
  String get actExportExcel => 'Export to Excel';

  @override
  String get actExportPdf => 'Export to PDF';

  @override
  String get actExportWorking => 'Creating the file…';

  @override
  String get actExportFailed => 'The file could not be made.';

  @override
  String actExportCut(String count) {
    return 'The file holds only the newest lines (lines: $count). For the rest, choose a shorter period.';
  }

  @override
  String actExportFilter(String text) {
    return 'Filter: $text';
  }

  @override
  String get actColWhat => 'Activity';

  @override
  String get actAlertsTitle => 'Alerts';

  @override
  String actAlertsHome(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count things to look at',
      one: '1 thing to look at',
    );
    return '$_temp0';
  }

  @override
  String actAlertsNone(String count) {
    return 'Nothing unusual. Days looked at: $count.';
  }

  @override
  String actAlertVoids(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count voids',
      one: '1 void',
    );
    return '$_temp0';
  }

  @override
  String actAlertDiscount(int n, String count, String percent) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count large discounts, up to $percent',
      one: '1 large discount, $percent',
    );
    return '$_temp0';
  }

  @override
  String actAlertBelowCost(int n, String count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count items sold below cost',
      one: '1 item sold below cost',
    );
    return '$_temp0, loss $amount';
  }

  @override
  String actAlertShortage(String amount) {
    return 'cash short by $amount';
  }

  @override
  String actAlertPriceBack(String product, String time) {
    return 'price of $product changed and changed back within $time';
  }

  @override
  String actAlertOffline(int n, String count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count sales',
      one: '1 sale',
    );
    return '$_temp0 while the main device was not reached ($time)';
  }

  @override
  String actAlertPin(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count wrong PINs',
      one: '1 wrong PIN',
    );
    return '$_temp0';
  }

  @override
  String actAlertBy(String what, String name) {
    return '$what by $name';
  }

  @override
  String actAlertOn(String what, String device) {
    return '$what on $device';
  }

  @override
  String actAlertByOn(String what, String name, String device) {
    return '$what by $name on $device';
  }

  @override
  String actMinutes(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String actHours(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String get actSetTitle => 'Alerts';

  @override
  String get actSetHint =>
      'What you are told about on the home page and in the daily summary';

  @override
  String get actSetVoids => 'Many voids by one user in a day';

  @override
  String get actSetVoidsLimit => 'From how many voids';

  @override
  String get actSetDiscount => 'Large discounts';

  @override
  String get actSetDiscountPercent => 'Above percent (%)';

  @override
  String get actSetDiscountAmount => 'Above amount (optional)';

  @override
  String get actSetBelowCost => 'Sales below cost';

  @override
  String get actSetShortage => 'Cash short when a shift is closed';

  @override
  String get actSetShortageLimit => 'Above amount (0 = any shortage)';

  @override
  String get actSetPriceBack => 'A price changed and changed back';

  @override
  String get actSetPriceBackLimit => 'Within how many minutes';

  @override
  String get actSetOffline => 'Sales while the main device is not reached';

  @override
  String get actSetOfflineLimit => 'Longer than how many minutes (at least 30)';

  @override
  String get actSetPin => 'Wrong PINs';

  @override
  String get actSetPinLimit => 'From how many in a day';

  @override
  String get actSetSummary => 'Also in the daily summary';

  @override
  String get actSetInvalid => 'Enter a whole number.';

  @override
  String get auditCurrencyField => 'Currency';

  @override
  String get actFieldDecimals => 'Decimal places';

  @override
  String get actColAmount => 'Amount';

  @override
  String get actFilterAmountWrong => 'This is not an amount.';

  @override
  String get actOpenExpense => 'Open the expense';

  @override
  String get drwTitle => 'Cash drawer';

  @override
  String get drwHint => 'A cash drawer is plugged into this printer';

  @override
  String get drwLabelMode =>
      'Not possible in label mode (TSPL): the printer has no command for a drawer there. Switch the printer to receipt mode (ESC/POS).';

  @override
  String get drwWhen => 'Open the drawer';

  @override
  String get drwNone => 'No drawer';

  @override
  String get drwNever => 'Never by itself';

  @override
  String get drwOnCash => 'On every cash sale';

  @override
  String get drwOnAll => 'On every sale';

  @override
  String get drwOpenNow => 'Open the drawer';

  @override
  String get drwOpened => 'The printer was told to open the drawer.';

  @override
  String get drwNotOpened => 'The sale is saved, but the drawer did not open.';

  @override
  String get drwPerm => 'Open the cash drawer without a sale';

  @override
  String get drwAuditOpen => 'Cash drawer opened';

  @override
  String get drwFactByHand => 'Without a sale';

  @override
  String purAnywayTextCorrect(String device) {
    return '$device still has the rest of this purchase. If that device is only switched off or away, wait: turn it on near the main device and it brings the rest by itself.\n\nIf it is lost or broken and never comes back, you can correct the purchase anyway and type in what is missing. The owner\'s PIN is needed.';
  }

  @override
  String get purAnywayCorrect => 'Correct anyway';

  @override
  String purAnywayCorrectWarning(String device) {
    return 'The corrected purchase takes the place of the old one, with the same date. Only what arrived is filled in: compare it with the supplier\'s paper and add what is missing. If $device comes back after all, what it still brings of the old purchase is taken back. It is written to the activity log.';
  }

  @override
  String get purAnywayIncomplete =>
      'A part of the old purchase never arrived. Compare the lines and the payment with the supplier\'s paper and add what is missing.';

  @override
  String purAnywayOldTotal(String total) {
    return 'The old purchase was for $total.';
  }

  @override
  String get purAuditCorrectAnyway =>
      'Purchase corrected without waiting for the rest';

  @override
  String get actNotifyChannel => 'Alerts of the activity log';

  @override
  String get actNotifyTitle => 'Notify me on this phone';

  @override
  String get actNotifyHint =>
      'A notification as soon as one of these is noticed, also while Souqi is in the background. Only for this phone.';

  @override
  String get actNotifyOpen => 'Open Souqi to see what it is.';

  @override
  String locLineFrom(String place, String names) {
    return 'From $place: $names';
  }

  @override
  String get sttAgain => 'Count again';

  @override
  String sttAgainWas(String qty) {
    return 'Counted so far: $qty. The new number takes the place of everything counted for this product, on every device.';
  }

  @override
  String get sttOpenHere =>
      'Every device can count for it. The main device checks the result and applies it.';

  @override
  String get purMergeMenu => 'Merge with another supplier';

  @override
  String get purMergePick => 'Which supplier is it?';

  @override
  String purMergeTitle(String name, String other) {
    return 'Merge «$name» into «$other»?';
  }

  @override
  String purMergeText(String name, String other) {
    return '«$other» gets everything of «$name»: purchases, goods sent back, products, and what you owe in every currency. «$name» is switched off; its old entries can still be read. You can undo this on the supplier\'s page.';
  }

  @override
  String get purMergeDo => 'Merge';

  @override
  String get purMergePinReason => 'Merging suppliers';

  @override
  String purMergedSnack(String name) {
    return 'Merged into «$name». It can be undone on the supplier\'s page.';
  }

  @override
  String purMergedIntoBanner(String name) {
    return 'Merged into «$name». Everything of this supplier is there now.';
  }

  @override
  String purAbsorbedLine(String name) {
    return '«$name» was merged into this supplier.';
  }

  @override
  String purUndoMergeText(String name, String other) {
    return '«$name» becomes a supplier of its own again and gets back what was moved to «$other»: purchases, products and the balances. Payments made to «$other» since then stay with «$other».';
  }

  @override
  String purUndoBlocked(String name) {
    return '«$name» was itself merged into another supplier since. Undo that merge first.';
  }

  @override
  String get purAuditMerge => 'Suppliers merged';

  @override
  String get purAuditMergeUndo => 'Supplier merge undone';

  @override
  String get costCorrectOf => 'The cost of';

  @override
  String costCorrectEach(String amount, String unit) {
    return 'About $amount for one $unit';
  }

  @override
  String get costPackageAverage =>
      'The average cost × what it holds. Correct it here by the package: the single piece follows.';

  @override
  String get actOrderSend => 'Goods ordered';

  @override
  String get actOrderCancel => 'Order cancelled';

  @override
  String get actProductImport => 'Products imported from Excel';

  @override
  String get actProductImportUndo => 'Product import undone';

  @override
  String impFactCreated(String n) {
    return 'New: $n';
  }

  @override
  String impFactUpdated(String n) {
    return 'Changed: $n';
  }

  @override
  String impFactCounted(String n) {
    return 'Opening stock: $n';
  }

  @override
  String impFactFailed(String n) {
    return 'Left out: $n';
  }

  @override
  String impFactDeleted(String n) {
    return 'Deleted: $n';
  }

  @override
  String impFactOff(String n) {
    return 'Switched off: $n';
  }

  @override
  String impFactRestored(String n) {
    return 'Put back as they were: $n';
  }

  @override
  String impFactKept(String n) {
    return 'Changed since, so partly kept: $n';
  }

  @override
  String ordHandIn(String doc, String supplier) {
    return 'Order $doc to “$supplier”';
  }

  @override
  String ordHandInCancel(String doc, String supplier) {
    return 'Order $doc to “$supplier” cancelled';
  }

  @override
  String get stkMoveCountUndone => 'Count taken back';

  @override
  String get ordWhatTitle => 'What to order';

  @override
  String get ordOrders => 'Orders';

  @override
  String ordOrdersOpen(String count) {
    return 'Orders ($count)';
  }

  @override
  String get ordCover => 'Should last after it comes';

  @override
  String get ordWhatHint =>
      'Fill up to, less what is there, on the way and already ordered. In whole packages.';

  @override
  String get ordSoldHint =>
      'Sold per day comes from the last 30 days, over the days a product was in stock. One that is often out is suggested higher.';

  @override
  String get ordNotCountedHint =>
      'What was never counted is not suggested. You can add it to the order.';

  @override
  String get ordNothing => 'Nothing needs ordering';

  @override
  String get ordNoSupplier => 'No supplier yet';

  @override
  String get ordNew => 'New order';

  @override
  String ordHave(String qty) {
    return '$qty there';
  }

  @override
  String ordWay(String qty) {
    return '$qty on the way';
  }

  @override
  String ordOrdered(String qty) {
    return '$qty already ordered';
  }

  @override
  String ordFill(String qty) {
    return 'Fill up to $qty';
  }

  @override
  String ordSold(String qty, String days) {
    return '$qty sold in $days';
  }

  @override
  String ordSoldInStock(String qty, String days) {
    return '$qty sold in $days in stock';
  }

  @override
  String ordOut(String n, String days) {
    return 'Out of stock on $n of $days';
  }

  @override
  String get ordBelow => 'Below zero: count it first';

  @override
  String ordTo(String supplier) {
    return 'Order to $supplier';
  }

  @override
  String get ordChooseSupplier => 'Choose the supplier';

  @override
  String get ordSendPrint => 'Send or print';

  @override
  String get ordPrices => 'Show prices on the order';

  @override
  String get ordPricesHint => 'What each product cost last time';

  @override
  String get ordDiscardTitle => 'Leave without saving the order?';

  @override
  String get ordDiscardText => 'What you changed on the list is lost.';

  @override
  String get ordDiscard => 'Leave';

  @override
  String get ordStay => 'Keep editing';

  @override
  String get ordRemove => 'Take off the order';

  @override
  String get ordErrEmpty => 'Add at least one product';

  @override
  String get ordEmpty => 'No products on the order yet';

  @override
  String ordSaved(String no) {
    return 'Order $no saved';
  }

  @override
  String get ordNone => 'No orders here';

  @override
  String get ordFilterOpen => 'Open';

  @override
  String get ordFilterCancelled => 'Cancelled';

  @override
  String get ordStateOpen => 'Nothing came yet';

  @override
  String get ordStatePartly => 'Partly received';

  @override
  String get ordStateReceived => 'Received';

  @override
  String get ordStateCancelled => 'Cancelled';

  @override
  String get ordStateRest => 'Rest cancelled';

  @override
  String ordNumber(String no) {
    return 'Order $no';
  }

  @override
  String get ordCancel => 'Cancel the order';

  @override
  String get ordCancelRest => 'Cancel the rest';

  @override
  String get ordCancelText =>
      'Nothing more is expected from it. What came stays as it is. This cannot be undone.';

  @override
  String get ordKeep => 'Keep the order';

  @override
  String ordCame(String qty, String total) {
    return '$qty of $total came';
  }

  @override
  String get ordDeliveries => 'Received from it';

  @override
  String get ordPaperTitle => 'Order';

  @override
  String ordPaperNo(String no) {
    return 'Order no. $no';
  }

  @override
  String get ordPaperTotal => 'Estimated total';

  @override
  String get ordUsualSupplier => 'Supplier of this product';

  @override
  String get ordSupplierAuto => 'Whoever it was last bought from';

  @override
  String get ordQtyIn => 'Order it by';

  @override
  String get stkFillTo => 'Fill up to';

  @override
  String get stkFillToHint =>
      'For “What to order”. Leave it empty and it is worked out from the sales.';

  @override
  String get stkFillToLess => 'It cannot be less than the minimum';

  @override
  String stkMinimumFill(String min, String fill) {
    return '$min · fill up to $fill';
  }

  @override
  String get expTitle => 'Expires soon';

  @override
  String get expHint =>
      'An estimate: the oldest goods are taken to be sold first. For the whole shop, not for each place.';

  @override
  String get expNone => 'Nothing expires in this time';

  @override
  String expWas(String date) {
    return 'Expired on $date';
  }

  @override
  String expProbably(String qty) {
    return 'About $qty left';
  }

  @override
  String expWorth(String amount) {
    return 'Worth $amount';
  }

  @override
  String get expWhere => 'From where?';

  @override
  String get repTitle => 'Stock reports';

  @override
  String get repSlow => 'Slow movers';

  @override
  String get repSlowHint => 'In stock and not sold for 30, 60 or 90 days';

  @override
  String get repExpiryHint =>
      'Goods with an expiry date, and about how many are left';

  @override
  String get repPurchases => 'Purchases of a period';

  @override
  String get repPurchasesHint => 'By supplier, product or month';

  @override
  String get repPrices => 'Price history of a product';

  @override
  String get repPricesHint =>
      'Each time it was bought, from whom and for how much';

  @override
  String get repOwed => 'What we owe, by age';

  @override
  String get repOwedHint => 'For each supplier, how long it has been unpaid';

  @override
  String get repPast => 'Stock on a past date';

  @override
  String get repPastHint =>
      'How many of each product there were at the end of that day';

  @override
  String get repNotSoldFor => 'Not sold for';

  @override
  String get repNeverSold => 'Never sold';

  @override
  String get repBySupplier => 'By supplier';

  @override
  String get repByProduct => 'By product';

  @override
  String get repByMonth => 'By month';

  @override
  String repPurchaseCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString purchases',
      one: '1 purchase',
      zero: 'No purchases',
    );
    return '$_temp0';
  }

  @override
  String repSentBack(String amount) {
    return 'Sent back $amount';
  }

  @override
  String repPricesMissing(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString without prices',
      one: '1 without prices',
    );
    return '$_temp0';
  }

  @override
  String get repPickProduct => 'Choose the product';

  @override
  String get repPriceNone => 'This product was not bought yet';

  @override
  String repOverdue(String amount) {
    return 'Overdue: $amount';
  }

  @override
  String get repDay => 'The day';

  @override
  String get repPastBefore =>
      'Stock was not kept yet on that day: what is shown is not complete.';

  @override
  String repPastArchived(String date) {
    return 'The sales before $date were archived, so the stock on an earlier day cannot be told.';
  }

  @override
  String repMovesArchived(String date) {
    return 'Sales and returns before $date were archived and are not in this list.';
  }

  @override
  String get repPastRates => 'Valued at today’s exchange rates';

  @override
  String get repColProduct => 'Product';

  @override
  String get repColQty => 'Quantity';

  @override
  String get repColUnit => 'Unit';

  @override
  String get repColValue => 'Value';

  @override
  String get repColLastSale => 'Last sale';

  @override
  String get repColExpires => 'Expiry date';

  @override
  String get repColSupplier => 'Supplier';

  @override
  String get repColPurchases => 'Purchases';

  @override
  String get repColBought => 'Bought';

  @override
  String get repColReturned => 'Sent back';

  @override
  String get repColNet => 'Net';

  @override
  String get repColMonth => 'Month';

  @override
  String get repColDate => 'Date';

  @override
  String get repColPrice => 'Price';

  @override
  String get repColCurrency => 'Currency';

  @override
  String get repColCostOne => 'Cost of one';

  @override
  String get repColChange => 'Change';

  @override
  String get repColOverdue => 'Overdue';

  @override
  String get impTitle => 'Import products from Excel';

  @override
  String get impIntro =>
      'Save the template, fill in your products, then choose the file. Nothing changes before you have seen what will happen and agreed.';

  @override
  String get impRuleMatch =>
      'A product you already have is found by its barcode, its code or its name.';

  @override
  String get impRuleEmpty =>
      'An empty cell changes nothing on a product you have.';

  @override
  String get impRuleStock =>
      'Opening stock is only written where a product was not counted yet, in the product’s own unit.';

  @override
  String impRuleNew(String unit, String currency) {
    return 'A new product needs a name and a price. Without a unit it gets “$unit”, without a currency “$currency”.';
  }

  @override
  String get impRulePackage =>
      'A package: its unit, how many of the product’s unit it holds, and its barcode and price if it has them.';

  @override
  String get impTemplate => 'Save the template';

  @override
  String get impPick => 'Choose the file';

  @override
  String get impReading => 'Reading the file…';

  @override
  String get impErrOld =>
      'This is an old Excel file, or one with a password. Save it as .xlsx without a password.';

  @override
  String get impErrNot => 'This is not an Excel file, or it is damaged.';

  @override
  String get impErrLarge =>
      'The file is too large. Split it into smaller ones.';

  @override
  String impErrRows(String n, String max) {
    return 'The file has $n rows; at most $max can be imported at once. Split it.';
  }

  @override
  String get impErrHeader =>
      'No row of column headers was found. Use the headers of the template as they are.';

  @override
  String get impErrEmpty => 'No products in this file';

  @override
  String impCountNew(String count) {
    return 'New ($count)';
  }

  @override
  String impCountUpdate(String count) {
    return 'Changed ($count)';
  }

  @override
  String impCountSame(String count) {
    return 'Unchanged ($count)';
  }

  @override
  String impCountError(String count) {
    return 'Errors ($count)';
  }

  @override
  String get impCreate => 'Add the new products';

  @override
  String get impUpdate => 'Change the products you have';

  @override
  String get impSkipHint => 'Switched off, these rows are skipped.';

  @override
  String impIgnored(String names) {
    return 'Columns that are not known and not read: $names';
  }

  @override
  String impNewGroups(String names) {
    return 'Groups that will be added: $names';
  }

  @override
  String impNewSuppliers(String names) {
    return 'Suppliers that will be added: $names';
  }

  @override
  String impAndMore(String names, String n) {
    return '$names and $n more';
  }

  @override
  String impErrorsSkipped(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$nString rows have errors and are left out. Correct them in the file and choose it again.',
      one: '1 row has an error and is left out. Correct it in the file and choose it again.',
    );
    return '$_temp0';
  }

  @override
  String impRow(String n) {
    return 'Row $n';
  }

  @override
  String get impOnAgain => 'It was switched off and will be offered again';

  @override
  String get impStockKept => 'Already counted: its stock stays as it is';

  @override
  String impStart(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Import $nString products',
      one: 'Import 1 product',
    );
    return '$_temp0';
  }

  @override
  String get impNothing => 'Nothing to import';

  @override
  String get impSureText =>
      'You can go on selling meanwhile, and take the whole import back afterwards.';

  @override
  String get impSureOld =>
      'The import before this one can then no longer be taken back.';

  @override
  String impRunning(String done, String total) {
    return 'Importing: $done of $total';
  }

  @override
  String impUndoing(String left) {
    return 'Taking it back: $left left';
  }

  @override
  String get impMeanwhile => 'You can go on selling. Do not close the app.';

  @override
  String get impDone => 'The import is finished';

  @override
  String get impLast => 'The last import';

  @override
  String impStopped(String done, String total) {
    return 'The import stopped at $done of $total';
  }

  @override
  String get impUndoStopped => 'The undo stopped before it was finished';

  @override
  String get impResume => 'Go on importing';

  @override
  String get impUndo => 'Take the whole import back';

  @override
  String get impUndoResume => 'Go on taking it back';

  @override
  String get impUndoText =>
      'New products are deleted. Those with stock or sales are switched off instead. What was changed goes back to what it was, except what you changed since.';

  @override
  String get impUndone => 'The import was taken back';

  @override
  String get impFailedText =>
      'It stopped. What was imported so far stays. You can go on, or take it back.';

  @override
  String get impBadName => 'The name is missing';

  @override
  String get impBadPrice => 'The price is missing';

  @override
  String impBadNumber(String column, String text) {
    return '$column: “$text” is not a valid number';
  }

  @override
  String impBadUnit(String column, String text) {
    return '$column: there is no unit “$text”';
  }

  @override
  String impBadCurrency(String column, String text) {
    return '$column: there is no currency “$text”';
  }

  @override
  String impBarcodeTwice(String text, String row) {
    return 'Barcode $text is twice in the file (row $row)';
  }

  @override
  String impCodeTwice(String text, String row) {
    return 'Code $text is twice in the file (row $row)';
  }

  @override
  String impNameTwice(String row) {
    return 'The name is twice in the file (row $row)';
  }

  @override
  String impProductTwice(String row) {
    return 'This is the same product as in row $row';
  }

  @override
  String impBarcodeTaken(String text, String name) {
    return 'Barcode $text belongs to “$name”';
  }

  @override
  String impCodeTaken(String text, String name) {
    return 'Code $text belongs to “$name”';
  }

  @override
  String impBarcodeDiffers(String barcode) {
    return 'You have a product of this name with the barcode $barcode. Change the name or the barcode.';
  }

  @override
  String get impNameAmbiguous =>
      'You have several products of this name. Fill in the barcode or the code.';

  @override
  String impUnitDiffers(String name) {
    return 'This product is kept in “$name”. The import does not change that.';
  }

  @override
  String impCurrencyDiffers(String column, String name) {
    return '$column: this product is priced in $name. The import does not change that.';
  }

  @override
  String impPackageUnitMissing(String column) {
    return '$column: the package has no unit';
  }

  @override
  String impPackageUnitTwice(String column, String text) {
    return '$column: “$text” is the product’s own unit, or there twice';
  }

  @override
  String impPackageFactorMissing(String column, String text) {
    return '$column: how many does “$text” hold? That is missing';
  }

  @override
  String impTooManyPackages(String n) {
    return 'More packages than a product can have ($n)';
  }

  @override
  String impNotGoods(String column) {
    return '$column: no stock is kept of this product (a service, cards, or stock switched off)';
  }

  @override
  String get impColCode => 'Code';

  @override
  String get impColName => 'Product name';

  @override
  String get impColBarcode => 'Barcode';

  @override
  String get impColUnit => 'Unit';

  @override
  String get impColPrice => 'Price';

  @override
  String get impColCurrency => 'Currency';

  @override
  String get impColCost => 'Cost';

  @override
  String get impColCostCurrency => 'Cost currency';

  @override
  String get impColGroup => 'Group';

  @override
  String get impColSupplier => 'Supplier';

  @override
  String impColPackageUnit(String n) {
    return 'Package $n';
  }

  @override
  String impColPackageFactor(String n) {
    return 'Package $n holds';
  }

  @override
  String impColPackageBarcode(String n) {
    return 'Package $n barcode';
  }

  @override
  String impColPackagePrice(String n) {
    return 'Package $n price';
  }

  @override
  String impColStock(String place) {
    return 'Stock: $place';
  }

  @override
  String get impSheet => 'Products';

  @override
  String get impSheetHelp => 'Help';

  @override
  String get impHelpUnits => 'Units';

  @override
  String get impHelpCurrencies => 'Currencies';

  @override
  String get impPinReason => 'Enter the PIN to import products.';

  @override
  String impUndoneMany(String deleted, String off, String restored) {
    return '$deleted deleted · $off switched off · $restored put back';
  }

  @override
  String impUndoKept(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString products were changed since and kept that',
      one: '1 product was changed since and kept that',
    );
    return '$_temp0';
  }
}
