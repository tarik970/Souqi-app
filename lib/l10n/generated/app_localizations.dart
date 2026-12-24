// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('tr'),
  ];

  /// Application name, shown in the app bar and task switcher
  ///
  /// In en, this message translates to:
  /// **'Souqi'**
  String get appTitle;

  /// No description provided for @navSale.
  ///
  /// In en, this message translates to:
  /// **'Sale'**
  String get navSale;

  /// No description provided for @navProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get navProducts;

  /// No description provided for @navArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get navArchive;

  /// No description provided for @navStats.
  ///
  /// In en, this message translates to:
  /// **'Statistics'**
  String get navStats;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @fieldRequired.
  ///
  /// In en, this message translates to:
  /// **'This field is required'**
  String get fieldRequired;

  /// No description provided for @activeLabel.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get activeLabel;

  /// No description provided for @setupWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Souqi'**
  String get setupWelcome;

  /// No description provided for @setupIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose the app language and your shop type. You can change both later in Settings.'**
  String get setupIntro;

  /// No description provided for @setupLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get setupLanguage;

  /// No description provided for @languageArabic.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get languageArabic;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// Name of the Turkish language in the language picker. Always written in Turkish, in every locale.
  ///
  /// In en, this message translates to:
  /// **'Türkçe'**
  String get languageTurkish;

  /// No description provided for @setupShopType.
  ///
  /// In en, this message translates to:
  /// **'Shop type'**
  String get setupShopType;

  /// No description provided for @shopTypeGrocery.
  ///
  /// In en, this message translates to:
  /// **'Grocery'**
  String get shopTypeGrocery;

  /// No description provided for @shopTypeCards.
  ///
  /// In en, this message translates to:
  /// **'Cards & subscriptions'**
  String get shopTypeCards;

  /// No description provided for @shopTypeBoth.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get shopTypeBoth;

  /// No description provided for @setupStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get setupStart;

  /// No description provided for @searchProductsHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or code'**
  String get searchProductsHint;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterGoods.
  ///
  /// In en, this message translates to:
  /// **'Goods'**
  String get filterGoods;

  /// No description provided for @filterServices.
  ///
  /// In en, this message translates to:
  /// **'Cards & services'**
  String get filterServices;

  /// No description provided for @addProduct.
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get addProduct;

  /// No description provided for @editProduct.
  ///
  /// In en, this message translates to:
  /// **'Edit product'**
  String get editProduct;

  /// No description provided for @productName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get productName;

  /// No description provided for @productCode.
  ///
  /// In en, this message translates to:
  /// **'Code (optional)'**
  String get productCode;

  /// No description provided for @productCodeTaken.
  ///
  /// In en, this message translates to:
  /// **'This code is already used'**
  String get productCodeTaken;

  /// No description provided for @productKind.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get productKind;

  /// No description provided for @kindGoods.
  ///
  /// In en, this message translates to:
  /// **'Goods'**
  String get kindGoods;

  /// No description provided for @kindService.
  ///
  /// In en, this message translates to:
  /// **'Card / service'**
  String get kindService;

  /// No description provided for @productUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get productUnit;

  /// No description provided for @productPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get productPrice;

  /// No description provided for @invalidPrice.
  ///
  /// In en, this message translates to:
  /// **'Invalid price'**
  String get invalidPrice;

  /// No description provided for @productCurrency.
  ///
  /// In en, this message translates to:
  /// **'Price currency'**
  String get productCurrency;

  /// No description provided for @favoriteLabel.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get favoriteLabel;

  /// No description provided for @requiresAccount.
  ///
  /// In en, this message translates to:
  /// **'Requires customer account'**
  String get requiresAccount;

  /// No description provided for @requiresAccountHint.
  ///
  /// In en, this message translates to:
  /// **'A sale of this item must be linked to a customer\'s card or account number'**
  String get requiresAccountHint;

  /// No description provided for @showInactive.
  ///
  /// In en, this message translates to:
  /// **'Show inactive'**
  String get showInactive;

  /// No description provided for @inactiveBadge.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get inactiveBadge;

  /// No description provided for @deleteProductTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete product?'**
  String get deleteProductTitle;

  /// No description provided for @deleteProductMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String deleteProductMessage(String name);

  /// No description provided for @productDeactivatedMessage.
  ///
  /// In en, this message translates to:
  /// **'This product is used in invoices or as an account\'s default package, so it was deactivated instead of deleted.'**
  String get productDeactivatedMessage;

  /// No description provided for @noProducts.
  ///
  /// In en, this message translates to:
  /// **'No products yet'**
  String get noProducts;

  /// No description provided for @unitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get unitsTitle;

  /// No description provided for @addUnit.
  ///
  /// In en, this message translates to:
  /// **'Add unit'**
  String get addUnit;

  /// No description provided for @editUnit.
  ///
  /// In en, this message translates to:
  /// **'Edit unit'**
  String get editUnit;

  /// No description provided for @unitName.
  ///
  /// In en, this message translates to:
  /// **'Unit name'**
  String get unitName;

  /// No description provided for @presetBadge.
  ///
  /// In en, this message translates to:
  /// **'Preset'**
  String get presetBadge;

  /// No description provided for @deleteUnitTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete unit?'**
  String get deleteUnitTitle;

  /// No description provided for @deleteUnitMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String deleteUnitMessage(String name);

  /// No description provided for @unitInUse.
  ///
  /// In en, this message translates to:
  /// **'Cannot delete: {count, plural, =1{1 product uses} other{{count} products use}} this unit'**
  String unitInUse(int count);

  /// No description provided for @settingsCurrencies.
  ///
  /// In en, this message translates to:
  /// **'Currencies & exchange rates'**
  String get settingsCurrencies;

  /// No description provided for @showPoweredBy.
  ///
  /// In en, this message translates to:
  /// **'Show \"Powered by Souqi\" on invoices'**
  String get showPoweredBy;

  /// No description provided for @poweredByFooter.
  ///
  /// In en, this message translates to:
  /// **'Powered by Souqi'**
  String get poweredByFooter;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About Souqi'**
  String get aboutTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Souqi — Sales & invoicing system'**
  String get aboutTagline;

  /// No description provided for @versionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String versionLabel(String version);

  /// No description provided for @currenciesTitle.
  ///
  /// In en, this message translates to:
  /// **'Currencies'**
  String get currenciesTitle;

  /// No description provided for @addCurrency.
  ///
  /// In en, this message translates to:
  /// **'Add currency'**
  String get addCurrency;

  /// No description provided for @editCurrency.
  ///
  /// In en, this message translates to:
  /// **'Edit currency'**
  String get editCurrency;

  /// No description provided for @currencyCode.
  ///
  /// In en, this message translates to:
  /// **'Code (e.g. USD)'**
  String get currencyCode;

  /// No description provided for @currencyCodeExists.
  ///
  /// In en, this message translates to:
  /// **'This code already exists'**
  String get currencyCodeExists;

  /// No description provided for @currencyNameAr.
  ///
  /// In en, this message translates to:
  /// **'Arabic name'**
  String get currencyNameAr;

  /// No description provided for @currencyNameEn.
  ///
  /// In en, this message translates to:
  /// **'English name'**
  String get currencyNameEn;

  /// No description provided for @currencySymbol.
  ///
  /// In en, this message translates to:
  /// **'Symbol'**
  String get currencySymbol;

  /// No description provided for @currencyDecimals.
  ///
  /// In en, this message translates to:
  /// **'Decimal places'**
  String get currencyDecimals;

  /// No description provided for @exchangeRate.
  ///
  /// In en, this message translates to:
  /// **'Exchange rate'**
  String get exchangeRate;

  /// No description provided for @rateHint.
  ///
  /// In en, this message translates to:
  /// **'1 {code} = ? {base}'**
  String rateHint(String code, String base);

  /// No description provided for @rateDisplay.
  ///
  /// In en, this message translates to:
  /// **'1 {code} = {value} {base}'**
  String rateDisplay(String code, String value, String base);

  /// No description provided for @invalidRate.
  ///
  /// In en, this message translates to:
  /// **'Invalid exchange rate'**
  String get invalidRate;

  /// No description provided for @rateUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Rate updated: {date}'**
  String rateUpdatedAt(String date);

  /// No description provided for @rateNeverUpdated.
  ///
  /// In en, this message translates to:
  /// **'Rate not set yet'**
  String get rateNeverUpdated;

  /// No description provided for @updateRate.
  ///
  /// In en, this message translates to:
  /// **'Update rate'**
  String get updateRate;

  /// No description provided for @baseBadge.
  ///
  /// In en, this message translates to:
  /// **'Base'**
  String get baseBadge;

  /// No description provided for @setAsBase.
  ///
  /// In en, this message translates to:
  /// **'Set as base currency'**
  String get setAsBase;

  /// No description provided for @baseChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change base currency?'**
  String get baseChangeTitle;

  /// No description provided for @baseChangeWarning.
  ///
  /// In en, this message translates to:
  /// **'All totals and statistics use the base currency. Exchange rates of the other currencies must be entered again against {code}.'**
  String baseChangeWarning(String code);

  /// No description provided for @baseChangeLocked.
  ///
  /// In en, this message translates to:
  /// **'The base currency is locked because invoices or debts already exist.'**
  String get baseChangeLocked;

  /// No description provided for @cannotDisableBase.
  ///
  /// In en, this message translates to:
  /// **'The base currency cannot be disabled.'**
  String get cannotDisableBase;

  /// No description provided for @saleFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get saleFavorites;

  /// No description provided for @saleFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'Starred products and your best sellers appear here as one-tap buttons'**
  String get saleFavoritesHint;

  /// No description provided for @saleSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Type an item name or code'**
  String get saleSearchHint;

  /// No description provided for @cartEmpty.
  ///
  /// In en, this message translates to:
  /// **'Cart is empty'**
  String get cartEmpty;

  /// No description provided for @cartEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Type an item name to sell it, or tap a favorite'**
  String get cartEmptyHint;

  /// No description provided for @noMatchingProducts.
  ///
  /// In en, this message translates to:
  /// **'No matching products'**
  String get noMatchingProducts;

  /// No description provided for @codeNotFound.
  ///
  /// In en, this message translates to:
  /// **'No item with code {code}'**
  String codeNotFound(String code);

  /// No description provided for @invoiceCurrency.
  ///
  /// In en, this message translates to:
  /// **'Invoice currency'**
  String get invoiceCurrency;

  /// No description provided for @subtotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get subtotalLabel;

  /// No description provided for @discountLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get discountLabel;

  /// No description provided for @totalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get totalLabel;

  /// No description provided for @itemsCount.
  ///
  /// In en, this message translates to:
  /// **'Items: {count}'**
  String itemsCount(int count);

  /// No description provided for @quantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get quantityLabel;

  /// No description provided for @unitPriceLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit price'**
  String get unitPriceLabel;

  /// No description provided for @unitPriceThisSaleOnly.
  ///
  /// In en, this message translates to:
  /// **'This sale only — the saved product price does not change'**
  String get unitPriceThisSaleOnly;

  /// No description provided for @lineTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Line total'**
  String get lineTotalLabel;

  /// No description provided for @addToCart.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addToCart;

  /// No description provided for @updateLine.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateLine;

  /// No description provided for @clearCartTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear cart?'**
  String get clearCartTitle;

  /// No description provided for @clearCartMessage.
  ///
  /// In en, this message translates to:
  /// **'All items in this sale will be removed.'**
  String get clearCartMessage;

  /// No description provided for @clearCart.
  ///
  /// In en, this message translates to:
  /// **'Clear cart'**
  String get clearCart;

  /// No description provided for @removeLine.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeLine;

  /// No description provided for @invalidQuantity.
  ///
  /// In en, this message translates to:
  /// **'Invalid quantity'**
  String get invalidQuantity;

  /// No description provided for @quantityMustBePositive.
  ///
  /// In en, this message translates to:
  /// **'Quantity must be greater than zero'**
  String get quantityMustBePositive;

  /// No description provided for @discountTitle.
  ///
  /// In en, this message translates to:
  /// **'Invoice discount'**
  String get discountTitle;

  /// No description provided for @discountTypeAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get discountTypeAmount;

  /// No description provided for @discountTypePercent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get discountTypePercent;

  /// No description provided for @discountNone.
  ///
  /// In en, this message translates to:
  /// **'No discount'**
  String get discountNone;

  /// No description provided for @invalidDiscount.
  ///
  /// In en, this message translates to:
  /// **'Invalid discount'**
  String get invalidDiscount;

  /// No description provided for @discountCappedNote.
  ///
  /// In en, this message translates to:
  /// **'The discount cannot exceed the subtotal.'**
  String get discountCappedNote;

  /// No description provided for @quickItemTitle.
  ///
  /// In en, this message translates to:
  /// **'Quick item'**
  String get quickItemTitle;

  /// No description provided for @quickItemHint.
  ///
  /// In en, this message translates to:
  /// **'Sold once, without saving a product'**
  String get quickItemHint;

  /// No description provided for @quickItemName.
  ///
  /// In en, this message translates to:
  /// **'Item name'**
  String get quickItemName;

  /// No description provided for @saveAsProduct.
  ///
  /// In en, this message translates to:
  /// **'Save as a product too'**
  String get saveAsProduct;

  /// No description provided for @unitOptional.
  ///
  /// In en, this message translates to:
  /// **'Unit (optional)'**
  String get unitOptional;

  /// No description provided for @unitNone.
  ///
  /// In en, this message translates to:
  /// **'No unit'**
  String get unitNone;

  /// No description provided for @ratesTitle.
  ///
  /// In en, this message translates to:
  /// **'Exchange rates'**
  String get ratesTitle;

  /// No description provided for @rateNeeded.
  ///
  /// In en, this message translates to:
  /// **'Set the exchange rate for {code} before saving this sale'**
  String rateNeeded(String code);

  /// No description provided for @secondaryTotalTitle.
  ///
  /// In en, this message translates to:
  /// **'Secondary total'**
  String get secondaryTotalTitle;

  /// No description provided for @secondaryTotalNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get secondaryTotalNone;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// Top row of the sale search: sells the typed text as a new item
  ///
  /// In en, this message translates to:
  /// **'Add «{name}»'**
  String addNewItem(String name);

  /// No description provided for @newItemDontSave.
  ///
  /// In en, this message translates to:
  /// **'Don\'t save as a product'**
  String get newItemDontSave;

  /// No description provided for @newItemMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get newItemMore;

  /// No description provided for @newItemLess.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get newItemLess;

  /// No description provided for @unitPriceUpdatesProduct.
  ///
  /// In en, this message translates to:
  /// **'A changed price is also saved to the product when the invoice is saved'**
  String get unitPriceUpdatesProduct;

  /// No description provided for @cartNewProduct.
  ///
  /// In en, this message translates to:
  /// **'New product'**
  String get cartNewProduct;

  /// No description provided for @cartPriceWillUpdate.
  ///
  /// In en, this message translates to:
  /// **'New price will be saved'**
  String get cartPriceWillUpdate;

  /// No description provided for @sectionSelling.
  ///
  /// In en, this message translates to:
  /// **'Selling'**
  String get sectionSelling;

  /// No description provided for @settingSaveNewItems.
  ///
  /// In en, this message translates to:
  /// **'Save new items as products'**
  String get settingSaveNewItems;

  /// No description provided for @settingSaveNewItemsHint.
  ///
  /// In en, this message translates to:
  /// **'An item typed during a sale is saved when its invoice is saved'**
  String get settingSaveNewItemsHint;

  /// No description provided for @settingUpdatePrices.
  ///
  /// In en, this message translates to:
  /// **'Update product price from sales'**
  String get settingUpdatePrices;

  /// No description provided for @settingUpdatePricesHint.
  ///
  /// In en, this message translates to:
  /// **'A price changed during a sale becomes the product\'s saved price'**
  String get settingUpdatePricesHint;

  /// No description provided for @settingAutoFavorites.
  ///
  /// In en, this message translates to:
  /// **'Automatic favorites'**
  String get settingAutoFavorites;

  /// No description provided for @settingAutoFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'After your starred products, the favorites bar shows the best sellers of the last 30 days'**
  String get settingAutoFavoritesHint;

  /// No description provided for @invoiceSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'Invoice saved'**
  String get invoiceSavedTitle;

  /// No description provided for @invoiceNoLabel.
  ///
  /// In en, this message translates to:
  /// **'Invoice no. {no}'**
  String invoiceNoLabel(String no);

  /// No description provided for @printInvoice.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get printInvoice;

  /// No description provided for @sharePdf.
  ///
  /// In en, this message translates to:
  /// **'Share as PDF'**
  String get sharePdf;

  /// No description provided for @newSale.
  ///
  /// In en, this message translates to:
  /// **'New sale'**
  String get newSale;

  /// No description provided for @backToHome.
  ///
  /// In en, this message translates to:
  /// **'Back to home'**
  String get backToHome;

  /// No description provided for @setupPrinterQuestion.
  ///
  /// In en, this message translates to:
  /// **'Do you have a receipt printer?'**
  String get setupPrinterQuestion;

  /// No description provided for @setupPrinterYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, I print invoices'**
  String get setupPrinterYes;

  /// No description provided for @setupPrinterNo.
  ///
  /// In en, this message translates to:
  /// **'No, I share them (image / WhatsApp)'**
  String get setupPrinterNo;

  /// No description provided for @invoiceSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Invoice & printing'**
  String get invoiceSettingsTitle;

  /// No description provided for @previewTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get previewTitle;

  /// No description provided for @sectionOutput.
  ///
  /// In en, this message translates to:
  /// **'After saving a sale'**
  String get sectionOutput;

  /// No description provided for @outputModePrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get outputModePrint;

  /// No description provided for @outputModeShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get outputModeShare;

  /// No description provided for @outputModeBoth.
  ///
  /// In en, this message translates to:
  /// **'Print + Share'**
  String get outputModeBoth;

  /// No description provided for @outputModeHint.
  ///
  /// In en, this message translates to:
  /// **'Sets the main button after a sale is saved. The other actions stay in the menu.'**
  String get outputModeHint;

  /// No description provided for @sectionPrinter.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth printer'**
  String get sectionPrinter;

  /// No description provided for @printerNone.
  ///
  /// In en, this message translates to:
  /// **'No printer selected'**
  String get printerNone;

  /// No description provided for @choosePrinter.
  ///
  /// In en, this message translates to:
  /// **'Choose printer'**
  String get choosePrinter;

  /// No description provided for @forgetPrinter.
  ///
  /// In en, this message translates to:
  /// **'Forget this printer'**
  String get forgetPrinter;

  /// No description provided for @pairedDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Paired devices'**
  String get pairedDevicesTitle;

  /// No description provided for @noPairedDevices.
  ///
  /// In en, this message translates to:
  /// **'No paired devices. Pair the printer in the phone\'s Bluetooth settings first (the PIN is usually 0000 or 1234), then come back.'**
  String get noPairedDevices;

  /// No description provided for @openBluetoothSettings.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth settings'**
  String get openBluetoothSettings;

  /// No description provided for @openAppSettings.
  ///
  /// In en, this message translates to:
  /// **'App settings'**
  String get openAppSettings;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @testPrint.
  ///
  /// In en, this message translates to:
  /// **'Test print'**
  String get testPrint;

  /// No description provided for @feedLinesLabel.
  ///
  /// In en, this message translates to:
  /// **'Blank lines after printing'**
  String get feedLinesLabel;

  /// No description provided for @cutPaperLabel.
  ///
  /// In en, this message translates to:
  /// **'Cut the paper after printing'**
  String get cutPaperLabel;

  /// No description provided for @cutPaperHint.
  ///
  /// In en, this message translates to:
  /// **'Only for printers with a cutter'**
  String get cutPaperHint;

  /// No description provided for @sectionPaper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get sectionPaper;

  /// No description provided for @paperWidthLabel.
  ///
  /// In en, this message translates to:
  /// **'Paper width'**
  String get paperWidthLabel;

  /// No description provided for @paperWidthPreset.
  ///
  /// In en, this message translates to:
  /// **'{mm} mm'**
  String paperWidthPreset(String mm);

  /// No description provided for @paperCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get paperCustom;

  /// No description provided for @paperWidthMmLabel.
  ///
  /// In en, this message translates to:
  /// **'Paper width (mm)'**
  String get paperWidthMmLabel;

  /// No description provided for @printerDpiLabel.
  ///
  /// In en, this message translates to:
  /// **'Printer resolution (DPI)'**
  String get printerDpiLabel;

  /// No description provided for @sideMarginLabel.
  ///
  /// In en, this message translates to:
  /// **'Side margin (mm)'**
  String get sideMarginLabel;

  /// No description provided for @printableWidthInfo.
  ///
  /// In en, this message translates to:
  /// **'Printable width: {dots} dots ({mm} mm)'**
  String printableWidthInfo(String dots, String mm);

  /// No description provided for @advancedSection.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get advancedSection;

  /// No description provided for @printableDotsOverrideLabel.
  ///
  /// In en, this message translates to:
  /// **'Printable width (dots)'**
  String get printableDotsOverrideLabel;

  /// No description provided for @printableDotsOverrideHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to compute it from the paper width, margin and DPI'**
  String get printableDotsOverrideHint;

  /// No description provided for @invalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Invalid number'**
  String get invalidNumber;

  /// No description provided for @sectionShop.
  ///
  /// In en, this message translates to:
  /// **'Shop details'**
  String get sectionShop;

  /// No description provided for @shopNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Shop name'**
  String get shopNameLabel;

  /// No description provided for @logoLabel.
  ///
  /// In en, this message translates to:
  /// **'Logo'**
  String get logoLabel;

  /// No description provided for @logoHint.
  ///
  /// In en, this message translates to:
  /// **'A simple dark logo on a white background prints best'**
  String get logoHint;

  /// No description provided for @pickLogo.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get pickLogo;

  /// No description provided for @removeLogo.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeLogo;

  /// No description provided for @logoError.
  ///
  /// In en, this message translates to:
  /// **'This image could not be read'**
  String get logoError;

  /// No description provided for @headerTextLabel.
  ///
  /// In en, this message translates to:
  /// **'Header text'**
  String get headerTextLabel;

  /// No description provided for @footerTextLabel.
  ///
  /// In en, this message translates to:
  /// **'Footer text'**
  String get footerTextLabel;

  /// No description provided for @sectionContent.
  ///
  /// In en, this message translates to:
  /// **'Invoice content'**
  String get sectionContent;

  /// No description provided for @invoiceLanguageLabel.
  ///
  /// In en, this message translates to:
  /// **'Invoice language'**
  String get invoiceLanguageLabel;

  /// No description provided for @baseFontSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get baseFontSizeLabel;

  /// No description provided for @showItemCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Item code'**
  String get showItemCodeLabel;

  /// No description provided for @showUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get showUnitLabel;

  /// No description provided for @showUnitPriceLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit price'**
  String get showUnitPriceLabel;

  /// No description provided for @showDateTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Date and time'**
  String get showDateTimeLabel;

  /// No description provided for @showInvoiceNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Invoice number'**
  String get showInvoiceNumberLabel;

  /// No description provided for @showCustomerNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Customer name'**
  String get showCustomerNameLabel;

  /// No description provided for @showCustomerPhoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Customer phone'**
  String get showCustomerPhoneLabel;

  /// No description provided for @showAccountNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Account / card number'**
  String get showAccountNumberLabel;

  /// No description provided for @maskAccountLabel.
  ///
  /// In en, this message translates to:
  /// **'Hide all but the last 4 digits'**
  String get maskAccountLabel;

  /// No description provided for @sectionCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currencies on the invoice'**
  String get sectionCurrency;

  /// No description provided for @currencyDisplayLabel.
  ///
  /// In en, this message translates to:
  /// **'Write the currency as'**
  String get currencyDisplayLabel;

  /// No description provided for @currencyDisplaySymbol.
  ///
  /// In en, this message translates to:
  /// **'Symbol'**
  String get currencyDisplaySymbol;

  /// No description provided for @currencyDisplayCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get currencyDisplayCode;

  /// No description provided for @extraCurrenciesLabel.
  ///
  /// In en, this message translates to:
  /// **'Also show the total in'**
  String get extraCurrenciesLabel;

  /// No description provided for @extraCurrenciesHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 2 currencies. The exchange rate used is printed under the total.'**
  String get extraCurrenciesHint;

  /// No description provided for @extraCurrenciesNone.
  ///
  /// In en, this message translates to:
  /// **'Set the exchange rate of another currency to use this.'**
  String get extraCurrenciesNone;

  /// No description provided for @sectionSharing.
  ///
  /// In en, this message translates to:
  /// **'Sharing'**
  String get sectionSharing;

  /// No description provided for @shareWidthLabel.
  ///
  /// In en, this message translates to:
  /// **'Width of the shared image'**
  String get shareWidthLabel;

  /// No description provided for @shareWidthSameAsPaper.
  ///
  /// In en, this message translates to:
  /// **'Same as the paper'**
  String get shareWidthSameAsPaper;

  /// No description provided for @shareWidthMmLabel.
  ///
  /// In en, this message translates to:
  /// **'Share width (mm)'**
  String get shareWidthMmLabel;

  /// No description provided for @defaultCountryCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Default country code'**
  String get defaultCountryCodeLabel;

  /// No description provided for @defaultCountryCodeHint.
  ///
  /// In en, this message translates to:
  /// **'For sending on WhatsApp: a number typed as 09… is sent to +{code} 9…'**
  String defaultCountryCodeHint(String code);

  /// No description provided for @invoiceCustomerLabel.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get invoiceCustomerLabel;

  /// No description provided for @invoicePhoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get invoicePhoneLabel;

  /// No description provided for @invoiceAccountLabel.
  ///
  /// In en, this message translates to:
  /// **'Account no.'**
  String get invoiceAccountLabel;

  /// No description provided for @sampleItemSugar.
  ///
  /// In en, this message translates to:
  /// **'Sugar'**
  String get sampleItemSugar;

  /// No description provided for @sampleItemTea.
  ///
  /// In en, this message translates to:
  /// **'Tea'**
  String get sampleItemTea;

  /// No description provided for @sampleItemPackage.
  ///
  /// In en, this message translates to:
  /// **'Internet package 100 GB'**
  String get sampleItemPackage;

  /// No description provided for @sampleUnitKg.
  ///
  /// In en, this message translates to:
  /// **'kg'**
  String get sampleUnitKg;

  /// No description provided for @sampleUnitBox.
  ///
  /// In en, this message translates to:
  /// **'box'**
  String get sampleUnitBox;

  /// No description provided for @sampleCustomerName.
  ///
  /// In en, this message translates to:
  /// **'Ahmad'**
  String get sampleCustomerName;

  /// No description provided for @shareInvoice.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareInvoice;

  /// No description provided for @shareAsImage.
  ///
  /// In en, this message translates to:
  /// **'Share as image'**
  String get shareAsImage;

  /// No description provided for @sendOnWhatsApp.
  ///
  /// In en, this message translates to:
  /// **'Send on WhatsApp'**
  String get sendOnWhatsApp;

  /// No description provided for @saveImageToPhone.
  ///
  /// In en, this message translates to:
  /// **'Save image to phone'**
  String get saveImageToPhone;

  /// No description provided for @savePdfToPhone.
  ///
  /// In en, this message translates to:
  /// **'Save PDF to phone'**
  String get savePdfToPhone;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreActions;

  /// No description provided for @printSent.
  ///
  /// In en, this message translates to:
  /// **'Sent to the printer'**
  String get printSent;

  /// No description provided for @savedToPhone.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String savedToPhone(String path);

  /// No description provided for @whatsAppNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp is not installed — opening the share menu instead'**
  String get whatsAppNotInstalled;

  /// No description provided for @whatsAppUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Could not open the chat directly — opening the share menu instead'**
  String get whatsAppUnsupported;

  /// No description provided for @whatsAppChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Send with'**
  String get whatsAppChooseTitle;

  /// No description provided for @whatsAppRegular.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp'**
  String get whatsAppRegular;

  /// No description provided for @whatsAppBusiness.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Business'**
  String get whatsAppBusiness;

  /// No description provided for @whatsAppPhoneTitle.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp number'**
  String get whatsAppPhoneTitle;

  /// No description provided for @whatsAppPhoneHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 0944 123 456'**
  String get whatsAppPhoneHint;

  /// No description provided for @invalidPhone.
  ///
  /// In en, this message translates to:
  /// **'Invalid phone number'**
  String get invalidPhone;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @errorNoPrinter.
  ///
  /// In en, this message translates to:
  /// **'No printer selected. Choose one in Settings → Invoice & printing.'**
  String get errorNoPrinter;

  /// No description provided for @errorBluetoothUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device has no Bluetooth.'**
  String get errorBluetoothUnsupported;

  /// No description provided for @errorBluetoothOff.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth is off. Turn it on and try again.'**
  String get errorBluetoothOff;

  /// No description provided for @errorBluetoothPermission.
  ///
  /// In en, this message translates to:
  /// **'Souqi is not allowed to use Bluetooth. Allow \"Nearby devices\" in the app settings.'**
  String get errorBluetoothPermission;

  /// No description provided for @errorPrinterUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach the printer {name}. Another phone may be printing on it — wait a moment and try again. Otherwise check that it is switched on, close by and paired.'**
  String errorPrinterUnreachable(String name);

  /// No description provided for @errorPrinterWrite.
  ///
  /// In en, this message translates to:
  /// **'The connection to the printer dropped while printing. Try again.'**
  String get errorPrinterWrite;

  /// No description provided for @errorStoragePermission.
  ///
  /// In en, this message translates to:
  /// **'Souqi is not allowed to save files. Allow storage access in the app settings.'**
  String get errorStoragePermission;

  /// No description provided for @errorOutputUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong: {detail}'**
  String errorOutputUnknown(String detail);

  /// No description provided for @storageTitle.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get storageTitle;

  /// No description provided for @storageInvoiceCount.
  ///
  /// In en, this message translates to:
  /// **'Invoices stored'**
  String get storageInvoiceCount;

  /// No description provided for @storageDatabaseSize.
  ///
  /// In en, this message translates to:
  /// **'Database size'**
  String get storageDatabaseSize;

  /// No description provided for @optimizingStorage.
  ///
  /// In en, this message translates to:
  /// **'Optimizing…'**
  String get optimizingStorage;

  /// No description provided for @sizeInBytes.
  ///
  /// In en, this message translates to:
  /// **'{size} B'**
  String sizeInBytes(String size);

  /// No description provided for @sizeInKilobytes.
  ///
  /// In en, this message translates to:
  /// **'{size} KB'**
  String sizeInKilobytes(String size);

  /// No description provided for @sizeInMegabytes.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String sizeInMegabytes(String size);

  /// No description provided for @archiveSearchProductHint.
  ///
  /// In en, this message translates to:
  /// **'Product sold'**
  String get archiveSearchProductHint;

  /// No description provided for @archiveSearchCustomerHint.
  ///
  /// In en, this message translates to:
  /// **'Customer, phone or card number'**
  String get archiveSearchCustomerHint;

  /// No description provided for @archiveInvoiceNoHint.
  ///
  /// In en, this message translates to:
  /// **'Invoice no.'**
  String get archiveInvoiceNoHint;

  /// No description provided for @archiveFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get archiveFilters;

  /// No description provided for @archiveClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get archiveClearFilters;

  /// No description provided for @periodAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get periodAll;

  /// No description provided for @periodToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get periodToday;

  /// No description provided for @periodYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get periodYesterday;

  /// No description provided for @periodThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get periodThisWeek;

  /// No description provided for @periodThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get periodThisMonth;

  /// No description provided for @periodCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get periodCustom;

  /// No description provided for @periodRangeLabel.
  ///
  /// In en, this message translates to:
  /// **'{from} — {to}'**
  String periodRangeLabel(String from, String to);

  /// No description provided for @archiveNoInvoices.
  ///
  /// In en, this message translates to:
  /// **'No invoices yet'**
  String get archiveNoInvoices;

  /// No description provided for @archiveNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No invoice matches these filters'**
  String get archiveNoMatches;

  /// No description provided for @archiveItemsLabel.
  ///
  /// In en, this message translates to:
  /// **'Items: {count}'**
  String archiveItemsLabel(String count);

  /// No description provided for @archiveMatchCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice} other{{count} invoices}} · {total}'**
  String archiveMatchCount(int n, String count, String total);

  /// No description provided for @archiveDeleteRange.
  ///
  /// In en, this message translates to:
  /// **'Delete these invoices'**
  String get archiveDeleteRange;

  /// No description provided for @archiveDeleteRangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete invoices?'**
  String get archiveDeleteRangeTitle;

  /// No description provided for @archiveDeleteRangeMessage.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice} other{{count} invoices}} totalling {total} will be deleted. Products, invoice numbering and sold card codes are kept.'**
  String archiveDeleteRangeMessage(int n, String count, String total);

  /// No description provided for @archiveDeleteWholeArchive.
  ///
  /// In en, this message translates to:
  /// **'No date range is set, so this deletes EVERY invoice in the archive.'**
  String get archiveDeleteWholeArchive;

  /// No description provided for @archiveDeleteRangeEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no invoices in this range.'**
  String get archiveDeleteRangeEmpty;

  /// No description provided for @archiveDeletedMessage.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice deleted} other{{count} invoices deleted}}'**
  String archiveDeletedMessage(int n, String count);

  /// No description provided for @deleteInvoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete invoice?'**
  String get deleteInvoiceTitle;

  /// No description provided for @deleteInvoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Invoice {number} will be deleted. Products and sold card codes are kept, and the number is never reused.'**
  String deleteInvoiceMessage(String number);

  /// No description provided for @invoiceDeletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Invoice {number} deleted'**
  String invoiceDeletedMessage(String number);

  /// No description provided for @invoiceNotFound.
  ///
  /// In en, this message translates to:
  /// **'This invoice is no longer in the archive.'**
  String get invoiceNotFound;

  /// No description provided for @invoiceCopyMark.
  ///
  /// In en, this message translates to:
  /// **'COPY'**
  String get invoiceCopyMark;

  /// No description provided for @invoiceCopyNotice.
  ///
  /// In en, this message translates to:
  /// **'Anything printed or shared from here is marked as a copy.'**
  String get invoiceCopyNotice;

  /// No description provided for @sectionArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get sectionArchive;

  /// No description provided for @settingAutoDelete.
  ///
  /// In en, this message translates to:
  /// **'Auto-delete old invoices'**
  String get settingAutoDelete;

  /// No description provided for @settingAutoDeleteHint.
  ///
  /// In en, this message translates to:
  /// **'Invoices older than this are deleted on the first launch of each day. Products, invoice numbering and sold card codes are kept.'**
  String get settingAutoDeleteHint;

  /// No description provided for @retentionOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get retentionOff;

  /// No description provided for @retentionDays.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{After 1 day} other{After {days} days}}'**
  String retentionDays(int n, String days);

  /// No description provided for @retentionCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get retentionCustom;

  /// No description provided for @retentionCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete invoices older than'**
  String get retentionCustomTitle;

  /// No description provided for @retentionCustomHint.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get retentionCustomHint;

  /// No description provided for @retentionNotice.
  ///
  /// In en, this message translates to:
  /// **'Deleted {nCount, plural, =1{1 invoice} other{{count} invoices}} older than {nDays, plural, =1{1 day} other{{days} days}}'**
  String retentionNotice(int nCount, int nDays, String count, String days);

  /// No description provided for @statsBaseCurrencyNote.
  ///
  /// In en, this message translates to:
  /// **'All amounts in {code}, at the exchange rate stored with each invoice.'**
  String statsBaseCurrencyNote(String code);

  /// No description provided for @statsTotalSales.
  ///
  /// In en, this message translates to:
  /// **'Total sales'**
  String get statsTotalSales;

  /// No description provided for @statsInvoiceCount.
  ///
  /// In en, this message translates to:
  /// **'Invoices'**
  String get statsInvoiceCount;

  /// No description provided for @statsAverageInvoice.
  ///
  /// In en, this message translates to:
  /// **'Average invoice'**
  String get statsAverageInvoice;

  /// No description provided for @statsTotalDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get statsTotalDiscounts;

  /// No description provided for @statsPreviousValue.
  ///
  /// In en, this message translates to:
  /// **'Previous period: {value}'**
  String statsPreviousValue(String value);

  /// No description provided for @statsTrendUp.
  ///
  /// In en, this message translates to:
  /// **'Up {percent}%'**
  String statsTrendUp(String percent);

  /// No description provided for @statsTrendDown.
  ///
  /// In en, this message translates to:
  /// **'Down {percent}%'**
  String statsTrendDown(String percent);

  /// No description provided for @statsTrendFlat.
  ///
  /// In en, this message translates to:
  /// **'Unchanged'**
  String get statsTrendFlat;

  /// No description provided for @statsTrendNew.
  ///
  /// In en, this message translates to:
  /// **'New — there was none in the previous period'**
  String get statsTrendNew;

  /// No description provided for @statsTrendGone.
  ///
  /// In en, this message translates to:
  /// **'None in this period'**
  String get statsTrendGone;

  /// No description provided for @statsTopBySales.
  ///
  /// In en, this message translates to:
  /// **'Top 10 by number of sales'**
  String get statsTopBySales;

  /// No description provided for @statsTopByAmount.
  ///
  /// In en, this message translates to:
  /// **'Top 10 by amount'**
  String get statsTopByAmount;

  /// No description provided for @statsSalesCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 sale} other{{count} sales}}'**
  String statsSalesCount(int n, String count);

  /// No description provided for @statsUnsavedItemBadge.
  ///
  /// In en, this message translates to:
  /// **'not a product'**
  String get statsUnsavedItemBadge;

  /// No description provided for @statsNoData.
  ///
  /// In en, this message translates to:
  /// **'No sales in this period'**
  String get statsNoData;

  /// No description provided for @statsByCurrency.
  ///
  /// In en, this message translates to:
  /// **'Sales by invoice currency'**
  String get statsByCurrency;

  /// No description provided for @statsShowByCurrency.
  ///
  /// In en, this message translates to:
  /// **'Break down by invoice currency'**
  String get statsShowByCurrency;

  /// No description provided for @debugTools.
  ///
  /// In en, this message translates to:
  /// **'Developer tools (debug build)'**
  String get debugTools;

  /// No description provided for @debugSeedInvoices.
  ///
  /// In en, this message translates to:
  /// **'Create test invoices'**
  String get debugSeedInvoices;

  /// No description provided for @debugSeedTitle.
  ///
  /// In en, this message translates to:
  /// **'How many invoices?'**
  String get debugSeedTitle;

  /// No description provided for @debugSeedHint.
  ///
  /// In en, this message translates to:
  /// **'Spread over the last 365 days, for performance testing'**
  String get debugSeedHint;

  /// No description provided for @debugSeedDone.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 test invoice created} other{{count} test invoices created}}'**
  String debugSeedDone(int n, String count);

  /// No description provided for @archiveCounting.
  ///
  /// In en, this message translates to:
  /// **'Counting…'**
  String get archiveCounting;

  /// No description provided for @archiveDeletingTitle.
  ///
  /// In en, this message translates to:
  /// **'Deleting invoices'**
  String get archiveDeletingTitle;

  /// No description provided for @archiveDeletingHint.
  ///
  /// In en, this message translates to:
  /// **'Keep the app open until this finishes.'**
  String get archiveDeletingHint;

  /// No description provided for @progressCount.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String progressCount(String done, String total);

  /// No description provided for @archiveDeletePartial.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice} other{{deleted} invoices}} deleted, {remaining} still there. Try again.'**
  String archiveDeletePartial(int n, String deleted, String remaining);

  /// No description provided for @archiveDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'The cleanup stopped: {detail}'**
  String archiveDeleteFailed(String detail);

  /// No description provided for @housekeepingBusy.
  ///
  /// In en, this message translates to:
  /// **'Another cleanup is still running.'**
  String get housekeepingBusy;

  /// No description provided for @debugSeedingTitle.
  ///
  /// In en, this message translates to:
  /// **'Creating test invoices'**
  String get debugSeedingTitle;

  /// No description provided for @archiveDeleteNeedsNoSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear the search to delete a period'**
  String get archiveDeleteNeedsNoSearch;

  /// No description provided for @navCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get navCustomers;

  /// No description provided for @navDue.
  ///
  /// In en, this message translates to:
  /// **'Due for renewal'**
  String get navDue;

  /// No description provided for @customerName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get customerName;

  /// No description provided for @customerPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone (optional)'**
  String get customerPhone;

  /// No description provided for @notesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notesLabel;

  /// No description provided for @addCustomer.
  ///
  /// In en, this message translates to:
  /// **'Add customer'**
  String get addCustomer;

  /// No description provided for @editCustomer.
  ///
  /// In en, this message translates to:
  /// **'Edit customer'**
  String get editCustomer;

  /// No description provided for @newCustomer.
  ///
  /// In en, this message translates to:
  /// **'New customer'**
  String get newCustomer;

  /// No description provided for @searchCustomersHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or phone'**
  String get searchCustomersHint;

  /// No description provided for @noCustomers.
  ///
  /// In en, this message translates to:
  /// **'No customers yet'**
  String get noCustomers;

  /// No description provided for @deactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get deactivate;

  /// No description provided for @reactivate.
  ///
  /// In en, this message translates to:
  /// **'Reactivate'**
  String get reactivate;

  /// No description provided for @deactivateCustomerTitle.
  ///
  /// In en, this message translates to:
  /// **'Deactivate customer?'**
  String get deactivateCustomerTitle;

  /// No description provided for @deactivateCustomerMessage.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" will no longer appear in the search or in the due list. Their invoices and accounts are kept, and you can reactivate them at any time.'**
  String deactivateCustomerMessage(String name);

  /// No description provided for @customerNotFound.
  ///
  /// In en, this message translates to:
  /// **'This customer is no longer there'**
  String get customerNotFound;

  /// No description provided for @callCustomer.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get callCustomer;

  /// No description provided for @whatsAppCustomer.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp'**
  String get whatsAppCustomer;

  /// No description provided for @cannotDial.
  ///
  /// In en, this message translates to:
  /// **'Could not open the phone dialer'**
  String get cannotDial;

  /// No description provided for @whatsAppChatNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp is not installed on this phone'**
  String get whatsAppChatNotInstalled;

  /// No description provided for @whatsAppChatFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the WhatsApp chat'**
  String get whatsAppChatFailed;

  /// No description provided for @accountsTitle.
  ///
  /// In en, this message translates to:
  /// **'Cards & accounts'**
  String get accountsTitle;

  /// No description provided for @addAccount.
  ///
  /// In en, this message translates to:
  /// **'Add card / account'**
  String get addAccount;

  /// No description provided for @editAccount.
  ///
  /// In en, this message translates to:
  /// **'Edit card / account'**
  String get editAccount;

  /// No description provided for @noAccounts.
  ///
  /// In en, this message translates to:
  /// **'No cards or accounts yet'**
  String get noAccounts;

  /// No description provided for @accountsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No cards} =1{1 card / account} other{{count} cards / accounts}}'**
  String accountsCount(int count);

  /// No description provided for @accountNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Card / account number'**
  String get accountNumberLabel;

  /// No description provided for @accountLabelLabel.
  ///
  /// In en, this message translates to:
  /// **'Type (e.g. internet card, ADSL line)'**
  String get accountLabelLabel;

  /// No description provided for @accountProviderLabel.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get accountProviderLabel;

  /// No description provided for @accountPackageLabel.
  ///
  /// In en, this message translates to:
  /// **'Default package'**
  String get accountPackageLabel;

  /// No description provided for @accountNoPackage.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get accountNoPackage;

  /// No description provided for @accountRenewalDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Renewal period (days)'**
  String get accountRenewalDaysLabel;

  /// No description provided for @accountRenewalDaysHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 30. Leave empty for no schedule.'**
  String get accountRenewalDaysHint;

  /// No description provided for @accountLastRenewalLabel.
  ///
  /// In en, this message translates to:
  /// **'Last renewal'**
  String get accountLastRenewalLabel;

  /// No description provided for @accountNextDueLabel.
  ///
  /// In en, this message translates to:
  /// **'Next due date'**
  String get accountNextDueLabel;

  /// No description provided for @accountNextDueHint.
  ///
  /// In en, this message translates to:
  /// **'Last renewal + period. You can also set it by hand.'**
  String get accountNextDueHint;

  /// No description provided for @accountNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get accountNotSet;

  /// No description provided for @clearDate.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearDate;

  /// No description provided for @accountDuplicateTitle.
  ///
  /// In en, this message translates to:
  /// **'Number already registered'**
  String get accountDuplicateTitle;

  /// No description provided for @accountDuplicateMessage.
  ///
  /// In en, this message translates to:
  /// **'{number} is already registered with the same provider for: {customer}. Save it anyway?'**
  String accountDuplicateMessage(String number, String customer);

  /// No description provided for @saveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Save anyway'**
  String get saveAnyway;

  /// No description provided for @firstAccountSection.
  ///
  /// In en, this message translates to:
  /// **'First card / account (optional)'**
  String get firstAccountSection;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchases & renewals'**
  String get historyTitle;

  /// No description provided for @noHistory.
  ///
  /// In en, this message translates to:
  /// **'No invoices yet'**
  String get noHistory;

  /// No description provided for @showMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get showMore;

  /// No description provided for @customerInvoiceCount.
  ///
  /// In en, this message translates to:
  /// **'Invoices'**
  String get customerInvoiceCount;

  /// No description provided for @customerTotalSpent.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get customerTotalSpent;

  /// No description provided for @customerLastPurchase.
  ///
  /// In en, this message translates to:
  /// **'Last purchase'**
  String get customerLastPurchase;

  /// No description provided for @historyMoreItems.
  ///
  /// In en, this message translates to:
  /// **'+{count} more'**
  String historyMoreItems(String count);

  /// No description provided for @quickSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Customer, phone or card number'**
  String get quickSearchHint;

  /// No description provided for @quickSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No customer or card matches \"{query}\"'**
  String quickSearchEmpty(String query);

  /// No description provided for @quickSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Type a name, a phone number or a card / account number'**
  String get quickSearchPrompt;

  /// No description provided for @renew.
  ///
  /// In en, this message translates to:
  /// **'Renew'**
  String get renew;

  /// No description provided for @packageLabel.
  ///
  /// In en, this message translates to:
  /// **'Package: {name}'**
  String packageLabel(String name);

  /// No description provided for @lastRenewalLabel.
  ///
  /// In en, this message translates to:
  /// **'Last renewal: {date}'**
  String lastRenewalLabel(String date);

  /// No description provided for @dueOverdueBy.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{Overdue by 1 day} other{Overdue by {days} days}}'**
  String dueOverdueBy(int days);

  /// No description provided for @dueToday.
  ///
  /// In en, this message translates to:
  /// **'Due today'**
  String get dueToday;

  /// No description provided for @dueInDays.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{Due tomorrow} other{Due in {days} days}}'**
  String dueInDays(int days);

  /// No description provided for @dueOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get dueOk;

  /// No description provided for @dueNoDate.
  ///
  /// In en, this message translates to:
  /// **'No due date'**
  String get dueNoDate;

  /// No description provided for @dueSectionOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue ({count})'**
  String dueSectionOverdue(String count);

  /// No description provided for @dueSectionToday.
  ///
  /// In en, this message translates to:
  /// **'Due today ({count})'**
  String dueSectionToday(String count);

  /// No description provided for @dueSectionSoon.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{Due tomorrow ({count})} other{Due in the next {days} days ({count})}}'**
  String dueSectionSoon(int days, String count);

  /// No description provided for @dueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing is due for renewal'**
  String get dueEmpty;

  /// No description provided for @dueSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all ({count})'**
  String dueSeeAll(String count);

  /// No description provided for @sendReminder.
  ///
  /// In en, this message translates to:
  /// **'Remind on WhatsApp'**
  String get sendReminder;

  /// No description provided for @sectionCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers & renewals'**
  String get sectionCustomers;

  /// No description provided for @settingDueSoonDays.
  ///
  /// In en, this message translates to:
  /// **'Due-soon window'**
  String get settingDueSoonDays;

  /// No description provided for @settingDueSoonDaysHint.
  ///
  /// In en, this message translates to:
  /// **'Accounts due within this many days are listed under \"Due for renewal\"'**
  String get settingDueSoonDaysHint;

  /// No description provided for @daysCount.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}'**
  String daysCount(int days);

  /// No description provided for @settingReminderText.
  ///
  /// In en, this message translates to:
  /// **'Renewal reminder message'**
  String get settingReminderText;

  /// No description provided for @settingReminderTextHint.
  ///
  /// In en, this message translates to:
  /// **'Opened in the customer\'s WhatsApp chat from the due list. You can still edit it there before sending.'**
  String get settingReminderTextHint;

  /// No description provided for @reminderDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Reminder message'**
  String get reminderDialogTitle;

  /// No description provided for @reminderPlaceholdersHint.
  ///
  /// In en, this message translates to:
  /// **'These are replaced for each customer: {placeholders}'**
  String reminderPlaceholdersHint(String placeholders);

  /// No description provided for @reminderResetDefault.
  ///
  /// In en, this message translates to:
  /// **'Use default'**
  String get reminderResetDefault;

  /// No description provided for @reminderDefaultText.
  ///
  /// In en, this message translates to:
  /// **'Hello {name}, this is a reminder that your subscription ({account}) is due for renewal on {date}.'**
  String reminderDefaultText(String name, String account, String date);

  /// No description provided for @saleCustomerChip.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get saleCustomerChip;

  /// No description provided for @saleCustomerRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove customer'**
  String get saleCustomerRemove;

  /// No description provided for @accountRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" must be linked to a customer\'s card or account'**
  String accountRequiredMessage(String name);

  /// No description provided for @chooseAccount.
  ///
  /// In en, this message translates to:
  /// **'Choose account'**
  String get chooseAccount;

  /// No description provided for @customerPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose customer'**
  String get customerPickerTitle;

  /// No description provided for @newCustomerNamed.
  ///
  /// In en, this message translates to:
  /// **'New customer \"{text}\"'**
  String newCustomerNamed(String text);

  /// No description provided for @newCustomerWithPhone.
  ///
  /// In en, this message translates to:
  /// **'New customer with phone {text}'**
  String newCustomerWithPhone(String text);

  /// No description provided for @newCustomerWithAccount.
  ///
  /// In en, this message translates to:
  /// **'New customer with card no. {text}'**
  String newCustomerWithAccount(String text);

  /// No description provided for @packageChangedNotice.
  ///
  /// In en, this message translates to:
  /// **'This renewal sold \"{name}\", which is not the account\'s default package.'**
  String packageChangedNotice(String name);

  /// No description provided for @makeDefaultPackage.
  ///
  /// In en, this message translates to:
  /// **'Make this the default package for this account'**
  String get makeDefaultPackage;

  /// No description provided for @defaultPackageUpdated.
  ///
  /// In en, this message translates to:
  /// **'Default package updated'**
  String get defaultPackageUpdated;

  /// No description provided for @renewNewSaleTitle.
  ///
  /// In en, this message translates to:
  /// **'Start a new sale?'**
  String get renewNewSaleTitle;

  /// No description provided for @renewNewSaleMessage.
  ///
  /// In en, this message translates to:
  /// **'There are items in the current sale. Starting the renewal will remove them.'**
  String get renewNewSaleMessage;

  /// No description provided for @renewNoPackage.
  ///
  /// In en, this message translates to:
  /// **'This account has no default package. Add the item to sell.'**
  String get renewNoPackage;

  /// No description provided for @statsRenewals.
  ///
  /// In en, this message translates to:
  /// **'Renewals'**
  String get statsRenewals;

  /// No description provided for @statsTopPackages.
  ///
  /// In en, this message translates to:
  /// **'Top packages'**
  String get statsTopPackages;

  /// No description provided for @statsTopCustomers.
  ///
  /// In en, this message translates to:
  /// **'Sales per customer'**
  String get statsTopCustomers;

  /// No description provided for @statsInvoicesCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice} other{{count} invoices}}'**
  String statsInvoicesCount(int n, String count);

  /// No description provided for @debugSeedCustomers.
  ///
  /// In en, this message translates to:
  /// **'Create test customers'**
  String get debugSeedCustomers;

  /// No description provided for @debugSeedCustomersHint.
  ///
  /// In en, this message translates to:
  /// **'Each with 2 cards / accounts, for testing the quick search and the due list'**
  String get debugSeedCustomersHint;

  /// No description provided for @debugSeedCustomersDone.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 test customer created} other{{count} test customers created}}'**
  String debugSeedCustomersDone(int n, String count);

  /// No description provided for @debugSeedingCustomersTitle.
  ///
  /// In en, this message translates to:
  /// **'Creating test customers'**
  String get debugSeedingCustomersTitle;

  /// No description provided for @sectionSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get sectionSecurity;

  /// No description provided for @pinLockTitle.
  ///
  /// In en, this message translates to:
  /// **'PIN lock'**
  String get pinLockTitle;

  /// No description provided for @pinNotSet.
  ///
  /// In en, this message translates to:
  /// **'No PIN set'**
  String get pinNotSet;

  /// No description provided for @pinIsSet.
  ///
  /// In en, this message translates to:
  /// **'A PIN is set'**
  String get pinIsSet;

  /// No description provided for @pinSetTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a PIN'**
  String get pinSetTitle;

  /// No description provided for @pinChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'New PIN'**
  String get pinChangeTitle;

  /// No description provided for @pinSetIntro.
  ///
  /// In en, this message translates to:
  /// **'The PIN protects card codes and other sensitive actions. Use 4 to 6 digits.'**
  String get pinSetIntro;

  /// No description provided for @pinNeededIntro.
  ///
  /// In en, this message translates to:
  /// **'A PIN is needed here and none is set yet. Choose one now: 4 to 6 digits.'**
  String get pinNeededIntro;

  /// No description provided for @pinNewLabel.
  ///
  /// In en, this message translates to:
  /// **'PIN'**
  String get pinNewLabel;

  /// No description provided for @pinConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Repeat the PIN'**
  String get pinConfirmLabel;

  /// No description provided for @pinInvalid.
  ///
  /// In en, this message translates to:
  /// **'The PIN must be 4 to 6 digits'**
  String get pinInvalid;

  /// No description provided for @pinMismatch.
  ///
  /// In en, this message translates to:
  /// **'The two PINs are not the same'**
  String get pinMismatch;

  /// No description provided for @pinEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN'**
  String get pinEnterTitle;

  /// No description provided for @pinLabel.
  ///
  /// In en, this message translates to:
  /// **'PIN'**
  String get pinLabel;

  /// No description provided for @pinWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong PIN. {count, plural, =0{No attempts left} =1{1 attempt left} other{{count} attempts left}}'**
  String pinWrong(int count);

  /// No description provided for @pinLocked.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong attempts. Try again in {time}.'**
  String pinLocked(String time);

  /// No description provided for @pinConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get pinConfirmAction;

  /// No description provided for @pinForgetWarning.
  ///
  /// In en, this message translates to:
  /// **'Next you will get a recovery code: the only way back in if the PIN is forgotten.'**
  String get pinForgetWarning;

  /// No description provided for @pinChangeAction.
  ///
  /// In en, this message translates to:
  /// **'Change PIN'**
  String get pinChangeAction;

  /// No description provided for @pinRemoveAction.
  ///
  /// In en, this message translates to:
  /// **'Remove PIN'**
  String get pinRemoveAction;

  /// No description provided for @pinRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove the PIN?'**
  String get pinRemoveTitle;

  /// No description provided for @pinRemoveMessage.
  ///
  /// In en, this message translates to:
  /// **'Without a PIN, whoever holds this phone can choose a new one and then reveal or reprint card codes.'**
  String get pinRemoveMessage;

  /// No description provided for @pinSaved.
  ///
  /// In en, this message translates to:
  /// **'PIN saved'**
  String get pinSaved;

  /// No description provided for @pinRemoved.
  ///
  /// In en, this message translates to:
  /// **'PIN removed'**
  String get pinRemoved;

  /// No description provided for @pinReasonReprint.
  ///
  /// In en, this message translates to:
  /// **'This invoice carries card codes. Printing or sharing it again needs the PIN and is marked as a copy.'**
  String get pinReasonReprint;

  /// No description provided for @pinReasonCodes.
  ///
  /// In en, this message translates to:
  /// **'Card codes are protected by the PIN.'**
  String get pinReasonCodes;

  /// No description provided for @auditLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Activity log'**
  String get auditLogTitle;

  /// No description provided for @auditLogHint.
  ///
  /// In en, this message translates to:
  /// **'Who did what, when and on which device'**
  String get auditLogHint;

  /// No description provided for @auditEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded in this period'**
  String get auditEmpty;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get loadMore;

  /// No description provided for @auditCodeImport.
  ///
  /// In en, this message translates to:
  /// **'Codes loaded'**
  String get auditCodeImport;

  /// No description provided for @auditCodeReveal.
  ///
  /// In en, this message translates to:
  /// **'Code shown on screen'**
  String get auditCodeReveal;

  /// No description provided for @auditCodeLookup.
  ///
  /// In en, this message translates to:
  /// **'Search by code'**
  String get auditCodeLookup;

  /// No description provided for @auditCodeVoid.
  ///
  /// In en, this message translates to:
  /// **'Code voided'**
  String get auditCodeVoid;

  /// No description provided for @auditCodeRestore.
  ///
  /// In en, this message translates to:
  /// **'Code returned to stock'**
  String get auditCodeRestore;

  /// No description provided for @auditCodeExport.
  ///
  /// In en, this message translates to:
  /// **'Codes exported'**
  String get auditCodeExport;

  /// No description provided for @auditCodeExpiryChange.
  ///
  /// In en, this message translates to:
  /// **'Expiry date changed'**
  String get auditCodeExpiryChange;

  /// No description provided for @auditBatchDelete.
  ///
  /// In en, this message translates to:
  /// **'Batch deleted'**
  String get auditBatchDelete;

  /// No description provided for @auditInvoiceReprint.
  ///
  /// In en, this message translates to:
  /// **'Invoice with codes printed again'**
  String get auditInvoiceReprint;

  /// No description provided for @auditPinSet.
  ///
  /// In en, this message translates to:
  /// **'PIN set'**
  String get auditPinSet;

  /// No description provided for @auditPinChange.
  ///
  /// In en, this message translates to:
  /// **'PIN changed'**
  String get auditPinChange;

  /// No description provided for @auditPinRemove.
  ///
  /// In en, this message translates to:
  /// **'PIN removed'**
  String get auditPinRemove;

  /// No description provided for @auditDetailFound.
  ///
  /// In en, this message translates to:
  /// **'{count} found'**
  String auditDetailFound(String count);

  /// No description provided for @auditDetailReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String auditDetailReason(String reason);

  /// No description provided for @cardsCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 card} other{{count} cards}}'**
  String cardsCount(int n, String count);

  /// No description provided for @serialLabel.
  ///
  /// In en, this message translates to:
  /// **'S/N {serial}'**
  String serialLabel(String serial);

  /// No description provided for @navCardStock.
  ///
  /// In en, this message translates to:
  /// **'Card stock'**
  String get navCardStock;

  /// No description provided for @stockAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get stockAvailable;

  /// No description provided for @stockSold.
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get stockSold;

  /// No description provided for @stockVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get stockVoid;

  /// No description provided for @stockExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get stockExpired;

  /// No description provided for @stockCount.
  ///
  /// In en, this message translates to:
  /// **'In stock: {count}'**
  String stockCount(String count);

  /// No description provided for @stockOut.
  ///
  /// In en, this message translates to:
  /// **'Out of stock'**
  String get stockOut;

  /// No description provided for @stockLowWarning.
  ///
  /// In en, this message translates to:
  /// **'{name}: only {count} left'**
  String stockLowWarning(String name, String count);

  /// No description provided for @stockOutWarning.
  ///
  /// In en, this message translates to:
  /// **'{name}: out of stock'**
  String stockOutWarning(String name);

  /// No description provided for @cardStockEmpty.
  ///
  /// In en, this message translates to:
  /// **'No product is sold from code stock yet. Open a card / service product and turn on \"Sold from code stock\".'**
  String get cardStockEmpty;

  /// No description provided for @cardStockLookup.
  ///
  /// In en, this message translates to:
  /// **'Find a card by its code'**
  String get cardStockLookup;

  /// No description provided for @expiredCodesTitle.
  ///
  /// In en, this message translates to:
  /// **'Expired codes'**
  String get expiredCodesTitle;

  /// No description provided for @expiredCodesNotice.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 expired code is not being sold. Decide what to do with it.} other{{count} expired codes are not being sold. Decide what to do with them.}}'**
  String expiredCodesNotice(int n, String count);

  /// No description provided for @expiredEmpty.
  ///
  /// In en, this message translates to:
  /// **'No expired codes'**
  String get expiredEmpty;

  /// No description provided for @batchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Batches'**
  String get batchesTitle;

  /// No description provided for @batchAdd.
  ///
  /// In en, this message translates to:
  /// **'Load codes'**
  String get batchAdd;

  /// No description provided for @batchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No codes loaded yet'**
  String get batchEmpty;

  /// No description provided for @batchCostEach.
  ///
  /// In en, this message translates to:
  /// **'Cost {amount} each'**
  String batchCostEach(String amount);

  /// No description provided for @batchExpires.
  ///
  /// In en, this message translates to:
  /// **'Valid until {date}'**
  String batchExpires(String date);

  /// No description provided for @batchDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete batch'**
  String get batchDelete;

  /// No description provided for @batchDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this batch?'**
  String get batchDeleteTitle;

  /// No description provided for @batchDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Its 1 unsold code will be deleted for good.} other{Its {count} unsold codes will be deleted for good.}}'**
  String batchDeleteMessage(int n, String count);

  /// No description provided for @batchDeleteBlocked.
  ///
  /// In en, this message translates to:
  /// **'This batch has sold codes and cannot be deleted.'**
  String get batchDeleteBlocked;

  /// No description provided for @batchDeleted.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 code deleted} other{{count} codes deleted}}'**
  String batchDeleted(int n, String count);

  /// No description provided for @batchShowCodes.
  ///
  /// In en, this message translates to:
  /// **'Show the codes'**
  String get batchShowCodes;

  /// No description provided for @batchChangeExpiry.
  ///
  /// In en, this message translates to:
  /// **'Change expiry date'**
  String get batchChangeExpiry;

  /// No description provided for @expiryChanged.
  ///
  /// In en, this message translates to:
  /// **'Expiry date changed'**
  String get expiryChanged;

  /// No description provided for @exportCodes.
  ///
  /// In en, this message translates to:
  /// **'Export unsold codes'**
  String get exportCodes;

  /// No description provided for @exportWarning.
  ///
  /// In en, this message translates to:
  /// **'The file holds the codes in the clear. Anyone who gets it can use the cards.'**
  String get exportWarning;

  /// No description provided for @exportShare.
  ///
  /// In en, this message translates to:
  /// **'Share the file'**
  String get exportShare;

  /// No description provided for @exportSave.
  ///
  /// In en, this message translates to:
  /// **'Save to phone'**
  String get exportSave;

  /// No description provided for @exportDone.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 code exported} other{{count} codes exported}}'**
  String exportDone(int n, String count);

  /// No description provided for @exportNothing.
  ///
  /// In en, this message translates to:
  /// **'No unsold codes to export'**
  String get exportNothing;

  /// No description provided for @addBatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Load codes'**
  String get addBatchTitle;

  /// No description provided for @loadMethodPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get loadMethodPaste;

  /// No description provided for @loadMethodFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get loadMethodFile;

  /// No description provided for @loadMethodScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get loadMethodScan;

  /// No description provided for @pasteLabel.
  ///
  /// In en, this message translates to:
  /// **'Codes'**
  String get pasteLabel;

  /// No description provided for @pasteHint.
  ///
  /// In en, this message translates to:
  /// **'One card per line'**
  String get pasteHint;

  /// No description provided for @pickFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a .txt or .csv file'**
  String get pickFile;

  /// No description provided for @fileReadFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be read'**
  String get fileReadFailed;

  /// No description provided for @columnsLabel.
  ///
  /// In en, this message translates to:
  /// **'Each line holds'**
  String get columnsLabel;

  /// No description provided for @columnsCodeOnly.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get columnsCodeOnly;

  /// No description provided for @columnsSerialCode.
  ///
  /// In en, this message translates to:
  /// **'Serial, code'**
  String get columnsSerialCode;

  /// No description provided for @columnsCodeSerial.
  ///
  /// In en, this message translates to:
  /// **'Code, serial'**
  String get columnsCodeSerial;

  /// No description provided for @importToAdd.
  ///
  /// In en, this message translates to:
  /// **'{count} to add'**
  String importToAdd(String count);

  /// No description provided for @importAdded.
  ///
  /// In en, this message translates to:
  /// **'{count} added'**
  String importAdded(String count);

  /// No description provided for @importDuplicates.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 duplicate skipped} other{{count} duplicates skipped}}'**
  String importDuplicates(int count);

  /// No description provided for @importEmpty.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 empty line} other{{count} empty lines}}'**
  String importEmpty(int count);

  /// No description provided for @importInvalid.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line without a code} other{{count} lines without a code}}'**
  String importInvalid(int count);

  /// No description provided for @importHeaderSkipped.
  ///
  /// In en, this message translates to:
  /// **'heading line left out'**
  String get importHeaderSkipped;

  /// No description provided for @batchExpiryLabel.
  ///
  /// In en, this message translates to:
  /// **'Expiry date (optional)'**
  String get batchExpiryLabel;

  /// No description provided for @noExpiry.
  ///
  /// In en, this message translates to:
  /// **'No expiry'**
  String get noExpiry;

  /// No description provided for @batchCostLabel.
  ///
  /// In en, this message translates to:
  /// **'Cost per card, {currency} (optional)'**
  String batchCostLabel(String currency);

  /// No description provided for @saveBatch.
  ///
  /// In en, this message translates to:
  /// **'Save the batch'**
  String get saveBatch;

  /// No description provided for @nothingToAdd.
  ///
  /// In en, this message translates to:
  /// **'Nothing new to add'**
  String get nothingToAdd;

  /// No description provided for @scanStart.
  ///
  /// In en, this message translates to:
  /// **'Scan cards with the camera'**
  String get scanStart;

  /// No description provided for @scanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan cards'**
  String get scanTitle;

  /// No description provided for @scanCount.
  ///
  /// In en, this message translates to:
  /// **'{count} scanned'**
  String scanCount(String count);

  /// No description provided for @scanDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Already scanned'**
  String get scanDuplicate;

  /// No description provided for @scanHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR code or barcode on the card'**
  String get scanHint;

  /// No description provided for @scanCameraError.
  ///
  /// In en, this message translates to:
  /// **'The camera could not be opened. Allow camera access for Souqi in the phone settings.'**
  String get scanCameraError;

  /// No description provided for @scannedCards.
  ///
  /// In en, this message translates to:
  /// **'Scanned cards: {count}'**
  String scannedCards(String count);

  /// No description provided for @clearScanned.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearScanned;

  /// No description provided for @codesTitle.
  ///
  /// In en, this message translates to:
  /// **'Card codes'**
  String get codesTitle;

  /// No description provided for @codesMaskedNote.
  ///
  /// In en, this message translates to:
  /// **'Codes are hidden on screen. They are printed and shared in full.'**
  String get codesMaskedNote;

  /// No description provided for @codeStatusAvailable.
  ///
  /// In en, this message translates to:
  /// **'In stock'**
  String get codeStatusAvailable;

  /// No description provided for @codeStatusSold.
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get codeStatusSold;

  /// No description provided for @codeStatusVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get codeStatusVoid;

  /// No description provided for @codeStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get codeStatusExpired;

  /// No description provided for @codeReveal.
  ///
  /// In en, this message translates to:
  /// **'Show the code'**
  String get codeReveal;

  /// No description provided for @codeVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get codeVoid;

  /// No description provided for @codeReturn.
  ///
  /// In en, this message translates to:
  /// **'Return to stock'**
  String get codeReturn;

  /// No description provided for @codeRevealedTitle.
  ///
  /// In en, this message translates to:
  /// **'Card code'**
  String get codeRevealedTitle;

  /// No description provided for @codeUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This code cannot be read on this device.'**
  String get codeUnreadable;

  /// No description provided for @voidCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Void this code?'**
  String get voidCodeTitle;

  /// No description provided for @voidCodeMessage.
  ///
  /// In en, this message translates to:
  /// **'The card will count as neither sold nor in stock. This is written to the activity log.'**
  String get voidCodeMessage;

  /// No description provided for @returnCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Return this code to stock?'**
  String get returnCodeTitle;

  /// No description provided for @returnCodeMessage.
  ///
  /// In en, this message translates to:
  /// **'The card becomes available for sale again. This is written to the activity log.'**
  String get returnCodeMessage;

  /// No description provided for @reasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get reasonLabel;

  /// No description provided for @codeVoided.
  ///
  /// In en, this message translates to:
  /// **'Code voided'**
  String get codeVoided;

  /// No description provided for @codeReturned.
  ///
  /// In en, this message translates to:
  /// **'Code returned to stock'**
  String get codeReturned;

  /// No description provided for @voidExpiredAction.
  ///
  /// In en, this message translates to:
  /// **'Void them'**
  String get voidExpiredAction;

  /// No description provided for @voidExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Void the expired codes?'**
  String get voidExpiredTitle;

  /// No description provided for @voidExpiredMessage.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 expired code} other{{count} expired codes}} of \"{name}\" will be voided.'**
  String voidExpiredMessage(int n, String count, String name);

  /// No description provided for @expiredVoided.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 code voided} other{{count} codes voided}}'**
  String expiredVoided(int n, String count);

  /// No description provided for @batchCodesTitle.
  ///
  /// In en, this message translates to:
  /// **'Codes of the batch'**
  String get batchCodesTitle;

  /// No description provided for @lookupTitle.
  ///
  /// In en, this message translates to:
  /// **'Find a card'**
  String get lookupTitle;

  /// No description provided for @lookupHint.
  ///
  /// In en, this message translates to:
  /// **'Type or paste the full code'**
  String get lookupHint;

  /// No description provided for @lookupAction.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get lookupAction;

  /// No description provided for @lookupNotFound.
  ///
  /// In en, this message translates to:
  /// **'No card with this code'**
  String get lookupNotFound;

  /// No description provided for @lookupSoldOn.
  ///
  /// In en, this message translates to:
  /// **'Sold on {date}'**
  String lookupSoldOn(String date);

  /// No description provided for @lookupCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer: {name}'**
  String lookupCustomer(String name);

  /// No description provided for @lookupAccount.
  ///
  /// In en, this message translates to:
  /// **'Account: {number}'**
  String lookupAccount(String number);

  /// No description provided for @lookupOpenInvoice.
  ///
  /// In en, this message translates to:
  /// **'Open the invoice'**
  String get lookupOpenInvoice;

  /// No description provided for @lookupInvoiceDeleted.
  ///
  /// In en, this message translates to:
  /// **'The invoice itself was deleted from the archive'**
  String get lookupInvoiceDeleted;

  /// No description provided for @codeStockOnly.
  ///
  /// In en, this message translates to:
  /// **'Only {count} in stock'**
  String codeStockOnly(String count);

  /// No description provided for @codeStockShort.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\": {wanted} wanted, {available} in stock'**
  String codeStockShort(String name, String wanted, String available);

  /// No description provided for @codeStockUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The card codes cannot be read on this device, so nothing was sold.'**
  String get codeStockUnreadable;

  /// No description provided for @codeStockWholeCards.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" is sold in whole cards'**
  String codeStockWholeCards(String name);

  /// No description provided for @soldFromCodeStock.
  ///
  /// In en, this message translates to:
  /// **'Sold from code stock'**
  String get soldFromCodeStock;

  /// No description provided for @soldFromCodeStockHint.
  ///
  /// In en, this message translates to:
  /// **'Each sale takes a card code from the loaded stock and prints it on the invoice'**
  String get soldFromCodeStockHint;

  /// No description provided for @lowStockThresholdLabel.
  ///
  /// In en, this message translates to:
  /// **'Warn when stock falls to'**
  String get lowStockThresholdLabel;

  /// No description provided for @lowStockThresholdHint.
  ///
  /// In en, this message translates to:
  /// **'Empty = no warning'**
  String get lowStockThresholdHint;

  /// No description provided for @manageStock.
  ///
  /// In en, this message translates to:
  /// **'Card stock of this product'**
  String get manageStock;

  /// No description provided for @sectionCardCodes.
  ///
  /// In en, this message translates to:
  /// **'Card codes'**
  String get sectionCardCodes;

  /// No description provided for @printCodeQrLabel.
  ///
  /// In en, this message translates to:
  /// **'Print a QR code of each card code'**
  String get printCodeQrLabel;

  /// No description provided for @codesSeparateSlipsLabel.
  ///
  /// In en, this message translates to:
  /// **'Print each card on a separate slip'**
  String get codesSeparateSlipsLabel;

  /// No description provided for @codesSeparateSlipsHint.
  ///
  /// In en, this message translates to:
  /// **'The printer feeds (and cuts) between slips. A shared image or PDF always holds everything.'**
  String get codesSeparateSlipsHint;

  /// No description provided for @invoiceSerialLabel.
  ///
  /// In en, this message translates to:
  /// **'S/N'**
  String get invoiceSerialLabel;

  /// No description provided for @invoiceExpiryLabel.
  ///
  /// In en, this message translates to:
  /// **'Valid until {date}'**
  String invoiceExpiryLabel(String date);

  /// No description provided for @invoiceCodeUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Code unavailable on this device'**
  String get invoiceCodeUnreadable;

  /// No description provided for @statsCardsSold.
  ///
  /// In en, this message translates to:
  /// **'Cards sold'**
  String get statsCardsSold;

  /// No description provided for @statsCardsProfit.
  ///
  /// In en, this message translates to:
  /// **'Profit {amount}'**
  String statsCardsProfit(String amount);

  /// No description provided for @statsCardsProfitPartial.
  ///
  /// In en, this message translates to:
  /// **'Profit {amount} (on the {count} with a known cost)'**
  String statsCardsProfitPartial(String amount, String count);

  /// No description provided for @debugSeedCards.
  ///
  /// In en, this message translates to:
  /// **'Create test card codes'**
  String get debugSeedCards;

  /// No description provided for @debugSeedCardsHint.
  ///
  /// In en, this message translates to:
  /// **'Two card products with made-up codes, one batch near expiry, for testing card sales'**
  String get debugSeedCardsHint;

  /// No description provided for @debugSeedCardsDone.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 test code created} other{{count} test codes created}}'**
  String debugSeedCardsDone(int n, String count);

  /// No description provided for @batchSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The batch could not be saved. Nothing was added.'**
  String get batchSaveFailed;

  /// No description provided for @importPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview (first 5)'**
  String get importPreviewTitle;

  /// No description provided for @recoveryCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery code'**
  String get recoveryCodeTitle;

  /// No description provided for @recoveryCodeIntro.
  ///
  /// In en, this message translates to:
  /// **'If the PIN is ever forgotten, this code is the only way to choose a new one. It is shown once, now. Print it or save it, and keep it away from this phone.'**
  String get recoveryCodeIntro;

  /// No description provided for @recoveryCodeSaved.
  ///
  /// In en, this message translates to:
  /// **'I saved it'**
  String get recoveryCodeSaved;

  /// No description provided for @recoveryPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get recoveryPrint;

  /// No description provided for @recoveryShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get recoveryShare;

  /// No description provided for @recoverySlipTitle.
  ///
  /// In en, this message translates to:
  /// **'PIN recovery code'**
  String get recoverySlipTitle;

  /// No description provided for @recoverySlipHint.
  ///
  /// In en, this message translates to:
  /// **'Keep this safe. With this code the PIN can be reset.'**
  String get recoverySlipHint;

  /// No description provided for @pinForgot.
  ///
  /// In en, this message translates to:
  /// **'Forgot PIN?'**
  String get pinForgot;

  /// No description provided for @recoveryEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset the PIN'**
  String get recoveryEnterTitle;

  /// No description provided for @recoveryEnterIntro.
  ///
  /// In en, this message translates to:
  /// **'Enter the recovery code you were given when the PIN was chosen.'**
  String get recoveryEnterIntro;

  /// No description provided for @recoveryEnterIntroSigned.
  ///
  /// In en, this message translates to:
  /// **'Enter the recovery code you were given when the PIN was chosen, or a reset code from the developer.'**
  String get recoveryEnterIntroSigned;

  /// No description provided for @recoveryInvalid.
  ///
  /// In en, this message translates to:
  /// **'A recovery code has 12 letters and digits'**
  String get recoveryInvalid;

  /// No description provided for @recoveryWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong recovery code. {count, plural, =0{No attempts left} =1{1 attempt left} other{{count} attempts left}}'**
  String recoveryWrong(int count);

  /// No description provided for @recoveryRefused.
  ///
  /// In en, this message translates to:
  /// **'This code is not valid'**
  String get recoveryRefused;

  /// No description provided for @auditPinRecover.
  ///
  /// In en, this message translates to:
  /// **'PIN reset with the recovery code'**
  String get auditPinRecover;

  /// No description provided for @auditPinResetSigned.
  ///
  /// In en, this message translates to:
  /// **'PIN reset with a developer code'**
  String get auditPinResetSigned;

  /// No description provided for @recoveryMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'This PIN has no recovery code'**
  String get recoveryMissingTitle;

  /// No description provided for @recoveryMissingMessage.
  ///
  /// In en, this message translates to:
  /// **'If the PIN is forgotten there will be no way back in.'**
  String get recoveryMissingMessage;

  /// No description provided for @recoveryCreateNow.
  ///
  /// In en, this message translates to:
  /// **'Create a recovery code now'**
  String get recoveryCreateNow;

  /// No description provided for @recoveryCreateArmed.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN. The recovery code is shown next.'**
  String get recoveryCreateArmed;

  /// No description provided for @auditRecoveryCodeCreate.
  ///
  /// In en, this message translates to:
  /// **'Recovery code created'**
  String get auditRecoveryCodeCreate;

  /// No description provided for @debtsTitle.
  ///
  /// In en, this message translates to:
  /// **'Debts'**
  String get debtsTitle;

  /// No description provided for @debtorsTitle.
  ///
  /// In en, this message translates to:
  /// **'Debtors'**
  String get debtorsTitle;

  /// No description provided for @accountTab.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountTab;

  /// No description provided for @customerDetailsTab.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get customerDetailsTab;

  /// No description provided for @balanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get balanceLabel;

  /// No description provided for @balanceOwes.
  ///
  /// In en, this message translates to:
  /// **'Owes {amount}'**
  String balanceOwes(String amount);

  /// No description provided for @balanceCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit {amount}'**
  String balanceCredit(String amount);

  /// No description provided for @balanceSettled.
  ///
  /// In en, this message translates to:
  /// **'No balance'**
  String get balanceSettled;

  /// No description provided for @creditLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Credit limit'**
  String get creditLimitLabel;

  /// No description provided for @lastPaymentLabel.
  ///
  /// In en, this message translates to:
  /// **'Last payment'**
  String get lastPaymentLabel;

  /// No description provided for @neverPaid.
  ///
  /// In en, this message translates to:
  /// **'No payment yet'**
  String get neverPaid;

  /// No description provided for @overdueBadge.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get overdueBadge;

  /// No description provided for @overdueAmount.
  ///
  /// In en, this message translates to:
  /// **'Overdue: {amount}'**
  String overdueAmount(String amount);

  /// No description provided for @oldestDebtAge.
  ///
  /// In en, this message translates to:
  /// **'Oldest debt: {n, plural, =1{1 day} other{{days} days}}'**
  String oldestDebtAge(int n, String days);

  /// No description provided for @oldestDebtToday.
  ///
  /// In en, this message translates to:
  /// **'Oldest debt: today'**
  String get oldestDebtToday;

  /// No description provided for @overLimitBadge.
  ///
  /// In en, this message translates to:
  /// **'Over limit'**
  String get overLimitBadge;

  /// No description provided for @recordPayment.
  ///
  /// In en, this message translates to:
  /// **'Record payment'**
  String get recordPayment;

  /// No description provided for @addDebt.
  ///
  /// In en, this message translates to:
  /// **'Add debt'**
  String get addDebt;

  /// No description provided for @openingBalance.
  ///
  /// In en, this message translates to:
  /// **'Opening balance'**
  String get openingBalance;

  /// No description provided for @adjustment.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get adjustment;

  /// No description provided for @accountStatement.
  ///
  /// In en, this message translates to:
  /// **'Account statement'**
  String get accountStatement;

  /// No description provided for @sendDebtReminder.
  ///
  /// In en, this message translates to:
  /// **'Remind on WhatsApp'**
  String get sendDebtReminder;

  /// No description provided for @debtReminderNoPhone.
  ///
  /// In en, this message translates to:
  /// **'This customer has no phone number'**
  String get debtReminderNoPhone;

  /// No description provided for @entryInvoice.
  ///
  /// In en, this message translates to:
  /// **'Invoice {no}'**
  String entryInvoice(String no);

  /// No description provided for @entryReceipt.
  ///
  /// In en, this message translates to:
  /// **'Receipt {no}'**
  String entryReceipt(String no);

  /// No description provided for @entryPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get entryPayment;

  /// No description provided for @entryManualDebt.
  ///
  /// In en, this message translates to:
  /// **'Debt'**
  String get entryManualDebt;

  /// No description provided for @entryReversalOf.
  ///
  /// In en, this message translates to:
  /// **'Reversal: {what}'**
  String entryReversalOf(String what);

  /// No description provided for @entryReversed.
  ///
  /// In en, this message translates to:
  /// **'Reversed'**
  String get entryReversed;

  /// No description provided for @ledgerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No entries yet'**
  String get ledgerEmpty;

  /// No description provided for @ledgerNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No entries match the filter'**
  String get ledgerNoMatch;

  /// No description provided for @ledgerDebit.
  ///
  /// In en, this message translates to:
  /// **'Debit'**
  String get ledgerDebit;

  /// No description provided for @ledgerCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit'**
  String get ledgerCredit;

  /// No description provided for @dateLabel.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dateLabel;

  /// No description provided for @descriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get descriptionLabel;

  /// No description provided for @typeFilterDebts.
  ///
  /// In en, this message translates to:
  /// **'Debts'**
  String get typeFilterDebts;

  /// No description provided for @typeFilterPayments.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get typeFilterPayments;

  /// No description provided for @typeFilterOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get typeFilterOther;

  /// No description provided for @invoiceDeletedNote.
  ///
  /// In en, this message translates to:
  /// **'Invoice {no} was deleted from the archive. The debt stays in the account.'**
  String invoiceDeletedNote(String no);

  /// No description provided for @openInvoice.
  ///
  /// In en, this message translates to:
  /// **'Open invoice'**
  String get openInvoice;

  /// No description provided for @viewReceipt.
  ///
  /// In en, this message translates to:
  /// **'Receipt'**
  String get viewReceipt;

  /// No description provided for @reverseEntry.
  ///
  /// In en, this message translates to:
  /// **'Reverse entry'**
  String get reverseEntry;

  /// No description provided for @reverseTitle.
  ///
  /// In en, this message translates to:
  /// **'Reverse this entry?'**
  String get reverseTitle;

  /// No description provided for @reverseMessage.
  ///
  /// In en, this message translates to:
  /// **'The entry stays in the ledger, struck through, and a reversal entry cancels it. This cannot be undone.'**
  String get reverseMessage;

  /// No description provided for @reasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the reason'**
  String get reasonRequired;

  /// No description provided for @pinReasonReverse.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to reverse a ledger entry.'**
  String get pinReasonReverse;

  /// No description provided for @pinReasonAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to adjust a balance.'**
  String get pinReasonAdjustment;

  /// No description provided for @pinReasonCreditLimit.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to sell over the credit limit.'**
  String get pinReasonCreditLimit;

  /// No description provided for @pinReasonDebtAccess.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to open the debts.'**
  String get pinReasonDebtAccess;

  /// No description provided for @entryReversedSnack.
  ///
  /// In en, this message translates to:
  /// **'Entry reversed'**
  String get entryReversedSnack;

  /// No description provided for @dueOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String dueOnLabel(String date);

  /// No description provided for @paymentMethodLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment method'**
  String get paymentMethodLabel;

  /// No description provided for @methodCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get methodCash;

  /// No description provided for @methodTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get methodTransfer;

  /// No description provided for @methodOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get methodOther;

  /// No description provided for @amountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get amountLabel;

  /// No description provided for @amountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount greater than zero'**
  String get amountInvalid;

  /// No description provided for @payFullBalance.
  ///
  /// In en, this message translates to:
  /// **'Pay full balance'**
  String get payFullBalance;

  /// No description provided for @paymentCurrencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get paymentCurrencyLabel;

  /// No description provided for @paymentRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Rate: {base} per 1 {code}'**
  String paymentRateLabel(String base, String code);

  /// No description provided for @paymentCountsAs.
  ///
  /// In en, this message translates to:
  /// **'Counts as {amount}'**
  String paymentCountsAs(String amount);

  /// No description provided for @paymentOverBalance.
  ///
  /// In en, this message translates to:
  /// **'More than the balance: the customer will have a credit of {amount}.'**
  String paymentOverBalance(String amount);

  /// No description provided for @noteOptional.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get noteOptional;

  /// No description provided for @receiptTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment receipt'**
  String get receiptTitle;

  /// No description provided for @receiptNoLabel.
  ///
  /// In en, this message translates to:
  /// **'Receipt no. {no}'**
  String receiptNoLabel(String no);

  /// No description provided for @receiptReceivedFrom.
  ///
  /// In en, this message translates to:
  /// **'Received from'**
  String get receiptReceivedFrom;

  /// No description provided for @receiptAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount paid'**
  String get receiptAmountLabel;

  /// No description provided for @receiptPaidAs.
  ///
  /// In en, this message translates to:
  /// **'Received as'**
  String get receiptPaidAs;

  /// No description provided for @receiptMethodLabel.
  ///
  /// In en, this message translates to:
  /// **'Method'**
  String get receiptMethodLabel;

  /// No description provided for @receiptNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get receiptNoteLabel;

  /// No description provided for @receiptReversedMark.
  ///
  /// In en, this message translates to:
  /// **'CANCELLED'**
  String get receiptReversedMark;

  /// No description provided for @previousBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Previous balance'**
  String get previousBalanceLabel;

  /// No description provided for @newBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'New balance'**
  String get newBalanceLabel;

  /// No description provided for @paperOwes.
  ///
  /// In en, this message translates to:
  /// **'owes'**
  String get paperOwes;

  /// No description provided for @paperCredit.
  ///
  /// In en, this message translates to:
  /// **'credit'**
  String get paperCredit;

  /// No description provided for @statementOpening.
  ///
  /// In en, this message translates to:
  /// **'Balance brought forward'**
  String get statementOpening;

  /// No description provided for @statementClosing.
  ///
  /// In en, this message translates to:
  /// **'Closing balance'**
  String get statementClosing;

  /// No description provided for @statementTotalDebits.
  ///
  /// In en, this message translates to:
  /// **'Total debits'**
  String get statementTotalDebits;

  /// No description provided for @statementTotalCredits.
  ///
  /// In en, this message translates to:
  /// **'Total credits'**
  String get statementTotalCredits;

  /// No description provided for @statementNoEntries.
  ///
  /// In en, this message translates to:
  /// **'No entries in this period'**
  String get statementNoEntries;

  /// No description provided for @statementWholeAccount.
  ///
  /// In en, this message translates to:
  /// **'Whole account'**
  String get statementWholeAccount;

  /// No description provided for @statementLast30.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get statementLast30;

  /// No description provided for @statementUntil.
  ///
  /// In en, this message translates to:
  /// **'Until {date}'**
  String statementUntil(String date);

  /// No description provided for @debtorsTotalOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Total outstanding'**
  String get debtorsTotalOutstanding;

  /// No description provided for @debtorsOwingCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 customer owes} other{{count} customers owe}}'**
  String debtorsOwingCount(int n, String count);

  /// No description provided for @debtorsCreditTotal.
  ///
  /// In en, this message translates to:
  /// **'We owe customers: {amount}'**
  String debtorsCreditTotal(String amount);

  /// No description provided for @agingTitle.
  ///
  /// In en, this message translates to:
  /// **'Debts by age'**
  String get agingTitle;

  /// No description provided for @aging0to30.
  ///
  /// In en, this message translates to:
  /// **'0–30 days'**
  String get aging0to30;

  /// No description provided for @aging31to60.
  ///
  /// In en, this message translates to:
  /// **'31–60 days'**
  String get aging31to60;

  /// No description provided for @aging61to90.
  ///
  /// In en, this message translates to:
  /// **'61–90 days'**
  String get aging61to90;

  /// No description provided for @agingOver90.
  ///
  /// In en, this message translates to:
  /// **'Over 90 days'**
  String get agingOver90;

  /// No description provided for @sortLabel.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sortLabel;

  /// No description provided for @sortByAmount.
  ///
  /// In en, this message translates to:
  /// **'Largest amount'**
  String get sortByAmount;

  /// No description provided for @sortByOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest debt'**
  String get sortByOldest;

  /// No description provided for @sortByLastPayment.
  ///
  /// In en, this message translates to:
  /// **'Longest since a payment'**
  String get sortByLastPayment;

  /// No description provided for @filterOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get filterOverdue;

  /// No description provided for @filterOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Over limit'**
  String get filterOverLimit;

  /// No description provided for @filterCreditBalances.
  ///
  /// In en, this message translates to:
  /// **'Credit balances'**
  String get filterCreditBalances;

  /// No description provided for @debtorsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nobody owes anything'**
  String get debtorsEmpty;

  /// No description provided for @debtorsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching customers'**
  String get debtorsNoMatch;

  /// No description provided for @lastPaymentOn.
  ///
  /// In en, this message translates to:
  /// **'Last payment {date}'**
  String lastPaymentOn(String date);

  /// No description provided for @paymentSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get paymentSheetTitle;

  /// No description provided for @payFull.
  ///
  /// In en, this message translates to:
  /// **'Paid in full'**
  String get payFull;

  /// No description provided for @payPartial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get payPartial;

  /// No description provided for @payCredit.
  ///
  /// In en, this message translates to:
  /// **'On credit'**
  String get payCredit;

  /// No description provided for @amountPaidLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount paid'**
  String get amountPaidLabel;

  /// No description provided for @remainingAsDebt.
  ///
  /// In en, this message translates to:
  /// **'Goes on the account: {amount}'**
  String remainingAsDebt(String amount);

  /// No description provided for @cashReceivedLabel.
  ///
  /// In en, this message translates to:
  /// **'Cash received (optional)'**
  String get cashReceivedLabel;

  /// No description provided for @changeDue.
  ///
  /// In en, this message translates to:
  /// **'Change to give back: {amount}'**
  String changeDue(String amount);

  /// No description provided for @cashShort.
  ///
  /// In en, this message translates to:
  /// **'Less than the amount to pay'**
  String get cashShort;

  /// No description provided for @customerRequiredForDebt.
  ///
  /// In en, this message translates to:
  /// **'Choose a customer to sell on credit'**
  String get customerRequiredForDebt;

  /// No description provided for @chooseCustomer.
  ///
  /// In en, this message translates to:
  /// **'Choose customer'**
  String get chooseCustomer;

  /// No description provided for @changeCustomer.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get changeCustomer;

  /// No description provided for @useCreditBalance.
  ///
  /// In en, this message translates to:
  /// **'Use credit balance ({amount})'**
  String useCreditBalance(String amount);

  /// No description provided for @toPayNow.
  ///
  /// In en, this message translates to:
  /// **'To pay now: {amount}'**
  String toPayNow(String amount);

  /// No description provided for @dueDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Due date'**
  String get dueDateLabel;

  /// No description provided for @creditLimitWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Over the credit limit'**
  String get creditLimitWarningTitle;

  /// No description provided for @creditLimitWarning.
  ///
  /// In en, this message translates to:
  /// **'Balance {balance} + this sale {sale} = {newBalance}. The limit is {limit}.'**
  String creditLimitWarning(
    String balance,
    String sale,
    String newBalance,
    String limit,
  );

  /// No description provided for @overrideAndSave.
  ///
  /// In en, this message translates to:
  /// **'Override and save'**
  String get overrideAndSave;

  /// No description provided for @creditLimitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sell over the limit?'**
  String get creditLimitConfirmTitle;

  /// No description provided for @creditLimitBlocked.
  ///
  /// In en, this message translates to:
  /// **'This sale would take the customer over their credit limit.'**
  String get creditLimitBlocked;

  /// No description provided for @partialInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount smaller than the amount to pay'**
  String get partialInvalid;

  /// No description provided for @salePaidLine.
  ///
  /// In en, this message translates to:
  /// **'Paid {paid} · on account {remaining}'**
  String salePaidLine(String paid, String remaining);

  /// No description provided for @invoicePaidLabel.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get invoicePaidLabel;

  /// No description provided for @invoiceFromCreditLabel.
  ///
  /// In en, this message translates to:
  /// **'From credit balance'**
  String get invoiceFromCreditLabel;

  /// No description provided for @invoiceRemainingLabel.
  ///
  /// In en, this message translates to:
  /// **'Remaining (debt)'**
  String get invoiceRemainingLabel;

  /// No description provided for @debtLinesSection.
  ///
  /// In en, this message translates to:
  /// **'Debt lines'**
  String get debtLinesSection;

  /// No description provided for @debtLinesHint.
  ///
  /// In en, this message translates to:
  /// **'Paid and remaining are printed only on a sale that was not paid in full; the balances only when the invoice has a customer.'**
  String get debtLinesHint;

  /// No description provided for @showPaidAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount paid'**
  String get showPaidAmount;

  /// No description provided for @showRemainingAmount.
  ///
  /// In en, this message translates to:
  /// **'Remaining (debt) amount'**
  String get showRemainingAmount;

  /// No description provided for @showPreviousBalance.
  ///
  /// In en, this message translates to:
  /// **'Customer\'s previous balance'**
  String get showPreviousBalance;

  /// No description provided for @showNewBalance.
  ///
  /// In en, this message translates to:
  /// **'Customer\'s new balance'**
  String get showNewBalance;

  /// No description provided for @debtSettingsSection.
  ///
  /// In en, this message translates to:
  /// **'Debts'**
  String get debtSettingsSection;

  /// No description provided for @defaultDueDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Days to pay'**
  String get defaultDueDaysLabel;

  /// No description provided for @defaultDueDaysHint.
  ///
  /// In en, this message translates to:
  /// **'A new debt counts as overdue after this many days, unless the customer has their own.'**
  String get defaultDueDaysHint;

  /// No description provided for @debtRequirePinTitle.
  ///
  /// In en, this message translates to:
  /// **'PIN to open debts'**
  String get debtRequirePinTitle;

  /// No description provided for @debtRequirePinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Ask for the PIN before the debtors list and a customer\'s account. Selling on credit never asks.'**
  String get debtRequirePinSubtitle;

  /// No description provided for @debtReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Debt reminder message'**
  String get debtReminderTitle;

  /// No description provided for @debtReminderHint.
  ///
  /// In en, this message translates to:
  /// **'The text WhatsApp opens with when you remind a customer of their balance'**
  String get debtReminderHint;

  /// No description provided for @debtReminderDefaultText.
  ///
  /// In en, this message translates to:
  /// **'Hello {name}, a reminder from {shop}: your balance is {balance}. Last payment: {lastPayment}. Thank you.'**
  String debtReminderDefaultText(
    String name,
    String shop,
    String balance,
    String lastPayment,
  );

  /// No description provided for @customerCreditLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Credit limit (optional)'**
  String get customerCreditLimitLabel;

  /// No description provided for @customerDueDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Days to pay (optional)'**
  String get customerDueDaysLabel;

  /// No description provided for @customerDueDaysHint.
  ///
  /// In en, this message translates to:
  /// **'Empty = the shop\'s default ({days})'**
  String customerDueDaysHint(String days);

  /// No description provided for @deactivateWithBalanceMessage.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" has an open balance: {balance}. Deactivating hides them from the search; the balance stays in the debtors list.'**
  String deactivateWithBalanceMessage(String name, String balance);

  /// No description provided for @deleteCarriesDebt.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 of these invoices carries a debt. The debt is not deleted: it stays in the customer\'s account.} other{{count} of these invoices carry debts. The debts are not deleted: they stay in the customers\' accounts.}}'**
  String deleteCarriesDebt(int n, String count);

  /// No description provided for @deleteInvoiceCarriesDebt.
  ///
  /// In en, this message translates to:
  /// **'This invoice carries a debt. The debt is not deleted: it stays in the customer\'s account.'**
  String get deleteInvoiceCarriesDebt;

  /// No description provided for @statsOutstandingNow.
  ///
  /// In en, this message translates to:
  /// **'Outstanding now'**
  String get statsOutstandingNow;

  /// No description provided for @statsNewDebt.
  ///
  /// In en, this message translates to:
  /// **'New debt'**
  String get statsNewDebt;

  /// No description provided for @statsCollected.
  ///
  /// In en, this message translates to:
  /// **'Collected'**
  String get statsCollected;

  /// No description provided for @statsCollectionRate.
  ///
  /// In en, this message translates to:
  /// **'Collection rate'**
  String get statsCollectionRate;

  /// No description provided for @statsTopDebtors.
  ///
  /// In en, this message translates to:
  /// **'Top debtors'**
  String get statsTopDebtors;

  /// No description provided for @homeDebtsOverdue.
  ///
  /// In en, this message translates to:
  /// **'{count} overdue'**
  String homeDebtsOverdue(String count);

  /// No description provided for @homeDebtsNoOverdue.
  ///
  /// In en, this message translates to:
  /// **'Nobody overdue'**
  String get homeDebtsNoOverdue;

  /// No description provided for @debtLockedMessage.
  ///
  /// In en, this message translates to:
  /// **'Debts are protected by the PIN.'**
  String get debtLockedMessage;

  /// No description provided for @unlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlock;

  /// No description provided for @openingBalancesTitle.
  ///
  /// In en, this message translates to:
  /// **'Opening balances'**
  String get openingBalancesTitle;

  /// No description provided for @openingBalancesIntro.
  ///
  /// In en, this message translates to:
  /// **'Moving from a paper notebook: enter what each customer owes, one after another.'**
  String get openingBalancesIntro;

  /// No description provided for @openingExistingBalance.
  ///
  /// In en, this message translates to:
  /// **'Existing customer · {balance}'**
  String openingExistingBalance(String balance);

  /// No description provided for @openingOwesToggle.
  ///
  /// In en, this message translates to:
  /// **'Owes the shop'**
  String get openingOwesToggle;

  /// No description provided for @openingCreditToggle.
  ///
  /// In en, this message translates to:
  /// **'Shop owes them'**
  String get openingCreditToggle;

  /// No description provided for @openingDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Date (optional)'**
  String get openingDateLabel;

  /// No description provided for @openingAddedNew.
  ///
  /// In en, this message translates to:
  /// **'New customer'**
  String get openingAddedNew;

  /// No description provided for @openingAddedExisting.
  ///
  /// In en, this message translates to:
  /// **'Existing customer'**
  String get openingAddedExisting;

  /// No description provided for @openingSessionTotal.
  ///
  /// In en, this message translates to:
  /// **'{count} entered'**
  String openingSessionTotal(String count);

  /// No description provided for @openingNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the customer\'s name'**
  String get openingNameRequired;

  /// No description provided for @openingPickedCustomer.
  ///
  /// In en, this message translates to:
  /// **'Adding to {name}'**
  String openingPickedCustomer(String name);

  /// No description provided for @manualDebtNoteHint.
  ///
  /// In en, this message translates to:
  /// **'What is it for? (optional)'**
  String get manualDebtNoteHint;

  /// No description provided for @adjustmentIncrease.
  ///
  /// In en, this message translates to:
  /// **'Increase the debt'**
  String get adjustmentIncrease;

  /// No description provided for @adjustmentDecrease.
  ///
  /// In en, this message translates to:
  /// **'Decrease the debt'**
  String get adjustmentDecrease;

  /// No description provided for @entrySaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get entrySaved;

  /// No description provided for @auditDebtReversal.
  ///
  /// In en, this message translates to:
  /// **'Ledger entry reversed'**
  String get auditDebtReversal;

  /// No description provided for @auditDebtAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Balance adjusted'**
  String get auditDebtAdjustment;

  /// No description provided for @auditCreditLimitOverride.
  ///
  /// In en, this message translates to:
  /// **'Credit limit overridden'**
  String get auditCreditLimitOverride;

  /// No description provided for @seedDebtsTitle.
  ///
  /// In en, this message translates to:
  /// **'Seed debt ledger (debug)'**
  String get seedDebtsTitle;

  /// No description provided for @seedDebtsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'5,000 customers and 200,000 ledger entries, to try the debtors list at full size'**
  String get seedDebtsSubtitle;

  /// No description provided for @seedingDebts.
  ///
  /// In en, this message translates to:
  /// **'Writing ledger entries: {done} / {total}'**
  String seedingDebts(String done, String total);

  /// No description provided for @pinAutoLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock again after'**
  String get pinAutoLockTitle;

  /// No description provided for @pinAutoLockHint.
  ///
  /// In en, this message translates to:
  /// **'What the PIN opens — the debts, the activity log, card codes — locks again after this long without a touch, and at once when you leave the app.'**
  String get pinAutoLockHint;

  /// No description provided for @minutesCount.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String minutesCount(int minutes);

  /// No description provided for @saleCreditButton.
  ///
  /// In en, this message translates to:
  /// **'Credit / Partial'**
  String get saleCreditButton;

  /// No description provided for @settingCashReceived.
  ///
  /// In en, this message translates to:
  /// **'Cash received field'**
  String get settingCashReceived;

  /// No description provided for @settingCashReceivedHint.
  ///
  /// In en, this message translates to:
  /// **'Show a small \"cash received\" field under the total that works out the change to give back'**
  String get settingCashReceivedHint;

  /// No description provided for @cashReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'Cash received'**
  String get cashReceivedTitle;

  /// No description provided for @cashReceivedValue.
  ///
  /// In en, this message translates to:
  /// **'Received {amount}'**
  String cashReceivedValue(String amount);

  /// No description provided for @changeShort.
  ///
  /// In en, this message translates to:
  /// **'Change {amount}'**
  String changeShort(String amount);

  /// No description provided for @cashReceivedClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get cashReceivedClear;

  /// No description provided for @printerLanguageLabel.
  ///
  /// In en, this message translates to:
  /// **'Printer language'**
  String get printerLanguageLabel;

  /// No description provided for @printerLanguageReceipt.
  ///
  /// In en, this message translates to:
  /// **'Receipt (ESC/POS)'**
  String get printerLanguageReceipt;

  /// No description provided for @printerLanguageReceiptHint.
  ///
  /// In en, this message translates to:
  /// **'Receipt printers — most printers'**
  String get printerLanguageReceiptHint;

  /// No description provided for @printerLanguageTspl.
  ///
  /// In en, this message translates to:
  /// **'Label (TSPL)'**
  String get printerLanguageTspl;

  /// No description provided for @printerLanguageTsplHint.
  ///
  /// In en, this message translates to:
  /// **'Label printers, or a dual printer left in label mode'**
  String get printerLanguageTsplHint;

  /// No description provided for @printerLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Not sure? Keep Receipt. If nothing prints, try both in Printer diagnostics.'**
  String get printerLanguageHint;

  /// No description provided for @cutPaperTsplHint.
  ///
  /// In en, this message translates to:
  /// **'Not sent in label mode (TSPL)'**
  String get cutPaperTsplHint;

  /// No description provided for @printerDiagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Printer diagnostics'**
  String get printerDiagnosticsTitle;

  /// No description provided for @printerDiagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing prints, or it prints garbage? Find the settings that work.'**
  String get printerDiagnosticsSubtitle;

  /// No description provided for @diagLanguageSection.
  ///
  /// In en, this message translates to:
  /// **'Which language does the printer understand?'**
  String get diagLanguageSection;

  /// No description provided for @diagLanguageIntro.
  ///
  /// In en, this message translates to:
  /// **'Print both tests. The one that comes out readable is the printer\'s language.'**
  String get diagLanguageIntro;

  /// No description provided for @testReceiptMode.
  ///
  /// In en, this message translates to:
  /// **'Test receipt mode (ESC/POS)'**
  String get testReceiptMode;

  /// No description provided for @testLabelMode.
  ///
  /// In en, this message translates to:
  /// **'Test label mode (TSPL)'**
  String get testLabelMode;

  /// No description provided for @diagLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'If only the label test prints, choose Label (TSPL), or switch the printer to receipt mode (see its manual).'**
  String get diagLanguageHint;

  /// No description provided for @diagDidItPrint.
  ///
  /// In en, this message translates to:
  /// **'Did this test print?'**
  String get diagDidItPrint;

  /// No description provided for @diagPrintedUseThis.
  ///
  /// In en, this message translates to:
  /// **'Printed — use this'**
  String get diagPrintedUseThis;

  /// No description provided for @diagDidNotPrint.
  ///
  /// In en, this message translates to:
  /// **'Did not print'**
  String get diagDidNotPrint;

  /// No description provided for @diagWorks.
  ///
  /// In en, this message translates to:
  /// **'This one printed'**
  String get diagWorks;

  /// No description provided for @diagWorksInUse.
  ///
  /// In en, this message translates to:
  /// **'This one printed — in use'**
  String get diagWorksInUse;

  /// No description provided for @diagNotPrinted.
  ///
  /// In en, this message translates to:
  /// **'This one did not print'**
  String get diagNotPrinted;

  /// No description provided for @diagImageModeSection.
  ///
  /// In en, this message translates to:
  /// **'Image mode (ESC/POS)'**
  String get diagImageModeSection;

  /// No description provided for @diagImageModeHint.
  ///
  /// In en, this message translates to:
  /// **'For a receipt printer that connects but prints nothing or garbage: test each mode and keep the one that prints.'**
  String get diagImageModeHint;

  /// No description provided for @imageModeDefault.
  ///
  /// In en, this message translates to:
  /// **'{mode} (default)'**
  String imageModeDefault(String mode);

  /// No description provided for @imageModeEscStar.
  ///
  /// In en, this message translates to:
  /// **'{mode} (24-dot, line by line)'**
  String imageModeEscStar(String mode);

  /// No description provided for @testImageMode.
  ///
  /// In en, this message translates to:
  /// **'Test {mode}'**
  String testImageMode(String mode);

  /// No description provided for @diagCompatSection.
  ///
  /// In en, this message translates to:
  /// **'Compatibility'**
  String get diagCompatSection;

  /// No description provided for @diagChunkSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Chunk size (bytes)'**
  String get diagChunkSizeLabel;

  /// No description provided for @diagChunkDelayLabel.
  ///
  /// In en, this message translates to:
  /// **'Delay between chunks (ms)'**
  String get diagChunkDelayLabel;

  /// No description provided for @diagCompatHint.
  ///
  /// In en, this message translates to:
  /// **'If long receipts stop halfway or lose lines, try smaller chunks and a longer delay.'**
  String get diagCompatHint;

  /// No description provided for @tsplOneIsBlackLabel.
  ///
  /// In en, this message translates to:
  /// **'Swap black and white (label mode)'**
  String get tsplOneIsBlackLabel;

  /// No description provided for @tsplOneIsBlackHint.
  ///
  /// In en, this message translates to:
  /// **'Turn on if the label test prints white text on a black background.'**
  String get tsplOneIsBlackHint;

  /// No description provided for @widthTooWideWarning.
  ///
  /// In en, this message translates to:
  /// **'The image is {dots} dots wide, but the print head for {paper} mm paper is usually {head} dots. A wider image is cut off or prints garbage.'**
  String widthTooWideWarning(String dots, String paper, String head);

  /// No description provided for @widthUseHead.
  ///
  /// In en, this message translates to:
  /// **'Use {head} dots'**
  String widthUseHead(String head);

  /// No description provided for @printerTestSlipTitle.
  ///
  /// In en, this message translates to:
  /// **'Print test'**
  String get printerTestSlipTitle;

  /// No description provided for @diagCalibrationSection.
  ///
  /// In en, this message translates to:
  /// **'Position on the paper'**
  String get diagCalibrationSection;

  /// No description provided for @diagCalibrationHint.
  ///
  /// In en, this message translates to:
  /// **'Print the calibration test: a frame with a ruler along the top, LEFT at one end and RIGHT at the other. Both ends of the frame must be on the paper. If one side is cut off, move the print away from it with the arrows. If it is still cut off, make it narrower with −. Each tap prints the test again.'**
  String get diagCalibrationHint;

  /// No description provided for @calibrationTest.
  ///
  /// In en, this message translates to:
  /// **'Calibration test'**
  String get calibrationTest;

  /// No description provided for @horizontalOffsetValue.
  ///
  /// In en, this message translates to:
  /// **'Horizontal offset: {offset} dots'**
  String horizontalOffsetValue(String offset);

  /// No description provided for @printableWidthValue.
  ///
  /// In en, this message translates to:
  /// **'Printable width: {dots} dots'**
  String printableWidthValue(String dots);

  /// No description provided for @calibrationShiftLeft.
  ///
  /// In en, this message translates to:
  /// **'Move the print left'**
  String get calibrationShiftLeft;

  /// No description provided for @calibrationShiftRight.
  ///
  /// In en, this message translates to:
  /// **'Move the print right'**
  String get calibrationShiftRight;

  /// No description provided for @calibrationNarrower.
  ///
  /// In en, this message translates to:
  /// **'Narrower'**
  String get calibrationNarrower;

  /// No description provided for @calibrationWider.
  ///
  /// In en, this message translates to:
  /// **'Wider'**
  String get calibrationWider;

  /// No description provided for @calibrationReceiptNote.
  ///
  /// In en, this message translates to:
  /// **'In receipt mode (ESC/POS) the print can only be moved to the right: an offset below 0 changes nothing.'**
  String get calibrationReceiptNote;

  /// No description provided for @printerCalibrationInfo.
  ///
  /// In en, this message translates to:
  /// **'Width {dots} dots · offset {offset}'**
  String printerCalibrationInfo(String dots, String offset);

  /// No description provided for @reportTitle.
  ///
  /// In en, this message translates to:
  /// **'Debt report'**
  String get reportTitle;

  /// No description provided for @reportSheetSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get reportSheetSummary;

  /// No description provided for @reportSheetDebtors.
  ///
  /// In en, this message translates to:
  /// **'Debtors'**
  String get reportSheetDebtors;

  /// No description provided for @reportSheetMovements.
  ///
  /// In en, this message translates to:
  /// **'Today\'s movements'**
  String get reportSheetMovements;

  /// No description provided for @reportSheetBalances.
  ///
  /// In en, this message translates to:
  /// **'All balances'**
  String get reportSheetBalances;

  /// No description provided for @reportGeneratedAt.
  ///
  /// In en, this message translates to:
  /// **'Generated'**
  String get reportGeneratedAt;

  /// No description provided for @reportShop.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get reportShop;

  /// No description provided for @reportCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get reportCurrency;

  /// No description provided for @reportTotalOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Total outstanding'**
  String get reportTotalOutstanding;

  /// No description provided for @reportDebtorsCount.
  ///
  /// In en, this message translates to:
  /// **'Number of debtors'**
  String get reportDebtorsCount;

  /// No description provided for @reportOverdueCount.
  ///
  /// In en, this message translates to:
  /// **'Overdue debtors'**
  String get reportOverdueCount;

  /// No description provided for @reportCreditBalances.
  ///
  /// In en, this message translates to:
  /// **'Credit balances (owed to customers)'**
  String get reportCreditBalances;

  /// No description provided for @reportAgingHeading.
  ///
  /// In en, this message translates to:
  /// **'Age of the unpaid debt'**
  String get reportAgingHeading;

  /// No description provided for @reportCollectedToday.
  ///
  /// In en, this message translates to:
  /// **'Collected today'**
  String get reportCollectedToday;

  /// No description provided for @reportNewDebtToday.
  ///
  /// In en, this message translates to:
  /// **'New debt today'**
  String get reportNewDebtToday;

  /// No description provided for @reportColCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get reportColCustomer;

  /// No description provided for @reportColPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get reportColPhone;

  /// No description provided for @reportColBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get reportColBalance;

  /// No description provided for @reportColOldestUnpaid.
  ///
  /// In en, this message translates to:
  /// **'Oldest unpaid'**
  String get reportColOldestUnpaid;

  /// No description provided for @reportColOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get reportColOverdue;

  /// No description provided for @reportColTime.
  ///
  /// In en, this message translates to:
  /// **'Written at'**
  String get reportColTime;

  /// No description provided for @reportColDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get reportColDate;

  /// No description provided for @reportColEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get reportColEntry;

  /// No description provided for @reportColDebit.
  ///
  /// In en, this message translates to:
  /// **'Debit (owes more)'**
  String get reportColDebit;

  /// No description provided for @reportColCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit (owes less)'**
  String get reportColCredit;

  /// No description provided for @reportColReceiptNo.
  ///
  /// In en, this message translates to:
  /// **'Receipt no.'**
  String get reportColReceiptNo;

  /// No description provided for @reportColInvoiceNo.
  ///
  /// In en, this message translates to:
  /// **'Invoice no.'**
  String get reportColInvoiceNo;

  /// No description provided for @reportColMethod.
  ///
  /// In en, this message translates to:
  /// **'Method'**
  String get reportColMethod;

  /// No description provided for @reportColNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get reportColNote;

  /// No description provided for @reportColStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get reportColStatus;

  /// No description provided for @reportColActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get reportColActive;

  /// No description provided for @reportYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get reportYes;

  /// No description provided for @reportNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get reportNo;

  /// No description provided for @reportReversed.
  ///
  /// In en, this message translates to:
  /// **'Reversed'**
  String get reportReversed;

  /// No description provided for @reportStatusOwes.
  ///
  /// In en, this message translates to:
  /// **'Owes'**
  String get reportStatusOwes;

  /// No description provided for @reportStatusCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit'**
  String get reportStatusCredit;

  /// No description provided for @reportStatusSettled.
  ///
  /// In en, this message translates to:
  /// **'Settled'**
  String get reportStatusSettled;

  /// No description provided for @reportNoDebtors.
  ///
  /// In en, this message translates to:
  /// **'No customer owes anything.'**
  String get reportNoDebtors;

  /// No description provided for @reportPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {pages}'**
  String reportPageOf(String page, String pages);

  /// No description provided for @debtReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily debt report'**
  String get debtReportTitle;

  /// No description provided for @debtReportIntro.
  ///
  /// In en, this message translates to:
  /// **'Every day Souqi saves a file of all debts by itself — on this phone or in a folder you choose. Nothing is ever sent from the app.'**
  String get debtReportIntro;

  /// No description provided for @debtReportOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get debtReportOff;

  /// No description provided for @debtReportTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Time of day'**
  String get debtReportTimeLabel;

  /// No description provided for @debtReportTimeHint.
  ///
  /// In en, this message translates to:
  /// **'Around this time: battery saving can delay it.'**
  String get debtReportTimeHint;

  /// No description provided for @debtReportFormatsLabel.
  ///
  /// In en, this message translates to:
  /// **'Formats'**
  String get debtReportFormatsLabel;

  /// No description provided for @debtReportFormatXlsx.
  ///
  /// In en, this message translates to:
  /// **'Excel (.xlsx)'**
  String get debtReportFormatXlsx;

  /// No description provided for @debtReportFormatPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get debtReportFormatPdf;

  /// No description provided for @debtReportFormatNeedOne.
  ///
  /// In en, this message translates to:
  /// **'Keep at least one format.'**
  String get debtReportFormatNeedOne;

  /// No description provided for @debtReportFolderLabel.
  ///
  /// In en, this message translates to:
  /// **'Destination folder'**
  String get debtReportFolderLabel;

  /// No description provided for @debtReportFolderDownloads.
  ///
  /// In en, this message translates to:
  /// **'Download/Souqi/Reports (on this phone)'**
  String get debtReportFolderDownloads;

  /// No description provided for @debtReportFolderWhy.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder on an SD card, a USB drive or a cloud app (e.g. Google Drive): that is what keeps the debts safe if the phone breaks or is lost.'**
  String get debtReportFolderWhy;

  /// No description provided for @debtReportFolderOnPhone.
  ///
  /// In en, this message translates to:
  /// **'This stays on the phone: if the phone breaks or is lost, the reports go with it.'**
  String get debtReportFolderOnPhone;

  /// No description provided for @debtReportFolderKindPhone.
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get debtReportFolderKindPhone;

  /// No description provided for @debtReportFolderKindRemovable.
  ///
  /// In en, this message translates to:
  /// **'SD card / USB drive'**
  String get debtReportFolderKindRemovable;

  /// No description provided for @debtReportFolderKindCloud.
  ///
  /// In en, this message translates to:
  /// **'Cloud app'**
  String get debtReportFolderKindCloud;

  /// No description provided for @debtReportChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get debtReportChooseFolder;

  /// No description provided for @debtReportUseDownloads.
  ///
  /// In en, this message translates to:
  /// **'Use Downloads'**
  String get debtReportUseDownloads;

  /// No description provided for @debtReportFolderChanged.
  ///
  /// In en, this message translates to:
  /// **'Folder changed'**
  String get debtReportFolderChanged;

  /// No description provided for @debtReportKeepLabel.
  ///
  /// In en, this message translates to:
  /// **'Keep reports of'**
  String get debtReportKeepLabel;

  /// No description provided for @debtReportKeepHint.
  ///
  /// In en, this message translates to:
  /// **'The reports of the last days that have one stay; older ones are deleted from the folder. Only Souqi\'s own report files are ever deleted.'**
  String get debtReportKeepHint;

  /// No description provided for @debtReportNotifyLabel.
  ///
  /// In en, this message translates to:
  /// **'Notify me when ready'**
  String get debtReportNotifyLabel;

  /// No description provided for @debtReportNotifyHint.
  ///
  /// In en, this message translates to:
  /// **'A notification with Share and Open folder.'**
  String get debtReportNotifyHint;

  /// No description provided for @debtReportNotificationsBlocked.
  ///
  /// In en, this message translates to:
  /// **'Notifications are turned off for Souqi in the phone\'s settings.'**
  String get debtReportNotificationsBlocked;

  /// No description provided for @debtReportAllowNotifications.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get debtReportAllowNotifications;

  /// No description provided for @debtReportBatteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Battery saving may delay the report'**
  String get debtReportBatteryTitle;

  /// No description provided for @debtReportBatteryHint.
  ///
  /// In en, this message translates to:
  /// **'To save battery, Android can hold work back for hours. Exempting Souqi lets the report be made close to its time. Souqi does nothing else in the background.'**
  String get debtReportBatteryHint;

  /// No description provided for @debtReportBatteryButton.
  ///
  /// In en, this message translates to:
  /// **'Exempt Souqi'**
  String get debtReportBatteryButton;

  /// No description provided for @debtReportBatteryOk.
  ///
  /// In en, this message translates to:
  /// **'Souqi is exempt from battery optimization.'**
  String get debtReportBatteryOk;

  /// No description provided for @debtReportBatteryLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get debtReportBatteryLater;

  /// No description provided for @debtReportRunNow.
  ///
  /// In en, this message translates to:
  /// **'Create report now'**
  String get debtReportRunNow;

  /// No description provided for @debtReportRunning.
  ///
  /// In en, this message translates to:
  /// **'Creating the report…'**
  String get debtReportRunning;

  /// No description provided for @debtReportBusy.
  ///
  /// In en, this message translates to:
  /// **'A report is already being made.'**
  String get debtReportBusy;

  /// No description provided for @debtReportRunDone.
  ///
  /// In en, this message translates to:
  /// **'Report saved to {location}'**
  String debtReportRunDone(String location);

  /// No description provided for @debtReportRunFallback.
  ///
  /// In en, this message translates to:
  /// **'The folder is not available — saved to {location} instead'**
  String debtReportRunFallback(String location);

  /// No description provided for @debtReportRunFailed.
  ///
  /// In en, this message translates to:
  /// **'The report could not be saved: {reason}'**
  String debtReportRunFailed(String reason);

  /// No description provided for @debtReportLastOk.
  ///
  /// In en, this message translates to:
  /// **'Last report: {when} ✓'**
  String debtReportLastOk(String when);

  /// No description provided for @debtReportLastFallback.
  ///
  /// In en, this message translates to:
  /// **'Last report: {when} — saved to Downloads (folder not available)'**
  String debtReportLastFallback(String when);

  /// No description provided for @debtReportLastFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {reason}'**
  String debtReportLastFailed(String reason);

  /// No description provided for @debtReportNever.
  ///
  /// In en, this message translates to:
  /// **'No report yet'**
  String get debtReportNever;

  /// No description provided for @debtReportNext.
  ///
  /// In en, this message translates to:
  /// **'Next report: {when}'**
  String debtReportNext(String when);

  /// No description provided for @debtReportToday.
  ///
  /// In en, this message translates to:
  /// **'today {time}'**
  String debtReportToday(String time);

  /// No description provided for @debtReportYesterday.
  ///
  /// In en, this message translates to:
  /// **'yesterday {time}'**
  String debtReportYesterday(String time);

  /// No description provided for @debtReportTomorrow.
  ///
  /// In en, this message translates to:
  /// **'tomorrow {time}'**
  String debtReportTomorrow(String time);

  /// No description provided for @debtReportProblemFolder.
  ///
  /// In en, this message translates to:
  /// **'folder not available'**
  String get debtReportProblemFolder;

  /// No description provided for @debtReportProblemWrite.
  ///
  /// In en, this message translates to:
  /// **'the file could not be written'**
  String get debtReportProblemWrite;

  /// No description provided for @debtReportProblemUnknown.
  ///
  /// In en, this message translates to:
  /// **'unexpected error'**
  String get debtReportProblemUnknown;

  /// No description provided for @debtReportShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get debtReportShare;

  /// No description provided for @debtReportOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get debtReportOpenFolder;

  /// No description provided for @debtReportFilesGone.
  ///
  /// In en, this message translates to:
  /// **'The report files are no longer on this phone. Create the report again.'**
  String get debtReportFilesGone;

  /// No description provided for @debtReportFolderCannotOpen.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone can open the folder.'**
  String get debtReportFolderCannotOpen;

  /// No description provided for @debtReportFolderPickFailed.
  ///
  /// In en, this message translates to:
  /// **'The folder picker could not be opened.'**
  String get debtReportFolderPickFailed;

  /// No description provided for @pinReasonDebtReport.
  ///
  /// In en, this message translates to:
  /// **'The report holds customers\' names, phones and balances. Enter the PIN.'**
  String get pinReasonDebtReport;

  /// No description provided for @auditDebtReportOn.
  ///
  /// In en, this message translates to:
  /// **'Daily debt report turned on'**
  String get auditDebtReportOn;

  /// No description provided for @auditDebtReportOff.
  ///
  /// In en, this message translates to:
  /// **'Daily debt report turned off'**
  String get auditDebtReportOff;

  /// No description provided for @auditDebtReportFolder.
  ///
  /// In en, this message translates to:
  /// **'Debt report folder changed'**
  String get auditDebtReportFolder;

  /// No description provided for @auditDetailFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder: {name}'**
  String auditDetailFolder(String name);

  /// No description provided for @debtReportChannelName.
  ///
  /// In en, this message translates to:
  /// **'Debt reports'**
  String get debtReportChannelName;

  /// No description provided for @debtReportNoticeReady.
  ///
  /// In en, this message translates to:
  /// **'Debt report ready'**
  String get debtReportNoticeReady;

  /// No description provided for @debtReportNoticeReadyText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No customer owes anything} =1{1 debtor, {amount} outstanding} other{{count} debtors, {amount} outstanding}}'**
  String debtReportNoticeReadyText(int count, String amount);

  /// No description provided for @debtReportNoticeFallback.
  ///
  /// In en, this message translates to:
  /// **'Debt report saved to Downloads'**
  String get debtReportNoticeFallback;

  /// No description provided for @debtReportNoticeFallbackText.
  ///
  /// In en, this message translates to:
  /// **'The chosen folder is not available (its permission was removed, or the SD card or USB drive is not there). The report was saved to {location} instead. Choose the folder again in Settings → Debts → Daily debt report.'**
  String debtReportNoticeFallbackText(String location);

  /// No description provided for @debtReportNoticeFailed.
  ///
  /// In en, this message translates to:
  /// **'Debt report failed'**
  String get debtReportNoticeFailed;

  /// No description provided for @debtReportNoticeFailedText.
  ///
  /// In en, this message translates to:
  /// **'{reason}. Open Settings → Debts → Daily debt report to try again.'**
  String debtReportNoticeFailedText(String reason);

  /// No description provided for @auditPriceBulkChange.
  ///
  /// In en, this message translates to:
  /// **'Prices changed in bulk'**
  String get auditPriceBulkChange;

  /// No description provided for @auditPriceBulkUndo.
  ///
  /// In en, this message translates to:
  /// **'Bulk price change undone'**
  String get auditPriceBulkUndo;

  /// No description provided for @auditBackupCreate.
  ///
  /// In en, this message translates to:
  /// **'Backup created'**
  String get auditBackupCreate;

  /// No description provided for @auditBackupRestore.
  ///
  /// In en, this message translates to:
  /// **'Backup restored'**
  String get auditBackupRestore;

  /// No description provided for @auditBackupAutoOn.
  ///
  /// In en, this message translates to:
  /// **'Daily backup turned on'**
  String get auditBackupAutoOn;

  /// No description provided for @auditBackupAutoOff.
  ///
  /// In en, this message translates to:
  /// **'Daily backup turned off'**
  String get auditBackupAutoOff;

  /// No description provided for @auditBackupPasswordChange.
  ///
  /// In en, this message translates to:
  /// **'Daily backup password changed'**
  String get auditBackupPasswordChange;

  /// No description provided for @auditDetailProducts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 product} other{{count} products}}'**
  String auditDetailProducts(int n, String count);

  /// No description provided for @auditDetailSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count} left alone'**
  String auditDetailSkipped(String count);

  /// No description provided for @auditDetailBackupDate.
  ///
  /// In en, this message translates to:
  /// **'Backup of {date}'**
  String auditDetailBackupDate(String date);

  /// No description provided for @auditDetailInvoices.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice} other{{count} invoices}}'**
  String auditDetailInvoices(int n, String count);

  /// No description provided for @productBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode (optional)'**
  String get productBarcode;

  /// No description provided for @productBarcodeHint.
  ///
  /// In en, this message translates to:
  /// **'Type it, scan it with the camera, or use a barcode scanner'**
  String get productBarcodeHint;

  /// No description provided for @productBarcodeTaken.
  ///
  /// In en, this message translates to:
  /// **'Another product already has this barcode'**
  String get productBarcodeTaken;

  /// No description provided for @scanBarcodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan barcode'**
  String get scanBarcodeTitle;

  /// No description provided for @scanBarcodeHint.
  ///
  /// In en, this message translates to:
  /// **'Hold the barcode in front of the camera'**
  String get scanBarcodeHint;

  /// No description provided for @newProductWithBarcode.
  ///
  /// In en, this message translates to:
  /// **'New product with this barcode'**
  String get newProductWithBarcode;

  /// No description provided for @barcodeUnknown.
  ///
  /// In en, this message translates to:
  /// **'No product has the barcode {code}. What is it called?'**
  String barcodeUnknown(String code);

  /// No description provided for @bulkTitle.
  ///
  /// In en, this message translates to:
  /// **'Change prices'**
  String get bulkTitle;

  /// No description provided for @bulkWhich.
  ///
  /// In en, this message translates to:
  /// **'Which products'**
  String get bulkWhich;

  /// No description provided for @bulkScopeAll.
  ///
  /// In en, this message translates to:
  /// **'All products'**
  String get bulkScopeAll;

  /// No description provided for @bulkScopeCurrency.
  ///
  /// In en, this message translates to:
  /// **'Products priced in one currency'**
  String get bulkScopeCurrency;

  /// No description provided for @bulkScopeSelected.
  ///
  /// In en, this message translates to:
  /// **'Products I choose'**
  String get bulkScopeSelected;

  /// No description provided for @bulkChosen.
  ///
  /// In en, this message translates to:
  /// **'{count} chosen'**
  String bulkChosen(String count);

  /// No description provided for @bulkChooseFirst.
  ///
  /// In en, this message translates to:
  /// **'Choose the products first'**
  String get bulkChooseFirst;

  /// No description provided for @bulkSelectAllShown.
  ///
  /// In en, this message translates to:
  /// **'Tick all shown'**
  String get bulkSelectAllShown;

  /// No description provided for @bulkSelectNone.
  ///
  /// In en, this message translates to:
  /// **'Untick all'**
  String get bulkSelectNone;

  /// No description provided for @bulkRaise.
  ///
  /// In en, this message translates to:
  /// **'Raise'**
  String get bulkRaise;

  /// No description provided for @bulkLower.
  ///
  /// In en, this message translates to:
  /// **'Lower'**
  String get bulkLower;

  /// No description provided for @bulkPercentLabel.
  ///
  /// In en, this message translates to:
  /// **'By how much (percent)'**
  String get bulkPercentLabel;

  /// No description provided for @bulkPercentInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a percentage, e.g. 10 or 7.5 (lowering: less than 100)'**
  String get bulkPercentInvalid;

  /// No description provided for @bulkRounding.
  ///
  /// In en, this message translates to:
  /// **'Round the new prices'**
  String get bulkRounding;

  /// No description provided for @bulkRoundNone.
  ///
  /// In en, this message translates to:
  /// **'No rounding'**
  String get bulkRoundNone;

  /// No description provided for @bulkRoundNearest.
  ///
  /// In en, this message translates to:
  /// **'To the nearest {step}'**
  String bulkRoundNearest(String step);

  /// No description provided for @bulkRoundingHint.
  ///
  /// In en, this message translates to:
  /// **'In the smallest unit of each product\'s own currency: for SYP, to the nearest 500 pounds; for USD, to the nearest 500 cents (5.00).'**
  String get bulkRoundingHint;

  /// No description provided for @bulkPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get bulkPreview;

  /// No description provided for @bulkPreviewCount.
  ///
  /// In en, this message translates to:
  /// **'Prices that change: {changing} of {total}'**
  String bulkPreviewCount(String changing, String total);

  /// No description provided for @bulkApply.
  ///
  /// In en, this message translates to:
  /// **'Apply to {n, plural, =1{1 product} other{{count} products}}'**
  String bulkApply(int n, String count);

  /// No description provided for @bulkApplied.
  ///
  /// In en, this message translates to:
  /// **'New prices saved for {n, plural, =1{1 product} other{{count} products}}'**
  String bulkApplied(int n, String count);

  /// No description provided for @bulkFailed.
  ///
  /// In en, this message translates to:
  /// **'The prices could not be changed. Nothing was changed.'**
  String get bulkFailed;

  /// No description provided for @bulkUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get bulkUndo;

  /// No description provided for @bulkLast.
  ///
  /// In en, this message translates to:
  /// **'Last change: {percent} on {n, plural, =1{1 product} other{{count} products}}'**
  String bulkLast(int n, String percent, String count);

  /// No description provided for @bulkUndone.
  ///
  /// In en, this message translates to:
  /// **'The old prices are back for {n, plural, =1{1 product} other{{count} products}}'**
  String bulkUndone(int n, String count);

  /// No description provided for @bulkUndoneSkipped.
  ///
  /// In en, this message translates to:
  /// **'The old prices are back for {n, plural, =1{1 product} other{{restored} products}}. Changed again since and left as they are: {skipped}'**
  String bulkUndoneSkipped(int n, String restored, String skipped);

  /// No description provided for @pinReasonBulkPrice.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to change many prices at once.'**
  String get pinReasonBulkPrice;

  /// No description provided for @pinReasonBackup.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to back up or change the backup settings.'**
  String get pinReasonBackup;

  /// No description provided for @pinReasonBackupPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to change the daily backup password.'**
  String get pinReasonBackupPassword;

  /// No description provided for @pinReasonRestore.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to replace all data with the backup.'**
  String get pinReasonRestore;

  /// No description provided for @backupSection.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get backupSection;

  /// No description provided for @backupTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup & restore'**
  String get backupTitle;

  /// No description provided for @backupNever.
  ///
  /// In en, this message translates to:
  /// **'No backup yet'**
  String get backupNever;

  /// No description provided for @backupLast.
  ///
  /// In en, this message translates to:
  /// **'Last backup: {when}'**
  String backupLast(String when);

  /// No description provided for @backupReminderNever.
  ///
  /// In en, this message translates to:
  /// **'This shop has never been backed up'**
  String get backupReminderNever;

  /// No description provided for @backupReminderOld.
  ///
  /// In en, this message translates to:
  /// **'No backup in the last 7 days'**
  String get backupReminderOld;

  /// No description provided for @backupReminderHint.
  ///
  /// In en, this message translates to:
  /// **'If the phone is lost, broken or reset, everything in it is gone. Make a backup and keep it off the phone.'**
  String get backupReminderHint;

  /// No description provided for @backupCreateSection.
  ///
  /// In en, this message translates to:
  /// **'Make a backup'**
  String get backupCreateSection;

  /// No description provided for @backupCreateHint.
  ///
  /// In en, this message translates to:
  /// **'One .souqi file with everything: invoices, products, customers, debts, card codes, settings and the logo. The whole file is encrypted and opens only with the backup password.'**
  String get backupCreateHint;

  /// No description provided for @backupCreateButton.
  ///
  /// In en, this message translates to:
  /// **'Create backup'**
  String get backupCreateButton;

  /// No description provided for @backupCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup password'**
  String get backupCreateTitle;

  /// No description provided for @backupCreateIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose a password for this backup. It is needed to restore it, on this phone or another one.'**
  String get backupCreateIntro;

  /// No description provided for @backupPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Backup password'**
  String get backupPasswordLabel;

  /// No description provided for @backupPasswordAgain.
  ///
  /// In en, this message translates to:
  /// **'The same password again'**
  String get backupPasswordAgain;

  /// No description provided for @backupPasswordMin.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{At least 1 character} other{At least {count} characters}}'**
  String backupPasswordMin(int count);

  /// No description provided for @backupPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The password needs at least 1 character} other{The password needs at least {count} characters}}'**
  String backupPasswordTooShort(int count);

  /// No description provided for @backupPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'The two passwords are not the same'**
  String get backupPasswordMismatch;

  /// No description provided for @backupPasswordWarning.
  ///
  /// In en, this message translates to:
  /// **'If you forget this password, NOTHING in the backup can ever be restored — nobody can recover it. Write it down and keep it away from the phone.'**
  String get backupPasswordWarning;

  /// No description provided for @backupPasswordShow.
  ///
  /// In en, this message translates to:
  /// **'Show the password'**
  String get backupPasswordShow;

  /// No description provided for @backupPasswordHide.
  ///
  /// In en, this message translates to:
  /// **'Hide the password'**
  String get backupPasswordHide;

  /// No description provided for @backupPasswordOk.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get backupPasswordOk;

  /// No description provided for @backupWhereTitle.
  ///
  /// In en, this message translates to:
  /// **'Where should the backup go?'**
  String get backupWhereTitle;

  /// No description provided for @backupToShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get backupToShare;

  /// No description provided for @backupToShareHint.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp, Telegram, e-mail, Google Drive…'**
  String get backupToShareHint;

  /// No description provided for @backupToPhone.
  ///
  /// In en, this message translates to:
  /// **'Save to phone'**
  String get backupToPhone;

  /// No description provided for @backupToPhoneHint.
  ///
  /// In en, this message translates to:
  /// **'Download/Souqi/Backups'**
  String get backupToPhoneHint;

  /// No description provided for @backupToFolder.
  ///
  /// In en, this message translates to:
  /// **'The daily report folder'**
  String get backupToFolder;

  /// No description provided for @backupCreating.
  ///
  /// In en, this message translates to:
  /// **'Making the backup…'**
  String get backupCreating;

  /// No description provided for @backupCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup could not be made. Nothing was changed.'**
  String get backupCreateFailed;

  /// No description provided for @backupSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Backup saved to {where}'**
  String backupSavedTo(String where);

  /// No description provided for @backupSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup file could not be saved there'**
  String get backupSaveFailed;

  /// No description provided for @backupStorageDenied.
  ///
  /// In en, this message translates to:
  /// **'Saving needs the storage permission'**
  String get backupStorageDenied;

  /// No description provided for @backupFolderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The folder is not available (its permission was removed, or the card or drive is out). Choose it again, or save to the phone.'**
  String get backupFolderUnavailable;

  /// No description provided for @backupPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing the password…'**
  String get backupPreparing;

  /// No description provided for @backupKeystoreFailed.
  ///
  /// In en, this message translates to:
  /// **'The phone\'s secure storage did not answer. Try again.'**
  String get backupKeystoreFailed;

  /// No description provided for @restoreSection.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreSection;

  /// No description provided for @restoreHint.
  ///
  /// In en, this message translates to:
  /// **'Replaces ALL data on this phone with a backup file — from this phone or another one. The current data is kept until the restore has fully worked.'**
  String get restoreHint;

  /// No description provided for @restoreButton.
  ///
  /// In en, this message translates to:
  /// **'Restore from a backup file'**
  String get restoreButton;

  /// No description provided for @restoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore this backup?'**
  String get restoreTitle;

  /// No description provided for @restoreChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the file…'**
  String get restoreChecking;

  /// No description provided for @restorePickFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be opened'**
  String get restorePickFailed;

  /// No description provided for @restoreNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get restoreNext;

  /// No description provided for @restoreCorruptTitle.
  ///
  /// In en, this message translates to:
  /// **'Not a usable backup'**
  String get restoreCorruptTitle;

  /// No description provided for @restoreCorruptText.
  ///
  /// In en, this message translates to:
  /// **'This file is not a Souqi backup, or it is damaged (cut short while copying, for example). Nothing was changed.'**
  String get restoreCorruptText;

  /// No description provided for @restoreTamperedText.
  ///
  /// In en, this message translates to:
  /// **'The password is right, but the file was changed after the backup was made. It is not restored. Nothing was changed.'**
  String get restoreTamperedText;

  /// No description provided for @restoreNewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup from a newer version'**
  String get restoreNewerTitle;

  /// No description provided for @restoreNewerText.
  ///
  /// In en, this message translates to:
  /// **'This backup was made by a newer version of Souqi ({version}). Update the app on this phone first, then restore it. Nothing was changed.'**
  String restoreNewerText(String version);

  /// No description provided for @backupWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Wrong password. Nothing was changed — try again.'**
  String get backupWrongPassword;

  /// No description provided for @backupInfoDate.
  ///
  /// In en, this message translates to:
  /// **'Made on {date}'**
  String backupInfoDate(String date);

  /// No description provided for @backupInfoApp.
  ///
  /// In en, this message translates to:
  /// **'App version {version}'**
  String backupInfoApp(String version);

  /// No description provided for @backupInfoInvoices.
  ///
  /// In en, this message translates to:
  /// **'Invoices: {count}'**
  String backupInfoInvoices(String count);

  /// No description provided for @backupInfoCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers: {count}'**
  String backupInfoCustomers(String count);

  /// No description provided for @backupInfoProducts.
  ///
  /// In en, this message translates to:
  /// **'Products: {count}'**
  String backupInfoProducts(String count);

  /// No description provided for @backupInfoCodes.
  ///
  /// In en, this message translates to:
  /// **'Card codes: {count}'**
  String backupInfoCodes(String count);

  /// No description provided for @backupInfoDebts.
  ///
  /// In en, this message translates to:
  /// **'Debt entries: {count}'**
  String backupInfoDebts(String count);

  /// No description provided for @restoreConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace all data?'**
  String get restoreConfirmTitle;

  /// No description provided for @restoreConfirmWarning.
  ///
  /// In en, this message translates to:
  /// **'Everything on this phone now — every invoice, product, customer, debt, card code and setting — is replaced by the backup. This cannot be undone.'**
  String get restoreConfirmWarning;

  /// No description provided for @restoreConfirmCheck.
  ///
  /// In en, this message translates to:
  /// **'I understand: the current data on this phone will be replaced'**
  String get restoreConfirmCheck;

  /// No description provided for @restoreConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Replace all data'**
  String get restoreConfirmButton;

  /// No description provided for @restoreRunning.
  ///
  /// In en, this message translates to:
  /// **'Restoring… Do not close the app.'**
  String get restoreRunning;

  /// No description provided for @restoreBusy.
  ///
  /// In en, this message translates to:
  /// **'The daily report or backup is being made right now. Try again in a minute.'**
  String get restoreBusy;

  /// No description provided for @restoreDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup restored'**
  String get restoreDoneTitle;

  /// No description provided for @restoreDoneText.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s data is now the backup\'s. The PIN is the one of the backup. On a different phone: choose the daily report folder again, set the daily backup password again, and choose the printer again.'**
  String get restoreDoneText;

  /// No description provided for @restoreFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'The restore did not work'**
  String get restoreFailedTitle;

  /// No description provided for @restoreFailedText.
  ///
  /// In en, this message translates to:
  /// **'The data on this phone was kept as it was. Nothing was changed.'**
  String get restoreFailedText;

  /// No description provided for @backupAutoTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily automatic backup'**
  String get backupAutoTitle;

  /// No description provided for @backupAutoIntro.
  ///
  /// In en, this message translates to:
  /// **'Every day, together with the daily report: one backup file in the same folder, protected by its own password.'**
  String get backupAutoIntro;

  /// No description provided for @backupAutoLast.
  ///
  /// In en, this message translates to:
  /// **'Last daily backup: {when}'**
  String backupAutoLast(String when);

  /// No description provided for @backupAutoNoKey.
  ///
  /// In en, this message translates to:
  /// **'The password for daily backups is not set on this phone, so none are made.'**
  String get backupAutoNoKey;

  /// No description provided for @backupAutoSetPassword.
  ///
  /// In en, this message translates to:
  /// **'Set the daily backup password'**
  String get backupAutoSetPassword;

  /// No description provided for @backupAutoChangePassword.
  ///
  /// In en, this message translates to:
  /// **'Change the daily backup password'**
  String get backupAutoChangePassword;

  /// No description provided for @backupAutoPasswordIntro.
  ///
  /// In en, this message translates to:
  /// **'Set once; the daily backups use it without asking. Only a key made from it is kept, in the phone\'s secure storage — never the password itself.'**
  String get backupAutoPasswordIntro;

  /// No description provided for @backupAutoPasswordChanged.
  ///
  /// In en, this message translates to:
  /// **'Password changed. The next daily backup uses it; older backups keep their old password.'**
  String get backupAutoPasswordChanged;

  /// No description provided for @backupAutoSharedHint.
  ///
  /// In en, this message translates to:
  /// **'The same time as the daily debt report: one run makes both.'**
  String get backupAutoSharedHint;

  /// No description provided for @backupAutoOnPhoneWarning.
  ///
  /// In en, this message translates to:
  /// **'The backups stay on this phone and are lost with it. Choose an SD card, a USB drive or a cloud folder.'**
  String get backupAutoOnPhoneWarning;

  /// No description provided for @backupAutoKeepLabel.
  ///
  /// In en, this message translates to:
  /// **'Keep how many daily backups'**
  String get backupAutoKeepLabel;

  /// No description provided for @backupAutoKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Older daily backups are deleted from the folder. Backups made by hand are never deleted.'**
  String get backupAutoKeepHint;

  /// No description provided for @backupNoticeFallback.
  ///
  /// In en, this message translates to:
  /// **'Daily backup saved to Downloads'**
  String get backupNoticeFallback;

  /// No description provided for @backupNoticeFallbackText.
  ///
  /// In en, this message translates to:
  /// **'The chosen folder is not available. The backup was saved to {location} instead. Choose the folder again in Settings → Backup & restore.'**
  String backupNoticeFallbackText(String location);

  /// No description provided for @backupNoticeFailed.
  ///
  /// In en, this message translates to:
  /// **'Daily backup failed'**
  String get backupNoticeFailed;

  /// No description provided for @backupNoticeFailedText.
  ///
  /// In en, this message translates to:
  /// **'{reason}. Open Settings → Backup & restore to make one by hand.'**
  String backupNoticeFailedText(String reason);

  /// No description provided for @licenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Activation'**
  String get licenseTitle;

  /// No description provided for @licenseStatusLicensed.
  ///
  /// In en, this message translates to:
  /// **'Activated'**
  String get licenseStatusLicensed;

  /// No description provided for @licenseStatusTrial.
  ///
  /// In en, this message translates to:
  /// **'Trial version'**
  String get licenseStatusTrial;

  /// No description provided for @licenseStatusUnlicensed.
  ///
  /// In en, this message translates to:
  /// **'Not activated'**
  String get licenseStatusUnlicensed;

  /// No description provided for @licenseShopLine.
  ///
  /// In en, this message translates to:
  /// **'Licensed to: {shop}'**
  String licenseShopLine(String shop);

  /// No description provided for @licenseExpiresLine.
  ///
  /// In en, this message translates to:
  /// **'Valid until {date}'**
  String licenseExpiresLine(String date);

  /// No description provided for @licenseLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime license'**
  String get licenseLifetime;

  /// No description provided for @licenseIdLine.
  ///
  /// In en, this message translates to:
  /// **'License no. {id}'**
  String licenseIdLine(String id);

  /// No description provided for @licenseFeaturesLabel.
  ///
  /// In en, this message translates to:
  /// **'Included'**
  String get licenseFeaturesLabel;

  /// No description provided for @licenseFeatureDebt.
  ///
  /// In en, this message translates to:
  /// **'Debt ledger'**
  String get licenseFeatureDebt;

  /// No description provided for @licenseFeatureCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get licenseFeatureCustomers;

  /// No description provided for @licenseFeatureAccounts.
  ///
  /// In en, this message translates to:
  /// **'Cards & renewals'**
  String get licenseFeatureAccounts;

  /// No description provided for @licenseFeatureVouchers.
  ///
  /// In en, this message translates to:
  /// **'Card code stock'**
  String get licenseFeatureVouchers;

  /// No description provided for @licenseFeatureBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcodes'**
  String get licenseFeatureBarcode;

  /// No description provided for @licenseFeatureDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get licenseFeatureDiscount;

  /// No description provided for @licenseFeatureMultiCurrency.
  ///
  /// In en, this message translates to:
  /// **'Multiple currencies'**
  String get licenseFeatureMultiCurrency;

  /// No description provided for @licenseFeatureDailyReport.
  ///
  /// In en, this message translates to:
  /// **'Daily debt report'**
  String get licenseFeatureDailyReport;

  /// No description provided for @licenseFeatureBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup & restore'**
  String get licenseFeatureBackup;

  /// No description provided for @licenseTrialLeft.
  ///
  /// In en, this message translates to:
  /// **'Left in the trial: {nDays, plural, =1{1 day} other{{days} days}} or {nInvoices, plural, =1{1 invoice} other{{invoices} invoices}}, whichever ends first. Every feature is on.'**
  String licenseTrialLeft(
    int nDays,
    int nInvoices,
    String days,
    String invoices,
  );

  /// No description provided for @licenseReasonTrialDays.
  ///
  /// In en, this message translates to:
  /// **'The 7-day trial has ended.'**
  String get licenseReasonTrialDays;

  /// No description provided for @licenseReasonTrialInvoices.
  ///
  /// In en, this message translates to:
  /// **'The 30 invoices of the trial are used up.'**
  String get licenseReasonTrialInvoices;

  /// No description provided for @licenseReasonExpired.
  ///
  /// In en, this message translates to:
  /// **'The license expired on {date}.'**
  String licenseReasonExpired(String date);

  /// No description provided for @licenseReasonWrongDevice.
  ///
  /// In en, this message translates to:
  /// **'The activation stored with this data belongs to another phone. This phone needs an activation code of its own.'**
  String get licenseReasonWrongDevice;

  /// No description provided for @licenseReasonModified.
  ///
  /// In en, this message translates to:
  /// **'This copy of Souqi was modified and is not the original app. Install the original app to sell again.'**
  String get licenseReasonModified;

  /// No description provided for @licenseReasonUnsealed.
  ///
  /// In en, this message translates to:
  /// **'This build has no signing fingerprint yet (developer: fill in expectedSigningCertSha256). Only debug builds run without it.'**
  String get licenseReasonUnsealed;

  /// No description provided for @licenseLockedNote.
  ///
  /// In en, this message translates to:
  /// **'Selling, printing and new debt entries are locked. Your data is safe: the archive, the customers\' balances, backups and the daily report keep working.'**
  String get licenseLockedNote;

  /// No description provided for @licenseRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'Request code'**
  String get licenseRequestTitle;

  /// No description provided for @licenseRequestHint.
  ///
  /// In en, this message translates to:
  /// **'Send this code to the developer to receive the activation code of this phone.'**
  String get licenseRequestHint;

  /// No description provided for @licenseRequestUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This phone could not be identified. Close the app, open it again and retry.'**
  String get licenseRequestUnavailable;

  /// No description provided for @licenseRequestMessage.
  ///
  /// In en, this message translates to:
  /// **'Souqi — activation request\nRequest code: {code}'**
  String licenseRequestMessage(String code);

  /// No description provided for @licenseCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get licenseCopy;

  /// No description provided for @licenseCopied.
  ///
  /// In en, this message translates to:
  /// **'Request code copied'**
  String get licenseCopied;

  /// No description provided for @licenseShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open WhatsApp or the share menu. Copy the code instead.'**
  String get licenseShareFailed;

  /// No description provided for @licenseEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Activation code'**
  String get licenseEnterTitle;

  /// No description provided for @licenseEnterHint.
  ///
  /// In en, this message translates to:
  /// **'Paste the code you received, or scan its QR code. Spaces, dashes and line breaks do not matter.'**
  String get licenseEnterHint;

  /// No description provided for @licensePaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get licensePaste;

  /// No description provided for @licenseScan.
  ///
  /// In en, this message translates to:
  /// **'Scan QR'**
  String get licenseScan;

  /// No description provided for @licenseActivate.
  ///
  /// In en, this message translates to:
  /// **'Activate'**
  String get licenseActivate;

  /// No description provided for @licenseActivatedFor.
  ///
  /// In en, this message translates to:
  /// **'Activated for {shop}'**
  String licenseActivatedFor(String shop);

  /// No description provided for @licenseErrorNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This build cannot accept activation codes yet (it has no public key).'**
  String get licenseErrorNotConfigured;

  /// No description provided for @licenseErrorMalformed.
  ///
  /// In en, this message translates to:
  /// **'This is not a complete activation code. Paste the whole code.'**
  String get licenseErrorMalformed;

  /// No description provided for @licenseErrorPinReset.
  ///
  /// In en, this message translates to:
  /// **'This is a PIN reset code, not an activation code. Enter it under \"Forgot PIN?\".'**
  String get licenseErrorPinReset;

  /// No description provided for @licenseErrorNewer.
  ///
  /// In en, this message translates to:
  /// **'This code needs a newer version of Souqi.'**
  String get licenseErrorNewer;

  /// No description provided for @licenseErrorSignature.
  ///
  /// In en, this message translates to:
  /// **'This code is not valid. Make sure it was copied completely.'**
  String get licenseErrorSignature;

  /// No description provided for @licenseErrorWrongDevice.
  ///
  /// In en, this message translates to:
  /// **'This code was issued for another phone. Send the request code shown above.'**
  String get licenseErrorWrongDevice;

  /// No description provided for @licenseErrorExpired.
  ///
  /// In en, this message translates to:
  /// **'This code has already expired.'**
  String get licenseErrorExpired;

  /// No description provided for @licenseErrorOlder.
  ///
  /// In en, this message translates to:
  /// **'A newer activation is already in place on this phone.'**
  String get licenseErrorOlder;

  /// No description provided for @licenseBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse my data (read-only)'**
  String get licenseBrowse;

  /// No description provided for @licenseClockWarning.
  ///
  /// In en, this message translates to:
  /// **'The phone\'s date went back. Set the correct date and time. Until then the trial and the license are counted from the latest date this phone has shown.'**
  String get licenseClockWarning;

  /// No description provided for @licenseBannerTrial.
  ///
  /// In en, this message translates to:
  /// **'Trial version — {nDays, plural, =1{1 day} other{{days} days}} / {nInvoices, plural, =1{1 invoice} other{{invoices} invoices}} left'**
  String licenseBannerTrial(
    int nDays,
    int nInvoices,
    String days,
    String invoices,
  );

  /// No description provided for @licenseBannerLocked.
  ///
  /// In en, this message translates to:
  /// **'Not activated — selling is locked'**
  String get licenseBannerLocked;

  /// No description provided for @licenseNeededTitle.
  ///
  /// In en, this message translates to:
  /// **'Activation needed'**
  String get licenseNeededTitle;

  /// No description provided for @licenseNeededSell.
  ///
  /// In en, this message translates to:
  /// **'Selling is locked until Souqi is activated.'**
  String get licenseNeededSell;

  /// No description provided for @licenseNeededPrint.
  ///
  /// In en, this message translates to:
  /// **'Printing and sharing are locked until Souqi is activated.'**
  String get licenseNeededPrint;

  /// No description provided for @licenseNeededDebt.
  ///
  /// In en, this message translates to:
  /// **'New debts and payments are locked until Souqi is activated. Balances stay readable.'**
  String get licenseNeededDebt;

  /// No description provided for @licenseActivatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Souqi is activated'**
  String get licenseActivatedTitle;

  /// No description provided for @licenseActivatedText.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Everything your license includes is now on.'**
  String get licenseActivatedText;

  /// No description provided for @invoiceTrialLine.
  ///
  /// In en, this message translates to:
  /// **'Trial version'**
  String get invoiceTrialLine;

  /// No description provided for @shopNameFromLicense.
  ///
  /// In en, this message translates to:
  /// **'From your activation. It cannot be changed here.'**
  String get shopNameFromLicense;

  /// No description provided for @auditLicenseActivate.
  ///
  /// In en, this message translates to:
  /// **'Souqi activated'**
  String get auditLicenseActivate;

  /// No description provided for @recoveryRequestIntro.
  ///
  /// In en, this message translates to:
  /// **'Lost the recovery code too? Send this phone\'s request code to the developer and enter the reset code you receive:'**
  String get recoveryRequestIntro;

  /// No description provided for @licenseBannerEnding.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{The license ends today} =1{The license ends in 1 day} other{The license ends in {days} days}}. Ask the developer for a new activation code.'**
  String licenseBannerEnding(int n, String days);

  /// No description provided for @printerDetecting.
  ///
  /// In en, this message translates to:
  /// **'Checking the printer…'**
  String get printerDetecting;

  /// No description provided for @printerDetectedProfile.
  ///
  /// In en, this message translates to:
  /// **'Known printer ({model}): its tested settings are used.'**
  String printerDetectedProfile(String model);

  /// No description provided for @printerDetectedAnswered.
  ///
  /// In en, this message translates to:
  /// **'The printer answered: {language}.'**
  String printerDetectedAnswered(String language);

  /// No description provided for @printerDetectedSilent.
  ///
  /// In en, this message translates to:
  /// **'The printer did not answer, so Receipt (ESC/POS) is used. If nothing prints, choose Label (TSPL).'**
  String get printerDetectedSilent;

  /// No description provided for @printerDetectUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The printer could not be reached right now. Its language will be checked at the first print.'**
  String get printerDetectUnreachable;

  /// No description provided for @printerDetectButton.
  ///
  /// In en, this message translates to:
  /// **'Detect the printer\'s language'**
  String get printerDetectButton;

  /// No description provided for @diagAdvancedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Position on the paper, and switches almost no printer needs'**
  String get diagAdvancedSubtitle;

  /// No description provided for @auditBarcodeDedup.
  ///
  /// In en, this message translates to:
  /// **'Duplicate barcodes cleared (app update)'**
  String get auditBarcodeDedup;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersion;

  /// No description provided for @aboutBuildNumber.
  ///
  /// In en, this message translates to:
  /// **'Build number'**
  String get aboutBuildNumber;

  /// No description provided for @aboutSupportSection.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get aboutSupportSection;

  /// No description provided for @errorLogShare.
  ///
  /// In en, this message translates to:
  /// **'Share error log'**
  String get errorLogShare;

  /// No description provided for @errorLogShareHint.
  ///
  /// In en, this message translates to:
  /// **'Technical details of what went wrong on this phone, to send to the developer. Nothing is sent by itself.'**
  String get errorLogShareHint;

  /// No description provided for @errorLogNone.
  ///
  /// In en, this message translates to:
  /// **'No errors recorded'**
  String get errorLogNone;

  /// No description provided for @errorLogCount.
  ///
  /// In en, this message translates to:
  /// **'Errors recorded: {count}'**
  String errorLogCount(String count);

  /// No description provided for @errorLogShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the share menu.'**
  String get errorLogShareFailed;

  /// No description provided for @startupFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Souqi could not open its data'**
  String get startupFailedTitle;

  /// No description provided for @startupFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Your data has not been deleted: it is still on this phone. Close the app completely and open it again, or tap Try again. If this keeps happening, send the error log to the developer.'**
  String get startupFailedBody;

  /// No description provided for @startupFailedNewerData.
  ///
  /// In en, this message translates to:
  /// **'This data was saved by a newer version of Souqi than the one installed. Install the latest version of the app. Your data is still on this phone.'**
  String get startupFailedNewerData;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// No description provided for @loadErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'This page could not be loaded. Go back and open it again. If it keeps happening, send the error log from Settings → About Souqi.'**
  String get loadErrorMessage;

  /// No description provided for @saleSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The sale could not be saved. Nothing was recorded and the cart is as it was. Try again; if it keeps happening, send the error log from Settings → About Souqi.'**
  String get saleSaveFailed;

  /// No description provided for @saveFailedGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not be saved. Nothing was recorded. Try again.'**
  String get saveFailedGeneric;

  /// No description provided for @errorSeeLog.
  ///
  /// In en, this message translates to:
  /// **'the details are in the error log (Settings → About Souqi)'**
  String get errorSeeLog;

  /// No description provided for @currencyDecimalsLocked.
  ///
  /// In en, this message translates to:
  /// **'The decimal places cannot be changed: this currency already has prices, invoices or debts stored in it, and every one of those amounts would be read differently.'**
  String get currencyDecimalsLocked;

  /// No description provided for @retentionConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete old invoices?'**
  String get retentionConfirmTitle;

  /// No description provided for @retentionConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 invoice} other{{count} invoices}} older than {nDays, plural, =1{1 day} other{{days} days}} will be deleted now, and older invoices will be deleted every day from now on. This cannot be undone. Products, invoice numbering and sold card codes are kept.'**
  String retentionConfirmMessage(
    int nCount,
    int nDays,
    String count,
    String days,
  );

  /// No description provided for @rateSuspicious.
  ///
  /// In en, this message translates to:
  /// **'{entered} is very different from the current rate ({current}). A comma or a dot is read as a decimal point: type 13500, not 13,500. If {entered} is right, tap Save again.'**
  String rateSuspicious(String entered, String current);

  /// No description provided for @invoiceVoidMark.
  ///
  /// In en, this message translates to:
  /// **'VOID'**
  String get invoiceVoidMark;

  /// No description provided for @invoiceVoidedOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Voided on'**
  String get invoiceVoidedOnLabel;

  /// No description provided for @invoiceVoidedOn.
  ///
  /// In en, this message translates to:
  /// **'Voided on {date}'**
  String invoiceVoidedOn(String date);

  /// No description provided for @invoiceVoidedSnack.
  ///
  /// In en, this message translates to:
  /// **'Invoice voided'**
  String get invoiceVoidedSnack;

  /// No description provided for @voidInvoice.
  ///
  /// In en, this message translates to:
  /// **'Void invoice'**
  String get voidInvoice;

  /// No description provided for @voidInvoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Void invoice {no}?'**
  String voidInvoiceTitle(String no);

  /// No description provided for @voidReasonQuestion.
  ///
  /// In en, this message translates to:
  /// **'Why is it being voided?'**
  String get voidReasonQuestion;

  /// No description provided for @voidReasonWrongItems.
  ///
  /// In en, this message translates to:
  /// **'Wrong items'**
  String get voidReasonWrongItems;

  /// No description provided for @voidReasonWrongPrice.
  ///
  /// In en, this message translates to:
  /// **'Wrong price'**
  String get voidReasonWrongPrice;

  /// No description provided for @voidReasonCustomerCancelled.
  ///
  /// In en, this message translates to:
  /// **'Customer cancelled'**
  String get voidReasonCustomerCancelled;

  /// No description provided for @voidReasonDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get voidReasonDuplicate;

  /// No description provided for @voidReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get voidReasonOther;

  /// No description provided for @voidCodesQuestion.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Its card code} other{Its {count} card codes}}'**
  String voidCodesQuestion(int count);

  /// No description provided for @voidCodesVoid.
  ///
  /// In en, this message translates to:
  /// **'Void the codes'**
  String get voidCodesVoid;

  /// No description provided for @voidCodesToStock.
  ///
  /// In en, this message translates to:
  /// **'Return them to stock'**
  String get voidCodesToStock;

  /// No description provided for @voidCodesVoidHint.
  ///
  /// In en, this message translates to:
  /// **'For cards that were printed or handed over: they can never be sold again.'**
  String get voidCodesVoidHint;

  /// No description provided for @voidCodesToStockHint.
  ///
  /// In en, this message translates to:
  /// **'Only if the customer never received them: they go back on sale.'**
  String get voidCodesToStockHint;

  /// No description provided for @voidConfirmIntro.
  ///
  /// In en, this message translates to:
  /// **'This is what will happen:'**
  String get voidConfirmIntro;

  /// No description provided for @voidEffectKept.
  ///
  /// In en, this message translates to:
  /// **'The invoice stays in the archive, marked VOID. Its number is never used again.'**
  String get voidEffectKept;

  /// No description provided for @voidEffectDebt.
  ///
  /// In en, this message translates to:
  /// **'The debt of {amount} is reversed on the account of {customer}.'**
  String voidEffectDebt(String amount, String customer);

  /// No description provided for @voidEffectCredit.
  ///
  /// In en, this message translates to:
  /// **'{amount} taken from the customer\'s credit balance is given back to it.'**
  String voidEffectCredit(String amount);

  /// No description provided for @voidEffectCash.
  ///
  /// In en, this message translates to:
  /// **'Give {amount} back to the customer.'**
  String voidEffectCash(String amount);

  /// No description provided for @voidEffectCodesVoid.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card code is voided.} other{{count} card codes are voided.}}'**
  String voidEffectCodesVoid(int count);

  /// No description provided for @voidEffectCodesStock.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card code goes back to stock.} other{{count} card codes go back to stock.}}'**
  String voidEffectCodesStock(int count);

  /// No description provided for @voidEffectRenewal.
  ///
  /// In en, this message translates to:
  /// **'Account {account}: the renewal is undone. It is due again on {date}.'**
  String voidEffectRenewal(String account, String date);

  /// No description provided for @voidEffectRenewalNone.
  ///
  /// In en, this message translates to:
  /// **'Account {account}: the renewal is undone. It has no due date again.'**
  String voidEffectRenewalNone(String account);

  /// No description provided for @voidEffectRenewalKept.
  ///
  /// In en, this message translates to:
  /// **'Account {account}: a later renewal is in force, so its dates stay as they are.'**
  String voidEffectRenewalKept(String account);

  /// No description provided for @voidAlready.
  ///
  /// In en, this message translates to:
  /// **'This invoice is already void.'**
  String get voidAlready;

  /// No description provided for @voidHasReturns.
  ///
  /// In en, this message translates to:
  /// **'This invoice has returns. Return what is left of it instead of voiding it.'**
  String get voidHasReturns;

  /// No description provided for @voidTooOld.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{This invoice is more than 1 day old} other{This invoice is more than {days} days old}} and can no longer be voided. The limit is in Settings → Archive.'**
  String voidTooOld(int days);

  /// No description provided for @pinReasonVoid.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to void an invoice.'**
  String get pinReasonVoid;

  /// No description provided for @pinReasonReturn.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to save a return.'**
  String get pinReasonReturn;

  /// No description provided for @pinReasonVoidAge.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to change the age limit for voiding invoices.'**
  String get pinReasonVoidAge;

  /// No description provided for @pinReasonAdminAccess.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to open settings, the archive and statistics.'**
  String get pinReasonAdminAccess;

  /// No description provided for @settingVoidAge.
  ///
  /// In en, this message translates to:
  /// **'Voiding invoices'**
  String get settingVoidAge;

  /// No description provided for @settingVoidAgeHint.
  ///
  /// In en, this message translates to:
  /// **'An invoice can be voided while it is no older than this. Returns have no limit.'**
  String get settingVoidAgeHint;

  /// No description provided for @voidAgeNoLimit.
  ///
  /// In en, this message translates to:
  /// **'No limit'**
  String get voidAgeNoLimit;

  /// No description provided for @returnTitle.
  ///
  /// In en, this message translates to:
  /// **'Return'**
  String get returnTitle;

  /// No description provided for @returnsTitle.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get returnsTitle;

  /// No description provided for @returnNoLabel.
  ///
  /// In en, this message translates to:
  /// **'Return no. {no}'**
  String returnNoLabel(String no);

  /// No description provided for @returnFromInvoice.
  ///
  /// In en, this message translates to:
  /// **'From invoice {no}'**
  String returnFromInvoice(String no);

  /// No description provided for @returnItems.
  ///
  /// In en, this message translates to:
  /// **'Return items'**
  String get returnItems;

  /// No description provided for @returnItemsTitle.
  ///
  /// In en, this message translates to:
  /// **'Return items'**
  String get returnItemsTitle;

  /// No description provided for @returnItemsHint.
  ///
  /// In en, this message translates to:
  /// **'Invoice no. {no} — tap a line and type how much comes back.'**
  String returnItemsHint(String no);

  /// No description provided for @returnNothingLeft.
  ///
  /// In en, this message translates to:
  /// **'Everything on this invoice was already returned.'**
  String get returnNothingLeft;

  /// No description provided for @returnAll.
  ///
  /// In en, this message translates to:
  /// **'Return all'**
  String get returnAll;

  /// No description provided for @returnLineLeft.
  ///
  /// In en, this message translates to:
  /// **'Sold {sold} · Returnable {left}'**
  String returnLineLeft(String sold, String left);

  /// No description provided for @returnLineDone.
  ///
  /// In en, this message translates to:
  /// **'Sold {sold} · fully returned'**
  String returnLineDone(String sold);

  /// No description provided for @returnRefundTotal.
  ///
  /// In en, this message translates to:
  /// **'Refund total'**
  String get returnRefundTotal;

  /// No description provided for @returnRefundMethod.
  ///
  /// In en, this message translates to:
  /// **'Refund method'**
  String get returnRefundMethod;

  /// No description provided for @refundMethodCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get refundMethodCash;

  /// No description provided for @refundMethodDebt.
  ///
  /// In en, this message translates to:
  /// **'Off the customer\'s debt'**
  String get refundMethodDebt;

  /// No description provided for @refundMethodCredit.
  ///
  /// In en, this message translates to:
  /// **'Customer credit'**
  String get refundMethodCredit;

  /// No description provided for @refundCashBack.
  ///
  /// In en, this message translates to:
  /// **'Back in cash'**
  String get refundCashBack;

  /// No description provided for @returnReasonOptional.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get returnReasonOptional;

  /// No description provided for @returnConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm the return'**
  String get returnConfirmTitle;

  /// No description provided for @returnConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Save return'**
  String get returnConfirmAction;

  /// No description provided for @returnChanged.
  ///
  /// In en, this message translates to:
  /// **'This invoice changed in the meantime. Check the quantities again.'**
  String get returnChanged;

  /// No description provided for @returnNotFound.
  ///
  /// In en, this message translates to:
  /// **'This return no longer exists.'**
  String get returnNotFound;

  /// No description provided for @viewReturn.
  ///
  /// In en, this message translates to:
  /// **'Return document'**
  String get viewReturn;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @deleteInvoiceHasReturns.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Its return document is deleted with it.} other{Its {count} return documents are deleted with it.}}'**
  String deleteInvoiceHasReturns(int count);

  /// No description provided for @archiveStatusAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get archiveStatusAll;

  /// No description provided for @archiveStatusVoided.
  ///
  /// In en, this message translates to:
  /// **'Voided'**
  String get archiveStatusVoided;

  /// No description provided for @archiveHasReturns.
  ///
  /// In en, this message translates to:
  /// **'Has returns'**
  String get archiveHasReturns;

  /// No description provided for @archiveNoReturns.
  ///
  /// In en, this message translates to:
  /// **'No returns in this period.'**
  String get archiveNoReturns;

  /// No description provided for @archiveReturnsCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 return} other{{count} returns}} · {total} given back'**
  String archiveReturnsCount(int n, String count, String total);

  /// No description provided for @statsNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net sales'**
  String get statsNetSales;

  /// No description provided for @statsSalesBeforeReturns.
  ///
  /// In en, this message translates to:
  /// **'Sales before returns'**
  String get statsSalesBeforeReturns;

  /// No description provided for @statsReturnsCount.
  ///
  /// In en, this message translates to:
  /// **'Returns ({count})'**
  String statsReturnsCount(String count);

  /// No description provided for @auditInvoiceVoid.
  ///
  /// In en, this message translates to:
  /// **'Invoice voided'**
  String get auditInvoiceVoid;

  /// No description provided for @auditInvoiceReturn.
  ///
  /// In en, this message translates to:
  /// **'Return saved'**
  String get auditInvoiceReturn;

  /// No description provided for @auditVoidAgeLimit.
  ///
  /// In en, this message translates to:
  /// **'Void age limit changed'**
  String get auditVoidAgeLimit;

  /// No description provided for @auditAdminLockOn.
  ///
  /// In en, this message translates to:
  /// **'PIN for settings, archive and statistics turned on'**
  String get auditAdminLockOn;

  /// No description provided for @auditAdminLockOff.
  ///
  /// In en, this message translates to:
  /// **'PIN for settings, archive and statistics turned off'**
  String get auditAdminLockOff;

  /// No description provided for @adminRequirePinTitle.
  ///
  /// In en, this message translates to:
  /// **'PIN to open settings, archive and statistics'**
  String get adminRequirePinTitle;

  /// No description provided for @adminRequirePinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Ask for the PIN before these three open. Selling never asks.'**
  String get adminRequirePinSubtitle;

  /// No description provided for @adminLockedMessage.
  ///
  /// In en, this message translates to:
  /// **'This screen is protected by the PIN.'**
  String get adminLockedMessage;

  /// No description provided for @paymentQrSection.
  ///
  /// In en, this message translates to:
  /// **'Payment QR'**
  String get paymentQrSection;

  /// No description provided for @paymentQrSwitch.
  ///
  /// In en, this message translates to:
  /// **'Print a payment QR'**
  String get paymentQrSwitch;

  /// No description provided for @paymentQrSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'A QR code the customer scans to send you money: the code of your bank, wallet or payment app.'**
  String get paymentQrSwitchHint;

  /// No description provided for @paymentQrReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get paymentQrReplace;

  /// No description provided for @paymentQrRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get paymentQrRemove;

  /// No description provided for @paymentQrFromText.
  ///
  /// In en, this message translates to:
  /// **'Read from the image: printed as a clean, sharp code'**
  String get paymentQrFromText;

  /// No description provided for @paymentQrFromImage.
  ///
  /// In en, this message translates to:
  /// **'The image as it is: it may not scan'**
  String get paymentQrFromImage;

  /// No description provided for @paymentQrTooDense.
  ///
  /// In en, this message translates to:
  /// **'This code holds a lot of text: on this paper its squares come out very small and it may not scan.'**
  String get paymentQrTooDense;

  /// No description provided for @paymentQrSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Where is the QR code?'**
  String get paymentQrSourceTitle;

  /// No description provided for @paymentQrSourceGallery.
  ///
  /// In en, this message translates to:
  /// **'Photo gallery'**
  String get paymentQrSourceGallery;

  /// No description provided for @paymentQrSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get paymentQrSourceFile;

  /// No description provided for @paymentQrSourceCamera.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get paymentQrSourceCamera;

  /// No description provided for @paymentQrConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Use this payment code?'**
  String get paymentQrConfirmTitle;

  /// No description provided for @paymentQrConfirmHint.
  ///
  /// In en, this message translates to:
  /// **'This is how it will be printed. The code says:'**
  String get paymentQrConfirmHint;

  /// No description provided for @paymentQrUse.
  ///
  /// In en, this message translates to:
  /// **'Use this code'**
  String get paymentQrUse;

  /// No description provided for @paymentQrNotReadTitle.
  ///
  /// In en, this message translates to:
  /// **'No QR code could be read'**
  String get paymentQrNotReadTitle;

  /// No description provided for @paymentQrNotReadBody.
  ///
  /// In en, this message translates to:
  /// **'No QR code could be read from this image. Try a sharper picture with the whole code in it, or use the image as it is.'**
  String get paymentQrNotReadBody;

  /// No description provided for @paymentQrUseImage.
  ///
  /// In en, this message translates to:
  /// **'Use the image as is'**
  String get paymentQrUseImage;

  /// No description provided for @paymentQrUseImageWarning.
  ///
  /// In en, this message translates to:
  /// **'It will be printed in plain black and white and may not scan. Test it with a phone before relying on it.'**
  String get paymentQrUseImageWarning;

  /// No description provided for @paymentQrChooseAnother.
  ///
  /// In en, this message translates to:
  /// **'Choose another'**
  String get paymentQrChooseAnother;

  /// No description provided for @paymentQrNotAnImage.
  ///
  /// In en, this message translates to:
  /// **'This file is not an image.'**
  String get paymentQrNotAnImage;

  /// No description provided for @paymentQrPickError.
  ///
  /// In en, this message translates to:
  /// **'The image could not be opened.'**
  String get paymentQrPickError;

  /// No description provided for @paymentQrCaptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Line above the code'**
  String get paymentQrCaptionLabel;

  /// No description provided for @paymentQrNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Line under the code'**
  String get paymentQrNoteLabel;

  /// No description provided for @paymentQrNoteHint.
  ///
  /// In en, this message translates to:
  /// **'For example the bank name or the account holder'**
  String get paymentQrNoteHint;

  /// No description provided for @paymentQrDefaultCaption.
  ///
  /// In en, this message translates to:
  /// **'Scan to pay'**
  String get paymentQrDefaultCaption;

  /// No description provided for @paymentQrTextNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get paymentQrTextNone;

  /// No description provided for @paymentQrWhenLabel.
  ///
  /// In en, this message translates to:
  /// **'Where it appears'**
  String get paymentQrWhenLabel;

  /// No description provided for @paymentQrWhenAlways.
  ///
  /// In en, this message translates to:
  /// **'On every invoice'**
  String get paymentQrWhenAlways;

  /// No description provided for @paymentQrWhenUnpaid.
  ///
  /// In en, this message translates to:
  /// **'Only when something is left to pay (credit / partial)'**
  String get paymentQrWhenUnpaid;

  /// No description provided for @paymentQrOnReceipts.
  ///
  /// In en, this message translates to:
  /// **'Also on payment receipts'**
  String get paymentQrOnReceipts;

  /// No description provided for @paymentQrOnStatements.
  ///
  /// In en, this message translates to:
  /// **'Also on account statements'**
  String get paymentQrOnStatements;

  /// No description provided for @pinReasonPaymentQr.
  ///
  /// In en, this message translates to:
  /// **'Changing the payment QR'**
  String get pinReasonPaymentQr;

  /// No description provided for @paymentQrImageKind.
  ///
  /// In en, this message translates to:
  /// **'image'**
  String get paymentQrImageKind;

  /// No description provided for @auditPaymentQrSet.
  ///
  /// In en, this message translates to:
  /// **'Payment QR set'**
  String get auditPaymentQrSet;

  /// No description provided for @auditPaymentQrRemove.
  ///
  /// In en, this message translates to:
  /// **'Payment QR removed'**
  String get auditPaymentQrRemove;

  /// No description provided for @auditPaymentQrOn.
  ///
  /// In en, this message translates to:
  /// **'Payment QR turned on'**
  String get auditPaymentQrOn;

  /// No description provided for @auditPaymentQrOff.
  ///
  /// In en, this message translates to:
  /// **'Payment QR turned off'**
  String get auditPaymentQrOff;

  /// No description provided for @auditPaymentQrText.
  ///
  /// In en, this message translates to:
  /// **'Payment QR text changed'**
  String get auditPaymentQrText;

  /// No description provided for @contactsSection.
  ///
  /// In en, this message translates to:
  /// **'Contact numbers'**
  String get contactsSection;

  /// No description provided for @contactsSwitch.
  ///
  /// In en, this message translates to:
  /// **'Print contact numbers'**
  String get contactsSwitch;

  /// No description provided for @contactsHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 3 names with a phone number, one line each.'**
  String get contactsHint;

  /// No description provided for @contactsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No numbers yet.'**
  String get contactsEmpty;

  /// No description provided for @contactsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a number'**
  String get contactsAdd;

  /// No description provided for @contactsMax.
  ///
  /// In en, this message translates to:
  /// **'3 numbers at most.'**
  String get contactsMax;

  /// No description provided for @contactsPositionLabel.
  ///
  /// In en, this message translates to:
  /// **'Where they are printed'**
  String get contactsPositionLabel;

  /// No description provided for @contactsPositionHeader.
  ///
  /// In en, this message translates to:
  /// **'Under the header'**
  String get contactsPositionHeader;

  /// No description provided for @contactsPositionFooter.
  ///
  /// In en, this message translates to:
  /// **'Above the footer'**
  String get contactsPositionFooter;

  /// No description provided for @contactMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get contactMoveUp;

  /// No description provided for @contactMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get contactMoveDown;

  /// No description provided for @contactAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a contact number'**
  String get contactAddTitle;

  /// No description provided for @contactEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit the contact number'**
  String get contactEditTitle;

  /// No description provided for @contactNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get contactNameLabel;

  /// No description provided for @contactPhoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get contactPhoneLabel;

  /// No description provided for @contactPhoneInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a phone number'**
  String get contactPhoneInvalid;

  /// No description provided for @pendingItemInSale.
  ///
  /// In en, this message translates to:
  /// **'New item in this sale'**
  String get pendingItemInSale;

  /// No description provided for @productNameTaken.
  ///
  /// In en, this message translates to:
  /// **'A product with this name already exists: «{name}»'**
  String productNameTaken(String name);

  /// No description provided for @mergeDuplicatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge duplicates'**
  String get mergeDuplicatesTitle;

  /// No description provided for @mergeDuplicatesHint.
  ///
  /// In en, this message translates to:
  /// **'Products whose names are the same once spelling is ignored (أ/ا, ة/ه, ى/ي, a leading ال; ş/s, ç/c, ğ/g, ı/i, ö/o, ü/u). Pick the one to keep in each group: it takes the others\' barcode, code, star and customer packages, and the others are deactivated. Past invoices stay exactly as they are.'**
  String get mergeDuplicatesHint;

  /// No description provided for @mergeDuplicatesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No duplicate products.'**
  String get mergeDuplicatesEmpty;

  /// No description provided for @mergeKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get mergeKeep;

  /// No description provided for @mergeAction.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get mergeAction;

  /// No description provided for @mergeTimesSold.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{Never sold} other{Sold {count}×}}'**
  String mergeTimesSold(int n, String count);

  /// No description provided for @mergeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge into «{name}»?'**
  String mergeConfirmTitle(String name);

  /// No description provided for @mergeConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'The other products of this group are deactivated. Their barcode, code, star and customer packages move to «{name}» where it has none. Past invoices are not changed.'**
  String mergeConfirmMessage(String name);

  /// No description provided for @mergeDone.
  ///
  /// In en, this message translates to:
  /// **'Merged into «{name}»'**
  String mergeDone(String name);

  /// No description provided for @mergeBlockedStock.
  ///
  /// In en, this message translates to:
  /// **'«{name}» still has {n, plural, =1{1 card} other{{count} cards}} in stock. Keep that one, or sell its cards first. Nothing was merged.'**
  String mergeBlockedStock(int n, String name, String count);

  /// No description provided for @mergeFailed.
  ///
  /// In en, this message translates to:
  /// **'The products could not be merged. Nothing was changed.'**
  String get mergeFailed;

  /// No description provided for @pinReasonMergeProducts.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to merge duplicate products.'**
  String get pinReasonMergeProducts;

  /// No description provided for @auditProductMerge.
  ///
  /// In en, this message translates to:
  /// **'Duplicate products merged'**
  String get auditProductMerge;

  /// No description provided for @scanBarcodeFrameHint.
  ///
  /// In en, this message translates to:
  /// **'Hold the barcode inside the frame and keep still. Tap the picture to focus; turn on the light if it is dark.'**
  String get scanBarcodeFrameHint;

  /// No description provided for @scanTorchOn.
  ///
  /// In en, this message translates to:
  /// **'Turn the light on'**
  String get scanTorchOn;

  /// No description provided for @scanTorchOff.
  ///
  /// In en, this message translates to:
  /// **'Turn the light off'**
  String get scanTorchOff;

  /// No description provided for @barcodeUnknownTitle.
  ///
  /// In en, this message translates to:
  /// **'Unknown barcode'**
  String get barcodeUnknownTitle;

  /// No description provided for @barcodeUnknownHint.
  ///
  /// In en, this message translates to:
  /// **'No product has this barcode yet. Compare it with the digits under the bars, then name the new product or link the code to a product you already have.'**
  String get barcodeUnknownHint;

  /// No description provided for @barcodeNewProductName.
  ///
  /// In en, this message translates to:
  /// **'Name of the new product'**
  String get barcodeNewProductName;

  /// No description provided for @barcodeLinkExisting.
  ///
  /// In en, this message translates to:
  /// **'Link to an existing product'**
  String get barcodeLinkExisting;

  /// No description provided for @barcodeNewProduct.
  ///
  /// In en, this message translates to:
  /// **'New product'**
  String get barcodeNewProduct;

  /// No description provided for @barcodeLinkPickTitle.
  ///
  /// In en, this message translates to:
  /// **'Which product has this barcode?'**
  String get barcodeLinkPickTitle;

  /// No description provided for @barcodeReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace the barcode?'**
  String get barcodeReplaceTitle;

  /// No description provided for @barcodeReplaceMessage.
  ///
  /// In en, this message translates to:
  /// **'“{name}” already has the barcode {oldCode}. A product can have only one barcode, so keeping both is not possible.\n\nReplace it with {newCode}?'**
  String barcodeReplaceMessage(String name, String oldCode, String newCode);

  /// No description provided for @barcodeReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get barcodeReplace;

  /// No description provided for @barcodeBelongsTo.
  ///
  /// In en, this message translates to:
  /// **'The barcode {code} already belongs to “{name}”.'**
  String barcodeBelongsTo(String code, String name);

  /// No description provided for @productPickerHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or code'**
  String get productPickerHint;

  /// No description provided for @productPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No product found'**
  String get productPickerEmpty;

  /// No description provided for @productPickerNoBarcode.
  ///
  /// In en, this message translates to:
  /// **'No barcode yet'**
  String get productPickerNoBarcode;

  /// No description provided for @productPickerBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode: {code}'**
  String productPickerBarcode(String code);

  /// No description provided for @newItemSavedWithBarcode.
  ///
  /// In en, this message translates to:
  /// **'Saved as a product with this barcode'**
  String get newItemSavedWithBarcode;

  /// No description provided for @printerBusyRetrying.
  ///
  /// In en, this message translates to:
  /// **'The printer is busy with another device — retrying…'**
  String get printerBusyRetrying;

  /// No description provided for @printCancelled.
  ///
  /// In en, this message translates to:
  /// **'Printing cancelled.'**
  String get printCancelled;

  /// No description provided for @keepPrinterConnectedLabel.
  ///
  /// In en, this message translates to:
  /// **'Keep printer connected (single phone only)'**
  String get keepPrinterConnectedLabel;

  /// No description provided for @keepPrinterConnectedHint.
  ///
  /// In en, this message translates to:
  /// **'Saves about a second per print. Leave it off if more than one phone prints on this printer: while one phone holds the connection, the others cannot print.'**
  String get keepPrinterConnectedHint;

  /// No description provided for @licenseFeaturePriceLevels.
  ///
  /// In en, this message translates to:
  /// **'Price levels (wholesale)'**
  String get licenseFeaturePriceLevels;

  /// No description provided for @licenseFeaturePackages.
  ///
  /// In en, this message translates to:
  /// **'Packages (carton, pack…)'**
  String get licenseFeaturePackages;

  /// No description provided for @licenseFeatureA4.
  ///
  /// In en, this message translates to:
  /// **'A4 documents'**
  String get licenseFeatureA4;

  /// No description provided for @shopTypeWholesale.
  ///
  /// In en, this message translates to:
  /// **'Wholesale'**
  String get shopTypeWholesale;

  /// No description provided for @wholesaleSection.
  ///
  /// In en, this message translates to:
  /// **'Wholesale'**
  String get wholesaleSection;

  /// No description provided for @wholesaleSwitchPriceLevels.
  ///
  /// In en, this message translates to:
  /// **'Price levels'**
  String get wholesaleSwitchPriceLevels;

  /// No description provided for @wholesaleSwitchPriceLevelsHint.
  ///
  /// In en, this message translates to:
  /// **'Retail, wholesale, distributor: a price for each, a default level for each customer, and special prices.'**
  String get wholesaleSwitchPriceLevelsHint;

  /// No description provided for @wholesaleSwitchPackages.
  ///
  /// In en, this message translates to:
  /// **'Packages'**
  String get wholesaleSwitchPackages;

  /// No description provided for @wholesaleSwitchPackagesHint.
  ///
  /// In en, this message translates to:
  /// **'Sell by carton or pack as well as by piece, each with its own barcode and price.'**
  String get wholesaleSwitchPackagesHint;

  /// No description provided for @wholesaleSwitchA4.
  ///
  /// In en, this message translates to:
  /// **'A4 documents'**
  String get wholesaleSwitchA4;

  /// No description provided for @wholesaleSwitchA4Hint.
  ///
  /// In en, this message translates to:
  /// **'Invoices, returns, receipts and account statements as A4 pages (PDF).'**
  String get wholesaleSwitchA4Hint;

  /// No description provided for @wholesaleLevelsSettings.
  ///
  /// In en, this message translates to:
  /// **'Price level settings'**
  String get wholesaleLevelsSettings;

  /// No description provided for @customerLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'Price level'**
  String get customerLevelLabel;

  /// No description provided for @customerLevelNotInUse.
  ///
  /// In en, this message translates to:
  /// **'{name} (not in use)'**
  String customerLevelNotInUse(String name);

  /// No description provided for @customerLevelLine.
  ///
  /// In en, this message translates to:
  /// **'Price level: {name}'**
  String customerLevelLine(String name);

  /// No description provided for @customerAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get customerAddressLabel;

  /// No description provided for @customerAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Printed on A4 documents'**
  String get customerAddressHint;

  /// No description provided for @specialPricesTitle.
  ///
  /// In en, this message translates to:
  /// **'Special prices'**
  String get specialPricesTitle;

  /// No description provided for @specialPricesNone.
  ///
  /// In en, this message translates to:
  /// **'No special prices'**
  String get specialPricesNone;

  /// No description provided for @specialPricesCount.
  ///
  /// In en, this message translates to:
  /// **'Products with a special price: {count}'**
  String specialPricesCount(String count);

  /// No description provided for @specialPricesPrecedence.
  ///
  /// In en, this message translates to:
  /// **'The special price comes first, then the customer\'s price level, then {retail}.'**
  String specialPricesPrecedence(String retail);

  /// No description provided for @specialPricesEmpty.
  ///
  /// In en, this message translates to:
  /// **'This customer has no special prices. Add one for a product they buy at an agreed price.'**
  String get specialPricesEmpty;

  /// No description provided for @specialPriceAdd.
  ///
  /// In en, this message translates to:
  /// **'Add special price'**
  String get specialPriceAdd;

  /// No description provided for @specialPricePickProduct.
  ///
  /// In en, this message translates to:
  /// **'Choose a product'**
  String get specialPricePickProduct;

  /// No description provided for @specialPriceDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Special price'**
  String get specialPriceDialogTitle;

  /// No description provided for @specialPriceUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit or package'**
  String get specialPriceUnitLabel;

  /// No description provided for @specialPriceBaseUnit.
  ///
  /// In en, this message translates to:
  /// **'Base unit'**
  String get specialPriceBaseUnit;

  /// No description provided for @specialPriceRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove special price'**
  String get specialPriceRemove;

  /// No description provided for @specialPriceRemoveMessage.
  ///
  /// In en, this message translates to:
  /// **'Remove the special price of «{name}» for this customer? They pay the price of their level again.'**
  String specialPriceRemoveMessage(String name);

  /// No description provided for @specialPricePinReason.
  ///
  /// In en, this message translates to:
  /// **'Changing a customer\'s special prices'**
  String get specialPricePinReason;

  /// No description provided for @specialPriceAuditSet.
  ///
  /// In en, this message translates to:
  /// **'Special price set'**
  String get specialPriceAuditSet;

  /// No description provided for @specialPriceAuditRemove.
  ///
  /// In en, this message translates to:
  /// **'Special price removed'**
  String get specialPriceAuditRemove;

  /// No description provided for @a4InvoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Invoice'**
  String get a4InvoiceTitle;

  /// No description provided for @a4ColNo.
  ///
  /// In en, this message translates to:
  /// **'#'**
  String get a4ColNo;

  /// No description provided for @a4ColItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get a4ColItem;

  /// No description provided for @a4ColUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get a4ColUnit;

  /// No description provided for @a4ColQty.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get a4ColQty;

  /// No description provided for @a4ColUnitPrice.
  ///
  /// In en, this message translates to:
  /// **'Unit price'**
  String get a4ColUnitPrice;

  /// No description provided for @a4ColTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get a4ColTotal;

  /// No description provided for @a4ColRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund'**
  String get a4ColRefund;

  /// No description provided for @a4ColDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get a4ColDescription;

  /// No description provided for @a4AddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get a4AddressLabel;

  /// No description provided for @a4PriceLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'Price level'**
  String get a4PriceLevelLabel;

  /// No description provided for @a4PeriodLabel.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get a4PeriodLabel;

  /// No description provided for @a4PrintedOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Printed on'**
  String get a4PrintedOnLabel;

  /// No description provided for @a4CardCodesTitle.
  ///
  /// In en, this message translates to:
  /// **'Card codes'**
  String get a4CardCodesTitle;

  /// No description provided for @a4ReceivedBy.
  ///
  /// In en, this message translates to:
  /// **'Received by'**
  String get a4ReceivedBy;

  /// No description provided for @a4Seller.
  ///
  /// In en, this message translates to:
  /// **'Seller'**
  String get a4Seller;

  /// No description provided for @a4Print.
  ///
  /// In en, this message translates to:
  /// **'Print (A4)'**
  String get a4Print;

  /// No description provided for @a4PrintUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This phone has no print service. Share or save the PDF instead.'**
  String get a4PrintUnavailable;

  /// No description provided for @a4OutputNotice.
  ///
  /// In en, this message translates to:
  /// **'Goes out as an A4 page (PDF): any WiFi or USB printer through the phone\'s print dialog. Below is the same content as a receipt strip.'**
  String get a4OutputNotice;

  /// No description provided for @a4SectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Document format'**
  String get a4SectionTitle;

  /// No description provided for @a4SectionHint.
  ///
  /// In en, this message translates to:
  /// **'Thermal: the receipt printer and the invoice picture, as always. A4: a PDF page for any WiFi or USB printer, through the phone\'s print dialog.'**
  String get a4SectionHint;

  /// No description provided for @docFormatThermal.
  ///
  /// In en, this message translates to:
  /// **'Thermal'**
  String get docFormatThermal;

  /// No description provided for @docFormatA4.
  ///
  /// In en, this message translates to:
  /// **'A4'**
  String get docFormatA4;

  /// No description provided for @docKindInvoice.
  ///
  /// In en, this message translates to:
  /// **'Invoices'**
  String get docKindInvoice;

  /// No description provided for @docKindReturn.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get docKindReturn;

  /// No description provided for @docKindReceipt.
  ///
  /// In en, this message translates to:
  /// **'Payment receipts'**
  String get docKindReceipt;

  /// No description provided for @docKindStatement.
  ///
  /// In en, this message translates to:
  /// **'Account statements'**
  String get docKindStatement;

  /// No description provided for @a4NotesSettingLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes on A4 invoices'**
  String get a4NotesSettingLabel;

  /// No description provided for @a4NotesSettingHint.
  ///
  /// In en, this message translates to:
  /// **'Printed under the totals of every A4 invoice: terms, bank details, return policy.'**
  String get a4NotesSettingHint;

  /// No description provided for @a4SignatureLinesLabel.
  ///
  /// In en, this message translates to:
  /// **'Signature lines'**
  String get a4SignatureLinesLabel;

  /// No description provided for @a4SignatureLinesHint.
  ///
  /// In en, this message translates to:
  /// **'“Received by” and “Seller” at the end of A4 documents'**
  String get a4SignatureLinesHint;

  /// No description provided for @a4SamplePrint.
  ///
  /// In en, this message translates to:
  /// **'Print an A4 sample'**
  String get a4SamplePrint;

  /// No description provided for @showPriceLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'Show the price level'**
  String get showPriceLevelLabel;

  /// No description provided for @newItemAlsoRetail.
  ///
  /// In en, this message translates to:
  /// **'Price is for «{level}». Also set it as the «{retail}» price'**
  String newItemAlsoRetail(String level, String retail);

  /// No description provided for @salePriceLevel.
  ///
  /// In en, this message translates to:
  /// **'Price level'**
  String get salePriceLevel;

  /// No description provided for @cartManualPrice.
  ///
  /// In en, this message translates to:
  /// **'Manual price'**
  String get cartManualPrice;

  /// No description provided for @cartSpecialPrice.
  ///
  /// In en, this message translates to:
  /// **'Special price'**
  String get cartSpecialPrice;

  /// No description provided for @invoicePriceLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'Price level'**
  String get invoicePriceLevelLabel;

  /// No description provided for @priceLevelsTitle.
  ///
  /// In en, this message translates to:
  /// **'Price levels'**
  String get priceLevelsTitle;

  /// No description provided for @priceLevelsIntro.
  ///
  /// In en, this message translates to:
  /// **'A product can have a price at each level. {retail} is the price every product has; a product with no price at another level sells at the {retail} price, or at that level\'s rule.'**
  String priceLevelsIntro(String retail);

  /// No description provided for @priceLevelEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Price level'**
  String get priceLevelEditTitle;

  /// No description provided for @priceLevelNameAr.
  ///
  /// In en, this message translates to:
  /// **'Name in Arabic'**
  String get priceLevelNameAr;

  /// No description provided for @priceLevelNameEn.
  ///
  /// In en, this message translates to:
  /// **'Name in English'**
  String get priceLevelNameEn;

  /// No description provided for @priceLevelAlwaysOn.
  ///
  /// In en, this message translates to:
  /// **'Always on: the price every product has'**
  String get priceLevelAlwaysOn;

  /// No description provided for @priceLevelRuleLabel.
  ///
  /// In en, this message translates to:
  /// **'A product with no price at this level sells at'**
  String get priceLevelRuleLabel;

  /// No description provided for @priceLevelRuleSame.
  ///
  /// In en, this message translates to:
  /// **'{retail} price'**
  String priceLevelRuleSame(String retail);

  /// No description provided for @priceLevelRuleLower.
  ///
  /// In en, this message translates to:
  /// **'{retail} − %'**
  String priceLevelRuleLower(String retail);

  /// No description provided for @priceLevelRuleHigher.
  ///
  /// In en, this message translates to:
  /// **'{retail} + %'**
  String priceLevelRuleHigher(String retail);

  /// No description provided for @priceLevelRulePercent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get priceLevelRulePercent;

  /// No description provided for @priceLevelRuleSummary.
  ///
  /// In en, this message translates to:
  /// **'No own price: {rule}'**
  String priceLevelRuleSummary(String rule);

  /// No description provided for @priceLevelPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to change the price levels.'**
  String get priceLevelPinReason;

  /// No description provided for @priceLevelAuditChange.
  ///
  /// In en, this message translates to:
  /// **'Price level changed'**
  String get priceLevelAuditChange;

  /// No description provided for @priceLevelRoundingLabel.
  ///
  /// In en, this message translates to:
  /// **'Round calculated prices'**
  String get priceLevelRoundingLabel;

  /// No description provided for @priceLevelRoundingHint.
  ///
  /// In en, this message translates to:
  /// **'For the prices the app works out itself: a price level\'s rule, and a package priced as unit price × quantity.'**
  String get priceLevelRoundingHint;

  /// No description provided for @priceLevelPricesTitle.
  ///
  /// In en, this message translates to:
  /// **'Prices by level'**
  String get priceLevelPricesTitle;

  /// No description provided for @priceLevelPriceLabel.
  ///
  /// In en, this message translates to:
  /// **'{level} price'**
  String priceLevelPriceLabel(String level);

  /// No description provided for @priceLevelEmptyFallback.
  ///
  /// In en, this message translates to:
  /// **'Empty = {price}'**
  String priceLevelEmptyFallback(String price);

  /// No description provided for @packagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Packages'**
  String get packagesTitle;

  /// No description provided for @packagesHint.
  ///
  /// In en, this message translates to:
  /// **'Sell the same product by the carton, the pack or the box — each with its own barcode and price.'**
  String get packagesHint;

  /// No description provided for @packageAdd.
  ///
  /// In en, this message translates to:
  /// **'Add package'**
  String get packageAdd;

  /// No description provided for @packageEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Package'**
  String get packageEditTitle;

  /// No description provided for @packageNeedsUnit.
  ///
  /// In en, this message translates to:
  /// **'Choose the product\'s unit first: a package is counted in it.'**
  String get packageNeedsUnit;

  /// No description provided for @packageLimitReached.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{A product can have 1 package at most} other{A product can have up to {count} packages}}'**
  String packageLimitReached(int n, String count);

  /// No description provided for @packageUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Package (a unit: carton, pack, box)'**
  String get packageUnitLabel;

  /// No description provided for @packageUnitNew.
  ///
  /// In en, this message translates to:
  /// **'New unit'**
  String get packageUnitNew;

  /// No description provided for @packageUnitTaken.
  ///
  /// In en, this message translates to:
  /// **'This product already has a package of this unit'**
  String get packageUnitTaken;

  /// No description provided for @packageUnitIsBase.
  ///
  /// In en, this message translates to:
  /// **'One of the packages below is named after this unit'**
  String get packageUnitIsBase;

  /// No description provided for @packageFactorLabel.
  ///
  /// In en, this message translates to:
  /// **'How many {unit} in one'**
  String packageFactorLabel(String unit);

  /// No description provided for @packageFactorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a quantity above zero (3 decimals at most)'**
  String get packageFactorInvalid;

  /// No description provided for @packageBarcodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Package barcode (optional)'**
  String get packageBarcodeLabel;

  /// No description provided for @packageBarcodeTaken.
  ///
  /// In en, this message translates to:
  /// **'This barcode belongs to «{owner}»'**
  String packageBarcodeTaken(String owner);

  /// No description provided for @packageBarcodeSameProduct.
  ///
  /// In en, this message translates to:
  /// **'This barcode is already on this product or on another of its packages'**
  String get packageBarcodeSameProduct;

  /// No description provided for @packagePriceTitle.
  ///
  /// In en, this message translates to:
  /// **'Package price'**
  String get packagePriceTitle;

  /// No description provided for @packagePriceComputed.
  ///
  /// In en, this message translates to:
  /// **'Unit price × quantity'**
  String get packagePriceComputed;

  /// No description provided for @packagePriceOwn.
  ///
  /// In en, this message translates to:
  /// **'Its own price'**
  String get packagePriceOwn;

  /// No description provided for @packageRoundPrice.
  ///
  /// In en, this message translates to:
  /// **'Round the calculated price'**
  String get packageRoundPrice;

  /// No description provided for @packageRoundNoStep.
  ///
  /// In en, this message translates to:
  /// **'No rounding step is set for {code} (Currencies → edit the currency)'**
  String packageRoundNoStep(String code);

  /// No description provided for @packageExample.
  ///
  /// In en, this message translates to:
  /// **'{one} {unit} = {factor} {baseUnit}'**
  String packageExample(
    String one,
    String unit,
    String factor,
    String baseUnit,
  );

  /// No description provided for @packageExampleWithPrice.
  ///
  /// In en, this message translates to:
  /// **'{example} · price {price}'**
  String packageExampleWithPrice(String example, String price);

  /// No description provided for @packageMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get packageMoveUp;

  /// No description provided for @packageMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get packageMoveDown;

  /// No description provided for @packageRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove package'**
  String get packageRemove;

  /// No description provided for @bulkLevelTitle.
  ///
  /// In en, this message translates to:
  /// **'Which price'**
  String get bulkLevelTitle;

  /// No description provided for @bulkLevelHintRetailPackages.
  ///
  /// In en, this message translates to:
  /// **'Also changes the prices given to packages. A package priced as unit price × quantity follows its product.'**
  String get bulkLevelHintRetailPackages;

  /// No description provided for @bulkLevelHintOther.
  ///
  /// In en, this message translates to:
  /// **'Changes only the prices that were set for {level}. A product with no {level} price follows the {retail} price.'**
  String bulkLevelHintOther(String level, String retail);

  /// No description provided for @bulkLevelApply.
  ///
  /// In en, this message translates to:
  /// **'Apply to {n, plural, =1{1 price} other{{count} prices}}'**
  String bulkLevelApply(int n, String count);

  /// No description provided for @bulkLevelApplied.
  ///
  /// In en, this message translates to:
  /// **'New prices saved: {count}'**
  String bulkLevelApplied(String count);

  /// No description provided for @bulkLevelLast.
  ///
  /// In en, this message translates to:
  /// **'Price level: {level}'**
  String bulkLevelLast(String level);

  /// No description provided for @packagesRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove the packages?'**
  String get packagesRemoveTitle;

  /// No description provided for @packagesRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'This product has packages ({count}). A card / service is sold without packages: saving it as one removes them, with their barcodes and prices.'**
  String packagesRemoveBody(String count);

  /// No description provided for @packagesRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove and save'**
  String get packagesRemoveConfirm;

  /// Built-in title of a thermal receipt (printed by default on Turkish receipts only). Must never be 'Fatura'.
  ///
  /// In en, this message translates to:
  /// **'Information receipt'**
  String get docTitleThermalDefault;

  /// Built-in title of an A4 sales document (printed by default on Turkish documents only). Must never be 'Fatura'.
  ///
  /// In en, this message translates to:
  /// **'Sales document'**
  String get docTitleA4Default;

  /// Built-in legal footer line of a paper.
  ///
  /// In en, this message translates to:
  /// **'Information receipt — not a fiscal document'**
  String get legalFooterDefault;

  /// Built-in name of the sales tax.
  ///
  /// In en, this message translates to:
  /// **'VAT'**
  String get taxNameDefault;

  /// No description provided for @legalTaxOfficeLabel.
  ///
  /// In en, this message translates to:
  /// **'Tax office'**
  String get legalTaxOfficeLabel;

  /// Printed label of the shop's tax number.
  ///
  /// In en, this message translates to:
  /// **'Tax no.'**
  String get legalTaxNumberLabel;

  /// No description provided for @legalTaxNumberField.
  ///
  /// In en, this message translates to:
  /// **'Tax number'**
  String get legalTaxNumberField;

  /// No description provided for @legalMersisLabel.
  ///
  /// In en, this message translates to:
  /// **'MERSIS no.'**
  String get legalMersisLabel;

  /// No description provided for @legalTradeRegistryLabel.
  ///
  /// In en, this message translates to:
  /// **'Trade registry no.'**
  String get legalTradeRegistryLabel;

  /// No description provided for @legalAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get legalAddressLabel;

  /// A percentage: the sign comes first in Turkish.
  ///
  /// In en, this message translates to:
  /// **'{value}%'**
  String percentValue(String value);

  /// Invoice line: the amount the tax of one rate is worked out on.
  ///
  /// In en, this message translates to:
  /// **'Taxable {rate}'**
  String taxBaseLine(String rate);

  /// Invoice line: the tax of one rate, e.g. 'KDV %20'.
  ///
  /// In en, this message translates to:
  /// **'{name} {rate}'**
  String taxAmountLine(String name, String rate);

  /// No description provided for @taxTotalLine.
  ///
  /// In en, this message translates to:
  /// **'Total {name}'**
  String taxTotalLine(String name);

  /// No description provided for @legalSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Legal & tax'**
  String get legalSettingsTitle;

  /// No description provided for @legalSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Document titles, legal footer, tax identity, VAT'**
  String get legalSettingsSubtitle;

  /// No description provided for @legalNotOfficialNote.
  ///
  /// In en, this message translates to:
  /// **'Souqi documents are not official fiscal documents; check with your accountant.'**
  String get legalNotOfficialNote;

  /// No description provided for @legalTextsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Texts for invoices in'**
  String get legalTextsLanguage;

  /// No description provided for @legalTextsLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Each text below is kept separately for each invoice language.'**
  String get legalTextsLanguageHint;

  /// No description provided for @legalTitlesSection.
  ///
  /// In en, this message translates to:
  /// **'Document title'**
  String get legalTitlesSection;

  /// No description provided for @legalTitleThermal.
  ///
  /// In en, this message translates to:
  /// **'Thermal receipt'**
  String get legalTitleThermal;

  /// No description provided for @legalTitleA4.
  ///
  /// In en, this message translates to:
  /// **'A4 document'**
  String get legalTitleA4;

  /// No description provided for @legalTitlesHint.
  ///
  /// In en, this message translates to:
  /// **'Souqi does not issue official invoices (e-Fatura / e-Arşiv). Choose a title that does not say it does.'**
  String get legalTitlesHint;

  /// No description provided for @legalFooterSection.
  ///
  /// In en, this message translates to:
  /// **'Legal footer'**
  String get legalFooterSection;

  /// No description provided for @legalFooterSwitch.
  ///
  /// In en, this message translates to:
  /// **'Print the legal footer line'**
  String get legalFooterSwitch;

  /// No description provided for @legalFooterSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'On invoices and return documents. On by default for Turkish invoices.'**
  String get legalFooterSwitchHint;

  /// No description provided for @legalFooterText.
  ///
  /// In en, this message translates to:
  /// **'Footer text'**
  String get legalFooterText;

  /// No description provided for @legalFooterPinReason.
  ///
  /// In en, this message translates to:
  /// **'Change the legal footer'**
  String get legalFooterPinReason;

  /// No description provided for @legalIdentitySection.
  ///
  /// In en, this message translates to:
  /// **'Business identity'**
  String get legalIdentitySection;

  /// No description provided for @legalIdentityHint.
  ///
  /// In en, this message translates to:
  /// **'All optional. What you fill in is printed under the shop name.'**
  String get legalIdentityHint;

  /// No description provided for @legalTextNone.
  ///
  /// In en, this message translates to:
  /// **'Not printed'**
  String get legalTextNone;

  /// No description provided for @legalTextEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to print nothing.'**
  String get legalTextEmptyHint;

  /// One-time warning when a document title contains the word 'Fatura'.
  ///
  /// In en, this message translates to:
  /// **'Not an official invoice'**
  String get faturaWarningTitle;

  /// No description provided for @faturaWarningMessage.
  ///
  /// In en, this message translates to:
  /// **'Souqi does not issue official e-Fatura or e-Arşiv documents. A paper titled “Fatura” from this app is not an official invoice. Check with your accountant before using this title.'**
  String get faturaWarningMessage;

  /// No description provided for @faturaWarningOk.
  ///
  /// In en, this message translates to:
  /// **'I understand'**
  String get faturaWarningOk;

  /// No description provided for @auditLegalFooterChange.
  ///
  /// In en, this message translates to:
  /// **'Legal footer changed'**
  String get auditLegalFooterChange;

  /// No description provided for @taxSection.
  ///
  /// In en, this message translates to:
  /// **'Tax (VAT)'**
  String get taxSection;

  /// No description provided for @taxSwitch.
  ///
  /// In en, this message translates to:
  /// **'Show tax on invoices'**
  String get taxSwitch;

  /// No description provided for @taxSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'Each invoice shows the taxable amount and the tax per rate. Off: invoices print as before.'**
  String get taxSwitchHint;

  /// No description provided for @taxNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name of the tax on papers'**
  String get taxNameLabel;

  /// No description provided for @taxPricesInclude.
  ///
  /// In en, this message translates to:
  /// **'Prices include tax'**
  String get taxPricesInclude;

  /// No description provided for @taxPricesIncludeOn.
  ///
  /// In en, this message translates to:
  /// **'The price you enter is what the customer pays.'**
  String get taxPricesIncludeOn;

  /// No description provided for @taxPricesIncludeOff.
  ///
  /// In en, this message translates to:
  /// **'The tax is added on top of your prices.'**
  String get taxPricesIncludeOff;

  /// No description provided for @taxDefaultRate.
  ///
  /// In en, this message translates to:
  /// **'Default rate'**
  String get taxDefaultRate;

  /// No description provided for @taxDefaultRateHint.
  ///
  /// In en, this message translates to:
  /// **'For products without a rate of their own. A product\'s rate is set in its form.'**
  String get taxDefaultRateHint;

  /// No description provided for @taxRatesLabel.
  ///
  /// In en, this message translates to:
  /// **'Rates'**
  String get taxRatesLabel;

  /// No description provided for @taxRatesHint.
  ///
  /// In en, this message translates to:
  /// **'The rates a product can be given.'**
  String get taxRatesHint;

  /// No description provided for @taxAddRate.
  ///
  /// In en, this message translates to:
  /// **'Add rate'**
  String get taxAddRate;

  /// No description provided for @taxRateFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get taxRateFieldLabel;

  /// No description provided for @taxRateInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a rate between 0 and 100'**
  String get taxRateInvalid;

  /// No description provided for @productTaxRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Tax rate'**
  String get productTaxRateLabel;

  /// No description provided for @productTaxRateDefault.
  ///
  /// In en, this message translates to:
  /// **'Default ({rate})'**
  String productTaxRateDefault(String rate);

  /// No description provided for @productTaxRateHintIncluded.
  ///
  /// In en, this message translates to:
  /// **'The price includes this tax.'**
  String get productTaxRateHintIncluded;

  /// No description provided for @productTaxRateHintExcluded.
  ///
  /// In en, this message translates to:
  /// **'This tax is added to the price.'**
  String get productTaxRateHintExcluded;

  /// No description provided for @statsSalesExTax.
  ///
  /// In en, this message translates to:
  /// **'Net sales excluding {name}'**
  String statsSalesExTax(String name);

  /// No description provided for @statsTaxTotal.
  ///
  /// In en, this message translates to:
  /// **'{name} in sales'**
  String statsTaxTotal(String name);

  /// No description provided for @regionTitle.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get regionTitle;

  /// No description provided for @regionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Country, number and date format, first day of the week'**
  String get regionSubtitle;

  /// No description provided for @regionCountryLabel.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get regionCountryLabel;

  /// No description provided for @regionPresetNote.
  ///
  /// In en, this message translates to:
  /// **'A country only fills in defaults. You can change each of them at any time.'**
  String get regionPresetNote;

  /// No description provided for @countrySyria.
  ///
  /// In en, this message translates to:
  /// **'Syria'**
  String get countrySyria;

  /// No description provided for @countryTurkey.
  ///
  /// In en, this message translates to:
  /// **'Turkey'**
  String get countryTurkey;

  /// No description provided for @countryOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get countryOther;

  /// No description provided for @regionApplyTitle.
  ///
  /// In en, this message translates to:
  /// **'Use the defaults of {country}?'**
  String regionApplyTitle(String country);

  /// No description provided for @regionApplyMessage.
  ///
  /// In en, this message translates to:
  /// **'The app language, the invoice language, the date format, the first day of the week and the phone country code are set to the usual ones for this country. The base currency is changed only if the shop has no products, sales or debts yet.\n\nNothing you have saved is changed, and you can change each setting afterwards.'**
  String get regionApplyMessage;

  /// No description provided for @regionApplyButton.
  ///
  /// In en, this message translates to:
  /// **'Use defaults'**
  String get regionApplyButton;

  /// No description provided for @regionCurrencyKept.
  ///
  /// In en, this message translates to:
  /// **'The base currency stays {code}: it cannot be changed once the shop has products, sales or debts.'**
  String regionCurrencyKept(String code);

  /// No description provided for @regionFormatsSection.
  ///
  /// In en, this message translates to:
  /// **'Numbers and dates'**
  String get regionFormatsSection;

  /// No description provided for @regionNumberFormat.
  ///
  /// In en, this message translates to:
  /// **'Number format'**
  String get regionNumberFormat;

  /// No description provided for @regionNumberFormatHint.
  ///
  /// In en, this message translates to:
  /// **'Automatic follows the language: the app language on screens, the invoice language on papers. When you type, both 1.250,50 and 1250.50 are understood.'**
  String get regionNumberFormatHint;

  /// No description provided for @regionDateFormat.
  ///
  /// In en, this message translates to:
  /// **'Date format'**
  String get regionDateFormat;

  /// No description provided for @regionWeekStart.
  ///
  /// In en, this message translates to:
  /// **'First day of the week'**
  String get regionWeekStart;

  /// No description provided for @regionWeekStartHint.
  ///
  /// In en, this message translates to:
  /// **'Used by “This week” in the archive and the statistics.'**
  String get regionWeekStartHint;

  /// No description provided for @regionAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic ({sample})'**
  String regionAutomatic(String sample);

  /// No description provided for @debugExportTranslations.
  ///
  /// In en, this message translates to:
  /// **'Export translations'**
  String get debugExportTranslations;

  /// No description provided for @debugExportTranslationsHint.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 text as one CSV: key, Arabic, English, Turkish} other{{count} texts as one CSV: key, Arabic, English, Turkish}}'**
  String debugExportTranslationsHint(int n, String count);

  /// No description provided for @debugExportTranslationsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not export the translations'**
  String get debugExportTranslationsFailed;

  /// No description provided for @licenseFeatureProfit.
  ///
  /// In en, this message translates to:
  /// **'Profit & expenses'**
  String get licenseFeatureProfit;

  /// No description provided for @licenseFeatureDailySummary.
  ///
  /// In en, this message translates to:
  /// **'Daily summary'**
  String get licenseFeatureDailySummary;

  /// No description provided for @auditCostBulkChange.
  ///
  /// In en, this message translates to:
  /// **'Costs changed in bulk'**
  String get auditCostBulkChange;

  /// No description provided for @auditCostBulkUndo.
  ///
  /// In en, this message translates to:
  /// **'Bulk cost change undone'**
  String get auditCostBulkUndo;

  /// No description provided for @auditExpenseEdit.
  ///
  /// In en, this message translates to:
  /// **'Expense edited'**
  String get auditExpenseEdit;

  /// No description provided for @auditExpenseDelete.
  ///
  /// In en, this message translates to:
  /// **'Expense deleted'**
  String get auditExpenseDelete;

  /// No description provided for @auditArchiveYear.
  ///
  /// In en, this message translates to:
  /// **'Old invoices archived'**
  String get auditArchiveYear;

  /// No description provided for @auditDailySummaryOn.
  ///
  /// In en, this message translates to:
  /// **'Daily summary turned on'**
  String get auditDailySummaryOn;

  /// No description provided for @auditDailySummaryOff.
  ///
  /// In en, this message translates to:
  /// **'Daily summary turned off'**
  String get auditDailySummaryOff;

  /// No description provided for @auditDetailWas.
  ///
  /// In en, this message translates to:
  /// **'was {amount}'**
  String auditDetailWas(String amount);

  /// No description provided for @expenseCategoryRent.
  ///
  /// In en, this message translates to:
  /// **'Rent'**
  String get expenseCategoryRent;

  /// No description provided for @expenseCategoryElectricity.
  ///
  /// In en, this message translates to:
  /// **'Electricity'**
  String get expenseCategoryElectricity;

  /// No description provided for @expenseCategorySalaries.
  ///
  /// In en, this message translates to:
  /// **'Salaries'**
  String get expenseCategorySalaries;

  /// No description provided for @expenseCategoryTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get expenseCategoryTransport;

  /// No description provided for @expenseCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get expenseCategoryOther;

  /// No description provided for @profitTitle.
  ///
  /// In en, this message translates to:
  /// **'Profit'**
  String get profitTitle;

  /// No description provided for @profitOpenReport.
  ///
  /// In en, this message translates to:
  /// **'Profit report'**
  String get profitOpenReport;

  /// No description provided for @profitSectionOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get profitSectionOverview;

  /// No description provided for @profitSectionProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get profitSectionProducts;

  /// No description provided for @profitSectionCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get profitSectionCustomers;

  /// No description provided for @profitSectionBelowCost.
  ///
  /// In en, this message translates to:
  /// **'Sold below cost'**
  String get profitSectionBelowCost;

  /// No description provided for @profitNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net sales'**
  String get profitNetSales;

  /// No description provided for @profitNetSalesHint.
  ///
  /// In en, this message translates to:
  /// **'After discounts and returns, without tax.'**
  String get profitNetSalesHint;

  /// No description provided for @profitCogs.
  ///
  /// In en, this message translates to:
  /// **'Cost of goods sold'**
  String get profitCogs;

  /// No description provided for @profitGross.
  ///
  /// In en, this message translates to:
  /// **'Gross profit'**
  String get profitGross;

  /// No description provided for @profitMargin.
  ///
  /// In en, this message translates to:
  /// **'Margin'**
  String get profitMargin;

  /// No description provided for @profitMarginValue.
  ///
  /// In en, this message translates to:
  /// **'Margin {percent}'**
  String profitMarginValue(String percent);

  /// No description provided for @profitExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get profitExpenses;

  /// No description provided for @profitNet.
  ///
  /// In en, this message translates to:
  /// **'Net profit'**
  String get profitNet;

  /// No description provided for @profitNetHint.
  ///
  /// In en, this message translates to:
  /// **'Gross profit less the expenses of the period.'**
  String get profitNetHint;

  /// No description provided for @profitCoverage.
  ///
  /// In en, this message translates to:
  /// **'Profit covers {percent} of sales. Items without a cost are left out.'**
  String profitCoverage(String percent);

  /// No description provided for @profitNoCost.
  ///
  /// In en, this message translates to:
  /// **'No cost is known for what was sold in this period. Enter the cost of your products to see the profit.'**
  String get profitNoCost;

  /// No description provided for @profitArchivedNote.
  ///
  /// In en, this message translates to:
  /// **'Includes archived days.'**
  String get profitArchivedNote;

  /// No description provided for @profitStatsArchivedNote.
  ///
  /// In en, this message translates to:
  /// **'Includes archived days. The tables of products and customers only count the invoices still on this phone.'**
  String get profitStatsArchivedNote;

  /// No description provided for @profitByDay.
  ///
  /// In en, this message translates to:
  /// **'By day'**
  String get profitByDay;

  /// No description provided for @profitByMonth.
  ///
  /// In en, this message translates to:
  /// **'By month'**
  String get profitByMonth;

  /// No description provided for @profitByKind.
  ///
  /// In en, this message translates to:
  /// **'By kind'**
  String get profitByKind;

  /// No description provided for @profitMostProfitable.
  ///
  /// In en, this message translates to:
  /// **'Most profitable products'**
  String get profitMostProfitable;

  /// No description provided for @profitSortProfit.
  ///
  /// In en, this message translates to:
  /// **'Profit'**
  String get profitSortProfit;

  /// No description provided for @profitSortMargin.
  ///
  /// In en, this message translates to:
  /// **'Margin'**
  String get profitSortMargin;

  /// No description provided for @profitSortSales.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get profitSortSales;

  /// No description provided for @profitCostUnknown.
  ///
  /// In en, this message translates to:
  /// **'Cost unknown'**
  String get profitCostUnknown;

  /// No description provided for @profitRowSales.
  ///
  /// In en, this message translates to:
  /// **'Sales {amount}'**
  String profitRowSales(String amount);

  /// No description provided for @profitRowCost.
  ///
  /// In en, this message translates to:
  /// **'Cost {amount}'**
  String profitRowCost(String amount);

  /// No description provided for @profitRowCovers.
  ///
  /// In en, this message translates to:
  /// **'profit covers {percent} of its sales'**
  String profitRowCovers(String percent);

  /// No description provided for @profitNoBelowCost.
  ///
  /// In en, this message translates to:
  /// **'Nothing was sold below its cost in this period.'**
  String get profitNoBelowCost;

  /// No description provided for @profitBelowCostHint.
  ///
  /// In en, this message translates to:
  /// **'Lines that earned less than they cost, after their share of the invoice discount and without tax.'**
  String get profitBelowCostHint;

  /// No description provided for @profitBelowEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned {amount}'**
  String profitBelowEarned(String amount);

  /// No description provided for @profitBelowLoss.
  ///
  /// In en, this message translates to:
  /// **'Loss {amount}'**
  String profitBelowLoss(String amount);

  /// No description provided for @profitInvoiceShow.
  ///
  /// In en, this message translates to:
  /// **'Show profit'**
  String get profitInvoiceShow;

  /// No description provided for @profitInvoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Profit of this invoice'**
  String get profitInvoiceTitle;

  /// No description provided for @profitInvoiceNoData.
  ///
  /// In en, this message translates to:
  /// **'No cost data: this invoice was saved before profit was tracked.'**
  String get profitInvoiceNoData;

  /// No description provided for @profitInvoiceVoided.
  ///
  /// In en, this message translates to:
  /// **'A voided invoice makes no profit.'**
  String get profitInvoiceVoided;

  /// No description provided for @profitInvoiceUnknownLines.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 line without a cost is left out} other{{count} lines without a cost are left out}}'**
  String profitInvoiceUnknownLines(int n, String count);

  /// No description provided for @profitInvoiceAfterReturns.
  ///
  /// In en, this message translates to:
  /// **'After what was returned from it.'**
  String get profitInvoiceAfterReturns;

  /// No description provided for @profitMonthNetTitle.
  ///
  /// In en, this message translates to:
  /// **'Net profit this month'**
  String get profitMonthNetTitle;

  /// No description provided for @profitChartTitle.
  ///
  /// In en, this message translates to:
  /// **'Net profit by month'**
  String get profitChartTitle;

  /// No description provided for @profitChartHint.
  ///
  /// In en, this message translates to:
  /// **'The last twelve months. Tap a month.'**
  String get profitChartHint;

  /// No description provided for @expensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get expensesTitle;

  /// No description provided for @expenseAdd.
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get expenseAdd;

  /// No description provided for @expenseRecordMenu.
  ///
  /// In en, this message translates to:
  /// **'Record expense'**
  String get expenseRecordMenu;

  /// No description provided for @expenseEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit expense'**
  String get expenseEditTitle;

  /// No description provided for @expenseCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get expenseCategoryLabel;

  /// No description provided for @expenseFromDrawer.
  ///
  /// In en, this message translates to:
  /// **'Paid from the cash drawer'**
  String get expenseFromDrawer;

  /// No description provided for @expenseFromDrawerHint.
  ///
  /// In en, this message translates to:
  /// **'Taken off the day\'s expected cash'**
  String get expenseFromDrawerHint;

  /// No description provided for @expenseDrawerMark.
  ///
  /// In en, this message translates to:
  /// **'From the drawer'**
  String get expenseDrawerMark;

  /// No description provided for @expenseSaved.
  ///
  /// In en, this message translates to:
  /// **'Expense saved'**
  String get expenseSaved;

  /// No description provided for @expenseDeleted.
  ///
  /// In en, this message translates to:
  /// **'Expense deleted'**
  String get expenseDeleted;

  /// No description provided for @expenseDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this expense?'**
  String get expenseDeleteTitle;

  /// No description provided for @expenseDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'{category} — {amount}. The deletion is written to the activity log.'**
  String expenseDeleteMessage(String category, String amount);

  /// No description provided for @expensePinReasonEdit.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to edit an expense.'**
  String get expensePinReasonEdit;

  /// No description provided for @expensePinReasonDelete.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to delete an expense.'**
  String get expensePinReasonDelete;

  /// No description provided for @expenseRateNeeded.
  ///
  /// In en, this message translates to:
  /// **'Set the exchange rate for {code} first (Settings → Currencies)'**
  String expenseRateNeeded(String code);

  /// No description provided for @expenseNoneInPeriod.
  ///
  /// In en, this message translates to:
  /// **'No expenses in this period'**
  String get expenseNoneInPeriod;

  /// No description provided for @expenseTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total expenses'**
  String get expenseTotalLabel;

  /// No description provided for @expenseDrawerTotal.
  ///
  /// In en, this message translates to:
  /// **'From the drawer: {amount}'**
  String expenseDrawerTotal(String amount);

  /// No description provided for @expenseByCategory.
  ///
  /// In en, this message translates to:
  /// **'By category'**
  String get expenseByCategory;

  /// No description provided for @expensePrevMonth.
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get expensePrevMonth;

  /// No description provided for @expenseNextMonth.
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get expenseNextMonth;

  /// No description provided for @expenseChooseDates.
  ///
  /// In en, this message translates to:
  /// **'Choose dates'**
  String get expenseChooseDates;

  /// No description provided for @expenseThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get expenseThisMonth;

  /// No description provided for @expenseCategoriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Expense categories'**
  String get expenseCategoriesTitle;

  /// No description provided for @expenseCategoryAdd.
  ///
  /// In en, this message translates to:
  /// **'Add category'**
  String get expenseCategoryAdd;

  /// No description provided for @expenseCategoryRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get expenseCategoryRename;

  /// No description provided for @expenseCategoryNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Category name'**
  String get expenseCategoryNameLabel;

  /// No description provided for @expenseCategoryNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a name'**
  String get expenseCategoryNameRequired;

  /// No description provided for @expenseCategoryNameExists.
  ///
  /// In en, this message translates to:
  /// **'There is already a category with this name'**
  String get expenseCategoryNameExists;

  /// No description provided for @expenseCategoryPresetHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to use the built-in name ({name})'**
  String expenseCategoryPresetHint(String name);

  /// No description provided for @expenseCategoryHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get expenseCategoryHidden;

  /// No description provided for @expenseCategoryDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String expenseCategoryDeleteTitle(String name);

  /// No description provided for @expenseCategoryInUseTitle.
  ///
  /// In en, this message translates to:
  /// **'This category is in use'**
  String get expenseCategoryInUseTitle;

  /// No description provided for @expenseCategoryInUseMessage.
  ///
  /// In en, this message translates to:
  /// **'It has expenses, so it cannot be deleted. You can hide it: it will no longer be offered for new expenses.'**
  String get expenseCategoryInUseMessage;

  /// No description provided for @expenseCategoryHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get expenseCategoryHide;

  /// No description provided for @expenseRecurringTitle.
  ///
  /// In en, this message translates to:
  /// **'Monthly expenses'**
  String get expenseRecurringTitle;

  /// No description provided for @expenseRecurringAdd.
  ///
  /// In en, this message translates to:
  /// **'Add monthly expense'**
  String get expenseRecurringAdd;

  /// No description provided for @expenseRecurringEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit monthly expense'**
  String get expenseRecurringEdit;

  /// No description provided for @expenseRecurringEmpty.
  ///
  /// In en, this message translates to:
  /// **'No monthly expenses. Add the rent or the salaries and Souqi reminds you every month — it records nothing by itself.'**
  String get expenseRecurringEmpty;

  /// No description provided for @expenseRecurringDayLabel.
  ///
  /// In en, this message translates to:
  /// **'Day of the month'**
  String get expenseRecurringDayLabel;

  /// No description provided for @expenseRecurringDayHint.
  ///
  /// In en, this message translates to:
  /// **'In a shorter month the last day stands in.'**
  String get expenseRecurringDayHint;

  /// No description provided for @expenseRecurringLine.
  ///
  /// In en, this message translates to:
  /// **'Day {day} of every month · {amount}'**
  String expenseRecurringLine(String day, String amount);

  /// No description provided for @expenseRecurringActive.
  ///
  /// In en, this message translates to:
  /// **'Remind me every month'**
  String get expenseRecurringActive;

  /// No description provided for @expenseRecurringPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get expenseRecurringPaused;

  /// No description provided for @expenseRecurringSaved.
  ///
  /// In en, this message translates to:
  /// **'Monthly expense saved'**
  String get expenseRecurringSaved;

  /// No description provided for @expenseRecurringDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this monthly expense?'**
  String get expenseRecurringDeleteTitle;

  /// No description provided for @expenseRecurringDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'The expenses already recorded from it stay.'**
  String get expenseRecurringDeleteMessage;

  /// No description provided for @expenseDueTitle.
  ///
  /// In en, this message translates to:
  /// **'Monthly expenses due'**
  String get expenseDueTitle;

  /// No description provided for @expenseDueLine.
  ///
  /// In en, this message translates to:
  /// **'{category} — {amount} is due this month'**
  String expenseDueLine(String category, String amount);

  /// No description provided for @expenseDueRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get expenseDueRecord;

  /// No description provided for @expenseDueChange.
  ///
  /// In en, this message translates to:
  /// **'Change amount'**
  String get expenseDueChange;

  /// No description provided for @expenseDueRecorded.
  ///
  /// In en, this message translates to:
  /// **'{category} recorded'**
  String expenseDueRecorded(String category);

  /// No description provided for @expenseDueCount.
  ///
  /// In en, this message translates to:
  /// **'Monthly expenses due: {count}'**
  String expenseDueCount(String count);

  /// No description provided for @expenseDueOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get expenseDueOpen;

  /// No description provided for @costLabel.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get costLabel;

  /// No description provided for @costHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional — what one unit costs you. Used for the profit reports; leave it empty if you don\'t know it.'**
  String get costHelper;

  /// No description provided for @costCurrencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Cost currency'**
  String get costCurrencyLabel;

  /// No description provided for @costInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a cost, or leave it empty'**
  String get costInvalid;

  /// No description provided for @costHidden.
  ///
  /// In en, this message translates to:
  /// **'The cost is hidden'**
  String get costHidden;

  /// No description provided for @costShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get costShow;

  /// No description provided for @costUnknown.
  ///
  /// In en, this message translates to:
  /// **'Cost unknown'**
  String get costUnknown;

  /// No description provided for @costBelowPrice.
  ///
  /// In en, this message translates to:
  /// **'The price is below this cost'**
  String get costBelowPrice;

  /// No description provided for @costProfitHint.
  ///
  /// In en, this message translates to:
  /// **'Profit per unit: {amount} ({percent})'**
  String costProfitHint(String amount, String percent);

  /// No description provided for @costPackageLabel.
  ///
  /// In en, this message translates to:
  /// **'Cost of one package'**
  String get costPackageLabel;

  /// No description provided for @costPackageHelper.
  ///
  /// In en, this message translates to:
  /// **'In {currency}. Leave it empty to count the unit cost × the quantity.'**
  String costPackageHelper(String currency);

  /// No description provided for @costPackageEmptyFallback.
  ///
  /// In en, this message translates to:
  /// **'Empty = {amount} (unit cost × quantity)'**
  String costPackageEmptyFallback(String amount);

  /// No description provided for @costBelowWarning.
  ///
  /// In en, this message translates to:
  /// **'Below cost'**
  String get costBelowWarning;

  /// No description provided for @costSettingsSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'Cost prices, profit reports and the shop\'s expenses. While it is off, none of it is shown.'**
  String get costSettingsSwitchHint;

  /// No description provided for @costSettingsWarn.
  ///
  /// In en, this message translates to:
  /// **'Warn when selling below cost'**
  String get costSettingsWarn;

  /// No description provided for @costSettingsWarnHint.
  ///
  /// In en, this message translates to:
  /// **'A quiet note on the line in the sale screen. It never stops the sale.'**
  String get costSettingsWarnHint;

  /// No description provided for @costBulkTitle.
  ///
  /// In en, this message translates to:
  /// **'Change costs'**
  String get costBulkTitle;

  /// No description provided for @costBulkHint.
  ///
  /// In en, this message translates to:
  /// **'Raises or lowers the saved costs — when the supplier\'s prices change, for example. Sales already made keep the cost they were saved with.'**
  String get costBulkHint;

  /// No description provided for @costBulkScopeCurrency.
  ///
  /// In en, this message translates to:
  /// **'Products whose cost is in one currency'**
  String get costBulkScopeCurrency;

  /// No description provided for @costBulkRounding.
  ///
  /// In en, this message translates to:
  /// **'Round the new costs'**
  String get costBulkRounding;

  /// No description provided for @costBulkPreviewCount.
  ///
  /// In en, this message translates to:
  /// **'Costs that change: {changing} of {total}'**
  String costBulkPreviewCount(String changing, String total);

  /// No description provided for @costBulkWithoutCost.
  ///
  /// In en, this message translates to:
  /// **'Without a cost (left as they are): {count}'**
  String costBulkWithoutCost(String count);

  /// No description provided for @costBulkNone.
  ///
  /// In en, this message translates to:
  /// **'No product in this choice has a cost yet. Enter costs in the product page first.'**
  String get costBulkNone;

  /// No description provided for @costBulkApply.
  ///
  /// In en, this message translates to:
  /// **'Apply to {n, plural, =1{1 cost} other{{count} costs}}'**
  String costBulkApply(int n, String count);

  /// No description provided for @costBulkApplied.
  ///
  /// In en, this message translates to:
  /// **'New costs saved: {count}'**
  String costBulkApplied(String count);

  /// No description provided for @costBulkFailed.
  ///
  /// In en, this message translates to:
  /// **'The costs could not be changed. Nothing was changed.'**
  String get costBulkFailed;

  /// No description provided for @costBulkLast.
  ///
  /// In en, this message translates to:
  /// **'Last change: {percent} · costs: {count}'**
  String costBulkLast(String percent, String count);

  /// No description provided for @costBulkUndone.
  ///
  /// In en, this message translates to:
  /// **'The old costs are back: {count}'**
  String costBulkUndone(String count);

  /// No description provided for @costBulkUndoneSkipped.
  ///
  /// In en, this message translates to:
  /// **'The old costs are back: {restored}. Changed again since and left as they are: {skipped}'**
  String costBulkUndoneSkipped(String restored, String skipped);

  /// No description provided for @costPinReasonBulk.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to change many costs at once.'**
  String get costPinReasonBulk;

  /// No description provided for @priceCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Price check'**
  String get priceCheckTitle;

  /// No description provided for @priceCheckSettingHint.
  ///
  /// In en, this message translates to:
  /// **'Scan or type a product to see its prices without selling it: a tile on the home screen and an item in the sale menu'**
  String get priceCheckSettingHint;

  /// No description provided for @priceCheckSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Scan, or type a name or code'**
  String get priceCheckSearchHint;

  /// No description provided for @priceCheckIdle.
  ///
  /// In en, this message translates to:
  /// **'Scan a product to see its price'**
  String get priceCheckIdle;

  /// No description provided for @priceCheckIdleHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing is sold from this screen.'**
  String get priceCheckIdleHint;

  /// No description provided for @priceCheckNotFound.
  ///
  /// In en, this message translates to:
  /// **'No product found for {query}'**
  String priceCheckNotFound(String query);

  /// No description provided for @priceCheckNoPrice.
  ///
  /// In en, this message translates to:
  /// **'No price set'**
  String get priceCheckNoPrice;

  /// No description provided for @priceCheckAllPrices.
  ///
  /// In en, this message translates to:
  /// **'All prices'**
  String get priceCheckAllPrices;

  /// No description provided for @priceCheckPackageContains.
  ///
  /// In en, this message translates to:
  /// **'{package} = {quantity} {unit}'**
  String priceCheckPackageContains(
    String package,
    String quantity,
    String unit,
  );

  /// No description provided for @priceCheckCustomerPrice.
  ///
  /// In en, this message translates to:
  /// **'Price for {name}'**
  String priceCheckCustomerPrice(String name);

  /// No description provided for @priceCheckCustomerLevel.
  ///
  /// In en, this message translates to:
  /// **'Price level: {level}'**
  String priceCheckCustomerLevel(String level);

  /// No description provided for @priceCheckCounterMode.
  ///
  /// In en, this message translates to:
  /// **'Price checker mode'**
  String get priceCheckCounterMode;

  /// No description provided for @priceCheckCounterStartMessage.
  ///
  /// In en, this message translates to:
  /// **'This phone will show prices only, on the whole screen — for customers at the counter. Nothing else of the app can be opened until you tap Exit.'**
  String get priceCheckCounterStartMessage;

  /// No description provided for @priceCheckCounterStartPin.
  ///
  /// In en, this message translates to:
  /// **'Leaving asks for the PIN.'**
  String get priceCheckCounterStartPin;

  /// No description provided for @priceCheckCounterStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get priceCheckCounterStart;

  /// No description provided for @priceCheckCounterExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get priceCheckCounterExit;

  /// No description provided for @priceCheckExitPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to leave the price checker.'**
  String get priceCheckExitPinReason;

  /// No description provided for @priceCheckCounterPrompt.
  ///
  /// In en, this message translates to:
  /// **'Scan the barcode to see the price'**
  String get priceCheckCounterPrompt;

  /// No description provided for @priceCheckScanCamera.
  ///
  /// In en, this message translates to:
  /// **'Scan with the camera'**
  String get priceCheckScanCamera;

  /// No description provided for @dailySummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily summary'**
  String get dailySummaryTitle;

  /// No description provided for @dailySummaryToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get dailySummaryToday;

  /// No description provided for @dailySummaryNoticeText.
  ///
  /// In en, this message translates to:
  /// **'{day}: sales {sales}, profit {profit}, cash {cash}'**
  String dailySummaryNoticeText(
    String day,
    String sales,
    String profit,
    String cash,
  );

  /// No description provided for @dailySummaryNoticeTextNoProfit.
  ///
  /// In en, this message translates to:
  /// **'{day}: sales {sales}, cash {cash}'**
  String dailySummaryNoticeTextNoProfit(String day, String sales, String cash);

  /// No description provided for @dailySummarySales.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get dailySummarySales;

  /// No description provided for @dailySummaryReturns.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get dailySummaryReturns;

  /// No description provided for @dailySummaryNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net sales'**
  String get dailySummaryNetSales;

  /// No description provided for @dailySummaryInvoices.
  ///
  /// In en, this message translates to:
  /// **'Invoices'**
  String get dailySummaryInvoices;

  /// No description provided for @dailySummaryGrossProfit.
  ///
  /// In en, this message translates to:
  /// **'Gross profit'**
  String get dailySummaryGrossProfit;

  /// No description provided for @dailySummaryMargin.
  ///
  /// In en, this message translates to:
  /// **'Margin {percent}%'**
  String dailySummaryMargin(String percent);

  /// No description provided for @dailySummaryProfitCoverage.
  ///
  /// In en, this message translates to:
  /// **'Profit covers {percent}% of sales'**
  String dailySummaryProfitCoverage(String percent);

  /// No description provided for @dailySummaryProfitUnknown.
  ///
  /// In en, this message translates to:
  /// **'Cost unknown'**
  String get dailySummaryProfitUnknown;

  /// No description provided for @dailySummaryExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get dailySummaryExpenses;

  /// No description provided for @dailySummaryExpectedCash.
  ///
  /// In en, this message translates to:
  /// **'Expected cash in drawer'**
  String get dailySummaryExpectedCash;

  /// No description provided for @dailySummaryCashSales.
  ///
  /// In en, this message translates to:
  /// **'Cash sales'**
  String get dailySummaryCashSales;

  /// No description provided for @dailySummaryCashPayments.
  ///
  /// In en, this message translates to:
  /// **'Debt payments in cash'**
  String get dailySummaryCashPayments;

  /// No description provided for @dailySummaryCashRefunds.
  ///
  /// In en, this message translates to:
  /// **'Cash refunds'**
  String get dailySummaryCashRefunds;

  /// No description provided for @dailySummaryCashExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses from the drawer'**
  String get dailySummaryCashExpenses;

  /// No description provided for @dailySummaryCashHint.
  ///
  /// In en, this message translates to:
  /// **'Cash sales − cash refunds − expenses paid from the drawer + debt payments in cash. Count the drawer and compare.'**
  String get dailySummaryCashHint;

  /// No description provided for @dailySummaryDebts.
  ///
  /// In en, this message translates to:
  /// **'Debts'**
  String get dailySummaryDebts;

  /// No description provided for @dailySummaryNewDebt.
  ///
  /// In en, this message translates to:
  /// **'New debt'**
  String get dailySummaryNewDebt;

  /// No description provided for @dailySummaryCollected.
  ///
  /// In en, this message translates to:
  /// **'Payments collected'**
  String get dailySummaryCollected;

  /// No description provided for @dailySummaryTopProducts.
  ///
  /// In en, this message translates to:
  /// **'Top products'**
  String get dailySummaryTopProducts;

  /// No description provided for @dailySummaryNoSales.
  ///
  /// In en, this message translates to:
  /// **'No sales on this day'**
  String get dailySummaryNoSales;

  /// No description provided for @dailySummaryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The summary could not be loaded'**
  String get dailySummaryLoadFailed;

  /// No description provided for @dailySummaryShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get dailySummaryShare;

  /// No description provided for @dailySummaryShareText.
  ///
  /// In en, this message translates to:
  /// **'Share as text'**
  String get dailySummaryShareText;

  /// No description provided for @dailySummaryShareImage.
  ///
  /// In en, this message translates to:
  /// **'Share as image'**
  String get dailySummaryShareImage;

  /// No description provided for @dailySummaryPreviousDay.
  ///
  /// In en, this message translates to:
  /// **'Previous day'**
  String get dailySummaryPreviousDay;

  /// No description provided for @dailySummaryNextDay.
  ///
  /// In en, this message translates to:
  /// **'Next day'**
  String get dailySummaryNextDay;

  /// No description provided for @dailySummarySettingTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily summary notification'**
  String get dailySummarySettingTitle;

  /// No description provided for @dailySummarySettingOn.
  ///
  /// In en, this message translates to:
  /// **'Every day at {time}: sales, profit and cash'**
  String dailySummarySettingOn(String time);

  /// No description provided for @dailySummarySettingOnNoProfit.
  ///
  /// In en, this message translates to:
  /// **'Every day at {time}: sales and cash'**
  String dailySummarySettingOnNoProfit(String time);

  /// No description provided for @dailySummarySettingOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get dailySummarySettingOff;

  /// No description provided for @dailySummarySettingHint.
  ///
  /// In en, this message translates to:
  /// **'The lock screen shows only the title. Nothing is sent anywhere.'**
  String get dailySummarySettingHint;

  /// No description provided for @dailySummarySettingTime.
  ///
  /// In en, this message translates to:
  /// **'Time of day'**
  String get dailySummarySettingTime;

  /// No description provided for @dailySummarySettingTimeHint.
  ///
  /// In en, this message translates to:
  /// **'One time for the summary, the daily debt report and the automatic backup.'**
  String get dailySummarySettingTimeHint;

  /// No description provided for @dailySummaryOpenToday.
  ///
  /// In en, this message translates to:
  /// **'Open today\'s summary'**
  String get dailySummaryOpenToday;

  /// No description provided for @dailySummaryPinReason.
  ///
  /// In en, this message translates to:
  /// **'The summary shows the shop\'s sales, profit and cash. Enter the PIN.'**
  String get dailySummaryPinReason;

  /// No description provided for @expenseCategoryRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get expenseCategoryRequired;

  /// No description provided for @expenseCategoryShown.
  ///
  /// In en, this message translates to:
  /// **'Offered for new expenses'**
  String get expenseCategoryShown;

  /// No description provided for @demoBanner.
  ///
  /// In en, this message translates to:
  /// **'DEMO'**
  String get demoBanner;

  /// No description provided for @demoBannerLeave.
  ///
  /// In en, this message translates to:
  /// **'Back to my data'**
  String get demoBannerLeave;

  /// No description provided for @demoPaperMark.
  ///
  /// In en, this message translates to:
  /// **'DEMO'**
  String get demoPaperMark;

  /// No description provided for @demoPaperLine.
  ///
  /// In en, this message translates to:
  /// **'Demo mode — not a real document'**
  String get demoPaperLine;

  /// No description provided for @demoTileTitle.
  ///
  /// In en, this message translates to:
  /// **'Demo mode'**
  String get demoTileTitle;

  /// No description provided for @demoTileHint.
  ///
  /// In en, this message translates to:
  /// **'Try the app with sample data. Your own data is not touched.'**
  String get demoTileHint;

  /// No description provided for @demoTileLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave demo mode'**
  String get demoTileLeave;

  /// No description provided for @demoTileLeaveHint.
  ///
  /// In en, this message translates to:
  /// **'Go back to your own data.'**
  String get demoTileLeaveHint;

  /// No description provided for @demoSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'A separate demo shop opens with a year of sample sales, customers, debts and expenses. Nothing you do there is kept, and your real data stays exactly as it is.'**
  String get demoSheetIntro;

  /// No description provided for @demoSheetStart.
  ///
  /// In en, this message translates to:
  /// **'Start the demo'**
  String get demoSheetStart;

  /// No description provided for @demoSheetPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing the demo shop…'**
  String get demoSheetPreparing;

  /// No description provided for @demoStartFailed.
  ///
  /// In en, this message translates to:
  /// **'The demo could not be started.'**
  String get demoStartFailed;

  /// No description provided for @demoLicenseButton.
  ///
  /// In en, this message translates to:
  /// **'Try the demo'**
  String get demoLicenseButton;

  /// No description provided for @demoSettingsNote.
  ///
  /// In en, this message translates to:
  /// **'Backup, activation, archiving and the daily reports are switched off in demo mode.'**
  String get demoSettingsNote;

  /// No description provided for @archiveYearTitle.
  ///
  /// In en, this message translates to:
  /// **'Archive old years'**
  String get archiveYearTitle;

  /// No description provided for @archiveYearTileHint.
  ///
  /// In en, this message translates to:
  /// **'Move a past year\'s invoices into an encrypted file, or open an archive file'**
  String get archiveYearTileHint;

  /// No description provided for @archiveYearIntro.
  ///
  /// In en, this message translates to:
  /// **'Archiving writes the invoices of a past year, with their returns, into an encrypted file and then removes them from this phone, so the app stays light. Debts, customers, products and sold cards are never removed, and the statistics and the profit keep the totals of the archived days.'**
  String get archiveYearIntro;

  /// No description provided for @archiveYearChoose.
  ///
  /// In en, this message translates to:
  /// **'Years that can be archived'**
  String get archiveYearChoose;

  /// No description provided for @archiveYearNoYears.
  ///
  /// In en, this message translates to:
  /// **'There is no past year with invoices. The current year is never archived.'**
  String get archiveYearNoYears;

  /// No description provided for @archiveYearRowFacts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 invoice · {total}} other{{invoices} invoices · {total}}}'**
  String archiveYearRowFacts(int n, String invoices, String total);

  /// No description provided for @archiveYearCustom.
  ///
  /// In en, this message translates to:
  /// **'Another period…'**
  String get archiveYearCustom;

  /// No description provided for @archiveYearCustomHint.
  ///
  /// In en, this message translates to:
  /// **'Choose the first and the last day yourself'**
  String get archiveYearCustomHint;

  /// No description provided for @archiveYearRefusedCurrent.
  ///
  /// In en, this message translates to:
  /// **'The current year cannot be archived. Choose a period that ends before {date}.'**
  String archiveYearRefusedCurrent(String date);

  /// No description provided for @archiveYearRefusedEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no invoices in this period.'**
  String get archiveYearRefusedEmpty;

  /// No description provided for @archiveYearRefusedPending.
  ///
  /// In en, this message translates to:
  /// **'An earlier archive has not finished removing its invoices. Finish it first.'**
  String get archiveYearRefusedPending;

  /// No description provided for @archiveYearRefusedChanged.
  ///
  /// In en, this message translates to:
  /// **'The invoices of this period changed while the file was being written. Nothing was removed — try again.'**
  String get archiveYearRefusedChanged;

  /// No description provided for @archiveYearRefusedStocktake.
  ///
  /// In en, this message translates to:
  /// **'A stocktake that was started in this period is still open. Finish or cancel it first.'**
  String get archiveYearRefusedStocktake;

  /// No description provided for @archiveYearConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Archive {label}?'**
  String archiveYearConfirmTitle(String label);

  /// No description provided for @archiveYearConfirmFacts.
  ///
  /// In en, this message translates to:
  /// **'Invoices: {invoices} · Returns: {returns} · Sales: {total}'**
  String archiveYearConfirmFacts(String invoices, String returns, String total);

  /// No description provided for @archiveYearConfirmWarning.
  ///
  /// In en, this message translates to:
  /// **'They are written to an encrypted file and then REMOVED from this phone. Without that file and its password they can never be seen again.'**
  String get archiveYearConfirmWarning;

  /// No description provided for @archiveYearConfirmKeeps.
  ///
  /// In en, this message translates to:
  /// **'Debts, customers, products and sold cards stay. The statistics and the profit keep these totals.'**
  String get archiveYearConfirmKeeps;

  /// No description provided for @archiveYearConfirmCheck.
  ///
  /// In en, this message translates to:
  /// **'I will keep the file and its password safe'**
  String get archiveYearConfirmCheck;

  /// No description provided for @archiveYearConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archiveYearConfirmButton;

  /// No description provided for @archiveYearPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to archive old invoices.'**
  String get archiveYearPinReason;

  /// No description provided for @archiveYearPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Archive password'**
  String get archiveYearPasswordTitle;

  /// No description provided for @archiveYearPasswordIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose a password for the archive file. It is needed to open the archive later, on this phone or another one.'**
  String get archiveYearPasswordIntro;

  /// No description provided for @archiveYearPasswordWarning.
  ///
  /// In en, this message translates to:
  /// **'If you forget this password, the archived invoices can NEVER be opened again — nobody can recover it. Write it down and keep it away from the phone.'**
  String get archiveYearPasswordWarning;

  /// No description provided for @archiveYearDestinationTitle.
  ///
  /// In en, this message translates to:
  /// **'Where should the archive file go?'**
  String get archiveYearDestinationTitle;

  /// No description provided for @archiveYearWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing and checking the archive file…'**
  String get archiveYearWriting;

  /// No description provided for @archiveYearWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'The archive file could not be written. Nothing was removed.'**
  String get archiveYearWriteFailed;

  /// No description provided for @archiveYearVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'The archive file did not read back correctly. Nothing was removed — try again.'**
  String get archiveYearVerifyFailed;

  /// No description provided for @archiveYearSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The archive file could not be saved there. Nothing was removed.'**
  String get archiveYearSaveFailed;

  /// No description provided for @archiveYearRemovingTitle.
  ///
  /// In en, this message translates to:
  /// **'Archiving {label}'**
  String archiveYearRemovingTitle(String label);

  /// No description provided for @archiveYearRemovingHint.
  ///
  /// In en, this message translates to:
  /// **'The file is saved. Its invoices are now being removed from this phone — keep the app open until this finishes.'**
  String get archiveYearRemovingHint;

  /// No description provided for @archiveYearRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'The removal stopped before the end. The file is saved; the rest is removed the next time the app is opened.'**
  String get archiveYearRemoveFailed;

  /// No description provided for @archiveYearDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'{label} is archived'**
  String archiveYearDoneTitle(String label);

  /// No description provided for @archiveYearDoneText.
  ///
  /// In en, this message translates to:
  /// **'Invoices moved to the file: {invoices}'**
  String archiveYearDoneText(String invoices);

  /// No description provided for @archiveYearDoneSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to {where}'**
  String archiveYearDoneSavedTo(String where);

  /// No description provided for @archiveYearDoneKeep.
  ///
  /// In en, this message translates to:
  /// **'Copy this file somewhere safe as well (a computer, a memory card). It opens only with its password.'**
  String get archiveYearDoneKeep;

  /// No description provided for @archiveYearShareFile.
  ///
  /// In en, this message translates to:
  /// **'Share the file'**
  String get archiveYearShareFile;

  /// No description provided for @archiveYearPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'An archive is not finished'**
  String get archiveYearPendingTitle;

  /// No description provided for @archiveYearPendingText.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{{label}: the file is saved, and 1 of its invoices is still on this phone.} other{{label}: the file is saved, and {left} of its invoices are still on this phone.}}'**
  String archiveYearPendingText(int n, String label, String left);

  /// No description provided for @archiveYearPendingContinue.
  ///
  /// In en, this message translates to:
  /// **'Finish now'**
  String get archiveYearPendingContinue;

  /// No description provided for @archiveYearRunsTitle.
  ///
  /// In en, this message translates to:
  /// **'Archived periods'**
  String get archiveYearRunsTitle;

  /// No description provided for @archiveYearRunFacts.
  ///
  /// In en, this message translates to:
  /// **'Invoices: {invoices} · {total} · {date}'**
  String archiveYearRunFacts(String invoices, String total, String date);

  /// No description provided for @archiveFileOpen.
  ///
  /// In en, this message translates to:
  /// **'Open an archive file'**
  String get archiveFileOpen;

  /// No description provided for @archiveFileOpenHint.
  ///
  /// In en, this message translates to:
  /// **'Read-only: look up, print or share archived invoices'**
  String get archiveFileOpenHint;

  /// No description provided for @archiveFileUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Open the archive'**
  String get archiveFileUnlockTitle;

  /// No description provided for @archiveFilePasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Archive password'**
  String get archiveFilePasswordLabel;

  /// No description provided for @archiveFileOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening the archive…'**
  String get archiveFileOpening;

  /// No description provided for @archiveFileCorruptTitle.
  ///
  /// In en, this message translates to:
  /// **'Not a usable archive'**
  String get archiveFileCorruptTitle;

  /// No description provided for @archiveFileCorruptText.
  ///
  /// In en, this message translates to:
  /// **'This file is not a Souqi archive, or it is damaged (cut short while copying, for example).'**
  String get archiveFileCorruptText;

  /// No description provided for @archiveFileNewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Archive from a newer version'**
  String get archiveFileNewerTitle;

  /// No description provided for @archiveFileNewerText.
  ///
  /// In en, this message translates to:
  /// **'This archive was made by a newer version of Souqi ({version}). Update the app on this phone first, then open it.'**
  String archiveFileNewerText(String version);

  /// No description provided for @archiveFileWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Wrong password — try again.'**
  String get archiveFileWrongPassword;

  /// No description provided for @archiveFileViewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Archive {label}'**
  String archiveFileViewerTitle(String label);

  /// No description provided for @archiveFileReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read-only archive file. Nothing in it can be changed, voided or returned.'**
  String get archiveFileReadOnly;

  /// No description provided for @archiveFileCopyNotice.
  ///
  /// In en, this message translates to:
  /// **'Anything printed or shared from here is marked ARCHIVE and COPY.'**
  String get archiveFileCopyNotice;

  /// No description provided for @archiveFilePaperMark.
  ///
  /// In en, this message translates to:
  /// **'ARCHIVE'**
  String get archiveFilePaperMark;

  /// No description provided for @archiveFileInfoPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period: {from} – {to}'**
  String archiveFileInfoPeriod(String from, String to);

  /// No description provided for @archiveFileInfoCounts.
  ///
  /// In en, this message translates to:
  /// **'Invoices: {invoices} · Returns: {returns}'**
  String archiveFileInfoCounts(String invoices, String returns);

  /// No description provided for @archiveFileInfoTotal.
  ///
  /// In en, this message translates to:
  /// **'Sales: {total}'**
  String archiveFileInfoTotal(String total);

  /// No description provided for @archiveFileInfoShop.
  ///
  /// In en, this message translates to:
  /// **'Shop: {name}'**
  String archiveFileInfoShop(String name);

  /// No description provided for @archiveFileSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Invoice no., customer or product'**
  String get archiveFileSearchHint;

  /// No description provided for @archiveFileFilterDates.
  ///
  /// In en, this message translates to:
  /// **'Filter by date'**
  String get archiveFileFilterDates;

  /// No description provided for @archiveFileClearDates.
  ///
  /// In en, this message translates to:
  /// **'All dates'**
  String get archiveFileClearDates;

  /// No description provided for @usersTitle.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get usersTitle;

  /// No description provided for @roleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get roleOwner;

  /// No description provided for @roleManager.
  ///
  /// In en, this message translates to:
  /// **'Manager'**
  String get roleManager;

  /// No description provided for @roleCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get roleCashier;

  /// No description provided for @permSell.
  ///
  /// In en, this message translates to:
  /// **'Sell for cash'**
  String get permSell;

  /// No description provided for @permDiscount.
  ///
  /// In en, this message translates to:
  /// **'Give a discount'**
  String get permDiscount;

  /// No description provided for @permChangePrice.
  ///
  /// In en, this message translates to:
  /// **'Change a price while selling'**
  String get permChangePrice;

  /// No description provided for @permSellBelowCost.
  ///
  /// In en, this message translates to:
  /// **'Sell below cost'**
  String get permSellBelowCost;

  /// No description provided for @permSellOnCredit.
  ///
  /// In en, this message translates to:
  /// **'Sell on credit'**
  String get permSellOnCredit;

  /// No description provided for @permDebtPayments.
  ///
  /// In en, this message translates to:
  /// **'Take debt payments'**
  String get permDebtPayments;

  /// No description provided for @permDebtAdjust.
  ///
  /// In en, this message translates to:
  /// **'Write debts by hand (manual debt, opening balance, reversal)'**
  String get permDebtAdjust;

  /// No description provided for @permReturns.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get permReturns;

  /// No description provided for @permVoidInvoices.
  ///
  /// In en, this message translates to:
  /// **'Void invoices'**
  String get permVoidInvoices;

  /// No description provided for @permDeleteInvoices.
  ///
  /// In en, this message translates to:
  /// **'Delete invoices and archive a year'**
  String get permDeleteInvoices;

  /// No description provided for @permViewCostProfit.
  ///
  /// In en, this message translates to:
  /// **'See cost and profit'**
  String get permViewCostProfit;

  /// No description provided for @permViewStatistics.
  ///
  /// In en, this message translates to:
  /// **'See the statistics'**
  String get permViewStatistics;

  /// No description provided for @permViewArchive.
  ///
  /// In en, this message translates to:
  /// **'Open the invoices'**
  String get permViewArchive;

  /// No description provided for @permManageProducts.
  ///
  /// In en, this message translates to:
  /// **'Edit and delete products'**
  String get permManageProducts;

  /// No description provided for @permBulkPriceCost.
  ///
  /// In en, this message translates to:
  /// **'Bulk price and cost changes'**
  String get permBulkPriceCost;

  /// No description provided for @permManageCustomers.
  ///
  /// In en, this message translates to:
  /// **'Edit customers and special prices'**
  String get permManageCustomers;

  /// No description provided for @permCardCodes.
  ///
  /// In en, this message translates to:
  /// **'Card codes (reveal, void, load)'**
  String get permCardCodes;

  /// No description provided for @permExpenses.
  ///
  /// In en, this message translates to:
  /// **'Record expenses'**
  String get permExpenses;

  /// No description provided for @permShifts.
  ///
  /// In en, this message translates to:
  /// **'Open their own shift'**
  String get permShifts;

  /// No description provided for @permCashInOut.
  ///
  /// In en, this message translates to:
  /// **'Cash in and cash out'**
  String get permCashInOut;

  /// No description provided for @permManageShifts.
  ///
  /// In en, this message translates to:
  /// **'Close other people\'s shifts, see the expected cash, correct a shift'**
  String get permManageShifts;

  /// No description provided for @permSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get permSettings;

  /// No description provided for @permBackupRestore.
  ///
  /// In en, this message translates to:
  /// **'Backup, restore and archive files'**
  String get permBackupRestore;

  /// No description provided for @permManageUsers.
  ///
  /// In en, this message translates to:
  /// **'Manage users and permissions'**
  String get permManageUsers;

  /// No description provided for @userLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Who is selling?'**
  String get userLoginTitle;

  /// No description provided for @userLoginPin.
  ///
  /// In en, this message translates to:
  /// **'PIN of {name}'**
  String userLoginPin(String name);

  /// No description provided for @userLoginBack.
  ///
  /// In en, this message translates to:
  /// **'Another user'**
  String get userLoginBack;

  /// No description provided for @userSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch user'**
  String get userSwitch;

  /// No description provided for @overrideTitle.
  ///
  /// In en, this message translates to:
  /// **'Not allowed'**
  String get overrideTitle;

  /// No description provided for @overrideMessage.
  ///
  /// In en, this message translates to:
  /// **'{user} does not have this permission: {action}'**
  String overrideMessage(String user, String action);

  /// No description provided for @overrideOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can do this.'**
  String get overrideOwnerOnly;

  /// No description provided for @overrideHint.
  ///
  /// In en, this message translates to:
  /// **'A manager or the owner can allow it this once with their PIN.'**
  String get overrideHint;

  /// No description provided for @overrideAskManager.
  ///
  /// In en, this message translates to:
  /// **'Ask a manager'**
  String get overrideAskManager;

  /// No description provided for @overrideApprover.
  ///
  /// In en, this message translates to:
  /// **'Who allows it'**
  String get overrideApprover;

  /// No description provided for @overrideAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get overrideAllow;

  /// No description provided for @auditUserCreate.
  ///
  /// In en, this message translates to:
  /// **'User added'**
  String get auditUserCreate;

  /// No description provided for @auditUserUpdate.
  ///
  /// In en, this message translates to:
  /// **'User changed'**
  String get auditUserUpdate;

  /// No description provided for @auditUserPinSet.
  ///
  /// In en, this message translates to:
  /// **'User PIN changed'**
  String get auditUserPinSet;

  /// No description provided for @auditUserDeactivate.
  ///
  /// In en, this message translates to:
  /// **'User deactivated'**
  String get auditUserDeactivate;

  /// No description provided for @auditUserActivate.
  ///
  /// In en, this message translates to:
  /// **'User activated'**
  String get auditUserActivate;

  /// No description provided for @auditUserRemove.
  ///
  /// In en, this message translates to:
  /// **'User removed'**
  String get auditUserRemove;

  /// No description provided for @auditRoleChange.
  ///
  /// In en, this message translates to:
  /// **'Permissions changed'**
  String get auditRoleChange;

  /// No description provided for @auditManagerOverride.
  ///
  /// In en, this message translates to:
  /// **'Allowed by a manager'**
  String get auditManagerOverride;

  /// No description provided for @auditShiftOpen.
  ///
  /// In en, this message translates to:
  /// **'Shift opened'**
  String get auditShiftOpen;

  /// No description provided for @auditShiftClose.
  ///
  /// In en, this message translates to:
  /// **'Shift closed'**
  String get auditShiftClose;

  /// No description provided for @auditCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash in'**
  String get auditCashIn;

  /// No description provided for @auditCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash out'**
  String get auditCashOut;

  /// No description provided for @auditShiftAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Closed shift corrected'**
  String get auditShiftAdjustment;

  /// No description provided for @auditShiftSettings.
  ///
  /// In en, this message translates to:
  /// **'Shift settings changed'**
  String get auditShiftSettings;

  /// No description provided for @auditDeviceIdentity.
  ///
  /// In en, this message translates to:
  /// **'Device name or number prefix changed'**
  String get auditDeviceIdentity;

  /// No description provided for @licenseFeatureUsers.
  ///
  /// In en, this message translates to:
  /// **'Users & permissions'**
  String get licenseFeatureUsers;

  /// No description provided for @licenseFeatureShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts & cash drawer'**
  String get licenseFeatureShifts;

  /// No description provided for @usersSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Who uses the app, their PINs and what each one may do'**
  String get usersSettingsHint;

  /// No description provided for @usersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No users} =1{1 user} other{{count} users}}'**
  String usersCount(int count);

  /// No description provided for @usersPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to manage the users.'**
  String get usersPinReason;

  /// No description provided for @usersOwnerIntro.
  ///
  /// In en, this message translates to:
  /// **'The first user is the owner. The owner signs in with the shop\'s PIN — the PIN you use today keeps working.'**
  String get usersOwnerIntro;

  /// No description provided for @usersOwnerName.
  ///
  /// In en, this message translates to:
  /// **'Owner\'s name'**
  String get usersOwnerName;

  /// No description provided for @usersSingleNote.
  ///
  /// In en, this message translates to:
  /// **'The app asks who is using it only when two or more users can sign in. Until then nothing changes.'**
  String get usersSingleNote;

  /// No description provided for @usersAdd.
  ///
  /// In en, this message translates to:
  /// **'Add user'**
  String get usersAdd;

  /// No description provided for @usersRoles.
  ///
  /// In en, this message translates to:
  /// **'Roles and permissions'**
  String get usersRoles;

  /// No description provided for @usersStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get usersStopped;

  /// No description provided for @usersShopPin.
  ///
  /// In en, this message translates to:
  /// **'Shop PIN'**
  String get usersShopPin;

  /// No description provided for @usersSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get usersSignedIn;

  /// No description provided for @usersOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only an owner can change an owner.'**
  String get usersOwnerOnly;

  /// No description provided for @usersPinRemoveRefused.
  ///
  /// In en, this message translates to:
  /// **'The owner signs in with this PIN, so it cannot be removed while the shop has other users.'**
  String get usersPinRemoveRefused;

  /// No description provided for @usersPinOwners.
  ///
  /// In en, this message translates to:
  /// **'The owner signs in with it'**
  String get usersPinOwners;

  /// No description provided for @userFormNew.
  ///
  /// In en, this message translates to:
  /// **'New user'**
  String get userFormNew;

  /// No description provided for @userFormEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit user'**
  String get userFormEdit;

  /// No description provided for @userFormName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get userFormName;

  /// No description provided for @userFormNameTaken.
  ///
  /// In en, this message translates to:
  /// **'Another user already has this name'**
  String get userFormNameTaken;

  /// No description provided for @userFormRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get userFormRole;

  /// No description provided for @userFormActive.
  ///
  /// In en, this message translates to:
  /// **'Can sign in'**
  String get userFormActive;

  /// No description provided for @userFormActiveHint.
  ///
  /// In en, this message translates to:
  /// **'Switch off to stop this user without removing them'**
  String get userFormActiveHint;

  /// No description provided for @userFormColor.
  ///
  /// In en, this message translates to:
  /// **'Tile colour'**
  String get userFormColor;

  /// No description provided for @userFormInitials.
  ///
  /// In en, this message translates to:
  /// **'Letters on the tile (optional)'**
  String get userFormInitials;

  /// No description provided for @userFormNewPin.
  ///
  /// In en, this message translates to:
  /// **'New PIN'**
  String get userFormNewPin;

  /// No description provided for @userFormPinTitle.
  ///
  /// In en, this message translates to:
  /// **'New PIN for {name}'**
  String userFormPinTitle(String name);

  /// No description provided for @userFormOwnerPin.
  ///
  /// In en, this message translates to:
  /// **'The owner signs in with the shop PIN. Change it in Settings → Security → PIN lock.'**
  String get userFormOwnerPin;

  /// No description provided for @userFormOwnerLocked.
  ///
  /// In en, this message translates to:
  /// **'The owner cannot be stopped, removed or given another role.'**
  String get userFormOwnerLocked;

  /// No description provided for @userFormRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove user'**
  String get userFormRemove;

  /// No description provided for @userFormRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String userFormRemoveTitle(String name);

  /// No description provided for @userFormRemoveMessage.
  ///
  /// In en, this message translates to:
  /// **'They will no longer be able to sign in. Everything they did keeps their name.'**
  String get userFormRemoveMessage;

  /// No description provided for @userFormSelf.
  ///
  /// In en, this message translates to:
  /// **'You are signed in as this user: ask another user to do this.'**
  String get userFormSelf;

  /// No description provided for @userFormRemoved.
  ///
  /// In en, this message translates to:
  /// **'User removed'**
  String get userFormRemoved;

  /// No description provided for @roleEditNew.
  ///
  /// In en, this message translates to:
  /// **'New role'**
  String get roleEditNew;

  /// No description provided for @roleEditAdd.
  ///
  /// In en, this message translates to:
  /// **'Add role'**
  String get roleEditAdd;

  /// No description provided for @roleEditName.
  ///
  /// In en, this message translates to:
  /// **'Role name'**
  String get roleEditName;

  /// No description provided for @roleEditOwnerNote.
  ///
  /// In en, this message translates to:
  /// **'The owner may do everything. This role cannot be changed.'**
  String get roleEditOwnerNote;

  /// No description provided for @roleEditPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get roleEditPermissions;

  /// No description provided for @roleEditDiscountMax.
  ///
  /// In en, this message translates to:
  /// **'Largest discount (%)'**
  String get roleEditDiscountMax;

  /// No description provided for @roleEditDiscountHint.
  ///
  /// In en, this message translates to:
  /// **'100 = no limit'**
  String get roleEditDiscountHint;

  /// No description provided for @roleEditDiscountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a number from 0 to 100'**
  String get roleEditDiscountInvalid;

  /// No description provided for @roleEditReset.
  ///
  /// In en, this message translates to:
  /// **'Reset to defaults'**
  String get roleEditReset;

  /// No description provided for @roleEditDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete role'**
  String get roleEditDelete;

  /// No description provided for @roleEditDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete the role \"{name}\"?'**
  String roleEditDeleteTitle(String name);

  /// No description provided for @roleEditInUse.
  ///
  /// In en, this message translates to:
  /// **'Users still have this role. Give them another role first.'**
  String get roleEditInUse;

  /// No description provided for @roleEditSummary.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{{allowed} of 1 permission} other{{allowed} of {total} permissions}}'**
  String roleEditSummary(int allowed, int total);

  /// No description provided for @roleEditAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get roleEditAll;

  /// No description provided for @shiftTitle.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get shiftTitle;

  /// No description provided for @shiftsTitle.
  ///
  /// In en, this message translates to:
  /// **'Shifts'**
  String get shiftsTitle;

  /// No description provided for @shiftNone.
  ///
  /// In en, this message translates to:
  /// **'No shift open'**
  String get shiftNone;

  /// No description provided for @shiftOpenSince.
  ///
  /// In en, this message translates to:
  /// **'Open since {time}'**
  String shiftOpenSince(String time);

  /// No description provided for @shiftNumber.
  ///
  /// In en, this message translates to:
  /// **'Shift {number}'**
  String shiftNumber(String number);

  /// No description provided for @shiftOpenAction.
  ///
  /// In en, this message translates to:
  /// **'Open shift'**
  String get shiftOpenAction;

  /// No description provided for @shiftOpenTitle.
  ///
  /// In en, this message translates to:
  /// **'Open a shift'**
  String get shiftOpenTitle;

  /// No description provided for @shiftOpeningCash.
  ///
  /// In en, this message translates to:
  /// **'Opening cash'**
  String get shiftOpeningCash;

  /// No description provided for @shiftOpeningCashIn.
  ///
  /// In en, this message translates to:
  /// **'Opening cash ({currency})'**
  String shiftOpeningCashIn(String currency);

  /// No description provided for @shiftOpeningHint.
  ///
  /// In en, this message translates to:
  /// **'The cash that is in the drawer now. Leave it empty for none.'**
  String get shiftOpeningHint;

  /// No description provided for @shiftAlreadyOpen.
  ///
  /// In en, this message translates to:
  /// **'A shift is already open.'**
  String get shiftAlreadyOpen;

  /// No description provided for @shiftOpened.
  ///
  /// In en, this message translates to:
  /// **'Shift opened'**
  String get shiftOpened;

  /// No description provided for @shiftCloseAction.
  ///
  /// In en, this message translates to:
  /// **'Close shift'**
  String get shiftCloseAction;

  /// No description provided for @shiftCloseTitle.
  ///
  /// In en, this message translates to:
  /// **'Close the shift'**
  String get shiftCloseTitle;

  /// No description provided for @shiftCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash in'**
  String get shiftCashIn;

  /// No description provided for @shiftCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash out'**
  String get shiftCashOut;

  /// No description provided for @shiftReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Write the reason'**
  String get shiftReasonRequired;

  /// No description provided for @shiftCashInSaved.
  ///
  /// In en, this message translates to:
  /// **'Cash in recorded'**
  String get shiftCashInSaved;

  /// No description provided for @shiftCashOutSaved.
  ///
  /// In en, this message translates to:
  /// **'Cash out recorded'**
  String get shiftCashOutSaved;

  /// No description provided for @shiftHistory.
  ///
  /// In en, this message translates to:
  /// **'All shifts'**
  String get shiftHistory;

  /// No description provided for @shiftStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get shiftStatusOpen;

  /// No description provided for @shiftStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get shiftStatusClosed;

  /// No description provided for @shiftExpected.
  ///
  /// In en, this message translates to:
  /// **'Expected'**
  String get shiftExpected;

  /// No description provided for @shiftCounted.
  ///
  /// In en, this message translates to:
  /// **'Counted'**
  String get shiftCounted;

  /// No description provided for @shiftDifference.
  ///
  /// In en, this message translates to:
  /// **'Over / short'**
  String get shiftDifference;

  /// No description provided for @shiftOver.
  ///
  /// In en, this message translates to:
  /// **'Over {amount}'**
  String shiftOver(String amount);

  /// No description provided for @shiftShort.
  ///
  /// In en, this message translates to:
  /// **'Short {amount}'**
  String shiftShort(String amount);

  /// No description provided for @shiftExact.
  ///
  /// In en, this message translates to:
  /// **'Exact'**
  String get shiftExact;

  /// No description provided for @shiftCountedIn.
  ///
  /// In en, this message translates to:
  /// **'Counted cash ({currency})'**
  String shiftCountedIn(String currency);

  /// No description provided for @shiftCountByNotes.
  ///
  /// In en, this message translates to:
  /// **'Count by notes'**
  String get shiftCountByNotes;

  /// No description provided for @shiftCountAsAmount.
  ///
  /// In en, this message translates to:
  /// **'Type the total'**
  String get shiftCountAsAmount;

  /// No description provided for @shiftCountTotal.
  ///
  /// In en, this message translates to:
  /// **'Total {amount}'**
  String shiftCountTotal(String amount);

  /// No description provided for @shiftCountRequired.
  ///
  /// In en, this message translates to:
  /// **'Count the cash in {currency}'**
  String shiftCountRequired(String currency);

  /// No description provided for @shiftCountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter what was counted (0 for none)'**
  String get shiftCountInvalid;

  /// No description provided for @shiftCloseConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Close the shift?'**
  String get shiftCloseConfirmTitle;

  /// No description provided for @shiftCloseConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'A closed shift cannot be changed. A mistake found later is recorded as an adjustment.'**
  String get shiftCloseConfirmBody;

  /// No description provided for @shiftClosedMessage.
  ///
  /// In en, this message translates to:
  /// **'Shift closed'**
  String get shiftClosedMessage;

  /// No description provided for @shiftBlindNote.
  ///
  /// In en, this message translates to:
  /// **'Blind close: the expected cash is shown once the count is confirmed.'**
  String get shiftBlindNote;

  /// No description provided for @shiftNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get shiftNoteLabel;

  /// No description provided for @shiftTotalDifference.
  ///
  /// In en, this message translates to:
  /// **'Total over / short'**
  String get shiftTotalDifference;

  /// No description provided for @shiftReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Shift report'**
  String get shiftReportTitle;

  /// No description provided for @shiftReportUser.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get shiftReportUser;

  /// No description provided for @shiftReportOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get shiftReportOpened;

  /// No description provided for @shiftReportClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get shiftReportClosed;

  /// No description provided for @shiftReportClosedBy.
  ///
  /// In en, this message translates to:
  /// **'Closed by'**
  String get shiftReportClosedBy;

  /// No description provided for @shiftReportCreditSales.
  ///
  /// In en, this message translates to:
  /// **'Of which on credit'**
  String get shiftReportCreditSales;

  /// No description provided for @shiftReportDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get shiftReportDiscounts;

  /// No description provided for @shiftReportVoids.
  ///
  /// In en, this message translates to:
  /// **'Voided invoices'**
  String get shiftReportVoids;

  /// No description provided for @shiftReportPayments.
  ///
  /// In en, this message translates to:
  /// **'Debt payments'**
  String get shiftReportPayments;

  /// No description provided for @shiftReportMovements.
  ///
  /// In en, this message translates to:
  /// **'Cash in and out'**
  String get shiftReportMovements;

  /// No description provided for @shiftReportAdjustments.
  ///
  /// In en, this message translates to:
  /// **'Adjustments'**
  String get shiftReportAdjustments;

  /// No description provided for @shiftReportBlind.
  ///
  /// In en, this message translates to:
  /// **'Blind close'**
  String get shiftReportBlind;

  /// No description provided for @shiftReportWithCount.
  ///
  /// In en, this message translates to:
  /// **'{label} ({count})'**
  String shiftReportWithCount(String label, String count);

  /// No description provided for @shiftReportA4.
  ///
  /// In en, this message translates to:
  /// **'On A4 paper'**
  String get shiftReportA4;

  /// No description provided for @shiftAdjustAction.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get shiftAdjustAction;

  /// No description provided for @shiftAdjustTitle.
  ///
  /// In en, this message translates to:
  /// **'Correct this shift'**
  String get shiftAdjustTitle;

  /// No description provided for @shiftAdjustMore.
  ///
  /// In en, this message translates to:
  /// **'More cash than counted'**
  String get shiftAdjustMore;

  /// No description provided for @shiftAdjustLess.
  ///
  /// In en, this message translates to:
  /// **'Less cash than counted'**
  String get shiftAdjustLess;

  /// No description provided for @shiftAdjustSaved.
  ///
  /// In en, this message translates to:
  /// **'Adjustment recorded'**
  String get shiftAdjustSaved;

  /// No description provided for @shiftAdjustedDifference.
  ///
  /// In en, this message translates to:
  /// **'Over / short after adjustments'**
  String get shiftAdjustedDifference;

  /// No description provided for @shiftApprovedBy.
  ///
  /// In en, this message translates to:
  /// **'Allowed by {name}'**
  String shiftApprovedBy(String name);

  /// No description provided for @shiftFilterEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get shiftFilterEveryone;

  /// No description provided for @shiftListEmpty.
  ///
  /// In en, this message translates to:
  /// **'No shifts here'**
  String get shiftListEmpty;

  /// No description provided for @shiftNoUser.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get shiftNoUser;

  /// No description provided for @shiftSaleBanner.
  ///
  /// In en, this message translates to:
  /// **'No shift is open'**
  String get shiftSaleBanner;

  /// No description provided for @shiftSalePromptBody.
  ///
  /// In en, this message translates to:
  /// **'Open a shift now, or save this sale without one.'**
  String get shiftSalePromptBody;

  /// No description provided for @shiftSaleForbidBody.
  ///
  /// In en, this message translates to:
  /// **'A sale cannot be saved without an open shift.'**
  String get shiftSaleForbidBody;

  /// No description provided for @shiftSaleWithout.
  ///
  /// In en, this message translates to:
  /// **'Sell without a shift'**
  String get shiftSaleWithout;

  /// No description provided for @shiftSettingsUse.
  ///
  /// In en, this message translates to:
  /// **'Use shifts'**
  String get shiftSettingsUse;

  /// No description provided for @shiftSettingsUseHint.
  ///
  /// In en, this message translates to:
  /// **'Open a shift with the cash in the drawer, count it when closing, and see what is over or short.'**
  String get shiftSettingsUseHint;

  /// No description provided for @shiftSettingsBlind.
  ///
  /// In en, this message translates to:
  /// **'Blind close'**
  String get shiftSettingsBlind;

  /// No description provided for @shiftSettingsBlindHint.
  ///
  /// In en, this message translates to:
  /// **'The expected cash is not shown until the count is confirmed.'**
  String get shiftSettingsBlindHint;

  /// No description provided for @shiftSettingsNoShift.
  ///
  /// In en, this message translates to:
  /// **'Selling with no shift open'**
  String get shiftSettingsNoShift;

  /// No description provided for @shiftNoShiftPrompt.
  ///
  /// In en, this message translates to:
  /// **'Ask to open one'**
  String get shiftNoShiftPrompt;

  /// No description provided for @shiftNoShiftForbid.
  ///
  /// In en, this message translates to:
  /// **'Do not allow the sale'**
  String get shiftNoShiftForbid;

  /// No description provided for @shiftSettingsDenominations.
  ///
  /// In en, this message translates to:
  /// **'Notes and coins for counting'**
  String get shiftSettingsDenominations;

  /// No description provided for @shiftSettingsDenominationsHint.
  ///
  /// In en, this message translates to:
  /// **'What is offered when the drawer is counted by notes.'**
  String get shiftSettingsDenominationsHint;

  /// No description provided for @shiftDenominationsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a note or coin'**
  String get shiftDenominationsAdd;

  /// No description provided for @shiftDenominationsValue.
  ///
  /// In en, this message translates to:
  /// **'Value ({currency})'**
  String shiftDenominationsValue(String currency);

  /// No description provided for @shiftDenominationsReset.
  ///
  /// In en, this message translates to:
  /// **'Back to the defaults'**
  String get shiftDenominationsReset;

  /// No description provided for @shiftDenominationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No notes: this currency is counted as one amount.'**
  String get shiftDenominationsEmpty;

  /// No description provided for @shiftDenominationInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a value greater than zero'**
  String get shiftDenominationInvalid;

  /// No description provided for @shiftDenominationExists.
  ///
  /// In en, this message translates to:
  /// **'Already in the list'**
  String get shiftDenominationExists;

  /// No description provided for @shiftDailyOpenNow.
  ///
  /// In en, this message translates to:
  /// **'still open'**
  String get shiftDailyOpenNow;

  /// No description provided for @gateDiscountLimit.
  ///
  /// In en, this message translates to:
  /// **'Your limit: {percent}%'**
  String gateDiscountLimit(String percent);

  /// No description provided for @gateDiscountOver.
  ///
  /// In en, this message translates to:
  /// **'Above your limit ({percent}%). A manager must allow it.'**
  String gateDiscountOver(String percent);

  /// No description provided for @gateDiscountNeedsManager.
  ///
  /// In en, this message translates to:
  /// **'A manager must allow a discount.'**
  String get gateDiscountNeedsManager;

  /// No description provided for @gateDiscountDetail.
  ///
  /// In en, this message translates to:
  /// **'Discount {percent}%'**
  String gateDiscountDetail(String percent);

  /// No description provided for @userReportTitle.
  ///
  /// In en, this message translates to:
  /// **'By user'**
  String get userReportTitle;

  /// No description provided for @userReportNoUser.
  ///
  /// In en, this message translates to:
  /// **'No user'**
  String get userReportNoUser;

  /// No description provided for @userReportEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded in this period'**
  String get userReportEmpty;

  /// No description provided for @userReportReturns.
  ///
  /// In en, this message translates to:
  /// **'Returns: {count} · {amount}'**
  String userReportReturns(String count, String amount);

  /// No description provided for @userReportDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts: {count} · {amount}'**
  String userReportDiscounts(String count, String amount);

  /// No description provided for @userReportVoids.
  ///
  /// In en, this message translates to:
  /// **'Voided: {count} · {amount}'**
  String userReportVoids(String count, String amount);

  /// No description provided for @userReportShifts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 shift} other{{count} shifts}}'**
  String userReportShifts(int n, String count);

  /// No description provided for @userReportOver.
  ///
  /// In en, this message translates to:
  /// **'Over: {amount}'**
  String userReportOver(String amount);

  /// No description provided for @userReportShort.
  ///
  /// In en, this message translates to:
  /// **'Short: {amount}'**
  String userReportShort(String amount);

  /// No description provided for @userReportBalanced.
  ///
  /// In en, this message translates to:
  /// **'Cash matched'**
  String get userReportBalanced;

  /// No description provided for @userReportArchivedNote.
  ///
  /// In en, this message translates to:
  /// **'Archived invoices are not in this table'**
  String get userReportArchivedNote;

  /// No description provided for @auditUserBy.
  ///
  /// In en, this message translates to:
  /// **'By {name}'**
  String auditUserBy(String name);

  /// No description provided for @auditUserFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All users'**
  String get auditUserFilterAll;

  /// No description provided for @auditUserRole.
  ///
  /// In en, this message translates to:
  /// **'Role: {role}'**
  String auditUserRole(String role);

  /// No description provided for @auditUserApprovedBy.
  ///
  /// In en, this message translates to:
  /// **'Allowed by {name}'**
  String auditUserApprovedBy(String name);

  /// No description provided for @auditUserFor.
  ///
  /// In en, this message translates to:
  /// **'User: {name}'**
  String auditUserFor(String name);

  /// No description provided for @auditUserShiftNo.
  ///
  /// In en, this message translates to:
  /// **'Shift {no}'**
  String auditUserShiftNo(String no);

  /// No description provided for @auditUserClosedBy.
  ///
  /// In en, this message translates to:
  /// **'Closed by {name}'**
  String auditUserClosedBy(String name);

  /// No description provided for @auditUserOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening cash: {amounts}'**
  String auditUserOpening(String amounts);

  /// No description provided for @auditUserDifference.
  ///
  /// In en, this message translates to:
  /// **'Over/short: {amounts}'**
  String auditUserDifference(String amounts);

  /// No description provided for @auditUserBlind.
  ///
  /// In en, this message translates to:
  /// **'Blind close'**
  String get auditUserBlind;

  /// No description provided for @auditUserRoleAdded.
  ///
  /// In en, this message translates to:
  /// **'New role'**
  String get auditUserRoleAdded;

  /// No description provided for @auditUserRoleDeleted.
  ///
  /// In en, this message translates to:
  /// **'Role deleted'**
  String get auditUserRoleDeleted;

  /// No description provided for @auditUserPermsOn.
  ///
  /// In en, this message translates to:
  /// **'Allowed: {list}'**
  String auditUserPermsOn(String list);

  /// No description provided for @auditUserPermsOff.
  ///
  /// In en, this message translates to:
  /// **'No longer allowed: {list}'**
  String auditUserPermsOff(String list);

  /// No description provided for @auditUserDiscountMax.
  ///
  /// In en, this message translates to:
  /// **'Max discount: {percent}%'**
  String auditUserDiscountMax(String percent);

  /// No description provided for @auditUserOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Owner-only action'**
  String get auditUserOwnerOnly;

  /// No description provided for @shiftSettingsCloseFirst.
  ///
  /// In en, this message translates to:
  /// **'Close the open shift first'**
  String get shiftSettingsCloseFirst;

  /// No description provided for @deviceTitle.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get deviceTitle;

  /// No description provided for @deviceTileHint.
  ///
  /// In en, this message translates to:
  /// **'Its name and the prefix of its numbers'**
  String get deviceTileHint;

  /// No description provided for @deviceName.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get deviceName;

  /// No description provided for @deviceNameHint.
  ///
  /// In en, this message translates to:
  /// **'For example: Counter 1'**
  String get deviceNameHint;

  /// No description provided for @deviceNameNone.
  ///
  /// In en, this message translates to:
  /// **'No name'**
  String get deviceNameNone;

  /// No description provided for @deviceNameHelp.
  ///
  /// In en, this message translates to:
  /// **'A name of your choice, to tell this phone from the shop\'s other ones.'**
  String get deviceNameHelp;

  /// No description provided for @devicePrefix.
  ///
  /// In en, this message translates to:
  /// **'Number prefix'**
  String get devicePrefix;

  /// No description provided for @devicePrefixNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get devicePrefixNone;

  /// No description provided for @devicePrefixHelp.
  ///
  /// In en, this message translates to:
  /// **'Up to 4 Latin letters or digits, for example B. It goes before the numbers of the new invoices, returns and receipts of this phone: B-123. Numbers already given do not change. Leave it empty for numbers without a prefix.'**
  String get devicePrefixHelp;

  /// No description provided for @devicePrefixInvalid.
  ///
  /// In en, this message translates to:
  /// **'Latin letters and digits only, 4 at most'**
  String get devicePrefixInvalid;

  /// No description provided for @devicePrefixExample.
  ///
  /// In en, this message translates to:
  /// **'New numbers: {example}'**
  String devicePrefixExample(String example);

  /// No description provided for @deviceId.
  ///
  /// In en, this message translates to:
  /// **'Device ID'**
  String get deviceId;

  /// No description provided for @deviceIdCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get deviceIdCopy;

  /// No description provided for @deviceIdCopied.
  ///
  /// In en, this message translates to:
  /// **'Device ID copied'**
  String get deviceIdCopied;

  /// No description provided for @deviceCashierLabel.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get deviceCashierLabel;

  /// No description provided for @deviceShowCashierName.
  ///
  /// In en, this message translates to:
  /// **'Cashier name'**
  String get deviceShowCashierName;

  /// No description provided for @auditDeviceHub.
  ///
  /// In en, this message translates to:
  /// **'Sharing between devices turned on or off'**
  String get auditDeviceHub;

  /// No description provided for @auditDevicePair.
  ///
  /// In en, this message translates to:
  /// **'Device added to the shop'**
  String get auditDevicePair;

  /// No description provided for @auditDeviceRevoke.
  ///
  /// In en, this message translates to:
  /// **'Device removed from the shop'**
  String get auditDeviceRevoke;

  /// No description provided for @auditDeviceJoin.
  ///
  /// In en, this message translates to:
  /// **'This device joined a shop'**
  String get auditDeviceJoin;

  /// No description provided for @auditDeviceLeave.
  ///
  /// In en, this message translates to:
  /// **'This device left the shop'**
  String get auditDeviceLeave;

  /// No description provided for @hubOnlyMessage.
  ///
  /// In en, this message translates to:
  /// **'This is changed on the main device only. Open it there.'**
  String get hubOnlyMessage;

  /// No description provided for @hubOnlyCredit.
  ///
  /// In en, this message translates to:
  /// **'Debts are kept on the main device: a sale on credit, a part payment or a refund onto the account is made there. This device sells for cash, paid in full.'**
  String get hubOnlyCredit;

  /// No description provided for @hubOnlyRenewal.
  ///
  /// In en, this message translates to:
  /// **'A customer\'s card or account is renewed — or its renewal taken back — on the main device.'**
  String get hubOnlyRenewal;

  /// No description provided for @hubOnlyCardStock.
  ///
  /// In en, this message translates to:
  /// **'Card stock is managed on the main device: codes are loaded, voided and returned to stock there.'**
  String get hubOnlyCardStock;

  /// No description provided for @hubOnlyOtherDevice.
  ///
  /// In en, this message translates to:
  /// **'This invoice was made on another device. It is voided or returned on the main device.'**
  String get hubOnlyOtherDevice;

  /// No description provided for @hubOnlyDeleteInvoices.
  ///
  /// In en, this message translates to:
  /// **'Invoices are deleted on the main device only. This device keeps the copy the main device sends it.'**
  String get hubOnlyDeleteInvoices;

  /// No description provided for @hubOnlyBanner.
  ///
  /// In en, this message translates to:
  /// **'Changed on the main device only'**
  String get hubOnlyBanner;

  /// No description provided for @pairedNoRestore.
  ///
  /// In en, this message translates to:
  /// **'This device shares its data with other devices of the shop. A backup cannot be restored here: the other devices would never learn of it. First remove the other devices (or make this device leave the shop), then restore.'**
  String get pairedNoRestore;

  /// No description provided for @pairedNoArchive.
  ///
  /// In en, this message translates to:
  /// **'This device shares its data with other devices of the shop. A year cannot be archived here: the other devices would keep its invoices. First remove the other devices (or make this device leave the shop), then archive.'**
  String get pairedNoArchive;

  /// No description provided for @syncHubNoticeTitle.
  ///
  /// In en, this message translates to:
  /// **'Souqi — main device'**
  String get syncHubNoticeTitle;

  /// No description provided for @syncHubNoticeText.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s other devices sync with this phone over the Wi-Fi.'**
  String get syncHubNoticeText;

  /// No description provided for @syncHubNoticeChannel.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync'**
  String get syncHubNoticeChannel;

  /// No description provided for @syncDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync'**
  String get syncDevicesTitle;

  /// No description provided for @syncPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to manage the shop\'s devices.'**
  String get syncPinReason;

  /// No description provided for @syncTileAlone.
  ///
  /// In en, this message translates to:
  /// **'This phone works on its own'**
  String get syncTileAlone;

  /// No description provided for @syncTileHub.
  ///
  /// In en, this message translates to:
  /// **'This phone is the main device'**
  String get syncTileHub;

  /// No description provided for @syncTileClient.
  ///
  /// In en, this message translates to:
  /// **'This phone gets the shop\'s data from the main device'**
  String get syncTileClient;

  /// No description provided for @syncLanOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Souqi only talks to devices in your shop; it never connects to the internet.'**
  String get syncLanOnlyNote;

  /// No description provided for @syncAloneTitle.
  ///
  /// In en, this message translates to:
  /// **'Use Souqi on several phones'**
  String get syncAloneTitle;

  /// No description provided for @syncAloneIntro.
  ///
  /// In en, this message translates to:
  /// **'One phone is the shop\'s main device: it holds the shop\'s data. The other phones show that data and sell for cash. Everything stays on the shop\'s Wi-Fi.'**
  String get syncAloneIntro;

  /// No description provided for @syncMakeHub.
  ///
  /// In en, this message translates to:
  /// **'Make this phone the main device'**
  String get syncMakeHub;

  /// No description provided for @syncMakeHubHint.
  ///
  /// In en, this message translates to:
  /// **'For the phone that holds the shop\'s products, prices and customers.'**
  String get syncMakeHubHint;

  /// No description provided for @syncJoinShop.
  ///
  /// In en, this message translates to:
  /// **'Join a shop'**
  String get syncJoinShop;

  /// No description provided for @syncJoinShopHint.
  ///
  /// In en, this message translates to:
  /// **'For a second phone: it gets the shop\'s data from the main device.'**
  String get syncJoinShopHint;

  /// No description provided for @syncOneDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'License for one device'**
  String get syncOneDeviceTitle;

  /// No description provided for @syncOneDeviceText.
  ///
  /// In en, this message translates to:
  /// **'This shop\'s license is for one device. To use Souqi on more phones, ask for a license for more devices.'**
  String get syncOneDeviceText;

  /// No description provided for @syncMakeHubConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Make this phone the main device?'**
  String get syncMakeHubConfirmTitle;

  /// No description provided for @syncMakeHubConfirmText.
  ///
  /// In en, this message translates to:
  /// **'Nothing on this phone changes: it keeps all its data. The shop\'s other phones will get their data from it. While it shares, a notification stays on.'**
  String get syncMakeHubConfirmText;

  /// No description provided for @syncMakeHubConfirm.
  ///
  /// In en, this message translates to:
  /// **'Make main device'**
  String get syncMakeHubConfirm;

  /// No description provided for @syncNeedsLocalNetwork.
  ///
  /// In en, this message translates to:
  /// **'Souqi needs the phone\'s permission to reach devices on the shop\'s Wi-Fi. Allow it, then try again.'**
  String get syncNeedsLocalNetwork;

  /// No description provided for @syncHubListening.
  ///
  /// In en, this message translates to:
  /// **'The other phones reach it at {address}'**
  String syncHubListening(String address);

  /// No description provided for @syncHubNoWifi.
  ///
  /// In en, this message translates to:
  /// **'No Wi-Fi: connect this phone to the shop\'s Wi-Fi or turn on its hotspot.'**
  String get syncHubNoWifi;

  /// No description provided for @syncNotRunning.
  ///
  /// In en, this message translates to:
  /// **'Syncing is not running. Close Souqi and open it again.'**
  String get syncNotRunning;

  /// No description provided for @syncHubConnected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No other device is connected now} =1{1 device is connected now} other{{count} devices are connected now}}'**
  String syncHubConnected(int count);

  /// No description provided for @syncSeats.
  ///
  /// In en, this message translates to:
  /// **'Devices in use: {used} of {max}'**
  String syncSeats(int used, int max);

  /// No description provided for @syncSeatsFull.
  ///
  /// In en, this message translates to:
  /// **'Every device of your license is in use. Remove a device to add another.'**
  String get syncSeatsFull;

  /// No description provided for @syncDevicesSection.
  ///
  /// In en, this message translates to:
  /// **'Devices of the shop'**
  String get syncDevicesSection;

  /// No description provided for @syncThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get syncThisDevice;

  /// No description provided for @syncMainDevice.
  ///
  /// In en, this message translates to:
  /// **'Main device'**
  String get syncMainDevice;

  /// No description provided for @syncDeviceRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get syncDeviceRemoved;

  /// No description provided for @syncDeviceNoName.
  ///
  /// In en, this message translates to:
  /// **'Device without a name'**
  String get syncDeviceNoName;

  /// No description provided for @syncDeviceNo.
  ///
  /// In en, this message translates to:
  /// **'Device {number}'**
  String syncDeviceNo(int number);

  /// No description provided for @syncDevicePrefix.
  ///
  /// In en, this message translates to:
  /// **'Prefix {prefix}'**
  String syncDevicePrefix(String prefix);

  /// No description provided for @syncDeviceApp.
  ///
  /// In en, this message translates to:
  /// **'Souqi {version}'**
  String syncDeviceApp(String version);

  /// No description provided for @syncLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen {when}'**
  String syncLastSeen(String when);

  /// No description provided for @syncNeverSeen.
  ///
  /// In en, this message translates to:
  /// **'Not seen yet'**
  String get syncNeverSeen;

  /// No description provided for @syncAgoNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get syncAgoNow;

  /// No description provided for @syncAgoMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute ago} other{{count} minutes ago}}'**
  String syncAgoMinutes(int count);

  /// No description provided for @syncAgoHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String syncAgoHours(int count);

  /// No description provided for @syncAgoDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{yesterday} other{{count} days ago}}'**
  String syncAgoDays(int count);

  /// No description provided for @syncRemoveDevice.
  ///
  /// In en, this message translates to:
  /// **'Remove from the shop'**
  String get syncRemoveDevice;

  /// No description provided for @syncRemoveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove «{name}» from the shop?'**
  String syncRemoveConfirmTitle(String name);

  /// No description provided for @syncRemoveConfirmText.
  ///
  /// In en, this message translates to:
  /// **'It stops syncing. What it sold stays on it. Its place is free again for another device.'**
  String get syncRemoveConfirmText;

  /// No description provided for @syncRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get syncRemoveConfirm;

  /// No description provided for @syncRemovedDone.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was removed from the shop.'**
  String syncRemovedDone(String name);

  /// No description provided for @syncAddDevice.
  ///
  /// In en, this message translates to:
  /// **'Add a device'**
  String get syncAddDevice;

  /// No description provided for @syncAddNeedsWifi.
  ///
  /// In en, this message translates to:
  /// **'To add a device, connect this phone to the shop\'s Wi-Fi or turn on its hotspot.'**
  String get syncAddNeedsWifi;

  /// No description provided for @syncKeepReachableTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep the main device reachable'**
  String get syncKeepReachableTitle;

  /// No description provided for @syncKeepReachableText.
  ///
  /// In en, this message translates to:
  /// **'The other phones only get changes while Souqi runs on this phone, so its notification must stay on. If the phone has a battery saver that closes apps, exempt Souqi from it.'**
  String get syncKeepReachableText;

  /// No description provided for @syncStopSharing.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get syncStopSharing;

  /// No description provided for @syncStopSharingHint.
  ///
  /// In en, this message translates to:
  /// **'This phone works on its own again, with all its data.'**
  String get syncStopSharingHint;

  /// No description provided for @syncStopBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove the other devices first'**
  String get syncStopBlockedTitle;

  /// No description provided for @syncStopBlockedText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 other device is still part of the shop. Remove it from the shop first, then stop sharing.} other{{count} other devices are still part of the shop. Remove them from the shop first, then stop sharing.}}'**
  String syncStopBlockedText(int count);

  /// No description provided for @syncStopConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing?'**
  String get syncStopConfirmTitle;

  /// No description provided for @syncStopConfirmText.
  ///
  /// In en, this message translates to:
  /// **'This phone keeps all its data and works on its own again. No other phone can get the shop\'s data from it until you make it the main device again.'**
  String get syncStopConfirmText;

  /// No description provided for @syncClientHub.
  ///
  /// In en, this message translates to:
  /// **'Main device: {name}'**
  String syncClientHub(String name);

  /// No description provided for @syncHubAddress.
  ///
  /// In en, this message translates to:
  /// **'Address: {address}'**
  String syncHubAddress(String address);

  /// No description provided for @syncStateSearching.
  ///
  /// In en, this message translates to:
  /// **'Looking for the main device on the Wi-Fi…'**
  String get syncStateSearching;

  /// No description provided for @syncStateConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to the main device…'**
  String get syncStateConnecting;

  /// No description provided for @syncStateSyncing.
  ///
  /// In en, this message translates to:
  /// **'Getting the shop\'s changes…'**
  String get syncStateSyncing;

  /// No description provided for @syncStateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date with the main device.'**
  String get syncStateUpToDate;

  /// No description provided for @syncStateOffline.
  ///
  /// In en, this message translates to:
  /// **'The main device cannot be reached now. This phone keeps selling and tries again by itself. Check that both phones are on the shop\'s Wi-Fi.'**
  String get syncStateOffline;

  /// No description provided for @syncProblemRemoved.
  ///
  /// In en, this message translates to:
  /// **'This phone was removed from the shop on the main device, so it no longer gets changes. To use it in the shop again: leave the shop, then join again.'**
  String get syncProblemRemoved;

  /// No description provided for @syncProblemNotKnown.
  ///
  /// In en, this message translates to:
  /// **'The main device does not know this phone. It may have been set up again, or it stopped sharing. Leave the shop, then join again.'**
  String get syncProblemNotKnown;

  /// No description provided for @syncProblemBehind.
  ///
  /// In en, this message translates to:
  /// **'This phone was away for too long and missed too many changes. Leave the shop, then join again to get a fresh copy.'**
  String get syncProblemBehind;

  /// No description provided for @syncProblemUpdate.
  ///
  /// In en, this message translates to:
  /// **'This phone and the main device have different versions of Souqi. Update Souqi on the older one, then tap “Sync now”.'**
  String get syncProblemUpdate;

  /// No description provided for @syncProblemRechecking.
  ///
  /// In en, this message translates to:
  /// **'Asking the main device again…'**
  String get syncProblemRechecking;

  /// No description provided for @syncLastSynced.
  ///
  /// In en, this message translates to:
  /// **'Last synced {ago} ({time})'**
  String syncLastSynced(String ago, String time);

  /// No description provided for @syncNeverSynced.
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get syncNeverSynced;

  /// No description provided for @syncWaitingRows.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change is waiting to be applied} other{{count} changes are waiting to be applied}}'**
  String syncWaitingRows(int count);

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @syncLeaveShop.
  ///
  /// In en, this message translates to:
  /// **'Leave the shop'**
  String get syncLeaveShop;

  /// No description provided for @syncLeaveShopHint.
  ///
  /// In en, this message translates to:
  /// **'This phone works on its own again and keeps what it has.'**
  String get syncLeaveShopHint;

  /// No description provided for @syncLeaveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave the shop?'**
  String get syncLeaveConfirmTitle;

  /// No description provided for @syncLeaveConfirmText.
  ///
  /// In en, this message translates to:
  /// **'This phone keeps the copy of the shop it has now and the sales it made. It becomes a phone on its own again and no longer gets changes from the main device.'**
  String get syncLeaveConfirmText;

  /// No description provided for @syncLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get syncLeaveConfirm;

  /// No description provided for @syncAddScanHint.
  ///
  /// In en, this message translates to:
  /// **'On the other phone open Settings → Devices & sync → Join a shop, and scan this code.'**
  String get syncAddScanHint;

  /// No description provided for @syncAddTypedTitle.
  ///
  /// In en, this message translates to:
  /// **'Or type it in on the other phone'**
  String get syncAddTypedTitle;

  /// No description provided for @syncAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get syncAddressLabel;

  /// No description provided for @syncPortLabel.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get syncPortLabel;

  /// No description provided for @syncCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get syncCodeLabel;

  /// No description provided for @syncAddExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'This code works for {time} more, for one device.'**
  String syncAddExpiresIn(String time);

  /// No description provided for @syncAddExpired.
  ///
  /// In en, this message translates to:
  /// **'This code is over. Make a new one.'**
  String get syncAddExpired;

  /// No description provided for @syncAddUsed.
  ///
  /// In en, this message translates to:
  /// **'This code was used, but no device was added. Make a new one to try again.'**
  String get syncAddUsed;

  /// No description provided for @syncAddCopying.
  ///
  /// In en, this message translates to:
  /// **'Sending the shop\'s data to «{name}»… Keep both phones open.'**
  String syncAddCopying(String name);

  /// No description provided for @syncAddNotAdded.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was not added.'**
  String syncAddNotAdded(String name);

  /// No description provided for @syncAddAdded.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was added to the shop.'**
  String syncAddAdded(String name);

  /// No description provided for @syncNewCode.
  ///
  /// In en, this message translates to:
  /// **'New code'**
  String get syncNewCode;

  /// No description provided for @syncApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Add «{name}» to this shop?'**
  String syncApproveTitle(String name);

  /// No description provided for @syncApproveTitleModel.
  ///
  /// In en, this message translates to:
  /// **'Add «{name}» ({model}) to this shop?'**
  String syncApproveTitleModel(String name, String model);

  /// No description provided for @syncApproveText.
  ///
  /// In en, this message translates to:
  /// **'It gets a copy of the shop\'s data and can sell for cash. Only add a phone you know.'**
  String get syncApproveText;

  /// No description provided for @syncApproveAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get syncApproveAdd;

  /// No description provided for @syncApproveDeny.
  ///
  /// In en, this message translates to:
  /// **'Don\'t add'**
  String get syncApproveDeny;

  /// No description provided for @syncJoinIntro.
  ///
  /// In en, this message translates to:
  /// **'On the main device open Settings → Devices & sync → Add a device. Then scan the code it shows.'**
  String get syncJoinIntro;

  /// No description provided for @syncJoinScan.
  ///
  /// In en, this message translates to:
  /// **'Scan the code'**
  String get syncJoinScan;

  /// No description provided for @syncJoinType.
  ///
  /// In en, this message translates to:
  /// **'Type the code instead'**
  String get syncJoinType;

  /// No description provided for @syncJoinTypeHint.
  ///
  /// In en, this message translates to:
  /// **'Type what the main device shows under the code.'**
  String get syncJoinTypeHint;

  /// No description provided for @syncJoinPortHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty unless the main device shows another one'**
  String get syncJoinPortHint;

  /// No description provided for @syncJoinNotACode.
  ///
  /// In en, this message translates to:
  /// **'This is not the main device\'s code. Scan the code shown under “Add a device”.'**
  String get syncJoinNotACode;

  /// No description provided for @syncJoinTypedInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the address and the code: something is not right.'**
  String get syncJoinTypedInvalid;

  /// No description provided for @syncJoinConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace this phone\'s data?'**
  String get syncJoinConfirmTitle;

  /// No description provided for @syncJoinConfirmText.
  ///
  /// In en, this message translates to:
  /// **'Joining REPLACES this phone\'s data with the shop\'s. First a full backup of this phone is made and saved to Download/Souqi/Backups. Cancel keeps everything.'**
  String get syncJoinConfirmText;

  /// No description provided for @syncJoinBackUpAndJoin.
  ///
  /// In en, this message translates to:
  /// **'Back up and join'**
  String get syncJoinBackUpAndJoin;

  /// No description provided for @syncJoinBackupSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'The backup is saved'**
  String get syncJoinBackupSavedTitle;

  /// No description provided for @syncJoinBackupSavedText.
  ///
  /// In en, this message translates to:
  /// **'Everything that was on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Continue” replaces this phone\'s data with the shop\'s; Cancel keeps everything.'**
  String get syncJoinBackupSavedText;

  /// No description provided for @syncJoinBackupFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup could not be made, so this phone did not join. Nothing was changed.'**
  String get syncJoinBackupFailed;

  /// No description provided for @syncJoinProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'Joining the shop'**
  String get syncJoinProgressTitle;

  /// No description provided for @syncJoinStepAsking.
  ///
  /// In en, this message translates to:
  /// **'Waiting for “Add” on the main device'**
  String get syncJoinStepAsking;

  /// No description provided for @syncJoinStepCopying.
  ///
  /// In en, this message translates to:
  /// **'Getting the shop\'s data'**
  String get syncJoinStepCopying;

  /// No description provided for @syncJoinStepCopyingPercent.
  ///
  /// In en, this message translates to:
  /// **'Getting the shop\'s data — {percent}%'**
  String syncJoinStepCopyingPercent(int percent);

  /// No description provided for @syncJoinStepChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the copy'**
  String get syncJoinStepChecking;

  /// No description provided for @syncJoinStepReplacing.
  ///
  /// In en, this message translates to:
  /// **'Replacing this phone\'s data'**
  String get syncJoinStepReplacing;

  /// No description provided for @syncJoinKeepOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep both phones open and close to each other.'**
  String get syncJoinKeepOpen;

  /// No description provided for @syncJoinFailNotFound.
  ///
  /// In en, this message translates to:
  /// **'The main device did not answer. The code may be wrong or over, or the two phones are not on the same Wi-Fi. Nothing on this phone was changed.'**
  String get syncJoinFailNotFound;

  /// No description provided for @syncJoinFailDeclined.
  ///
  /// In en, this message translates to:
  /// **'The main device did not add this phone. Nothing on this phone was changed.'**
  String get syncJoinFailDeclined;

  /// No description provided for @syncJoinFailFull.
  ///
  /// In en, this message translates to:
  /// **'The shop has no free place for another device. Remove a device on the main device, or ask for a license for more devices. Nothing on this phone was changed.'**
  String get syncJoinFailFull;

  /// No description provided for @syncJoinFailVersion.
  ///
  /// In en, this message translates to:
  /// **'This phone and the main device have different versions of Souqi. Update Souqi on the older one and try again. Nothing on this phone was changed.'**
  String get syncJoinFailVersion;

  /// No description provided for @syncJoinFailLost.
  ///
  /// In en, this message translates to:
  /// **'The connection was lost before the shop\'s data arrived. Nothing on this phone was changed. Keep both phones close and try again.'**
  String get syncJoinFailLost;

  /// No description provided for @syncJoinFailOther.
  ///
  /// In en, this message translates to:
  /// **'Joining did not work. Nothing on this phone was changed.'**
  String get syncJoinFailOther;

  /// No description provided for @syncJoinAlreadyPaired.
  ///
  /// In en, this message translates to:
  /// **'This phone already belongs to a shop.'**
  String get syncJoinAlreadyPaired;

  /// No description provided for @syncJoinedTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone joined the shop'**
  String get syncJoinedTitle;

  /// No description provided for @syncJoinedText.
  ///
  /// In en, this message translates to:
  /// **'This phone now shows the data of «{shop}» and sells for cash. What it held before is in the backup in Download/Souqi/Backups.'**
  String syncJoinedText(String shop);

  /// No description provided for @syncJoinedTextNoName.
  ///
  /// In en, this message translates to:
  /// **'This phone now shows the shop\'s data and sells for cash. What it held before is in the backup in Download/Souqi/Backups.'**
  String get syncJoinedTextNoName;

  /// No description provided for @syncJoinFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Joining did not work'**
  String get syncJoinFailedTitle;

  /// No description provided for @syncJoinFailedText.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s data could not be replaced, so everything was put back as it was. Nothing was lost.'**
  String get syncJoinFailedText;

  /// No description provided for @syncChipSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get syncChipSynced;

  /// No description provided for @syncChipSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncChipSyncing;

  /// No description provided for @syncChipOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get syncChipOffline;

  /// No description provided for @syncChipAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get syncChipAttention;

  /// No description provided for @syncChipHub.
  ///
  /// In en, this message translates to:
  /// **'Main device · {count} connected'**
  String syncChipHub(int count);

  /// No description provided for @syncAddConnecting.
  ///
  /// In en, this message translates to:
  /// **'A phone is asking to join…'**
  String get syncAddConnecting;

  /// No description provided for @auditLinkRepair.
  ///
  /// In en, this message translates to:
  /// **'Old links in the log cleared (app update)'**
  String get auditLinkRepair;

  /// No description provided for @auditDetailLinks.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 link} other{{count} links}}'**
  String auditDetailLinks(int n, String count);

  /// No description provided for @hubOnlyCardCodes.
  ///
  /// In en, this message translates to:
  /// **'This device sells the cards the main device hands it. Stock is loaded and managed on the main device.'**
  String get hubOnlyCardCodes;

  /// No description provided for @hubOnlySettingsDetail.
  ///
  /// In en, this message translates to:
  /// **'The greyed settings belong to the whole shop. This device\'s own settings — printer, language, backup — are changed here.'**
  String get hubOnlySettingsDetail;

  /// No description provided for @hubOnlyPinChoose.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s PIN is chosen on the main device. Set one there first.'**
  String get hubOnlyPinChoose;

  /// No description provided for @hubOnlyPinForgot.
  ///
  /// In en, this message translates to:
  /// **'Forgot the PIN? It is reset on the main device.'**
  String get hubOnlyPinForgot;

  /// No description provided for @reportDeviceAll.
  ///
  /// In en, this message translates to:
  /// **'All devices'**
  String get reportDeviceAll;

  /// No description provided for @reportDeviceRemoved.
  ///
  /// In en, this message translates to:
  /// **'{device} (removed)'**
  String reportDeviceRemoved(String device);

  /// No description provided for @reportDeviceLine.
  ///
  /// In en, this message translates to:
  /// **'Device: {device}'**
  String reportDeviceLine(String device);

  /// No description provided for @reportDeviceOwnNote.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s figures only. The whole shop\'s figures are on the main device.'**
  String get reportDeviceOwnNote;

  /// No description provided for @reportDeviceShiftsNote.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s shifts only. The shifts of every device are on the main device.'**
  String get reportDeviceShiftsNote;

  /// No description provided for @reportDeviceBalancesNote.
  ///
  /// In en, this message translates to:
  /// **'Balances of the whole shop, as this phone last received them from the main device.'**
  String get reportDeviceBalancesNote;

  /// No description provided for @reportDeviceDebtorsNote.
  ///
  /// In en, this message translates to:
  /// **'Customers with entries made on this device. Each balance is the customer\'s full balance in the shop.'**
  String get reportDeviceDebtorsNote;

  /// No description provided for @reportDeviceDebtStatsNote.
  ///
  /// In en, this message translates to:
  /// **'New debt and payments are this device\'s. What customers owe is the whole shop\'s.'**
  String get reportDeviceDebtStatsNote;

  /// No description provided for @reportDeviceArchivedNote.
  ///
  /// In en, this message translates to:
  /// **'Archived days are not counted when one device is chosen.'**
  String get reportDeviceArchivedNote;

  /// No description provided for @auditSyncConflict.
  ///
  /// In en, this message translates to:
  /// **'Two devices changed the same thing'**
  String get auditSyncConflict;

  /// No description provided for @auditSyncDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Barcode or code already in use — left out'**
  String get auditSyncDuplicate;

  /// No description provided for @auditSyncDropped.
  ///
  /// In en, this message translates to:
  /// **'Not kept: it belonged to something deleted on the main device'**
  String get auditSyncDropped;

  /// No description provided for @auditSyncOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Credit sale on another device went over the limit'**
  String get auditSyncOverLimit;

  /// No description provided for @auditHubAbsenceExtend.
  ///
  /// In en, this message translates to:
  /// **'Selling extended without the main device'**
  String get auditHubAbsenceExtend;

  /// No description provided for @auditBackupHandover.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup handed over to the main device'**
  String get auditBackupHandover;

  /// No description provided for @auditDeviceUnsentLost.
  ///
  /// In en, this message translates to:
  /// **'A device left with work that was not uploaded'**
  String get auditDeviceUnsentLost;

  /// No description provided for @hubOnlyNeedsHub.
  ///
  /// In en, this message translates to:
  /// **'This sale is already on the main device. To correct or void it, this device must be connected to the main device right now (same Wi-Fi).'**
  String get hubOnlyNeedsHub;

  /// No description provided for @syncUpChipWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 waiting} other{{count} waiting}}'**
  String syncUpChipWaiting(int count);

  /// No description provided for @syncUpWaitingToUpload.
  ///
  /// In en, this message translates to:
  /// **'Waiting to upload: {count}'**
  String syncUpWaitingToUpload(int count);

  /// No description provided for @syncUpAllOnHub.
  ///
  /// In en, this message translates to:
  /// **'Everything is on the main device'**
  String get syncUpAllOnHub;

  /// No description provided for @syncUpLastUpload.
  ///
  /// In en, this message translates to:
  /// **'Last complete upload {ago} ({time})'**
  String syncUpLastUpload(String ago, String time);

  /// No description provided for @syncUpDevicePending.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 waiting to upload} other{{count} waiting to upload}}'**
  String syncUpDevicePending(int count);

  /// No description provided for @syncUpDeviceAllUploaded.
  ///
  /// In en, this message translates to:
  /// **'Everything uploaded'**
  String get syncUpDeviceAllUploaded;

  /// No description provided for @syncUpDeviceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Uploads not known yet — update Souqi on that device'**
  String get syncUpDeviceUnknown;

  /// No description provided for @syncUpDeviceHeld.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record arrived incomplete and waits for the rest} other{{count} records arrived incomplete and wait for the rest}}'**
  String syncUpDeviceHeld(int count);

  /// No description provided for @syncUpChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking what this device still has to send…'**
  String get syncUpChecking;

  /// No description provided for @syncUpRemoveUnsent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record on «{name}» has not reached the main device. If you remove the device now, it will not be in the shop\'s books.} other{{count} records on «{name}» have not reached the main device. If you remove the device now, they will not be in the shop\'s books.}}'**
  String syncUpRemoveUnsent(int count, String name);

  /// No description provided for @syncUpRemoveHeard.
  ///
  /// In en, this message translates to:
  /// **'The device was last heard from {when}; anything it sold since is not counted here and would be lost too.'**
  String syncUpRemoveHeard(String when);

  /// No description provided for @syncUpRemoveNotConnected.
  ///
  /// In en, this message translates to:
  /// **'The device is not connected now; anything it sold since it last synced is not counted here and would be lost too.'**
  String get syncUpRemoveNotConnected;

  /// No description provided for @syncUpRemoveUnknown.
  ///
  /// In en, this message translates to:
  /// **'It is not known how much on «{name}» has not reached the main device. If you remove the device now, whatever it has not sent will not be in the shop\'s books.'**
  String syncUpRemoveUnknown(String name);

  /// No description provided for @syncUpRemoveNotHere.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is not connected now, so it cannot be asked. When it was last heard from, it had sent everything.'**
  String syncUpRemoveNotHere(String name);

  /// No description provided for @syncUpLostTick.
  ///
  /// In en, this message translates to:
  /// **'I understand: what has not reached the main device is lost to the shop.'**
  String get syncUpLostTick;

  /// No description provided for @syncUpRemoveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Remove anyway'**
  String get syncUpRemoveAnyway;

  /// No description provided for @syncUpLeaveBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not everything is on the main device'**
  String get syncUpLeaveBlockedTitle;

  /// No description provided for @syncUpLeaveUnsent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record has not reached the main device yet. If this phone leaves the shop now, it will not be in the shop\'s books.} other{{count} records have not reached the main device yet. If this phone leaves the shop now, they will not be in the shop\'s books.}}'**
  String syncUpLeaveUnsent(int count);

  /// No description provided for @syncUpLeaveHow.
  ///
  /// In en, this message translates to:
  /// **'Bring this phone onto the shop\'s Wi-Fi near the main device and tap “Sync now”. It can leave as soon as everything has arrived.'**
  String get syncUpLeaveHow;

  /// No description provided for @syncUpLeaveAllSent.
  ///
  /// In en, this message translates to:
  /// **'Everything has reached the main device now. This phone can leave the shop.'**
  String get syncUpLeaveAllSent;

  /// No description provided for @syncUpLeaveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Leave anyway'**
  String get syncUpLeaveAnyway;

  /// No description provided for @syncUpLeavePinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to leave the shop without uploading everything.'**
  String get syncUpLeavePinReason;

  /// No description provided for @syncUpEntryNeedsHub.
  ///
  /// In en, this message translates to:
  /// **'This entry is already on the main device. To reverse it, this device must be connected to the main device right now (same Wi-Fi).'**
  String get syncUpEntryNeedsHub;

  /// No description provided for @hubAbsenceBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Selling is stopped on this device'**
  String get hubAbsenceBlockedTitle;

  /// No description provided for @hubAbsenceBlocked.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{This device has not reached the main device for too long.} =1{This device has not reached the main device for 1 day.} other{This device has not reached the main device for {days} days.}} Connect it to the shop\'s Wi-Fi, or ask the owner.'**
  String hubAbsenceBlocked(int n, String days);

  /// No description provided for @hubAbsenceBlockedDetail.
  ///
  /// In en, this message translates to:
  /// **'Nothing is lost: everything on this device can still be opened, printed and backed up, and what it has not sent yet goes to the main device as soon as the two connect.'**
  String get hubAbsenceBlockedDetail;

  /// No description provided for @hubAbsenceExtendAction.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Owner: allow 1 more day} other{Owner: allow {days} more days}}'**
  String hubAbsenceExtendAction(int n, String days);

  /// No description provided for @hubAbsenceExtendReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to let this device sell without the main device.'**
  String get hubAbsenceExtendReason;

  /// No description provided for @hubAbsenceExtendConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Let this device go on selling?'**
  String get hubAbsenceExtendConfirmTitle;

  /// No description provided for @hubAbsenceExtendConfirm.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{This device will sell for 1 more day without the main device.} other{This device will sell for {days} more days without the main device.}} This is written to the activity log.'**
  String hubAbsenceExtendConfirm(int n, String days);

  /// No description provided for @hubAbsenceExtendConfirmYes.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get hubAbsenceExtendConfirmYes;

  /// No description provided for @hubAbsenceExtendDone.
  ///
  /// In en, this message translates to:
  /// **'This device may sell until {date}.'**
  String hubAbsenceExtendDone(String date);

  /// No description provided for @hubAbsenceCountdown.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{Last day: connect this device to the main device today, or it stops selling.} =1{1 day left: connect this device to the main device.} other{{days} days left: connect this device to the main device.}}'**
  String hubAbsenceCountdown(int n, String days);

  /// No description provided for @hubAbsenceDismiss.
  ///
  /// In en, this message translates to:
  /// **'Hide for today'**
  String get hubAbsenceDismiss;

  /// No description provided for @hubAbsenceSettingsSection.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s other devices'**
  String get hubAbsenceSettingsSection;

  /// No description provided for @hubAbsenceSettingTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop selling without the main device'**
  String get hubAbsenceSettingTitle;

  /// No description provided for @hubAbsenceSettingHint.
  ///
  /// In en, this message translates to:
  /// **'A device that has not reached the main device for this long stops selling until it connects again. The owner can allow more days on that device.'**
  String get hubAbsenceSettingHint;

  /// No description provided for @creditOfflineRuleTitle.
  ///
  /// In en, this message translates to:
  /// **'Credit sales over the limit'**
  String get creditOfflineRuleTitle;

  /// No description provided for @creditOfflineRuleHint.
  ///
  /// In en, this message translates to:
  /// **'When a sale takes a customer over their credit limit — on every device, connected or not. With approval, a device that has not synced for over an hour also asks for every credit sale to a customer with a limit.'**
  String get creditOfflineRuleHint;

  /// No description provided for @creditOfflineRuleWarn.
  ///
  /// In en, this message translates to:
  /// **'Warn only'**
  String get creditOfflineRuleWarn;

  /// No description provided for @creditOfflineRuleStrict.
  ///
  /// In en, this message translates to:
  /// **'Require a manager\'s approval'**
  String get creditOfflineRuleStrict;

  /// No description provided for @creditOfflineBalanceAsOf.
  ///
  /// In en, this message translates to:
  /// **'Balance as of {time} — this device is offline'**
  String creditOfflineBalanceAsOf(String time);

  /// No description provided for @creditOfflineBalanceUnknown.
  ///
  /// In en, this message translates to:
  /// **'This device is offline — the balance may be out of date'**
  String get creditOfflineBalanceUnknown;

  /// No description provided for @creditOfflineApprovalNotice.
  ///
  /// In en, this message translates to:
  /// **'This device has not synced for over an hour. A sale on credit to this customer needs a manager\'s approval.'**
  String get creditOfflineApprovalNotice;

  /// No description provided for @creditOfflineApproveAndSave.
  ///
  /// In en, this message translates to:
  /// **'Approve and save'**
  String get creditOfflineApproveAndSave;

  /// No description provided for @creditOfflinePinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to sell on credit while this device is offline.'**
  String get creditOfflinePinReason;

  /// No description provided for @creditOfflineConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sell on credit while offline?'**
  String get creditOfflineConfirmTitle;

  /// No description provided for @auditDetailOfflineRule.
  ///
  /// In en, this message translates to:
  /// **'Offline device: approved'**
  String get auditDetailOfflineRule;

  /// No description provided for @auditDetailUntil.
  ///
  /// In en, this message translates to:
  /// **'until {date}'**
  String auditDetailUntil(String date);

  /// No description provided for @clientJobsReportNote.
  ///
  /// In en, this message translates to:
  /// **'The daily debt report is made on the main device, which has the whole shop\'s figures. It does not run on this device.'**
  String get clientJobsReportNote;

  /// No description provided for @clientJobsSummaryNote.
  ///
  /// In en, this message translates to:
  /// **'The daily summary comes from the main device, which has the whole shop\'s figures. It does not run on this device.'**
  String get clientJobsSummaryNote;

  /// No description provided for @clientJobsRunsOnMain.
  ///
  /// In en, this message translates to:
  /// **'Runs on the main device'**
  String get clientJobsRunsOnMain;

  /// No description provided for @clientJobsBackupNote.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup runs on the main device. This device backs itself up only while it holds sales the main device has not received.'**
  String get clientJobsBackupNote;

  /// No description provided for @clientJobsBackupWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 waiting for the main device — backup still on} other{{count} waiting for the main device — backup still on}}'**
  String clientJobsBackupWaiting(int count);

  /// No description provided for @clientJobsBackupDone.
  ///
  /// In en, this message translates to:
  /// **'All uploaded to the main device — automatic backup is off here'**
  String get clientJobsBackupDone;

  /// No description provided for @devicePrefixTaken.
  ///
  /// In en, this message translates to:
  /// **'A device of the shop uses or has used {prefix}. Choose a different one.'**
  String devicePrefixTaken(String prefix);

  /// No description provided for @leaseNoneHere.
  ///
  /// In en, this message translates to:
  /// **'{name}: no cards left on this device. More come when it reaches the main device.'**
  String leaseNoneHere(String name);

  /// No description provided for @leaseShortHere.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\": {wanted} wanted, {available} on this device'**
  String leaseShortHere(String name, String wanted, String available);

  /// No description provided for @leaseNoneHereShort.
  ///
  /// In en, this message translates to:
  /// **'None on this device'**
  String get leaseNoneHereShort;

  /// No description provided for @leaseHere.
  ///
  /// In en, this message translates to:
  /// **'On this device: {count}'**
  String leaseHere(String count);

  /// No description provided for @hubOnlyBeingCorrected.
  ///
  /// In en, this message translates to:
  /// **'Another device of the shop is not finished with this entry. Try again once that device has connected.'**
  String get hubOnlyBeingCorrected;

  /// No description provided for @auditCodeLease.
  ///
  /// In en, this message translates to:
  /// **'Cards handed to a device'**
  String get auditCodeLease;

  /// No description provided for @auditCodeLeaseReturn.
  ///
  /// In en, this message translates to:
  /// **'Cards returned by a device'**
  String get auditCodeLeaseReturn;

  /// No description provided for @auditCodeLeaseRecall.
  ///
  /// In en, this message translates to:
  /// **'Handing cards to a device stopped or resumed'**
  String get auditCodeLeaseRecall;

  /// No description provided for @auditCodeLeaseFrozen.
  ///
  /// In en, this message translates to:
  /// **'Cards frozen with a removed device'**
  String get auditCodeLeaseFrozen;

  /// No description provided for @auditCodeLeaseRelease.
  ///
  /// In en, this message translates to:
  /// **'Frozen cards released to the main device'**
  String get auditCodeLeaseRelease;

  /// No description provided for @auditCodeLeaseKeep.
  ///
  /// In en, this message translates to:
  /// **'Frozen cards kept frozen'**
  String get auditCodeLeaseKeep;

  /// No description provided for @auditCodeLateSale.
  ///
  /// In en, this message translates to:
  /// **'Card sales of a removed device recorded'**
  String get auditCodeLateSale;

  /// No description provided for @auditCodeSoldTwice.
  ///
  /// In en, this message translates to:
  /// **'A card was sold twice'**
  String get auditCodeSoldTwice;

  /// No description provided for @auditSyncProductKept.
  ///
  /// In en, this message translates to:
  /// **'Deleted product kept: sold on another device'**
  String get auditSyncProductKept;

  /// No description provided for @auditSyncSoldDeleted.
  ///
  /// In en, this message translates to:
  /// **'Sale of a product deleted on the main device'**
  String get auditSyncSoldDeleted;

  /// No description provided for @auditReviewDecision.
  ///
  /// In en, this message translates to:
  /// **'Review list: decision'**
  String get auditReviewDecision;

  /// No description provided for @devicePrefixNeedsHub.
  ///
  /// In en, this message translates to:
  /// **'The main device gives the prefix. Connect this device to the main device, then change it.'**
  String get devicePrefixNeedsHub;

  /// No description provided for @reverseHeldElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Another device is not finished with this entry. Try again once it has connected to the main device.'**
  String get reverseHeldElsewhere;

  /// No description provided for @reverseHeldBy.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is not finished with this entry. Try again once it has connected to the main device.'**
  String reverseHeldBy(String name);

  /// No description provided for @reverseAlreadyDone.
  ///
  /// In en, this message translates to:
  /// **'This entry was already reversed on another device.'**
  String get reverseAlreadyDone;

  /// No description provided for @syncStopCodesText.
  ///
  /// In en, this message translates to:
  /// **'Cards frozen with removed devices: {count}. They become cards of this phone again. If one of those devices is still selling, the same card would be sold twice.'**
  String syncStopCodesText(String count);

  /// No description provided for @syncRemoveCodesText.
  ///
  /// In en, this message translates to:
  /// **'Unsold cards «{name}» still holds: {count}. They are frozen — nobody sells them — until you decide about them in Card stock.'**
  String syncRemoveCodesText(String count, String name);

  /// No description provided for @reviewFieldName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get reviewFieldName;

  /// No description provided for @reviewFieldPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get reviewFieldPrice;

  /// No description provided for @reviewFieldCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get reviewFieldCost;

  /// No description provided for @reviewFieldLimit.
  ///
  /// In en, this message translates to:
  /// **'Credit limit'**
  String get reviewFieldLimit;

  /// No description provided for @reviewFieldBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get reviewFieldBarcode;

  /// No description provided for @reviewFieldCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get reviewFieldCode;

  /// No description provided for @reviewFieldPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get reviewFieldPhone;

  /// No description provided for @reviewFieldOther.
  ///
  /// In en, this message translates to:
  /// **'other details'**
  String get reviewFieldOther;

  /// No description provided for @reviewListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get reviewListSeparator;

  /// No description provided for @reviewNameless.
  ///
  /// In en, this message translates to:
  /// **'(no name)'**
  String get reviewNameless;

  /// No description provided for @reviewConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'«{label}» was changed on two devices'**
  String reviewConflictTitle(String label);

  /// No description provided for @reviewConflictText.
  ///
  /// In en, this message translates to:
  /// **'The later change was kept. What lost: {fields}.'**
  String reviewConflictText(String fields);

  /// No description provided for @reviewConflictRestore.
  ///
  /// In en, this message translates to:
  /// **'Put back what lost'**
  String get reviewConflictRestore;

  /// No description provided for @reviewDuplicateTitle.
  ///
  /// In en, this message translates to:
  /// **'«{label}» was saved without a value'**
  String reviewDuplicateTitle(String label);

  /// No description provided for @reviewDuplicateText.
  ///
  /// In en, this message translates to:
  /// **'{field} {value} is already used by another one, so this one went without it.'**
  String reviewDuplicateText(String field, String value);

  /// No description provided for @reviewDuplicateRestore.
  ///
  /// In en, this message translates to:
  /// **'Give it to this one'**
  String get reviewDuplicateRestore;

  /// No description provided for @reviewOverLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'«{customer}» is over the credit limit'**
  String reviewOverLimitTitle(String customer);

  /// No description provided for @reviewOverLimitText.
  ///
  /// In en, this message translates to:
  /// **'Credit sales from more than one device added up. Balance: {balance} · Limit: {limit}'**
  String reviewOverLimitText(String balance, String limit);

  /// No description provided for @reviewProductKeptTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was deleted here and sold on another device'**
  String reviewProductKeptTitle(String name);

  /// No description provided for @reviewProductKeptText.
  ///
  /// In en, this message translates to:
  /// **'The product was kept so that the sale stands, and switched off.'**
  String get reviewProductKeptText;

  /// No description provided for @reviewProductKeptRestore.
  ///
  /// In en, this message translates to:
  /// **'Put it on sale again'**
  String get reviewProductKeptRestore;

  /// No description provided for @reviewSoldDeletedTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was sold after it was deleted'**
  String reviewSoldDeletedTitle(String name);

  /// No description provided for @reviewSoldDeletedText.
  ///
  /// In en, this message translates to:
  /// **'The sale stands. The product is no longer in the catalog.'**
  String get reviewSoldDeletedText;

  /// No description provided for @reviewExtendTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}» kept selling without the main device'**
  String reviewExtendTitle(String name);

  /// No description provided for @reviewExtendText.
  ///
  /// In en, this message translates to:
  /// **'It was allowed to sell until {date}.'**
  String reviewExtendText(String date);

  /// No description provided for @reviewApprovedBy.
  ///
  /// In en, this message translates to:
  /// **'Approved by {name}.'**
  String reviewApprovedBy(String name);

  /// No description provided for @reviewFrozenTitle.
  ///
  /// In en, this message translates to:
  /// **'Cards frozen with «{name}»'**
  String reviewFrozenTitle(String name);

  /// No description provided for @leaseFrozenText.
  ///
  /// In en, this message translates to:
  /// **'It was removed before it could be reached. Cards it held: {count}. They are frozen because it may have sold some of them.'**
  String leaseFrozenText(String count);

  /// No description provided for @leaseRelease.
  ///
  /// In en, this message translates to:
  /// **'Release to this device'**
  String get leaseRelease;

  /// No description provided for @leaseKeepFrozen.
  ///
  /// In en, this message translates to:
  /// **'Keep frozen'**
  String get leaseKeepFrozen;

  /// No description provided for @reviewTwiceTitle.
  ///
  /// In en, this message translates to:
  /// **'A card of «{name}» was sold twice'**
  String reviewTwiceTitle(String name);

  /// No description provided for @reviewTwiceText.
  ///
  /// In en, this message translates to:
  /// **'Invoices {first} and {second}. The first sale stands in the books; settle the second with the customer.'**
  String reviewTwiceText(String first, String second);

  /// No description provided for @leaseReleaseTitle.
  ///
  /// In en, this message translates to:
  /// **'Release the frozen cards?'**
  String get leaseReleaseTitle;

  /// No description provided for @leaseKeepTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep the cards frozen?'**
  String get leaseKeepTitle;

  /// No description provided for @leaseReleaseText.
  ///
  /// In en, this message translates to:
  /// **'They become cards of this device again and can be sold. If «{name}» sold some of them while it was away, those cards would be sold twice — the app tells you if that device is heard from again. Release them only if the device is lost for good or was reset.'**
  String leaseReleaseText(String name);

  /// No description provided for @leaseKeepText.
  ///
  /// In en, this message translates to:
  /// **'Nobody sells them. If «{name}» is heard from again, the cards it sold are recorded as sold. You can release the rest later from Card stock.'**
  String leaseKeepText(String name);

  /// No description provided for @leasePinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to decide about the frozen cards.'**
  String get leasePinReason;

  /// No description provided for @leaseReleasedSnack.
  ///
  /// In en, this message translates to:
  /// **'The cards are back in this device\'s stock'**
  String get leaseReleasedSnack;

  /// No description provided for @leaseKeptSnack.
  ///
  /// In en, this message translates to:
  /// **'The cards stay frozen'**
  String get leaseKeptSnack;

  /// No description provided for @reviewTitle.
  ///
  /// In en, this message translates to:
  /// **'To review'**
  String get reviewTitle;

  /// No description provided for @reviewHomeText.
  ///
  /// In en, this message translates to:
  /// **'What the app decided when the devices\' work met'**
  String get reviewHomeText;

  /// No description provided for @reviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review.\n\nWhen two devices change the same thing, what the app decided is listed here.'**
  String get reviewEmpty;

  /// No description provided for @reviewIntro.
  ///
  /// In en, this message translates to:
  /// **'What the app decided on its own when the devices\' work met. Keep it as it is, or put back what lost.'**
  String get reviewIntro;

  /// No description provided for @reviewKeptSnack.
  ///
  /// In en, this message translates to:
  /// **'Kept as it is'**
  String get reviewKeptSnack;

  /// No description provided for @reviewRestoredSnack.
  ///
  /// In en, this message translates to:
  /// **'Put back. It goes to every device.'**
  String get reviewRestoredSnack;

  /// No description provided for @reviewGoneSnack.
  ///
  /// In en, this message translates to:
  /// **'It is not there any more. Removed from the list.'**
  String get reviewGoneSnack;

  /// No description provided for @reviewRefusedSnack.
  ///
  /// In en, this message translates to:
  /// **'Could not be put back: the value is in use elsewhere.'**
  String get reviewRefusedSnack;

  /// No description provided for @reviewDeviceLine.
  ///
  /// In en, this message translates to:
  /// **'Device: {name}'**
  String reviewDeviceLine(String name);

  /// No description provided for @reviewSeen.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get reviewSeen;

  /// No description provided for @reviewKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get reviewKeep;

  /// No description provided for @leaseTakeBackTitle.
  ///
  /// In en, this message translates to:
  /// **'Take the cards back from «{name}»?'**
  String leaseTakeBackTitle(String name);

  /// No description provided for @leaseTakeBackText.
  ///
  /// In en, this message translates to:
  /// **'The cards it has not sold return to this device the next time it connects, and it is handed no more until you give it cards again. Until it connects it can still sell the ones it holds.'**
  String get leaseTakeBackText;

  /// No description provided for @leaseTakeBack.
  ///
  /// In en, this message translates to:
  /// **'Take its cards back'**
  String get leaseTakeBack;

  /// No description provided for @leaseTakeBackSnack.
  ///
  /// In en, this message translates to:
  /// **'Its unsold cards come back when it connects'**
  String get leaseTakeBackSnack;

  /// No description provided for @leaseGiveAgainSnack.
  ///
  /// In en, this message translates to:
  /// **'It is handed cards again when it connects'**
  String get leaseGiveAgainSnack;

  /// No description provided for @leaseDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Cards on each device'**
  String get leaseDevicesTitle;

  /// No description provided for @leaseThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device (main)'**
  String get leaseThisDevice;

  /// No description provided for @leaseRemovedTag.
  ///
  /// In en, this message translates to:
  /// **'removed'**
  String get leaseRemovedTag;

  /// No description provided for @leaseCountsHub.
  ///
  /// In en, this message translates to:
  /// **'Sold: {sold} · Left: {free}'**
  String leaseCountsHub(String sold, String free);

  /// No description provided for @leaseCounts.
  ///
  /// In en, this message translates to:
  /// **'Handed over: {leased} · Sold: {sold} · Left: {free}'**
  String leaseCounts(String leased, String sold, String free);

  /// No description provided for @leaseFrozenCount.
  ///
  /// In en, this message translates to:
  /// **'Frozen: {count}'**
  String leaseFrozenCount(String count);

  /// No description provided for @leaseHeldNote.
  ///
  /// In en, this message translates to:
  /// **'Cards taken back — it is handed none'**
  String get leaseHeldNote;

  /// No description provided for @leaseGiveAgain.
  ///
  /// In en, this message translates to:
  /// **'Give it cards again'**
  String get leaseGiveAgain;

  /// No description provided for @leaseSizeNone.
  ///
  /// In en, this message translates to:
  /// **'No cards are handed to the other devices'**
  String get leaseSizeNone;

  /// No description provided for @leaseSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Cards handed at a time, per product: {count}'**
  String leaseSizeLabel(String count);

  /// No description provided for @leaseSizeChange.
  ///
  /// In en, this message translates to:
  /// **'Change how many'**
  String get leaseSizeChange;

  /// No description provided for @leaseSizeOptionNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get leaseSizeOptionNone;

  /// No description provided for @leaseSizeHint.
  ///
  /// In en, this message translates to:
  /// **'A connected device gets more when it has sold half. It sells the cards it holds without the network.'**
  String get leaseSizeHint;

  /// No description provided for @diagConnTitle.
  ///
  /// In en, this message translates to:
  /// **'Check the connection'**
  String get diagConnTitle;

  /// No description provided for @diagConnHint.
  ///
  /// In en, this message translates to:
  /// **'Shows whether the shop\'s devices can reach each other and what stands in the way. It changes nothing.'**
  String get diagConnHint;

  /// No description provided for @diagConnAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get diagConnAgain;

  /// No description provided for @diagConnCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy the report'**
  String get diagConnCopy;

  /// No description provided for @diagConnCopied.
  ///
  /// In en, this message translates to:
  /// **'The report was copied. Paste it into a message to support.'**
  String get diagConnCopied;

  /// No description provided for @diagConnChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get diagConnChecking;

  /// No description provided for @diagConnSearching.
  ///
  /// In en, this message translates to:
  /// **'Looking for the main device on the Wi-Fi…'**
  String get diagConnSearching;

  /// No description provided for @diagConnReadOnly.
  ///
  /// In en, this message translates to:
  /// **'This page only looks. It changes nothing.'**
  String get diagConnReadOnly;

  /// No description provided for @diagConnClientOk.
  ///
  /// In en, this message translates to:
  /// **'This device is connected to the main device.'**
  String get diagConnClientOk;

  /// No description provided for @diagConnNoWifi.
  ///
  /// In en, this message translates to:
  /// **'This device is not on a Wi-Fi.'**
  String get diagConnNoWifi;

  /// No description provided for @diagConnNoWifiHint.
  ///
  /// In en, this message translates to:
  /// **'Connect it to the shop\'s Wi-Fi — the same one the main device is on — or to the main device\'s hotspot.'**
  String get diagConnNoWifiHint;

  /// No description provided for @diagConnNoPermission.
  ///
  /// In en, this message translates to:
  /// **'Souqi is not allowed to reach devices on the Wi-Fi.'**
  String get diagConnNoPermission;

  /// No description provided for @diagConnNoPermissionHint.
  ///
  /// In en, this message translates to:
  /// **'In the phone\'s settings open Apps → Souqi → Permissions and allow “Nearby devices”.'**
  String get diagConnNoPermissionHint;

  /// No description provided for @diagConnBlocked.
  ///
  /// In en, this message translates to:
  /// **'The main device is on this Wi-Fi, but it cannot be reached.'**
  String get diagConnBlocked;

  /// No description provided for @diagConnBlockedHint.
  ///
  /// In en, this message translates to:
  /// **'The router does not let devices talk to each other (often called AP isolation / guest network). Use the main Wi-Fi, not the guest one.'**
  String get diagConnBlockedHint;

  /// No description provided for @diagConnBlockedHotspot.
  ///
  /// In en, this message translates to:
  /// **'Another way: turn on the hotspot of the main device and connect this device to it.'**
  String get diagConnBlockedHotspot;

  /// No description provided for @diagConnNotFound.
  ///
  /// In en, this message translates to:
  /// **'The main device was not found on this Wi-Fi.'**
  String get diagConnNotFound;

  /// No description provided for @diagConnNotFoundHint.
  ///
  /// In en, this message translates to:
  /// **'Check that the main device is on, that Souqi is open on it, and that both devices are on the same Wi-Fi (not the guest one).'**
  String get diagConnNotFoundHint;

  /// No description provided for @diagConnBatteryHint.
  ///
  /// In en, this message translates to:
  /// **'If the notification “{notice}” is gone on the main device, a battery saver has closed Souqi there. Open Souqi on it again and exempt it from battery saving.'**
  String diagConnBatteryHint(String notice);

  /// No description provided for @diagConnStranger.
  ///
  /// In en, this message translates to:
  /// **'A device answers at the main device\'s address, but it is not this shop\'s main device.'**
  String get diagConnStranger;

  /// No description provided for @diagConnStrangerHint.
  ///
  /// In en, this message translates to:
  /// **'The main device may have another address now: this device goes on looking by itself. If the main device was set up again, this device has to leave the shop and join it again.'**
  String get diagConnStrangerHint;

  /// No description provided for @diagConnKeepsSelling.
  ///
  /// In en, this message translates to:
  /// **'This device keeps selling. What it sells is sent as soon as the main device is reached.'**
  String get diagConnKeepsSelling;

  /// No description provided for @diagConnSlow.
  ///
  /// In en, this message translates to:
  /// **'The Wi-Fi between the two devices is slow. Syncing takes longer; nothing is lost. Moving closer to the router helps.'**
  String get diagConnSlow;

  /// No description provided for @diagConnHubOk.
  ///
  /// In en, this message translates to:
  /// **'The other devices can reach this device.'**
  String get diagConnHubOk;

  /// No description provided for @diagConnHubNobody.
  ///
  /// In en, this message translates to:
  /// **'No other device is connected right now. On a device that should be, open “Check the connection”: it says what stands in the way.'**
  String get diagConnHubNobody;

  /// No description provided for @diagConnServiceOff.
  ///
  /// In en, this message translates to:
  /// **'The notification that keeps this device reachable is off.'**
  String get diagConnServiceOff;

  /// No description provided for @diagConnServiceOffHint.
  ///
  /// In en, this message translates to:
  /// **'Android or a battery saver stopped it. With the screen off the other devices cannot reach this device. Close Souqi and open it again, then exempt Souqi from battery saving in the phone\'s settings.'**
  String get diagConnServiceOffHint;

  /// No description provided for @diagConnFactWifi.
  ///
  /// In en, this message translates to:
  /// **'Address on the Wi-Fi: {address}'**
  String diagConnFactWifi(String address);

  /// No description provided for @diagConnFactNoWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi: not connected'**
  String get diagConnFactNoWifi;

  /// No description provided for @diagConnFactHotspot.
  ///
  /// In en, this message translates to:
  /// **'This device runs the hotspot.'**
  String get diagConnFactHotspot;

  /// No description provided for @diagConnFactGateway.
  ///
  /// In en, this message translates to:
  /// **'Router: {address}'**
  String diagConnFactGateway(String address);

  /// No description provided for @diagConnFactAt.
  ///
  /// In en, this message translates to:
  /// **'Connected at {address}'**
  String diagConnFactAt(String address);

  /// No description provided for @diagConnFactLastAt.
  ///
  /// In en, this message translates to:
  /// **'Last reached at {address}'**
  String diagConnFactLastAt(String address);

  /// No description provided for @diagConnFactFoundBy.
  ///
  /// In en, this message translates to:
  /// **'Found by: {how}'**
  String diagConnFactFoundBy(String how);

  /// No description provided for @diagConnStepLastKnown.
  ///
  /// In en, this message translates to:
  /// **'Last address'**
  String get diagConnStepLastKnown;

  /// No description provided for @diagConnStepNsd.
  ///
  /// In en, this message translates to:
  /// **'Announcement on the Wi-Fi'**
  String get diagConnStepNsd;

  /// No description provided for @diagConnStepGateway.
  ///
  /// In en, this message translates to:
  /// **'Hotspot address'**
  String get diagConnStepGateway;

  /// No description provided for @diagConnStepProbe.
  ///
  /// In en, this message translates to:
  /// **'Search of the network'**
  String get diagConnStepProbe;

  /// No description provided for @diagConnStepManual.
  ///
  /// In en, this message translates to:
  /// **'Typed address'**
  String get diagConnStepManual;

  /// No description provided for @diagConnRoundTrip.
  ///
  /// In en, this message translates to:
  /// **'Answer time: {ms} ms'**
  String diagConnRoundTrip(String ms);

  /// No description provided for @diagConnNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'The main device did not answer the test in time. It may be busy; check again in a moment.'**
  String get diagConnNoAnswer;

  /// No description provided for @diagConnClockSame.
  ///
  /// In en, this message translates to:
  /// **'The two clocks agree.'**
  String get diagConnClockSame;

  /// No description provided for @diagConnClockAhead.
  ///
  /// In en, this message translates to:
  /// **'This device\'s clock is {time} ahead of the main device\'s.'**
  String diagConnClockAhead(String time);

  /// No description provided for @diagConnClockBehind.
  ///
  /// In en, this message translates to:
  /// **'This device\'s clock is {time} behind the main device\'s.'**
  String diagConnClockBehind(String time);

  /// No description provided for @diagConnClockMeaning.
  ///
  /// In en, this message translates to:
  /// **'Nothing to fix: times on receipts follow the main device.'**
  String get diagConnClockMeaning;

  /// No description provided for @diagConnDurSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 second} other{{count} seconds}}'**
  String diagConnDurSeconds(int count);

  /// No description provided for @diagConnDurMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute} other{{count} minutes}}'**
  String diagConnDurMinutes(int count);

  /// No description provided for @diagConnDurHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour} other{{count} hours}}'**
  String diagConnDurHours(int count);

  /// No description provided for @diagConnDurDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String diagConnDurDays(int count);

  /// No description provided for @diagConnVersions.
  ///
  /// In en, this message translates to:
  /// **'Souqi on this device: {mine} · on the main device: {hub}'**
  String diagConnVersions(String mine, String hub);

  /// No description provided for @diagConnVersionMine.
  ///
  /// In en, this message translates to:
  /// **'Souqi on this device: {version}'**
  String diagConnVersionMine(String version);

  /// No description provided for @diagConnPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone: {model}, Android API {sdk}'**
  String diagConnPhone(String model, String sdk);

  /// No description provided for @diagConnSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'What the last search found'**
  String get diagConnSearchTitle;

  /// No description provided for @diagConnNoSearch.
  ///
  /// In en, this message translates to:
  /// **'No search has finished yet.'**
  String get diagConnNoSearch;

  /// No description provided for @diagConnTryAnswered.
  ///
  /// In en, this message translates to:
  /// **'{how} ({address}): answered'**
  String diagConnTryAnswered(String how, String address);

  /// No description provided for @diagConnTryNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'{how} ({address}): no answer'**
  String diagConnTryNoAnswer(String how, String address);

  /// No description provided for @diagConnTryRefused.
  ///
  /// In en, this message translates to:
  /// **'{how} ({address}): answered, but is not this shop\'s main device'**
  String diagConnTryRefused(String how, String address);

  /// No description provided for @diagConnWalkNothing.
  ///
  /// In en, this message translates to:
  /// **'Search of the network: no address answered'**
  String get diagConnWalkNothing;

  /// No description provided for @diagConnSectionSync.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get diagConnSectionSync;

  /// No description provided for @diagConnHubAddresses.
  ///
  /// In en, this message translates to:
  /// **'Addresses: {addresses}'**
  String diagConnHubAddresses(String addresses);

  /// No description provided for @diagConnHubPort.
  ///
  /// In en, this message translates to:
  /// **'Port: {port}'**
  String diagConnHubPort(String port);

  /// No description provided for @diagConnNoticeOn.
  ///
  /// In en, this message translates to:
  /// **'The notification that keeps it reachable: on'**
  String get diagConnNoticeOn;

  /// No description provided for @diagConnNoticeOff.
  ///
  /// In en, this message translates to:
  /// **'The notification that keeps it reachable: off'**
  String get diagConnNoticeOff;

  /// No description provided for @diagConnBatteryOk.
  ///
  /// In en, this message translates to:
  /// **'Battery saving: Souqi is exempt'**
  String get diagConnBatteryOk;

  /// No description provided for @diagConnBatteryRisk.
  ///
  /// In en, this message translates to:
  /// **'Battery saving: Souqi is not exempt — the phone may close it with the screen off'**
  String get diagConnBatteryRisk;

  /// No description provided for @diagConnAnnounced.
  ///
  /// In en, this message translates to:
  /// **'Announced on the Wi-Fi: yes'**
  String get diagConnAnnounced;

  /// No description provided for @diagConnNotAnnounced.
  ///
  /// In en, this message translates to:
  /// **'Announced on the Wi-Fi: no — the devices find this one by its address'**
  String get diagConnNotAnnounced;

  /// No description provided for @diagConnDevConnectedFrom.
  ///
  /// In en, this message translates to:
  /// **'Connected now, from {address}'**
  String diagConnDevConnectedFrom(String address);

  /// No description provided for @diagConnDevConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected now'**
  String get diagConnDevConnected;

  /// No description provided for @diagConnDevSeenFrom.
  ///
  /// In en, this message translates to:
  /// **'Last seen {when}, from {address}'**
  String diagConnDevSeenFrom(String when, String address);

  /// No description provided for @diagConnSkewDeviceOlder.
  ///
  /// In en, this message translates to:
  /// **'«{name}» needs the update: it has Souqi {theirs}, this device has {mine}. Update Souqi on that device. Both keep selling; its sales arrive after the update.'**
  String diagConnSkewDeviceOlder(String name, String theirs, String mine);

  /// No description provided for @diagConnSkewHubOlder.
  ///
  /// In en, this message translates to:
  /// **'«{name}» has a newer Souqi ({theirs}); this device has {mine}. Update Souqi on this device. Both keep selling; its sales arrive after the update.'**
  String diagConnSkewHubOlder(String name, String theirs, String mine);

  /// No description provided for @diagConnSkewUnknown.
  ///
  /// In en, this message translates to:
  /// **'«{name}» has another version of Souqi and cannot sync. Update Souqi on both devices. Both keep selling meanwhile.'**
  String diagConnSkewUnknown(String name);

  /// No description provided for @diagConnSkewUpdateThis.
  ///
  /// In en, this message translates to:
  /// **'The main device has Souqi {hub}; this device has {mine}. Update Souqi on this device. It keeps selling; its sales go up after the update.'**
  String diagConnSkewUpdateThis(String hub, String mine);

  /// No description provided for @diagConnSkewUpdateMain.
  ///
  /// In en, this message translates to:
  /// **'This device has Souqi {mine}; the main device has {hub}. Update Souqi on the main device. Both keep selling; this device\'s sales go up after the update.'**
  String diagConnSkewUpdateMain(String mine, String hub);

  /// No description provided for @diagConnReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Souqi — connection check'**
  String get diagConnReportTitle;

  /// No description provided for @diagConnReportRoleMain.
  ///
  /// In en, this message translates to:
  /// **'Role: main device'**
  String get diagConnReportRoleMain;

  /// No description provided for @diagConnReportRoleCounter.
  ///
  /// In en, this message translates to:
  /// **'Role: device {number} of the shop'**
  String diagConnReportRoleCounter(String number);

  /// No description provided for @diagConnReportShop.
  ///
  /// In en, this message translates to:
  /// **'Shop: {prefix}…'**
  String diagConnReportShop(String prefix);

  /// No description provided for @corrHeldBy.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is not finished with this invoice. Try again once it has connected to the main device.'**
  String corrHeldBy(String name);

  /// No description provided for @corrHeldElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Another device is not finished with this invoice. Try again once it has connected to the main device.'**
  String get corrHeldElsewhere;

  /// No description provided for @corrBusyBy.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is not finished with this invoice. Try again once it has connected to this device.'**
  String corrBusyBy(String name);

  /// No description provided for @corrBusy.
  ///
  /// In en, this message translates to:
  /// **'Another device of the shop is not finished with this invoice. Try again once that device has connected.'**
  String get corrBusy;

  /// No description provided for @prodHandMenu.
  ///
  /// In en, this message translates to:
  /// **'Hand it cards…'**
  String get prodHandMenu;

  /// No description provided for @prodHandTitle.
  ///
  /// In en, this message translates to:
  /// **'Hand cards to {name}'**
  String prodHandTitle(String name);

  /// No description provided for @prodHandProduct.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get prodHandProduct;

  /// No description provided for @prodHandHas.
  ///
  /// In en, this message translates to:
  /// **'On the main device: {count}'**
  String prodHandHas(String count);

  /// No description provided for @prodHandCount.
  ///
  /// In en, this message translates to:
  /// **'How many'**
  String get prodHandCount;

  /// No description provided for @prodHandHint.
  ///
  /// In en, this message translates to:
  /// **'The cards are that device\'s at once: the main device no longer sells them, and the device gets them the next time it is reached.'**
  String get prodHandHint;

  /// No description provided for @prodHandHeld.
  ///
  /// In en, this message translates to:
  /// **'Its cards were taken back. Handing it cards gives it cards again.'**
  String get prodHandHeld;

  /// No description provided for @prodHandConfirm.
  ///
  /// In en, this message translates to:
  /// **'Hand over'**
  String get prodHandConfirm;

  /// No description provided for @prodHandTooMany.
  ///
  /// In en, this message translates to:
  /// **'The main device has only {count}'**
  String prodHandTooMany(String count);

  /// No description provided for @prodHandEnterNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter how many'**
  String get prodHandEnterNumber;

  /// No description provided for @prodHandNone.
  ///
  /// In en, this message translates to:
  /// **'The main device has no cards it could hand over.'**
  String get prodHandNone;

  /// No description provided for @prodHandDone.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 card handed to {name}.} other{{count} cards handed to {name}.}} It gets them the next time it is reached.'**
  String prodHandDone(int n, String count, String name);

  /// No description provided for @prodHandShort.
  ///
  /// In en, this message translates to:
  /// **'Handed to {name}: {given} of the {asked} asked for — the main device had no more.'**
  String prodHandShort(String name, String given, String asked);

  /// No description provided for @prodHandNothing.
  ///
  /// In en, this message translates to:
  /// **'No cards were handed over: the main device has none left.'**
  String get prodHandNothing;

  /// No description provided for @prodAuditHand.
  ///
  /// In en, this message translates to:
  /// **'Cards handed to a device by hand'**
  String get prodAuditHand;

  /// No description provided for @prodAuditAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked for: {count}'**
  String prodAuditAsked(String count);

  /// No description provided for @prodAuditGivenAgain.
  ///
  /// In en, this message translates to:
  /// **'It is handed cards again'**
  String get prodAuditGivenAgain;

  /// No description provided for @prodAuditRelinked.
  ///
  /// In en, this message translates to:
  /// **'Sales of a deleted product linked'**
  String get prodAuditRelinked;

  /// No description provided for @prodAuditLines.
  ///
  /// In en, this message translates to:
  /// **'Lines linked: {count}'**
  String prodAuditLines(String count);

  /// No description provided for @prodAuditMade.
  ///
  /// In en, this message translates to:
  /// **'The product was made again'**
  String get prodAuditMade;

  /// No description provided for @prodAuditOnSaleAgain.
  ///
  /// In en, this message translates to:
  /// **'Put on sale again'**
  String get prodAuditOnSaleAgain;

  /// No description provided for @prodAuditTwin.
  ///
  /// In en, this message translates to:
  /// **'Two devices made the same product — it is one product'**
  String get prodAuditTwin;

  /// No description provided for @prodBringBack.
  ///
  /// In en, this message translates to:
  /// **'Bring it back'**
  String get prodBringBack;

  /// No description provided for @prodSoldDeletedText.
  ///
  /// In en, this message translates to:
  /// **'The sale stands, without a product. “Bring it back” puts the product in the catalog again and links what was sold of it.'**
  String get prodSoldDeletedText;

  /// No description provided for @prodBroughtBackSnack.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is back. Its sales are linked to it, on every device.'**
  String prodBroughtBackSnack(String name);

  /// No description provided for @reconAuditReconcile.
  ///
  /// In en, this message translates to:
  /// **'A device checked everything against the main device'**
  String get reconAuditReconcile;

  /// No description provided for @reconAuditRows.
  ///
  /// In en, this message translates to:
  /// **'Sent to the main device: {up} · taken from it: {down}'**
  String reconAuditRows(String up, String down);

  /// No description provided for @reconStateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking everything against the main device… This phone keeps selling meanwhile.'**
  String get reconStateChecking;

  /// No description provided for @custTwinTitle.
  ///
  /// In en, this message translates to:
  /// **'The same customer twice?'**
  String get custTwinTitle;

  /// No description provided for @custTwinByPhone.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was added with the phone number {phone}. «{other}» already has that number.'**
  String custTwinByPhone(String name, String phone, String other);

  /// No description provided for @custTwinByName.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was added again: a customer with this name and no phone number is already here.'**
  String custTwinByName(String name);

  /// No description provided for @custTwinMerge.
  ///
  /// In en, this message translates to:
  /// **'They are one — merge'**
  String get custTwinMerge;

  /// No description provided for @custTwinKeep.
  ///
  /// In en, this message translates to:
  /// **'They are two people'**
  String get custTwinKeep;

  /// No description provided for @custRenewedTwiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Renewed on two devices: {account}'**
  String custRenewedTwiceTitle(String account);

  /// No description provided for @custRenewedTwiceText.
  ///
  /// In en, this message translates to:
  /// **'{customer}: invoices {first} and {second} both renewed it while the devices were apart. Both sales stand, and it is now paid until {date}.'**
  String custRenewedTwiceText(
    String customer,
    String first,
    String second,
    String date,
  );

  /// No description provided for @custRenewedTwiceTextNoDate.
  ///
  /// In en, this message translates to:
  /// **'{customer}: invoices {first} and {second} both renewed it while the devices were apart. Both sales stand.'**
  String custRenewedTwiceTextNoDate(
    String customer,
    String first,
    String second,
  );

  /// No description provided for @custMergedSnack.
  ///
  /// In en, this message translates to:
  /// **'Merged into «{name}». It can be undone on the customer\'s page.'**
  String custMergedSnack(String name);

  /// No description provided for @custMergeNoteInto.
  ///
  /// In en, this message translates to:
  /// **'Merged with «{name}»'**
  String custMergeNoteInto(String name);

  /// No description provided for @custMergeNoteFrom.
  ///
  /// In en, this message translates to:
  /// **'Merged from «{name}»'**
  String custMergeNoteFrom(String name);

  /// No description provided for @custMergeNoteUndo.
  ///
  /// In en, this message translates to:
  /// **'Merge undone'**
  String get custMergeNoteUndo;

  /// No description provided for @custMergePinReason.
  ///
  /// In en, this message translates to:
  /// **'Merging customers'**
  String get custMergePinReason;

  /// No description provided for @custMergedIntoBanner.
  ///
  /// In en, this message translates to:
  /// **'Merged into «{name}». Everything of this customer is there now.'**
  String custMergedIntoBanner(String name);

  /// No description provided for @custAbsorbedLine.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was merged into this customer.'**
  String custAbsorbedLine(String name);

  /// No description provided for @custUndoMerge.
  ///
  /// In en, this message translates to:
  /// **'Undo merge'**
  String get custUndoMerge;

  /// No description provided for @custUndoMergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Undo the merge?'**
  String get custUndoMergeTitle;

  /// No description provided for @custUndoMergeText.
  ///
  /// In en, this message translates to:
  /// **'«{name}» becomes a customer of its own again and gets back what was moved to «{other}»: accounts, invoices and the balance. Payments taken from «{other}» since then stay with «{other}».'**
  String custUndoMergeText(String name, String other);

  /// No description provided for @custUndoneSnack.
  ///
  /// In en, this message translates to:
  /// **'The merge was undone.'**
  String get custUndoneSnack;

  /// No description provided for @custUndoBlocked.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was itself merged into another customer since. Undo that merge first.'**
  String custUndoBlocked(String name);

  /// No description provided for @custUndoNothing.
  ///
  /// In en, this message translates to:
  /// **'There is no merge to undo here any more.'**
  String get custUndoNothing;

  /// No description provided for @custAuditTwin.
  ///
  /// In en, this message translates to:
  /// **'Same customer on two devices'**
  String get custAuditTwin;

  /// No description provided for @custAuditMerge.
  ///
  /// In en, this message translates to:
  /// **'Customers merged'**
  String get custAuditMerge;

  /// No description provided for @custAuditMergeUndo.
  ///
  /// In en, this message translates to:
  /// **'Customer merge undone'**
  String get custAuditMergeUndo;

  /// No description provided for @custAuditDoubleRenewal.
  ///
  /// In en, this message translates to:
  /// **'Account renewed on two devices'**
  String get custAuditDoubleRenewal;

  /// No description provided for @custAuditMergedOne.
  ///
  /// In en, this message translates to:
  /// **'merged in: «{name}»'**
  String custAuditMergedOne(String name);

  /// No description provided for @custAuditOutOf.
  ///
  /// In en, this message translates to:
  /// **'taken out of «{name}»'**
  String custAuditOutOf(String name);

  /// No description provided for @custAuditSameAs.
  ///
  /// In en, this message translates to:
  /// **'may be «{name}»'**
  String custAuditSameAs(String name);

  /// No description provided for @custAuditLate.
  ///
  /// In en, this message translates to:
  /// **'arrived after the merge'**
  String get custAuditLate;

  /// No description provided for @custAuditPaidUntil.
  ///
  /// In en, this message translates to:
  /// **'now paid until {date}'**
  String custAuditPaidUntil(String date);

  /// No description provided for @handinRemovedRefusal.
  ///
  /// In en, this message translates to:
  /// **'This phone was removed from the shop. Use it on its own (Leave the shop) or join the shop again.'**
  String get handinRemovedRefusal;

  /// No description provided for @handinBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone was removed from the shop'**
  String get handinBannerTitle;

  /// No description provided for @handinBannerWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record is still only on this phone. Connect to the main device once more to hand it in.} other{{count} records are still only on this phone. Connect to the main device once more to hand them in.}}'**
  String handinBannerWaiting(int count);

  /// No description provided for @handinBannerFinish.
  ///
  /// In en, this message translates to:
  /// **'Connect to the main device once more so that it takes whatever this phone has not sent.'**
  String get handinBannerFinish;

  /// No description provided for @handinBannerDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record was handed in to the main device. Nothing was lost.} other{{count} records were handed in to the main device. Nothing was lost.}}'**
  String handinBannerDone(int count);

  /// No description provided for @handinBannerDoneNone.
  ///
  /// In en, this message translates to:
  /// **'The main device has everything this phone recorded. Nothing was lost.'**
  String get handinBannerDoneNone;

  /// No description provided for @handinBannerStranded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record is only on this phone: the main device no longer takes anything from it. It is still here — make a backup of this phone and tell the owner.} other{{count} records are only on this phone: the main device no longer takes anything from it. They are still here — make a backup of this phone and tell the owner.}}'**
  String handinBannerStranded(int count);

  /// No description provided for @handinLeaveHow.
  ///
  /// In en, this message translates to:
  /// **'Connect to the main device first — it takes everything this phone has not sent. Bring this phone onto the shop\'s Wi-Fi near the main device and tap “Sync now”.'**
  String get handinLeaveHow;

  /// No description provided for @handinDeviceWaiting.
  ///
  /// In en, this message translates to:
  /// **'What it has not sent comes in when it reaches the main device again.'**
  String get handinDeviceWaiting;

  /// No description provided for @handinDeviceComing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It is handing in: 1 document received so far.} other{It is handing in: {count} documents received so far.}}'**
  String handinDeviceComing(int count);

  /// No description provided for @handinDeviceDone.
  ///
  /// In en, this message translates to:
  /// **'It handed in everything on {when}.'**
  String handinDeviceDone(String when);

  /// No description provided for @handinRemoveUnsent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record on «{name}» has not reached the main device. It is not lost: the next time that phone reaches the main device it hands it in, and it shows under “To review”.} other{{count} records on «{name}» have not reached the main device. They are not lost: the next time that phone reaches the main device it hands them in, and they show under “To review”.}}'**
  String handinRemoveUnsent(int count, String name);

  /// No description provided for @handinRemoveUnknown.
  ///
  /// In en, this message translates to:
  /// **'It is not known how much on «{name}» has not reached the main device. Whatever it has not sent is not lost: the next time that phone reaches the main device it hands it in.'**
  String handinRemoveUnknown(String name);

  /// No description provided for @handinRemoveHeard.
  ///
  /// In en, this message translates to:
  /// **'The device was last heard from {when}; anything it sold since is not counted here — it is handed in too.'**
  String handinRemoveHeard(String when);

  /// No description provided for @handinRemoveNotConnected.
  ///
  /// In en, this message translates to:
  /// **'The device is not connected now; anything it sold since it last synced is not counted here — it is handed in too.'**
  String get handinRemoveNotConnected;

  /// No description provided for @handinRemoveText.
  ///
  /// In en, this message translates to:
  /// **'It stops syncing and can no longer sell in the shop. The next time it reaches the main device it hands in everything it has not sent — once — and is then closed. Its place is free again for another device.'**
  String get handinRemoveText;

  /// No description provided for @handinRemoveTick.
  ///
  /// In en, this message translates to:
  /// **'I understand: until that phone reaches the main device again, what it has not sent is not in the shop\'s books.'**
  String get handinRemoveTick;

  /// No description provided for @handinReviewSale.
  ///
  /// In en, this message translates to:
  /// **'Invoice {number}'**
  String handinReviewSale(String number);

  /// No description provided for @handinReviewReturn.
  ///
  /// In en, this message translates to:
  /// **'Return {number}'**
  String handinReviewReturn(String number);

  /// No description provided for @handinReviewVoid.
  ///
  /// In en, this message translates to:
  /// **'Invoice {number} voided'**
  String handinReviewVoid(String number);

  /// No description provided for @handinReviewPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment receipt {number}'**
  String handinReviewPayment(String number);

  /// No description provided for @handinReviewDebt.
  ///
  /// In en, this message translates to:
  /// **'Debt ledger entry'**
  String get handinReviewDebt;

  /// No description provided for @handinReviewReversal.
  ///
  /// In en, this message translates to:
  /// **'Debt ledger entry reversed'**
  String get handinReviewReversal;

  /// No description provided for @handinReviewExpense.
  ///
  /// In en, this message translates to:
  /// **'Expense: {label}'**
  String handinReviewExpense(String label);

  /// No description provided for @handinReviewExpenseEdited.
  ///
  /// In en, this message translates to:
  /// **'Expense edited: {label}'**
  String handinReviewExpenseEdited(String label);

  /// No description provided for @handinReviewExpenseDeleted.
  ///
  /// In en, this message translates to:
  /// **'Expense deleted: {label}'**
  String handinReviewExpenseDeleted(String label);

  /// No description provided for @handinReviewShift.
  ///
  /// In en, this message translates to:
  /// **'Shift {number}'**
  String handinReviewShift(String number);

  /// No description provided for @handinReviewCards.
  ///
  /// In en, this message translates to:
  /// **'Cards sold on invoice {number}'**
  String handinReviewCards(String number);

  /// No description provided for @handinReviewOther.
  ///
  /// In en, this message translates to:
  /// **'Record of a removed device'**
  String get handinReviewOther;

  /// No description provided for @handinReviewBody.
  ///
  /// In en, this message translates to:
  /// **'Received from a removed device.'**
  String get handinReviewBody;

  /// No description provided for @handinFactVoided.
  ///
  /// In en, this message translates to:
  /// **'voided on that device'**
  String get handinFactVoided;

  /// No description provided for @handinFactOpen.
  ///
  /// In en, this message translates to:
  /// **'still open'**
  String get handinFactOpen;

  /// No description provided for @handinFactChanged.
  ///
  /// In en, this message translates to:
  /// **'changed on that device'**
  String get handinFactChanged;

  /// No description provided for @handinGroupText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document received from «{device}», a removed device.} other{{count} documents received from «{device}», a removed device.}}'**
  String handinGroupText(int count, String device);

  /// No description provided for @handinOkAll.
  ///
  /// In en, this message translates to:
  /// **'OK for all of «{device}»'**
  String handinOkAll(String device);

  /// No description provided for @handinOkAllSnack.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document marked as seen} other{{count} documents marked as seen}}'**
  String handinOkAllSnack(int count);

  /// No description provided for @handinConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'«{label}» was changed on a removed device'**
  String handinConflictTitle(String label);

  /// No description provided for @handinConflictText.
  ///
  /// In en, this message translates to:
  /// **'The change was not applied. What that device had: {fields}.'**
  String handinConflictText(String fields);

  /// No description provided for @handinConflictRestore.
  ///
  /// In en, this message translates to:
  /// **'Use that device\'s values'**
  String get handinConflictRestore;

  /// No description provided for @handinFrozenCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card is frozen.} other{{count} cards are frozen.}}'**
  String handinFrozenCount(int count);

  /// No description provided for @handinFrozenRisk.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{If «{name}» still sells this 1 card, the card released here and sold again is sold twice. Release it only when you are sure that phone will never sell again (it is in your hands, or it handed everything in).} other{If «{name}» still sells these {count} cards, every card released here and sold again is sold twice. Release them only when you are sure that phone will never sell again (it is in your hands, or it handed everything in).}}'**
  String handinFrozenRisk(int count, String name);

  /// No description provided for @handinFrozenRetired.
  ///
  /// In en, this message translates to:
  /// **'«{name}» handed in everything and can no longer sell these cards.'**
  String handinFrozenRetired(String name);

  /// No description provided for @handinFrozenKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Nobody sells them. You can release them later from Card stock.'**
  String get handinFrozenKeepHint;

  /// No description provided for @handinFrozenReleaseHint.
  ///
  /// In en, this message translates to:
  /// **'They become cards of this device again and can be sold.'**
  String get handinFrozenReleaseHint;

  /// No description provided for @handinFrozenDecide.
  ///
  /// In en, this message translates to:
  /// **'Decide…'**
  String get handinFrozenDecide;

  /// No description provided for @handinAuditHandedIn.
  ///
  /// In en, this message translates to:
  /// **'Received from a removed device'**
  String get handinAuditHandedIn;

  /// No description provided for @handinAuditDeviceHandIn.
  ///
  /// In en, this message translates to:
  /// **'A removed device handed in its unsent work'**
  String get handinAuditDeviceHandIn;

  /// No description provided for @handinAuditUnsent.
  ///
  /// In en, this message translates to:
  /// **'Device removed with work not sent yet — it comes in when the device connects again'**
  String get handinAuditUnsent;

  /// No description provided for @handinAuditDocuments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document} other{{count} documents}}'**
  String handinAuditDocuments(int count);

  /// No description provided for @handinAuditRecords.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record} other{{count} records}}'**
  String handinAuditRecords(int count);

  /// No description provided for @handinAuditUnfinished.
  ///
  /// In en, this message translates to:
  /// **'added to the shop again before it had handed in everything'**
  String get handinAuditUnfinished;

  /// No description provided for @handinAuditNotPlaced.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record could not be placed} other{{count} records could not be placed}}'**
  String handinAuditNotPlaced(int count);

  /// No description provided for @prodBringBackName.
  ///
  /// In en, this message translates to:
  /// **'Bring «{name}» back'**
  String prodBringBackName(String name);

  /// No description provided for @auditHubMove.
  ///
  /// In en, this message translates to:
  /// **'The main device moved to another device'**
  String get auditHubMove;

  /// No description provided for @auditHubPromote.
  ///
  /// In en, this message translates to:
  /// **'A device became the main device'**
  String get auditHubPromote;

  /// No description provided for @auditDeviceReplace.
  ///
  /// In en, this message translates to:
  /// **'A device was replaced by a new phone'**
  String get auditDeviceReplace;

  /// No description provided for @auditDeviceField.
  ///
  /// In en, this message translates to:
  /// **'A device was made a distributor\'s phone, or an ordinary one again'**
  String get auditDeviceField;

  /// No description provided for @fieldOn.
  ///
  /// In en, this message translates to:
  /// **'Distributor\'s phone'**
  String get fieldOn;

  /// No description provided for @fieldOff.
  ///
  /// In en, this message translates to:
  /// **'Ordinary device'**
  String get fieldOff;

  /// No description provided for @fieldNoFigures.
  ///
  /// In en, this message translates to:
  /// **'This is a distributor\'s phone: costs, profit and suppliers are only on the main device.'**
  String get fieldNoFigures;

  /// No description provided for @fieldSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'Costs, profit, suppliers, purchases and the stock of other places never reach it.'**
  String get fieldSwitchHint;

  /// No description provided for @fieldMakeButton.
  ///
  /// In en, this message translates to:
  /// **'Make it a distributor\'s phone'**
  String get fieldMakeButton;

  /// No description provided for @fieldMakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Make «{name}» a distributor\'s phone?'**
  String fieldMakeTitle(String name);

  /// No description provided for @fieldMakeText.
  ///
  /// In en, this message translates to:
  /// **'It forgets costs, profit, suppliers, purchases, the stock of other places and what others did, and never gets them again.\n\nIt keeps the products and their selling prices, the customers and what they owe, the invoices without their costs, and the names of users and places.\n\nIt happens when it is next connected, after it has sent everything it has.'**
  String get fieldMakeText;

  /// No description provided for @fieldMakeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Distributor\'s phone'**
  String get fieldMakeConfirm;

  /// No description provided for @fieldStopButton.
  ///
  /// In en, this message translates to:
  /// **'Give it the whole shop again'**
  String get fieldStopButton;

  /// No description provided for @fieldStopTitle.
  ///
  /// In en, this message translates to:
  /// **'Give «{name}» the whole shop again?'**
  String fieldStopTitle(String name);

  /// No description provided for @fieldStopText.
  ///
  /// In en, this message translates to:
  /// **'When it is next connected it gets costs, profit, suppliers, purchases and the stock of every place.'**
  String get fieldStopText;

  /// No description provided for @fieldStopConfirm.
  ///
  /// In en, this message translates to:
  /// **'Give it everything'**
  String get fieldStopConfirm;

  /// No description provided for @fieldChanged.
  ///
  /// In en, this message translates to:
  /// **'Saved. It takes effect when «{name}» is connected.'**
  String fieldChanged(String name);

  /// No description provided for @fieldNoMove.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is a distributor\'s phone and does not hold the whole shop, so it cannot become the main device. Give it the whole shop first and wait until it has synced.'**
  String fieldNoMove(String name);

  /// No description provided for @fieldNoPromote.
  ///
  /// In en, this message translates to:
  /// **'A distributor\'s phone cannot become the main device: it does not hold the whole shop. If the main device is lost, use another device of the shop or a backup.'**
  String get fieldNoPromote;

  /// No description provided for @fieldNote.
  ///
  /// In en, this message translates to:
  /// **'Distributor\'s phone: it holds the products and their selling prices, the customers and what they owe, the invoices without their costs, and the stock of its own place only. No costs, no profit, no suppliers.'**
  String get fieldNote;

  /// No description provided for @fieldBackupNote.
  ///
  /// In en, this message translates to:
  /// **'A backup of a distributor\'s phone is not enough to bring the shop back: it has no costs, suppliers or purchases. The complete backup is the main device\'s.'**
  String get fieldBackupNote;

  /// No description provided for @vanTitle.
  ///
  /// In en, this message translates to:
  /// **'Vans'**
  String get vanTitle;

  /// No description provided for @vanNone.
  ///
  /// In en, this message translates to:
  /// **'No vans yet. Add one under Places in the settings.'**
  String get vanNone;

  /// No description provided for @vanNoPhone.
  ///
  /// In en, this message translates to:
  /// **'No phone sells from it'**
  String get vanNoPhone;

  /// No description provided for @vanContact.
  ///
  /// In en, this message translates to:
  /// **'{device} · last contact {when}'**
  String vanContact(String device, String when);

  /// No description provided for @vanContactNever.
  ///
  /// In en, this message translates to:
  /// **'{device} · not connected yet'**
  String vanContactNever(String device);

  /// No description provided for @vanAsOf.
  ///
  /// In en, this message translates to:
  /// **'Everything here is as of the last contact. What was sold since then appears when the phone is on the shop\'s Wi-Fi.'**
  String get vanAsOf;

  /// No description provided for @vanEmpty.
  ///
  /// In en, this message translates to:
  /// **'The van is empty'**
  String get vanEmpty;

  /// No description provided for @vanLoadsWaiting.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 load not received in the van} other{{count} loads not received in the van}}'**
  String vanLoadsWaiting(int nCount, String count);

  /// No description provided for @vanBackWaiting.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{Goods brought back wait to be received} other{Goods brought back {count} times wait to be received}}'**
  String vanBackWaiting(int nCount, String count);

  /// No description provided for @vanLoad.
  ///
  /// In en, this message translates to:
  /// **'Load van'**
  String get vanLoad;

  /// No description provided for @vanLoadHint.
  ///
  /// In en, this message translates to:
  /// **'Choose what the list starts from, or search and scan products.'**
  String get vanLoadHint;

  /// No description provided for @vanFillToday.
  ///
  /// In en, this message translates to:
  /// **'Today\'s sales'**
  String get vanFillToday;

  /// No description provided for @vanFillYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday\'s sales'**
  String get vanFillYesterday;

  /// No description provided for @vanFillDay.
  ///
  /// In en, this message translates to:
  /// **'Sales of {day}'**
  String vanFillDay(String day);

  /// No description provided for @vanFillLast.
  ///
  /// In en, this message translates to:
  /// **'Last load'**
  String get vanFillLast;

  /// No description provided for @vanFillNothing.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to fill in.'**
  String get vanFillNothing;

  /// No description provided for @vanLineHave.
  ///
  /// In en, this message translates to:
  /// **'in the van {van} · at the sender {shop}'**
  String vanLineHave(String van, String shop);

  /// No description provided for @vanOpenStock.
  ///
  /// In en, this message translates to:
  /// **'Stock of the van'**
  String get vanOpenStock;

  /// No description provided for @vanFigInvoices.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =0{No invoices} =1{1 invoice} other{{count} invoices}}'**
  String vanFigInvoices(int nCount, String count);

  /// No description provided for @vanFigSold.
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get vanFigSold;

  /// No description provided for @vanFigReturns.
  ///
  /// In en, this message translates to:
  /// **'Returned by customers'**
  String get vanFigReturns;

  /// No description provided for @vanFigCash.
  ///
  /// In en, this message translates to:
  /// **'Cash collected'**
  String get vanFigCash;

  /// No description provided for @vanFigCashToday.
  ///
  /// In en, this message translates to:
  /// **'Cash collected today'**
  String get vanFigCashToday;

  /// No description provided for @vanFigCashHidden.
  ///
  /// In en, this message translates to:
  /// **'Count the cash first: the expected amount is shown after the shift is closed.'**
  String get vanFigCashHidden;

  /// No description provided for @vanFigLosses.
  ///
  /// In en, this message translates to:
  /// **'Damaged and missing'**
  String get vanFigLosses;

  /// No description provided for @vanFigNet.
  ///
  /// In en, this message translates to:
  /// **'Profit of the van after losses'**
  String get vanFigNet;

  /// No description provided for @vanFigNetHint.
  ///
  /// In en, this message translates to:
  /// **'Without expenses: those belong to the whole shop.'**
  String get vanFigNetHint;

  /// No description provided for @vanDayTitle.
  ///
  /// In en, this message translates to:
  /// **'End of day'**
  String get vanDayTitle;

  /// No description provided for @vanDayWaiting.
  ///
  /// In en, this message translates to:
  /// **'Receive the load first: what is not received is not in the van\'s stock.'**
  String get vanDayWaiting;

  /// No description provided for @vanDayGoods.
  ///
  /// In en, this message translates to:
  /// **'What is left in the van'**
  String get vanDayGoods;

  /// No description provided for @vanDayAllBack.
  ///
  /// In en, this message translates to:
  /// **'Goes back'**
  String get vanDayAllBack;

  /// No description provided for @vanDayAllStays.
  ///
  /// In en, this message translates to:
  /// **'Stays in the van'**
  String get vanDayAllStays;

  /// No description provided for @vanDayTo.
  ///
  /// In en, this message translates to:
  /// **'Goes back to'**
  String get vanDayTo;

  /// No description provided for @vanDayHint.
  ///
  /// In en, this message translates to:
  /// **'Look at the goods and tap every product that is damaged or not as listed.'**
  String get vanDayHint;

  /// No description provided for @vanDayNothing.
  ///
  /// In en, this message translates to:
  /// **'There are no goods in the van.'**
  String get vanDayNothing;

  /// No description provided for @vanDayShould.
  ///
  /// In en, this message translates to:
  /// **'should be {qty}'**
  String vanDayShould(String qty);

  /// No description provided for @vanDayUncounted.
  ///
  /// In en, this message translates to:
  /// **'not counted in the van yet'**
  String get vanDayUncounted;

  /// No description provided for @vanDayLoaded.
  ///
  /// In en, this message translates to:
  /// **'loaded {qty}'**
  String vanDayLoaded(String qty);

  /// No description provided for @vanDaySold.
  ///
  /// In en, this message translates to:
  /// **'sold {qty}'**
  String vanDaySold(String qty);

  /// No description provided for @vanDayBackQty.
  ///
  /// In en, this message translates to:
  /// **'back {qty}'**
  String vanDayBackQty(String qty);

  /// No description provided for @vanDayStaysQty.
  ///
  /// In en, this message translates to:
  /// **'stays {qty}'**
  String vanDayStaysQty(String qty);

  /// No description provided for @vanDayDamagedQty.
  ///
  /// In en, this message translates to:
  /// **'damaged {qty}'**
  String vanDayDamagedQty(String qty);

  /// No description provided for @vanDayMissingQty.
  ///
  /// In en, this message translates to:
  /// **'missing {qty}'**
  String vanDayMissingQty(String qty);

  /// No description provided for @vanDayExtraQty.
  ///
  /// In en, this message translates to:
  /// **'extra {qty}'**
  String vanDayExtraQty(String qty);

  /// No description provided for @vanDayBackField.
  ///
  /// In en, this message translates to:
  /// **'Goes back to the shop'**
  String get vanDayBackField;

  /// No description provided for @vanDayDamagedField.
  ///
  /// In en, this message translates to:
  /// **'Damaged'**
  String get vanDayDamagedField;

  /// No description provided for @vanDayStaysField.
  ///
  /// In en, this message translates to:
  /// **'Stays in the van'**
  String get vanDayStaysField;

  /// No description provided for @vanDayFinish.
  ///
  /// In en, this message translates to:
  /// **'End the day'**
  String get vanDayFinish;

  /// No description provided for @vanDayConfirm.
  ///
  /// In en, this message translates to:
  /// **'End the day?'**
  String get vanDayConfirm;

  /// No description provided for @vanDayConfirmBack.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =0{Nothing goes back to the shop.} =1{1 product goes back; the shop counts it when it receives it.} other{{count} products go back; the shop counts them when it receives them.}}'**
  String vanDayConfirmBack(int nCount, String count);

  /// No description provided for @vanDayConfirmDamaged.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product with damaged goods: written off.} other{{count} products with damaged goods: written off.}}'**
  String vanDayConfirmDamaged(int nCount, String count);

  /// No description provided for @vanDayConfirmMissing.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product with a difference: recorded with your name.} other{{count} products with a difference: recorded with your name.}}'**
  String vanDayConfirmMissing(int nCount, String count);

  /// No description provided for @vanDayDone.
  ///
  /// In en, this message translates to:
  /// **'The van\'s day is ended.'**
  String get vanDayDone;

  /// No description provided for @vanDayDoneBack.
  ///
  /// In en, this message translates to:
  /// **'The goods are on their way to the shop, which receives and counts them.'**
  String get vanDayDoneBack;

  /// No description provided for @vanDayToShift.
  ///
  /// In en, this message translates to:
  /// **'Shift and drawer'**
  String get vanDayToShift;

  /// No description provided for @vanHomeLoad.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{A load waits for you to receive it} other{{count} loads wait for you to receive them}}'**
  String vanHomeLoad(int nCount, String count);

  /// No description provided for @auditCodeKeyImport.
  ///
  /// In en, this message translates to:
  /// **'Card key taken over from a backup'**
  String get auditCodeKeyImport;

  /// No description provided for @auditHubRestore.
  ///
  /// In en, this message translates to:
  /// **'Backup restored on the main device'**
  String get auditHubRestore;

  /// No description provided for @auditSyncLateSale.
  ///
  /// In en, this message translates to:
  /// **'Sale arrived for an archived year'**
  String get auditSyncLateSale;

  /// No description provided for @archCounterNotice.
  ///
  /// In en, this message translates to:
  /// **'Years are archived on the main device. When it has archived one, this device removes its own copy of that year by itself, once it has received everything — never a sale it has not sent.'**
  String get archCounterNotice;

  /// No description provided for @archBehindTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices that may still hold sales of {year}'**
  String archBehindTitle(String year);

  /// No description provided for @archBehindLine.
  ///
  /// In en, this message translates to:
  /// **'«{name}» last synced {when}.'**
  String archBehindLine(String name, String when);

  /// No description provided for @archBehindNever.
  ///
  /// In en, this message translates to:
  /// **'«{name}» has never synced.'**
  String archBehindNever(String name);

  /// No description provided for @archBehindUnsent.
  ///
  /// In en, this message translates to:
  /// **'«{name}» still has records to send.'**
  String archBehindUnsent(String name);

  /// No description provided for @archBehindHint.
  ///
  /// In en, this message translates to:
  /// **'A sale of {year} that arrives after the archive is kept as an ordinary invoice, counted in the statistics and shown on the review list. To have it in the archive, connect those devices first.'**
  String archBehindHint(String year);

  /// No description provided for @archBehindGo.
  ///
  /// In en, this message translates to:
  /// **'Archive anyway'**
  String get archBehindGo;

  /// No description provided for @archWaitsCorrection.
  ///
  /// In en, this message translates to:
  /// **'Invoices of this period that another device is correcting right now: {count}. They are archived as soon as that correction arrives.'**
  String archWaitsCorrection(String count);

  /// No description provided for @archLateSaleTitle.
  ///
  /// In en, this message translates to:
  /// **'Sale of {year} arrived after the archive'**
  String archLateSaleTitle(String year);

  /// No description provided for @archLateSaleText.
  ///
  /// In en, this message translates to:
  /// **'Invoice {number} ({amount}) was made on «{device}» in {year}, which is already archived. It is kept as an ordinary invoice and counted in the statistics; it is in no archive file.'**
  String archLateSaleText(
    String number,
    String amount,
    String device,
    String year,
  );

  /// No description provided for @archLateChangeText.
  ///
  /// In en, this message translates to:
  /// **'«{device}» changed invoice {number} of {year} after that year was archived. The change was not applied: the archive keeps the invoice as it was.'**
  String archLateChangeText(String device, String number, String year);

  /// No description provided for @archRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore on the main device'**
  String get archRestoreTitle;

  /// No description provided for @archRestoreBackupAt.
  ///
  /// In en, this message translates to:
  /// **'This backup is from {when}.'**
  String archRestoreBackupAt(String when);

  /// No description provided for @archRestoreWitness.
  ///
  /// In en, this message translates to:
  /// **'«{name}» synced {when}.'**
  String archRestoreWitness(String name, String when);

  /// No description provided for @archRestoreExplain.
  ///
  /// In en, this message translates to:
  /// **'Everything the other devices hold comes back from them after the restore; what only this device had since the backup is lost. This device stays the main device. Until every device has connected once, it sells and hands out no card.'**
  String get archRestoreExplain;

  /// No description provided for @archRestoreGo.
  ///
  /// In en, this message translates to:
  /// **'Restore anyway'**
  String get archRestoreGo;

  /// No description provided for @archForeignBackup.
  ///
  /// In en, this message translates to:
  /// **'This backup is from another shop. The main device of this shop restores only a backup of this shop. Nothing was changed.'**
  String get archForeignBackup;

  /// No description provided for @archCardsWait.
  ///
  /// In en, this message translates to:
  /// **'No card is sold or handed out on this device until these devices have connected once since the backup was restored: {devices}. The cards they sold must come back first. A device that will never come back can be removed in Devices & sync.'**
  String archCardsWait(String devices);

  /// No description provided for @archAuditBackupOf.
  ///
  /// In en, this message translates to:
  /// **'Backup of {date}'**
  String archAuditBackupOf(String date);

  /// No description provided for @archAuditAwaited.
  ///
  /// In en, this message translates to:
  /// **'Devices to compare: {count}'**
  String archAuditAwaited(String count);

  /// No description provided for @archAuditLateYear.
  ///
  /// In en, this message translates to:
  /// **'Archived year {year}'**
  String archAuditLateYear(String year);

  /// No description provided for @archAuditNotApplied.
  ///
  /// In en, this message translates to:
  /// **'Change not applied'**
  String get archAuditNotApplied;

  /// No description provided for @reconCheckButton.
  ///
  /// In en, this message translates to:
  /// **'Check everything against the main device'**
  String get reconCheckButton;

  /// No description provided for @reconCheckHint.
  ///
  /// In en, this message translates to:
  /// **'Compares every record on this phone with the main device and takes what differs. Nothing this phone has not sent is touched, and it keeps selling meanwhile.'**
  String get reconCheckHint;

  /// No description provided for @reconCheckNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected to the main device. Tap “Sync now”, then try again.'**
  String get reconCheckNotConnected;

  /// No description provided for @reconCheckSame.
  ///
  /// In en, this message translates to:
  /// **'Everything on this phone matches the main device.'**
  String get reconCheckSame;

  /// No description provided for @reconCheckDone.
  ///
  /// In en, this message translates to:
  /// **'Checked. Records put right on this phone: {count}'**
  String reconCheckDone(String count);

  /// No description provided for @handinFactGone.
  ///
  /// In en, this message translates to:
  /// **'deleted on this device before'**
  String get handinFactGone;

  /// No description provided for @handinReviewGoneBody.
  ///
  /// In en, this message translates to:
  /// **'Received from a removed device, which changed it after it was deleted here. It was not put back; what that device held is kept in the activity log.'**
  String get handinReviewGoneBody;

  /// No description provided for @hubmPromoteButton.
  ///
  /// In en, this message translates to:
  /// **'Make this phone the main device'**
  String get hubmPromoteButton;

  /// No description provided for @hubmPromoteHint.
  ///
  /// In en, this message translates to:
  /// **'Only when the main device is lost or broken for good. This phone carries on with the copy it has.'**
  String get hubmPromoteHint;

  /// No description provided for @hubmPromoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Make this phone the main device?'**
  String get hubmPromoteTitle;

  /// No description provided for @hubmPromoteText.
  ///
  /// In en, this message translates to:
  /// **'«{hub}» will no longer be the main device. The other devices connect to this phone: each one scans its code once. What only «{hub}» had and never sent stays on it, and comes here if it is ever switched on again.'**
  String hubmPromoteText(String hub);

  /// No description provided for @hubmCopyFrom.
  ///
  /// In en, this message translates to:
  /// **'This phone\'s copy of the shop is from {when}.'**
  String hubmCopyFrom(String when);

  /// No description provided for @hubmCopyUnknown.
  ///
  /// In en, this message translates to:
  /// **'This phone has never had everything from the main device.'**
  String get hubmCopyUnknown;

  /// No description provided for @hubmPromoteWord.
  ///
  /// In en, this message translates to:
  /// **'MAIN'**
  String get hubmPromoteWord;

  /// No description provided for @hubmTypeToConfirm.
  ///
  /// In en, this message translates to:
  /// **'Type {word} to confirm'**
  String hubmTypeToConfirm(String word);

  /// No description provided for @hubmPromoteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Make it the main device'**
  String get hubmPromoteConfirm;

  /// No description provided for @hubmPromoted.
  ///
  /// In en, this message translates to:
  /// **'This phone is the main device now.'**
  String get hubmPromoted;

  /// No description provided for @hubmFollowButton.
  ///
  /// In en, this message translates to:
  /// **'Connect to the new main device'**
  String get hubmFollowButton;

  /// No description provided for @hubmFollowHint.
  ///
  /// In en, this message translates to:
  /// **'When another phone was made the main device: scan the code it shows under Devices & sync → Add a device. This phone keeps its data and its number.'**
  String get hubmFollowHint;

  /// No description provided for @hubmFollowDone.
  ///
  /// In en, this message translates to:
  /// **'This phone now follows «{name}».'**
  String hubmFollowDone(String name);

  /// No description provided for @hubmFollowOtherShop.
  ///
  /// In en, this message translates to:
  /// **'This code is of another shop.'**
  String get hubmFollowOtherShop;

  /// No description provided for @hubmFollowTyped.
  ///
  /// In en, this message translates to:
  /// **'Scan the code with the camera: a typed code cannot say which device it is.'**
  String get hubmFollowTyped;

  /// No description provided for @hubmFollowItself.
  ///
  /// In en, this message translates to:
  /// **'This is this phone\'s own code.'**
  String get hubmFollowItself;

  /// No description provided for @hubmCardsLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card of «{name}» is locked} other{{count} cards of «{name}» are locked}}'**
  String hubmCardsLockedTitle(int count, String name);

  /// No description provided for @hubmCardsLockedText.
  ///
  /// In en, this message translates to:
  /// **'They were encrypted with the old main device\'s key. Bring the key from a backup of «{name}», or write the cards off. Until then nobody sells them.'**
  String hubmCardsLockedText(String name);

  /// No description provided for @hubmImportKey.
  ///
  /// In en, this message translates to:
  /// **'Import the card key'**
  String get hubmImportKey;

  /// No description provided for @hubmImportKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a backup made on «{name}» and type its password. Only the card key is taken from it; nothing else changes.'**
  String hubmImportKeyHint(String name);

  /// No description provided for @hubmImportKeyRisk.
  ///
  /// In en, this message translates to:
  /// **'Only if «{name}» will never sell again: a card it still sells would then be sold twice.'**
  String hubmImportKeyRisk(String name);

  /// No description provided for @hubmImportPick.
  ///
  /// In en, this message translates to:
  /// **'Choose the backup'**
  String get hubmImportPick;

  /// No description provided for @hubmImportConfirm.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get hubmImportConfirm;

  /// No description provided for @hubmImportWrongKey.
  ///
  /// In en, this message translates to:
  /// **'This backup does not hold the key of these cards. Choose a backup made on «{name}».'**
  String hubmImportWrongKey(String name);

  /// No description provided for @hubmImportNoKey.
  ///
  /// In en, this message translates to:
  /// **'This backup holds no card key.'**
  String get hubmImportNoKey;

  /// No description provided for @hubmImportDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card can be sold again.} other{{count} cards can be sold again.}}'**
  String hubmImportDone(int count);

  /// No description provided for @hubmImportFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup could not be read. Check the file and the password.'**
  String get hubmImportFailed;

  /// No description provided for @hubmWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Write them off'**
  String get hubmWriteOff;

  /// No description provided for @hubmWriteOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Write off the cards of «{name}»?'**
  String hubmWriteOffTitle(String name);

  /// No description provided for @hubmWriteOffText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unsold card is marked void for good. Do this only when no backup of «{name}» exists.} other{{count} unsold cards are marked void for good. Do this only when no backup of «{name}» exists.}}'**
  String hubmWriteOffText(int count, String name);

  /// No description provided for @hubmWriteOffConfirm.
  ///
  /// In en, this message translates to:
  /// **'Write off'**
  String get hubmWriteOffConfirm;

  /// No description provided for @hubmWriteOffDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card written off.} other{{count} cards written off.}}'**
  String hubmWriteOffDone(int count);

  /// No description provided for @hubmReplacedTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is the main device now'**
  String hubmReplacedTitle(String name);

  /// No description provided for @hubmReplacedText.
  ///
  /// In en, this message translates to:
  /// **'This phone no longer serves the other devices and sells no cards. Make it a device of the shop: everything it has that «{name}» lacks goes there, and its cards with it.'**
  String hubmReplacedText(String name);

  /// No description provided for @hubmDemoteButton.
  ///
  /// In en, this message translates to:
  /// **'Make this phone a device of the shop'**
  String get hubmDemoteButton;

  /// No description provided for @hubmDemoted.
  ///
  /// In en, this message translates to:
  /// **'This phone is a device of the shop now. It checks everything against «{name}».'**
  String hubmDemoted(String name);

  /// No description provided for @hubmHandOverWaiting.
  ///
  /// In en, this message translates to:
  /// **'The cards of this phone go to «{name}» once it has connected.'**
  String hubmHandOverWaiting(String name);

  /// No description provided for @hubmMoveButton.
  ///
  /// In en, this message translates to:
  /// **'Move the main device here'**
  String get hubmMoveButton;

  /// No description provided for @hubmMoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Make «{name}» the main device?'**
  String hubmMoveTitle(String name);

  /// No description provided for @hubmMoveText.
  ///
  /// In en, this message translates to:
  /// **'Both phones stay on. «{name}» takes everything, the cards and the list of devices, and becomes the main device; this phone becomes a device of the shop. Devices that are connected now follow by themselves; the others scan the new code once.'**
  String hubmMoveText(String name);

  /// No description provided for @hubmMoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get hubmMoveConfirm;

  /// No description provided for @hubmMoveNotConnected.
  ///
  /// In en, this message translates to:
  /// **'«{name}» must be connected right now.'**
  String hubmMoveNotConnected(String name);

  /// No description provided for @hubmMoving.
  ///
  /// In en, this message translates to:
  /// **'Moving the main device to «{name}»… No card is sold here meanwhile.'**
  String hubmMoving(String name);

  /// No description provided for @hubmMoveCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel the move'**
  String get hubmMoveCancel;

  /// No description provided for @hubmMoveCancelled.
  ///
  /// In en, this message translates to:
  /// **'The move was cancelled. This phone is still the main device.'**
  String get hubmMoveCancelled;

  /// No description provided for @hubmCardsWait.
  ///
  /// In en, this message translates to:
  /// **'No card is sold on this phone now: its cards go to «{name}».'**
  String hubmCardsWait(String name);

  /// No description provided for @hubmReplaceButton.
  ///
  /// In en, this message translates to:
  /// **'Replace with a new phone'**
  String get hubmReplaceButton;

  /// No description provided for @hubmReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace «{name}» with a new phone?'**
  String hubmReplaceTitle(String name);

  /// No description provided for @hubmReplaceText.
  ///
  /// In en, this message translates to:
  /// **'The new phone gets the name and the number prefix of «{name}», and its paper numbers go on 1,000 above the last one of «{name}». «{name}» is removed: if it is ever switched on again, it still hands in what it never sent.'**
  String hubmReplaceText(String name);

  /// No description provided for @hubmReplaceConfirm.
  ///
  /// In en, this message translates to:
  /// **'Show the code'**
  String get hubmReplaceConfirm;

  /// No description provided for @hubmReplacing.
  ///
  /// In en, this message translates to:
  /// **'The new phone replaces «{name}». Scan this code on it.'**
  String hubmReplacing(String name);

  /// No description provided for @hubmAuditStep.
  ///
  /// In en, this message translates to:
  /// **'Step: {step}'**
  String hubmAuditStep(String step);

  /// No description provided for @hubmStepStarted.
  ///
  /// In en, this message translates to:
  /// **'move started'**
  String get hubmStepStarted;

  /// No description provided for @hubmStepCancelled.
  ///
  /// In en, this message translates to:
  /// **'move cancelled'**
  String get hubmStepCancelled;

  /// No description provided for @hubmStepTookOver.
  ///
  /// In en, this message translates to:
  /// **'took over'**
  String get hubmStepTookOver;

  /// No description provided for @hubmStepDemoted.
  ///
  /// In en, this message translates to:
  /// **'became a device of the shop'**
  String get hubmStepDemoted;

  /// No description provided for @hubmStepFollow.
  ///
  /// In en, this message translates to:
  /// **'follows the new main device'**
  String get hubmStepFollow;

  /// No description provided for @hubmAuditCopyAt.
  ///
  /// In en, this message translates to:
  /// **'Copy of the shop from: {when}'**
  String hubmAuditCopyAt(String when);

  /// No description provided for @hubmAuditCards.
  ///
  /// In en, this message translates to:
  /// **'Cards: {count}'**
  String hubmAuditCards(String count);

  /// No description provided for @auditCodeWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Cards of an old main device written off'**
  String get auditCodeWriteOff;

  /// No description provided for @hubmFollowUnknownTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone does not know that device'**
  String get hubmFollowUnknownTitle;

  /// No description provided for @hubmFollowUnknownText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. This phone has sent everything: nothing is lost.} =1{It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. 1 record of this phone was never sent: it will not reach the shop. It stays in the backup this phone makes when it joins.} other{It was added to the shop after this phone last synced, so this phone cannot connect to it by itself. Tap «Leave the shop» below, then join the shop again with this code. {count} records of this phone were never sent: they will not reach the shop. They stay in the backup this phone makes when it joins.}}'**
  String hubmFollowUnknownText(int count);

  /// No description provided for @hubmFollowTaken.
  ///
  /// In en, this message translates to:
  /// **'The main device has another phone under this phone\'s number. Leave the shop, then join again with its code.'**
  String get hubmFollowTaken;

  /// No description provided for @hubmFollowRemoved.
  ///
  /// In en, this message translates to:
  /// **'This phone was removed from the shop on the main device.'**
  String get hubmFollowRemoved;

  /// No description provided for @custUndoAfterHandOver.
  ///
  /// In en, this message translates to:
  /// **'It can be undone here once the former main device has connected again.'**
  String get custUndoAfterHandOver;

  /// No description provided for @invoiceItemsLayoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Items layout'**
  String get invoiceItemsLayoutLabel;

  /// No description provided for @invoiceItemsLayoutList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get invoiceItemsLayoutList;

  /// No description provided for @invoiceItemsLayoutTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get invoiceItemsLayoutTable;

  /// No description provided for @invoiceTableItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get invoiceTableItem;

  /// No description provided for @invoiceTableQty.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get invoiceTableQty;

  /// No description provided for @invoiceTablePrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get invoiceTablePrice;

  /// No description provided for @invoiceTableTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get invoiceTableTotal;

  /// No description provided for @invoiceItemsLayoutA4Hint.
  ///
  /// In en, this message translates to:
  /// **'For the receipt printer. Invoices that go out on A4 are always a table.'**
  String get invoiceItemsLayoutA4Hint;

  /// No description provided for @invoiceTableRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund'**
  String get invoiceTableRefund;

  /// No description provided for @hubrBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone was replaced as the main device'**
  String get hubrBannerTitle;

  /// No description provided for @hubrBannerWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{«{device}» is the main device now. 1 record of this phone waits to be handed in to it — keep this phone on the shop\'s Wi-Fi.} other{«{device}» is the main device now. {count} records of this phone wait to be handed in to it — keep this phone on the shop\'s Wi-Fi.}}'**
  String hubrBannerWaiting(int count, String device);

  /// No description provided for @hubrBannerFinish.
  ///
  /// In en, this message translates to:
  /// **'«{device}» is the main device now. This phone hands in what is left as soon as it reaches it.'**
  String hubrBannerFinish(String device);

  /// No description provided for @hubrBannerDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Everything is handed in to «{device}»: 1 record. This phone is retired.} other{Everything is handed in to «{device}»: {count} records. This phone is retired.}}'**
  String hubrBannerDone(int count, String device);

  /// No description provided for @hubrBannerDoneNone.
  ///
  /// In en, this message translates to:
  /// **'«{device}» already had everything of this phone. This phone is retired.'**
  String hubrBannerDoneNone(String device);

  /// No description provided for @hubrBannerStranded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{«{device}» retired this phone, but 1 record could not be placed there and is still only here. Nothing was deleted — make a backup of this phone and tell the owner.} other{«{device}» retired this phone, but {count} records could not be placed there and are still only here. Nothing was deleted — make a backup of this phone and tell the owner.}}'**
  String hubrBannerStranded(int count, String device);

  /// No description provided for @hubrRefusal.
  ///
  /// In en, this message translates to:
  /// **'This phone was replaced as the main device; it takes no new work. Reading, printing and sharing still work. To use it again, join the shop as a new device.'**
  String get hubrRefusal;

  /// No description provided for @hubrWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Another device is the main device now'**
  String get hubrWaitingTitle;

  /// No description provided for @hubrWaitingText.
  ///
  /// In en, this message translates to:
  /// **'This phone takes no new work. It hands in what it has not sent as soon as it reaches the new main device — keep it on the shop\'s Wi-Fi.'**
  String get hubrWaitingText;

  /// No description provided for @hubrHandInText.
  ///
  /// In en, this message translates to:
  /// **'This phone takes no new work. Everything it has that «{device}» lacks is handed in there once; then this phone is retired.'**
  String hubrHandInText(String device);

  /// No description provided for @hubrHandInButton.
  ///
  /// In en, this message translates to:
  /// **'Hand in now'**
  String get hubrHandInButton;

  /// No description provided for @hubrDeviceWaiting.
  ///
  /// In en, this message translates to:
  /// **'Replaced as the main device — it hands in its unsent work when it connects.'**
  String get hubrDeviceWaiting;

  /// No description provided for @hubrDeviceComing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Replaced as the main device — handing in: 1 document received so far.} other{Replaced as the main device — handing in: {count} documents received so far.}}'**
  String hubrDeviceComing(int count);

  /// No description provided for @hubrDeviceDone.
  ///
  /// In en, this message translates to:
  /// **'Replaced as the main device — it handed in everything and was retired on {when}.'**
  String hubrDeviceDone(String when);

  /// No description provided for @hubrDeleteKeptTitle.
  ///
  /// In en, this message translates to:
  /// **'Invoice {invoice} kept'**
  String hubrDeleteKeptTitle(String invoice);

  /// No description provided for @hubrDeleteKeptText.
  ///
  /// In en, this message translates to:
  /// **'Invoice {invoice} was deleted on «{device}» while it was away; it is kept here.'**
  String hubrDeleteKeptText(String invoice, String device);

  /// No description provided for @hubrDeleteKeptReturns.
  ///
  /// In en, this message translates to:
  /// **'Its returns there did not reach the shop: {returns} — check the money.'**
  String hubrDeleteKeptReturns(String returns);

  /// No description provided for @hubrDeleteKeptReturn.
  ///
  /// In en, this message translates to:
  /// **'return {number}, {amount} refunded'**
  String hubrDeleteKeptReturn(String number, String amount);

  /// No description provided for @hubrDeleteIt.
  ///
  /// In en, this message translates to:
  /// **'Delete it'**
  String get hubrDeleteIt;

  /// No description provided for @hubrDeleteKeptConfirm.
  ///
  /// In en, this message translates to:
  /// **'It goes on every device, with its items and the returns this phone has. Ledger entries stay, without the link.'**
  String get hubrDeleteKeptConfirm;

  /// No description provided for @hubrAuditDeleteKept.
  ///
  /// In en, this message translates to:
  /// **'Invoice deleted on another device was kept'**
  String get hubrAuditDeleteKept;

  /// No description provided for @prmPermSellPartial.
  ///
  /// In en, this message translates to:
  /// **'Sell with a part payment'**
  String get prmPermSellPartial;

  /// No description provided for @prmPermViewDebts.
  ///
  /// In en, this message translates to:
  /// **'Open the debts'**
  String get prmPermViewDebts;

  /// No description provided for @prmPermViewCustomers.
  ///
  /// In en, this message translates to:
  /// **'Open the customers'**
  String get prmPermViewCustomers;

  /// No description provided for @prmPermAddCustomers.
  ///
  /// In en, this message translates to:
  /// **'Add customers'**
  String get prmPermAddCustomers;

  /// No description provided for @prmPermAddProducts.
  ///
  /// In en, this message translates to:
  /// **'Add products'**
  String get prmPermAddProducts;

  /// No description provided for @prmPermEditPrices.
  ///
  /// In en, this message translates to:
  /// **'Change product prices'**
  String get prmPermEditPrices;

  /// No description provided for @prmPermManageExpenses.
  ///
  /// In en, this message translates to:
  /// **'Edit and delete expenses'**
  String get prmPermManageExpenses;

  /// No description provided for @prmPermManageDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync'**
  String get prmPermManageDevices;

  /// No description provided for @prmPermCloseShift.
  ///
  /// In en, this message translates to:
  /// **'Close their own shift and count the cash'**
  String get prmPermCloseShift;

  /// No description provided for @prmGroupSelling.
  ///
  /// In en, this message translates to:
  /// **'Selling'**
  String get prmGroupSelling;

  /// No description provided for @prmGroupInvoices.
  ///
  /// In en, this message translates to:
  /// **'Invoices, returns and voids'**
  String get prmGroupInvoices;

  /// No description provided for @prmGroupDebts.
  ///
  /// In en, this message translates to:
  /// **'Debts and payments'**
  String get prmGroupDebts;

  /// No description provided for @prmGroupCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get prmGroupCustomers;

  /// No description provided for @prmGroupProducts.
  ///
  /// In en, this message translates to:
  /// **'Products and prices'**
  String get prmGroupProducts;

  /// No description provided for @prmGroupCards.
  ///
  /// In en, this message translates to:
  /// **'Card codes'**
  String get prmGroupCards;

  /// No description provided for @prmGroupExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get prmGroupExpenses;

  /// No description provided for @prmGroupShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts and the cash drawer'**
  String get prmGroupShifts;

  /// No description provided for @prmGroupReports.
  ///
  /// In en, this message translates to:
  /// **'Statistics and profit'**
  String get prmGroupReports;

  /// No description provided for @prmGroupAdmin.
  ///
  /// In en, this message translates to:
  /// **'Settings, users, backup and devices'**
  String get prmGroupAdmin;

  /// No description provided for @prmScopeTitle.
  ///
  /// In en, this message translates to:
  /// **'What they see in the lists'**
  String get prmScopeTitle;

  /// No description provided for @prmScopeHint.
  ///
  /// In en, this message translates to:
  /// **'For each list: the whole shop, only the device they work on, or only what they recorded themselves.'**
  String get prmScopeHint;

  /// No description provided for @prmScopeInvoices.
  ///
  /// In en, this message translates to:
  /// **'Invoices'**
  String get prmScopeInvoices;

  /// No description provided for @prmScopeReturns.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get prmScopeReturns;

  /// No description provided for @prmScopePayments.
  ///
  /// In en, this message translates to:
  /// **'Debt payments'**
  String get prmScopePayments;

  /// No description provided for @prmScopeShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts'**
  String get prmScopeShifts;

  /// No description provided for @prmScopeExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get prmScopeExpenses;

  /// No description provided for @prmScopeAll.
  ///
  /// In en, this message translates to:
  /// **'The whole shop'**
  String get prmScopeAll;

  /// No description provided for @prmScopeDevice.
  ///
  /// In en, this message translates to:
  /// **'This device only'**
  String get prmScopeDevice;

  /// No description provided for @prmScopeOwn.
  ///
  /// In en, this message translates to:
  /// **'Their own only'**
  String get prmScopeOwn;

  /// No description provided for @prmScopeNoteOwn.
  ///
  /// In en, this message translates to:
  /// **'You see only what you recorded yourself.'**
  String get prmScopeNoteOwn;

  /// No description provided for @prmScopeNoteDevice.
  ///
  /// In en, this message translates to:
  /// **'You see only what was recorded on this device.'**
  String get prmScopeNoteDevice;

  /// No description provided for @prmAppLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to open the app'**
  String get prmAppLockTitle;

  /// No description provided for @prmAskPinOnOpenTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask for a PIN when the app opens'**
  String get prmAskPinOnOpenTitle;

  /// No description provided for @prmAskPinOnOpenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'On this device only. Off: the app opens straight away and only the protected parts ask for the PIN.'**
  String get prmAskPinOnOpenSubtitle;

  /// No description provided for @prmCountersCatalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Other devices can add products and change prices'**
  String get prmCountersCatalogTitle;

  /// No description provided for @prmCountersCatalogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off: products and their prices are changed on the main device only. The other devices go on selling everything.'**
  String get prmCountersCatalogSubtitle;

  /// No description provided for @prmCountersCatalogUsers.
  ///
  /// In en, this message translates to:
  /// **'This shop has users: the role of each user decides (\"Add products\", \"Change product prices\").'**
  String get prmCountersCatalogUsers;

  /// No description provided for @prmCountersCatalogOff.
  ///
  /// In en, this message translates to:
  /// **'Adding products and changing their prices is switched off for this device. It is switched on on the main device: Settings → The shop\'s other devices.'**
  String get prmCountersCatalogOff;

  /// No description provided for @prmOpenCounterNote.
  ///
  /// In en, this message translates to:
  /// **'This shop has no users: this device sells, takes payments and records returns and expenses without a PIN. Settings, backup and devices ask for the shop\'s PIN.'**
  String get prmOpenCounterNote;

  /// No description provided for @sfxChipConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get sfxChipConnecting;

  /// No description provided for @sfxLeftTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone has left the shop'**
  String get sfxLeftTitle;

  /// No description provided for @sfxLeftText.
  ///
  /// In en, this message translates to:
  /// **'It still holds the shop\'s users and the owner\'s PIN: it goes on asking who is selling, and asks for that PIN in protected places.'**
  String get sfxLeftText;

  /// No description provided for @sfxLeftResetHint.
  ///
  /// In en, this message translates to:
  /// **'“Reset users and PIN” lets this phone start fresh: a full backup is made first, then the users and the PIN are removed. Sales and all other data stay.'**
  String get sfxLeftResetHint;

  /// No description provided for @sfxLeftNeedsPin.
  ///
  /// In en, this message translates to:
  /// **'It needs the shop owner\'s PIN. Without it nothing is changed: the shop\'s owner can do it on this phone. To use the phone for something else entirely, clear Souqi\'s data in Android\'s settings (Apps → Souqi → Storage).'**
  String get sfxLeftNeedsPin;

  /// No description provided for @sfxResetAction.
  ///
  /// In en, this message translates to:
  /// **'Reset users and PIN'**
  String get sfxResetAction;

  /// No description provided for @sfxLeftLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get sfxLeftLater;

  /// No description provided for @sfxLeftHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get sfxLeftHide;

  /// No description provided for @sfxLeftHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden here. It stays in Settings → Devices & sync.'**
  String get sfxLeftHidden;

  /// No description provided for @sfxResetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset users and PIN?'**
  String get sfxResetConfirmTitle;

  /// No description provided for @sfxResetConfirmText.
  ///
  /// In en, this message translates to:
  /// **'First a full backup of this phone is made and saved to Download/Souqi/Backups. Then every user except the owner is removed, and the PIN and its recovery code are cleared. Sales, customers and everything else stay.'**
  String get sfxResetConfirmText;

  /// No description provided for @sfxResetPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the shop owner\'s PIN to reset the users and the PIN.'**
  String get sfxResetPinReason;

  /// No description provided for @sfxResetBackupSavedText.
  ///
  /// In en, this message translates to:
  /// **'Everything on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Reset now” removes the users and the PIN; Cancel changes nothing.'**
  String get sfxResetBackupSavedText;

  /// No description provided for @sfxResetNow.
  ///
  /// In en, this message translates to:
  /// **'Reset now'**
  String get sfxResetNow;

  /// No description provided for @sfxResetNothingTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed'**
  String get sfxResetNothingTitle;

  /// No description provided for @sfxResetBackupFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup could not be made, so the users and the PIN were not reset.'**
  String get sfxResetBackupFailed;

  /// No description provided for @sfxResetDone.
  ///
  /// In en, this message translates to:
  /// **'The users and the PIN were reset. This phone does not ask who is selling and has no PIN.'**
  String get sfxResetDone;

  /// No description provided for @sfxAuditUsersPinReset.
  ///
  /// In en, this message translates to:
  /// **'Users and PIN reset'**
  String get sfxAuditUsersPinReset;

  /// No description provided for @sfxAuditUsersRemoved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No user removed} =1{1 user removed} other{{count} users removed}}'**
  String sfxAuditUsersRemoved(int count);

  /// No description provided for @sfxAuditPinCleared.
  ///
  /// In en, this message translates to:
  /// **'PIN cleared'**
  String get sfxAuditPinCleared;

  /// No description provided for @grdDamagedTitle.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s data file is damaged'**
  String get grdDamagedTitle;

  /// No description provided for @grdDamagedBody.
  ///
  /// In en, this message translates to:
  /// **'Souqi checked its data file on this phone and found it damaged, so it did not open it. Nothing was deleted: the damaged file was put aside exactly as it is.'**
  String get grdDamagedBody;

  /// No description provided for @grdDamagedKept.
  ///
  /// In en, this message translates to:
  /// **'Kept on this phone as «{name}». Souqi never deletes it; it goes only when the app or its data is removed.'**
  String grdDamagedKept(String name);

  /// No description provided for @grdDamagedReason.
  ///
  /// In en, this message translates to:
  /// **'For the developer: {reason}'**
  String grdDamagedReason(String reason);

  /// No description provided for @grdDamagedRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore a backup'**
  String get grdDamagedRestore;

  /// No description provided for @grdDamagedRestoreHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a Souqi backup file (.souqi). The shop comes back as it was when that backup was made. This phone\'s licence stays.'**
  String get grdDamagedRestoreHint;

  /// No description provided for @grdDamagedLatestWhere.
  ///
  /// In en, this message translates to:
  /// **'That backup is in: {where}'**
  String grdDamagedLatestWhere(String where);

  /// No description provided for @grdDamagedRetryHint.
  ///
  /// In en, this message translates to:
  /// **'“Try again” checks the file once more.'**
  String get grdDamagedRetryHint;

  /// No description provided for @grdDamagedStill.
  ///
  /// In en, this message translates to:
  /// **'The file is still damaged.'**
  String get grdDamagedStill;

  /// No description provided for @grdDamagedStartEmpty.
  ///
  /// In en, this message translates to:
  /// **'Start with an empty shop'**
  String get grdDamagedStartEmpty;

  /// No description provided for @grdStartEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Start with an empty shop?'**
  String get grdStartEmptyTitle;

  /// No description provided for @grdStartEmptyText.
  ///
  /// In en, this message translates to:
  /// **'Souqi will open as on a new phone: no products, no customers, no invoices, no debts. The damaged file stays put aside, but the app cannot read it again. If there is a backup, restore it instead.'**
  String get grdStartEmptyText;

  /// No description provided for @grdStartEmptyCheck.
  ///
  /// In en, this message translates to:
  /// **'I understand: the shop starts empty'**
  String get grdStartEmptyCheck;

  /// No description provided for @grdStartEmptyConfirm.
  ///
  /// In en, this message translates to:
  /// **'Start empty'**
  String get grdStartEmptyConfirm;

  /// No description provided for @grdDamagedCounterNote.
  ///
  /// In en, this message translates to:
  /// **'This phone was a counter of a shop. What it sold and had not yet sent to the main device is only in the damaged file. Start empty and join the shop again (Settings → Devices & sync → Join a shop) — or restore a backup made on this phone: it then works on its own, with its data up to that backup.'**
  String get grdDamagedCounterNote;

  /// No description provided for @grdDamagedMainNote.
  ///
  /// In en, this message translates to:
  /// **'This phone was the shop\'s main device. Safest: on one of the other devices open Settings → Devices & sync and choose “Make this phone the main device”, then start empty here and join the shop again. If you restore a backup here instead, this phone works on its own and the other devices have to join it again.'**
  String get grdDamagedMainNote;

  /// No description provided for @grdLostTitle.
  ///
  /// In en, this message translates to:
  /// **'The shop\'s data file is gone'**
  String get grdLostTitle;

  /// No description provided for @grdLostBody.
  ///
  /// In en, this message translates to:
  /// **'The file that held the shop\'s data on this phone is no longer there — Android removes a data file it finds damaged. The data can come back only from a backup.'**
  String get grdLostBody;

  /// No description provided for @sfxLeftKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep users and PIN'**
  String get sfxLeftKeep;

  /// No description provided for @sfxLeftKept.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed. This notice will not be shown again.'**
  String get sfxLeftKept;

  /// No description provided for @sfxResetBackUpAndReset.
  ///
  /// In en, this message translates to:
  /// **'Back up and reset'**
  String get sfxResetBackUpAndReset;

  /// No description provided for @lstUserRemoved.
  ///
  /// In en, this message translates to:
  /// **'{name} (removed)'**
  String lstUserRemoved(String name);

  /// No description provided for @lstVoidedBy.
  ///
  /// In en, this message translates to:
  /// **'Voided by {name}'**
  String lstVoidedBy(String name);

  /// No description provided for @lstFilterDeviceTip.
  ///
  /// In en, this message translates to:
  /// **'Filter by device'**
  String get lstFilterDeviceTip;

  /// No description provided for @lstFilterUserTip.
  ///
  /// In en, this message translates to:
  /// **'Filter by user'**
  String get lstFilterUserTip;

  /// No description provided for @lstFactDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get lstFactDevice;

  /// No description provided for @lstFactUser.
  ///
  /// In en, this message translates to:
  /// **'Recorded by'**
  String get lstFactUser;

  /// No description provided for @lstRefusedInvoiceOwn.
  ///
  /// In en, this message translates to:
  /// **'This invoice was recorded by another user. You can open only the invoices you recorded yourself.'**
  String get lstRefusedInvoiceOwn;

  /// No description provided for @lstRefusedInvoiceDevice.
  ///
  /// In en, this message translates to:
  /// **'This invoice was recorded on another device. On this device you can open only its own invoices.'**
  String get lstRefusedInvoiceDevice;

  /// No description provided for @lstRefusedReturnOwn.
  ///
  /// In en, this message translates to:
  /// **'This return was recorded by another user. You can open only the returns you recorded yourself.'**
  String get lstRefusedReturnOwn;

  /// No description provided for @lstRefusedReturnDevice.
  ///
  /// In en, this message translates to:
  /// **'This return was recorded on another device. On this device you can open only its own returns.'**
  String get lstRefusedReturnDevice;

  /// No description provided for @lstRefusedReceiptOwn.
  ///
  /// In en, this message translates to:
  /// **'This payment was recorded by another user. You can open only the payments you recorded yourself.'**
  String get lstRefusedReceiptOwn;

  /// No description provided for @lstRefusedReceiptDevice.
  ///
  /// In en, this message translates to:
  /// **'This payment was recorded on another device. On this device you can open only its own payments.'**
  String get lstRefusedReceiptDevice;

  /// No description provided for @lstLedgerBalanceNote.
  ///
  /// In en, this message translates to:
  /// **'The balance is the customer\'s full balance in the shop. The list shows only part of its entries.'**
  String get lstLedgerBalanceNote;

  /// No description provided for @lstDeleteNeedsNoFilter.
  ///
  /// In en, this message translates to:
  /// **'Choose all devices and all users to delete a period'**
  String get lstDeleteNeedsNoFilter;

  /// No description provided for @shxOtherOpen.
  ///
  /// In en, this message translates to:
  /// **'Other open shifts: {count}'**
  String shxOtherOpen(String count);

  /// No description provided for @shxOtherOpenMore.
  ///
  /// In en, this message translates to:
  /// **'More: {count}'**
  String shxOtherOpenMore(String count);

  /// No description provided for @shxNotYours.
  ///
  /// In en, this message translates to:
  /// **'This shift is not among the shifts you can see.'**
  String get shxNotYours;

  /// No description provided for @shxZTitle.
  ///
  /// In en, this message translates to:
  /// **'Z report'**
  String get shxZTitle;

  /// No description provided for @shxZClosedShifts.
  ///
  /// In en, this message translates to:
  /// **'Closed shifts'**
  String get shxZClosedShifts;

  /// No description provided for @shxZOpenShifts.
  ///
  /// In en, this message translates to:
  /// **'Still open'**
  String get shxZOpenShifts;

  /// No description provided for @shxZOpenNote.
  ///
  /// In en, this message translates to:
  /// **'Open shifts are listed, but they are not in the totals.'**
  String get shxZOpenNote;

  /// No description provided for @shxZByOpening.
  ///
  /// In en, this message translates to:
  /// **'A shift counts on the day it was opened.'**
  String get shxZByOpening;

  /// No description provided for @shxZByDevice.
  ///
  /// In en, this message translates to:
  /// **'By device'**
  String get shxZByDevice;

  /// No description provided for @shxZDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get shxZDevice;

  /// No description provided for @shxZShopTotal.
  ///
  /// In en, this message translates to:
  /// **'Shop total'**
  String get shxZShopTotal;

  /// No description provided for @shxZShiftList.
  ///
  /// In en, this message translates to:
  /// **'Shifts in this report'**
  String get shxZShiftList;

  /// No description provided for @shxZNotListed.
  ///
  /// In en, this message translates to:
  /// **'Shifts not listed here: {count}'**
  String shxZNotListed(String count);

  /// No description provided for @shxZEmpty.
  ///
  /// In en, this message translates to:
  /// **'No shifts in this period'**
  String get shxZEmpty;

  /// No description provided for @sfxLeftTextPin.
  ///
  /// In en, this message translates to:
  /// **'It still has the shop owner\'s PIN, and asks for it in protected places.'**
  String get sfxLeftTextPin;

  /// No description provided for @sfxLeftTextQuiet.
  ///
  /// In en, this message translates to:
  /// **'It still holds the shop\'s users and the owner\'s PIN. It does not ask who is selling, but asks for that PIN in protected places.'**
  String get sfxLeftTextQuiet;

  /// No description provided for @sfxLeftTextUsers.
  ///
  /// In en, this message translates to:
  /// **'It still holds the shop\'s users: it goes on asking who is selling.'**
  String get sfxLeftTextUsers;

  /// No description provided for @sfxLeftTextUsersQuiet.
  ///
  /// In en, this message translates to:
  /// **'It still holds the shop\'s users. It does not ask who is selling.'**
  String get sfxLeftTextUsersQuiet;

  /// No description provided for @sfxLeftResetHintPin.
  ///
  /// In en, this message translates to:
  /// **'“Remove the shop\'s PIN” lets this phone start fresh: a full backup is made first, then the PIN and its recovery code are removed. Sales and all other data stay.'**
  String get sfxLeftResetHintPin;

  /// No description provided for @sfxResetActionPin.
  ///
  /// In en, this message translates to:
  /// **'Remove the shop\'s PIN'**
  String get sfxResetActionPin;

  /// No description provided for @sfxLeftKeepPin.
  ///
  /// In en, this message translates to:
  /// **'Keep the PIN'**
  String get sfxLeftKeepPin;

  /// No description provided for @sfxResetConfirmTitlePin.
  ///
  /// In en, this message translates to:
  /// **'Remove the shop\'s PIN?'**
  String get sfxResetConfirmTitlePin;

  /// No description provided for @sfxResetConfirmTextPin.
  ///
  /// In en, this message translates to:
  /// **'First a full backup of this phone is made and saved to Download/Souqi/Backups. Then the PIN and its recovery code are cleared. Sales, customers and everything else stay.'**
  String get sfxResetConfirmTextPin;

  /// No description provided for @sfxResetBackUpAndRemove.
  ///
  /// In en, this message translates to:
  /// **'Back up and remove'**
  String get sfxResetBackUpAndRemove;

  /// No description provided for @sfxResetPinReasonPin.
  ///
  /// In en, this message translates to:
  /// **'Enter the shop owner\'s PIN to remove it from this phone.'**
  String get sfxResetPinReasonPin;

  /// No description provided for @sfxResetBackupSavedTextPin.
  ///
  /// In en, this message translates to:
  /// **'Everything on this phone is in this file, in Download/Souqi/Backups. Keep its password. “Remove now” removes the PIN; Cancel changes nothing.'**
  String get sfxResetBackupSavedTextPin;

  /// No description provided for @sfxResetNowPin.
  ///
  /// In en, this message translates to:
  /// **'Remove now'**
  String get sfxResetNowPin;

  /// No description provided for @sfxResetBackupFailedPin.
  ///
  /// In en, this message translates to:
  /// **'The backup could not be made, so the PIN was not removed.'**
  String get sfxResetBackupFailedPin;

  /// No description provided for @sfxResetDonePin.
  ///
  /// In en, this message translates to:
  /// **'The PIN was removed. This phone has no PIN now.'**
  String get sfxResetDonePin;

  /// No description provided for @fixAuditOverpaid.
  ///
  /// In en, this message translates to:
  /// **'Payment larger than the debt'**
  String get fixAuditOverpaid;

  /// No description provided for @fixOverpaidTitle.
  ///
  /// In en, this message translates to:
  /// **'«{customer}» paid more than the debt'**
  String fixOverpaidTitle(String customer);

  /// No description provided for @fixOverpaidText.
  ///
  /// In en, this message translates to:
  /// **'Two devices took a payment without knowing of each other. The last payment was {paid}; {extra} of it is more than the customer owed and is now the customer\'s credit.'**
  String fixOverpaidText(String paid, String extra);

  /// No description provided for @fixOverpaidRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund {amount}'**
  String fixOverpaidRefund(String amount);

  /// No description provided for @fixOverpaidKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep as credit'**
  String get fixOverpaidKeep;

  /// No description provided for @fixOverpaidNote.
  ///
  /// In en, this message translates to:
  /// **'Overpayment refunded'**
  String get fixOverpaidNote;

  /// No description provided for @fixOverpaidRefunded.
  ///
  /// In en, this message translates to:
  /// **'Give {amount} back to the customer. The account is corrected.'**
  String fixOverpaidRefunded(String amount);

  /// No description provided for @fixPaymentReversedOn.
  ///
  /// In en, this message translates to:
  /// **'This payment was already reversed on «{device}».'**
  String fixPaymentReversedOn(String device);

  /// No description provided for @fixEntryReversedOn.
  ///
  /// In en, this message translates to:
  /// **'This entry was already reversed on «{device}».'**
  String fixEntryReversedOn(String device);

  /// No description provided for @fixPayOverTitle.
  ///
  /// In en, this message translates to:
  /// **'More than the customer owes'**
  String get fixPayOverTitle;

  /// No description provided for @fixPayOwesOnly.
  ///
  /// In en, this message translates to:
  /// **'The customer owes only {amount}.'**
  String fixPayOwesOnly(String amount);

  /// No description provided for @fixPayOwesNothing.
  ///
  /// In en, this message translates to:
  /// **'The customer owes nothing.'**
  String get fixPayOwesNothing;

  /// No description provided for @fixPayHasCredit.
  ///
  /// In en, this message translates to:
  /// **'The customer owes nothing and already has a credit of {amount}.'**
  String fixPayHasCredit(String amount);

  /// No description provided for @fixPayExtraCredit.
  ///
  /// In en, this message translates to:
  /// **'This payment is {paid}. The extra {extra} becomes the customer\'s credit.'**
  String fixPayExtraCredit(String paid, String extra);

  /// No description provided for @fixPaySaveCredit.
  ///
  /// In en, this message translates to:
  /// **'Save with credit'**
  String get fixPaySaveCredit;

  /// No description provided for @fixInvoicePaid.
  ///
  /// In en, this message translates to:
  /// **'Paid in full'**
  String get fixInvoicePaid;

  /// No description provided for @fixInvoiceRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining {left} of {total}'**
  String fixInvoiceRemaining(String left, String total);

  /// No description provided for @fixInvoiceUnpaid.
  ///
  /// In en, this message translates to:
  /// **'Not paid yet: {left}'**
  String fixInvoiceUnpaid(String left);

  /// No description provided for @fixPayChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the balance…'**
  String get fixPayChecking;

  /// No description provided for @fixAskWhoTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask who is selling every time'**
  String get fixAskWhoTitle;

  /// No description provided for @fixAskWhoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'On this device only. Off: whoever signed in stays signed in until they close their shift or tap “Switch user”. Protected places still ask for the PIN again.'**
  String get fixAskWhoSubtitle;

  /// No description provided for @fixOwnPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Your PIN again'**
  String get fixOwnPinTitle;

  /// No description provided for @fixOwnPinText.
  ///
  /// In en, this message translates to:
  /// **'You signed in a while ago. This part of the app asks for your PIN again.'**
  String get fixOwnPinText;

  /// No description provided for @fixZPerDevice.
  ///
  /// In en, this message translates to:
  /// **'Z report per device'**
  String get fixZPerDevice;

  /// No description provided for @fixZWholeShop.
  ///
  /// In en, this message translates to:
  /// **'Z report for the whole shop'**
  String get fixZWholeShop;

  /// No description provided for @fixProductEnable.
  ///
  /// In en, this message translates to:
  /// **'Re-enable'**
  String get fixProductEnable;

  /// No description provided for @fixProductEnabled.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is on sale again.'**
  String fixProductEnabled(String name);

  /// No description provided for @fixProductOffNote.
  ///
  /// In en, this message translates to:
  /// **'This product is switched off: it is not offered at a sale.'**
  String get fixProductOffNote;

  /// No description provided for @fixBarcodeOfInactive.
  ///
  /// In en, this message translates to:
  /// **'This barcode belongs to the deleted or switched-off product «{name}».'**
  String fixBarcodeOfInactive(String name);

  /// No description provided for @fixProductRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore «{name}»'**
  String fixProductRestore(String name);

  /// No description provided for @fixPermCorrectOthers.
  ///
  /// In en, this message translates to:
  /// **'Return or void other users\' sales'**
  String get fixPermCorrectOthers;

  /// No description provided for @fixOthersHint.
  ///
  /// In en, this message translates to:
  /// **'To return or void another user\'s sale, search for its invoice number.'**
  String get fixOthersHint;

  /// No description provided for @fixPaymentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get fixPaymentsTitle;

  /// No description provided for @fixPaymentsTotal.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get fixPaymentsTotal;

  /// No description provided for @fixPaymentsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No payments} =1{1 payment} other{{shown} payments}}'**
  String fixPaymentsCount(int count, String shown);

  /// No description provided for @fixPaymentsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No payments in this period.'**
  String get fixPaymentsEmpty;

  /// No description provided for @stkAuditWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Goods written off'**
  String get stkAuditWriteOff;

  /// No description provided for @stkAuditWriteOffCancel.
  ///
  /// In en, this message translates to:
  /// **'Write-off cancelled'**
  String get stkAuditWriteOffCancel;

  /// No description provided for @stkAuditSettings.
  ///
  /// In en, this message translates to:
  /// **'Stock settings changed'**
  String get stkAuditSettings;

  /// No description provided for @stkAuditRestZero.
  ///
  /// In en, this message translates to:
  /// **'Everything not counted set to 0'**
  String get stkAuditRestZero;

  /// No description provided for @stkAuditBelowZero.
  ///
  /// In en, this message translates to:
  /// **'Sold more than in stock, allowed by a manager'**
  String get stkAuditBelowZero;

  /// No description provided for @stkAuditOversold.
  ///
  /// In en, this message translates to:
  /// **'More sold than there was'**
  String get stkAuditOversold;

  /// No description provided for @stkAuditCountAgain.
  ///
  /// In en, this message translates to:
  /// **'A product must be counted again'**
  String get stkAuditCountAgain;

  /// No description provided for @stkReviewOversoldTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}»: more sold than there was'**
  String stkReviewOversoldTitle(String name);

  /// No description provided for @stkReviewOversoldText.
  ///
  /// In en, this message translates to:
  /// **'{qty} more sold than there was. The sales stay as they are. Count the product on the shelf.'**
  String stkReviewOversoldText(String qty);

  /// No description provided for @stkReviewCountAgainTitle.
  ///
  /// In en, this message translates to:
  /// **'Count «{name}» again'**
  String stkReviewCountAgainTitle(String name);

  /// No description provided for @stkReviewCountAgainText.
  ///
  /// In en, this message translates to:
  /// **'Another device recorded it in «{old}»; its unit is now «{unit}». The number may be wrong until you count it.'**
  String stkReviewCountAgainText(String old, String unit);

  /// No description provided for @stkHandInCount.
  ///
  /// In en, this message translates to:
  /// **'Count of «{name}»: {qty}'**
  String stkHandInCount(String name, String qty);

  /// No description provided for @stkHandInWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Write-off of «{name}»: {qty}'**
  String stkHandInWriteOff(String name, String qty);

  /// No description provided for @stkHandInOther.
  ///
  /// In en, this message translates to:
  /// **'Stock movement of «{name}»'**
  String stkHandInOther(String name);

  /// No description provided for @stkReasonDamaged.
  ///
  /// In en, this message translates to:
  /// **'Damaged'**
  String get stkReasonDamaged;

  /// No description provided for @stkReasonExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get stkReasonExpired;

  /// No description provided for @stkReasonOwnUse.
  ///
  /// In en, this message translates to:
  /// **'Own use'**
  String get stkReasonOwnUse;

  /// No description provided for @stkReasonTheft.
  ///
  /// In en, this message translates to:
  /// **'Theft'**
  String get stkReasonTheft;

  /// No description provided for @stkReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stkReasonOther;

  /// No description provided for @stkFactOn.
  ///
  /// In en, this message translates to:
  /// **'Stock switched on'**
  String get stkFactOn;

  /// No description provided for @stkFactOff.
  ///
  /// In en, this message translates to:
  /// **'Stock switched off'**
  String get stkFactOff;

  /// No description provided for @stkBelowWarn.
  ///
  /// In en, this message translates to:
  /// **'Warn'**
  String get stkBelowWarn;

  /// No description provided for @stkBelowForbid.
  ///
  /// In en, this message translates to:
  /// **'Forbid'**
  String get stkBelowForbid;

  /// No description provided for @stkBelowOff.
  ///
  /// In en, this message translates to:
  /// **'No warning'**
  String get stkBelowOff;

  /// No description provided for @stkFactBelow.
  ///
  /// In en, this message translates to:
  /// **'Selling more than in stock: {mode}'**
  String stkFactBelow(String mode);

  /// No description provided for @stkFactCountersOn.
  ///
  /// In en, this message translates to:
  /// **'Other devices count stock'**
  String get stkFactCountersOn;

  /// No description provided for @stkFactCountersOff.
  ///
  /// In en, this message translates to:
  /// **'Other devices do not count stock'**
  String get stkFactCountersOff;

  /// No description provided for @licenseFeatureInventory.
  ///
  /// In en, this message translates to:
  /// **'Stock'**
  String get licenseFeatureInventory;

  /// No description provided for @licenseFeaturePurchases.
  ///
  /// In en, this message translates to:
  /// **'Suppliers & purchases'**
  String get licenseFeaturePurchases;

  /// No description provided for @licenseFeatureMultiLocation.
  ///
  /// In en, this message translates to:
  /// **'Several locations'**
  String get licenseFeatureMultiLocation;

  /// No description provided for @stkPermView.
  ///
  /// In en, this message translates to:
  /// **'Open the stock list and a product\'s history'**
  String get stkPermView;

  /// No description provided for @stkPermCount.
  ///
  /// In en, this message translates to:
  /// **'Count the opening stock'**
  String get stkPermCount;

  /// No description provided for @stkPermAdjust.
  ///
  /// In en, this message translates to:
  /// **'Count one product, write goods off, set minimums'**
  String get stkPermAdjust;

  /// No description provided for @stkPermSellBelow.
  ///
  /// In en, this message translates to:
  /// **'Sell more than there is where it is forbidden'**
  String get stkPermSellBelow;

  /// No description provided for @stkTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock'**
  String get stkTitle;

  /// No description provided for @stkSettingsUse.
  ///
  /// In en, this message translates to:
  /// **'Keep stock'**
  String get stkSettingsUse;

  /// No description provided for @stkSettingsUseHint.
  ///
  /// In en, this message translates to:
  /// **'How many of each product are left. Every product starts as “not counted yet”; nothing changes at the sale until you count it.'**
  String get stkSettingsUseHint;

  /// No description provided for @stkSwitchOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch stock off?'**
  String get stkSwitchOffTitle;

  /// No description provided for @stkSwitchOffText.
  ///
  /// In en, this message translates to:
  /// **'The numbers are hidden, nothing is deleted. If you switch it on again later, everything must be counted again, because sales in between are not subtracted.'**
  String get stkSwitchOffText;

  /// No description provided for @stkSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'Switch off'**
  String get stkSwitchOff;

  /// No description provided for @stkSettingsBelowZero.
  ///
  /// In en, this message translates to:
  /// **'Selling more than in stock'**
  String get stkSettingsBelowZero;

  /// No description provided for @stkForbidOffline.
  ///
  /// In en, this message translates to:
  /// **'Each device goes by the numbers it knows: without a connection two devices may both sell the last piece. Both sales stand, and the main device tells you.'**
  String get stkForbidOffline;

  /// No description provided for @stkSettingsCounters.
  ///
  /// In en, this message translates to:
  /// **'Other devices can count stock'**
  String get stkSettingsCounters;

  /// No description provided for @stkSettingsCountersHint.
  ///
  /// In en, this message translates to:
  /// **'For a shop without users. With users, the roles decide.'**
  String get stkSettingsCountersHint;

  /// No description provided for @stkCountersOff.
  ///
  /// In en, this message translates to:
  /// **'Counting stock is switched off for this device. It is switched on on the main device: Settings → Stock.'**
  String get stkCountersOff;

  /// No description provided for @stkRestZero.
  ///
  /// In en, this message translates to:
  /// **'Everything not counted is 0'**
  String get stkRestZero;

  /// No description provided for @stkRestZeroHint.
  ///
  /// In en, this message translates to:
  /// **'For a new shop with empty shelves, or at the end of the first count.'**
  String get stkRestZeroHint;

  /// No description provided for @stkRestZeroText.
  ///
  /// In en, this message translates to:
  /// **'Products not counted yet: {count}. They get the number 0. What you counted stays as it is.'**
  String stkRestZeroText(String count);

  /// No description provided for @stkRestZeroNone.
  ///
  /// In en, this message translates to:
  /// **'Every product is counted.'**
  String get stkRestZeroNone;

  /// No description provided for @stkRestZeroDone.
  ///
  /// In en, this message translates to:
  /// **'Products set to 0: {count}'**
  String stkRestZeroDone(String count);

  /// No description provided for @stkSetZero.
  ///
  /// In en, this message translates to:
  /// **'Set to 0'**
  String get stkSetZero;

  /// No description provided for @stkAskRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Give managers the stock permissions?'**
  String get stkAskRolesTitle;

  /// No description provided for @stkAskRolesText.
  ///
  /// In en, this message translates to:
  /// **'The roles you have get nothing new by themselves. Managers could then see the stock, count, write goods off and sell more than there is.'**
  String get stkAskRolesText;

  /// No description provided for @stkAskRolesCosts.
  ///
  /// In en, this message translates to:
  /// **'Also see costs and the stock value'**
  String get stkAskRolesCosts;

  /// No description provided for @stkAskRolesYes.
  ///
  /// In en, this message translates to:
  /// **'Give them'**
  String get stkAskRolesYes;

  /// No description provided for @stkAskRolesNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get stkAskRolesNo;

  /// No description provided for @stkProgress.
  ///
  /// In en, this message translates to:
  /// **'{counted} of {total} counted'**
  String stkProgress(String counted, String total);

  /// No description provided for @stkFilterLow.
  ///
  /// In en, this message translates to:
  /// **'Low ({count})'**
  String stkFilterLow(String count);

  /// No description provided for @stkFilterNotCounted.
  ///
  /// In en, this message translates to:
  /// **'Not counted ({count})'**
  String stkFilterNotCounted(String count);

  /// No description provided for @stkFilterBelow.
  ///
  /// In en, this message translates to:
  /// **'Below zero ({count})'**
  String stkFilterBelow(String count);

  /// No description provided for @stkNotCounted.
  ///
  /// In en, this message translates to:
  /// **'Not counted yet'**
  String get stkNotCounted;

  /// No description provided for @stkMinimumIs.
  ///
  /// In en, this message translates to:
  /// **'Minimum {qty}'**
  String stkMinimumIs(String qty);

  /// No description provided for @stkListEmpty.
  ///
  /// In en, this message translates to:
  /// **'No products here'**
  String get stkListEmpty;

  /// No description provided for @stkCountAction.
  ///
  /// In en, this message translates to:
  /// **'Count'**
  String get stkCountAction;

  /// No description provided for @stkInStock.
  ///
  /// In en, this message translates to:
  /// **'In stock'**
  String get stkInStock;

  /// No description provided for @stkCountedOn.
  ///
  /// In en, this message translates to:
  /// **'Counted {date}'**
  String stkCountedOn(String date);

  /// No description provided for @stkLastSale.
  ///
  /// In en, this message translates to:
  /// **'Last sold {date}'**
  String stkLastSale(String date);

  /// No description provided for @stkICounted.
  ///
  /// In en, this message translates to:
  /// **'I counted…'**
  String get stkICounted;

  /// No description provided for @stkWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Write off'**
  String get stkWriteOff;

  /// No description provided for @stkMinimum.
  ///
  /// In en, this message translates to:
  /// **'Minimum'**
  String get stkMinimum;

  /// No description provided for @stkMinimumHint.
  ///
  /// In en, this message translates to:
  /// **'The app tells you when this many or fewer are left.'**
  String get stkMinimumHint;

  /// No description provided for @stkMinimumNone.
  ///
  /// In en, this message translates to:
  /// **'None: tells you at 0'**
  String get stkMinimumNone;

  /// No description provided for @stkMinimumRemove.
  ///
  /// In en, this message translates to:
  /// **'No minimum'**
  String get stkMinimumRemove;

  /// No description provided for @stkHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get stkHistory;

  /// No description provided for @stkHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet'**
  String get stkHistoryEmpty;

  /// No description provided for @stkLeft.
  ///
  /// In en, this message translates to:
  /// **'{qty} left'**
  String stkLeft(String qty);

  /// No description provided for @stkLeftArchived.
  ///
  /// In en, this message translates to:
  /// **'Archived year'**
  String get stkLeftArchived;

  /// No description provided for @stkMoveOpening.
  ///
  /// In en, this message translates to:
  /// **'First count'**
  String get stkMoveOpening;

  /// No description provided for @stkMoveCount.
  ///
  /// In en, this message translates to:
  /// **'Count'**
  String get stkMoveCount;

  /// No description provided for @stkMoveCountFix.
  ///
  /// In en, this message translates to:
  /// **'Correction of a count'**
  String get stkMoveCountFix;

  /// No description provided for @stkMoveSale.
  ///
  /// In en, this message translates to:
  /// **'Sale'**
  String get stkMoveSale;

  /// No description provided for @stkMoveSaleVoid.
  ///
  /// In en, this message translates to:
  /// **'Sale voided'**
  String get stkMoveSaleVoid;

  /// No description provided for @stkMoveReturn.
  ///
  /// In en, this message translates to:
  /// **'Return'**
  String get stkMoveReturn;

  /// No description provided for @stkMovePurchase.
  ///
  /// In en, this message translates to:
  /// **'Purchase'**
  String get stkMovePurchase;

  /// No description provided for @stkMovePurchaseVoid.
  ///
  /// In en, this message translates to:
  /// **'Purchase voided'**
  String get stkMovePurchaseVoid;

  /// No description provided for @stkMovePurchaseReturn.
  ///
  /// In en, this message translates to:
  /// **'Returned to the supplier'**
  String get stkMovePurchaseReturn;

  /// No description provided for @stkMoveTransferOut.
  ///
  /// In en, this message translates to:
  /// **'Moved to another place'**
  String get stkMoveTransferOut;

  /// No description provided for @stkMoveTransferIn.
  ///
  /// In en, this message translates to:
  /// **'Moved from another place'**
  String get stkMoveTransferIn;

  /// No description provided for @stkMoveWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Write-off'**
  String get stkMoveWriteOff;

  /// No description provided for @stkMoveMerge.
  ///
  /// In en, this message translates to:
  /// **'Products merged'**
  String get stkMoveMerge;

  /// No description provided for @stkMoveCost.
  ///
  /// In en, this message translates to:
  /// **'Cost changed'**
  String get stkMoveCost;

  /// No description provided for @stkMoveReversal.
  ///
  /// In en, this message translates to:
  /// **'Write-off cancelled'**
  String get stkMoveReversal;

  /// No description provided for @stkMoveOther.
  ///
  /// In en, this message translates to:
  /// **'Stock movement'**
  String get stkMoveOther;

  /// No description provided for @stkCancelWriteOff.
  ///
  /// In en, this message translates to:
  /// **'Cancel the write-off'**
  String get stkCancelWriteOff;

  /// No description provided for @stkCancelWriteOffText.
  ///
  /// In en, this message translates to:
  /// **'{qty} goes back into the stock.'**
  String stkCancelWriteOffText(String qty);

  /// No description provided for @stkCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get stkCancelled;

  /// No description provided for @stkCountTitle.
  ///
  /// In en, this message translates to:
  /// **'How many are there?'**
  String get stkCountTitle;

  /// No description provided for @stkCountNow.
  ///
  /// In en, this message translates to:
  /// **'In the app now: {qty}'**
  String stkCountNow(String qty);

  /// No description provided for @stkCountedLabel.
  ///
  /// In en, this message translates to:
  /// **'Counted'**
  String get stkCountedLabel;

  /// No description provided for @stkQtyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get stkQtyInvalid;

  /// No description provided for @stkHowMany.
  ///
  /// In en, this message translates to:
  /// **'How many'**
  String get stkHowMany;

  /// No description provided for @stkReason.
  ///
  /// In en, this message translates to:
  /// **'Why'**
  String get stkReason;

  /// No description provided for @stkNote.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get stkNote;

  /// No description provided for @stkCountTitlePage.
  ///
  /// In en, this message translates to:
  /// **'Count stock'**
  String get stkCountTitlePage;

  /// No description provided for @stkCountHint.
  ///
  /// In en, this message translates to:
  /// **'Scan a product, type how many, scan the next one.'**
  String get stkCountHint;

  /// No description provided for @stkModeType.
  ///
  /// In en, this message translates to:
  /// **'Type the number'**
  String get stkModeType;

  /// No description provided for @stkModeOne.
  ///
  /// In en, this message translates to:
  /// **'+1 per scan'**
  String get stkModeOne;

  /// No description provided for @stkSaveScan.
  ///
  /// In en, this message translates to:
  /// **'Save, scan next'**
  String get stkSaveScan;

  /// No description provided for @stkNotThisOne.
  ///
  /// In en, this message translates to:
  /// **'Not this one'**
  String get stkNotThisOne;

  /// No description provided for @stkAlreadyTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}»: already {qty}'**
  String stkAlreadyTitle(String name, String qty);

  /// No description provided for @stkAlreadyText.
  ///
  /// In en, this message translates to:
  /// **'Add what you count now to it (a second shelf), or replace it?'**
  String get stkAlreadyText;

  /// No description provided for @stkAlreadyAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get stkAlreadyAdd;

  /// No description provided for @stkAlreadyReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get stkAlreadyReplace;

  /// No description provided for @stkAddsTo.
  ///
  /// In en, this message translates to:
  /// **'Added to {qty}'**
  String stkAddsTo(String qty);

  /// No description provided for @stkPerPackage.
  ///
  /// In en, this message translates to:
  /// **'In {package}: each = {qty}'**
  String stkPerPackage(String package, String qty);

  /// No description provided for @stkIsInAll.
  ///
  /// In en, this message translates to:
  /// **'= {qty}'**
  String stkIsInAll(String qty);

  /// No description provided for @stkCountedJustNow.
  ///
  /// In en, this message translates to:
  /// **'Counted just now'**
  String get stkCountedJustNow;

  /// No description provided for @stkNextUncounted.
  ///
  /// In en, this message translates to:
  /// **'Not counted yet'**
  String get stkNextUncounted;

  /// No description provided for @stkAllCounted.
  ///
  /// In en, this message translates to:
  /// **'Every product is counted'**
  String get stkAllCounted;

  /// No description provided for @stkNotTracked.
  ///
  /// In en, this message translates to:
  /// **'The stock of «{name}» is not kept. Change that on the product\'s page.'**
  String stkNotTracked(String name);

  /// No description provided for @stkNotFound.
  ///
  /// In en, this message translates to:
  /// **'No product with this name or barcode'**
  String get stkNotFound;

  /// No description provided for @stkSavedLine.
  ///
  /// In en, this message translates to:
  /// **'«{name}»: {qty}'**
  String stkSavedLine(String name, String qty);

  /// No description provided for @stkCostOne.
  ///
  /// In en, this message translates to:
  /// **'Cost of one ({currency})'**
  String stkCostOne(String currency);

  /// No description provided for @stkValueTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock value'**
  String get stkValueTitle;

  /// No description provided for @stkValueTotal.
  ///
  /// In en, this message translates to:
  /// **'Value at cost'**
  String get stkValueTotal;

  /// No description provided for @stkValueUnknown.
  ///
  /// In en, this message translates to:
  /// **'Without a cost, not in the total: {count}'**
  String stkValueUnknown(String count);

  /// No description provided for @stkValueBelow.
  ///
  /// In en, this message translates to:
  /// **'Below zero: count these again'**
  String get stkValueBelow;

  /// No description provided for @stkValueBelowHint.
  ///
  /// In en, this message translates to:
  /// **'These numbers are a mistake, not goods. They are not subtracted.'**
  String get stkValueBelowHint;

  /// No description provided for @stkValueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing is counted yet'**
  String get stkValueEmpty;

  /// No description provided for @stkValueDevice.
  ///
  /// In en, this message translates to:
  /// **'As this device knows it, {time}'**
  String stkValueDevice(String time);

  /// No description provided for @stkHomeLow.
  ///
  /// In en, this message translates to:
  /// **'Low stock: {count}'**
  String stkHomeLow(String count);

  /// No description provided for @stkOnlyLeft.
  ///
  /// In en, this message translates to:
  /// **'Only {qty} left'**
  String stkOnlyLeft(String qty);

  /// No description provided for @stkWillBe.
  ///
  /// In en, this message translates to:
  /// **'Stock will be {qty}'**
  String stkWillBe(String qty);

  /// No description provided for @stkShortLine.
  ///
  /// In en, this message translates to:
  /// **'{name}: {qty} in stock'**
  String stkShortLine(String name, String qty);

  /// No description provided for @stkForbidden.
  ///
  /// In en, this message translates to:
  /// **'Not enough in stock. {items}'**
  String stkForbidden(String items);

  /// No description provided for @stkPinReason.
  ///
  /// In en, this message translates to:
  /// **'Sell more than in stock. {items}'**
  String stkPinReason(String items);

  /// No description provided for @stkReturnShelf.
  ///
  /// In en, this message translates to:
  /// **'Back on the shelf'**
  String get stkReturnShelf;

  /// No description provided for @stkReturnDamaged.
  ///
  /// In en, this message translates to:
  /// **'Damaged'**
  String get stkReturnDamaged;

  /// No description provided for @stkTrack.
  ///
  /// In en, this message translates to:
  /// **'Keep the stock of this product'**
  String get stkTrack;

  /// No description provided for @stkUnitChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'Count it in the new unit'**
  String get stkUnitChangedTitle;

  /// No description provided for @stkUnitChangedText.
  ///
  /// In en, this message translates to:
  /// **'The stock was {qty}. The unit is «{unit}» now, so the old number is not right any more.'**
  String stkUnitChangedText(String qty, String unit);

  /// No description provided for @stkSummaryLow.
  ///
  /// In en, this message translates to:
  /// **'Products low in stock'**
  String get stkSummaryLow;

  /// No description provided for @costAverage.
  ///
  /// In en, this message translates to:
  /// **'Average cost'**
  String get costAverage;

  /// No description provided for @costAverageHelper.
  ///
  /// In en, this message translates to:
  /// **'Worked out from your purchases. Sales already made keep the cost they were sold with.'**
  String get costAverageHelper;

  /// No description provided for @costCorrect.
  ///
  /// In en, this message translates to:
  /// **'Correct the cost'**
  String get costCorrect;

  /// No description provided for @costCorrectText.
  ///
  /// In en, this message translates to:
  /// **'From now on the average starts again from this cost. What you already sold does not change.'**
  String get costCorrectText;

  /// No description provided for @costCorrectReason.
  ///
  /// In en, this message translates to:
  /// **'Why?'**
  String get costCorrectReason;

  /// No description provided for @costCorrectReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Write why'**
  String get costCorrectReasonRequired;

  /// No description provided for @docKindPurchase.
  ///
  /// In en, this message translates to:
  /// **'Purchases and suppliers'**
  String get docKindPurchase;

  /// No description provided for @grpAll.
  ///
  /// In en, this message translates to:
  /// **'All groups'**
  String get grpAll;

  /// No description provided for @grpNone.
  ///
  /// In en, this message translates to:
  /// **'No group'**
  String get grpNone;

  /// No description provided for @grpField.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get grpField;

  /// No description provided for @grpNew.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get grpNew;

  /// No description provided for @grpRename.
  ///
  /// In en, this message translates to:
  /// **'Rename the group'**
  String get grpRename;

  /// No description provided for @grpName.
  ///
  /// In en, this message translates to:
  /// **'Name of the group'**
  String get grpName;

  /// No description provided for @grpNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a name'**
  String get grpNameRequired;

  /// No description provided for @grpTitle.
  ///
  /// In en, this message translates to:
  /// **'Product groups'**
  String get grpTitle;

  /// No description provided for @grpTaken.
  ///
  /// In en, this message translates to:
  /// **'There is already a group called «{name}»'**
  String grpTaken(String name);

  /// No description provided for @grpEmpty.
  ///
  /// In en, this message translates to:
  /// **'No groups yet. Put products together — drinks, cleaning, phones — and look at one group at a time in the products, the stock and the reports.'**
  String get grpEmpty;

  /// No description provided for @grpProducts.
  ///
  /// In en, this message translates to:
  /// **'Products: {count}'**
  String grpProducts(String count);

  /// No description provided for @grpOffBadge.
  ///
  /// In en, this message translates to:
  /// **'Switched off'**
  String get grpOffBadge;

  /// No description provided for @grpSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'Switch off'**
  String get grpSwitchOff;

  /// No description provided for @grpSwitchOn.
  ///
  /// In en, this message translates to:
  /// **'Switch on'**
  String get grpSwitchOn;

  /// No description provided for @grpUntickAll.
  ///
  /// In en, this message translates to:
  /// **'Untick all shown'**
  String get grpUntickAll;

  /// No description provided for @grpTickAll.
  ///
  /// In en, this message translates to:
  /// **'Tick all shown'**
  String get grpTickAll;

  /// No description provided for @grpNowIn.
  ///
  /// In en, this message translates to:
  /// **'Now in «{name}»'**
  String grpNowIn(String name);

  /// No description provided for @profitLosses.
  ///
  /// In en, this message translates to:
  /// **'Losses'**
  String get profitLosses;

  /// No description provided for @profitLossesHint.
  ///
  /// In en, this message translates to:
  /// **'Goods written off, and goods missing when you counted, at their cost'**
  String get profitLossesHint;

  /// No description provided for @profitNetHintLosses.
  ///
  /// In en, this message translates to:
  /// **'Gross profit less the expenses and the losses of the period.'**
  String get profitNetHintLosses;

  /// No description provided for @shiftCashSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Paid to suppliers'**
  String get shiftCashSuppliers;

  /// No description provided for @dailySummaryCashHintSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Cash sales − cash refunds − expenses and payments to suppliers from the drawer + debt payments in cash. Count the drawer and compare.'**
  String get dailySummaryCashHintSuppliers;

  /// No description provided for @stkCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Where the value comes from'**
  String get stkCheckTitle;

  /// No description provided for @stkCheckEven.
  ///
  /// In en, this message translates to:
  /// **'Everything adds up'**
  String get stkCheckEven;

  /// No description provided for @stkCheckDiffers.
  ///
  /// In en, this message translates to:
  /// **'Cost differences: {amount}'**
  String stkCheckDiffers(String amount);

  /// No description provided for @stkCheckOpening.
  ///
  /// In en, this message translates to:
  /// **'First counts'**
  String get stkCheckOpening;

  /// No description provided for @stkCheckPurchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases'**
  String get stkCheckPurchases;

  /// No description provided for @stkCheckSales.
  ///
  /// In en, this message translates to:
  /// **'Cost of what was sold'**
  String get stkCheckSales;

  /// No description provided for @stkCheckLosses.
  ///
  /// In en, this message translates to:
  /// **'Losses'**
  String get stkCheckLosses;

  /// No description provided for @stkCheckOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stkCheckOther;

  /// No description provided for @stkCheckExpected.
  ///
  /// In en, this message translates to:
  /// **'Should be worth'**
  String get stkCheckExpected;

  /// No description provided for @stkCheckNow.
  ///
  /// In en, this message translates to:
  /// **'Is worth now'**
  String get stkCheckNow;

  /// No description provided for @stkCheckHint.
  ///
  /// In en, this message translates to:
  /// **'A difference is normal: goods sold before a purchase was entered keep the cost known at that moment, and costs are rounded. It is not part of the profit.'**
  String get stkCheckHint;

  /// No description provided for @purTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchases'**
  String get purTitle;

  /// No description provided for @purSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Suppliers'**
  String get purSuppliers;

  /// No description provided for @purReceiveGoods.
  ///
  /// In en, this message translates to:
  /// **'Receive goods'**
  String get purReceiveGoods;

  /// No description provided for @purToPay.
  ///
  /// In en, this message translates to:
  /// **'To pay'**
  String get purToPay;

  /// No description provided for @purCashSupplier.
  ///
  /// In en, this message translates to:
  /// **'Cash purchase (no supplier)'**
  String get purCashSupplier;

  /// No description provided for @purWeOwe.
  ///
  /// In en, this message translates to:
  /// **'We owe {amount}'**
  String purWeOwe(String amount);

  /// No description provided for @purTheyOwe.
  ///
  /// In en, this message translates to:
  /// **'They owe us {amount}'**
  String purTheyOwe(String amount);

  /// No description provided for @purPaidInFull.
  ///
  /// In en, this message translates to:
  /// **'Paid in full: {amount}'**
  String purPaidInFull(String amount);

  /// No description provided for @purPayAll.
  ///
  /// In en, this message translates to:
  /// **'All of it: {amount}'**
  String purPayAll(String amount);

  /// No description provided for @purAllOfIt.
  ///
  /// In en, this message translates to:
  /// **'All of it: {amount}'**
  String purAllOfIt(String amount);

  /// No description provided for @purPaidWith.
  ///
  /// In en, this message translates to:
  /// **'Paid with'**
  String get purPaidWith;

  /// No description provided for @purHandedOver.
  ///
  /// In en, this message translates to:
  /// **'Handed over'**
  String get purHandedOver;

  /// No description provided for @purFromDrawer.
  ///
  /// In en, this message translates to:
  /// **'From the drawer'**
  String get purFromDrawer;

  /// No description provided for @purFromDrawerHint.
  ///
  /// In en, this message translates to:
  /// **'It leaves the cash of the open shift'**
  String get purFromDrawerHint;

  /// No description provided for @purEntryPurchase.
  ///
  /// In en, this message translates to:
  /// **'Purchase'**
  String get purEntryPurchase;

  /// No description provided for @purEntryPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get purEntryPayment;

  /// No description provided for @purEntryReturn.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back'**
  String get purEntryReturn;

  /// No description provided for @purEntryOpening.
  ///
  /// In en, this message translates to:
  /// **'Balance at the start'**
  String get purEntryOpening;

  /// No description provided for @purEntryAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Correction'**
  String get purEntryAdjustment;

  /// No description provided for @purEntryReversal.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get purEntryReversal;

  /// No description provided for @purEntryRefund.
  ///
  /// In en, this message translates to:
  /// **'Money back from the supplier'**
  String get purEntryRefund;

  /// No description provided for @purEntryOther.
  ///
  /// In en, this message translates to:
  /// **'Other entry'**
  String get purEntryOther;

  /// No description provided for @purErrVoided.
  ///
  /// In en, this message translates to:
  /// **'This purchase is already voided.'**
  String get purErrVoided;

  /// No description provided for @purErrReturned.
  ///
  /// In en, this message translates to:
  /// **'Goods of this purchase were sent back, so it can no longer be voided or corrected.'**
  String get purErrReturned;

  /// No description provided for @purErrTooMuch.
  ///
  /// In en, this message translates to:
  /// **'More than came and is still there to send back'**
  String get purErrTooMuch;

  /// No description provided for @purErrNothing.
  ///
  /// In en, this message translates to:
  /// **'Enter how many came'**
  String get purErrNothing;

  /// No description provided for @purErrCash.
  ///
  /// In en, this message translates to:
  /// **'A cash purchase has no supplier to owe: pay all of it now.'**
  String get purErrCash;

  /// No description provided for @purErrPaidTooMuch.
  ///
  /// In en, this message translates to:
  /// **'More than the purchase costs'**
  String get purErrPaidTooMuch;

  /// No description provided for @purErrSupplierGone.
  ///
  /// In en, this message translates to:
  /// **'This supplier is no longer there. Choose another.'**
  String get purErrSupplierGone;

  /// No description provided for @purErrGone.
  ///
  /// In en, this message translates to:
  /// **'«{name}» is no longer there. Remove the line and add it again.'**
  String purErrGone(String name);

  /// No description provided for @purErrNoRate.
  ///
  /// In en, this message translates to:
  /// **'{currency} has no exchange rate yet. Set it under Settings → Currencies.'**
  String purErrNoRate(String currency);

  /// No description provided for @purErrWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the rest of this purchase from {device}'**
  String purErrWaiting(String device);

  /// No description provided for @purErrEntry.
  ///
  /// In en, this message translates to:
  /// **'This entry cannot be cancelled.'**
  String get purErrEntry;

  /// No description provided for @purErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'This purchase is not on this device.'**
  String get purErrNotFound;

  /// No description provided for @purFactOn.
  ///
  /// In en, this message translates to:
  /// **'Switched on'**
  String get purFactOn;

  /// No description provided for @purFactOff.
  ///
  /// In en, this message translates to:
  /// **'Switched off'**
  String get purFactOff;

  /// No description provided for @purFactTaxIn.
  ///
  /// In en, this message translates to:
  /// **'Tax is part of the cost'**
  String get purFactTaxIn;

  /// No description provided for @purFactTaxOut.
  ///
  /// In en, this message translates to:
  /// **'Tax is not part of the cost'**
  String get purFactTaxOut;

  /// No description provided for @purReviewDeliveryTitle.
  ///
  /// In en, this message translates to:
  /// **'«{supplier}»: the same delivery twice?'**
  String purReviewDeliveryTitle(String supplier);

  /// No description provided for @purReviewDeliveryText.
  ///
  /// In en, this message translates to:
  /// **'Purchases {doc} and {other} carry the same supplier\'s number and the same amount. If it is one delivery, void one of them: its goods and what you owe go back.'**
  String purReviewDeliveryText(String doc, String other);

  /// No description provided for @purReviewVoidOne.
  ///
  /// In en, this message translates to:
  /// **'One delivery: void this one'**
  String get purReviewVoidOne;

  /// No description provided for @purReviewTwo.
  ///
  /// In en, this message translates to:
  /// **'Two deliveries'**
  String get purReviewTwo;

  /// No description provided for @purReviewVoidNote.
  ///
  /// In en, this message translates to:
  /// **'Entered twice'**
  String get purReviewVoidNote;

  /// No description provided for @purReviewSupplierTitle.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was added twice'**
  String purReviewSupplierTitle(String name);

  /// No description provided for @purReviewSupplierText.
  ///
  /// In en, this message translates to:
  /// **'Two devices made a supplier with this name or phone. If it is one, everything of the newer one goes to the older one: purchases, products and what you owe. It can be undone.'**
  String get purReviewSupplierText;

  /// No description provided for @purReviewOneSupplier.
  ///
  /// In en, this message translates to:
  /// **'It is one — merge'**
  String get purReviewOneSupplier;

  /// No description provided for @purReviewTwoSuppliers.
  ///
  /// In en, this message translates to:
  /// **'They are two'**
  String get purReviewTwoSuppliers;

  /// No description provided for @purHandInPurchase.
  ///
  /// In en, this message translates to:
  /// **'Purchase {doc} from «{supplier}»'**
  String purHandInPurchase(String doc, String supplier);

  /// No description provided for @purHandInVoid.
  ///
  /// In en, this message translates to:
  /// **'Purchase {doc} from «{supplier}» voided'**
  String purHandInVoid(String doc, String supplier);

  /// No description provided for @purHandInReturn.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back {doc} to «{supplier}»'**
  String purHandInReturn(String doc, String supplier);

  /// No description provided for @purHandInEntry.
  ///
  /// In en, this message translates to:
  /// **'{amount} on the account of «{supplier}»'**
  String purHandInEntry(String amount, String supplier);

  /// No description provided for @purNewSupplier.
  ///
  /// In en, this message translates to:
  /// **'New supplier'**
  String get purNewSupplier;

  /// No description provided for @purEditSupplier.
  ///
  /// In en, this message translates to:
  /// **'Edit the supplier'**
  String get purEditSupplier;

  /// No description provided for @purUsualCurrency.
  ///
  /// In en, this message translates to:
  /// **'Usual currency'**
  String get purUsualCurrency;

  /// No description provided for @purDeliveryDays.
  ///
  /// In en, this message translates to:
  /// **'Days until a delivery comes'**
  String get purDeliveryDays;

  /// No description provided for @purDeliversIn.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Delivers in 1 day} other{Delivers in {n} days}}'**
  String purDeliversIn(int n);

  /// No description provided for @purSupplierActive.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get purSupplierActive;

  /// No description provided for @purSupplierActiveHint.
  ///
  /// In en, this message translates to:
  /// **'Switched off, the supplier is not offered any more; the account stays.'**
  String get purSupplierActiveHint;

  /// No description provided for @purSameSupplierTitle.
  ///
  /// In en, this message translates to:
  /// **'Is it «{name}»?'**
  String purSameSupplierTitle(String name);

  /// No description provided for @purSameSupplierText.
  ///
  /// In en, this message translates to:
  /// **'A supplier with this name or phone is already there.'**
  String get purSameSupplierText;

  /// No description provided for @purSameSupplierNo.
  ///
  /// In en, this message translates to:
  /// **'No, add a new one'**
  String get purSameSupplierNo;

  /// No description provided for @purSameSupplierYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, use it'**
  String get purSameSupplierYes;

  /// No description provided for @purNoSuppliers.
  ///
  /// In en, this message translates to:
  /// **'No suppliers yet'**
  String get purNoSuppliers;

  /// No description provided for @purPickSupplier.
  ///
  /// In en, this message translates to:
  /// **'Choose the supplier'**
  String get purPickSupplier;

  /// No description provided for @purChooseSupplier.
  ///
  /// In en, this message translates to:
  /// **'Choose the supplier first'**
  String get purChooseSupplier;

  /// No description provided for @purSearchSupplier.
  ///
  /// In en, this message translates to:
  /// **'Search by name or phone'**
  String get purSearchSupplier;

  /// No description provided for @purAbout.
  ///
  /// In en, this message translates to:
  /// **'About {amount} in all'**
  String purAbout(String amount);

  /// No description provided for @purShowInactive.
  ///
  /// In en, this message translates to:
  /// **'Show the switched-off ones'**
  String get purShowInactive;

  /// No description provided for @purSwitchedOff.
  ///
  /// In en, this message translates to:
  /// **'Switched off'**
  String get purSwitchedOff;

  /// No description provided for @purNothingToPay.
  ///
  /// In en, this message translates to:
  /// **'Nothing to pay'**
  String get purNothingToPay;

  /// No description provided for @purOf.
  ///
  /// In en, this message translates to:
  /// **'of {amount}'**
  String purOf(String amount);

  /// No description provided for @purWasDue.
  ///
  /// In en, this message translates to:
  /// **'Was due {date}'**
  String purWasDue(String date);

  /// No description provided for @purDue.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String purDue(String date);

  /// No description provided for @purCancelDrawer.
  ///
  /// In en, this message translates to:
  /// **'The entry stays on the account, struck through, and a second one cancels it. It was paid from the drawer: the amount counts as back in the drawer of the open shift.'**
  String get purCancelDrawer;

  /// No description provided for @purCashHint.
  ///
  /// In en, this message translates to:
  /// **'For what you buy without a supplier, such as at the market. It is always paid at once, so nothing is owed here.'**
  String get purCashHint;

  /// No description provided for @purOweNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing is owed'**
  String get purOweNothing;

  /// No description provided for @purPay.
  ///
  /// In en, this message translates to:
  /// **'Pay'**
  String get purPay;

  /// No description provided for @purAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get purAccount;

  /// No description provided for @purCorrectBalance.
  ///
  /// In en, this message translates to:
  /// **'Correct the balance'**
  String get purCorrectBalance;

  /// No description provided for @purNumber.
  ///
  /// In en, this message translates to:
  /// **'Purchase {no}'**
  String purNumber(String no);

  /// No description provided for @purPaidAs.
  ///
  /// In en, this message translates to:
  /// **'Paid as {amount}'**
  String purPaidAs(String amount);

  /// No description provided for @purPayWhichDebt.
  ///
  /// In en, this message translates to:
  /// **'Which debt is paid'**
  String get purPayWhichDebt;

  /// No description provided for @purMoreThanOwed.
  ///
  /// In en, this message translates to:
  /// **'{amount} more than you owe. It stays on the account in your favour.'**
  String purMoreThanOwed(String amount);

  /// No description provided for @purOweThem.
  ///
  /// In en, this message translates to:
  /// **'We owe them'**
  String get purOweThem;

  /// No description provided for @purOweUs.
  ///
  /// In en, this message translates to:
  /// **'They owe us'**
  String get purOweUs;

  /// No description provided for @purOweMore.
  ///
  /// In en, this message translates to:
  /// **'We owe more'**
  String get purOweMore;

  /// No description provided for @purOweLess.
  ///
  /// In en, this message translates to:
  /// **'We owe less'**
  String get purOweLess;

  /// No description provided for @purNoDate.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get purNoDate;

  /// No description provided for @purSameDeliveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Is this delivery entered already?'**
  String get purSameDeliveryTitle;

  /// No description provided for @purSameDeliveryText.
  ///
  /// In en, this message translates to:
  /// **'Number {doc} of «{supplier}» is on purchase {no} of {day}.'**
  String purSameDeliveryText(
    String doc,
    String supplier,
    String no,
    String day,
  );

  /// No description provided for @purSameDeliveryBack.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get purSameDeliveryBack;

  /// No description provided for @purSameDeliveryAnyway.
  ///
  /// In en, this message translates to:
  /// **'Receive it anyway'**
  String get purSameDeliveryAnyway;

  /// No description provided for @purRemoveLine.
  ///
  /// In en, this message translates to:
  /// **'Remove the line'**
  String get purRemoveLine;

  /// No description provided for @purPiece.
  ///
  /// In en, this message translates to:
  /// **'piece'**
  String get purPiece;

  /// No description provided for @purPriceOf.
  ///
  /// In en, this message translates to:
  /// **'Price per {unit}'**
  String purPriceOf(String unit);

  /// No description provided for @purBuyingPrice.
  ///
  /// In en, this message translates to:
  /// **'Buying price'**
  String get purBuyingPrice;

  /// No description provided for @purIsFor.
  ///
  /// In en, this message translates to:
  /// **'= {price} per {unit}'**
  String purIsFor(String price, String unit);

  /// No description provided for @purFree.
  ///
  /// In en, this message translates to:
  /// **'Came free as well'**
  String get purFree;

  /// No description provided for @purLineDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount on this line'**
  String get purLineDiscount;

  /// No description provided for @purExpires.
  ///
  /// In en, this message translates to:
  /// **'Expiry date'**
  String get purExpires;

  /// No description provided for @purShelfBefore.
  ///
  /// In en, this message translates to:
  /// **'On the shelf before this delivery'**
  String get purShelfBefore;

  /// No description provided for @purShelfHint.
  ///
  /// In en, this message translates to:
  /// **'This product is not counted yet. Enter what you had before, and it is counted. Leave it empty to count it later.'**
  String get purShelfHint;

  /// No description provided for @purCorrectTitle.
  ///
  /// In en, this message translates to:
  /// **'Correct the purchase'**
  String get purCorrectTitle;

  /// No description provided for @purAddProduct.
  ///
  /// In en, this message translates to:
  /// **'Scan or search a product'**
  String get purAddProduct;

  /// No description provided for @purNewProduct.
  ///
  /// In en, this message translates to:
  /// **'New product «{name}»'**
  String purNewProduct(String name);

  /// No description provided for @purDocNo.
  ///
  /// In en, this message translates to:
  /// **'Supplier\'s invoice number'**
  String get purDocNo;

  /// No description provided for @purCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get purCurrency;

  /// No description provided for @purNoLines.
  ///
  /// In en, this message translates to:
  /// **'Nothing on the list yet. Scan or search what came.'**
  String get purNoLines;

  /// No description provided for @purSameDay.
  ///
  /// In en, this message translates to:
  /// **'The corrected purchase keeps its date'**
  String get purSameDay;

  /// No description provided for @purDay.
  ///
  /// In en, this message translates to:
  /// **'Day it came'**
  String get purDay;

  /// No description provided for @purToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get purToday;

  /// No description provided for @purMoreCosts.
  ///
  /// In en, this message translates to:
  /// **'Invoice date, due date, discount, transport, tax, note'**
  String get purMoreCosts;

  /// No description provided for @purMorePlain.
  ///
  /// In en, this message translates to:
  /// **'Invoice date, due date, note'**
  String get purMorePlain;

  /// No description provided for @purPaidNow.
  ///
  /// In en, this message translates to:
  /// **'Paid now'**
  String get purPaidNow;

  /// No description provided for @purPaidNowHint.
  ///
  /// In en, this message translates to:
  /// **'All or a part. What is left is owed to the supplier.'**
  String get purPaidNowHint;

  /// No description provided for @purSaveCorrection.
  ///
  /// In en, this message translates to:
  /// **'Save the correction'**
  String get purSaveCorrection;

  /// No description provided for @purReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get purReceive;

  /// No description provided for @purDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get purDiscount;

  /// No description provided for @purTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get purTransport;

  /// No description provided for @purTransportElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Transport was paid to somebody else'**
  String get purTransportElsewhere;

  /// No description provided for @purTransportElsewhereHint.
  ///
  /// In en, this message translates to:
  /// **'It is part of what the goods cost, but you do not owe it to the supplier.'**
  String get purTransportElsewhereHint;

  /// No description provided for @purTransportApart.
  ///
  /// In en, this message translates to:
  /// **'Transport, paid apart'**
  String get purTransportApart;

  /// No description provided for @purNotAnExpense.
  ///
  /// In en, this message translates to:
  /// **'Do not enter it as an expense too: it is already part of the cost.'**
  String get purNotAnExpense;

  /// No description provided for @purTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get purTax;

  /// No description provided for @purTaxInCost.
  ///
  /// In en, this message translates to:
  /// **'Tax is part of the cost'**
  String get purTaxInCost;

  /// No description provided for @purTaxInCostHint.
  ///
  /// In en, this message translates to:
  /// **'Switch it off if you get the tax on purchases back'**
  String get purTaxInCostHint;

  /// No description provided for @purTaxNotInCost.
  ///
  /// In en, this message translates to:
  /// **'not in the cost'**
  String get purTaxNotInCost;

  /// No description provided for @purDocDay.
  ///
  /// In en, this message translates to:
  /// **'Date on the supplier\'s invoice'**
  String get purDocDay;

  /// No description provided for @purSomePricesMissing.
  ///
  /// In en, this message translates to:
  /// **'Some prices are missing. They can be filled in later.'**
  String get purSomePricesMissing;

  /// No description provided for @purFreeCount.
  ///
  /// In en, this message translates to:
  /// **'+ {qty} free'**
  String purFreeCount(String qty);

  /// No description provided for @purExpiresOn.
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String purExpiresOn(String date);

  /// No description provided for @purPriceMissing.
  ///
  /// In en, this message translates to:
  /// **'No price'**
  String get purPriceMissing;

  /// No description provided for @purPaperPurchase.
  ///
  /// In en, this message translates to:
  /// **'Goods received'**
  String get purPaperPurchase;

  /// No description provided for @purPaperReturn.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back'**
  String get purPaperReturn;

  /// No description provided for @purPaperPurchaseNo.
  ///
  /// In en, this message translates to:
  /// **'Purchase {no}'**
  String purPaperPurchaseNo(String no);

  /// No description provided for @purPaperReturnNo.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back {no}'**
  String purPaperReturnNo(String no);

  /// No description provided for @purPaperFromPurchase.
  ///
  /// In en, this message translates to:
  /// **'From purchase {no}'**
  String purPaperFromPurchase(String no);

  /// No description provided for @purPaperFree.
  ///
  /// In en, this message translates to:
  /// **'+ {qty} free'**
  String purPaperFree(String qty);

  /// No description provided for @purPaperSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get purPaperSupplier;

  /// No description provided for @purPaperCashBack.
  ///
  /// In en, this message translates to:
  /// **'Money back'**
  String get purPaperCashBack;

  /// No description provided for @purPaperRest.
  ///
  /// In en, this message translates to:
  /// **'Still owed'**
  String get purPaperRest;

  /// No description provided for @purPaperOffDebt.
  ///
  /// In en, this message translates to:
  /// **'Taken off the debt'**
  String get purPaperOffDebt;

  /// No description provided for @purPaperVoucher.
  ///
  /// In en, this message translates to:
  /// **'Payment to a supplier'**
  String get purPaperVoucher;

  /// No description provided for @purPaperVoucherNo.
  ///
  /// In en, this message translates to:
  /// **'Voucher {no}'**
  String purPaperVoucherNo(String no);

  /// No description provided for @purPaperPaidTo.
  ///
  /// In en, this message translates to:
  /// **'Paid to'**
  String get purPaperPaidTo;

  /// No description provided for @purPaperPaidAs.
  ///
  /// In en, this message translates to:
  /// **'Paid as'**
  String get purPaperPaidAs;

  /// No description provided for @purPaperStatement.
  ///
  /// In en, this message translates to:
  /// **'Supplier\'s statement'**
  String get purPaperStatement;

  /// No description provided for @purVoidTitle.
  ///
  /// In en, this message translates to:
  /// **'Void purchase {no}?'**
  String purVoidTitle(String no);

  /// No description provided for @purVoidText.
  ///
  /// In en, this message translates to:
  /// **'Its goods are taken off the stock again and you no longer owe it. The purchase stays on the list, marked voided.'**
  String get purVoidText;

  /// No description provided for @purVoidTextPaid.
  ///
  /// In en, this message translates to:
  /// **'Its goods are taken off the stock again and you no longer owe it. The payment made with it is cancelled too: what came from the drawer counts as back in the drawer.'**
  String get purVoidTextPaid;

  /// No description provided for @purVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get purVoid;

  /// No description provided for @purReasonPrices.
  ///
  /// In en, this message translates to:
  /// **'Prices filled in'**
  String get purReasonPrices;

  /// No description provided for @purCorrectText.
  ///
  /// In en, this message translates to:
  /// **'The old purchase is voided and the corrected one takes its place, with the same date.'**
  String get purCorrectText;

  /// No description provided for @purCorrect.
  ///
  /// In en, this message translates to:
  /// **'Correct'**
  String get purCorrect;

  /// No description provided for @purVoidedBadge.
  ///
  /// In en, this message translates to:
  /// **'Voided'**
  String get purVoidedBadge;

  /// No description provided for @purPricesMissingBadge.
  ///
  /// In en, this message translates to:
  /// **'Prices missing'**
  String get purPricesMissingBadge;

  /// No description provided for @purReturnedBadge.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back'**
  String get purReturnedBadge;

  /// No description provided for @purReturnGoods.
  ///
  /// In en, this message translates to:
  /// **'Send goods back'**
  String get purReturnGoods;

  /// No description provided for @purCorrectedBy.
  ///
  /// In en, this message translates to:
  /// **'Show the corrected purchase'**
  String get purCorrectedBy;

  /// No description provided for @purCorrects.
  ///
  /// In en, this message translates to:
  /// **'Show the purchase it corrects'**
  String get purCorrects;

  /// No description provided for @purUnpaid.
  ///
  /// In en, this message translates to:
  /// **'Still to pay: {amount}'**
  String purUnpaid(String amount);

  /// No description provided for @purFillPrices.
  ///
  /// In en, this message translates to:
  /// **'Fill in the prices'**
  String get purFillPrices;

  /// No description provided for @purChangedCosts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 cost changed} other{{n} costs changed}}'**
  String purChangedCosts(int n);

  /// No description provided for @purCodesMissing.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Load the code of 1 card} other{Load the codes of {n} cards}}'**
  String purCodesMissing(int n);

  /// No description provided for @purSentBack.
  ///
  /// In en, this message translates to:
  /// **'Sent back'**
  String get purSentBack;

  /// No description provided for @purCameBack.
  ///
  /// In en, this message translates to:
  /// **'{amount} came back'**
  String purCameBack(String amount);

  /// No description provided for @purReturnedCount.
  ///
  /// In en, this message translates to:
  /// **'{qty} sent back'**
  String purReturnedCount(String qty);

  /// No description provided for @purCostsEach.
  ///
  /// In en, this message translates to:
  /// **'Cost of one: {amount}'**
  String purCostsEach(String amount);

  /// No description provided for @purNoMoreThan.
  ///
  /// In en, this message translates to:
  /// **'No more than {amount}'**
  String purNoMoreThan(String amount);

  /// No description provided for @purNothingLeft.
  ///
  /// In en, this message translates to:
  /// **'Nothing of this purchase is left to send back'**
  String get purNothingLeft;

  /// No description provided for @purReturnWorth.
  ///
  /// In en, this message translates to:
  /// **'Worth {amount}'**
  String purReturnWorth(String amount);

  /// No description provided for @purPaidBack.
  ///
  /// In en, this message translates to:
  /// **'The supplier gave money back'**
  String get purPaidBack;

  /// No description provided for @purPaidBackHint.
  ///
  /// In en, this message translates to:
  /// **'Otherwise you simply owe that much less'**
  String get purPaidBackHint;

  /// No description provided for @purCashGivesBack.
  ///
  /// In en, this message translates to:
  /// **'A cash purchase has no account, so the money comes back at once.'**
  String get purCashGivesBack;

  /// No description provided for @purToDrawer.
  ///
  /// In en, this message translates to:
  /// **'Put into the drawer'**
  String get purToDrawer;

  /// No description provided for @purSendBack.
  ///
  /// In en, this message translates to:
  /// **'Send back'**
  String get purSendBack;

  /// No description provided for @purLeftToReturn.
  ///
  /// In en, this message translates to:
  /// **'Up to {qty}'**
  String purLeftToReturn(String qty);

  /// No description provided for @purHowManyBack.
  ///
  /// In en, this message translates to:
  /// **'How many go back'**
  String get purHowManyBack;

  /// No description provided for @purSellingPrice.
  ///
  /// In en, this message translates to:
  /// **'Selling price'**
  String get purSellingPrice;

  /// No description provided for @purChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'Changed costs'**
  String get purChangedTitle;

  /// No description provided for @purNoChanges.
  ///
  /// In en, this message translates to:
  /// **'No cost changed'**
  String get purNoChanges;

  /// No description provided for @purChangedHint.
  ///
  /// In en, this message translates to:
  /// **'The suggested price keeps the margin you had. Nothing changes until you tap it.'**
  String get purChangedHint;

  /// No description provided for @purCostWas.
  ///
  /// In en, this message translates to:
  /// **'Cost {cost}'**
  String purCostWas(String cost);

  /// No description provided for @purCostNow.
  ///
  /// In en, this message translates to:
  /// **'Now {cost}'**
  String purCostNow(String cost);

  /// No description provided for @purPriceToday.
  ///
  /// In en, this message translates to:
  /// **'Sells for {price}'**
  String purPriceToday(String price);

  /// No description provided for @purMarginLeft.
  ///
  /// In en, this message translates to:
  /// **'Margin now {percent}'**
  String purMarginLeft(String percent);

  /// No description provided for @purPriceSet.
  ///
  /// In en, this message translates to:
  /// **'Price is {price} now'**
  String purPriceSet(String price);

  /// No description provided for @purSetPrice.
  ///
  /// In en, this message translates to:
  /// **'Sell for {price}'**
  String purSetPrice(String price);

  /// No description provided for @purOtherPrice.
  ///
  /// In en, this message translates to:
  /// **'Another price'**
  String get purOtherPrice;

  /// No description provided for @purNoPurchases.
  ///
  /// In en, this message translates to:
  /// **'No purchases yet. Tap «Receive goods» when a delivery comes.'**
  String get purNoPurchases;

  /// No description provided for @purNothingFound.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get purNothingFound;

  /// No description provided for @purSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Supplier, number or product'**
  String get purSearchHint;

  /// No description provided for @purFilterMissing.
  ///
  /// In en, this message translates to:
  /// **'Prices missing ({count})'**
  String purFilterMissing(String count);

  /// No description provided for @purDraft.
  ///
  /// In en, this message translates to:
  /// **'Not received yet'**
  String get purDraft;

  /// No description provided for @purLineCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{No products} =1{1 product} other{{n} products}}'**
  String purLineCount(int n);

  /// No description provided for @purDraftDelete.
  ///
  /// In en, this message translates to:
  /// **'Throw this delivery away?'**
  String get purDraftDelete;

  /// No description provided for @purDraftDeleteText.
  ///
  /// In en, this message translates to:
  /// **'What was typed in is deleted. Nothing was received yet.'**
  String get purDraftDeleteText;

  /// No description provided for @purAskRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Give managers the purchase permissions?'**
  String get purAskRolesTitle;

  /// No description provided for @purAskRolesText.
  ///
  /// In en, this message translates to:
  /// **'The roles you have get nothing new by themselves. Managers could then receive goods, keep the suppliers and pay them.'**
  String get purAskRolesText;

  /// No description provided for @purSettingsUse.
  ///
  /// In en, this message translates to:
  /// **'Enter purchases'**
  String get purSettingsUse;

  /// No description provided for @purSettingsUseHint.
  ///
  /// In en, this message translates to:
  /// **'Suppliers, deliveries, what you owe them, and the average cost of each product'**
  String get purSettingsUseHint;

  /// No description provided for @purOnTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter purchases from now on?'**
  String get purOnTitle;

  /// No description provided for @purOnText.
  ///
  /// In en, this message translates to:
  /// **'From now on the cost of a product comes from what you buy. It starts from the cost it has today.'**
  String get purOnText;

  /// No description provided for @purOnExpenses.
  ///
  /// In en, this message translates to:
  /// **'Do not enter deliveries as expenses any more. The profit already counts the cost of what you sell, so they would be counted twice.'**
  String get purOnExpenses;

  /// No description provided for @purOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop entering purchases?'**
  String get purOffTitle;

  /// No description provided for @purOffText.
  ///
  /// In en, this message translates to:
  /// **'Purchases and suppliers are hidden, nothing is deleted. Each product keeps the average cost it has now as its cost.'**
  String get purOffText;

  /// No description provided for @purSwitchOn.
  ///
  /// In en, this message translates to:
  /// **'Switch on'**
  String get purSwitchOn;

  /// No description provided for @purSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'Switch off'**
  String get purSwitchOff;

  /// No description provided for @purPermReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive goods, send them back, void a purchase'**
  String get purPermReceive;

  /// No description provided for @purPermSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Add and edit suppliers, correct what is owed'**
  String get purPermSuppliers;

  /// No description provided for @purPermPay.
  ///
  /// In en, this message translates to:
  /// **'See what is owed to suppliers and pay them'**
  String get purPermPay;

  /// No description provided for @purAuditVoid.
  ///
  /// In en, this message translates to:
  /// **'Purchase voided'**
  String get purAuditVoid;

  /// No description provided for @purAuditReturn.
  ///
  /// In en, this message translates to:
  /// **'Goods sent back to a supplier'**
  String get purAuditReturn;

  /// No description provided for @purAuditReversal.
  ///
  /// In en, this message translates to:
  /// **'Supplier entry cancelled'**
  String get purAuditReversal;

  /// No description provided for @purAuditAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Supplier balance corrected'**
  String get purAuditAdjustment;

  /// No description provided for @purAuditCostSet.
  ///
  /// In en, this message translates to:
  /// **'Cost corrected'**
  String get purAuditCostSet;

  /// No description provided for @purAuditSettings.
  ///
  /// In en, this message translates to:
  /// **'Purchases setting changed'**
  String get purAuditSettings;

  /// No description provided for @purAuditSameDelivery.
  ///
  /// In en, this message translates to:
  /// **'One delivery perhaps entered twice'**
  String get purAuditSameDelivery;

  /// No description provided for @purAuditSameSupplier.
  ///
  /// In en, this message translates to:
  /// **'One supplier perhaps added twice'**
  String get purAuditSameSupplier;

  /// No description provided for @locUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown place'**
  String get locUnknown;

  /// No description provided for @locOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get locOnTheWay;

  /// No description provided for @locShop.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get locShop;

  /// No description provided for @locNameTaken.
  ///
  /// In en, this message translates to:
  /// **'Another place has this name.'**
  String get locNameTaken;

  /// No description provided for @locNoName.
  ///
  /// In en, this message translates to:
  /// **'Type a name.'**
  String get locNoName;

  /// No description provided for @locInUse.
  ///
  /// In en, this message translates to:
  /// **'A device sells from this place: {names}. Give it another place first.'**
  String locInUse(String names);

  /// No description provided for @locFixed.
  ///
  /// In en, this message translates to:
  /// **'This place cannot be changed this way.'**
  String get locFixed;

  /// No description provided for @locAskRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Give managers the permissions for places?'**
  String get locAskRolesTitle;

  /// No description provided for @locAskRolesText.
  ///
  /// In en, this message translates to:
  /// **'The roles you have get nothing new by themselves. Managers could then send and receive goods between places and apply stocktakes.'**
  String get locAskRolesText;

  /// No description provided for @locSettingsUse.
  ///
  /// In en, this message translates to:
  /// **'Several places'**
  String get locSettingsUse;

  /// No description provided for @locSettingsUseHint.
  ///
  /// In en, this message translates to:
  /// **'Warehouses and vans, transfers between them, stocktakes with several people'**
  String get locSettingsUseHint;

  /// No description provided for @locPlacesTitle.
  ///
  /// In en, this message translates to:
  /// **'Places'**
  String get locPlacesTitle;

  /// No description provided for @locPlacesHint.
  ///
  /// In en, this message translates to:
  /// **'Warehouses, vans, and where each device sells from'**
  String get locPlacesHint;

  /// No description provided for @locOnTitle.
  ///
  /// In en, this message translates to:
  /// **'Use several places?'**
  String get locOnTitle;

  /// No description provided for @locOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop using several places?'**
  String get locOffTitle;

  /// No description provided for @locOnText.
  ///
  /// In en, this message translates to:
  /// **'You can then add warehouses and vans, choose where each device sells from, send goods between places and count with several people. Until you add a place, nothing changes.'**
  String get locOnText;

  /// No description provided for @locOffText.
  ///
  /// In en, this message translates to:
  /// **'Every device sells from the shop again and no screen names a place. Nothing is deleted; goods on the way stay on the way.'**
  String get locOffText;

  /// No description provided for @locSwitchOn.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get locSwitchOn;

  /// No description provided for @locSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get locSwitchOff;

  /// No description provided for @locAdd.
  ///
  /// In en, this message translates to:
  /// **'New place'**
  String get locAdd;

  /// No description provided for @locSwitchedOff.
  ///
  /// In en, this message translates to:
  /// **'Switched off'**
  String get locSwitchedOff;

  /// No description provided for @locNeedsReceiptShort.
  ///
  /// In en, this message translates to:
  /// **'Receives with confirmation'**
  String get locNeedsReceiptShort;

  /// No description provided for @locOneStepShort.
  ///
  /// In en, this message translates to:
  /// **'Receives in one step'**
  String get locOneStepShort;

  /// No description provided for @locDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Where each device sells from'**
  String get locDevicesTitle;

  /// No description provided for @locDevicesHint.
  ///
  /// In en, this message translates to:
  /// **'A sale takes its goods from this place. Nothing in the past moves.'**
  String get locDevicesHint;

  /// No description provided for @locKindShop.
  ///
  /// In en, this message translates to:
  /// **'The shop'**
  String get locKindShop;

  /// No description provided for @locKindVan.
  ///
  /// In en, this message translates to:
  /// **'Van'**
  String get locKindVan;

  /// No description provided for @locKindWarehouse.
  ///
  /// In en, this message translates to:
  /// **'Warehouse'**
  String get locKindWarehouse;

  /// No description provided for @locName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get locName;

  /// No description provided for @locNeedsReceipt.
  ///
  /// In en, this message translates to:
  /// **'Receive with confirmation'**
  String get locNeedsReceipt;

  /// No description provided for @locNeedsReceiptHint.
  ///
  /// In en, this message translates to:
  /// **'Goods sent here stay \"on the way\" until somebody here says what came. Off: they arrive at once (a warehouse beside the shop).'**
  String get locNeedsReceiptHint;

  /// No description provided for @locEmptyNow.
  ///
  /// In en, this message translates to:
  /// **'Empty now'**
  String get locEmptyNow;

  /// No description provided for @locEmptyNowHint.
  ///
  /// In en, this message translates to:
  /// **'Every product starts at 0 here; nothing to count'**
  String get locEmptyNowHint;

  /// No description provided for @locActive.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get locActive;

  /// No description provided for @locActiveHint.
  ///
  /// In en, this message translates to:
  /// **'Switched off, the place keeps its history and is offered nowhere'**
  String get locActiveHint;

  /// No description provided for @locTakeFrom.
  ///
  /// In en, this message translates to:
  /// **'Take from'**
  String get locTakeFrom;

  /// No description provided for @locTakeFromPlace.
  ///
  /// In en, this message translates to:
  /// **'From: {place}'**
  String locTakeFromPlace(String place);

  /// No description provided for @locChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a place'**
  String get locChoose;

  /// No description provided for @sttClosed.
  ///
  /// In en, this message translates to:
  /// **'This stocktake is finished. Nothing more is counted in it.'**
  String get sttClosed;

  /// No description provided for @sttWhere.
  ///
  /// In en, this message translates to:
  /// **'Where (optional)'**
  String get sttWhere;

  /// No description provided for @sttWhereHint.
  ///
  /// In en, this message translates to:
  /// **'Fridge, back room…'**
  String get sttWhereHint;

  /// No description provided for @sttCountHintHidden.
  ///
  /// In en, this message translates to:
  /// **'Scan or search, then type how many you see. Lines of one product are added up. The main device compares them later.'**
  String get sttCountHintHidden;

  /// No description provided for @sttCountHint.
  ///
  /// In en, this message translates to:
  /// **'Scan or search, then type how many you see. Lines of one product are added up.'**
  String get sttCountHint;

  /// No description provided for @sttMyLines.
  ///
  /// In en, this message translates to:
  /// **'Counted on this device — tap a mistake to count it again'**
  String get sttMyLines;

  /// No description provided for @sttExpected.
  ///
  /// In en, this message translates to:
  /// **'There should be {qty}'**
  String sttExpected(String qty);

  /// No description provided for @xfrTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get xfrTitle;

  /// No description provided for @xfrSend.
  ///
  /// In en, this message translates to:
  /// **'Send goods'**
  String get xfrSend;

  /// No description provided for @xfrSendCount.
  ///
  /// In en, this message translates to:
  /// **'Send {nCount, plural, =1{1 product} other{{count} products}}'**
  String xfrSendCount(int nCount, String count);

  /// No description provided for @xfrWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get xfrWaiting;

  /// No description provided for @xfrNone.
  ///
  /// In en, this message translates to:
  /// **'No transfers yet.'**
  String get xfrNone;

  /// No description provided for @xfrNoneWaiting.
  ///
  /// In en, this message translates to:
  /// **'Nothing is on the way.'**
  String get xfrNoneWaiting;

  /// No description provided for @xfrFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get xfrFrom;

  /// No description provided for @xfrTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get xfrTo;

  /// No description provided for @xfrAddHint.
  ///
  /// In en, this message translates to:
  /// **'Search or scan the products to send.'**
  String get xfrAddHint;

  /// No description provided for @xfrHowMany.
  ///
  /// In en, this message translates to:
  /// **'How many to send?'**
  String get xfrHowMany;

  /// No description provided for @xfrThereIs.
  ///
  /// In en, this message translates to:
  /// **'There: {qty}'**
  String xfrThereIs(String qty);

  /// No description provided for @xfrQty.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get xfrQty;

  /// No description provided for @xfrStatusMoved.
  ///
  /// In en, this message translates to:
  /// **'Moved'**
  String get xfrStatusMoved;

  /// No description provided for @xfrStatusOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get xfrStatusOnTheWay;

  /// No description provided for @xfrStatusShort.
  ///
  /// In en, this message translates to:
  /// **'Received, part still on the way'**
  String get xfrStatusShort;

  /// No description provided for @xfrStatusReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get xfrStatusReceived;

  /// No description provided for @xfrStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get xfrStatusCancelled;

  /// No description provided for @xfrKindReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get xfrKindReceived;

  /// No description provided for @xfrKindLater.
  ///
  /// In en, this message translates to:
  /// **'Came later'**
  String get xfrKindLater;

  /// No description provided for @xfrKindReturned.
  ///
  /// In en, this message translates to:
  /// **'Never left'**
  String get xfrKindReturned;

  /// No description provided for @xfrKindLost.
  ///
  /// In en, this message translates to:
  /// **'Lost'**
  String get xfrKindLost;

  /// No description provided for @xfrKindCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get xfrKindCancelled;

  /// No description provided for @xfrRefusedPlaces.
  ///
  /// In en, this message translates to:
  /// **'Choose two different places that are in use.'**
  String get xfrRefusedPlaces;

  /// No description provided for @xfrRefusedEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add at least one product.'**
  String get xfrRefusedEmpty;

  /// No description provided for @xfrAlreadyDone.
  ///
  /// In en, this message translates to:
  /// **'Already done: \"{what}\" on {device}.'**
  String xfrAlreadyDone(String what, String device);

  /// No description provided for @xfrRefusedTooMuch.
  ///
  /// In en, this message translates to:
  /// **'More than is still on the way.'**
  String get xfrRefusedTooMuch;

  /// No description provided for @xfrRefusedNotOpen.
  ///
  /// In en, this message translates to:
  /// **'Nothing can be said about this transfer now.'**
  String get xfrRefusedNotOpen;

  /// No description provided for @xfrSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved: {what}'**
  String xfrSaved(String what);

  /// No description provided for @xfrReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get xfrReceive;

  /// No description provided for @xfrCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel the transfer'**
  String get xfrCancel;

  /// No description provided for @xfrCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this transfer?'**
  String get xfrCancelTitle;

  /// No description provided for @xfrCancelText.
  ///
  /// In en, this message translates to:
  /// **'Nothing was received: everything goes back to the place it was sent from.'**
  String get xfrCancelText;

  /// No description provided for @xfrSentQty.
  ///
  /// In en, this message translates to:
  /// **'Sent {qty}'**
  String xfrSentQty(String qty);

  /// No description provided for @xfrReceivedQty.
  ///
  /// In en, this message translates to:
  /// **'received {qty}'**
  String xfrReceivedQty(String qty);

  /// No description provided for @xfrWayQty.
  ///
  /// In en, this message translates to:
  /// **'on the way {qty}'**
  String xfrWayQty(String qty);

  /// No description provided for @xfrExtraQty.
  ///
  /// In en, this message translates to:
  /// **'extra {qty}'**
  String xfrExtraQty(String qty);

  /// No description provided for @xfrBackQty.
  ///
  /// In en, this message translates to:
  /// **'back {qty}'**
  String xfrBackQty(String qty);

  /// No description provided for @xfrLostQty.
  ///
  /// In en, this message translates to:
  /// **'lost {qty}'**
  String xfrLostQty(String qty);

  /// No description provided for @xfrPapers.
  ///
  /// In en, this message translates to:
  /// **'What became of it'**
  String get xfrPapers;

  /// No description provided for @xfrUndone.
  ///
  /// In en, this message translates to:
  /// **'did not count: said twice'**
  String get xfrUndone;

  /// No description provided for @xfrReceiveHint.
  ///
  /// In en, this message translates to:
  /// **'Type what really came. What is missing stays on the way; more than was sent is taken in.'**
  String get xfrReceiveHint;

  /// No description provided for @xfrLaterHint.
  ///
  /// In en, this message translates to:
  /// **'What of the rest came after all?'**
  String get xfrLaterHint;

  /// No description provided for @xfrReturnedHint.
  ///
  /// In en, this message translates to:
  /// **'What of the rest never left? It goes back to the sender.'**
  String get xfrReturnedHint;

  /// No description provided for @xfrLostHint.
  ///
  /// In en, this message translates to:
  /// **'What of the rest is lost? It is written off.'**
  String get xfrLostHint;

  /// No description provided for @xfrPaperTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get xfrPaperTitle;

  /// No description provided for @xfrPaperNo.
  ///
  /// In en, this message translates to:
  /// **'Transfer {no}'**
  String xfrPaperNo(String no);

  /// No description provided for @xfrPaperLines.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get xfrPaperLines;

  /// No description provided for @xfrPaperHandedOver.
  ///
  /// In en, this message translates to:
  /// **'Handed over by'**
  String get xfrPaperHandedOver;

  /// No description provided for @xfrPaperTakenOver.
  ///
  /// In en, this message translates to:
  /// **'Received by'**
  String get xfrPaperTakenOver;

  /// No description provided for @xfrHomeForgotten.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 transfer} other{{count} transfers}} not received for 3 days'**
  String xfrHomeForgotten(int nCount, String count);

  /// No description provided for @sttTitle.
  ///
  /// In en, this message translates to:
  /// **'Stocktakes'**
  String get sttTitle;

  /// No description provided for @sttNew.
  ///
  /// In en, this message translates to:
  /// **'New stocktake'**
  String get sttNew;

  /// No description provided for @sttNone.
  ///
  /// In en, this message translates to:
  /// **'No stocktakes yet. A stocktake lets several people count, and the main device compares before anything changes.'**
  String get sttNone;

  /// No description provided for @sttDefaultName.
  ///
  /// In en, this message translates to:
  /// **'Stocktake of {date}'**
  String sttDefaultName(String date);

  /// No description provided for @sttStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open — counting'**
  String get sttStatusOpen;

  /// No description provided for @sttStatusApplied.
  ///
  /// In en, this message translates to:
  /// **'Applied'**
  String get sttStatusApplied;

  /// No description provided for @sttStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get sttStatusCancelled;

  /// No description provided for @sttScopeAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get sttScopeAll;

  /// No description provided for @sttScopeGroup.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get sttScopeGroup;

  /// No description provided for @sttScopeSupplier.
  ///
  /// In en, this message translates to:
  /// **'A supplier\'s goods'**
  String get sttScopeSupplier;

  /// No description provided for @sttScopeShelf.
  ///
  /// In en, this message translates to:
  /// **'A shelf'**
  String get sttScopeShelf;

  /// No description provided for @sttScopeList.
  ///
  /// In en, this message translates to:
  /// **'A list'**
  String get sttScopeList;

  /// No description provided for @sttName.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get sttName;

  /// No description provided for @sttNameHint.
  ///
  /// In en, this message translates to:
  /// **'End of year, drinks…'**
  String get sttNameHint;

  /// No description provided for @sttPlace.
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get sttPlace;

  /// No description provided for @sttWhat.
  ///
  /// In en, this message translates to:
  /// **'What is counted'**
  String get sttWhat;

  /// No description provided for @sttShelf.
  ///
  /// In en, this message translates to:
  /// **'Shelf'**
  String get sttShelf;

  /// No description provided for @sttShelfHint.
  ///
  /// In en, this message translates to:
  /// **'Whatever is found there is counted; nothing is \"not counted\".'**
  String get sttShelfHint;

  /// No description provided for @sttHide.
  ///
  /// In en, this message translates to:
  /// **'Hide what there should be'**
  String get sttHide;

  /// No description provided for @sttHideHint.
  ///
  /// In en, this message translates to:
  /// **'Recommended: people count what they see, not what the app says'**
  String get sttHideHint;

  /// No description provided for @sttStart.
  ///
  /// In en, this message translates to:
  /// **'Start counting'**
  String get sttStart;

  /// No description provided for @sttAt.
  ///
  /// In en, this message translates to:
  /// **'At: {place}'**
  String sttAt(String place);

  /// No description provided for @sttSize.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product} other{{count} products}} to count'**
  String sttSize(int nCount, String count);

  /// No description provided for @sttLines.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 line counted} other{{count} lines counted}}'**
  String sttLines(int nCount, String count);

  /// No description provided for @sttHidden.
  ///
  /// In en, this message translates to:
  /// **'The people counting do not see what there should be.'**
  String get sttHidden;

  /// No description provided for @sttShown.
  ///
  /// In en, this message translates to:
  /// **'The people counting see what there should be.'**
  String get sttShown;

  /// No description provided for @sttClosedAt.
  ///
  /// In en, this message translates to:
  /// **'Finished {time}'**
  String sttClosedAt(String time);

  /// No description provided for @sttCount.
  ///
  /// In en, this message translates to:
  /// **'Count'**
  String get sttCount;

  /// No description provided for @sttReview.
  ///
  /// In en, this message translates to:
  /// **'Review and apply'**
  String get sttReview;

  /// No description provided for @sttCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel the stocktake'**
  String get sttCancel;

  /// No description provided for @sttCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this stocktake?'**
  String get sttCancelTitle;

  /// No description provided for @sttCancelText.
  ///
  /// In en, this message translates to:
  /// **'Nothing it counted takes effect. It cannot be opened again.'**
  String get sttCancelText;

  /// No description provided for @sttReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Count it again'**
  String get sttReplaceTitle;

  /// No description provided for @sttReplaceWas.
  ///
  /// In en, this message translates to:
  /// **'The line said {qty}. The new number takes its place.'**
  String sttReplaceWas(String qty);

  /// No description provided for @sttMatches.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product matches} other{{count} products match}}'**
  String sttMatches(int nCount, String count);

  /// No description provided for @sttMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Match'**
  String get sttMatchesTitle;

  /// No description provided for @sttTotalDifference.
  ///
  /// In en, this message translates to:
  /// **'Differences worth {amount}'**
  String sttTotalDifference(String amount);

  /// No description provided for @sttQuietDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices that have not reported'**
  String get sttQuietDevices;

  /// No description provided for @sttDifferences.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 difference} other{{count} differences, largest value first}}'**
  String sttDifferences(int nCount, String count);

  /// No description provided for @sttDifferenceLine.
  ///
  /// In en, this message translates to:
  /// **'There should be {expected}, counted {counted}'**
  String sttDifferenceLine(String expected, String counted);

  /// No description provided for @sttCountAgainHint.
  ///
  /// In en, this message translates to:
  /// **'Not sure about a number? Go and look, then tap \"Count again\" and enter it: it replaces the mistake.'**
  String get sttCountAgainHint;

  /// No description provided for @sttTwice.
  ///
  /// In en, this message translates to:
  /// **'Counted by two devices'**
  String get sttTwice;

  /// No description provided for @sttTwiceLine.
  ///
  /// In en, this message translates to:
  /// **'{counts}. The same shelf twice?'**
  String sttTwiceLine(String counts);

  /// No description provided for @sttAddThem.
  ///
  /// In en, this message translates to:
  /// **'Add them up'**
  String get sttAddThem;

  /// No description provided for @sttKeepOne.
  ///
  /// In en, this message translates to:
  /// **'Only {device}: {qty}'**
  String sttKeepOne(String device, String qty);

  /// No description provided for @sttDeviceNo.
  ///
  /// In en, this message translates to:
  /// **'Device {no}'**
  String sttDeviceNo(String no);

  /// No description provided for @sttSoldMeanwhile.
  ///
  /// In en, this message translates to:
  /// **'Sold while it was being counted'**
  String get sttSoldMeanwhile;

  /// No description provided for @sttSoldLine.
  ///
  /// In en, this message translates to:
  /// **'{qty} sold between {from} and {to}'**
  String sttSoldLine(String qty, String from, String to);

  /// No description provided for @sttCountedAfter.
  ///
  /// In en, this message translates to:
  /// **'Counted after the sales'**
  String get sttCountedAfter;

  /// No description provided for @sttCountedBefore.
  ///
  /// In en, this message translates to:
  /// **'Counted before the sales'**
  String get sttCountedBefore;

  /// No description provided for @sttMissing.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product not counted} other{{count} products not counted}}'**
  String sttMissing(int nCount, String count);

  /// No description provided for @sttMissingZero.
  ///
  /// In en, this message translates to:
  /// **'Set them to 0'**
  String get sttMissingZero;

  /// No description provided for @sttMissingZeroHint.
  ///
  /// In en, this message translates to:
  /// **'Off: they stay as they are'**
  String get sttMissingZeroHint;

  /// No description provided for @sttApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get sttApply;

  /// No description provided for @sttApplyTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply the stocktake?'**
  String get sttApplyTitle;

  /// No description provided for @sttApplyText.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product gets} other{{count} products get}} the counted number. The stocktake is never changed afterwards; a wrong number is counted again.'**
  String sttApplyText(int nCount, String count);

  /// No description provided for @sttApplyQuiet.
  ///
  /// In en, this message translates to:
  /// **'Some devices have not reported yet. What they counted offline will arrive late and go to the review list.'**
  String get sttApplyQuiet;

  /// No description provided for @sttApplied.
  ///
  /// In en, this message translates to:
  /// **'Applied: {nCount, plural, =1{1 product} other{{count} products}}'**
  String sttApplied(int nCount, String count);

  /// No description provided for @sttEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing was counted yet.'**
  String get sttEmpty;

  /// No description provided for @locElsewhere.
  ///
  /// In en, this message translates to:
  /// **'{place}: {qty}'**
  String locElsewhere(String place, String qty);

  /// No description provided for @locElsewhereMove.
  ///
  /// In en, this message translates to:
  /// **'{place}: {qty} → move {move}'**
  String locElsewhereMove(String place, String qty, String move);

  /// No description provided for @locReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Places report'**
  String get locReportTitle;

  /// No description provided for @locReport7.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get locReport7;

  /// No description provided for @locReport30.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get locReport30;

  /// No description provided for @locReport90.
  ///
  /// In en, this message translates to:
  /// **'90 days'**
  String get locReport90;

  /// No description provided for @locReportNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet.'**
  String get locReportNothing;

  /// No description provided for @locReportStock.
  ///
  /// In en, this message translates to:
  /// **'Stock and value per place'**
  String get locReportStock;

  /// No description provided for @locReportProducts.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product} other{{count} products}}'**
  String locReportProducts(int nCount, String count);

  /// No description provided for @locReportBelowZero.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product} other{{count} products}} below zero, not subtracted'**
  String locReportBelowZero(int nCount, String count);

  /// No description provided for @locReportNoCost.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product without a cost} other{{count} products without a cost}}'**
  String locReportNoCost(int nCount, String count);

  /// No description provided for @locReportPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period and place'**
  String get locReportPeriod;

  /// No description provided for @locReportAllPlaces.
  ///
  /// In en, this message translates to:
  /// **'All places'**
  String get locReportAllPlaces;

  /// No description provided for @locReportMoves.
  ///
  /// In en, this message translates to:
  /// **'Movements by type'**
  String get locReportMoves;

  /// No description provided for @locReportLines.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 line} other{{count} lines}}'**
  String locReportLines(int nCount, String count);

  /// No description provided for @locReportLosses.
  ///
  /// In en, this message translates to:
  /// **'Losses'**
  String get locReportLosses;

  /// No description provided for @locReportCountDifference.
  ///
  /// In en, this message translates to:
  /// **'Count difference'**
  String get locReportCountDifference;

  /// No description provided for @locAuditPlaces.
  ///
  /// In en, this message translates to:
  /// **'Places'**
  String get locAuditPlaces;

  /// No description provided for @locAuditStocktakeApplied.
  ///
  /// In en, this message translates to:
  /// **'Stocktake applied'**
  String get locAuditStocktakeApplied;

  /// No description provided for @locAuditStocktakeCancelled.
  ///
  /// In en, this message translates to:
  /// **'Stocktake cancelled'**
  String get locAuditStocktakeCancelled;

  /// No description provided for @locAuditTransferTwice.
  ///
  /// In en, this message translates to:
  /// **'Transfer said twice'**
  String get locAuditTransferTwice;

  /// No description provided for @locAuditTransferExtra.
  ///
  /// In en, this message translates to:
  /// **'More received than sent'**
  String get locAuditTransferExtra;

  /// No description provided for @locAuditLateCount.
  ///
  /// In en, this message translates to:
  /// **'Counted after a stocktake'**
  String get locAuditLateCount;

  /// No description provided for @locFactOn.
  ///
  /// In en, this message translates to:
  /// **'Several places on'**
  String get locFactOn;

  /// No description provided for @locFactOff.
  ///
  /// In en, this message translates to:
  /// **'Several places off'**
  String get locFactOff;

  /// No description provided for @locFactAdded.
  ///
  /// In en, this message translates to:
  /// **'New place: {name}'**
  String locFactAdded(String name);

  /// No description provided for @locFactReceiptOn.
  ///
  /// In en, this message translates to:
  /// **'{name}: receives with confirmation'**
  String locFactReceiptOn(String name);

  /// No description provided for @locFactReceiptOff.
  ///
  /// In en, this message translates to:
  /// **'{name}: receives in one step'**
  String locFactReceiptOff(String name);

  /// No description provided for @locFactActive.
  ///
  /// In en, this message translates to:
  /// **'{name} in use'**
  String locFactActive(String name);

  /// No description provided for @locFactInactive.
  ///
  /// In en, this message translates to:
  /// **'{name} switched off'**
  String locFactInactive(String name);

  /// No description provided for @locFactDevice.
  ///
  /// In en, this message translates to:
  /// **'{device} sells from {place}'**
  String locFactDevice(String device, String place);

  /// No description provided for @locFactZeroed.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 product set to 0} other{{count} products set to 0}}'**
  String locFactZeroed(int nCount, String count);

  /// No description provided for @locHandInTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer {doc}'**
  String locHandInTransfer(String doc);

  /// No description provided for @locHandInReceipt.
  ///
  /// In en, this message translates to:
  /// **'{what} of transfer {transfer}'**
  String locHandInReceipt(String what, String transfer);

  /// No description provided for @locHandInStocktake.
  ///
  /// In en, this message translates to:
  /// **'Stocktake {name}: {nCount, plural, =1{1 line} other{{count} lines}}'**
  String locHandInStocktake(String name, int nCount, String count);

  /// No description provided for @locPermTransfer.
  ///
  /// In en, this message translates to:
  /// **'Send and receive goods between places'**
  String get locPermTransfer;

  /// No description provided for @locPermApprove.
  ///
  /// In en, this message translates to:
  /// **'Review and apply stocktakes'**
  String get locPermApprove;

  /// No description provided for @locScopeStock.
  ///
  /// In en, this message translates to:
  /// **'Stock of'**
  String get locScopeStock;

  /// No description provided for @locReasonLost.
  ///
  /// In en, this message translates to:
  /// **'Lost on the way'**
  String get locReasonLost;

  /// No description provided for @locReviewTwiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer {transfer} was said twice'**
  String locReviewTwiceTitle(String transfer);

  /// No description provided for @locReviewTwiceText.
  ///
  /// In en, this message translates to:
  /// **'\"{what}\" on {device} came after the first word and did not count. Look at the goods if both were meant.'**
  String locReviewTwiceText(String what, String device);

  /// No description provided for @locReviewExtraTitle.
  ///
  /// In en, this message translates to:
  /// **'More came with transfer {transfer} than was sent'**
  String locReviewExtraTitle(String transfer);

  /// No description provided for @locReviewExtraText.
  ///
  /// In en, this message translates to:
  /// **'{goods}. It was taken off {from}.'**
  String locReviewExtraText(String goods, String from);

  /// No description provided for @locReviewLateTitle.
  ///
  /// In en, this message translates to:
  /// **'Counted after stocktake {name} was finished'**
  String locReviewLateTitle(String name);

  /// No description provided for @locReviewLateText.
  ///
  /// In en, this message translates to:
  /// **'{nCount, plural, =1{1 line} other{{count} lines}} from {device} did not count. Count the product again if the number is wrong.'**
  String locReviewLateText(int nCount, String count, String device);

  /// No description provided for @purPlace.
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get purPlace;

  /// No description provided for @purWaitHint.
  ///
  /// In en, this message translates to:
  /// **'If it never comes back, the owner can void or correct this purchase anyway — on the main device.'**
  String get purWaitHint;

  /// No description provided for @purAnywayTitle.
  ///
  /// In en, this message translates to:
  /// **'A part of this purchase has not arrived'**
  String get purAnywayTitle;

  /// No description provided for @purAnywayText.
  ///
  /// In en, this message translates to:
  /// **'{device} still has the rest of this purchase. If that device is only switched off or away, wait: turn it on near the main device and it brings the rest by itself.\n\nIf it is lost or broken and never comes back, you can void the purchase anyway. The owner\'s PIN is needed.'**
  String purAnywayText(String device);

  /// No description provided for @purAnywayWait.
  ///
  /// In en, this message translates to:
  /// **'Wait'**
  String get purAnywayWait;

  /// No description provided for @purAnywayDo.
  ///
  /// In en, this message translates to:
  /// **'Void anyway'**
  String get purAnywayDo;

  /// No description provided for @purAnywayWarning.
  ///
  /// In en, this message translates to:
  /// **'The whole purchase is voided: goods that arrived leave the stock, and nothing of it is owed or paid any more. If {device} comes back after all, what it still brings of this purchase is taken back too. This cannot be undone. It is written to the activity log.'**
  String purAnywayWarning(String device);

  /// No description provided for @purAuditVoidAnyway.
  ///
  /// In en, this message translates to:
  /// **'Purchase voided without waiting for the rest'**
  String get purAuditVoidAnyway;

  /// No description provided for @purAuditMissingFrom.
  ///
  /// In en, this message translates to:
  /// **'missing: {device}'**
  String purAuditMissingFrom(String device);

  /// No description provided for @ownerPinReason.
  ///
  /// In en, this message translates to:
  /// **'Only the owner may do this.'**
  String get ownerPinReason;

  /// No description provided for @actPerm.
  ///
  /// In en, this message translates to:
  /// **'View the activity log'**
  String get actPerm;

  /// No description provided for @actScopeLabel.
  ///
  /// In en, this message translates to:
  /// **'Activity log: whose'**
  String get actScopeLabel;

  /// No description provided for @actScopeAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get actScopeAll;

  /// No description provided for @actScopeOwn.
  ///
  /// In en, this message translates to:
  /// **'Only what they did themselves'**
  String get actScopeOwn;

  /// No description provided for @actScopeDevice.
  ///
  /// In en, this message translates to:
  /// **'Only the device {device}'**
  String actScopeDevice(String device);

  /// No description provided for @actScopeUser.
  ///
  /// In en, this message translates to:
  /// **'Only the user {name}'**
  String actScopeUser(String name);

  /// No description provided for @actScopeNote.
  ///
  /// In en, this message translates to:
  /// **'You see a part of the log.'**
  String get actScopeNote;

  /// No description provided for @actNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You are not allowed to open the activity log.'**
  String get actNotAllowed;

  /// No description provided for @actSale.
  ///
  /// In en, this message translates to:
  /// **'Sale'**
  String get actSale;

  /// No description provided for @actSaleDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount given'**
  String get actSaleDiscount;

  /// No description provided for @actSaleBelowCost.
  ///
  /// In en, this message translates to:
  /// **'Sold below cost'**
  String get actSaleBelowCost;

  /// No description provided for @actInvoiceDelete.
  ///
  /// In en, this message translates to:
  /// **'Invoices deleted'**
  String get actInvoiceDelete;

  /// No description provided for @actPriceChange.
  ///
  /// In en, this message translates to:
  /// **'Price changed'**
  String get actPriceChange;

  /// No description provided for @actCostChange.
  ///
  /// In en, this message translates to:
  /// **'Cost changed'**
  String get actCostChange;

  /// No description provided for @actProductCreate.
  ///
  /// In en, this message translates to:
  /// **'Product added'**
  String get actProductCreate;

  /// No description provided for @actProductEdit.
  ///
  /// In en, this message translates to:
  /// **'Product changed'**
  String get actProductEdit;

  /// No description provided for @actProductOff.
  ///
  /// In en, this message translates to:
  /// **'Product switched off'**
  String get actProductOff;

  /// No description provided for @actProductOn.
  ///
  /// In en, this message translates to:
  /// **'Product switched on again'**
  String get actProductOn;

  /// No description provided for @actProductDelete.
  ///
  /// In en, this message translates to:
  /// **'Product deleted'**
  String get actProductDelete;

  /// No description provided for @actCustomerCreate.
  ///
  /// In en, this message translates to:
  /// **'Customer added'**
  String get actCustomerCreate;

  /// No description provided for @actCustomerEdit.
  ///
  /// In en, this message translates to:
  /// **'Customer changed'**
  String get actCustomerEdit;

  /// No description provided for @actCustomerOff.
  ///
  /// In en, this message translates to:
  /// **'Customer removed from the list'**
  String get actCustomerOff;

  /// No description provided for @actCustomerOn.
  ///
  /// In en, this message translates to:
  /// **'Customer back on the list'**
  String get actCustomerOn;

  /// No description provided for @actDebtPayment.
  ///
  /// In en, this message translates to:
  /// **'Debt payment received'**
  String get actDebtPayment;

  /// No description provided for @actDebtAdd.
  ///
  /// In en, this message translates to:
  /// **'Debt entered by hand'**
  String get actDebtAdd;

  /// No description provided for @actExpenseAdd.
  ///
  /// In en, this message translates to:
  /// **'Expense recorded'**
  String get actExpenseAdd;

  /// No description provided for @actStockCount.
  ///
  /// In en, this message translates to:
  /// **'Stock counted'**
  String get actStockCount;

  /// No description provided for @actStocktakeOpen.
  ///
  /// In en, this message translates to:
  /// **'Stocktake started'**
  String get actStocktakeOpen;

  /// No description provided for @actPurchaseReceive.
  ///
  /// In en, this message translates to:
  /// **'Goods received'**
  String get actPurchaseReceive;

  /// No description provided for @actTransferSend.
  ///
  /// In en, this message translates to:
  /// **'Transfer sent'**
  String get actTransferSend;

  /// No description provided for @actTransferReceive.
  ///
  /// In en, this message translates to:
  /// **'Transfer: goods arrived'**
  String get actTransferReceive;

  /// No description provided for @actTransferLost.
  ///
  /// In en, this message translates to:
  /// **'Transfer: goods lost on the way'**
  String get actTransferLost;

  /// No description provided for @actTransferReturned.
  ///
  /// In en, this message translates to:
  /// **'Transfer: goods never left'**
  String get actTransferReturned;

  /// No description provided for @actTransferCancel.
  ///
  /// In en, this message translates to:
  /// **'Transfer cancelled'**
  String get actTransferCancel;

  /// No description provided for @actVanDayEnd.
  ///
  /// In en, this message translates to:
  /// **'Van: end of day'**
  String get actVanDayEnd;

  /// No description provided for @actFactVanBack.
  ///
  /// In en, this message translates to:
  /// **'products back to the shop: {count}'**
  String actFactVanBack(String count);

  /// No description provided for @actFactVanDamaged.
  ///
  /// In en, this message translates to:
  /// **'products damaged: {count}'**
  String actFactVanDamaged(String count);

  /// No description provided for @actFactVanMissing.
  ///
  /// In en, this message translates to:
  /// **'products with a difference: {count}'**
  String actFactVanMissing(String count);

  /// No description provided for @actSupplierPayment.
  ///
  /// In en, this message translates to:
  /// **'Supplier paid'**
  String get actSupplierPayment;

  /// No description provided for @actSupplierSave.
  ///
  /// In en, this message translates to:
  /// **'Supplier added or changed'**
  String get actSupplierSave;

  /// No description provided for @actSignIn.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get actSignIn;

  /// No description provided for @actSignOut.
  ///
  /// In en, this message translates to:
  /// **'Signed out'**
  String get actSignOut;

  /// No description provided for @actPinFailed.
  ///
  /// In en, this message translates to:
  /// **'Wrong PIN entered'**
  String get actPinFailed;

  /// No description provided for @actSettingChange.
  ///
  /// In en, this message translates to:
  /// **'Setting changed'**
  String get actSettingChange;

  /// No description provided for @actRateChange.
  ///
  /// In en, this message translates to:
  /// **'Exchange rate changed'**
  String get actRateChange;

  /// No description provided for @actCurrencyChange.
  ///
  /// In en, this message translates to:
  /// **'Currency changed'**
  String get actCurrencyChange;

  /// No description provided for @actFactItems.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item} other{{count} items}}'**
  String actFactItems(int n, String count);

  /// No description provided for @actFactUnpaid.
  ///
  /// In en, this message translates to:
  /// **'on account: {amount}'**
  String actFactUnpaid(String amount);

  /// No description provided for @actFactOffline.
  ///
  /// In en, this message translates to:
  /// **'main device not reached for {time}'**
  String actFactOffline(String time);

  /// No description provided for @actFactSoldFor.
  ///
  /// In en, this message translates to:
  /// **'sold for {amount}'**
  String actFactSoldFor(String amount);

  /// No description provided for @actFactCost.
  ///
  /// In en, this message translates to:
  /// **'cost {amount}'**
  String actFactCost(String amount);

  /// No description provided for @actFactPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent} %'**
  String actFactPercent(String percent);

  /// No description provided for @actFactPaidIn.
  ///
  /// In en, this message translates to:
  /// **'paid: {amount}'**
  String actFactPaidIn(String amount);

  /// No description provided for @actFactCounted.
  ///
  /// In en, this message translates to:
  /// **'Counted: {amounts}'**
  String actFactCounted(String amounts);

  /// No description provided for @actFactAttempts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 wrong attempt in a row} other{{count} wrong attempts in a row}}'**
  String actFactAttempts(int n, String count);

  /// No description provided for @actFactLocked.
  ///
  /// In en, this message translates to:
  /// **'locked for {time}'**
  String actFactLocked(String time);

  /// No description provided for @actFactRecovery.
  ///
  /// In en, this message translates to:
  /// **'recovery code'**
  String get actFactRecovery;

  /// No description provided for @actFactIdle.
  ///
  /// In en, this message translates to:
  /// **'nobody touched the app'**
  String get actFactIdle;

  /// No description provided for @actFactNew.
  ///
  /// In en, this message translates to:
  /// **'new'**
  String get actFactNew;

  /// No description provided for @actFactCorrects.
  ///
  /// In en, this message translates to:
  /// **'replaces an older purchase'**
  String get actFactCorrects;

  /// No description provided for @actFactVoided.
  ///
  /// In en, this message translates to:
  /// **'it was voided'**
  String get actFactVoided;

  /// No description provided for @actFactOf.
  ///
  /// In en, this message translates to:
  /// **'of {date}'**
  String actFactOf(String date);

  /// No description provided for @actFactAccount.
  ///
  /// In en, this message translates to:
  /// **'Account {number}'**
  String actFactAccount(String number);

  /// No description provided for @actFactPlace.
  ///
  /// In en, this message translates to:
  /// **'Place: {name}'**
  String actFactPlace(String name);

  /// No description provided for @actFieldActive.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get actFieldActive;

  /// No description provided for @actFieldLowStock.
  ///
  /// In en, this message translates to:
  /// **'Warn when cards are at or under'**
  String get actFieldLowStock;

  /// No description provided for @actFieldMinStock.
  ///
  /// In en, this message translates to:
  /// **'Minimum stock'**
  String get actFieldMinStock;

  /// No description provided for @actFieldNeedsAccount.
  ///
  /// In en, this message translates to:
  /// **'Asks for a card or account number'**
  String get actFieldNeedsAccount;

  /// No description provided for @actFieldFromCodes.
  ///
  /// In en, this message translates to:
  /// **'Sold from the card stock'**
  String get actFieldFromCodes;

  /// No description provided for @actFieldTracked.
  ///
  /// In en, this message translates to:
  /// **'Stock is kept'**
  String get actFieldTracked;

  /// No description provided for @actFieldDueDays.
  ///
  /// In en, this message translates to:
  /// **'Days to pay'**
  String get actFieldDueDays;

  /// No description provided for @actFieldNextDue.
  ///
  /// In en, this message translates to:
  /// **'Next renewal'**
  String get actFieldNextDue;

  /// No description provided for @actFieldDeliveryDays.
  ///
  /// In en, this message translates to:
  /// **'Days until a delivery'**
  String get actFieldDeliveryDays;

  /// No description provided for @actFieldNameAr.
  ///
  /// In en, this message translates to:
  /// **'Arabic name'**
  String get actFieldNameAr;

  /// No description provided for @actFieldNameEn.
  ///
  /// In en, this message translates to:
  /// **'English name'**
  String get actFieldNameEn;

  /// No description provided for @actFieldRound.
  ///
  /// In en, this message translates to:
  /// **'Prices are rounded to'**
  String get actFieldRound;

  /// No description provided for @actFieldFactor.
  ///
  /// In en, this message translates to:
  /// **'How many it holds'**
  String get actFieldFactor;

  /// No description provided for @actListUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get actListUnit;

  /// No description provided for @actListExpenseCategory.
  ///
  /// In en, this message translates to:
  /// **'Expense category'**
  String get actListExpenseCategory;

  /// No description provided for @actListRecurring.
  ///
  /// In en, this message translates to:
  /// **'Monthly expense'**
  String get actListRecurring;

  /// No description provided for @actListGroup.
  ///
  /// In en, this message translates to:
  /// **'Product group'**
  String get actListGroup;

  /// No description provided for @actValueOn.
  ///
  /// In en, this message translates to:
  /// **'on'**
  String get actValueOn;

  /// No description provided for @actValueOff.
  ///
  /// In en, this message translates to:
  /// **'off'**
  String get actValueOff;

  /// No description provided for @actValueNone.
  ///
  /// In en, this message translates to:
  /// **'(empty)'**
  String get actValueNone;

  /// No description provided for @actValueAuto.
  ///
  /// In en, this message translates to:
  /// **'by its type'**
  String get actValueAuto;

  /// No description provided for @actValuePicture.
  ///
  /// In en, this message translates to:
  /// **'a picture'**
  String get actValuePicture;

  /// No description provided for @actKindSales.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get actKindSales;

  /// No description provided for @actKindVoids.
  ///
  /// In en, this message translates to:
  /// **'Voids & returns'**
  String get actKindVoids;

  /// No description provided for @actKindDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts & below cost'**
  String get actKindDiscounts;

  /// No description provided for @actKindPrices.
  ///
  /// In en, this message translates to:
  /// **'Prices & costs'**
  String get actKindPrices;

  /// No description provided for @actKindProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get actKindProducts;

  /// No description provided for @actKindCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get actKindCustomers;

  /// No description provided for @actKindDebts.
  ///
  /// In en, this message translates to:
  /// **'Debts & payments'**
  String get actKindDebts;

  /// No description provided for @actKindCash.
  ///
  /// In en, this message translates to:
  /// **'Shifts, cash & expenses'**
  String get actKindCash;

  /// No description provided for @actKindStock.
  ///
  /// In en, this message translates to:
  /// **'Stock'**
  String get actKindStock;

  /// No description provided for @actKindPurchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases & suppliers'**
  String get actKindPurchases;

  /// No description provided for @actKindCards.
  ///
  /// In en, this message translates to:
  /// **'Card codes'**
  String get actKindCards;

  /// No description provided for @actKindDeletes.
  ///
  /// In en, this message translates to:
  /// **'Deletes'**
  String get actKindDeletes;

  /// No description provided for @actKindSignIns.
  ///
  /// In en, this message translates to:
  /// **'Sign-ins & PINs'**
  String get actKindSignIns;

  /// No description provided for @actKindUsers.
  ///
  /// In en, this message translates to:
  /// **'Users & permissions'**
  String get actKindUsers;

  /// No description provided for @actKindSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings & licence'**
  String get actKindSettings;

  /// No description provided for @actKindDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync'**
  String get actKindDevices;

  /// No description provided for @actKindBackups.
  ///
  /// In en, this message translates to:
  /// **'Backups'**
  String get actKindBackups;

  /// No description provided for @actSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search: name, number, reason…'**
  String get actSearchHint;

  /// No description provided for @actFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get actFilter;

  /// No description provided for @actFilterClear.
  ///
  /// In en, this message translates to:
  /// **'Clear the filter'**
  String get actFilterClear;

  /// No description provided for @actFilterType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get actFilterType;

  /// No description provided for @actFilterUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get actFilterUser;

  /// No description provided for @actFilterDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get actFilterDevice;

  /// No description provided for @actFilterProduct.
  ///
  /// In en, this message translates to:
  /// **'Product'**
  String get actFilterProduct;

  /// No description provided for @actFilterCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get actFilterCustomer;

  /// No description provided for @actFilterAny.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get actFilterAny;

  /// No description provided for @actFilterMin.
  ///
  /// In en, this message translates to:
  /// **'Amount from'**
  String get actFilterMin;

  /// No description provided for @actFilterMax.
  ///
  /// In en, this message translates to:
  /// **'Amount to'**
  String get actFilterMax;

  /// No description provided for @actFilterShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get actFilterShow;

  /// No description provided for @actEmptyFiltered.
  ///
  /// In en, this message translates to:
  /// **'Nothing in the log fits this filter.'**
  String get actEmptyFiltered;

  /// No description provided for @actSince.
  ///
  /// In en, this message translates to:
  /// **'Every sale and change is in this log since {date}. Before that it has only the sensitive actions.'**
  String actSince(String date);

  /// No description provided for @actDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get actDetailsTitle;

  /// No description provided for @actDetailWho.
  ///
  /// In en, this message translates to:
  /// **'Who'**
  String get actDetailWho;

  /// No description provided for @actDetailWhere.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get actDetailWhere;

  /// No description provided for @actDetailWhen.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get actDetailWhen;

  /// No description provided for @actDetailWhat.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get actDetailWhat;

  /// No description provided for @actDetailChanged.
  ///
  /// In en, this message translates to:
  /// **'What changed'**
  String get actDetailChanged;

  /// No description provided for @actDetailBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get actDetailBefore;

  /// No description provided for @actDetailAfter.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get actDetailAfter;

  /// No description provided for @actDetailNoUser.
  ///
  /// In en, this message translates to:
  /// **'No user was signed in'**
  String get actDetailNoUser;

  /// No description provided for @actDetailFixed.
  ///
  /// In en, this message translates to:
  /// **'Lines of this log cannot be changed or deleted.'**
  String get actDetailFixed;

  /// No description provided for @actOpenInvoice.
  ///
  /// In en, this message translates to:
  /// **'Open the invoice'**
  String get actOpenInvoice;

  /// No description provided for @actOpenReturn.
  ///
  /// In en, this message translates to:
  /// **'Open the return'**
  String get actOpenReturn;

  /// No description provided for @actOpenCustomer.
  ///
  /// In en, this message translates to:
  /// **'Open the customer'**
  String get actOpenCustomer;

  /// No description provided for @actOpenProduct.
  ///
  /// In en, this message translates to:
  /// **'Open the product'**
  String get actOpenProduct;

  /// No description provided for @actOpenPurchase.
  ///
  /// In en, this message translates to:
  /// **'Open the purchase'**
  String get actOpenPurchase;

  /// No description provided for @actOpenSupplier.
  ///
  /// In en, this message translates to:
  /// **'Open the supplier'**
  String get actOpenSupplier;

  /// No description provided for @actOpenTransfer.
  ///
  /// In en, this message translates to:
  /// **'Open the transfer'**
  String get actOpenTransfer;

  /// No description provided for @actOpenStocktake.
  ///
  /// In en, this message translates to:
  /// **'Open the stocktake'**
  String get actOpenStocktake;

  /// No description provided for @actOpenShift.
  ///
  /// In en, this message translates to:
  /// **'Open the shift'**
  String get actOpenShift;

  /// No description provided for @actOpenReceipt.
  ///
  /// In en, this message translates to:
  /// **'Open the receipt'**
  String get actOpenReceipt;

  /// No description provided for @actOpenGone.
  ///
  /// In en, this message translates to:
  /// **'This document is no longer on this device: it was deleted, or it is in an archived year (Settings → Archive a year).'**
  String get actOpenGone;

  /// No description provided for @actExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get actExport;

  /// No description provided for @actExportExcel.
  ///
  /// In en, this message translates to:
  /// **'Export to Excel'**
  String get actExportExcel;

  /// No description provided for @actExportPdf.
  ///
  /// In en, this message translates to:
  /// **'Export to PDF'**
  String get actExportPdf;

  /// No description provided for @actExportWorking.
  ///
  /// In en, this message translates to:
  /// **'Creating the file…'**
  String get actExportWorking;

  /// No description provided for @actExportFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be made.'**
  String get actExportFailed;

  /// No description provided for @actExportCut.
  ///
  /// In en, this message translates to:
  /// **'The file holds only the newest lines (lines: {count}). For the rest, choose a shorter period.'**
  String actExportCut(String count);

  /// No description provided for @actExportFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter: {text}'**
  String actExportFilter(String text);

  /// No description provided for @actColWhat.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get actColWhat;

  /// No description provided for @actAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get actAlertsTitle;

  /// No description provided for @actAlertsHome.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 thing to look at} other{{count} things to look at}}'**
  String actAlertsHome(int n, String count);

  /// No description provided for @actAlertsNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing unusual. Days looked at: {count}.'**
  String actAlertsNone(String count);

  /// No description provided for @actAlertVoids.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 void} other{{count} voids}}'**
  String actAlertVoids(int n, String count);

  /// No description provided for @actAlertDiscount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 large discount, {percent}} other{{count} large discounts, up to {percent}}}'**
  String actAlertDiscount(int n, String count, String percent);

  /// No description provided for @actAlertBelowCost.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item sold below cost} other{{count} items sold below cost}}, loss {amount}'**
  String actAlertBelowCost(int n, String count, String amount);

  /// No description provided for @actAlertShortage.
  ///
  /// In en, this message translates to:
  /// **'cash short by {amount}'**
  String actAlertShortage(String amount);

  /// No description provided for @actAlertPriceBack.
  ///
  /// In en, this message translates to:
  /// **'price of {product} changed and changed back within {time}'**
  String actAlertPriceBack(String product, String time);

  /// No description provided for @actAlertOffline.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 sale} other{{count} sales}} while the main device was not reached ({time})'**
  String actAlertOffline(int n, String count, String time);

  /// No description provided for @actAlertPin.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 wrong PIN} other{{count} wrong PINs}}'**
  String actAlertPin(int n, String count);

  /// No description provided for @actAlertBy.
  ///
  /// In en, this message translates to:
  /// **'{what} by {name}'**
  String actAlertBy(String what, String name);

  /// No description provided for @actAlertOn.
  ///
  /// In en, this message translates to:
  /// **'{what} on {device}'**
  String actAlertOn(String what, String device);

  /// No description provided for @actAlertByOn.
  ///
  /// In en, this message translates to:
  /// **'{what} by {name} on {device}'**
  String actAlertByOn(String what, String name, String device);

  /// No description provided for @actMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 minute} other{{count} minutes}}'**
  String actMinutes(int n, String count);

  /// No description provided for @actHours.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 hour} other{{count} hours}}'**
  String actHours(int n, String count);

  /// No description provided for @actSetTitle.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get actSetTitle;

  /// No description provided for @actSetHint.
  ///
  /// In en, this message translates to:
  /// **'What you are told about on the home page and in the daily summary'**
  String get actSetHint;

  /// No description provided for @actSetVoids.
  ///
  /// In en, this message translates to:
  /// **'Many voids by one user in a day'**
  String get actSetVoids;

  /// No description provided for @actSetVoidsLimit.
  ///
  /// In en, this message translates to:
  /// **'From how many voids'**
  String get actSetVoidsLimit;

  /// No description provided for @actSetDiscount.
  ///
  /// In en, this message translates to:
  /// **'Large discounts'**
  String get actSetDiscount;

  /// No description provided for @actSetDiscountPercent.
  ///
  /// In en, this message translates to:
  /// **'Above percent (%)'**
  String get actSetDiscountPercent;

  /// No description provided for @actSetDiscountAmount.
  ///
  /// In en, this message translates to:
  /// **'Above amount (optional)'**
  String get actSetDiscountAmount;

  /// No description provided for @actSetBelowCost.
  ///
  /// In en, this message translates to:
  /// **'Sales below cost'**
  String get actSetBelowCost;

  /// No description provided for @actSetShortage.
  ///
  /// In en, this message translates to:
  /// **'Cash short when a shift is closed'**
  String get actSetShortage;

  /// No description provided for @actSetShortageLimit.
  ///
  /// In en, this message translates to:
  /// **'Above amount (0 = any shortage)'**
  String get actSetShortageLimit;

  /// No description provided for @actSetPriceBack.
  ///
  /// In en, this message translates to:
  /// **'A price changed and changed back'**
  String get actSetPriceBack;

  /// No description provided for @actSetPriceBackLimit.
  ///
  /// In en, this message translates to:
  /// **'Within how many minutes'**
  String get actSetPriceBackLimit;

  /// No description provided for @actSetOffline.
  ///
  /// In en, this message translates to:
  /// **'Sales while the main device is not reached'**
  String get actSetOffline;

  /// No description provided for @actSetOfflineLimit.
  ///
  /// In en, this message translates to:
  /// **'Longer than how many minutes (at least 30)'**
  String get actSetOfflineLimit;

  /// No description provided for @actSetPin.
  ///
  /// In en, this message translates to:
  /// **'Wrong PINs'**
  String get actSetPin;

  /// No description provided for @actSetPinLimit.
  ///
  /// In en, this message translates to:
  /// **'From how many in a day'**
  String get actSetPinLimit;

  /// No description provided for @actSetSummary.
  ///
  /// In en, this message translates to:
  /// **'Also in the daily summary'**
  String get actSetSummary;

  /// No description provided for @actSetInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number.'**
  String get actSetInvalid;

  /// No description provided for @auditCurrencyField.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get auditCurrencyField;

  /// No description provided for @actFieldDecimals.
  ///
  /// In en, this message translates to:
  /// **'Decimal places'**
  String get actFieldDecimals;

  /// No description provided for @actColAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get actColAmount;

  /// No description provided for @actFilterAmountWrong.
  ///
  /// In en, this message translates to:
  /// **'This is not an amount.'**
  String get actFilterAmountWrong;

  /// No description provided for @actOpenExpense.
  ///
  /// In en, this message translates to:
  /// **'Open the expense'**
  String get actOpenExpense;

  /// No description provided for @drwTitle.
  ///
  /// In en, this message translates to:
  /// **'Cash drawer'**
  String get drwTitle;

  /// No description provided for @drwHint.
  ///
  /// In en, this message translates to:
  /// **'A cash drawer is plugged into this printer'**
  String get drwHint;

  /// No description provided for @drwLabelMode.
  ///
  /// In en, this message translates to:
  /// **'Not possible in label mode (TSPL): the printer has no command for a drawer there. Switch the printer to receipt mode (ESC/POS).'**
  String get drwLabelMode;

  /// No description provided for @drwWhen.
  ///
  /// In en, this message translates to:
  /// **'Open the drawer'**
  String get drwWhen;

  /// No description provided for @drwNone.
  ///
  /// In en, this message translates to:
  /// **'No drawer'**
  String get drwNone;

  /// No description provided for @drwNever.
  ///
  /// In en, this message translates to:
  /// **'Never by itself'**
  String get drwNever;

  /// No description provided for @drwOnCash.
  ///
  /// In en, this message translates to:
  /// **'On every cash sale'**
  String get drwOnCash;

  /// No description provided for @drwOnAll.
  ///
  /// In en, this message translates to:
  /// **'On every sale'**
  String get drwOnAll;

  /// No description provided for @drwOpenNow.
  ///
  /// In en, this message translates to:
  /// **'Open the drawer'**
  String get drwOpenNow;

  /// No description provided for @drwOpened.
  ///
  /// In en, this message translates to:
  /// **'The printer was told to open the drawer.'**
  String get drwOpened;

  /// No description provided for @drwNotOpened.
  ///
  /// In en, this message translates to:
  /// **'The sale is saved, but the drawer did not open.'**
  String get drwNotOpened;

  /// No description provided for @drwPerm.
  ///
  /// In en, this message translates to:
  /// **'Open the cash drawer without a sale'**
  String get drwPerm;

  /// No description provided for @drwAuditOpen.
  ///
  /// In en, this message translates to:
  /// **'Cash drawer opened'**
  String get drwAuditOpen;

  /// No description provided for @drwFactByHand.
  ///
  /// In en, this message translates to:
  /// **'Without a sale'**
  String get drwFactByHand;

  /// No description provided for @purAnywayTextCorrect.
  ///
  /// In en, this message translates to:
  /// **'{device} still has the rest of this purchase. If that device is only switched off or away, wait: turn it on near the main device and it brings the rest by itself.\n\nIf it is lost or broken and never comes back, you can correct the purchase anyway and type in what is missing. The owner\'s PIN is needed.'**
  String purAnywayTextCorrect(String device);

  /// No description provided for @purAnywayCorrect.
  ///
  /// In en, this message translates to:
  /// **'Correct anyway'**
  String get purAnywayCorrect;

  /// No description provided for @purAnywayCorrectWarning.
  ///
  /// In en, this message translates to:
  /// **'The corrected purchase takes the place of the old one, with the same date. Only what arrived is filled in: compare it with the supplier\'s paper and add what is missing. If {device} comes back after all, what it still brings of the old purchase is taken back. It is written to the activity log.'**
  String purAnywayCorrectWarning(String device);

  /// No description provided for @purAnywayIncomplete.
  ///
  /// In en, this message translates to:
  /// **'A part of the old purchase never arrived. Compare the lines and the payment with the supplier\'s paper and add what is missing.'**
  String get purAnywayIncomplete;

  /// No description provided for @purAnywayOldTotal.
  ///
  /// In en, this message translates to:
  /// **'The old purchase was for {total}.'**
  String purAnywayOldTotal(String total);

  /// No description provided for @purAuditCorrectAnyway.
  ///
  /// In en, this message translates to:
  /// **'Purchase corrected without waiting for the rest'**
  String get purAuditCorrectAnyway;

  /// No description provided for @actNotifyChannel.
  ///
  /// In en, this message translates to:
  /// **'Alerts of the activity log'**
  String get actNotifyChannel;

  /// No description provided for @actNotifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Notify me on this phone'**
  String get actNotifyTitle;

  /// No description provided for @actNotifyHint.
  ///
  /// In en, this message translates to:
  /// **'A notification as soon as one of these is noticed, also while Souqi is in the background. Only for this phone.'**
  String get actNotifyHint;

  /// No description provided for @actNotifyOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Souqi to see what it is.'**
  String get actNotifyOpen;

  /// No description provided for @locLineFrom.
  ///
  /// In en, this message translates to:
  /// **'From {place}: {names}'**
  String locLineFrom(String place, String names);

  /// No description provided for @sttAgain.
  ///
  /// In en, this message translates to:
  /// **'Count again'**
  String get sttAgain;

  /// No description provided for @sttAgainWas.
  ///
  /// In en, this message translates to:
  /// **'Counted so far: {qty}. The new number takes the place of everything counted for this product, on every device.'**
  String sttAgainWas(String qty);

  /// No description provided for @sttOpenHere.
  ///
  /// In en, this message translates to:
  /// **'Every device can count for it. The main device checks the result and applies it.'**
  String get sttOpenHere;

  /// No description provided for @purMergeMenu.
  ///
  /// In en, this message translates to:
  /// **'Merge with another supplier'**
  String get purMergeMenu;

  /// No description provided for @purMergePick.
  ///
  /// In en, this message translates to:
  /// **'Which supplier is it?'**
  String get purMergePick;

  /// No description provided for @purMergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge «{name}» into «{other}»?'**
  String purMergeTitle(String name, String other);

  /// No description provided for @purMergeText.
  ///
  /// In en, this message translates to:
  /// **'«{other}» gets everything of «{name}»: purchases, goods sent back, products, and what you owe in every currency. «{name}» is switched off; its old entries can still be read. You can undo this on the supplier\'s page.'**
  String purMergeText(String name, String other);

  /// No description provided for @purMergeDo.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get purMergeDo;

  /// No description provided for @purMergePinReason.
  ///
  /// In en, this message translates to:
  /// **'Merging suppliers'**
  String get purMergePinReason;

  /// No description provided for @purMergedSnack.
  ///
  /// In en, this message translates to:
  /// **'Merged into «{name}». It can be undone on the supplier\'s page.'**
  String purMergedSnack(String name);

  /// No description provided for @purMergedIntoBanner.
  ///
  /// In en, this message translates to:
  /// **'Merged into «{name}». Everything of this supplier is there now.'**
  String purMergedIntoBanner(String name);

  /// No description provided for @purAbsorbedLine.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was merged into this supplier.'**
  String purAbsorbedLine(String name);

  /// No description provided for @purUndoMergeText.
  ///
  /// In en, this message translates to:
  /// **'«{name}» becomes a supplier of its own again and gets back what was moved to «{other}»: purchases, products and the balances. Payments made to «{other}» since then stay with «{other}».'**
  String purUndoMergeText(String name, String other);

  /// No description provided for @purUndoBlocked.
  ///
  /// In en, this message translates to:
  /// **'«{name}» was itself merged into another supplier since. Undo that merge first.'**
  String purUndoBlocked(String name);

  /// No description provided for @purAuditMerge.
  ///
  /// In en, this message translates to:
  /// **'Suppliers merged'**
  String get purAuditMerge;

  /// No description provided for @purAuditMergeUndo.
  ///
  /// In en, this message translates to:
  /// **'Supplier merge undone'**
  String get purAuditMergeUndo;

  /// No description provided for @costCorrectOf.
  ///
  /// In en, this message translates to:
  /// **'The cost of'**
  String get costCorrectOf;

  /// No description provided for @costCorrectEach.
  ///
  /// In en, this message translates to:
  /// **'About {amount} for one {unit}'**
  String costCorrectEach(String amount, String unit);

  /// No description provided for @costPackageAverage.
  ///
  /// In en, this message translates to:
  /// **'The average cost × what it holds. Correct it here by the package: the single piece follows.'**
  String get costPackageAverage;

  /// No description provided for @actOrderSend.
  ///
  /// In en, this message translates to:
  /// **'Goods ordered'**
  String get actOrderSend;

  /// No description provided for @actOrderCancel.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled'**
  String get actOrderCancel;

  /// No description provided for @actProductImport.
  ///
  /// In en, this message translates to:
  /// **'Products imported from Excel'**
  String get actProductImport;

  /// No description provided for @actProductImportUndo.
  ///
  /// In en, this message translates to:
  /// **'Product import undone'**
  String get actProductImportUndo;

  /// No description provided for @impFactCreated.
  ///
  /// In en, this message translates to:
  /// **'New: {n}'**
  String impFactCreated(String n);

  /// No description provided for @impFactUpdated.
  ///
  /// In en, this message translates to:
  /// **'Changed: {n}'**
  String impFactUpdated(String n);

  /// No description provided for @impFactCounted.
  ///
  /// In en, this message translates to:
  /// **'Opening stock: {n}'**
  String impFactCounted(String n);

  /// No description provided for @impFactFailed.
  ///
  /// In en, this message translates to:
  /// **'Left out: {n}'**
  String impFactFailed(String n);

  /// No description provided for @impFactDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted: {n}'**
  String impFactDeleted(String n);

  /// No description provided for @impFactOff.
  ///
  /// In en, this message translates to:
  /// **'Switched off: {n}'**
  String impFactOff(String n);

  /// No description provided for @impFactRestored.
  ///
  /// In en, this message translates to:
  /// **'Put back as they were: {n}'**
  String impFactRestored(String n);

  /// No description provided for @impFactKept.
  ///
  /// In en, this message translates to:
  /// **'Changed since, so partly kept: {n}'**
  String impFactKept(String n);

  /// No description provided for @ordHandIn.
  ///
  /// In en, this message translates to:
  /// **'Order {doc} to “{supplier}”'**
  String ordHandIn(String doc, String supplier);

  /// No description provided for @ordHandInCancel.
  ///
  /// In en, this message translates to:
  /// **'Order {doc} to “{supplier}” cancelled'**
  String ordHandInCancel(String doc, String supplier);

  /// No description provided for @stkMoveCountUndone.
  ///
  /// In en, this message translates to:
  /// **'Count taken back'**
  String get stkMoveCountUndone;

  /// No description provided for @ordWhatTitle.
  ///
  /// In en, this message translates to:
  /// **'What to order'**
  String get ordWhatTitle;

  /// No description provided for @ordOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get ordOrders;

  /// No description provided for @ordOrdersOpen.
  ///
  /// In en, this message translates to:
  /// **'Orders ({count})'**
  String ordOrdersOpen(String count);

  /// No description provided for @ordCover.
  ///
  /// In en, this message translates to:
  /// **'Should last after it comes'**
  String get ordCover;

  /// No description provided for @ordWhatHint.
  ///
  /// In en, this message translates to:
  /// **'Fill up to, less what is there, on the way and already ordered. In whole packages.'**
  String get ordWhatHint;

  /// No description provided for @ordSoldHint.
  ///
  /// In en, this message translates to:
  /// **'Sold per day comes from the last 30 days, over the days a product was in stock. One that is often out is suggested higher.'**
  String get ordSoldHint;

  /// No description provided for @ordNotCountedHint.
  ///
  /// In en, this message translates to:
  /// **'What was never counted is not suggested. You can add it to the order.'**
  String get ordNotCountedHint;

  /// No description provided for @ordNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs ordering'**
  String get ordNothing;

  /// No description provided for @ordNoSupplier.
  ///
  /// In en, this message translates to:
  /// **'No supplier yet'**
  String get ordNoSupplier;

  /// No description provided for @ordNew.
  ///
  /// In en, this message translates to:
  /// **'New order'**
  String get ordNew;

  /// No description provided for @ordHave.
  ///
  /// In en, this message translates to:
  /// **'{qty} there'**
  String ordHave(String qty);

  /// No description provided for @ordWay.
  ///
  /// In en, this message translates to:
  /// **'{qty} on the way'**
  String ordWay(String qty);

  /// No description provided for @ordOrdered.
  ///
  /// In en, this message translates to:
  /// **'{qty} already ordered'**
  String ordOrdered(String qty);

  /// No description provided for @ordFill.
  ///
  /// In en, this message translates to:
  /// **'Fill up to {qty}'**
  String ordFill(String qty);

  /// No description provided for @ordSold.
  ///
  /// In en, this message translates to:
  /// **'{qty} sold in {days}'**
  String ordSold(String qty, String days);

  /// No description provided for @ordSoldInStock.
  ///
  /// In en, this message translates to:
  /// **'{qty} sold in {days} in stock'**
  String ordSoldInStock(String qty, String days);

  /// No description provided for @ordOut.
  ///
  /// In en, this message translates to:
  /// **'Out of stock on {n} of {days}'**
  String ordOut(String n, String days);

  /// No description provided for @ordBelow.
  ///
  /// In en, this message translates to:
  /// **'Below zero: count it first'**
  String get ordBelow;

  /// No description provided for @ordTo.
  ///
  /// In en, this message translates to:
  /// **'Order to {supplier}'**
  String ordTo(String supplier);

  /// No description provided for @ordChooseSupplier.
  ///
  /// In en, this message translates to:
  /// **'Choose the supplier'**
  String get ordChooseSupplier;

  /// No description provided for @ordSendPrint.
  ///
  /// In en, this message translates to:
  /// **'Send or print'**
  String get ordSendPrint;

  /// No description provided for @ordPrices.
  ///
  /// In en, this message translates to:
  /// **'Show prices on the order'**
  String get ordPrices;

  /// No description provided for @ordPricesHint.
  ///
  /// In en, this message translates to:
  /// **'What each product cost last time'**
  String get ordPricesHint;

  /// No description provided for @ordDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave without saving the order?'**
  String get ordDiscardTitle;

  /// No description provided for @ordDiscardText.
  ///
  /// In en, this message translates to:
  /// **'What you changed on the list is lost.'**
  String get ordDiscardText;

  /// No description provided for @ordDiscard.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get ordDiscard;

  /// No description provided for @ordStay.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get ordStay;

  /// No description provided for @ordRemove.
  ///
  /// In en, this message translates to:
  /// **'Take off the order'**
  String get ordRemove;

  /// No description provided for @ordErrEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add at least one product'**
  String get ordErrEmpty;

  /// No description provided for @ordEmpty.
  ///
  /// In en, this message translates to:
  /// **'No products on the order yet'**
  String get ordEmpty;

  /// No description provided for @ordSaved.
  ///
  /// In en, this message translates to:
  /// **'Order {no} saved'**
  String ordSaved(String no);

  /// No description provided for @ordNone.
  ///
  /// In en, this message translates to:
  /// **'No orders here'**
  String get ordNone;

  /// No description provided for @ordFilterOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ordFilterOpen;

  /// No description provided for @ordFilterCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get ordFilterCancelled;

  /// No description provided for @ordStateOpen.
  ///
  /// In en, this message translates to:
  /// **'Nothing came yet'**
  String get ordStateOpen;

  /// No description provided for @ordStatePartly.
  ///
  /// In en, this message translates to:
  /// **'Partly received'**
  String get ordStatePartly;

  /// No description provided for @ordStateReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get ordStateReceived;

  /// No description provided for @ordStateCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get ordStateCancelled;

  /// No description provided for @ordStateRest.
  ///
  /// In en, this message translates to:
  /// **'Rest cancelled'**
  String get ordStateRest;

  /// No description provided for @ordNumber.
  ///
  /// In en, this message translates to:
  /// **'Order {no}'**
  String ordNumber(String no);

  /// No description provided for @ordCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel the order'**
  String get ordCancel;

  /// No description provided for @ordCancelRest.
  ///
  /// In en, this message translates to:
  /// **'Cancel the rest'**
  String get ordCancelRest;

  /// No description provided for @ordCancelText.
  ///
  /// In en, this message translates to:
  /// **'Nothing more is expected from it. What came stays as it is. This cannot be undone.'**
  String get ordCancelText;

  /// No description provided for @ordKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep the order'**
  String get ordKeep;

  /// No description provided for @ordCame.
  ///
  /// In en, this message translates to:
  /// **'{qty} of {total} came'**
  String ordCame(String qty, String total);

  /// No description provided for @ordDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Received from it'**
  String get ordDeliveries;

  /// No description provided for @ordPaperTitle.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get ordPaperTitle;

  /// No description provided for @ordPaperNo.
  ///
  /// In en, this message translates to:
  /// **'Order no. {no}'**
  String ordPaperNo(String no);

  /// No description provided for @ordPaperTotal.
  ///
  /// In en, this message translates to:
  /// **'Estimated total'**
  String get ordPaperTotal;

  /// No description provided for @ordUsualSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier of this product'**
  String get ordUsualSupplier;

  /// No description provided for @ordSupplierAuto.
  ///
  /// In en, this message translates to:
  /// **'Whoever it was last bought from'**
  String get ordSupplierAuto;

  /// No description provided for @ordQtyIn.
  ///
  /// In en, this message translates to:
  /// **'Order it by'**
  String get ordQtyIn;

  /// No description provided for @stkFillTo.
  ///
  /// In en, this message translates to:
  /// **'Fill up to'**
  String get stkFillTo;

  /// No description provided for @stkFillToHint.
  ///
  /// In en, this message translates to:
  /// **'For “What to order”. Leave it empty and it is worked out from the sales.'**
  String get stkFillToHint;

  /// No description provided for @stkFillToLess.
  ///
  /// In en, this message translates to:
  /// **'It cannot be less than the minimum'**
  String get stkFillToLess;

  /// No description provided for @stkMinimumFill.
  ///
  /// In en, this message translates to:
  /// **'{min} · fill up to {fill}'**
  String stkMinimumFill(String min, String fill);

  /// No description provided for @expTitle.
  ///
  /// In en, this message translates to:
  /// **'Expires soon'**
  String get expTitle;

  /// No description provided for @expHint.
  ///
  /// In en, this message translates to:
  /// **'An estimate: the oldest goods are taken to be sold first. For the whole shop, not for each place.'**
  String get expHint;

  /// No description provided for @expNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing expires in this time'**
  String get expNone;

  /// No description provided for @expWas.
  ///
  /// In en, this message translates to:
  /// **'Expired on {date}'**
  String expWas(String date);

  /// No description provided for @expProbably.
  ///
  /// In en, this message translates to:
  /// **'About {qty} left'**
  String expProbably(String qty);

  /// No description provided for @expWorth.
  ///
  /// In en, this message translates to:
  /// **'Worth {amount}'**
  String expWorth(String amount);

  /// No description provided for @expWhere.
  ///
  /// In en, this message translates to:
  /// **'From where?'**
  String get expWhere;

  /// No description provided for @repTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock reports'**
  String get repTitle;

  /// No description provided for @repSlow.
  ///
  /// In en, this message translates to:
  /// **'Slow movers'**
  String get repSlow;

  /// No description provided for @repSlowHint.
  ///
  /// In en, this message translates to:
  /// **'In stock and not sold for 30, 60 or 90 days'**
  String get repSlowHint;

  /// No description provided for @repExpiryHint.
  ///
  /// In en, this message translates to:
  /// **'Goods with an expiry date, and about how many are left'**
  String get repExpiryHint;

  /// No description provided for @repPurchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases of a period'**
  String get repPurchases;

  /// No description provided for @repPurchasesHint.
  ///
  /// In en, this message translates to:
  /// **'By supplier, product or month'**
  String get repPurchasesHint;

  /// No description provided for @repPrices.
  ///
  /// In en, this message translates to:
  /// **'Price history of a product'**
  String get repPrices;

  /// No description provided for @repPricesHint.
  ///
  /// In en, this message translates to:
  /// **'Each time it was bought, from whom and for how much'**
  String get repPricesHint;

  /// No description provided for @repOwed.
  ///
  /// In en, this message translates to:
  /// **'What we owe, by age'**
  String get repOwed;

  /// No description provided for @repOwedHint.
  ///
  /// In en, this message translates to:
  /// **'For each supplier, how long it has been unpaid'**
  String get repOwedHint;

  /// No description provided for @repPast.
  ///
  /// In en, this message translates to:
  /// **'Stock on a past date'**
  String get repPast;

  /// No description provided for @repPastHint.
  ///
  /// In en, this message translates to:
  /// **'How many of each product there were at the end of that day'**
  String get repPastHint;

  /// No description provided for @repNotSoldFor.
  ///
  /// In en, this message translates to:
  /// **'Not sold for'**
  String get repNotSoldFor;

  /// No description provided for @repNeverSold.
  ///
  /// In en, this message translates to:
  /// **'Never sold'**
  String get repNeverSold;

  /// No description provided for @repBySupplier.
  ///
  /// In en, this message translates to:
  /// **'By supplier'**
  String get repBySupplier;

  /// No description provided for @repByProduct.
  ///
  /// In en, this message translates to:
  /// **'By product'**
  String get repByProduct;

  /// No description provided for @repByMonth.
  ///
  /// In en, this message translates to:
  /// **'By month'**
  String get repByMonth;

  /// No description provided for @repPurchaseCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{No purchases} =1{1 purchase} other{{n} purchases}}'**
  String repPurchaseCount(int n);

  /// No description provided for @repSentBack.
  ///
  /// In en, this message translates to:
  /// **'Sent back {amount}'**
  String repSentBack(String amount);

  /// No description provided for @repPricesMissing.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 without prices} other{{n} without prices}}'**
  String repPricesMissing(int n);

  /// No description provided for @repPickProduct.
  ///
  /// In en, this message translates to:
  /// **'Choose the product'**
  String get repPickProduct;

  /// No description provided for @repPriceNone.
  ///
  /// In en, this message translates to:
  /// **'This product was not bought yet'**
  String get repPriceNone;

  /// No description provided for @repOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue: {amount}'**
  String repOverdue(String amount);

  /// No description provided for @repDay.
  ///
  /// In en, this message translates to:
  /// **'The day'**
  String get repDay;

  /// No description provided for @repPastBefore.
  ///
  /// In en, this message translates to:
  /// **'Stock was not kept yet on that day: what is shown is not complete.'**
  String get repPastBefore;

  /// No description provided for @repPastArchived.
  ///
  /// In en, this message translates to:
  /// **'The sales before {date} were archived, so the stock on an earlier day cannot be told.'**
  String repPastArchived(String date);

  /// No description provided for @repMovesArchived.
  ///
  /// In en, this message translates to:
  /// **'Sales and returns before {date} were archived and are not in this list.'**
  String repMovesArchived(String date);

  /// No description provided for @repPastRates.
  ///
  /// In en, this message translates to:
  /// **'Valued at today’s exchange rates'**
  String get repPastRates;

  /// No description provided for @repColProduct.
  ///
  /// In en, this message translates to:
  /// **'Product'**
  String get repColProduct;

  /// No description provided for @repColQty.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get repColQty;

  /// No description provided for @repColUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get repColUnit;

  /// No description provided for @repColValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get repColValue;

  /// No description provided for @repColLastSale.
  ///
  /// In en, this message translates to:
  /// **'Last sale'**
  String get repColLastSale;

  /// No description provided for @repColExpires.
  ///
  /// In en, this message translates to:
  /// **'Expiry date'**
  String get repColExpires;

  /// No description provided for @repColSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get repColSupplier;

  /// No description provided for @repColPurchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases'**
  String get repColPurchases;

  /// No description provided for @repColBought.
  ///
  /// In en, this message translates to:
  /// **'Bought'**
  String get repColBought;

  /// No description provided for @repColReturned.
  ///
  /// In en, this message translates to:
  /// **'Sent back'**
  String get repColReturned;

  /// No description provided for @repColNet.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get repColNet;

  /// No description provided for @repColMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get repColMonth;

  /// No description provided for @repColDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get repColDate;

  /// No description provided for @repColPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get repColPrice;

  /// No description provided for @repColCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get repColCurrency;

  /// No description provided for @repColCostOne.
  ///
  /// In en, this message translates to:
  /// **'Cost of one'**
  String get repColCostOne;

  /// No description provided for @repColChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get repColChange;

  /// No description provided for @repColOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get repColOverdue;

  /// No description provided for @impTitle.
  ///
  /// In en, this message translates to:
  /// **'Import products from Excel'**
  String get impTitle;

  /// No description provided for @impIntro.
  ///
  /// In en, this message translates to:
  /// **'Save the template, fill in your products, then choose the file. Nothing changes before you have seen what will happen and agreed.'**
  String get impIntro;

  /// No description provided for @impRuleMatch.
  ///
  /// In en, this message translates to:
  /// **'A product you already have is found by its barcode, its code or its name.'**
  String get impRuleMatch;

  /// No description provided for @impRuleEmpty.
  ///
  /// In en, this message translates to:
  /// **'An empty cell changes nothing on a product you have.'**
  String get impRuleEmpty;

  /// No description provided for @impRuleStock.
  ///
  /// In en, this message translates to:
  /// **'Opening stock is only written where a product was not counted yet, in the product’s own unit.'**
  String get impRuleStock;

  /// No description provided for @impRuleNew.
  ///
  /// In en, this message translates to:
  /// **'A new product needs a name and a price. Without a unit it gets “{unit}”, without a currency “{currency}”.'**
  String impRuleNew(String unit, String currency);

  /// No description provided for @impRulePackage.
  ///
  /// In en, this message translates to:
  /// **'A package: its unit, how many of the product’s unit it holds, and its barcode and price if it has them.'**
  String get impRulePackage;

  /// No description provided for @impTemplate.
  ///
  /// In en, this message translates to:
  /// **'Save the template'**
  String get impTemplate;

  /// No description provided for @impPick.
  ///
  /// In en, this message translates to:
  /// **'Choose the file'**
  String get impPick;

  /// No description provided for @impReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the file…'**
  String get impReading;

  /// No description provided for @impErrOld.
  ///
  /// In en, this message translates to:
  /// **'This is an old Excel file, or one with a password. Save it as .xlsx without a password.'**
  String get impErrOld;

  /// No description provided for @impErrNot.
  ///
  /// In en, this message translates to:
  /// **'This is not an Excel file, or it is damaged.'**
  String get impErrNot;

  /// No description provided for @impErrLarge.
  ///
  /// In en, this message translates to:
  /// **'The file is too large. Split it into smaller ones.'**
  String get impErrLarge;

  /// No description provided for @impErrRows.
  ///
  /// In en, this message translates to:
  /// **'The file has {n} rows; at most {max} can be imported at once. Split it.'**
  String impErrRows(String n, String max);

  /// No description provided for @impErrHeader.
  ///
  /// In en, this message translates to:
  /// **'No row of column headers was found. Use the headers of the template as they are.'**
  String get impErrHeader;

  /// No description provided for @impErrEmpty.
  ///
  /// In en, this message translates to:
  /// **'No products in this file'**
  String get impErrEmpty;

  /// No description provided for @impCountNew.
  ///
  /// In en, this message translates to:
  /// **'New ({count})'**
  String impCountNew(String count);

  /// No description provided for @impCountUpdate.
  ///
  /// In en, this message translates to:
  /// **'Changed ({count})'**
  String impCountUpdate(String count);

  /// No description provided for @impCountSame.
  ///
  /// In en, this message translates to:
  /// **'Unchanged ({count})'**
  String impCountSame(String count);

  /// No description provided for @impCountError.
  ///
  /// In en, this message translates to:
  /// **'Errors ({count})'**
  String impCountError(String count);

  /// No description provided for @impCreate.
  ///
  /// In en, this message translates to:
  /// **'Add the new products'**
  String get impCreate;

  /// No description provided for @impUpdate.
  ///
  /// In en, this message translates to:
  /// **'Change the products you have'**
  String get impUpdate;

  /// No description provided for @impSkipHint.
  ///
  /// In en, this message translates to:
  /// **'Switched off, these rows are skipped.'**
  String get impSkipHint;

  /// No description provided for @impIgnored.
  ///
  /// In en, this message translates to:
  /// **'Columns that are not known and not read: {names}'**
  String impIgnored(String names);

  /// No description provided for @impNewGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups that will be added: {names}'**
  String impNewGroups(String names);

  /// No description provided for @impNewSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Suppliers that will be added: {names}'**
  String impNewSuppliers(String names);

  /// No description provided for @impAndMore.
  ///
  /// In en, this message translates to:
  /// **'{names} and {n} more'**
  String impAndMore(String names, String n);

  /// No description provided for @impErrorsSkipped.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 row has an error and is left out. Correct it in the file and choose it again.} other{{n} rows have errors and are left out. Correct them in the file and choose it again.}}'**
  String impErrorsSkipped(int n);

  /// No description provided for @impRow.
  ///
  /// In en, this message translates to:
  /// **'Row {n}'**
  String impRow(String n);

  /// No description provided for @impOnAgain.
  ///
  /// In en, this message translates to:
  /// **'It was switched off and will be offered again'**
  String get impOnAgain;

  /// No description provided for @impStockKept.
  ///
  /// In en, this message translates to:
  /// **'Already counted: its stock stays as it is'**
  String get impStockKept;

  /// No description provided for @impStart.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Import 1 product} other{Import {n} products}}'**
  String impStart(int n);

  /// No description provided for @impNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing to import'**
  String get impNothing;

  /// No description provided for @impSureText.
  ///
  /// In en, this message translates to:
  /// **'You can go on selling meanwhile, and take the whole import back afterwards.'**
  String get impSureText;

  /// No description provided for @impSureOld.
  ///
  /// In en, this message translates to:
  /// **'The import before this one can then no longer be taken back.'**
  String get impSureOld;

  /// No description provided for @impRunning.
  ///
  /// In en, this message translates to:
  /// **'Importing: {done} of {total}'**
  String impRunning(String done, String total);

  /// No description provided for @impUndoing.
  ///
  /// In en, this message translates to:
  /// **'Taking it back: {left} left'**
  String impUndoing(String left);

  /// No description provided for @impMeanwhile.
  ///
  /// In en, this message translates to:
  /// **'You can go on selling. Do not close the app.'**
  String get impMeanwhile;

  /// No description provided for @impDone.
  ///
  /// In en, this message translates to:
  /// **'The import is finished'**
  String get impDone;

  /// No description provided for @impLast.
  ///
  /// In en, this message translates to:
  /// **'The last import'**
  String get impLast;

  /// No description provided for @impStopped.
  ///
  /// In en, this message translates to:
  /// **'The import stopped at {done} of {total}'**
  String impStopped(String done, String total);

  /// No description provided for @impUndoStopped.
  ///
  /// In en, this message translates to:
  /// **'The undo stopped before it was finished'**
  String get impUndoStopped;

  /// No description provided for @impResume.
  ///
  /// In en, this message translates to:
  /// **'Go on importing'**
  String get impResume;

  /// No description provided for @impUndo.
  ///
  /// In en, this message translates to:
  /// **'Take the whole import back'**
  String get impUndo;

  /// No description provided for @impUndoResume.
  ///
  /// In en, this message translates to:
  /// **'Go on taking it back'**
  String get impUndoResume;

  /// No description provided for @impUndoText.
  ///
  /// In en, this message translates to:
  /// **'New products are deleted. Those with stock or sales are switched off instead. What was changed goes back to what it was, except what you changed since.'**
  String get impUndoText;

  /// No description provided for @impUndone.
  ///
  /// In en, this message translates to:
  /// **'The import was taken back'**
  String get impUndone;

  /// No description provided for @impFailedText.
  ///
  /// In en, this message translates to:
  /// **'It stopped. What was imported so far stays. You can go on, or take it back.'**
  String get impFailedText;

  /// No description provided for @impBadName.
  ///
  /// In en, this message translates to:
  /// **'The name is missing'**
  String get impBadName;

  /// No description provided for @impBadPrice.
  ///
  /// In en, this message translates to:
  /// **'The price is missing'**
  String get impBadPrice;

  /// No description provided for @impBadNumber.
  ///
  /// In en, this message translates to:
  /// **'{column}: “{text}” is not a valid number'**
  String impBadNumber(String column, String text);

  /// No description provided for @impBadUnit.
  ///
  /// In en, this message translates to:
  /// **'{column}: there is no unit “{text}”'**
  String impBadUnit(String column, String text);

  /// No description provided for @impBadCurrency.
  ///
  /// In en, this message translates to:
  /// **'{column}: there is no currency “{text}”'**
  String impBadCurrency(String column, String text);

  /// No description provided for @impBarcodeTwice.
  ///
  /// In en, this message translates to:
  /// **'Barcode {text} is twice in the file (row {row})'**
  String impBarcodeTwice(String text, String row);

  /// No description provided for @impCodeTwice.
  ///
  /// In en, this message translates to:
  /// **'Code {text} is twice in the file (row {row})'**
  String impCodeTwice(String text, String row);

  /// No description provided for @impNameTwice.
  ///
  /// In en, this message translates to:
  /// **'The name is twice in the file (row {row})'**
  String impNameTwice(String row);

  /// No description provided for @impProductTwice.
  ///
  /// In en, this message translates to:
  /// **'This is the same product as in row {row}'**
  String impProductTwice(String row);

  /// No description provided for @impBarcodeTaken.
  ///
  /// In en, this message translates to:
  /// **'Barcode {text} belongs to “{name}”'**
  String impBarcodeTaken(String text, String name);

  /// No description provided for @impCodeTaken.
  ///
  /// In en, this message translates to:
  /// **'Code {text} belongs to “{name}”'**
  String impCodeTaken(String text, String name);

  /// No description provided for @impBarcodeDiffers.
  ///
  /// In en, this message translates to:
  /// **'You have a product of this name with the barcode {barcode}. Change the name or the barcode.'**
  String impBarcodeDiffers(String barcode);

  /// No description provided for @impNameAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'You have several products of this name. Fill in the barcode or the code.'**
  String get impNameAmbiguous;

  /// No description provided for @impUnitDiffers.
  ///
  /// In en, this message translates to:
  /// **'This product is kept in “{name}”. The import does not change that.'**
  String impUnitDiffers(String name);

  /// No description provided for @impCurrencyDiffers.
  ///
  /// In en, this message translates to:
  /// **'{column}: this product is priced in {name}. The import does not change that.'**
  String impCurrencyDiffers(String column, String name);

  /// No description provided for @impPackageUnitMissing.
  ///
  /// In en, this message translates to:
  /// **'{column}: the package has no unit'**
  String impPackageUnitMissing(String column);

  /// No description provided for @impPackageUnitTwice.
  ///
  /// In en, this message translates to:
  /// **'{column}: “{text}” is the product’s own unit, or there twice'**
  String impPackageUnitTwice(String column, String text);

  /// No description provided for @impPackageFactorMissing.
  ///
  /// In en, this message translates to:
  /// **'{column}: how many does “{text}” hold? That is missing'**
  String impPackageFactorMissing(String column, String text);

  /// No description provided for @impTooManyPackages.
  ///
  /// In en, this message translates to:
  /// **'More packages than a product can have ({n})'**
  String impTooManyPackages(String n);

  /// No description provided for @impNotGoods.
  ///
  /// In en, this message translates to:
  /// **'{column}: no stock is kept of this product (a service, cards, or stock switched off)'**
  String impNotGoods(String column);

  /// No description provided for @impColCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get impColCode;

  /// No description provided for @impColName.
  ///
  /// In en, this message translates to:
  /// **'Product name'**
  String get impColName;

  /// No description provided for @impColBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get impColBarcode;

  /// No description provided for @impColUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get impColUnit;

  /// No description provided for @impColPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get impColPrice;

  /// No description provided for @impColCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get impColCurrency;

  /// No description provided for @impColCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get impColCost;

  /// No description provided for @impColCostCurrency.
  ///
  /// In en, this message translates to:
  /// **'Cost currency'**
  String get impColCostCurrency;

  /// No description provided for @impColGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get impColGroup;

  /// No description provided for @impColSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get impColSupplier;

  /// No description provided for @impColPackageUnit.
  ///
  /// In en, this message translates to:
  /// **'Package {n}'**
  String impColPackageUnit(String n);

  /// No description provided for @impColPackageFactor.
  ///
  /// In en, this message translates to:
  /// **'Package {n} holds'**
  String impColPackageFactor(String n);

  /// No description provided for @impColPackageBarcode.
  ///
  /// In en, this message translates to:
  /// **'Package {n} barcode'**
  String impColPackageBarcode(String n);

  /// No description provided for @impColPackagePrice.
  ///
  /// In en, this message translates to:
  /// **'Package {n} price'**
  String impColPackagePrice(String n);

  /// No description provided for @impColStock.
  ///
  /// In en, this message translates to:
  /// **'Stock: {place}'**
  String impColStock(String place);

  /// No description provided for @impSheet.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get impSheet;

  /// No description provided for @impSheetHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get impSheetHelp;

  /// No description provided for @impHelpUnits.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get impHelpUnits;

  /// No description provided for @impHelpCurrencies.
  ///
  /// In en, this message translates to:
  /// **'Currencies'**
  String get impHelpCurrencies;

  /// No description provided for @impPinReason.
  ///
  /// In en, this message translates to:
  /// **'Enter the PIN to import products.'**
  String get impPinReason;

  /// No description provided for @impUndoneMany.
  ///
  /// In en, this message translates to:
  /// **'{deleted} deleted · {off} switched off · {restored} put back'**
  String impUndoneMany(String deleted, String off, String restored);

  /// No description provided for @impUndoKept.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 product was changed since and kept that} other{{n} products were changed since and kept that}}'**
  String impUndoKept(int n);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
