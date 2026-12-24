// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'سوقي';

  @override
  String get navSale => 'البيع';

  @override
  String get navProducts => 'المنتجات';

  @override
  String get navArchive => 'الأرشيف';

  @override
  String get navStats => 'الإحصائيات';

  @override
  String get navSettings => 'الإعدادات';

  @override
  String get save => 'حفظ';

  @override
  String get cancel => 'إلغاء';

  @override
  String get delete => 'حذف';

  @override
  String get edit => 'تعديل';

  @override
  String get add => 'إضافة';

  @override
  String get fieldRequired => 'هذا الحقل مطلوب';

  @override
  String get activeLabel => 'فعّال';

  @override
  String get setupWelcome => 'أهلاً بك في سوقي';

  @override
  String get setupIntro =>
      'اختر لغة التطبيق ونوع المحل. يمكنك تغييرهما لاحقاً من الإعدادات.';

  @override
  String get setupLanguage => 'لغة التطبيق';

  @override
  String get languageArabic => 'العربية';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageTurkish => 'Türkçe';

  @override
  String get setupShopType => 'نوع المحل';

  @override
  String get shopTypeGrocery => 'بقالة ومواد غذائية';

  @override
  String get shopTypeCards => 'كروت واشتراكات';

  @override
  String get shopTypeBoth => 'الاثنان معاً';

  @override
  String get setupStart => 'ابدأ';

  @override
  String get searchProductsHint => 'ابحث بالاسم أو الرمز';

  @override
  String get filterAll => 'الكل';

  @override
  String get filterGoods => 'بضائع';

  @override
  String get filterServices => 'كروت وخدمات';

  @override
  String get addProduct => 'إضافة منتج';

  @override
  String get editProduct => 'تعديل منتج';

  @override
  String get productName => 'الاسم';

  @override
  String get productCode => 'الرمز (اختياري)';

  @override
  String get productCodeTaken => 'هذا الرمز مستخدم من قبل';

  @override
  String get productKind => 'النوع';

  @override
  String get kindGoods => 'بضاعة';

  @override
  String get kindService => 'كرت / خدمة';

  @override
  String get productUnit => 'الوحدة';

  @override
  String get productPrice => 'السعر';

  @override
  String get invalidPrice => 'سعر غير صالح';

  @override
  String get productCurrency => 'عملة السعر';

  @override
  String get favoriteLabel => 'مفضّل';

  @override
  String get requiresAccount => 'يتطلب حساب زبون';

  @override
  String get requiresAccountHint =>
      'بيع هذا الصنف يجب أن يرتبط برقم كرت أو حساب الزبون';

  @override
  String get showInactive => 'إظهار غير الفعّالة';

  @override
  String get inactiveBadge => 'غير فعّال';

  @override
  String get deleteProductTitle => 'حذف المنتج؟';

  @override
  String deleteProductMessage(String name) {
    return 'حذف «$name»؟';
  }

  @override
  String get productDeactivatedMessage =>
      'هذا المنتج مستخدم في فواتير أو كباقة افتراضية لحساب، لذلك أُلغي تفعيله بدل حذفه.';

  @override
  String get noProducts => 'لا توجد منتجات بعد';

  @override
  String get unitsTitle => 'الوحدات';

  @override
  String get addUnit => 'إضافة وحدة';

  @override
  String get editUnit => 'تعديل وحدة';

  @override
  String get unitName => 'اسم الوحدة';

  @override
  String get presetBadge => 'أساسية';

  @override
  String get deleteUnitTitle => 'حذف الوحدة؟';

  @override
  String deleteUnitMessage(String name) {
    return 'حذف «$name»؟';
  }

  @override
  String unitInUse(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'لا يمكن الحذف: الوحدة مستخدمة في $_temp0';
  }

  @override
  String get settingsCurrencies => 'العملات وأسعار الصرف';

  @override
  String get showPoweredBy => 'إظهار «مدعوم من سوقي» في أسفل الفاتورة';

  @override
  String get poweredByFooter => 'مدعوم من سوقي';

  @override
  String get aboutTitle => 'حول سوقي';

  @override
  String get aboutTagline => 'Souqi — نظام المبيعات والفواتير';

  @override
  String versionLabel(String version) {
    return 'الإصدار $version';
  }

  @override
  String get currenciesTitle => 'العملات';

  @override
  String get addCurrency => 'إضافة عملة';

  @override
  String get editCurrency => 'تعديل عملة';

  @override
  String get currencyCode => 'الرمز (مثل USD)';

  @override
  String get currencyCodeExists => 'هذا الرمز موجود';

  @override
  String get currencyNameAr => 'الاسم بالعربية';

  @override
  String get currencyNameEn => 'الاسم بالإنكليزية';

  @override
  String get currencySymbol => 'رمز العملة';

  @override
  String get currencyDecimals => 'عدد الخانات العشرية';

  @override
  String get exchangeRate => 'سعر الصرف';

  @override
  String rateHint(String code, String base) {
    return '1 $code = ؟ $base';
  }

  @override
  String rateDisplay(String code, String value, String base) {
    return '1 $code = $value $base';
  }

  @override
  String get invalidRate => 'سعر صرف غير صالح';

  @override
  String rateUpdatedAt(String date) {
    return 'آخر تحديث للسعر: $date';
  }

  @override
  String get rateNeverUpdated => 'لم يُحدَّد سعر الصرف بعد';

  @override
  String get updateRate => 'تحديث السعر';

  @override
  String get baseBadge => 'الأساسية';

  @override
  String get setAsBase => 'تعيين كعملة أساسية';

  @override
  String get baseChangeTitle => 'تغيير العملة الأساسية؟';

  @override
  String baseChangeWarning(String code) {
    return 'تُحسب المجاميع والإحصائيات بالعملة الأساسية. يجب إعادة إدخال أسعار صرف بقية العملات مقابل $code.';
  }

  @override
  String get baseChangeLocked =>
      'العملة الأساسية مقفلة لوجود فواتير أو ديون مسجّلة.';

  @override
  String get cannotDisableBase => 'لا يمكن تعطيل العملة الأساسية.';

  @override
  String get saleFavorites => 'المفضّلة';

  @override
  String get saleFavoritesHint =>
      'تظهر هنا المنتجات ذات النجمة والأكثر مبيعاً كأزرار سريعة';

  @override
  String get saleSearchHint => 'اكتب اسم الصنف أو رمزه';

  @override
  String get cartEmpty => 'السلة فارغة';

  @override
  String get cartEmptyHint => 'اكتب اسم الصنف لبيعه، أو اضغط على منتج مفضّل';

  @override
  String get noMatchingProducts => 'لا توجد منتجات مطابقة';

  @override
  String codeNotFound(String code) {
    return 'لا يوجد صنف بالرمز $code';
  }

  @override
  String get invoiceCurrency => 'عملة الفاتورة';

  @override
  String get subtotalLabel => 'المجموع قبل الحسم';

  @override
  String get discountLabel => 'الحسم';

  @override
  String get totalLabel => 'الإجمالي';

  @override
  String itemsCount(int count) {
    return 'الأصناف: $count';
  }

  @override
  String get quantityLabel => 'الكمية';

  @override
  String get unitPriceLabel => 'سعر الوحدة';

  @override
  String get unitPriceThisSaleOnly =>
      'لهذه الفاتورة فقط — سعر المنتج المحفوظ لا يتغيّر';

  @override
  String get lineTotalLabel => 'إجمالي السطر';

  @override
  String get addToCart => 'إضافة';

  @override
  String get updateLine => 'تحديث';

  @override
  String get clearCartTitle => 'تفريغ السلة؟';

  @override
  String get clearCartMessage => 'ستُحذف كل أصناف هذه الفاتورة.';

  @override
  String get clearCart => 'تفريغ السلة';

  @override
  String get removeLine => 'حذف';

  @override
  String get invalidQuantity => 'كمية غير صالحة';

  @override
  String get quantityMustBePositive => 'يجب أن تكون الكمية أكبر من صفر';

  @override
  String get discountTitle => 'حسم على الفاتورة';

  @override
  String get discountTypeAmount => 'مبلغ';

  @override
  String get discountTypePercent => 'نسبة %';

  @override
  String get discountNone => 'بلا حسم';

  @override
  String get invalidDiscount => 'حسم غير صالح';

  @override
  String get discountCappedNote => 'لا يمكن أن يتجاوز الحسم المجموع.';

  @override
  String get quickItemTitle => 'صنف سريع';

  @override
  String get quickItemHint => 'يُباع مرة واحدة بدون حفظه كمنتج';

  @override
  String get quickItemName => 'اسم الصنف';

  @override
  String get saveAsProduct => 'حفظه كمنتج أيضاً';

  @override
  String get unitOptional => 'الوحدة (اختياري)';

  @override
  String get unitNone => 'بلا وحدة';

  @override
  String get ratesTitle => 'أسعار الصرف';

  @override
  String rateNeeded(String code) {
    return 'حدّد سعر صرف $code قبل حفظ هذه الفاتورة';
  }

  @override
  String get secondaryTotalTitle => 'مجموع بعملة ثانية';

  @override
  String get secondaryTotalNone => 'بلا';

  @override
  String get done => 'تم';

  @override
  String addNewItem(String name) {
    return 'إضافة «$name»';
  }

  @override
  String get newItemDontSave => 'لا تحفظه كمنتج';

  @override
  String get newItemMore => 'المزيد';

  @override
  String get newItemLess => 'أقل';

  @override
  String get unitPriceUpdatesProduct =>
      'السعر المعدَّل يُحفظ للمنتج أيضاً عند حفظ الفاتورة';

  @override
  String get cartNewProduct => 'منتج جديد';

  @override
  String get cartPriceWillUpdate => 'سيُحفظ السعر الجديد';

  @override
  String get sectionSelling => 'البيع';

  @override
  String get settingSaveNewItems => 'حفظ الأصناف الجديدة كمنتجات';

  @override
  String get settingSaveNewItemsHint =>
      'الصنف المكتوب أثناء البيع يُحفظ عند حفظ فاتورته';

  @override
  String get settingUpdatePrices => 'تحديث سعر المنتج من المبيعات';

  @override
  String get settingUpdatePricesHint =>
      'السعر المعدَّل أثناء البيع يصبح سعر المنتج المحفوظ';

  @override
  String get settingAutoFavorites => 'المفضّلة التلقائية';

  @override
  String get settingAutoFavoritesHint =>
      'بعد المنتجات ذات النجمة، يعرض شريط المفضّلة الأكثر مبيعاً في آخر 30 يوماً';

  @override
  String get invoiceSavedTitle => 'تم حفظ الفاتورة';

  @override
  String invoiceNoLabel(String no) {
    return 'فاتورة رقم $no';
  }

  @override
  String get printInvoice => 'طباعة';

  @override
  String get sharePdf => 'مشاركة كملف PDF';

  @override
  String get newSale => 'فاتورة جديدة';

  @override
  String get backToHome => 'العودة للرئيسية';

  @override
  String get setupPrinterQuestion => 'هل لديك طابعة فواتير؟';

  @override
  String get setupPrinterYes => 'نعم، أطبع الفواتير';

  @override
  String get setupPrinterNo => 'لا، أشاركها (صورة / واتساب)';

  @override
  String get invoiceSettingsTitle => 'الفاتورة والطباعة';

  @override
  String get previewTitle => 'معاينة';

  @override
  String get sectionOutput => 'بعد حفظ الفاتورة';

  @override
  String get outputModePrint => 'طباعة';

  @override
  String get outputModeShare => 'مشاركة';

  @override
  String get outputModeBoth => 'طباعة + مشاركة';

  @override
  String get outputModeHint =>
      'يحدّد الزر الرئيسي بعد حفظ الفاتورة. بقية الخيارات تبقى في القائمة.';

  @override
  String get sectionPrinter => 'طابعة البلوتوث';

  @override
  String get printerNone => 'لم تُحدَّد طابعة';

  @override
  String get choosePrinter => 'اختيار الطابعة';

  @override
  String get forgetPrinter => 'نسيان هذه الطابعة';

  @override
  String get pairedDevicesTitle => 'الأجهزة المقترنة';

  @override
  String get noPairedDevices =>
      'لا توجد أجهزة مقترنة. اقرن الطابعة أولاً من إعدادات البلوتوث في الهاتف (الرمز غالباً 0000 أو 1234) ثم عُد إلى هنا.';

  @override
  String get openBluetoothSettings => 'إعدادات البلوتوث';

  @override
  String get openAppSettings => 'إعدادات التطبيق';

  @override
  String get refresh => 'تحديث';

  @override
  String get testPrint => 'طباعة تجريبية';

  @override
  String get feedLinesLabel => 'أسطر فارغة بعد الطباعة';

  @override
  String get cutPaperLabel => 'قصّ الورق بعد الطباعة';

  @override
  String get cutPaperHint => 'للطابعات المزوّدة بقاطع فقط';

  @override
  String get sectionPaper => 'الورق';

  @override
  String get paperWidthLabel => 'عرض الورق';

  @override
  String paperWidthPreset(String mm) {
    return '$mm مم';
  }

  @override
  String get paperCustom => 'مخصّص';

  @override
  String get paperWidthMmLabel => 'عرض الورق (مم)';

  @override
  String get printerDpiLabel => 'دقة الطابعة (DPI)';

  @override
  String get sideMarginLabel => 'الهامش الجانبي (مم)';

  @override
  String printableWidthInfo(String dots, String mm) {
    return 'عرض الطباعة بالنقاط: $dots ($mm مم)';
  }

  @override
  String get advancedSection => 'إعدادات متقدمة';

  @override
  String get printableDotsOverrideLabel => 'عرض الطباعة (بالنقاط)';

  @override
  String get printableDotsOverrideHint =>
      'اتركه فارغاً ليُحسب من عرض الورق والهامش والدقة';

  @override
  String get invalidNumber => 'رقم غير صالح';

  @override
  String get sectionShop => 'بيانات المحل';

  @override
  String get shopNameLabel => 'اسم المحل';

  @override
  String get logoLabel => 'الشعار';

  @override
  String get logoHint => 'الشعار البسيط الداكن على خلفية بيضاء يُطبع أفضل';

  @override
  String get pickLogo => 'اختيار صورة';

  @override
  String get removeLogo => 'إزالة';

  @override
  String get logoError => 'تعذّرت قراءة هذه الصورة';

  @override
  String get headerTextLabel => 'نص الترويسة';

  @override
  String get footerTextLabel => 'نص التذييل';

  @override
  String get sectionContent => 'محتوى الفاتورة';

  @override
  String get invoiceLanguageLabel => 'لغة الفاتورة';

  @override
  String get baseFontSizeLabel => 'حجم الخط';

  @override
  String get showItemCodeLabel => 'رمز الصنف';

  @override
  String get showUnitLabel => 'الوحدة';

  @override
  String get showUnitPriceLabel => 'سعر الوحدة';

  @override
  String get showDateTimeLabel => 'التاريخ والوقت';

  @override
  String get showInvoiceNumberLabel => 'رقم الفاتورة';

  @override
  String get showCustomerNameLabel => 'اسم الزبون';

  @override
  String get showCustomerPhoneLabel => 'هاتف الزبون';

  @override
  String get showAccountNumberLabel => 'رقم الحساب / الكرت';

  @override
  String get maskAccountLabel => 'إخفاء الرقم ما عدا آخر 4 خانات';

  @override
  String get sectionCurrency => 'العملات في الفاتورة';

  @override
  String get currencyDisplayLabel => 'كتابة العملة';

  @override
  String get currencyDisplaySymbol => 'الرمز';

  @override
  String get currencyDisplayCode => 'الكود';

  @override
  String get extraCurrenciesLabel => 'إظهار الإجمالي أيضاً بـ';

  @override
  String get extraCurrenciesHint =>
      'عملتان كحدّ أقصى. يُطبع سعر الصرف المستخدم تحت الإجمالي.';

  @override
  String get extraCurrenciesNone =>
      'حدّد سعر صرف عملة أخرى لاستخدام هذا الخيار.';

  @override
  String get sectionSharing => 'المشاركة';

  @override
  String get shareWidthLabel => 'عرض الصورة عند المشاركة';

  @override
  String get shareWidthSameAsPaper => 'مثل عرض الورق';

  @override
  String get shareWidthMmLabel => 'عرض المشاركة (مم)';

  @override
  String get defaultCountryCodeLabel => 'رمز الدولة الافتراضي';

  @override
  String defaultCountryCodeHint(String code) {
    return 'للإرسال عبر واتساب: الرقم المكتوب 09… يُرسل إلى ‎+$code 9…';
  }

  @override
  String get invoiceCustomerLabel => 'الزبون';

  @override
  String get invoicePhoneLabel => 'الهاتف';

  @override
  String get invoiceAccountLabel => 'رقم الحساب';

  @override
  String get sampleItemSugar => 'سكر';

  @override
  String get sampleItemTea => 'شاي';

  @override
  String get sampleItemPackage => 'باقة إنترنت 100 غيغا';

  @override
  String get sampleUnitKg => 'كغ';

  @override
  String get sampleUnitBox => 'علبة';

  @override
  String get sampleCustomerName => 'أحمد';

  @override
  String get shareInvoice => 'مشاركة';

  @override
  String get shareAsImage => 'مشاركة كصورة';

  @override
  String get sendOnWhatsApp => 'إرسال عبر واتساب';

  @override
  String get saveImageToPhone => 'حفظ الصورة في الهاتف';

  @override
  String get savePdfToPhone => 'حفظ ملف PDF في الهاتف';

  @override
  String get moreActions => 'المزيد';

  @override
  String get printSent => 'أُرسلت إلى الطابعة';

  @override
  String savedToPhone(String path) {
    return 'حُفظت في $path';
  }

  @override
  String get whatsAppNotInstalled =>
      'واتساب غير مثبّت — سيتم فتح قائمة المشاركة';

  @override
  String get whatsAppUnsupported =>
      'تعذّر فتح المحادثة مباشرة — سيتم فتح قائمة المشاركة';

  @override
  String get whatsAppChooseTitle => 'الإرسال عبر';

  @override
  String get whatsAppRegular => 'واتساب';

  @override
  String get whatsAppBusiness => 'واتساب للأعمال';

  @override
  String get whatsAppPhoneTitle => 'رقم واتساب';

  @override
  String get whatsAppPhoneHint => 'مثال: 0944 123 456';

  @override
  String get invalidPhone => 'رقم هاتف غير صالح';

  @override
  String get send => 'إرسال';

  @override
  String get errorNoPrinter =>
      'لم تُحدَّد طابعة. اخترها من الإعدادات ← الفاتورة والطباعة.';

  @override
  String get errorBluetoothUnsupported => 'هذا الجهاز لا يدعم البلوتوث.';

  @override
  String get errorBluetoothOff => 'البلوتوث مُطفأ. شغّله ثم حاول مجدداً.';

  @override
  String get errorBluetoothPermission =>
      'لا يملك سوقي إذن استخدام البلوتوث. اسمح بإذن «الأجهزة المجاورة» من إعدادات التطبيق.';

  @override
  String errorPrinterUnreachable(String name) {
    return 'تعذّر الوصول إلى الطابعة $name. قد يكون هاتف آخر يطبع عليها — انتظر قليلاً وحاول مجدداً. وإلا فتأكد أنها تعمل وقريبة ومقترنة بالهاتف.';
  }

  @override
  String get errorPrinterWrite =>
      'انقطع الاتصال بالطابعة أثناء الطباعة. حاول مجدداً.';

  @override
  String get errorStoragePermission =>
      'لا يملك سوقي إذن حفظ الملفات. اسمح بإذن التخزين من إعدادات التطبيق.';

  @override
  String errorOutputUnknown(String detail) {
    return 'حدث خطأ: $detail';
  }

  @override
  String get storageTitle => 'التخزين';

  @override
  String get storageInvoiceCount => 'الفواتير المحفوظة';

  @override
  String get storageDatabaseSize => 'حجم قاعدة البيانات';

  @override
  String get optimizingStorage => 'جارٍ التحسين…';

  @override
  String sizeInBytes(String size) {
    return '$size بايت';
  }

  @override
  String sizeInKilobytes(String size) {
    return '$size كيلوبايت';
  }

  @override
  String sizeInMegabytes(String size) {
    return '$size ميغابايت';
  }

  @override
  String get archiveSearchProductHint => 'المادة المبيعة';

  @override
  String get archiveSearchCustomerHint => 'الاسم أو الهاتف أو رقم البطاقة';

  @override
  String get archiveInvoiceNoHint => 'رقم الفاتورة';

  @override
  String get archiveFilters => 'تصفية';

  @override
  String get archiveClearFilters => 'إلغاء التصفية';

  @override
  String get periodAll => 'الكل';

  @override
  String get periodToday => 'اليوم';

  @override
  String get periodYesterday => 'أمس';

  @override
  String get periodThisWeek => 'هذا الأسبوع';

  @override
  String get periodThisMonth => 'هذا الشهر';

  @override
  String get periodCustom => 'مدة مخصصة';

  @override
  String periodRangeLabel(String from, String to) {
    return '$from — $to';
  }

  @override
  String get archiveNoInvoices => 'لا توجد فواتير بعد';

  @override
  String get archiveNoMatches => 'لا فاتورة تطابق هذه التصفية';

  @override
  String archiveItemsLabel(String count) {
    return 'المواد: $count';
  }

  @override
  String archiveMatchCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
    );
    return '$_temp0 · $total';
  }

  @override
  String get archiveDeleteRange => 'حذف هذه الفواتير';

  @override
  String get archiveDeleteRangeTitle => 'حذف الفواتير؟';

  @override
  String archiveDeleteRangeMessage(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتين',
      one: 'فاتورة واحدة',
    );
    return 'سيتم حذف $_temp0 بمجموع $total. تبقى المواد وترقيم الفواتير وأكواد البطاقات المبيعة كما هي.';
  }

  @override
  String get archiveDeleteWholeArchive =>
      'لم تُحدَّد مدة، لذلك سيُحذف كل ما في السجل من فواتير.';

  @override
  String get archiveDeleteRangeEmpty => 'لا فواتير في هذه المدة.';

  @override
  String archiveDeletedMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتين',
      one: 'فاتورة واحدة',
    );
    return 'تم حذف $_temp0';
  }

  @override
  String get deleteInvoiceTitle => 'حذف الفاتورة؟';

  @override
  String deleteInvoiceMessage(String number) {
    return 'سيتم حذف الفاتورة $number. تبقى المواد وأكواد البطاقات المبيعة، ولا يُعاد استخدام رقم الفاتورة.';
  }

  @override
  String invoiceDeletedMessage(String number) {
    return 'تم حذف الفاتورة $number';
  }

  @override
  String get invoiceNotFound => 'هذه الفاتورة لم تبقَ في السجل.';

  @override
  String get invoiceCopyMark => 'نسخة';

  @override
  String get invoiceCopyNotice =>
      'كل ما يُطبع أو يُشارك من هنا يحمل علامة «نسخة».';

  @override
  String get sectionArchive => 'السجل';

  @override
  String get settingAutoDelete => 'حذف الفواتير القديمة تلقائياً';

  @override
  String get settingAutoDeleteHint =>
      'تُحذف الفواتير الأقدم من ذلك عند أول تشغيل في اليوم. تبقى المواد وترقيم الفواتير وأكواد البطاقات المبيعة.';

  @override
  String get retentionOff => 'معطّل';

  @override
  String retentionDays(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'بعد $days يوم',
      many: 'بعد $days يوماً',
      few: 'بعد $days أيام',
      two: 'بعد يومين',
      one: 'بعد يوم واحد',
    );
    return '$_temp0';
  }

  @override
  String get retentionCustom => 'عدد آخر…';

  @override
  String get retentionCustomTitle => 'حذف الفواتير الأقدم من';

  @override
  String get retentionCustomHint => 'عدد الأيام';

  @override
  String retentionNotice(int nCount, int nDays, String count, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتين',
      one: 'فاتورة واحدة',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days يوم',
      many: '$days يوماً',
      few: '$days أيام',
      two: 'يومين',
      one: 'يوم واحد',
    );
    return 'تم حذف $_temp0 أقدم من $_temp1';
  }

  @override
  String statsBaseCurrencyNote(String code) {
    return 'كل المبالغ بـ $code، بسعر الصرف المحفوظ مع كل فاتورة.';
  }

  @override
  String get statsTotalSales => 'إجمالي المبيعات';

  @override
  String get statsInvoiceCount => 'عدد الفواتير';

  @override
  String get statsAverageInvoice => 'متوسط الفاتورة';

  @override
  String get statsTotalDiscounts => 'الحسومات';

  @override
  String statsPreviousValue(String value) {
    return 'المدة السابقة: $value';
  }

  @override
  String statsTrendUp(String percent) {
    return 'ارتفاع $percent%';
  }

  @override
  String statsTrendDown(String percent) {
    return 'انخفاض $percent%';
  }

  @override
  String get statsTrendFlat => 'بلا تغيير';

  @override
  String get statsTrendNew => 'جديد — لا شيء في المدة السابقة';

  @override
  String get statsTrendGone => 'لا شيء في هذه المدة';

  @override
  String get statsTopBySales => 'أكثر 10 مواد بعدد المبيعات';

  @override
  String get statsTopByAmount => 'أكثر 10 مواد بالمبلغ';

  @override
  String statsSalesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count عملية بيع',
      many: '$count عملية بيع',
      few: '$count عمليات بيع',
      two: 'عمليتا بيع',
      one: 'عملية بيع واحدة',
    );
    return '$_temp0';
  }

  @override
  String get statsUnsavedItemBadge => 'غير محفوظة كمادة';

  @override
  String get statsNoData => 'لا مبيعات في هذه المدة';

  @override
  String get statsByCurrency => 'المبيعات بحسب عملة الفاتورة';

  @override
  String get statsShowByCurrency => 'تفصيل بحسب عملة الفاتورة';

  @override
  String get debugTools => 'أدوات المطوّر (نسخة تطوير)';

  @override
  String get debugSeedInvoices => 'إنشاء فواتير للتجربة';

  @override
  String get debugSeedTitle => 'كم فاتورة؟';

  @override
  String get debugSeedHint => 'موزّعة على آخر 365 يوماً، لاختبار الأداء';

  @override
  String debugSeedDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة تجربة',
      many: '$count فاتورة تجربة',
      few: '$count فواتير تجربة',
      two: 'فاتورتي تجربة',
      one: 'فاتورة تجربة واحدة',
    );
    return 'تم إنشاء $_temp0';
  }

  @override
  String get archiveCounting => 'جارٍ العدّ…';

  @override
  String get archiveDeletingTitle => 'جارٍ حذف الفواتير';

  @override
  String get archiveDeletingHint => 'اترك التطبيق مفتوحاً حتى ينتهي.';

  @override
  String progressCount(String done, String total) {
    return '$done من $total';
  }

  @override
  String archiveDeletePartial(int n, String deleted, String remaining) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$deleted فاتورة',
      many: '$deleted فاتورة',
      few: '$deleted فواتير',
      two: 'فاتورتين',
      one: 'فاتورة واحدة',
    );
    return 'تم حذف $_temp0، وبقيت $remaining. أعد المحاولة.';
  }

  @override
  String archiveDeleteFailed(String detail) {
    return 'توقّف التنظيف: $detail';
  }

  @override
  String get housekeepingBusy => 'هناك عملية تنظيف أخرى قيد التشغيل.';

  @override
  String get debugSeedingTitle => 'جارٍ إنشاء فواتير التجربة';

  @override
  String get archiveDeleteNeedsNoSearch => 'امسح البحث لحذف مدة';

  @override
  String get navCustomers => 'الزبائن';

  @override
  String get navDue => 'مستحقة التجديد';

  @override
  String get customerName => 'الاسم';

  @override
  String get customerPhone => 'الهاتف (اختياري)';

  @override
  String get notesLabel => 'ملاحظات';

  @override
  String get addCustomer => 'إضافة زبون';

  @override
  String get editCustomer => 'تعديل الزبون';

  @override
  String get newCustomer => 'زبون جديد';

  @override
  String get searchCustomersHint => 'ابحث بالاسم أو الهاتف';

  @override
  String get noCustomers => 'لا يوجد زبائن بعد';

  @override
  String get deactivate => 'إلغاء التفعيل';

  @override
  String get reactivate => 'إعادة التفعيل';

  @override
  String get deactivateCustomerTitle => 'إلغاء تفعيل الزبون؟';

  @override
  String deactivateCustomerMessage(String name) {
    return 'لن يظهر «$name» في البحث ولا في قائمة المستحقات. تبقى فواتيره وحساباته محفوظة، ويمكنك إعادة تفعيله في أي وقت.';
  }

  @override
  String get customerNotFound => 'هذا الزبون لم يعد موجوداً';

  @override
  String get callCustomer => 'اتصال';

  @override
  String get whatsAppCustomer => 'واتساب';

  @override
  String get cannotDial => 'تعذّر فتح تطبيق الاتصال';

  @override
  String get whatsAppChatNotInstalled => 'واتساب غير مثبّت على هذا الهاتف';

  @override
  String get whatsAppChatFailed => 'تعذّر فتح محادثة واتساب';

  @override
  String get accountsTitle => 'البطاقات والحسابات';

  @override
  String get addAccount => 'إضافة بطاقة / حساب';

  @override
  String get editAccount => 'تعديل البطاقة / الحساب';

  @override
  String get noAccounts => 'لا توجد بطاقات أو حسابات بعد';

  @override
  String accountsCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString بطاقة / حساب',
      many: '$countString بطاقة / حساباً',
      few: '$countString بطاقات / حسابات',
      two: 'بطاقتان / حسابان',
      one: 'بطاقة / حساب واحد',
      zero: 'لا توجد بطاقات',
    );
    return '$_temp0';
  }

  @override
  String get accountNumberLabel => 'رقم البطاقة / الحساب';

  @override
  String get accountLabelLabel => 'النوع (مثل: بطاقة إنترنت، خط ADSL)';

  @override
  String get accountProviderLabel => 'المزوّد';

  @override
  String get accountPackageLabel => 'الباقة الافتراضية';

  @override
  String get accountNoPackage => 'بدون';

  @override
  String get accountRenewalDaysLabel => 'مدة التجديد (بالأيام)';

  @override
  String get accountRenewalDaysHint =>
      'مثلاً 30. اتركها فارغة إن لم يكن هناك موعد دوري.';

  @override
  String get accountLastRenewalLabel => 'آخر تجديد';

  @override
  String get accountNextDueLabel => 'موعد الاستحقاق القادم';

  @override
  String get accountNextDueHint => 'آخر تجديد + المدة. ويمكنك تحديده يدوياً.';

  @override
  String get accountNotSet => 'غير محدد';

  @override
  String get clearDate => 'مسح';

  @override
  String get accountDuplicateTitle => 'الرقم مسجّل من قبل';

  @override
  String accountDuplicateMessage(String number, String customer) {
    return 'الرقم $number مسجّل لدى المزوّد نفسه باسم: $customer. هل تريد الحفظ على أي حال؟';
  }

  @override
  String get saveAnyway => 'حفظ على أي حال';

  @override
  String get firstAccountSection => 'أول بطاقة / حساب (اختياري)';

  @override
  String get historyTitle => 'المشتريات والتجديدات';

  @override
  String get noHistory => 'لا توجد فواتير بعد';

  @override
  String get showMore => 'عرض المزيد';

  @override
  String get customerInvoiceCount => 'الفواتير';

  @override
  String get customerTotalSpent => 'الإجمالي';

  @override
  String get customerLastPurchase => 'آخر شراء';

  @override
  String historyMoreItems(String count) {
    return '+$count أخرى';
  }

  @override
  String get quickSearchHint => 'الاسم أو الهاتف أو رقم البطاقة';

  @override
  String quickSearchEmpty(String query) {
    return 'لا يوجد زبون أو بطاقة تطابق «$query»';
  }

  @override
  String get quickSearchPrompt => 'اكتب اسماً أو رقم هاتف أو رقم بطاقة / حساب';

  @override
  String get renew => 'تجديد';

  @override
  String packageLabel(String name) {
    return 'الباقة: $name';
  }

  @override
  String lastRenewalLabel(String date) {
    return 'آخر تجديد: $date';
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
      other: 'متأخر $daysString يوم',
      many: 'متأخر $daysString يوماً',
      few: 'متأخر $daysString أيام',
      two: 'متأخر يومين',
      one: 'متأخر يوماً واحداً',
    );
    return '$_temp0';
  }

  @override
  String get dueToday => 'يستحق اليوم';

  @override
  String dueInDays(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'يستحق بعد $daysString يوم',
      many: 'يستحق بعد $daysString يوماً',
      few: 'يستحق بعد $daysString أيام',
      two: 'يستحق بعد يومين',
      one: 'يستحق غداً',
    );
    return '$_temp0';
  }

  @override
  String get dueOk => 'سارٍ';

  @override
  String get dueNoDate => 'بلا موعد استحقاق';

  @override
  String dueSectionOverdue(String count) {
    return 'متأخرة ($count)';
  }

  @override
  String dueSectionToday(String count) {
    return 'تستحق اليوم ($count)';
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
      other: 'تستحق خلال $daysString يوم ($count)',
      many: 'تستحق خلال $daysString يوماً ($count)',
      few: 'تستحق خلال $daysString أيام ($count)',
      two: 'تستحق خلال يومين ($count)',
      one: 'تستحق غداً ($count)',
    );
    return '$_temp0';
  }

  @override
  String get dueEmpty => 'لا توجد تجديدات مستحقة';

  @override
  String dueSeeAll(String count) {
    return 'عرض الكل ($count)';
  }

  @override
  String get sendReminder => 'تذكير عبر واتساب';

  @override
  String get sectionCustomers => 'الزبائن والتجديدات';

  @override
  String get settingDueSoonDays => 'مدة التنبيه قبل الاستحقاق';

  @override
  String get settingDueSoonDaysHint =>
      'الحسابات التي تستحق خلال هذه المدة تظهر في قائمة «مستحقة التجديد»';

  @override
  String daysCount(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$daysString يوم',
      many: '$daysString يوماً',
      few: '$daysString أيام',
      two: 'يومان',
      one: 'يوم واحد',
    );
    return '$_temp0';
  }

  @override
  String get settingReminderText => 'رسالة تذكير التجديد';

  @override
  String get settingReminderTextHint =>
      'تُفتح في محادثة واتساب الزبون من قائمة المستحقات، ويمكنك تعديلها هناك قبل الإرسال.';

  @override
  String get reminderDialogTitle => 'رسالة التذكير';

  @override
  String reminderPlaceholdersHint(String placeholders) {
    return 'تُستبدل هذه الرموز لكل زبون: $placeholders';
  }

  @override
  String get reminderResetDefault => 'استخدام النص الافتراضي';

  @override
  String reminderDefaultText(String name, String account, String date) {
    return 'مرحباً $name، نذكّركم بأن موعد تجديد اشتراككم ($account) هو $date.';
  }

  @override
  String get saleCustomerChip => 'الزبون';

  @override
  String get saleCustomerRemove => 'إزالة الزبون';

  @override
  String accountRequiredMessage(String name) {
    return 'يجب ربط «$name» ببطاقة أو حساب زبون';
  }

  @override
  String get chooseAccount => 'اختيار الحساب';

  @override
  String get customerPickerTitle => 'اختيار الزبون';

  @override
  String newCustomerNamed(String text) {
    return 'زبون جديد «$text»';
  }

  @override
  String newCustomerWithPhone(String text) {
    return 'زبون جديد برقم الهاتف $text';
  }

  @override
  String newCustomerWithAccount(String text) {
    return 'زبون جديد برقم البطاقة $text';
  }

  @override
  String packageChangedNotice(String name) {
    return 'بيعت في هذا التجديد «$name»، وهي ليست الباقة الافتراضية لهذا الحساب.';
  }

  @override
  String get makeDefaultPackage => 'اجعلها الباقة الافتراضية لهذا الحساب';

  @override
  String get defaultPackageUpdated => 'تم تحديث الباقة الافتراضية';

  @override
  String get renewNewSaleTitle => 'بدء فاتورة جديدة؟';

  @override
  String get renewNewSaleMessage =>
      'هناك أصناف في الفاتورة الحالية، وبدء التجديد سيحذفها.';

  @override
  String get renewNoPackage =>
      'لا توجد باقة افتراضية لهذا الحساب. أضف الصنف المراد بيعه.';

  @override
  String get statsRenewals => 'التجديدات';

  @override
  String get statsTopPackages => 'أكثر الباقات مبيعاً';

  @override
  String get statsTopCustomers => 'المبيعات حسب الزبون';

  @override
  String statsInvoicesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get debugSeedCustomers => 'إنشاء زبائن للتجربة';

  @override
  String get debugSeedCustomersHint =>
      'لكل زبون بطاقتان / حسابان، لتجربة البحث السريع وقائمة المستحقات';

  @override
  String debugSeedCustomersDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count زبون',
      many: '$count زبوناً',
      few: '$count زبائن',
      two: 'زبونين',
      one: 'زبون واحد',
    );
    return 'تم إنشاء $_temp0 للتجربة';
  }

  @override
  String get debugSeedingCustomersTitle => 'جارٍ إنشاء زبائن التجربة';

  @override
  String get sectionSecurity => 'الأمان';

  @override
  String get pinLockTitle => 'رمز القفل';

  @override
  String get pinNotSet => 'لم يُحدَّد رمز';

  @override
  String get pinIsSet => 'تم تحديد رمز';

  @override
  String get pinSetTitle => 'اختر رمز القفل';

  @override
  String get pinChangeTitle => 'رمز القفل الجديد';

  @override
  String get pinSetIntro =>
      'يحمي رمز القفل رموز البطاقات والعمليات الحساسة. من 4 إلى 6 أرقام.';

  @override
  String get pinNeededIntro =>
      'هذه العملية تحتاج رمز قفل ولم يُحدَّد رمز بعد. اختر رمزاً الآن: من 4 إلى 6 أرقام.';

  @override
  String get pinNewLabel => 'رمز القفل';

  @override
  String get pinConfirmLabel => 'أعد كتابة الرمز';

  @override
  String get pinInvalid => 'يجب أن يكون الرمز من 4 إلى 6 أرقام';

  @override
  String get pinMismatch => 'الرمزان غير متطابقين';

  @override
  String get pinEnterTitle => 'أدخل رمز القفل';

  @override
  String get pinLabel => 'رمز القفل';

  @override
  String pinWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بقيت $count محاولة',
      many: 'بقيت $count محاولة',
      few: 'بقيت $count محاولات',
      two: 'بقيت محاولتان',
      one: 'بقيت محاولة واحدة',
      zero: 'لا محاولات متبقية',
    );
    return 'الرمز غير صحيح. $_temp0';
  }

  @override
  String pinLocked(String time) {
    return 'محاولات خاطئة كثيرة. حاول مجدداً بعد $time.';
  }

  @override
  String get pinConfirmAction => 'متابعة';

  @override
  String get pinForgetWarning =>
      'ستحصل بعد ذلك على رمز استرجاع، وهو الطريقة الوحيدة للدخول إذا نُسي رمز القفل.';

  @override
  String get pinChangeAction => 'تغيير الرمز';

  @override
  String get pinRemoveAction => 'إزالة الرمز';

  @override
  String get pinRemoveTitle => 'إزالة رمز القفل؟';

  @override
  String get pinRemoveMessage =>
      'بدون رمز قفل يستطيع أي شخص يحمل هذا الهاتف اختيار رمز جديد ثم إظهار رموز البطاقات أو إعادة طباعتها.';

  @override
  String get pinSaved => 'تم حفظ الرمز';

  @override
  String get pinRemoved => 'تمت إزالة الرمز';

  @override
  String get pinReasonReprint =>
      'هذه الفاتورة تحتوي رموز بطاقات. إعادة طباعتها أو مشاركتها تحتاج رمز القفل وتحمل علامة «نسخة».';

  @override
  String get pinReasonCodes => 'رموز البطاقات محمية برمز القفل.';

  @override
  String get auditLogTitle => 'سجل النشاط';

  @override
  String get auditLogHint => 'من فعل ماذا، ومتى، وعلى أي جهاز';

  @override
  String get auditEmpty => 'لم يُسجَّل شيء في هذه الفترة';

  @override
  String get loadMore => 'عرض المزيد';

  @override
  String get auditCodeImport => 'تحميل رموز';

  @override
  String get auditCodeReveal => 'إظهار رمز على الشاشة';

  @override
  String get auditCodeLookup => 'بحث برمز بطاقة';

  @override
  String get auditCodeVoid => 'إلغاء رمز';

  @override
  String get auditCodeRestore => 'إعادة رمز إلى المخزون';

  @override
  String get auditCodeExport => 'تصدير رموز';

  @override
  String get auditCodeExpiryChange => 'تغيير تاريخ الانتهاء';

  @override
  String get auditBatchDelete => 'حذف دفعة';

  @override
  String get auditInvoiceReprint => 'إعادة طباعة فاتورة فيها رموز';

  @override
  String get auditPinSet => 'تحديد رمز القفل';

  @override
  String get auditPinChange => 'تغيير رمز القفل';

  @override
  String get auditPinRemove => 'إزالة رمز القفل';

  @override
  String auditDetailFound(String count) {
    return 'النتائج: $count';
  }

  @override
  String auditDetailReason(String reason) {
    return 'السبب: $reason';
  }

  @override
  String cardsCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count بطاقة',
      many: '$count بطاقة',
      few: '$count بطاقات',
      two: 'بطاقتان',
      one: 'بطاقة واحدة',
    );
    return '$_temp0';
  }

  @override
  String serialLabel(String serial) {
    return 'تسلسلي $serial';
  }

  @override
  String get navCardStock => 'مخزون البطاقات';

  @override
  String get stockAvailable => 'متوفر';

  @override
  String get stockSold => 'مباع';

  @override
  String get stockVoid => 'ملغى';

  @override
  String get stockExpired => 'منتهي';

  @override
  String stockCount(String count) {
    return 'المخزون: $count';
  }

  @override
  String get stockOut => 'نفد المخزون';

  @override
  String stockLowWarning(String name, String count) {
    return '$name: بقي $count فقط';
  }

  @override
  String stockOutWarning(String name) {
    return '$name: نفد المخزون';
  }

  @override
  String get cardStockEmpty =>
      'لا يوجد منتج يُباع من مخزون الرموز بعد. افتح منتجاً من نوع كرت / خدمة وفعّل «يُباع من مخزون الرموز».';

  @override
  String get cardStockLookup => 'البحث عن بطاقة برمزها';

  @override
  String get expiredCodesTitle => 'الرموز المنتهية';

  @override
  String expiredCodesNotice(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز منتهي الصلاحية لا تُباع. قرّر ما تفعل بها.',
      many: '$count رمزاً منتهي الصلاحية لا تُباع. قرّر ما تفعل بها.',
      few: '$count رموز منتهية الصلاحية لا تُباع. قرّر ما تفعل بها.',
      two: 'رمزان منتهيا الصلاحية لا يُباعان. قرّر ما تفعل بهما.',
      one: 'رمز واحد منتهي الصلاحية لا يُباع. قرّر ما تفعل به.',
    );
    return '$_temp0';
  }

  @override
  String get expiredEmpty => 'لا توجد رموز منتهية';

  @override
  String get batchesTitle => 'الدفعات';

  @override
  String get batchAdd => 'تحميل رموز';

  @override
  String get batchEmpty => 'لم تُحمَّل أي رموز بعد';

  @override
  String batchCostEach(String amount) {
    return 'التكلفة $amount للبطاقة';
  }

  @override
  String batchExpires(String date) {
    return 'صالحة حتى $date';
  }

  @override
  String get batchDelete => 'حذف الدفعة';

  @override
  String get batchDeleteTitle => 'حذف هذه الدفعة؟';

  @override
  String batchDeleteMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'ستُحذف رموزها غير المباعة ($count) نهائياً.',
      many: 'ستُحذف رموزها غير المباعة ($count) نهائياً.',
      few: 'ستُحذف رموزها غير المباعة ($count) نهائياً.',
      two: 'سيُحذف رمزاها غير المباعين نهائياً.',
      one: 'سيُحذف رمزها الوحيد غير المباع نهائياً.',
    );
    return '$_temp0';
  }

  @override
  String get batchDeleteBlocked => 'في هذه الدفعة رموز مباعة ولا يمكن حذفها.';

  @override
  String batchDeleted(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز',
      many: '$count رمزاً',
      few: '$count رموز',
      two: 'رمزين',
      one: 'رمز واحد',
    );
    return 'تم حذف $_temp0';
  }

  @override
  String get batchShowCodes => 'عرض الرموز';

  @override
  String get batchChangeExpiry => 'تغيير تاريخ الانتهاء';

  @override
  String get expiryChanged => 'تم تغيير تاريخ الانتهاء';

  @override
  String get exportCodes => 'تصدير الرموز غير المباعة';

  @override
  String get exportWarning =>
      'الملف يحتوي الرموز مكشوفة، وكل من يحصل عليه يستطيع استخدام البطاقات.';

  @override
  String get exportShare => 'مشاركة الملف';

  @override
  String get exportSave => 'حفظ في الهاتف';

  @override
  String exportDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز',
      many: '$count رمزاً',
      few: '$count رموز',
      two: 'رمزين',
      one: 'رمز واحد',
    );
    return 'تم تصدير $_temp0';
  }

  @override
  String get exportNothing => 'لا توجد رموز غير مباعة للتصدير';

  @override
  String get addBatchTitle => 'تحميل رموز';

  @override
  String get loadMethodPaste => 'لصق';

  @override
  String get loadMethodFile => 'ملف';

  @override
  String get loadMethodScan => 'مسح';

  @override
  String get pasteLabel => 'الرموز';

  @override
  String get pasteHint => 'بطاقة في كل سطر';

  @override
  String get pickFile => 'اختر ملف .txt أو .csv';

  @override
  String get fileReadFailed => 'تعذّرت قراءة الملف';

  @override
  String get columnsLabel => 'كل سطر يحتوي';

  @override
  String get columnsCodeOnly => 'الرمز';

  @override
  String get columnsSerialCode => 'التسلسلي، الرمز';

  @override
  String get columnsCodeSerial => 'الرمز، التسلسلي';

  @override
  String importToAdd(String count) {
    return 'سيُضاف $count';
  }

  @override
  String importAdded(String count) {
    return 'أُضيف $count';
  }

  @override
  String importDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تخطّي $count رمز مكرر',
      many: 'تخطّي $count رمزاً مكرراً',
      few: 'تخطّي $count رموز مكررة',
      two: 'تخطّي رمزين مكررين',
      one: 'تخطّي رمز مكرر واحد',
    );
    return '$_temp0';
  }

  @override
  String importEmpty(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سطر فارغ',
      many: '$count سطراً فارغاً',
      few: '$count أسطر فارغة',
      two: 'سطران فارغان',
      one: 'سطر فارغ واحد',
    );
    return '$_temp0';
  }

  @override
  String importInvalid(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سطر بلا رمز',
      many: '$count سطراً بلا رمز',
      few: '$count أسطر بلا رمز',
      two: 'سطران بلا رمز',
      one: 'سطر واحد بلا رمز',
    );
    return '$_temp0';
  }

  @override
  String get importHeaderSkipped => 'تم تجاهل سطر العناوين';

  @override
  String get batchExpiryLabel => 'تاريخ الانتهاء (اختياري)';

  @override
  String get noExpiry => 'بلا تاريخ انتهاء';

  @override
  String batchCostLabel(String currency) {
    return 'تكلفة البطاقة، $currency (اختياري)';
  }

  @override
  String get saveBatch => 'حفظ الدفعة';

  @override
  String get nothingToAdd => 'لا يوجد جديد للإضافة';

  @override
  String get scanStart => 'مسح البطاقات بالكاميرا';

  @override
  String get scanTitle => 'مسح البطاقات';

  @override
  String scanCount(String count) {
    return 'تم مسح $count';
  }

  @override
  String get scanDuplicate => 'تم مسحها من قبل';

  @override
  String get scanHint => 'وجّه الكاميرا نحو رمز QR أو الباركود على البطاقة';

  @override
  String get scanCameraError =>
      'تعذّر فتح الكاميرا. اسمح لتطبيق سوقي باستخدام الكاميرا من إعدادات الهاتف.';

  @override
  String scannedCards(String count) {
    return 'البطاقات الممسوحة: $count';
  }

  @override
  String get clearScanned => 'مسح القائمة';

  @override
  String get codesTitle => 'رموز البطاقات';

  @override
  String get codesMaskedNote =>
      'الرموز مخفية على الشاشة، وتُطبع وتُشارك كاملة.';

  @override
  String get codeStatusAvailable => 'في المخزون';

  @override
  String get codeStatusSold => 'مباع';

  @override
  String get codeStatusVoid => 'ملغى';

  @override
  String get codeStatusExpired => 'منتهي';

  @override
  String get codeReveal => 'إظهار الرمز';

  @override
  String get codeVoid => 'إلغاء الرمز';

  @override
  String get codeReturn => 'إعادة إلى المخزون';

  @override
  String get codeRevealedTitle => 'رمز البطاقة';

  @override
  String get codeUnreadable => 'لا يمكن قراءة هذا الرمز على هذا الجهاز.';

  @override
  String get voidCodeTitle => 'إلغاء هذا الرمز؟';

  @override
  String get voidCodeMessage =>
      'لن تُحتسب البطاقة مباعة ولا في المخزون. تُسجَّل العملية في سجل النشاط.';

  @override
  String get returnCodeTitle => 'إعادة هذا الرمز إلى المخزون؟';

  @override
  String get returnCodeMessage =>
      'تصبح البطاقة متاحة للبيع من جديد. تُسجَّل العملية في سجل النشاط.';

  @override
  String get reasonLabel => 'السبب';

  @override
  String get codeVoided => 'تم إلغاء الرمز';

  @override
  String get codeReturned => 'أُعيد الرمز إلى المخزون';

  @override
  String get voidExpiredAction => 'إلغاؤها';

  @override
  String get voidExpiredTitle => 'إلغاء الرموز المنتهية؟';

  @override
  String voidExpiredMessage(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'سيُلغى $count رمز منتهٍ',
      many: 'سيُلغى $count رمزاً منتهياً',
      few: 'ستُلغى $count رموز منتهية',
      two: 'سيُلغى رمزان منتهيان',
      one: 'سيُلغى رمز واحد منتهٍ',
    );
    return '$_temp0 من «$name».';
  }

  @override
  String expiredVoided(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز',
      many: '$count رمزاً',
      few: '$count رموز',
      two: 'رمزين',
      one: 'رمز واحد',
    );
    return 'تم إلغاء $_temp0';
  }

  @override
  String get batchCodesTitle => 'رموز الدفعة';

  @override
  String get lookupTitle => 'البحث عن بطاقة';

  @override
  String get lookupHint => 'اكتب أو الصق الرمز كاملاً';

  @override
  String get lookupAction => 'بحث';

  @override
  String get lookupNotFound => 'لا توجد بطاقة بهذا الرمز';

  @override
  String lookupSoldOn(String date) {
    return 'بيعت بتاريخ $date';
  }

  @override
  String lookupCustomer(String name) {
    return 'الزبون: $name';
  }

  @override
  String lookupAccount(String number) {
    return 'الحساب: $number';
  }

  @override
  String get lookupOpenInvoice => 'فتح الفاتورة';

  @override
  String get lookupInvoiceDeleted => 'الفاتورة نفسها حُذفت من السجل';

  @override
  String codeStockOnly(String count) {
    return 'المتوفر $count فقط';
  }

  @override
  String codeStockShort(String name, String wanted, String available) {
    return '«$name»: المطلوب $wanted والمتوفر $available';
  }

  @override
  String get codeStockUnreadable =>
      'لا يمكن قراءة رموز البطاقات على هذا الجهاز، فلم يُبَع شيء.';

  @override
  String codeStockWholeCards(String name) {
    return '«$name» يُباع بطاقات كاملة فقط';
  }

  @override
  String get soldFromCodeStock => 'يُباع من مخزون الرموز';

  @override
  String get soldFromCodeStockHint =>
      'كل عملية بيع تأخذ رمز بطاقة من المخزون وتطبعه على الفاتورة';

  @override
  String get lowStockThresholdLabel => 'التنبيه عند انخفاض المخزون إلى';

  @override
  String get lowStockThresholdHint => 'فارغ = بلا تنبيه';

  @override
  String get manageStock => 'مخزون بطاقات هذا المنتج';

  @override
  String get sectionCardCodes => 'رموز البطاقات';

  @override
  String get printCodeQrLabel => 'طباعة رمز QR لكل رمز بطاقة';

  @override
  String get codesSeparateSlipsLabel => 'طباعة كل بطاقة على قصاصة منفصلة';

  @override
  String get codesSeparateSlipsHint =>
      'تسحب الطابعة الورق (وتقطعه) بين القصاصات. الصورة أو ملف PDF المشارَك يحتوي كل شيء دائماً.';

  @override
  String get invoiceSerialLabel => 'التسلسلي';

  @override
  String invoiceExpiryLabel(String date) {
    return 'صالحة حتى $date';
  }

  @override
  String get invoiceCodeUnreadable => 'الرمز غير متاح على هذا الجهاز';

  @override
  String get statsCardsSold => 'البطاقات المباعة';

  @override
  String statsCardsProfit(String amount) {
    return 'الربح $amount';
  }

  @override
  String statsCardsProfitPartial(String amount, String count) {
    return 'الربح $amount (على $count معروفة التكلفة)';
  }

  @override
  String get debugSeedCards => 'إنشاء رموز بطاقات للتجربة';

  @override
  String get debugSeedCardsHint =>
      'منتجا بطاقات برموز وهمية، وإحدى الدفعات قريبة الانتهاء، لتجربة بيع البطاقات';

  @override
  String debugSeedCardsDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز',
      many: '$count رمزاً',
      few: '$count رموز',
      two: 'رمزين',
      one: 'رمز واحد',
    );
    return 'تم إنشاء $_temp0 للتجربة';
  }

  @override
  String get batchSaveFailed => 'تعذّر حفظ الدفعة ولم يُضَف شيء.';

  @override
  String get importPreviewTitle => 'معاينة (أول 5)';

  @override
  String get recoveryCodeTitle => 'رمز الاسترجاع';

  @override
  String get recoveryCodeIntro =>
      'إذا نُسي رمز القفل فهذا الرمز هو الطريقة الوحيدة لاختيار رمز جديد. يظهر مرة واحدة فقط، الآن. اطبعه أو احفظه، وأبقِه بعيداً عن هذا الهاتف.';

  @override
  String get recoveryCodeSaved => 'حفظتُه';

  @override
  String get recoveryPrint => 'طباعة';

  @override
  String get recoveryShare => 'مشاركة';

  @override
  String get recoverySlipTitle => 'رمز استرجاع رمز القفل';

  @override
  String get recoverySlipHint =>
      'احتفظ بهذا الرمز في مكان آمن. به يمكن إعادة تعيين رمز القفل.';

  @override
  String get pinForgot => 'نسيت الرمز؟';

  @override
  String get recoveryEnterTitle => 'إعادة تعيين رمز القفل';

  @override
  String get recoveryEnterIntro =>
      'أدخل رمز الاسترجاع الذي حصلت عليه عند اختيار رمز القفل.';

  @override
  String get recoveryEnterIntroSigned =>
      'أدخل رمز الاسترجاع الذي حصلت عليه عند اختيار رمز القفل، أو رمز إعادة التعيين من المطوّر.';

  @override
  String get recoveryInvalid => 'رمز الاسترجاع مكوّن من 12 حرفاً ورقماً';

  @override
  String recoveryWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بقيت $count محاولة',
      many: 'بقيت $count محاولة',
      few: 'بقيت $count محاولات',
      two: 'بقيت محاولتان',
      one: 'بقيت محاولة واحدة',
      zero: 'لا محاولات متبقية',
    );
    return 'رمز الاسترجاع غير صحيح. $_temp0';
  }

  @override
  String get recoveryRefused => 'هذا الرمز غير صالح';

  @override
  String get auditPinRecover => 'إعادة تعيين رمز القفل برمز الاسترجاع';

  @override
  String get auditPinResetSigned => 'إعادة تعيين رمز القفل برمز من المطوّر';

  @override
  String get recoveryMissingTitle => 'رمز القفل هذا بلا رمز استرجاع';

  @override
  String get recoveryMissingMessage =>
      'إذا نُسي رمز القفل فلن تكون هناك طريقة للدخول.';

  @override
  String get recoveryCreateNow => 'إنشاء رمز استرجاع الآن';

  @override
  String get recoveryCreateArmed =>
      'أدخل رمز القفل، وسيظهر رمز الاسترجاع بعده.';

  @override
  String get auditRecoveryCodeCreate => 'إنشاء رمز استرجاع';

  @override
  String get debtsTitle => 'الديون';

  @override
  String get debtorsTitle => 'المدينون';

  @override
  String get accountTab => 'الحساب';

  @override
  String get customerDetailsTab => 'البيانات';

  @override
  String get balanceLabel => 'الرصيد';

  @override
  String balanceOwes(String amount) {
    return 'عليه $amount';
  }

  @override
  String balanceCredit(String amount) {
    return 'له $amount';
  }

  @override
  String get balanceSettled => 'لا يوجد رصيد';

  @override
  String get creditLimitLabel => 'حد الدين';

  @override
  String get lastPaymentLabel => 'آخر دفعة';

  @override
  String get neverPaid => 'لم يدفع بعد';

  @override
  String get overdueBadge => 'متأخر';

  @override
  String overdueAmount(String amount) {
    return 'متأخر: $amount';
  }

  @override
  String oldestDebtAge(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days يوم',
      many: '$days يوماً',
      few: '$days أيام',
      two: 'يومين',
      one: 'يوم واحد',
    );
    return 'أقدم دين: منذ $_temp0';
  }

  @override
  String get oldestDebtToday => 'أقدم دين: اليوم';

  @override
  String get overLimitBadge => 'تجاوز الحد';

  @override
  String get recordPayment => 'تسجيل دفعة';

  @override
  String get addDebt => 'إضافة دين';

  @override
  String get openingBalance => 'رصيد افتتاحي';

  @override
  String get adjustment => 'تسوية';

  @override
  String get accountStatement => 'كشف حساب';

  @override
  String get sendDebtReminder => 'تذكير عبر واتساب';

  @override
  String get debtReminderNoPhone => 'لا يوجد رقم هاتف لهذا الزبون';

  @override
  String entryInvoice(String no) {
    return 'فاتورة $no';
  }

  @override
  String entryReceipt(String no) {
    return 'سند قبض $no';
  }

  @override
  String get entryPayment => 'دفعة';

  @override
  String get entryManualDebt => 'دين';

  @override
  String entryReversalOf(String what) {
    return 'عكس: $what';
  }

  @override
  String get entryReversed => 'معكوسة';

  @override
  String get ledgerEmpty => 'لا توجد حركات بعد';

  @override
  String get ledgerNoMatch => 'لا توجد حركات مطابقة';

  @override
  String get ledgerDebit => 'مدين';

  @override
  String get ledgerCredit => 'دائن';

  @override
  String get dateLabel => 'التاريخ';

  @override
  String get descriptionLabel => 'البيان';

  @override
  String get typeFilterDebts => 'ديون';

  @override
  String get typeFilterPayments => 'دفعات';

  @override
  String get typeFilterOther => 'أخرى';

  @override
  String invoiceDeletedNote(String no) {
    return 'الفاتورة $no حُذفت من الأرشيف. الدين باقٍ في الحساب.';
  }

  @override
  String get openInvoice => 'فتح الفاتورة';

  @override
  String get viewReceipt => 'سند القبض';

  @override
  String get reverseEntry => 'عكس الحركة';

  @override
  String get reverseTitle => 'عكس هذه الحركة؟';

  @override
  String get reverseMessage =>
      'تبقى الحركة في الدفتر مشطوبة، وتُضاف حركة عكسية تلغيها. لا يمكن التراجع عن ذلك.';

  @override
  String get reasonRequired => 'اكتب السبب';

  @override
  String get pinReasonReverse => 'أدخل الرمز لعكس حركة في الدفتر.';

  @override
  String get pinReasonAdjustment => 'أدخل الرمز لتسوية رصيد.';

  @override
  String get pinReasonCreditLimit => 'أدخل الرمز للبيع فوق حد الدين.';

  @override
  String get pinReasonDebtAccess => 'أدخل الرمز لفتح الديون.';

  @override
  String get entryReversedSnack => 'تم عكس الحركة';

  @override
  String dueOnLabel(String date) {
    return 'يستحق $date';
  }

  @override
  String get paymentMethodLabel => 'طريقة الدفع';

  @override
  String get methodCash => 'نقداً';

  @override
  String get methodTransfer => 'حوالة';

  @override
  String get methodOther => 'أخرى';

  @override
  String get amountLabel => 'المبلغ';

  @override
  String get amountInvalid => 'أدخل مبلغاً أكبر من صفر';

  @override
  String get payFullBalance => 'تسديد كامل الرصيد';

  @override
  String get paymentCurrencyLabel => 'العملة';

  @override
  String paymentRateLabel(String base, String code) {
    return 'السعر: كم $base لكل 1 $code';
  }

  @override
  String paymentCountsAs(String amount) {
    return 'يُحتسب $amount';
  }

  @override
  String paymentOverBalance(String amount) {
    return 'أكثر من الرصيد: سيصبح للزبون رصيد دائن $amount.';
  }

  @override
  String get noteOptional => 'ملاحظة (اختياري)';

  @override
  String get receiptTitle => 'سند قبض';

  @override
  String receiptNoLabel(String no) {
    return 'سند قبض رقم $no';
  }

  @override
  String get receiptReceivedFrom => 'استلمنا من';

  @override
  String get receiptAmountLabel => 'المبلغ المدفوع';

  @override
  String get receiptPaidAs => 'استُلم';

  @override
  String get receiptMethodLabel => 'الطريقة';

  @override
  String get receiptNoteLabel => 'ملاحظة';

  @override
  String get receiptReversedMark => 'ملغى';

  @override
  String get previousBalanceLabel => 'الرصيد السابق';

  @override
  String get newBalanceLabel => 'الرصيد الجديد';

  @override
  String get paperOwes => 'عليه';

  @override
  String get paperCredit => 'له';

  @override
  String get statementOpening => 'رصيد سابق';

  @override
  String get statementClosing => 'الرصيد الختامي';

  @override
  String get statementTotalDebits => 'مجموع المدين';

  @override
  String get statementTotalCredits => 'مجموع الدائن';

  @override
  String get statementNoEntries => 'لا توجد حركات في هذه الفترة';

  @override
  String get statementWholeAccount => 'كامل الحساب';

  @override
  String get statementLast30 => 'آخر 30 يوماً';

  @override
  String statementUntil(String date) {
    return 'حتى $date';
  }

  @override
  String get debtorsTotalOutstanding => 'إجمالي الديون';

  @override
  String debtorsOwingCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count زبون مدين',
      many: '$count زبوناً مديناً',
      few: '$count زبائن مدينين',
      two: 'زبونان مدينان',
      one: 'زبون واحد مدين',
      zero: 'لا يوجد زبون مدين',
    );
    return '$_temp0';
  }

  @override
  String debtorsCreditTotal(String amount) {
    return 'أرصدة دائنة للزبائن: $amount';
  }

  @override
  String get agingTitle => 'أعمار الديون';

  @override
  String get aging0to30 => '0–30 يوماً';

  @override
  String get aging31to60 => '31–60 يوماً';

  @override
  String get aging61to90 => '61–90 يوماً';

  @override
  String get agingOver90 => 'أكثر من 90 يوماً';

  @override
  String get sortLabel => 'الترتيب';

  @override
  String get sortByAmount => 'الأكبر مبلغاً';

  @override
  String get sortByOldest => 'أقدم دين';

  @override
  String get sortByLastPayment => 'الأبعد عن آخر دفعة';

  @override
  String get filterOverdue => 'متأخرون';

  @override
  String get filterOverLimit => 'تجاوزوا الحد';

  @override
  String get filterCreditBalances => 'أرصدة دائنة';

  @override
  String get debtorsEmpty => 'لا يوجد مدينون';

  @override
  String get debtorsNoMatch => 'لا يوجد زبائن مطابقون';

  @override
  String lastPaymentOn(String date) {
    return 'آخر دفعة $date';
  }

  @override
  String get paymentSheetTitle => 'الدفع';

  @override
  String get payFull => 'مدفوعة كاملة';

  @override
  String get payPartial => 'دفعة جزئية';

  @override
  String get payCredit => 'آجل (دين)';

  @override
  String get amountPaidLabel => 'المبلغ المدفوع';

  @override
  String remainingAsDebt(String amount) {
    return 'يُسجَّل ديناً: $amount';
  }

  @override
  String get cashReceivedLabel => 'المبلغ المستلم (اختياري)';

  @override
  String changeDue(String amount) {
    return 'الباقي للزبون: $amount';
  }

  @override
  String get cashShort => 'أقل من المبلغ المطلوب';

  @override
  String get customerRequiredForDebt => 'اختر زبوناً للبيع بالدين';

  @override
  String get chooseCustomer => 'اختيار زبون';

  @override
  String get changeCustomer => 'تغيير';

  @override
  String useCreditBalance(String amount) {
    return 'استخدام الرصيد الدائن ($amount)';
  }

  @override
  String toPayNow(String amount) {
    return 'المطلوب الآن: $amount';
  }

  @override
  String get dueDateLabel => 'تاريخ الاستحقاق';

  @override
  String get creditLimitWarningTitle => 'تجاوز حد الدين';

  @override
  String creditLimitWarning(
    String balance,
    String sale,
    String newBalance,
    String limit,
  ) {
    return 'الرصيد $balance + هذه الفاتورة $sale = $newBalance. الحد المسموح $limit.';
  }

  @override
  String get overrideAndSave => 'تجاوز الحد والحفظ';

  @override
  String get creditLimitConfirmTitle => 'البيع فوق حد الدين؟';

  @override
  String get creditLimitBlocked =>
      'هذه الفاتورة تتجاوز حد الدين المسموح للزبون.';

  @override
  String get partialInvalid => 'أدخل مبلغاً أقل من المطلوب';

  @override
  String salePaidLine(String paid, String remaining) {
    return 'المدفوع $paid · على الحساب $remaining';
  }

  @override
  String get invoicePaidLabel => 'المدفوع';

  @override
  String get invoiceFromCreditLabel => 'من الرصيد الدائن';

  @override
  String get invoiceRemainingLabel => 'الباقي (دين)';

  @override
  String get debtLinesSection => 'سطور الدين';

  @override
  String get debtLinesHint =>
      'يُطبع المدفوع والباقي فقط في فاتورة لم تُدفع كاملة، والأرصدة فقط عند وجود زبون على الفاتورة.';

  @override
  String get showPaidAmount => 'المبلغ المدفوع';

  @override
  String get showRemainingAmount => 'المبلغ الباقي (الدين)';

  @override
  String get showPreviousBalance => 'رصيد الزبون السابق';

  @override
  String get showNewBalance => 'رصيد الزبون الجديد';

  @override
  String get debtSettingsSection => 'الديون';

  @override
  String get defaultDueDaysLabel => 'مهلة السداد';

  @override
  String get defaultDueDaysHint =>
      'يُعتبر الدين الجديد متأخراً بعد هذا العدد من الأيام، ما لم تكن للزبون مهلة خاصة.';

  @override
  String get debtRequirePinTitle => 'طلب الرمز لفتح الديون';

  @override
  String get debtRequirePinSubtitle =>
      'يُطلب الرمز قبل قائمة المدينين وحساب الزبون. البيع بالدين لا يطلبه.';

  @override
  String get debtReminderTitle => 'رسالة تذكير الدين';

  @override
  String get debtReminderHint =>
      'النص الذي يُفتح به واتساب عند تذكير الزبون برصيده';

  @override
  String debtReminderDefaultText(
    String name,
    String shop,
    String balance,
    String lastPayment,
  ) {
    return 'مرحباً $name، تذكير من $shop: رصيدكم المستحق $balance. آخر دفعة: $lastPayment. شكراً لكم.';
  }

  @override
  String get customerCreditLimitLabel => 'حد الدين (اختياري)';

  @override
  String get customerDueDaysLabel => 'مهلة السداد بالأيام (اختياري)';

  @override
  String customerDueDaysHint(String days) {
    return 'فارغ = المهلة العامة ($days)';
  }

  @override
  String deactivateWithBalanceMessage(String name, String balance) {
    return 'للزبون \"$name\" رصيد مفتوح: $balance. التعطيل يخفيه من البحث، ويبقى الرصيد في قائمة المدينين.';
  }

  @override
  String deleteCarriesDebt(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$count من هذه الفواتير عليها ديون. الديون لا تُحذف: تبقى في حسابات الزبائن.',
      many:
          '$count من هذه الفواتير عليها ديون. الديون لا تُحذف: تبقى في حسابات الزبائن.',
      few:
          '$count من هذه الفواتير عليها ديون. الديون لا تُحذف: تبقى في حسابات الزبائن.',
      two: 'فاتورتان من هذه الفواتير عليهما ديون. الديون لا تُحذف: تبقى في حسابات الزبائن.',
      one: 'فاتورة واحدة من هذه الفواتير عليها دين. الدين لا يُحذف: يبقى في حساب الزبون.',
    );
    return '$_temp0';
  }

  @override
  String get deleteInvoiceCarriesDebt =>
      'على هذه الفاتورة دين. الدين لا يُحذف: يبقى في حساب الزبون.';

  @override
  String get statsOutstandingNow => 'الديون القائمة الآن';

  @override
  String get statsNewDebt => 'ديون جديدة';

  @override
  String get statsCollected => 'المحصَّل';

  @override
  String get statsCollectionRate => 'نسبة التحصيل';

  @override
  String get statsTopDebtors => 'أكبر المدينين';

  @override
  String homeDebtsOverdue(String count) {
    return 'المتأخرون: $count';
  }

  @override
  String get homeDebtsNoOverdue => 'لا متأخرين';

  @override
  String get debtLockedMessage => 'الديون محمية بالرمز.';

  @override
  String get unlock => 'فتح';

  @override
  String get openingBalancesTitle => 'الأرصدة الافتتاحية';

  @override
  String get openingBalancesIntro =>
      'للانتقال من الدفتر الورقي: أدخل ما على كل زبون، واحداً تلو الآخر.';

  @override
  String openingExistingBalance(String balance) {
    return 'زبون موجود · $balance';
  }

  @override
  String get openingOwesToggle => 'عليه';

  @override
  String get openingCreditToggle => 'له';

  @override
  String get openingDateLabel => 'التاريخ (اختياري)';

  @override
  String get openingAddedNew => 'زبون جديد';

  @override
  String get openingAddedExisting => 'زبون موجود';

  @override
  String openingSessionTotal(String count) {
    return 'أُدخل $count';
  }

  @override
  String get openingNameRequired => 'اكتب اسم الزبون';

  @override
  String openingPickedCustomer(String name) {
    return 'الإضافة إلى $name';
  }

  @override
  String get manualDebtNoteHint => 'مقابل ماذا؟ (اختياري)';

  @override
  String get adjustmentIncrease => 'زيادة الدين';

  @override
  String get adjustmentDecrease => 'إنقاص الدين';

  @override
  String get entrySaved => 'تم الحفظ';

  @override
  String get auditDebtReversal => 'عكس حركة في دفتر الديون';

  @override
  String get auditDebtAdjustment => 'تسوية رصيد';

  @override
  String get auditCreditLimitOverride => 'تجاوز حد الدين';

  @override
  String get seedDebtsTitle => 'توليد دفتر ديون (تجريبي)';

  @override
  String get seedDebtsSubtitle =>
      '5,000 زبون و200,000 حركة، لتجربة قائمة المدينين بالحجم الكامل';

  @override
  String seedingDebts(String done, String total) {
    return 'كتابة الحركات: $done / $total';
  }

  @override
  String get pinAutoLockTitle => 'إعادة القفل بعد';

  @override
  String get pinAutoLockHint =>
      'ما يفتحه الرمز — الديون وسجل النشاط وأكواد البطاقات — يُقفل من جديد بعد هذه المدة دون لمس، وفوراً عند الخروج من التطبيق.';

  @override
  String minutesCount(int minutes) {
    final intl.NumberFormat minutesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutesString دقيقة',
      many: '$minutesString دقيقة',
      few: '$minutesString دقائق',
      two: 'دقيقتان',
      one: 'دقيقة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get saleCreditButton => 'آجل / جزئي';

  @override
  String get settingCashReceived => 'حقل المبلغ المستلم';

  @override
  String get settingCashReceivedHint =>
      'إظهار حقل صغير «المبلغ المستلم» تحت الإجمالي يحسب الباقي للزبون';

  @override
  String get cashReceivedTitle => 'المبلغ المستلم';

  @override
  String cashReceivedValue(String amount) {
    return 'المستلم $amount';
  }

  @override
  String changeShort(String amount) {
    return 'الباقي $amount';
  }

  @override
  String get cashReceivedClear => 'مسح';

  @override
  String get printerLanguageLabel => 'لغة الطابعة';

  @override
  String get printerLanguageReceipt => 'إيصالات (ESC/POS)';

  @override
  String get printerLanguageReceiptHint => 'طابعات الإيصالات — أغلب الطابعات';

  @override
  String get printerLanguageTspl => 'ملصقات (TSPL)';

  @override
  String get printerLanguageTsplHint =>
      'طابعات الملصقات، أو طابعة مزدوجة متروكة على وضع الملصقات';

  @override
  String get printerLanguageHint =>
      'لست متأكداً؟ اترك «إيصالات». وإن لم يُطبع شيء فجرّب الوضعين من «فحص الطابعة».';

  @override
  String get cutPaperTsplHint => 'لا يُرسَل في وضع الملصقات (TSPL)';

  @override
  String get printerDiagnosticsTitle => 'فحص الطابعة';

  @override
  String get printerDiagnosticsSubtitle =>
      'لا تطبع الطابعة أو تطبع رموزاً غريبة؟ اعرف هنا الإعدادات التي تعمل.';

  @override
  String get diagLanguageSection => 'أي لغة تفهمها الطابعة؟';

  @override
  String get diagLanguageIntro =>
      'اطبع الاختبارين. الذي يخرج مقروءاً هو لغة الطابعة.';

  @override
  String get testReceiptMode => 'اختبار وضع الإيصالات (ESC/POS)';

  @override
  String get testLabelMode => 'اختبار وضع الملصقات (TSPL)';

  @override
  String get diagLanguageHint =>
      'إذا طُبع اختبار الملصقات فقط فاختر «ملصقات (TSPL)»، أو حوّل الطابعة إلى وضع الإيصالات (راجع دليلها).';

  @override
  String get diagDidItPrint => 'هل طُبع هذا الاختبار؟';

  @override
  String get diagPrintedUseThis => 'طُبع — استخدمه';

  @override
  String get diagDidNotPrint => 'لم يُطبع';

  @override
  String get diagWorks => 'هذا الاختبار طُبع';

  @override
  String get diagWorksInUse => 'هذا الاختبار طُبع — وهو المستخدم الآن';

  @override
  String get diagNotPrinted => 'هذا الاختبار لم يُطبع';

  @override
  String get diagImageModeSection => 'طريقة إرسال الصورة (ESC/POS)';

  @override
  String get diagImageModeHint =>
      'لطابعة إيصالات تتصل لكنها لا تطبع أو تطبع رموزاً غريبة: اختبر كل طريقة واحتفظ بالتي تطبع.';

  @override
  String imageModeDefault(String mode) {
    return '$mode (الافتراضي)';
  }

  @override
  String imageModeEscStar(String mode) {
    return '$mode (24 نقطة، سطراً سطراً)';
  }

  @override
  String testImageMode(String mode) {
    return 'اختبار $mode';
  }

  @override
  String get diagCompatSection => 'التوافق';

  @override
  String get diagChunkSizeLabel => 'حجم الدفعة (بايت)';

  @override
  String get diagChunkDelayLabel => 'المهلة بين الدفعات (ملّي ثانية)';

  @override
  String get diagCompatHint =>
      'إذا توقفت الفواتير الطويلة في منتصفها أو ضاعت منها أسطر فجرّب دفعات أصغر ومهلة أطول.';

  @override
  String get tsplOneIsBlackLabel => 'تبديل الأبيض والأسود (وضع الملصقات)';

  @override
  String get tsplOneIsBlackHint =>
      'فعّله إذا طُبع اختبار الملصقات بنص أبيض على خلفية سوداء.';

  @override
  String widthTooWideWarning(String dots, String paper, String head) {
    return 'عرض الصورة بالنقاط $dots، لكن عرض رأس الطباعة لورق $paper مم يكون عادةً $head. الصورة الأعرض تُقصّ أو تُطبع رموزاً غريبة.';
  }

  @override
  String widthUseHead(String head) {
    return 'استخدام العرض $head';
  }

  @override
  String get printerTestSlipTitle => 'اختبار الطباعة';

  @override
  String get diagCalibrationSection => 'موضع الطباعة على الورق';

  @override
  String get diagCalibrationHint =>
      'اطبع اختبار المعايرة: إطار في أعلاه مسطرة، وكلمة LEFT في طرف و RIGHT في الطرف الآخر. يجب أن يظهر طرفا الإطار على الورق. إذا كان أحد الجانبين مقصوصاً فأبعد الطباعة عنه بالسهمين، وإن بقي مقصوصاً فضيّق العرض بزر −. كل ضغطة تطبع الاختبار من جديد.';

  @override
  String get calibrationTest => 'اختبار المعايرة';

  @override
  String horizontalOffsetValue(String offset) {
    return 'الإزاحة الأفقية بالنقاط: $offset';
  }

  @override
  String printableWidthValue(String dots) {
    return 'عرض الطباعة بالنقاط: $dots';
  }

  @override
  String get calibrationShiftLeft => 'تحريك الطباعة إلى اليسار';

  @override
  String get calibrationShiftRight => 'تحريك الطباعة إلى اليمين';

  @override
  String get calibrationNarrower => 'أضيق';

  @override
  String get calibrationWider => 'أعرض';

  @override
  String get calibrationReceiptNote =>
      'في وضع الإيصالات (ESC/POS) لا تتحرك الطباعة إلا إلى اليمين: الإزاحة الأقل من 0 لا تغيّر شيئاً.';

  @override
  String printerCalibrationInfo(String dots, String offset) {
    return 'العرض بالنقاط $dots · الإزاحة $offset';
  }

  @override
  String get reportTitle => 'تقرير الديون';

  @override
  String get reportSheetSummary => 'الملخص';

  @override
  String get reportSheetDebtors => 'المدينون';

  @override
  String get reportSheetMovements => 'حركات اليوم';

  @override
  String get reportSheetBalances => 'كل الأرصدة';

  @override
  String get reportGeneratedAt => 'تاريخ الإنشاء';

  @override
  String get reportShop => 'المحل';

  @override
  String get reportCurrency => 'العملة';

  @override
  String get reportTotalOutstanding => 'إجمالي الديون المستحقة';

  @override
  String get reportDebtorsCount => 'عدد المدينين';

  @override
  String get reportOverdueCount => 'مدينون متأخرون';

  @override
  String get reportCreditBalances => 'أرصدة دائنة (للزبائن)';

  @override
  String get reportAgingHeading => 'عمر الدين غير المسدد';

  @override
  String get reportCollectedToday => 'المحصّل اليوم';

  @override
  String get reportNewDebtToday => 'ديون جديدة اليوم';

  @override
  String get reportColCustomer => 'الزبون';

  @override
  String get reportColPhone => 'الهاتف';

  @override
  String get reportColBalance => 'الرصيد';

  @override
  String get reportColOldestUnpaid => 'أقدم دين غير مسدد';

  @override
  String get reportColOverdue => 'متأخر';

  @override
  String get reportColTime => 'وقت التسجيل';

  @override
  String get reportColDate => 'التاريخ';

  @override
  String get reportColEntry => 'الحركة';

  @override
  String get reportColDebit => 'مدين (عليه)';

  @override
  String get reportColCredit => 'دائن (له)';

  @override
  String get reportColReceiptNo => 'رقم السند';

  @override
  String get reportColInvoiceNo => 'رقم الفاتورة';

  @override
  String get reportColMethod => 'طريقة الدفع';

  @override
  String get reportColNote => 'ملاحظة';

  @override
  String get reportColStatus => 'الحالة';

  @override
  String get reportColActive => 'نشط';

  @override
  String get reportYes => 'نعم';

  @override
  String get reportNo => 'لا';

  @override
  String get reportReversed => 'معكوسة';

  @override
  String get reportStatusOwes => 'عليه';

  @override
  String get reportStatusCredit => 'له';

  @override
  String get reportStatusSettled => 'مسدد';

  @override
  String get reportNoDebtors => 'لا يوجد زبون عليه دين.';

  @override
  String reportPageOf(String page, String pages) {
    return 'صفحة $page من $pages';
  }

  @override
  String get debtReportTitle => 'تقرير الديون اليومي';

  @override
  String get debtReportIntro =>
      'يحفظ سوقي كل يوم ملفاً بكل الديون من تلقاء نفسه، على الهاتف أو في مجلد تختاره. لا يُرسل التطبيق أي شيء بنفسه.';

  @override
  String get debtReportOff => 'متوقف';

  @override
  String get debtReportTimeLabel => 'وقت التقرير';

  @override
  String get debtReportTimeHint =>
      'في حدود هذا الوقت: قد يؤخره توفير البطارية.';

  @override
  String get debtReportFormatsLabel => 'الصيغ';

  @override
  String get debtReportFormatXlsx => 'ملف Excel (.xlsx)';

  @override
  String get debtReportFormatPdf => 'PDF';

  @override
  String get debtReportFormatNeedOne => 'اترك صيغة واحدة على الأقل.';

  @override
  String get debtReportFolderLabel => 'مجلد الحفظ';

  @override
  String get debtReportFolderDownloads =>
      'Download/Souqi/Reports (على هذا الهاتف)';

  @override
  String get debtReportFolderWhy =>
      'اختر مجلداً على بطاقة ذاكرة أو فلاشة USB أو في تطبيق سحابي (مثل Google Drive): هذا ما يحمي الديون إذا تعطل الهاتف أو ضاع.';

  @override
  String get debtReportFolderOnPhone =>
      'هذا المجلد على الهاتف نفسه: إذا تعطل الهاتف أو ضاع ضاعت التقارير معه.';

  @override
  String get debtReportFolderKindPhone => 'على هذا الهاتف';

  @override
  String get debtReportFolderKindRemovable => 'بطاقة ذاكرة / فلاشة USB';

  @override
  String get debtReportFolderKindCloud => 'تطبيق سحابي';

  @override
  String get debtReportChooseFolder => 'اختيار مجلد';

  @override
  String get debtReportUseDownloads => 'استخدام التنزيلات';

  @override
  String get debtReportFolderChanged => 'تم تغيير المجلد';

  @override
  String get debtReportKeepLabel => 'الاحتفاظ بتقارير';

  @override
  String get debtReportKeepHint =>
      'تبقى تقارير آخر الأيام التي لها تقرير، ويُحذف الأقدم من المجلد. لا يحذف سوقي إلا ملفات تقاريره هو.';

  @override
  String get debtReportNotifyLabel => 'أعلمني عند الجاهزية';

  @override
  String get debtReportNotifyHint => 'إشعار فيه «مشاركة» و«فتح المجلد».';

  @override
  String get debtReportNotificationsBlocked =>
      'الإشعارات متوقفة لسوقي في إعدادات الهاتف.';

  @override
  String get debtReportAllowNotifications => 'السماح';

  @override
  String get debtReportBatteryTitle => 'قد يؤخر توفير البطارية التقرير';

  @override
  String get debtReportBatteryHint =>
      'لتوفير البطارية قد يؤجل أندرويد المهام ساعات. استثناء سوقي يجعل التقرير يُنشأ قريباً من وقته. لا يفعل سوقي أي شيء آخر في الخلفية.';

  @override
  String get debtReportBatteryButton => 'استثناء سوقي';

  @override
  String get debtReportBatteryOk => 'سوقي مستثنى من تحسين البطارية.';

  @override
  String get debtReportBatteryLater => 'ليس الآن';

  @override
  String get debtReportRunNow => 'إنشاء التقرير الآن';

  @override
  String get debtReportRunning => 'جارٍ إنشاء التقرير…';

  @override
  String get debtReportBusy => 'يجري إنشاء تقرير الآن.';

  @override
  String debtReportRunDone(String location) {
    return 'حُفظ التقرير في $location';
  }

  @override
  String debtReportRunFallback(String location) {
    return 'المجلد غير متاح — حُفظ التقرير في $location بدلاً منه';
  }

  @override
  String debtReportRunFailed(String reason) {
    return 'تعذر حفظ التقرير: $reason';
  }

  @override
  String debtReportLastOk(String when) {
    return 'آخر تقرير: $when ✓';
  }

  @override
  String debtReportLastFallback(String when) {
    return 'آخر تقرير: $when — حُفظ في التنزيلات (المجلد غير متاح)';
  }

  @override
  String debtReportLastFailed(String reason) {
    return 'فشل: $reason';
  }

  @override
  String get debtReportNever => 'لا يوجد تقرير بعد';

  @override
  String debtReportNext(String when) {
    return 'التقرير القادم: $when';
  }

  @override
  String debtReportToday(String time) {
    return 'اليوم $time';
  }

  @override
  String debtReportYesterday(String time) {
    return 'أمس $time';
  }

  @override
  String debtReportTomorrow(String time) {
    return 'غداً $time';
  }

  @override
  String get debtReportProblemFolder => 'المجلد غير متاح';

  @override
  String get debtReportProblemWrite => 'تعذرت كتابة الملف';

  @override
  String get debtReportProblemUnknown => 'خطأ غير متوقع';

  @override
  String get debtReportShare => 'مشاركة';

  @override
  String get debtReportOpenFolder => 'فتح المجلد';

  @override
  String get debtReportFilesGone =>
      'ملفات التقرير لم تعد على هذا الهاتف. أنشئ التقرير من جديد.';

  @override
  String get debtReportFolderCannotOpen =>
      'لا يوجد تطبيق على هذا الهاتف يفتح المجلد.';

  @override
  String get debtReportFolderPickFailed => 'تعذر فتح نافذة اختيار المجلد.';

  @override
  String get pinReasonDebtReport =>
      'التقرير فيه أسماء الزبائن وهواتفهم وأرصدتهم. أدخل الرمز.';

  @override
  String get auditDebtReportOn => 'تشغيل تقرير الديون اليومي';

  @override
  String get auditDebtReportOff => 'إيقاف تقرير الديون اليومي';

  @override
  String get auditDebtReportFolder => 'تغيير مجلد تقرير الديون';

  @override
  String auditDetailFolder(String name) {
    return 'المجلد: $name';
  }

  @override
  String get debtReportChannelName => 'تقارير الديون';

  @override
  String get debtReportNoticeReady => 'تقرير الديون جاهز';

  @override
  String debtReportNoticeReadyText(int count, String amount) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString مدين، $amount مستحقة',
      many: '$countString مديناً، $amount مستحقة',
      few: '$countString مدينين، $amount مستحقة',
      two: 'مدينان، $amount مستحقة',
      one: 'مدين واحد، $amount مستحقة',
      zero: 'لا يوجد زبون عليه دين',
    );
    return '$_temp0';
  }

  @override
  String get debtReportNoticeFallback => 'حُفظ تقرير الديون في التنزيلات';

  @override
  String debtReportNoticeFallbackText(String location) {
    return 'المجلد المختار غير متاح (أُزيل إذنه، أو بطاقة الذاكرة أو الفلاشة غير موجودة). حُفظ التقرير في $location بدلاً منه. اختر المجلد من جديد في الإعدادات ← الديون ← تقرير الديون اليومي.';
  }

  @override
  String get debtReportNoticeFailed => 'فشل تقرير الديون';

  @override
  String debtReportNoticeFailedText(String reason) {
    return '$reason. افتح الإعدادات ← الديون ← تقرير الديون اليومي لإعادة المحاولة.';
  }

  @override
  String get auditPriceBulkChange => 'تغيير جماعي للأسعار';

  @override
  String get auditPriceBulkUndo => 'التراجع عن تغيير جماعي للأسعار';

  @override
  String get auditBackupCreate => 'إنشاء نسخة احتياطية';

  @override
  String get auditBackupRestore => 'استعادة نسخة احتياطية';

  @override
  String get auditBackupAutoOn => 'تشغيل النسخ الاحتياطي اليومي';

  @override
  String get auditBackupAutoOff => 'إيقاف النسخ الاحتياطي اليومي';

  @override
  String get auditBackupPasswordChange =>
      'تغيير كلمة سر النسخ الاحتياطي اليومي';

  @override
  String auditDetailProducts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
    );
    return '$_temp0';
  }

  @override
  String auditDetailSkipped(String count) {
    return 'تُرك $count كما هو';
  }

  @override
  String auditDetailBackupDate(String date) {
    return 'نسخة $date';
  }

  @override
  String auditDetailInvoices(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get productBarcode => 'الباركود (اختياري)';

  @override
  String get productBarcodeHint =>
      'اكتبه، أو امسحه بالكاميرا، أو استخدم قارئ باركود';

  @override
  String get productBarcodeTaken => 'هذا الباركود موجود على منتج آخر';

  @override
  String get scanBarcodeTitle => 'مسح الباركود';

  @override
  String get scanBarcodeHint => 'وجّه الكاميرا إلى الباركود';

  @override
  String get newProductWithBarcode => 'منتج جديد بهذا الباركود';

  @override
  String barcodeUnknown(String code) {
    return 'لا يوجد منتج بالباركود $code. ما اسمه؟';
  }

  @override
  String get bulkTitle => 'تغيير الأسعار';

  @override
  String get bulkWhich => 'أي المنتجات';

  @override
  String get bulkScopeAll => 'كل المنتجات';

  @override
  String get bulkScopeCurrency => 'المنتجات المسعّرة بعملة واحدة';

  @override
  String get bulkScopeSelected => 'منتجات أختارها';

  @override
  String bulkChosen(String count) {
    return 'تم اختيار $count';
  }

  @override
  String get bulkChooseFirst => 'اختر المنتجات أولاً';

  @override
  String get bulkSelectAllShown => 'تحديد كل المعروض';

  @override
  String get bulkSelectNone => 'إلغاء التحديد';

  @override
  String get bulkRaise => 'رفع';

  @override
  String get bulkLower => 'تخفيض';

  @override
  String get bulkPercentLabel => 'بكم (نسبة مئوية)';

  @override
  String get bulkPercentInvalid =>
      'أدخل نسبة، مثل 10 أو 7.5 (للتخفيض: أقل من 100)';

  @override
  String get bulkRounding => 'تقريب الأسعار الجديدة';

  @override
  String get bulkRoundNone => 'بلا تقريب';

  @override
  String bulkRoundNearest(String step) {
    return 'لأقرب $step';
  }

  @override
  String get bulkRoundingHint =>
      'بأصغر وحدة من عملة كل منتج: لليرة السورية لأقرب 500 ليرة، وللدولار لأقرب 500 سنت (5.00).';

  @override
  String get bulkPreview => 'معاينة';

  @override
  String bulkPreviewCount(String changing, String total) {
    return 'الأسعار التي تتغير: $changing من $total';
  }

  @override
  String bulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'تطبيق على $_temp0';
  }

  @override
  String bulkApplied(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'حُفظت الأسعار الجديدة لـ $_temp0';
  }

  @override
  String get bulkFailed => 'تعذّر تغيير الأسعار. لم يتغير شيء.';

  @override
  String get bulkUndo => 'تراجع';

  @override
  String bulkLast(int n, String percent, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'آخر تغيير: $percent على $_temp0';
  }

  @override
  String bulkUndone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'عادت الأسعار القديمة لـ $_temp0';
  }

  @override
  String bulkUndoneSkipped(int n, String restored, String skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$restored منتج',
      many: '$restored منتجاً',
      few: '$restored منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'عادت الأسعار القديمة لـ $_temp0. تغيّرت بعد ذلك فتُركت كما هي: $skipped';
  }

  @override
  String get pinReasonBulkPrice =>
      'أدخل رمز PIN لتغيير أسعار كثيرة دفعة واحدة.';

  @override
  String get pinReasonBackup =>
      'أدخل رمز PIN للنسخ الاحتياطي أو لتغيير إعداداته.';

  @override
  String get pinReasonBackupPassword =>
      'أدخل رمز PIN لتغيير كلمة سر النسخ الاحتياطي اليومي.';

  @override
  String get pinReasonRestore =>
      'أدخل رمز PIN لاستبدال كل البيانات بالنسخة الاحتياطية.';

  @override
  String get backupSection => 'النسخ الاحتياطي';

  @override
  String get backupTitle => 'النسخ الاحتياطي والاستعادة';

  @override
  String get backupNever => 'لا توجد نسخة احتياطية بعد';

  @override
  String backupLast(String when) {
    return 'آخر نسخة احتياطية: $when';
  }

  @override
  String get backupReminderNever => 'لم يُنسخ هذا المتجر احتياطياً أبداً';

  @override
  String get backupReminderOld => 'لا توجد نسخة احتياطية منذ 7 أيام';

  @override
  String get backupReminderHint =>
      'إذا ضاع الهاتف أو تعطّل أو أُعيد ضبطه ضاع كل ما فيه. اصنع نسخة احتياطية واحفظها خارج الهاتف.';

  @override
  String get backupCreateSection => 'عمل نسخة احتياطية';

  @override
  String get backupCreateHint =>
      'ملف ‎.souqi واحد فيه كل شيء: الفواتير والمنتجات والزبائن والديون وأكواد البطاقات والإعدادات والشعار. الملف كله مشفّر ولا يُفتح إلا بكلمة سر النسخة.';

  @override
  String get backupCreateButton => 'إنشاء نسخة احتياطية';

  @override
  String get backupCreateTitle => 'كلمة سر النسخة الاحتياطية';

  @override
  String get backupCreateIntro =>
      'اختر كلمة سر لهذه النسخة. ستحتاجها لاستعادتها، على هذا الهاتف أو على غيره.';

  @override
  String get backupPasswordLabel => 'كلمة سر النسخة الاحتياطية';

  @override
  String get backupPasswordAgain => 'كلمة السر نفسها مرة أخرى';

  @override
  String backupPasswordMin(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count حرف على الأقل',
      many: '$count حرفاً على الأقل',
      few: '$count أحرف على الأقل',
      two: 'حرفان على الأقل',
      one: 'حرف واحد على الأقل',
    );
    return '$_temp0';
  }

  @override
  String backupPasswordTooShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يجب أن تكون كلمة السر $count حرف على الأقل',
      many: 'يجب أن تكون كلمة السر $count حرفاً على الأقل',
      few: 'يجب أن تكون كلمة السر $count أحرف على الأقل',
      two: 'يجب أن تكون كلمة السر حرفين على الأقل',
      one: 'يجب أن تكون كلمة السر حرفاً واحداً على الأقل',
    );
    return '$_temp0';
  }

  @override
  String get backupPasswordMismatch => 'كلمتا السر غير متطابقتين';

  @override
  String get backupPasswordWarning =>
      'إذا نسيت كلمة السر هذه فلن يمكن استعادة أي شيء من النسخة أبداً، ولا أحد يستطيع استرجاعها. اكتبها واحفظها بعيداً عن الهاتف.';

  @override
  String get backupPasswordShow => 'إظهار كلمة السر';

  @override
  String get backupPasswordHide => 'إخفاء كلمة السر';

  @override
  String get backupPasswordOk => 'متابعة';

  @override
  String get backupWhereTitle => 'أين تُحفظ النسخة الاحتياطية؟';

  @override
  String get backupToShare => 'مشاركة';

  @override
  String get backupToShareHint => 'واتساب، تيليغرام، البريد، Google Drive…';

  @override
  String get backupToPhone => 'حفظ في الهاتف';

  @override
  String get backupToPhoneHint => 'Download/Souqi/Backups';

  @override
  String get backupToFolder => 'مجلد التقرير اليومي';

  @override
  String get backupCreating => 'جارٍ إنشاء النسخة الاحتياطية…';

  @override
  String get backupCreateFailed =>
      'تعذّر إنشاء النسخة الاحتياطية. لم يتغير شيء.';

  @override
  String backupSavedTo(String where) {
    return 'حُفظت النسخة في $where';
  }

  @override
  String get backupSaveFailed => 'تعذّر حفظ ملف النسخة هناك';

  @override
  String get backupStorageDenied => 'الحفظ يحتاج إذن التخزين';

  @override
  String get backupFolderUnavailable =>
      'المجلد غير متاح (أُزيل إذنه، أو البطاقة أو الفلاشة غير موجودة). اختره من جديد، أو احفظ في الهاتف.';

  @override
  String get backupPreparing => 'جارٍ تجهيز كلمة السر…';

  @override
  String get backupKeystoreFailed =>
      'لم تستجب الذاكرة الآمنة في الهاتف. حاول مرة أخرى.';

  @override
  String get restoreSection => 'الاستعادة';

  @override
  String get restoreHint =>
      'تستبدل كل البيانات على هذا الهاتف بملف نسخة احتياطية — من هذا الهاتف أو من غيره. تبقى البيانات الحالية حتى تنجح الاستعادة كاملة.';

  @override
  String get restoreButton => 'استعادة من ملف نسخة احتياطية';

  @override
  String get restoreTitle => 'استعادة هذه النسخة؟';

  @override
  String get restoreChecking => 'جارٍ فحص الملف…';

  @override
  String get restorePickFailed => 'تعذّر فتح الملف';

  @override
  String get restoreNext => 'التالي';

  @override
  String get restoreCorruptTitle => 'ليست نسخة صالحة';

  @override
  String get restoreCorruptText =>
      'هذا الملف ليس نسخة احتياطية من سوقي، أو أنه تالف (انقطع أثناء النسخ مثلاً). لم يتغير شيء.';

  @override
  String get restoreTamperedText =>
      'كلمة السر صحيحة، لكن الملف عُدّل بعد إنشاء النسخة، فلن يُستعاد. لم يتغير شيء.';

  @override
  String get restoreNewerTitle => 'نسخة من إصدار أحدث';

  @override
  String restoreNewerText(String version) {
    return 'صُنعت هذه النسخة بإصدار أحدث من سوقي ($version). حدّث التطبيق على هذا الهاتف أولاً ثم استعدها. لم يتغير شيء.';
  }

  @override
  String get backupWrongPassword =>
      'كلمة السر خاطئة. لم يتغير شيء — حاول مرة أخرى.';

  @override
  String backupInfoDate(String date) {
    return 'صُنعت في $date';
  }

  @override
  String backupInfoApp(String version) {
    return 'إصدار التطبيق $version';
  }

  @override
  String backupInfoInvoices(String count) {
    return 'الفواتير: $count';
  }

  @override
  String backupInfoCustomers(String count) {
    return 'الزبائن: $count';
  }

  @override
  String backupInfoProducts(String count) {
    return 'المنتجات: $count';
  }

  @override
  String backupInfoCodes(String count) {
    return 'أكواد البطاقات: $count';
  }

  @override
  String backupInfoDebts(String count) {
    return 'قيود الديون: $count';
  }

  @override
  String get restoreConfirmTitle => 'استبدال كل البيانات؟';

  @override
  String get restoreConfirmWarning =>
      'كل ما على هذا الهاتف الآن — كل فاتورة ومنتج وزبون ودين وكود بطاقة وإعداد — سيُستبدل بما في النسخة. لا يمكن التراجع عن ذلك.';

  @override
  String get restoreConfirmCheck =>
      'فهمت: ستُستبدل البيانات الحالية على هذا الهاتف';

  @override
  String get restoreConfirmButton => 'استبدال كل البيانات';

  @override
  String get restoreRunning => 'جارٍ الاستعادة… لا تغلق التطبيق.';

  @override
  String get restoreBusy =>
      'يجري الآن إنشاء التقرير أو النسخة اليومية. حاول بعد دقيقة.';

  @override
  String get restoreDoneTitle => 'تمت استعادة النسخة';

  @override
  String get restoreDoneText =>
      'أصبحت بيانات المتجر هي بيانات النسخة، ورمز PIN هو رمز النسخة. على هاتف آخر: اختر مجلد التقرير اليومي من جديد، وعيّن كلمة سر النسخ اليومي من جديد، واختر الطابعة من جديد.';

  @override
  String get restoreFailedTitle => 'لم تنجح الاستعادة';

  @override
  String get restoreFailedText =>
      'بقيت البيانات على هذا الهاتف كما كانت. لم يتغير شيء.';

  @override
  String get backupAutoTitle => 'نسخ احتياطي يومي تلقائي';

  @override
  String get backupAutoIntro =>
      'كل يوم مع التقرير اليومي: ملف نسخة واحد في المجلد نفسه، محمي بكلمة سر خاصة به.';

  @override
  String backupAutoLast(String when) {
    return 'آخر نسخة يومية: $when';
  }

  @override
  String get backupAutoNoKey =>
      'كلمة سر النسخ اليومي غير معيّنة على هذا الهاتف، لذلك لا تُصنع نسخ.';

  @override
  String get backupAutoSetPassword => 'تعيين كلمة سر النسخ اليومي';

  @override
  String get backupAutoChangePassword => 'تغيير كلمة سر النسخ اليومي';

  @override
  String get backupAutoPasswordIntro =>
      'تُعيَّن مرة واحدة وتستخدمها النسخ اليومية دون سؤال. لا يُحفظ إلا مفتاح مشتق منها في الذاكرة الآمنة للهاتف — وليس كلمة السر نفسها.';

  @override
  String get backupAutoPasswordChanged =>
      'تغيّرت كلمة السر. تستخدمها النسخة اليومية القادمة؛ النسخ الأقدم تبقى بكلمة سرها القديمة.';

  @override
  String get backupAutoSharedHint =>
      'الوقت نفسه لتقرير الديون اليومي: تشغيل واحد يصنع الاثنين.';

  @override
  String get backupAutoOnPhoneWarning =>
      'تبقى النسخ على هذا الهاتف وتضيع معه. اختر بطاقة ذاكرة أو فلاشة أو مجلداً سحابياً.';

  @override
  String get backupAutoKeepLabel => 'عدد النسخ اليومية المحفوظة';

  @override
  String get backupAutoKeepHint =>
      'تُحذف النسخ اليومية الأقدم من المجلد. النسخ المصنوعة يدوياً لا تُحذف أبداً.';

  @override
  String get backupNoticeFallback => 'حُفظت النسخة اليومية في التنزيلات';

  @override
  String backupNoticeFallbackText(String location) {
    return 'المجلد المختار غير متاح. حُفظت النسخة في $location بدلاً منه. اختر المجلد من جديد في الإعدادات ← النسخ الاحتياطي والاستعادة.';
  }

  @override
  String get backupNoticeFailed => 'فشلت النسخة الاحتياطية اليومية';

  @override
  String backupNoticeFailedText(String reason) {
    return '$reason. افتح الإعدادات ← النسخ الاحتياطي والاستعادة لعمل نسخة يدوياً.';
  }

  @override
  String get licenseTitle => 'التفعيل';

  @override
  String get licenseStatusLicensed => 'مفعّل';

  @override
  String get licenseStatusTrial => 'نسخة تجريبية';

  @override
  String get licenseStatusUnlicensed => 'غير مفعّل';

  @override
  String licenseShopLine(String shop) {
    return 'مرخّص لـ: $shop';
  }

  @override
  String licenseExpiresLine(String date) {
    return 'صالح حتى $date';
  }

  @override
  String get licenseLifetime => 'ترخيص دائم';

  @override
  String licenseIdLine(String id) {
    return 'رقم الترخيص $id';
  }

  @override
  String get licenseFeaturesLabel => 'يشمل';

  @override
  String get licenseFeatureDebt => 'دفتر الديون';

  @override
  String get licenseFeatureCustomers => 'الزبائن';

  @override
  String get licenseFeatureAccounts => 'البطاقات والتجديد';

  @override
  String get licenseFeatureVouchers => 'مخزون أكواد البطاقات';

  @override
  String get licenseFeatureBarcode => 'الباركود';

  @override
  String get licenseFeatureDiscount => 'الخصومات';

  @override
  String get licenseFeatureMultiCurrency => 'تعدد العملات';

  @override
  String get licenseFeatureDailyReport => 'تقرير الديون اليومي';

  @override
  String get licenseFeatureBackup => 'النسخ الاحتياطي والاستعادة';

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
      other: '$days يوم',
      many: '$days يوماً',
      few: '$days أيام',
      two: 'يومان',
      one: 'يوم واحد',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices فاتورة',
      many: '$invoices فاتورة',
      few: '$invoices فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
    );
    return 'المتبقي من التجربة: $_temp0 أو $_temp1، أيهما ينتهي أولاً. كل الميزات تعمل.';
  }

  @override
  String get licenseReasonTrialDays => 'انتهت فترة التجربة (7 أيام).';

  @override
  String get licenseReasonTrialInvoices => 'استُهلكت فواتير التجربة الثلاثون.';

  @override
  String licenseReasonExpired(String date) {
    return 'انتهى الترخيص بتاريخ $date.';
  }

  @override
  String get licenseReasonWrongDevice =>
      'التفعيل المحفوظ مع هذه البيانات يخص هاتفاً آخر. هذا الهاتف يحتاج إلى رمز تفعيل خاص به.';

  @override
  String get licenseReasonModified =>
      'هذه النسخة من سوقي معدّلة وليست التطبيق الأصلي. ثبّت التطبيق الأصلي لتعود إلى البيع.';

  @override
  String get licenseReasonUnsealed =>
      'هذه النسخة بلا بصمة توقيع بعد (للمطوّر: املأ expectedSigningCertSha256). نسخ التصحيح فقط تعمل بدونها.';

  @override
  String get licenseLockedNote =>
      'البيع والطباعة وتسجيل الديون الجديدة متوقفة. بياناتك محفوظة: الأرشيف وأرصدة الزبائن والنسخ الاحتياطي والتقرير اليومي تبقى تعمل.';

  @override
  String get licenseRequestTitle => 'رمز الطلب';

  @override
  String get licenseRequestHint =>
      'أرسل هذا الرمز إلى المطوّر لتحصل على رمز تفعيل هذا الهاتف.';

  @override
  String get licenseRequestUnavailable =>
      'تعذّر تحديد هوية هذا الهاتف. أغلق التطبيق وافتحه من جديد ثم حاول مرة أخرى.';

  @override
  String licenseRequestMessage(String code) {
    return 'سوقي — طلب تفعيل\nرمز الطلب: $code';
  }

  @override
  String get licenseCopy => 'نسخ';

  @override
  String get licenseCopied => 'تم نسخ رمز الطلب';

  @override
  String get licenseShareFailed =>
      'تعذّر فتح واتساب أو قائمة المشاركة. انسخ الرمز بدلاً من ذلك.';

  @override
  String get licenseEnterTitle => 'رمز التفعيل';

  @override
  String get licenseEnterHint =>
      'الصق الرمز الذي وصلك، أو امسح رمز QR الخاص به. المسافات والشرطات وفواصل الأسطر لا تؤثر.';

  @override
  String get licensePaste => 'لصق';

  @override
  String get licenseScan => 'مسح QR';

  @override
  String get licenseActivate => 'تفعيل';

  @override
  String licenseActivatedFor(String shop) {
    return 'تم التفعيل لـ $shop';
  }

  @override
  String get licenseErrorNotConfigured =>
      'هذه النسخة لا تقبل رموز التفعيل بعد (لا يوجد مفتاح عام).';

  @override
  String get licenseErrorMalformed =>
      'هذا ليس رمز تفعيل كاملاً. الصق الرمز كاملاً.';

  @override
  String get licenseErrorPinReset =>
      'هذا رمز لإعادة تعيين رمز القفل وليس رمز تفعيل. أدخله من «نسيت رمز القفل؟».';

  @override
  String get licenseErrorNewer => 'هذا الرمز يحتاج إلى إصدار أحدث من سوقي.';

  @override
  String get licenseErrorSignature =>
      'هذا الرمز غير صالح. تأكد من نسخه كاملاً.';

  @override
  String get licenseErrorWrongDevice =>
      'هذا الرمز صادر لهاتف آخر. أرسل رمز الطلب الظاهر أعلاه.';

  @override
  String get licenseErrorExpired => 'هذا الرمز منتهي الصلاحية.';

  @override
  String get licenseErrorOlder => 'يوجد على هذا الهاتف تفعيل أحدث.';

  @override
  String get licenseBrowse => 'تصفّح بياناتي (للقراءة فقط)';

  @override
  String get licenseClockWarning =>
      'تاريخ الهاتف رجع إلى الوراء. اضبط التاريخ والوقت الصحيحين. حتى ذلك الحين تُحسب التجربة والترخيص من آخر تاريخ ظهر على هذا الهاتف.';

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
      other: '$days يوم',
      many: '$days يوماً',
      few: '$days أيام',
      two: 'يومان',
      one: 'يوم واحد',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices فاتورة',
      many: '$invoices فاتورة',
      few: '$invoices فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
    );
    return 'نسخة تجريبية — بقي $_temp0 / $_temp1';
  }

  @override
  String get licenseBannerLocked => 'غير مفعّل — البيع متوقف';

  @override
  String get licenseNeededTitle => 'يلزم التفعيل';

  @override
  String get licenseNeededSell => 'البيع متوقف حتى يتم تفعيل سوقي.';

  @override
  String get licenseNeededPrint =>
      'الطباعة والمشاركة متوقفتان حتى يتم تفعيل سوقي.';

  @override
  String get licenseNeededDebt =>
      'تسجيل الديون والدفعات متوقف حتى يتم تفعيل سوقي. الأرصدة تبقى للقراءة.';

  @override
  String get licenseActivatedTitle => 'تم تفعيل سوقي';

  @override
  String get licenseActivatedText => 'شكراً لك. كل ما يشمله ترخيصك يعمل الآن.';

  @override
  String get invoiceTrialLine => 'نسخة تجريبية';

  @override
  String get shopNameFromLicense => 'من التفعيل. لا يمكن تغييره من هنا.';

  @override
  String get auditLicenseActivate => 'تفعيل سوقي';

  @override
  String get recoveryRequestIntro =>
      'أضعت رمز الاسترجاع أيضاً؟ أرسل رمز طلب هذا الهاتف إلى المطوّر وأدخل رمز إعادة التعيين الذي يصلك:';

  @override
  String licenseBannerEnding(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'ينتهي الترخيص خلال $days يوم',
      many: 'ينتهي الترخيص خلال $days يوماً',
      few: 'ينتهي الترخيص خلال $days أيام',
      two: 'ينتهي الترخيص خلال يومين',
      one: 'ينتهي الترخيص خلال يوم واحد',
      zero: 'ينتهي الترخيص اليوم',
    );
    return '$_temp0. اطلب من المطوّر رمز تفعيل جديداً.';
  }

  @override
  String get printerDetecting => 'جارٍ فحص الطابعة…';

  @override
  String printerDetectedProfile(String model) {
    return 'طابعة معروفة ($model): تُستخدم إعداداتها المجرَّبة.';
  }

  @override
  String printerDetectedAnswered(String language) {
    return 'أجابت الطابعة: $language.';
  }

  @override
  String get printerDetectedSilent =>
      'لم تُجب الطابعة، لذلك اعتُمد وضع «إيصالات (ESC/POS)». إذا لم يُطبع شيء فاختر «ملصقات (TSPL)».';

  @override
  String get printerDetectUnreachable =>
      'تعذّر الوصول إلى الطابعة الآن. ستُفحص لغتها عند أول طباعة.';

  @override
  String get printerDetectButton => 'اكتشاف لغة الطابعة تلقائياً';

  @override
  String get diagAdvancedSubtitle =>
      'موضع الطباعة على الورق، وخيارات قلّما تحتاجها طابعة';

  @override
  String get auditBarcodeDedup => 'حذف باركودات مكرّرة (تحديث التطبيق)';

  @override
  String get aboutVersion => 'الإصدار';

  @override
  String get aboutBuildNumber => 'رقم البناء';

  @override
  String get aboutSupportSection => 'الدعم';

  @override
  String get errorLogShare => 'مشاركة سجل الأخطاء';

  @override
  String get errorLogShareHint =>
      'تفاصيل تقنية عن الأخطاء التي حدثت على هذا الهاتف، لإرسالها إلى المطوّر. لا يُرسَل شيء تلقائياً.';

  @override
  String get errorLogNone => 'لا توجد أخطاء مسجَّلة';

  @override
  String errorLogCount(String count) {
    return 'الأخطاء المسجَّلة: $count';
  }

  @override
  String get errorLogShareFailed => 'تعذّر فتح قائمة المشاركة.';

  @override
  String get startupFailedTitle => 'تعذّر على سوقي فتح بياناته';

  @override
  String get startupFailedBody =>
      'بياناتك لم تُحذف: ما زالت على هذا الهاتف. أغلق التطبيق تماماً وافتحه من جديد، أو اضغط «إعادة المحاولة». إذا تكرّر ذلك فأرسل سجل الأخطاء إلى المطوّر.';

  @override
  String get startupFailedNewerData =>
      'هذه البيانات محفوظة بإصدار من سوقي أحدث من الإصدار المثبَّت. ثبّت أحدث إصدار من التطبيق. بياناتك ما زالت على هذا الهاتف.';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get loadErrorMessage =>
      'تعذّر تحميل هذه الصفحة. ارجع وافتحها من جديد. إذا تكرّر ذلك فأرسل سجل الأخطاء من الإعدادات ← حول سوقي.';

  @override
  String get saleSaveFailed =>
      'تعذّر حفظ عملية البيع. لم يُسجَّل شيء والسلة كما هي. حاول من جديد، وإذا تكرّر ذلك فأرسل سجل الأخطاء من الإعدادات ← حول سوقي.';

  @override
  String get saveFailedGeneric => 'تعذّر الحفظ. لم يُسجَّل شيء. حاول من جديد.';

  @override
  String get errorSeeLog => 'التفاصيل في سجل الأخطاء (الإعدادات ← حول سوقي)';

  @override
  String get currencyDecimalsLocked =>
      'لا يمكن تغيير الخانات العشرية: لهذه العملة أسعار أو فواتير أو ديون مسجَّلة، وتغييرها يغيّر قراءة كل تلك المبالغ.';

  @override
  String get retentionConfirmTitle => 'حذف الفواتير القديمة؟';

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
      other: 'ستُحذف الآن $count فاتورة',
      many: 'ستُحذف الآن $count فاتورة',
      few: 'ستُحذف الآن $count فواتير',
      two: 'ستُحذف الآن فاتورتان',
      one: 'ستُحذف الآن فاتورة واحدة',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days يوم',
      many: '$days يوماً',
      few: '$days أيام',
      two: 'يومين',
      one: 'يوم واحد',
    );
    return '$_temp0 أقدم من $_temp1، وستُحذف الفواتير الأقدم كل يوم بعد ذلك. لا يمكن التراجع عن هذا. تبقى المنتجات وترقيم الفواتير وأكواد البطاقات المباعة.';
  }

  @override
  String rateSuspicious(String entered, String current) {
    return '$entered يختلف كثيراً عن السعر الحالي ($current). الفاصلة أو النقطة تُقرأ كفاصلة عشرية: اكتب 13500 وليس 13,500. إذا كان $entered صحيحاً فاضغط «حفظ» مرة أخرى.';
  }

  @override
  String get invoiceVoidMark => 'ملغاة';

  @override
  String get invoiceVoidedOnLabel => 'أُلغيت في';

  @override
  String invoiceVoidedOn(String date) {
    return 'أُلغيت في $date';
  }

  @override
  String get invoiceVoidedSnack => 'تم إلغاء الفاتورة';

  @override
  String get voidInvoice => 'إلغاء الفاتورة';

  @override
  String voidInvoiceTitle(String no) {
    return 'إلغاء الفاتورة $no؟';
  }

  @override
  String get voidReasonQuestion => 'ما سبب الإلغاء؟';

  @override
  String get voidReasonWrongItems => 'أصناف خاطئة';

  @override
  String get voidReasonWrongPrice => 'سعر خاطئ';

  @override
  String get voidReasonCustomerCancelled => 'الزبون ألغى الطلب';

  @override
  String get voidReasonDuplicate => 'فاتورة مكررة';

  @override
  String get voidReasonOther => 'سبب آخر';

  @override
  String voidCodesQuestion(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'أكواد البطاقات المباعة فيها ($countString)',
      many: 'أكواد البطاقات المباعة فيها ($countString)',
      few: 'أكواد البطاقات المباعة فيها ($countString)',
      two: 'كودا البطاقتين المباعتين فيها',
      one: 'كود البطاقة المباعة فيها',
    );
    return '$_temp0';
  }

  @override
  String get voidCodesVoid => 'إلغاء الأكواد';

  @override
  String get voidCodesToStock => 'إعادتها إلى المخزون';

  @override
  String get voidCodesVoidHint =>
      'للبطاقات التي طُبعت أو سُلّمت للزبون: لا تُباع مرة أخرى أبداً.';

  @override
  String get voidCodesToStockHint => 'فقط إذا لم يستلمها الزبون: تعود للبيع.';

  @override
  String get voidConfirmIntro => 'هذا ما سيحدث:';

  @override
  String get voidEffectKept =>
      'تبقى الفاتورة في الأرشيف وعليها علامة «ملغاة»، ولا يُستخدم رقمها مرة أخرى.';

  @override
  String voidEffectDebt(String amount, String customer) {
    return 'يُعكس الدين البالغ $amount في حساب $customer.';
  }

  @override
  String voidEffectCredit(String amount) {
    return 'يُعاد إلى رصيد الزبون الدائن مبلغ $amount الذي استُخدم منه.';
  }

  @override
  String voidEffectCash(String amount) {
    return 'أعِد إلى الزبون $amount.';
  }

  @override
  String voidEffectCodesVoid(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يُلغى $countString كود بطاقة.',
      many: 'يُلغى $countString كود بطاقة.',
      few: 'تُلغى $countString أكواد بطاقات.',
      two: 'يُلغى كودا بطاقتين.',
      one: 'يُلغى كود بطاقة واحد.',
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
      other: 'يعود $countString كود بطاقة إلى المخزون.',
      many: 'يعود $countString كود بطاقة إلى المخزون.',
      few: 'تعود $countString أكواد بطاقات إلى المخزون.',
      two: 'يعود كودا بطاقتين إلى المخزون.',
      one: 'يعود كود بطاقة واحد إلى المخزون.',
    );
    return '$_temp0';
  }

  @override
  String voidEffectRenewal(String account, String date) {
    return 'الحساب $account: يُلغى التجديد ويعود موعد الاستحقاق إلى $date.';
  }

  @override
  String voidEffectRenewalNone(String account) {
    return 'الحساب $account: يُلغى التجديد ويعود بلا موعد استحقاق.';
  }

  @override
  String voidEffectRenewalKept(String account) {
    return 'الحساب $account: يوجد تجديد أحدث ساري المفعول، فتبقى مواعيده كما هي.';
  }

  @override
  String get voidAlready => 'هذه الفاتورة ملغاة مسبقاً.';

  @override
  String get voidHasReturns =>
      'لهذه الفاتورة مرتجعات. أرجِع ما بقي منها بدلاً من إلغائها.';

  @override
  String voidTooOld(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'مضى على هذه الفاتورة أكثر من $daysString يوم',
      many: 'مضى على هذه الفاتورة أكثر من $daysString يوماً',
      few: 'مضى على هذه الفاتورة أكثر من $daysString أيام',
      two: 'مضى على هذه الفاتورة أكثر من يومين',
      one: 'مضى على هذه الفاتورة أكثر من يوم واحد',
    );
    return '$_temp0 ولم يعد إلغاؤها ممكناً. المدة تُحدَّد من الإعدادات ← الأرشيف.';
  }

  @override
  String get pinReasonVoid => 'أدخل الرمز لإلغاء الفاتورة.';

  @override
  String get pinReasonReturn => 'أدخل الرمز لحفظ المرتجع.';

  @override
  String get pinReasonVoidAge =>
      'أدخل الرمز لتغيير مدة السماح بإلغاء الفواتير.';

  @override
  String get pinReasonAdminAccess =>
      'أدخل الرمز لفتح الإعدادات والأرشيف والإحصائيات.';

  @override
  String get settingVoidAge => 'إلغاء الفواتير';

  @override
  String get settingVoidAgeHint =>
      'يمكن إلغاء الفاتورة ما دام عمرها لا يتجاوز هذه المدة. المرتجعات بلا حد.';

  @override
  String get voidAgeNoLimit => 'بلا حد';

  @override
  String get returnTitle => 'مرتجع';

  @override
  String get returnsTitle => 'المرتجعات';

  @override
  String returnNoLabel(String no) {
    return 'مرتجع رقم $no';
  }

  @override
  String returnFromInvoice(String no) {
    return 'من فاتورة $no';
  }

  @override
  String get returnItems => 'إرجاع أصناف';

  @override
  String get returnItemsTitle => 'إرجاع أصناف';

  @override
  String returnItemsHint(String no) {
    return 'فاتورة رقم $no — اضغط على الصنف واكتب الكمية المرتجعة.';
  }

  @override
  String get returnNothingLeft => 'كل ما في هذه الفاتورة أُرجع مسبقاً.';

  @override
  String get returnAll => 'إرجاع الكل';

  @override
  String returnLineLeft(String sold, String left) {
    return 'المباع $sold · يمكن إرجاع $left';
  }

  @override
  String returnLineDone(String sold) {
    return 'المباع $sold · أُرجع بالكامل';
  }

  @override
  String get returnRefundTotal => 'المبلغ المردود';

  @override
  String get returnRefundMethod => 'طريقة الرد';

  @override
  String get refundMethodCash => 'نقداً';

  @override
  String get refundMethodDebt => 'خصم من دين الزبون';

  @override
  String get refundMethodCredit => 'رصيد للزبون';

  @override
  String get refundCashBack => 'يُرد نقداً';

  @override
  String get returnReasonOptional => 'السبب (اختياري)';

  @override
  String get returnConfirmTitle => 'تأكيد المرتجع';

  @override
  String get returnConfirmAction => 'حفظ المرتجع';

  @override
  String get returnChanged =>
      'تغيّرت هذه الفاتورة في هذه الأثناء. راجع الكميات مرة أخرى.';

  @override
  String get returnNotFound => 'هذا المرتجع لم يعد موجوداً.';

  @override
  String get viewReturn => 'مستند المرتجع';

  @override
  String get continueAction => 'متابعة';

  @override
  String deleteInvoiceHasReturns(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يُحذف معها $countString مستند مرتجع خاص بها.',
      many: 'يُحذف معها $countString مستند مرتجع خاصاً بها.',
      few: 'تُحذف معها $countString مستندات مرتجع خاصة بها.',
      two: 'يُحذف معها مستندا المرتجع الخاصان بها.',
      one: 'يُحذف معها مستند المرتجع الخاص بها.',
    );
    return '$_temp0';
  }

  @override
  String get archiveStatusAll => 'الكل';

  @override
  String get archiveStatusVoided => 'الملغاة';

  @override
  String get archiveHasReturns => 'لها مرتجع';

  @override
  String get archiveNoReturns => 'لا مرتجعات في هذه الفترة.';

  @override
  String archiveReturnsCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count مرتجع',
      many: '$count مرتجعاً',
      few: '$count مرتجعات',
      two: 'مرتجعان',
      one: 'مرتجع واحد',
    );
    return '$_temp0 · رُدّ $total';
  }

  @override
  String get statsNetSales => 'صافي المبيعات';

  @override
  String get statsSalesBeforeReturns => 'المبيعات قبل المرتجعات';

  @override
  String statsReturnsCount(String count) {
    return 'المرتجعات ($count)';
  }

  @override
  String get auditInvoiceVoid => 'إلغاء فاتورة';

  @override
  String get auditInvoiceReturn => 'حفظ مرتجع';

  @override
  String get auditVoidAgeLimit => 'تغيير مدة السماح بإلغاء الفواتير';

  @override
  String get auditAdminLockOn =>
      'تفعيل الرمز لفتح الإعدادات والأرشيف والإحصائيات';

  @override
  String get auditAdminLockOff =>
      'إيقاف الرمز لفتح الإعدادات والأرشيف والإحصائيات';

  @override
  String get adminRequirePinTitle => 'رمز لفتح الإعدادات والأرشيف والإحصائيات';

  @override
  String get adminRequirePinSubtitle =>
      'يُطلب الرمز قبل فتح هذه الشاشات الثلاث. البيع لا يطلبه أبداً.';

  @override
  String get adminLockedMessage => 'هذه الشاشة محمية بالرمز.';

  @override
  String get paymentQrSection => 'رمز الدفع';

  @override
  String get paymentQrSwitch => 'طباعة رمز الدفع';

  @override
  String get paymentQrSwitchHint =>
      'رمز QR يمسحه الزبون ليرسل لك المال: رمز البنك أو المحفظة أو تطبيق الدفع.';

  @override
  String get paymentQrReplace => 'استبدال';

  @override
  String get paymentQrRemove => 'إزالة';

  @override
  String get paymentQrFromText =>
      'تمت قراءته من الصورة: يُطبع رمزاً نظيفاً وواضحاً';

  @override
  String get paymentQrFromImage => 'الصورة كما هي: قد لا تُقرأ';

  @override
  String get paymentQrTooDense =>
      'هذا الرمز يحمل نصاً طويلاً: مربعاته تخرج صغيرة جداً على هذا الورق وقد لا يُقرأ.';

  @override
  String get paymentQrSourceTitle => 'أين رمز QR؟';

  @override
  String get paymentQrSourceGallery => 'معرض الصور';

  @override
  String get paymentQrSourceFile => 'الملفات';

  @override
  String get paymentQrSourceCamera => 'التقاط صورة';

  @override
  String get paymentQrConfirmTitle => 'استخدام رمز الدفع هذا؟';

  @override
  String get paymentQrConfirmHint => 'هكذا سيُطبع. يحتوي الرمز على:';

  @override
  String get paymentQrUse => 'استخدام هذا الرمز';

  @override
  String get paymentQrNotReadTitle => 'تعذّرت قراءة رمز QR';

  @override
  String get paymentQrNotReadBody =>
      'تعذّرت قراءة رمز QR من هذه الصورة. جرّب صورة أوضح فيها الرمز كاملاً، أو استخدم الصورة كما هي.';

  @override
  String get paymentQrUseImage => 'استخدام الصورة كما هي';

  @override
  String get paymentQrUseImageWarning =>
      'ستُطبع بالأبيض والأسود فقط وقد لا تُقرأ. جرّبها بالهاتف قبل الاعتماد عليها.';

  @override
  String get paymentQrChooseAnother => 'اختيار صورة أخرى';

  @override
  String get paymentQrNotAnImage => 'هذا الملف ليس صورة.';

  @override
  String get paymentQrPickError => 'تعذّر فتح الصورة.';

  @override
  String get paymentQrCaptionLabel => 'السطر فوق الرمز';

  @override
  String get paymentQrNoteLabel => 'السطر تحت الرمز';

  @override
  String get paymentQrNoteHint => 'مثلاً اسم البنك أو صاحب الحساب';

  @override
  String get paymentQrDefaultCaption => 'امسح للدفع';

  @override
  String get paymentQrTextNone => 'لا شيء';

  @override
  String get paymentQrWhenLabel => 'متى يظهر';

  @override
  String get paymentQrWhenAlways => 'على كل فاتورة';

  @override
  String get paymentQrWhenUnpaid => 'فقط عند وجود مبلغ متبقٍّ (آجل / جزئي)';

  @override
  String get paymentQrOnReceipts => 'وعلى سندات القبض أيضاً';

  @override
  String get paymentQrOnStatements => 'وعلى كشوف الحساب أيضاً';

  @override
  String get pinReasonPaymentQr => 'تغيير رمز الدفع';

  @override
  String get paymentQrImageKind => 'صورة';

  @override
  String get auditPaymentQrSet => 'تعيين رمز الدفع';

  @override
  String get auditPaymentQrRemove => 'إزالة رمز الدفع';

  @override
  String get auditPaymentQrOn => 'تشغيل رمز الدفع';

  @override
  String get auditPaymentQrOff => 'إيقاف رمز الدفع';

  @override
  String get auditPaymentQrText => 'تغيير نص رمز الدفع';

  @override
  String get contactsSection => 'أرقام التواصل';

  @override
  String get contactsSwitch => 'طباعة أرقام التواصل';

  @override
  String get contactsHint => 'حتى 3 أسماء مع رقم هاتف، كل واحد في سطر.';

  @override
  String get contactsEmpty => 'لا توجد أرقام بعد.';

  @override
  String get contactsAdd => 'إضافة رقم';

  @override
  String get contactsMax => '3 أرقام كحد أقصى.';

  @override
  String get contactsPositionLabel => 'مكان الطباعة';

  @override
  String get contactsPositionHeader => 'تحت الترويسة';

  @override
  String get contactsPositionFooter => 'فوق التذييل';

  @override
  String get contactMoveUp => 'نقل للأعلى';

  @override
  String get contactMoveDown => 'نقل للأسفل';

  @override
  String get contactAddTitle => 'إضافة رقم تواصل';

  @override
  String get contactEditTitle => 'تعديل رقم التواصل';

  @override
  String get contactNameLabel => 'الاسم (اختياري)';

  @override
  String get contactPhoneLabel => 'رقم الهاتف';

  @override
  String get contactPhoneInvalid => 'أدخل رقم هاتف';

  @override
  String get pendingItemInSale => 'صنف جديد في هذه الفاتورة';

  @override
  String productNameTaken(String name) {
    return 'يوجد منتج بهذا الاسم: «$name»';
  }

  @override
  String get mergeDuplicatesTitle => 'دمج المكررات';

  @override
  String get mergeDuplicatesHint =>
      'منتجات أسماؤها واحدة إذا تجاهلنا اختلاف الكتابة (أ/ا، ة/ه، ى/ي، «ال» في أول الكلمة؛ ş/s، ç/c، ğ/g، ı/i، ö/o، ü/u). اختر في كل مجموعة المنتج الذي يبقى: يأخذ باركود الباقين ورمزهم ونجمتهم وباقات الزبائن، وتُعطَّل البقية. الفواتير السابقة تبقى كما هي تماماً.';

  @override
  String get mergeDuplicatesEmpty => 'لا توجد منتجات مكررة.';

  @override
  String get mergeKeep => 'يبقى';

  @override
  String get mergeAction => 'دمج';

  @override
  String mergeTimesSold(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'بيع $count مرة',
      many: 'بيع $count مرة',
      few: 'بيع $count مرات',
      two: 'بيع مرتين',
      one: 'بيع مرة واحدة',
      zero: 'لم يُبع بعد',
    );
    return '$_temp0';
  }

  @override
  String mergeConfirmTitle(String name) {
    return 'الدمج في «$name»؟';
  }

  @override
  String mergeConfirmMessage(String name) {
    return 'تُعطَّل بقية منتجات هذه المجموعة، وينتقل باركودها ورمزها ونجمتها وباقات الزبائن إلى «$name» إن لم يكن له مثلها. لا تتغير الفواتير السابقة.';
  }

  @override
  String mergeDone(String name) {
    return 'تم الدمج في «$name»';
  }

  @override
  String mergeBlockedStock(int n, String name, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count بطاقة',
      many: '$count بطاقة',
      few: '$count بطاقات',
      two: 'بطاقتان',
      one: 'بطاقة واحدة',
    );
    return 'ما زال لدى «$name» $_temp0 في المخزون. أبقِه هو، أو بِع بطاقاته أولاً. لم يُدمج شيء.';
  }

  @override
  String get mergeFailed => 'تعذّر دمج المنتجات. لم يتغير شيء.';

  @override
  String get pinReasonMergeProducts => 'أدخل رمز PIN لدمج المنتجات المكررة.';

  @override
  String get auditProductMerge => 'دمج منتجات مكررة';

  @override
  String get scanBarcodeFrameHint =>
      'ضع الباركود داخل الإطار وثبّت الهاتف. المس الصورة لضبط التركيز، وشغّل الضوء إن كان المكان مظلماً.';

  @override
  String get scanTorchOn => 'تشغيل الضوء';

  @override
  String get scanTorchOff => 'إطفاء الضوء';

  @override
  String get barcodeUnknownTitle => 'باركود غير معروف';

  @override
  String get barcodeUnknownHint =>
      'لا يوجد منتج بهذا الباركود بعد. قارنه بالأرقام المطبوعة تحت الخطوط، ثم اكتب اسم المنتج الجديد أو اربط الباركود بمنتج موجود.';

  @override
  String get barcodeNewProductName => 'اسم المنتج الجديد';

  @override
  String get barcodeLinkExisting => 'ربطه بمنتج موجود';

  @override
  String get barcodeNewProduct => 'منتج جديد';

  @override
  String get barcodeLinkPickTitle => 'أي منتج يحمل هذا الباركود؟';

  @override
  String get barcodeReplaceTitle => 'استبدال الباركود؟';

  @override
  String barcodeReplaceMessage(String name, String oldCode, String newCode) {
    return '«$name» له الباركود $oldCode. للمنتج باركود واحد فقط، فلا يمكن الاحتفاظ بالاثنين.\n\nهل تستبدله بـ $newCode؟';
  }

  @override
  String get barcodeReplace => 'استبدال';

  @override
  String barcodeBelongsTo(String code, String name) {
    return 'الباركود $code مسجّل على «$name».';
  }

  @override
  String get productPickerHint => 'ابحث بالاسم أو الرمز';

  @override
  String get productPickerEmpty => 'لا يوجد منتج مطابق';

  @override
  String get productPickerNoBarcode => 'بلا باركود بعد';

  @override
  String productPickerBarcode(String code) {
    return 'الباركود: $code';
  }

  @override
  String get newItemSavedWithBarcode => 'سيُحفظ منتجاً بهذا الباركود';

  @override
  String get printerBusyRetrying =>
      'الطابعة مشغولة بجهاز آخر — جارٍ إعادة المحاولة…';

  @override
  String get printCancelled => 'أُلغيت الطباعة.';

  @override
  String get keepPrinterConnectedLabel => 'إبقاء الطابعة متصلة (هاتف واحد فقط)';

  @override
  String get keepPrinterConnectedHint =>
      'يوفّر نحو ثانية في كل طباعة. اتركه مطفأً إن كان أكثر من هاتف يطبع على هذه الطابعة: ما دام هاتف متصلاً بها لا تستطيع الهواتف الأخرى الطباعة.';

  @override
  String get licenseFeaturePriceLevels => 'مستويات الأسعار (جملة)';

  @override
  String get licenseFeaturePackages => 'التعبئة (كرتونة، شدّة…)';

  @override
  String get licenseFeatureA4 => 'مستندات A4';

  @override
  String get shopTypeWholesale => 'جملة';

  @override
  String get wholesaleSection => 'الجملة';

  @override
  String get wholesaleSwitchPriceLevels => 'مستويات الأسعار';

  @override
  String get wholesaleSwitchPriceLevelsHint =>
      'مفرق، جملة، موزع: سعر لكل مستوى، ومستوى افتراضي لكل زبون، وأسعار خاصة.';

  @override
  String get wholesaleSwitchPackages => 'التعبئة';

  @override
  String get wholesaleSwitchPackagesHint =>
      'البيع بالكرتونة أو الشدّة إلى جانب القطعة، ولكل عبوة باركودها وسعرها.';

  @override
  String get wholesaleSwitchA4 => 'مستندات A4';

  @override
  String get wholesaleSwitchA4Hint =>
      'الفواتير والمرتجعات والإيصالات وكشوف الحساب على ورق A4 (PDF).';

  @override
  String get wholesaleLevelsSettings => 'إعدادات مستويات الأسعار';

  @override
  String get customerLevelLabel => 'مستوى السعر';

  @override
  String customerLevelNotInUse(String name) {
    return '$name (غير مستخدم)';
  }

  @override
  String customerLevelLine(String name) {
    return 'مستوى السعر: $name';
  }

  @override
  String get customerAddressLabel => 'العنوان';

  @override
  String get customerAddressHint => 'يُطبع على مستندات A4';

  @override
  String get specialPricesTitle => 'أسعار خاصة';

  @override
  String get specialPricesNone => 'لا توجد أسعار خاصة';

  @override
  String specialPricesCount(String count) {
    return 'منتجات لها سعر خاص: $count';
  }

  @override
  String specialPricesPrecedence(String retail) {
    return 'السعر الخاص أولاً، ثم مستوى سعر الزبون، ثم $retail.';
  }

  @override
  String get specialPricesEmpty =>
      'لا توجد أسعار خاصة لهذا الزبون. أضف سعراً لمنتج يشتريه بسعر متفق عليه.';

  @override
  String get specialPriceAdd => 'إضافة سعر خاص';

  @override
  String get specialPricePickProduct => 'اختر منتجاً';

  @override
  String get specialPriceDialogTitle => 'سعر خاص';

  @override
  String get specialPriceUnitLabel => 'الوحدة أو العبوة';

  @override
  String get specialPriceBaseUnit => 'الوحدة الأساسية';

  @override
  String get specialPriceRemove => 'إزالة السعر الخاص';

  @override
  String specialPriceRemoveMessage(String name) {
    return 'إزالة السعر الخاص لـ «$name» لهذا الزبون؟ يعود إلى سعر مستواه.';
  }

  @override
  String get specialPricePinReason => 'تعديل الأسعار الخاصة لزبون';

  @override
  String get specialPriceAuditSet => 'تحديد سعر خاص';

  @override
  String get specialPriceAuditRemove => 'إزالة سعر خاص';

  @override
  String get a4InvoiceTitle => 'فاتورة';

  @override
  String get a4ColNo => 'م';

  @override
  String get a4ColItem => 'الصنف';

  @override
  String get a4ColUnit => 'الوحدة';

  @override
  String get a4ColQty => 'الكمية';

  @override
  String get a4ColUnitPrice => 'سعر الوحدة';

  @override
  String get a4ColTotal => 'الإجمالي';

  @override
  String get a4ColRefund => 'المردود';

  @override
  String get a4ColDescription => 'البيان';

  @override
  String get a4AddressLabel => 'العنوان';

  @override
  String get a4PriceLevelLabel => 'مستوى السعر';

  @override
  String get a4PeriodLabel => 'الفترة';

  @override
  String get a4PrintedOnLabel => 'تاريخ الطباعة';

  @override
  String get a4CardCodesTitle => 'رموز البطاقات';

  @override
  String get a4ReceivedBy => 'المستلم';

  @override
  String get a4Seller => 'البائع';

  @override
  String get a4Print => 'طباعة (A4)';

  @override
  String get a4PrintUnavailable =>
      'لا توجد خدمة طباعة على هذا الهاتف. شارك ملف PDF أو احفظه.';

  @override
  String get a4OutputNotice =>
      'يصدر كصفحة A4 (ملف PDF): أي طابعة واي فاي أو USB عبر نافذة الطباعة في الهاتف. في الأسفل المحتوى نفسه بشكل إيصال.';

  @override
  String get a4SectionTitle => 'صيغة المستندات';

  @override
  String get a4SectionHint =>
      'حراري: طابعة الإيصالات وصورة الفاتورة كما هي دائماً. A4: صفحة PDF لأي طابعة واي فاي أو USB عبر نافذة الطباعة في الهاتف.';

  @override
  String get docFormatThermal => 'حراري';

  @override
  String get docFormatA4 => 'A4';

  @override
  String get docKindInvoice => 'الفواتير';

  @override
  String get docKindReturn => 'المرتجعات';

  @override
  String get docKindReceipt => 'سندات القبض';

  @override
  String get docKindStatement => 'كشوف الحساب';

  @override
  String get a4NotesSettingLabel => 'ملاحظات على فواتير A4';

  @override
  String get a4NotesSettingHint =>
      'تُطبع تحت الإجمالي في كل فاتورة A4: الشروط، بيانات الحساب البنكي، سياسة الإرجاع.';

  @override
  String get a4SignatureLinesLabel => 'خانات التوقيع';

  @override
  String get a4SignatureLinesHint => '«المستلم» و«البائع» في نهاية مستندات A4';

  @override
  String get a4SamplePrint => 'طباعة نموذج A4';

  @override
  String get showPriceLevelLabel => 'إظهار مستوى السعر';

  @override
  String newItemAlsoRetail(String level, String retail) {
    return 'السعر لمستوى «$level». اجعله سعر «$retail» أيضاً';
  }

  @override
  String get salePriceLevel => 'مستوى السعر';

  @override
  String get cartManualPrice => 'سعر يدوي';

  @override
  String get cartSpecialPrice => 'سعر خاص';

  @override
  String get invoicePriceLevelLabel => 'مستوى السعر';

  @override
  String get priceLevelsTitle => 'مستويات الأسعار';

  @override
  String priceLevelsIntro(String retail) {
    return 'يمكن أن يكون للمنتج سعر في كل مستوى. $retail هو السعر الموجود لكل منتج؛ والمنتج الذي ليس له سعر في مستوى آخر يُباع بسعر $retail، أو بقاعدة ذلك المستوى.';
  }

  @override
  String get priceLevelEditTitle => 'مستوى السعر';

  @override
  String get priceLevelNameAr => 'الاسم بالعربية';

  @override
  String get priceLevelNameEn => 'الاسم بالإنجليزية';

  @override
  String get priceLevelAlwaysOn => 'مفعّل دائماً: السعر الموجود لكل منتج';

  @override
  String get priceLevelRuleLabel =>
      'المنتج الذي ليس له سعر في هذا المستوى يُباع بـ';

  @override
  String priceLevelRuleSame(String retail) {
    return 'سعر $retail';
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
  String get priceLevelRulePercent => 'النسبة المئوية';

  @override
  String priceLevelRuleSummary(String rule) {
    return 'بلا سعر خاص: $rule';
  }

  @override
  String get priceLevelPinReason => 'أدخل رمز PIN لتعديل مستويات الأسعار.';

  @override
  String get priceLevelAuditChange => 'تعديل مستوى سعر';

  @override
  String get priceLevelRoundingLabel => 'تقريب الأسعار المحسوبة';

  @override
  String get priceLevelRoundingHint =>
      'للأسعار التي يحسبها التطبيق نفسه: قاعدة مستوى السعر، وسعر العبوة المحسوب من سعر الوحدة × الكمية.';

  @override
  String get priceLevelPricesTitle => 'الأسعار حسب المستوى';

  @override
  String priceLevelPriceLabel(String level) {
    return 'سعر $level';
  }

  @override
  String priceLevelEmptyFallback(String price) {
    return 'فارغ = $price';
  }

  @override
  String get packagesTitle => 'التعبئة';

  @override
  String get packagesHint =>
      'بيع المنتج نفسه بالكرتونة أو الشدّة أو العلبة — ولكل عبوة باركودها وسعرها.';

  @override
  String get packageAdd => 'إضافة عبوة';

  @override
  String get packageEditTitle => 'عبوة';

  @override
  String get packageNeedsUnit =>
      'اختر وحدة المنتج أولاً: بها تُعدّ محتويات العبوة.';

  @override
  String packageLimitReached(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'للمنتج $count عبوة على الأكثر',
      many: 'للمنتج $count عبوة على الأكثر',
      few: 'للمنتج $count عبوات على الأكثر',
      two: 'للمنتج عبوتان على الأكثر',
      one: 'للمنتج عبوة واحدة على الأكثر',
    );
    return '$_temp0';
  }

  @override
  String get packageUnitLabel => 'العبوة (وحدة: كرتونة، شدّة، علبة)';

  @override
  String get packageUnitNew => 'وحدة جديدة';

  @override
  String get packageUnitTaken => 'لهذا المنتج عبوة بهذه الوحدة';

  @override
  String get packageUnitIsBase => 'إحدى العبوات أدناه مسمّاة بهذه الوحدة';

  @override
  String packageFactorLabel(String unit) {
    return 'كم $unit في الواحدة';
  }

  @override
  String get packageFactorInvalid =>
      'أدخل كمية أكبر من صفر (3 خانات عشرية على الأكثر)';

  @override
  String get packageBarcodeLabel => 'باركود العبوة (اختياري)';

  @override
  String packageBarcodeTaken(String owner) {
    return 'هذا الباركود للمنتج «$owner»';
  }

  @override
  String get packageBarcodeSameProduct =>
      'هذا الباركود موجود على المنتج نفسه أو على عبوة أخرى له';

  @override
  String get packagePriceTitle => 'سعر العبوة';

  @override
  String get packagePriceComputed => 'سعر الوحدة × الكمية';

  @override
  String get packagePriceOwn => 'سعر خاص بها';

  @override
  String get packageRoundPrice => 'تقريب السعر المحسوب';

  @override
  String packageRoundNoStep(String code) {
    return 'لم يُحدَّد تقريب للعملة $code (العملات ← تعديل العملة)';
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
    return '$example، السعر $price';
  }

  @override
  String get packageMoveUp => 'تحريك للأعلى';

  @override
  String get packageMoveDown => 'تحريك للأسفل';

  @override
  String get packageRemove => 'حذف العبوة';

  @override
  String get bulkLevelTitle => 'أي سعر';

  @override
  String get bulkLevelHintRetailPackages =>
      'يغيّر أيضاً الأسعار المحددة للعبوات. العبوة المسعّرة بسعر الوحدة × الكمية تتبع منتجها.';

  @override
  String bulkLevelHintOther(String level, String retail) {
    return 'يغيّر فقط الأسعار المحددة لمستوى $level. المنتج الذي ليس له سعر $level يتبع سعر $retail.';
  }

  @override
  String bulkLevelApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count سعر',
      many: '$count سعراً',
      few: '$count أسعار',
      two: 'سعرين',
      one: 'سعر واحد',
    );
    return 'تطبيق على $_temp0';
  }

  @override
  String bulkLevelApplied(String count) {
    return 'حُفظت الأسعار الجديدة: $count';
  }

  @override
  String bulkLevelLast(String level) {
    return 'مستوى السعر: $level';
  }

  @override
  String get packagesRemoveTitle => 'حذف العبوات؟';

  @override
  String packagesRemoveBody(String count) {
    return 'لهذا المنتج عبوات (العدد: $count). البطاقة / الخدمة تُباع دون عبوات: حفظه كذلك يحذفها مع باركوداتها وأسعارها.';
  }

  @override
  String get packagesRemoveConfirm => 'احذف واحفظ';

  @override
  String get docTitleThermalDefault => 'إيصال معلومات';

  @override
  String get docTitleA4Default => 'مستند بيع';

  @override
  String get legalFooterDefault => 'إيصال معلومات — ليست له قيمة ضريبية';

  @override
  String get taxNameDefault => 'الضريبة';

  @override
  String get legalTaxOfficeLabel => 'الدائرة الضريبية';

  @override
  String get legalTaxNumberLabel => 'الرقم الضريبي';

  @override
  String get legalTaxNumberField => 'الرقم الضريبي';

  @override
  String get legalMersisLabel => 'رقم MERSİS';

  @override
  String get legalTradeRegistryLabel => 'رقم السجل التجاري';

  @override
  String get legalAddressLabel => 'العنوان';

  @override
  String percentValue(String value) {
    return '$value%';
  }

  @override
  String taxBaseLine(String rate) {
    return 'الخاضع للضريبة $rate';
  }

  @override
  String taxAmountLine(String name, String rate) {
    return '$name $rate';
  }

  @override
  String taxTotalLine(String name) {
    return 'إجمالي $name';
  }

  @override
  String get legalSettingsTitle => 'البيانات القانونية والضريبة';

  @override
  String get legalSettingsSubtitle =>
      'عناوين المستندات، التذييل القانوني، البيانات الضريبية، الضريبة';

  @override
  String get legalNotOfficialNote =>
      'مستندات Souqi ليست مستندات ضريبية رسمية؛ راجع محاسبك.';

  @override
  String get legalTextsLanguage => 'نصوص الفواتير باللغة';

  @override
  String get legalTextsLanguageHint =>
      'كل نص أدناه يُحفظ على حدة لكل لغة فاتورة.';

  @override
  String get legalTitlesSection => 'عنوان المستند';

  @override
  String get legalTitleThermal => 'الإيصال الحراري';

  @override
  String get legalTitleA4 => 'مستند A4';

  @override
  String get legalTitlesHint =>
      'Souqi لا يصدر فواتير رسمية (e-Fatura / e-Arşiv). اختر عنواناً لا يوحي بذلك.';

  @override
  String get legalFooterSection => 'التذييل القانوني';

  @override
  String get legalFooterSwitch => 'طباعة سطر التذييل القانوني';

  @override
  String get legalFooterSwitchHint =>
      'على الفواتير ومستندات المرتجع. مفعَّل افتراضياً للفواتير التركية.';

  @override
  String get legalFooterText => 'نص التذييل';

  @override
  String get legalFooterPinReason => 'تغيير التذييل القانوني';

  @override
  String get legalIdentitySection => 'بيانات المنشأة';

  @override
  String get legalIdentityHint =>
      'كلها اختيارية. ما تملؤه يُطبع تحت اسم المحل.';

  @override
  String get legalTextNone => 'لا يُطبع';

  @override
  String get legalTextEmptyHint => 'اتركه فارغاً كي لا يُطبع شيء.';

  @override
  String get faturaWarningTitle => 'ليست فاتورة رسمية';

  @override
  String get faturaWarningMessage =>
      'Souqi لا يصدر مستندات e-Fatura أو e-Arşiv رسمية. الورقة المعنونة «Fatura» من هذا التطبيق ليست فاتورة رسمية. راجع محاسبك قبل استخدام هذا العنوان.';

  @override
  String get faturaWarningOk => 'فهمت';

  @override
  String get auditLegalFooterChange => 'تغيير التذييل القانوني';

  @override
  String get taxSection => 'الضريبة';

  @override
  String get taxSwitch => 'إظهار الضريبة على الفواتير';

  @override
  String get taxSwitchHint =>
      'تُظهر كل فاتورة المبلغ الخاضع للضريبة والضريبة لكل نسبة. عند الإيقاف تُطبع الفواتير كما كانت.';

  @override
  String get taxNameLabel => 'اسم الضريبة على الأوراق';

  @override
  String get taxPricesInclude => 'الأسعار تشمل الضريبة';

  @override
  String get taxPricesIncludeOn => 'السعر الذي تُدخله هو ما يدفعه الزبون.';

  @override
  String get taxPricesIncludeOff => 'تُضاف الضريبة فوق أسعارك.';

  @override
  String get taxDefaultRate => 'النسبة الافتراضية';

  @override
  String get taxDefaultRateHint =>
      'للمنتجات التي ليس لها نسبة خاصة. تُحدَّد نسبة المنتج من صفحته.';

  @override
  String get taxRatesLabel => 'النِّسب';

  @override
  String get taxRatesHint => 'النِّسب التي يمكن إعطاؤها للمنتج.';

  @override
  String get taxAddRate => 'إضافة نسبة';

  @override
  String get taxRateFieldLabel => 'النسبة';

  @override
  String get taxRateInvalid => 'أدخل نسبة بين 0 و100';

  @override
  String get productTaxRateLabel => 'نسبة الضريبة';

  @override
  String productTaxRateDefault(String rate) {
    return 'الافتراضية ($rate)';
  }

  @override
  String get productTaxRateHintIncluded => 'السعر يشمل هذه الضريبة.';

  @override
  String get productTaxRateHintExcluded => 'تُضاف هذه الضريبة إلى السعر.';

  @override
  String statsSalesExTax(String name) {
    return 'صافي المبيعات بدون $name';
  }

  @override
  String statsTaxTotal(String name) {
    return '$name ضمن المبيعات';
  }

  @override
  String get regionTitle => 'المنطقة';

  @override
  String get regionSubtitle => 'البلد، صيغة الأرقام والتاريخ، أول أيام الأسبوع';

  @override
  String get regionCountryLabel => 'البلد';

  @override
  String get regionPresetNote =>
      'اختيار البلد يملأ القيم الافتراضية فقط. يمكنك تغيير أي منها في أي وقت.';

  @override
  String get countrySyria => 'سوريا';

  @override
  String get countryTurkey => 'تركيا';

  @override
  String get countryOther => 'بلد آخر';

  @override
  String regionApplyTitle(String country) {
    return 'استخدام الإعدادات الافتراضية لبلد $country؟';
  }

  @override
  String get regionApplyMessage =>
      'تُضبط لغة التطبيق ولغة الفاتورة وصيغة التاريخ وأول أيام الأسبوع ورمز الهاتف الدولي على المعتاد في هذا البلد. العملة الأساسية لا تتغير إلا إذا لم يكن في المحل منتجات أو مبيعات أو ديون بعد.\n\nلا يتغير شيء مما حفظته، ويمكنك تغيير كل إعداد بعد ذلك.';

  @override
  String get regionApplyButton => 'استخدام الافتراضية';

  @override
  String regionCurrencyKept(String code) {
    return 'العملة الأساسية بقيت $code: لا يمكن تغييرها بعد وجود منتجات أو مبيعات أو ديون.';
  }

  @override
  String get regionFormatsSection => 'الأرقام والتواريخ';

  @override
  String get regionNumberFormat => 'صيغة الأرقام';

  @override
  String get regionNumberFormatHint =>
      '«تلقائي» يتبع اللغة: لغة التطبيق على الشاشات ولغة الفاتورة على الأوراق. عند الكتابة تُفهم الصيغتان 1.250,50 و 1250.50.';

  @override
  String get regionDateFormat => 'صيغة التاريخ';

  @override
  String get regionWeekStart => 'أول أيام الأسبوع';

  @override
  String get regionWeekStartHint =>
      'يُستخدم في «هذا الأسبوع» في الأرشيف والإحصائيات.';

  @override
  String regionAutomatic(String sample) {
    return 'تلقائي ($sample)';
  }

  @override
  String get debugExportTranslations => 'تصدير الترجمات';

  @override
  String debugExportTranslationsHint(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count نص في ملف CSV واحد: المفتاح، العربية، الإنجليزية، التركية',
      many:
          '$count نصاً في ملف CSV واحد: المفتاح، العربية، الإنجليزية، التركية',
      few: '$count نصوص في ملف CSV واحد: المفتاح، العربية، الإنجليزية، التركية',
      two: 'نصّان في ملف CSV واحد: المفتاح، العربية، الإنجليزية، التركية',
      one: 'نص واحد في ملف CSV واحد: المفتاح، العربية، الإنجليزية، التركية',
    );
    return '$_temp0';
  }

  @override
  String get debugExportTranslationsFailed => 'تعذّر تصدير الترجمات';

  @override
  String get licenseFeatureProfit => 'الأرباح والمصاريف';

  @override
  String get licenseFeatureDailySummary => 'الملخص اليومي';

  @override
  String get auditCostBulkChange => 'تغيير جماعي للتكاليف';

  @override
  String get auditCostBulkUndo => 'التراجع عن تغيير جماعي للتكاليف';

  @override
  String get auditExpenseEdit => 'تعديل مصروف';

  @override
  String get auditExpenseDelete => 'حذف مصروف';

  @override
  String get auditArchiveYear => 'أرشفة فواتير قديمة';

  @override
  String get auditDailySummaryOn => 'تشغيل الملخص اليومي';

  @override
  String get auditDailySummaryOff => 'إيقاف الملخص اليومي';

  @override
  String auditDetailWas(String amount) {
    return 'كان $amount';
  }

  @override
  String get expenseCategoryRent => 'الإيجار';

  @override
  String get expenseCategoryElectricity => 'الكهرباء';

  @override
  String get expenseCategorySalaries => 'الرواتب';

  @override
  String get expenseCategoryTransport => 'النقل';

  @override
  String get expenseCategoryOther => 'أخرى';

  @override
  String get profitTitle => 'الأرباح';

  @override
  String get profitOpenReport => 'تقرير الأرباح';

  @override
  String get profitSectionOverview => 'نظرة عامة';

  @override
  String get profitSectionProducts => 'المنتجات';

  @override
  String get profitSectionCustomers => 'الزبائن';

  @override
  String get profitSectionBelowCost => 'بيع بأقل من التكلفة';

  @override
  String get profitNetSales => 'صافي المبيعات';

  @override
  String get profitNetSalesHint => 'بعد الحسومات والمرتجعات، بدون الضريبة.';

  @override
  String get profitCogs => 'تكلفة البضاعة المباعة';

  @override
  String get profitGross => 'الربح الإجمالي';

  @override
  String get profitMargin => 'هامش الربح';

  @override
  String profitMarginValue(String percent) {
    return 'الهامش $percent';
  }

  @override
  String get profitExpenses => 'المصاريف';

  @override
  String get profitNet => 'صافي الربح';

  @override
  String get profitNetHint => 'الربح الإجمالي ناقص مصاريف المدة.';

  @override
  String profitCoverage(String percent) {
    return 'الربح يغطي $percent من المبيعات. المواد التي لا تكلفة لها غير محسوبة.';
  }

  @override
  String get profitNoCost =>
      'لا تكلفة معروفة لما بيع في هذه المدة. أدخل تكلفة منتجاتك لترى الربح.';

  @override
  String get profitArchivedNote => 'يشمل أياماً مؤرشفة.';

  @override
  String get profitStatsArchivedNote =>
      'يشمل أياماً مؤرشفة. جداول المنتجات والزبائن تحسب فقط الفواتير الموجودة على هذا الهاتف.';

  @override
  String get profitByDay => 'حسب اليوم';

  @override
  String get profitByMonth => 'حسب الشهر';

  @override
  String get profitByKind => 'حسب النوع';

  @override
  String get profitMostProfitable => 'المنتجات الأكثر ربحاً';

  @override
  String get profitSortProfit => 'الربح';

  @override
  String get profitSortMargin => 'الهامش';

  @override
  String get profitSortSales => 'المبيعات';

  @override
  String get profitCostUnknown => 'التكلفة غير معروفة';

  @override
  String profitRowSales(String amount) {
    return 'المبيعات $amount';
  }

  @override
  String profitRowCost(String amount) {
    return 'التكلفة $amount';
  }

  @override
  String profitRowCovers(String percent) {
    return 'الربح يغطي $percent من مبيعاته';
  }

  @override
  String get profitNoBelowCost => 'لم يُبع شيء بأقل من تكلفته في هذه المدة.';

  @override
  String get profitBelowCostHint =>
      'أسطر عادت بأقل من تكلفتها، بعد حصتها من حسم الفاتورة وبدون الضريبة.';

  @override
  String profitBelowEarned(String amount) {
    return 'العائد $amount';
  }

  @override
  String profitBelowLoss(String amount) {
    return 'الخسارة $amount';
  }

  @override
  String get profitInvoiceShow => 'عرض الربح';

  @override
  String get profitInvoiceTitle => 'ربح هذه الفاتورة';

  @override
  String get profitInvoiceNoData =>
      'لا بيانات تكلفة: حُفظت هذه الفاتورة قبل بدء حساب الأرباح.';

  @override
  String get profitInvoiceVoided => 'الفاتورة الملغاة لا ربح فيها.';

  @override
  String profitInvoiceUnknownLines(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count سطر بلا تكلفة غير محسوبة',
      many: '$count سطراً بلا تكلفة غير محسوبة',
      few: '$count أسطر بلا تكلفة غير محسوبة',
      two: 'سطران بلا تكلفة غير محسوبين',
      one: 'سطر واحد بلا تكلفة غير محسوب',
    );
    return '$_temp0';
  }

  @override
  String get profitInvoiceAfterReturns => 'بعد ما أُرجع منها.';

  @override
  String get profitMonthNetTitle => 'صافي ربح هذا الشهر';

  @override
  String get profitChartTitle => 'صافي الربح حسب الشهر';

  @override
  String get profitChartHint => 'آخر اثني عشر شهراً. اضغط على شهر.';

  @override
  String get expensesTitle => 'المصاريف';

  @override
  String get expenseAdd => 'إضافة مصروف';

  @override
  String get expenseRecordMenu => 'تسجيل مصروف';

  @override
  String get expenseEditTitle => 'تعديل مصروف';

  @override
  String get expenseCategoryLabel => 'الفئة';

  @override
  String get expenseFromDrawer => 'دُفع من درج النقد';

  @override
  String get expenseFromDrawerHint =>
      'يُخصم من النقد المتوقع في الدرج لذلك اليوم';

  @override
  String get expenseDrawerMark => 'من الدرج';

  @override
  String get expenseSaved => 'تم حفظ المصروف';

  @override
  String get expenseDeleted => 'تم حذف المصروف';

  @override
  String get expenseDeleteTitle => 'حذف هذا المصروف؟';

  @override
  String expenseDeleteMessage(String category, String amount) {
    return '$category — $amount. يُسجَّل الحذف في سجل النشاط.';
  }

  @override
  String get expensePinReasonEdit => 'أدخل رمز PIN لتعديل مصروف.';

  @override
  String get expensePinReasonDelete => 'أدخل رمز PIN لحذف مصروف.';

  @override
  String expenseRateNeeded(String code) {
    return 'حدّد سعر صرف $code أولاً (الإعدادات ← العملات)';
  }

  @override
  String get expenseNoneInPeriod => 'لا توجد مصاريف في هذه الفترة';

  @override
  String get expenseTotalLabel => 'إجمالي المصاريف';

  @override
  String expenseDrawerTotal(String amount) {
    return 'من الدرج: $amount';
  }

  @override
  String get expenseByCategory => 'حسب الفئة';

  @override
  String get expensePrevMonth => 'الشهر السابق';

  @override
  String get expenseNextMonth => 'الشهر التالي';

  @override
  String get expenseChooseDates => 'اختيار التواريخ';

  @override
  String get expenseThisMonth => 'هذا الشهر';

  @override
  String get expenseCategoriesTitle => 'فئات المصاريف';

  @override
  String get expenseCategoryAdd => 'إضافة فئة';

  @override
  String get expenseCategoryRename => 'إعادة تسمية';

  @override
  String get expenseCategoryNameLabel => 'اسم الفئة';

  @override
  String get expenseCategoryNameRequired => 'أدخل اسماً';

  @override
  String get expenseCategoryNameExists => 'توجد فئة بهذا الاسم';

  @override
  String expenseCategoryPresetHint(String name) {
    return 'اتركه فارغاً لاستخدام الاسم الأصلي ($name)';
  }

  @override
  String get expenseCategoryHidden => 'مخفية';

  @override
  String expenseCategoryDeleteTitle(String name) {
    return 'حذف «$name»؟';
  }

  @override
  String get expenseCategoryInUseTitle => 'هذه الفئة مستخدمة';

  @override
  String get expenseCategoryInUseMessage =>
      'لها مصاريف مسجّلة فلا يمكن حذفها. يمكنك إخفاؤها: لن تُعرض عند تسجيل مصروف جديد.';

  @override
  String get expenseCategoryHide => 'إخفاء';

  @override
  String get expenseRecurringTitle => 'المصاريف الشهرية';

  @override
  String get expenseRecurringAdd => 'إضافة مصروف شهري';

  @override
  String get expenseRecurringEdit => 'تعديل مصروف شهري';

  @override
  String get expenseRecurringEmpty =>
      'لا توجد مصاريف شهرية. أضف الإيجار أو الرواتب وسيذكّرك سوقي كل شهر — ولا يسجّل شيئاً من تلقاء نفسه.';

  @override
  String get expenseRecurringDayLabel => 'يوم الشهر';

  @override
  String get expenseRecurringDayHint => 'في الشهر الأقصر يُعتمد آخر يوم فيه.';

  @override
  String expenseRecurringLine(String day, String amount) {
    return 'اليوم $day من كل شهر · $amount';
  }

  @override
  String get expenseRecurringActive => 'ذكّرني كل شهر';

  @override
  String get expenseRecurringPaused => 'متوقف';

  @override
  String get expenseRecurringSaved => 'تم حفظ المصروف الشهري';

  @override
  String get expenseRecurringDeleteTitle => 'حذف هذا المصروف الشهري؟';

  @override
  String get expenseRecurringDeleteMessage => 'تبقى المصاريف التي سُجّلت منه.';

  @override
  String get expenseDueTitle => 'مصاريف شهرية مستحقة';

  @override
  String expenseDueLine(String category, String amount) {
    return '$category — $amount مستحق هذا الشهر';
  }

  @override
  String get expenseDueRecord => 'تسجيل';

  @override
  String get expenseDueChange => 'تعديل المبلغ';

  @override
  String expenseDueRecorded(String category) {
    return 'تم تسجيل $category';
  }

  @override
  String expenseDueCount(String count) {
    return 'مصاريف شهرية مستحقة: $count';
  }

  @override
  String get expenseDueOpen => 'فتح';

  @override
  String get costLabel => 'التكلفة';

  @override
  String get costHelper =>
      'اختياري — كم تكلّفك الوحدة الواحدة. تُحسب منها تقارير الأرباح؛ اترك الحقل فارغاً إن لم تعرفها.';

  @override
  String get costCurrencyLabel => 'عملة التكلفة';

  @override
  String get costInvalid => 'أدخل تكلفة أو اترك الحقل فارغاً';

  @override
  String get costHidden => 'التكلفة مخفية';

  @override
  String get costShow => 'إظهار';

  @override
  String get costUnknown => 'التكلفة غير معروفة';

  @override
  String get costBelowPrice => 'السعر أقل من هذه التكلفة';

  @override
  String costProfitHint(String amount, String percent) {
    return 'الربح في الوحدة: $amount ($percent)';
  }

  @override
  String get costPackageLabel => 'تكلفة العبوة الواحدة';

  @override
  String costPackageHelper(String currency) {
    return 'بعملة $currency. اتركه فارغاً لتُحسب تكلفة الوحدة × الكمية.';
  }

  @override
  String costPackageEmptyFallback(String amount) {
    return 'فارغ = $amount (تكلفة الوحدة × الكمية)';
  }

  @override
  String get costBelowWarning => 'أقل من التكلفة';

  @override
  String get costSettingsSwitchHint =>
      'أسعار التكلفة وتقارير الأرباح ومصاريف المحل. ما دام متوقفاً لا يظهر شيء منها.';

  @override
  String get costSettingsWarn => 'تنبيه عند البيع بأقل من التكلفة';

  @override
  String get costSettingsWarnHint =>
      'ملاحظة هادئة على السطر في شاشة البيع، ولا توقف البيع أبداً.';

  @override
  String get costBulkTitle => 'تغيير التكاليف';

  @override
  String get costBulkHint =>
      'يرفع أو يخفض التكاليف المحفوظة، عند تغيّر أسعار المورّد مثلاً. المبيعات السابقة تبقى على التكلفة التي حُفظت بها.';

  @override
  String get costBulkScopeCurrency => 'المنتجات التي تكلفتها بعملة واحدة';

  @override
  String get costBulkRounding => 'تقريب التكاليف الجديدة';

  @override
  String costBulkPreviewCount(String changing, String total) {
    return 'التكاليف التي تتغير: $changing من $total';
  }

  @override
  String costBulkWithoutCost(String count) {
    return 'بلا تكلفة (تبقى كما هي): $count';
  }

  @override
  String get costBulkNone =>
      'لا يوجد في هذا الاختيار منتج له تكلفة بعد. أدخل التكاليف من صفحة المنتج أولاً.';

  @override
  String costBulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count تكلفة',
      many: '$count تكلفة',
      few: '$count تكاليف',
      two: 'تكلفتين',
      one: 'تكلفة واحدة',
    );
    return 'تطبيق على $_temp0';
  }

  @override
  String costBulkApplied(String count) {
    return 'حُفظت التكاليف الجديدة: $count';
  }

  @override
  String get costBulkFailed => 'تعذّر تغيير التكاليف. لم يتغير شيء.';

  @override
  String costBulkLast(String percent, String count) {
    return 'آخر تغيير: $percent · التكاليف: $count';
  }

  @override
  String costBulkUndone(String count) {
    return 'عادت التكاليف القديمة: $count';
  }

  @override
  String costBulkUndoneSkipped(String restored, String skipped) {
    return 'عادت التكاليف القديمة: $restored. تغيّرت بعد ذلك فتُركت كما هي: $skipped';
  }

  @override
  String get costPinReasonBulk =>
      'أدخل رمز PIN لتغيير تكاليف كثيرة دفعة واحدة.';

  @override
  String get priceCheckTitle => 'الاستعلام عن السعر';

  @override
  String get priceCheckSettingHint =>
      'امسح منتجاً أو اكتب اسمه لمعرفة أسعاره دون بيعه: زر في الشاشة الرئيسية وخيار في قائمة البيع';

  @override
  String get priceCheckSearchHint => 'امسح، أو اكتب الاسم أو الرمز';

  @override
  String get priceCheckIdle => 'امسح منتجاً لمعرفة سعره';

  @override
  String get priceCheckIdleHint => 'لا يُباع شيء من هذه الشاشة.';

  @override
  String priceCheckNotFound(String query) {
    return 'لا يوجد منتج باسم أو رمز $query';
  }

  @override
  String get priceCheckNoPrice => 'لا يوجد سعر';

  @override
  String get priceCheckAllPrices => 'جميع الأسعار';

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
    return 'السعر للزبون $name';
  }

  @override
  String priceCheckCustomerLevel(String level) {
    return 'مستوى السعر: $level';
  }

  @override
  String get priceCheckCounterMode => 'وضع قارئ الأسعار';

  @override
  String get priceCheckCounterStartMessage =>
      'سيعرض هذا الهاتف الأسعار فقط على كامل الشاشة — للزبائن عند الطاولة. لا يمكن فتح أي شيء آخر من التطبيق حتى تضغط «خروج».';

  @override
  String get priceCheckCounterStartPin => 'الخروج يطلب رمز الحماية.';

  @override
  String get priceCheckCounterStart => 'بدء';

  @override
  String get priceCheckCounterExit => 'خروج';

  @override
  String get priceCheckExitPinReason => 'أدخل الرمز للخروج من قارئ الأسعار.';

  @override
  String get priceCheckCounterPrompt => 'امسح الباركود لمعرفة السعر';

  @override
  String get priceCheckScanCamera => 'المسح بالكاميرا';

  @override
  String get dailySummaryTitle => 'الملخص اليومي';

  @override
  String get dailySummaryToday => 'اليوم';

  @override
  String dailySummaryNoticeText(
    String day,
    String sales,
    String profit,
    String cash,
  ) {
    return '$day: المبيعات $sales، الربح $profit، الصندوق $cash';
  }

  @override
  String dailySummaryNoticeTextNoProfit(String day, String sales, String cash) {
    return '$day: المبيعات $sales، الصندوق $cash';
  }

  @override
  String get dailySummarySales => 'المبيعات';

  @override
  String get dailySummaryReturns => 'المرتجعات';

  @override
  String get dailySummaryNetSales => 'صافي المبيعات';

  @override
  String get dailySummaryInvoices => 'عدد الفواتير';

  @override
  String get dailySummaryGrossProfit => 'إجمالي الربح';

  @override
  String dailySummaryMargin(String percent) {
    return 'الهامش $percent٪';
  }

  @override
  String dailySummaryProfitCoverage(String percent) {
    return 'الربح يغطي $percent٪ من المبيعات';
  }

  @override
  String get dailySummaryProfitUnknown => 'التكلفة غير معروفة';

  @override
  String get dailySummaryExpenses => 'المصاريف';

  @override
  String get dailySummaryExpectedCash => 'النقد المتوقع في الصندوق';

  @override
  String get dailySummaryCashSales => 'مبيعات نقدية';

  @override
  String get dailySummaryCashPayments => 'تحصيل ديون نقداً';

  @override
  String get dailySummaryCashRefunds => 'مبالغ مردودة نقداً';

  @override
  String get dailySummaryCashExpenses => 'مصاريف من الصندوق';

  @override
  String get dailySummaryCashHint =>
      'المبيعات النقدية − المبالغ المردودة نقداً − المصاريف المدفوعة من الصندوق + تحصيل الديون نقداً. عُدَّ الصندوق وقارن.';

  @override
  String get dailySummaryDebts => 'الديون';

  @override
  String get dailySummaryNewDebt => 'ديون جديدة';

  @override
  String get dailySummaryCollected => 'المبالغ المحصّلة';

  @override
  String get dailySummaryTopProducts => 'الأكثر مبيعاً';

  @override
  String get dailySummaryNoSales => 'لا مبيعات في هذا اليوم';

  @override
  String get dailySummaryLoadFailed => 'تعذّر تحميل الملخص';

  @override
  String get dailySummaryShare => 'مشاركة';

  @override
  String get dailySummaryShareText => 'مشاركة كنص';

  @override
  String get dailySummaryShareImage => 'مشاركة كصورة';

  @override
  String get dailySummaryPreviousDay => 'اليوم السابق';

  @override
  String get dailySummaryNextDay => 'اليوم التالي';

  @override
  String get dailySummarySettingTitle => 'إشعار الملخص اليومي';

  @override
  String dailySummarySettingOn(String time) {
    return 'كل يوم الساعة $time: المبيعات والربح والصندوق';
  }

  @override
  String dailySummarySettingOnNoProfit(String time) {
    return 'كل يوم الساعة $time: المبيعات والصندوق';
  }

  @override
  String get dailySummarySettingOff => 'متوقف';

  @override
  String get dailySummarySettingHint =>
      'شاشة القفل تعرض العنوان فقط. لا يُرسَل شيء إلى أي مكان.';

  @override
  String get dailySummarySettingTime => 'وقت الإشعار';

  @override
  String get dailySummarySettingTimeHint =>
      'وقت واحد للملخص وتقرير الديون اليومي والنسخ الاحتياطي التلقائي.';

  @override
  String get dailySummaryOpenToday => 'فتح ملخص اليوم';

  @override
  String get dailySummaryPinReason =>
      'الملخص يعرض مبيعات المحل وربحه وصندوقه. أدخل الرمز.';

  @override
  String get expenseCategoryRequired => 'اختر فئة';

  @override
  String get expenseCategoryShown => 'تُعرض عند تسجيل مصروف جديد';

  @override
  String get demoBanner => 'وضع العرض';

  @override
  String get demoBannerLeave => 'العودة إلى بياناتي';

  @override
  String get demoPaperMark => 'DEMO';

  @override
  String get demoPaperLine => 'وضع العرض — ليس مستنداً حقيقياً';

  @override
  String get demoTileTitle => 'وضع العرض';

  @override
  String get demoTileHint =>
      'جرّب التطبيق ببيانات تجريبية. بياناتك الحقيقية لا تُمسّ.';

  @override
  String get demoTileLeave => 'الخروج من وضع العرض';

  @override
  String get demoTileLeaveHint => 'العودة إلى بياناتك الحقيقية.';

  @override
  String get demoSheetIntro =>
      'يُفتح متجر عرض منفصل فيه سنة من المبيعات والزبائن والديون والمصاريف التجريبية. لا يُحفظ شيء مما تفعله فيه، وبياناتك الحقيقية تبقى كما هي تماماً.';

  @override
  String get demoSheetStart => 'بدء العرض';

  @override
  String get demoSheetPreparing => 'جارٍ تجهيز متجر العرض…';

  @override
  String get demoStartFailed => 'تعذّر بدء وضع العرض.';

  @override
  String get demoLicenseButton => 'تجربة وضع العرض';

  @override
  String get demoSettingsNote =>
      'النسخ الاحتياطي والتفعيل والأرشفة والتقارير اليومية متوقفة في وضع العرض.';

  @override
  String get archiveYearTitle => 'أرشفة السنوات القديمة';

  @override
  String get archiveYearTileHint =>
      'انقل فواتير سنة سابقة إلى ملف مشفّر، أو افتح ملف أرشيف';

  @override
  String get archiveYearIntro =>
      'الأرشفة تكتب فواتير سنة سابقة مع مرتجعاتها في ملف مشفّر ثم تحذفها من هذا الهاتف ليبقى التطبيق خفيفاً. الديون والزبائن والمنتجات والبطاقات المباعة لا تُحذف أبداً، وتبقى مجاميع الأيام المؤرشفة في الإحصائيات والأرباح.';

  @override
  String get archiveYearChoose => 'سنوات يمكن أرشفتها';

  @override
  String get archiveYearNoYears =>
      'لا توجد سنة سابقة فيها فواتير. السنة الحالية لا تُؤرشف أبداً.';

  @override
  String archiveYearRowFacts(int n, String invoices, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$invoices فاتورة · $total',
      many: '$invoices فاتورة · $total',
      few: '$invoices فواتير · $total',
      two: 'فاتورتان · $total',
      one: 'فاتورة واحدة · $total',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearCustom => 'فترة أخرى…';

  @override
  String get archiveYearCustomHint => 'اختر اليوم الأول واليوم الأخير بنفسك';

  @override
  String archiveYearRefusedCurrent(String date) {
    return 'لا يمكن أرشفة السنة الحالية. اختر فترة تنتهي قبل $date.';
  }

  @override
  String get archiveYearRefusedEmpty => 'لا توجد فواتير في هذه الفترة.';

  @override
  String get archiveYearRefusedPending =>
      'هناك أرشفة سابقة لم ينتهِ حذف فواتيرها. أكملها أولاً.';

  @override
  String get archiveYearRefusedChanged =>
      'تغيّرت فواتير هذه الفترة أثناء كتابة الملف. لم يُحذف شيء — حاول مرة أخرى.';

  @override
  String get archiveYearRefusedStocktake =>
      'ما زال هناك جرد بدأ في هذه الفترة ولم يُنهَ. أنهِه أو ألغِه أولًا.';

  @override
  String archiveYearConfirmTitle(String label) {
    return 'أرشفة $label؟';
  }

  @override
  String archiveYearConfirmFacts(
    String invoices,
    String returns,
    String total,
  ) {
    return 'الفواتير: $invoices · المرتجعات: $returns · المبيعات: $total';
  }

  @override
  String get archiveYearConfirmWarning =>
      'ستُكتب في ملف مشفّر ثم تُحذف من هذا الهاتف. بدون هذا الملف وكلمة سره لا يمكن رؤيتها مرة أخرى أبداً.';

  @override
  String get archiveYearConfirmKeeps =>
      'الديون والزبائن والمنتجات والبطاقات المباعة تبقى. وتبقى هذه المجاميع في الإحصائيات والأرباح.';

  @override
  String get archiveYearConfirmCheck => 'سأحتفظ بالملف وبكلمة سره في مكان آمن';

  @override
  String get archiveYearConfirmButton => 'أرشفة';

  @override
  String get archiveYearPinReason => 'أدخل رمز PIN لأرشفة الفواتير القديمة.';

  @override
  String get archiveYearPasswordTitle => 'كلمة سر الأرشيف';

  @override
  String get archiveYearPasswordIntro =>
      'اختر كلمة سر لملف الأرشيف. ستحتاجها لفتح الأرشيف لاحقاً، على هذا الهاتف أو على غيره.';

  @override
  String get archiveYearPasswordWarning =>
      'إذا نسيت كلمة السر هذه فلن تُفتح الفواتير المؤرشفة أبداً — لا أحد يستطيع استرجاعها. اكتبها واحفظها بعيداً عن الهاتف.';

  @override
  String get archiveYearDestinationTitle => 'أين يُحفظ ملف الأرشيف؟';

  @override
  String get archiveYearWriting => 'جارٍ كتابة ملف الأرشيف وفحصه…';

  @override
  String get archiveYearWriteFailed =>
      'تعذّرت كتابة ملف الأرشيف. لم يُحذف شيء.';

  @override
  String get archiveYearVerifyFailed =>
      'لم يُقرأ ملف الأرشيف كما كُتب. لم يُحذف شيء — حاول مرة أخرى.';

  @override
  String get archiveYearSaveFailed =>
      'تعذّر حفظ ملف الأرشيف هناك. لم يُحذف شيء.';

  @override
  String archiveYearRemovingTitle(String label) {
    return 'جارٍ أرشفة $label';
  }

  @override
  String get archiveYearRemovingHint =>
      'حُفظ الملف. تُحذف فواتيره الآن من هذا الهاتف — اترك التطبيق مفتوحاً حتى ينتهي.';

  @override
  String get archiveYearRemoveFailed =>
      'توقّف الحذف قبل نهايته. الملف محفوظ، ويُحذف الباقي عند فتح التطبيق في المرة القادمة.';

  @override
  String archiveYearDoneTitle(String label) {
    return 'تمت أرشفة $label';
  }

  @override
  String archiveYearDoneText(String invoices) {
    return 'الفواتير المنقولة إلى الملف: $invoices';
  }

  @override
  String archiveYearDoneSavedTo(String where) {
    return 'حُفظ في $where';
  }

  @override
  String get archiveYearDoneKeep =>
      'انسخ هذا الملف إلى مكان آمن آخر أيضاً (حاسوب، بطاقة ذاكرة). لا يُفتح إلا بكلمة سره.';

  @override
  String get archiveYearShareFile => 'مشاركة الملف';

  @override
  String get archiveYearPendingTitle => 'هناك أرشفة لم تكتمل';

  @override
  String archiveYearPendingText(int n, String label, String left) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$label: الملف محفوظ، وما زال $left من فواتيره على هذا الهاتف.',
      many: '$label: الملف محفوظ، وما زال $left من فواتيره على هذا الهاتف.',
      few: '$label: الملف محفوظ، وما زال $left من فواتيره على هذا الهاتف.',
      two: '$label: الملف محفوظ، وما زالت فاتورتان من فواتيره على هذا الهاتف.',
      one:
          '$label: الملف محفوظ، وما زالت فاتورة واحدة من فواتيره على هذا الهاتف.',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearPendingContinue => 'أكمل الآن';

  @override
  String get archiveYearRunsTitle => 'الفترات المؤرشفة';

  @override
  String archiveYearRunFacts(String invoices, String total, String date) {
    return 'الفواتير: $invoices · $total · $date';
  }

  @override
  String get archiveFileOpen => 'فتح ملف أرشيف';

  @override
  String get archiveFileOpenHint =>
      'للقراءة فقط: ابحث في الفواتير المؤرشفة واطبعها أو شاركها';

  @override
  String get archiveFileUnlockTitle => 'فتح الأرشيف';

  @override
  String get archiveFilePasswordLabel => 'كلمة سر الأرشيف';

  @override
  String get archiveFileOpening => 'جارٍ فتح الأرشيف…';

  @override
  String get archiveFileCorruptTitle => 'ليس أرشيفاً صالحاً';

  @override
  String get archiveFileCorruptText =>
      'هذا الملف ليس أرشيفاً من سوقي، أو أنه تالف (انقطع أثناء النسخ مثلاً).';

  @override
  String get archiveFileNewerTitle => 'أرشيف من إصدار أحدث';

  @override
  String archiveFileNewerText(String version) {
    return 'صُنع هذا الأرشيف بإصدار أحدث من سوقي ($version). حدّث التطبيق على هذا الهاتف أولاً ثم افتحه.';
  }

  @override
  String get archiveFileWrongPassword => 'كلمة السر خاطئة — حاول مرة أخرى.';

  @override
  String archiveFileViewerTitle(String label) {
    return 'أرشيف $label';
  }

  @override
  String get archiveFileReadOnly =>
      'ملف أرشيف للقراءة فقط. لا يمكن تعديل ما فيه ولا إلغاؤه ولا إرجاعه.';

  @override
  String get archiveFileCopyNotice =>
      'كل ما يُطبع أو يُشارك من هنا يحمل علامتي «أرشيف» و«نسخة».';

  @override
  String get archiveFilePaperMark => 'أرشيف';

  @override
  String archiveFileInfoPeriod(String from, String to) {
    return 'الفترة: $from – $to';
  }

  @override
  String archiveFileInfoCounts(String invoices, String returns) {
    return 'الفواتير: $invoices · المرتجعات: $returns';
  }

  @override
  String archiveFileInfoTotal(String total) {
    return 'المبيعات: $total';
  }

  @override
  String archiveFileInfoShop(String name) {
    return 'المحل: $name';
  }

  @override
  String get archiveFileSearchHint => 'رقم الفاتورة أو الزبون أو المنتج';

  @override
  String get archiveFileFilterDates => 'تصفية حسب التاريخ';

  @override
  String get archiveFileClearDates => 'كل التواريخ';

  @override
  String get usersTitle => 'المستخدمون';

  @override
  String get roleOwner => 'المالك';

  @override
  String get roleManager => 'مدير';

  @override
  String get roleCashier => 'كاشير';

  @override
  String get permSell => 'البيع نقدًا';

  @override
  String get permDiscount => 'منح خصم';

  @override
  String get permChangePrice => 'تغيير السعر أثناء البيع';

  @override
  String get permSellBelowCost => 'البيع بأقل من التكلفة';

  @override
  String get permSellOnCredit => 'البيع بالدين';

  @override
  String get permDebtPayments => 'استلام دفعات الديون';

  @override
  String get permDebtAdjust =>
      'تسجيل الديون يدوياً (دين يدوي، رصيد افتتاحي، عكس قيد)';

  @override
  String get permReturns => 'المرتجعات';

  @override
  String get permVoidInvoices => 'إلغاء الفواتير';

  @override
  String get permDeleteInvoices => 'حذف الفواتير وأرشفة سنة';

  @override
  String get permViewCostProfit => 'رؤية التكلفة والربح';

  @override
  String get permViewStatistics => 'رؤية الإحصائيات';

  @override
  String get permViewArchive => 'فتح الفواتير';

  @override
  String get permManageProducts => 'تعديل المنتجات وحذفها';

  @override
  String get permBulkPriceCost => 'تغيير الأسعار والتكاليف بالجملة';

  @override
  String get permManageCustomers => 'تعديل الزبائن والأسعار الخاصة';

  @override
  String get permCardCodes => 'أكواد البطاقات (إظهار، إلغاء، تحميل)';

  @override
  String get permExpenses => 'تسجيل المصاريف';

  @override
  String get permShifts => 'فتح ورديته';

  @override
  String get permCashInOut => 'إيداع وسحب نقدي من الدرج';

  @override
  String get permManageShifts =>
      'إغلاق ورديات الآخرين ورؤية النقد المتوقع وتصحيح الورديات';

  @override
  String get permSettings => 'الإعدادات';

  @override
  String get permBackupRestore => 'النسخ الاحتياطي والاستعادة وملفات الأرشيف';

  @override
  String get permManageUsers => 'إدارة المستخدمين والصلاحيات';

  @override
  String get userLoginTitle => 'من يبيع الآن؟';

  @override
  String userLoginPin(String name) {
    return 'رمز القفل الخاص بـ $name';
  }

  @override
  String get userLoginBack => 'مستخدم آخر';

  @override
  String get userSwitch => 'تبديل المستخدم';

  @override
  String get overrideTitle => 'غير مسموح';

  @override
  String overrideMessage(String user, String action) {
    return '$user لا يملك هذه الصلاحية: $action';
  }

  @override
  String get overrideOwnerOnly => 'هذا الإجراء للمالك فقط.';

  @override
  String get overrideHint => 'يمكن لمدير أو للمالك أن يسمح به هذه المرة برمزه.';

  @override
  String get overrideAskManager => 'اطلب من مدير';

  @override
  String get overrideApprover => 'من يسمح';

  @override
  String get overrideAllow => 'سماح';

  @override
  String get auditUserCreate => 'إضافة مستخدم';

  @override
  String get auditUserUpdate => 'تعديل مستخدم';

  @override
  String get auditUserPinSet => 'تغيير رمز مستخدم';

  @override
  String get auditUserDeactivate => 'إيقاف مستخدم';

  @override
  String get auditUserActivate => 'تفعيل مستخدم';

  @override
  String get auditUserRemove => 'حذف مستخدم';

  @override
  String get auditRoleChange => 'تغيير الصلاحيات';

  @override
  String get auditManagerOverride => 'سماح من مدير';

  @override
  String get auditShiftOpen => 'فتح وردية';

  @override
  String get auditShiftClose => 'إغلاق وردية';

  @override
  String get auditCashIn => 'إيداع نقدي';

  @override
  String get auditCashOut => 'سحب نقدي';

  @override
  String get auditShiftAdjustment => 'تصحيح وردية مغلقة';

  @override
  String get auditShiftSettings => 'تغيير إعدادات الورديات';

  @override
  String get auditDeviceIdentity => 'تغيير اسم الجهاز أو بادئة الأرقام';

  @override
  String get licenseFeatureUsers => 'المستخدمون والصلاحيات';

  @override
  String get licenseFeatureShifts => 'الورديات ودرج النقد';

  @override
  String get usersSettingsHint =>
      'من يستخدم التطبيق، رموزهم وما يُسمح لكل واحد';

  @override
  String usersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مستخدم',
      many: '$count مستخدماً',
      few: '$count مستخدمين',
      two: 'مستخدمان',
      one: 'مستخدم واحد',
      zero: 'لا مستخدمين',
    );
    return '$_temp0';
  }

  @override
  String get usersPinReason => 'أدخل رمز القفل لإدارة المستخدمين.';

  @override
  String get usersOwnerIntro =>
      'أول مستخدم هو المالك. يدخل المالك برمز قفل المحل — الرمز الذي تستخدمه اليوم يبقى كما هو.';

  @override
  String get usersOwnerName => 'اسم المالك';

  @override
  String get usersSingleNote =>
      'لا يسأل التطبيق «من يستخدمه؟» إلا عند وجود مستخدمَين أو أكثر يمكنهم الدخول. قبل ذلك لا يتغير شيء.';

  @override
  String get usersAdd => 'إضافة مستخدم';

  @override
  String get usersRoles => 'الأدوار والصلاحيات';

  @override
  String get usersStopped => 'موقوف';

  @override
  String get usersShopPin => 'رمز المحل';

  @override
  String get usersSignedIn => 'داخل الآن';

  @override
  String get usersOwnerOnly => 'لا يغيّر بيانات مالكٍ إلا مالك.';

  @override
  String get usersPinRemoveRefused =>
      'يدخل المالك بهذا الرمز، فلا يمكن إزالته ما دام في المحل مستخدمون آخرون.';

  @override
  String get usersPinOwners => 'يدخل به المالك';

  @override
  String get userFormNew => 'مستخدم جديد';

  @override
  String get userFormEdit => 'تعديل المستخدم';

  @override
  String get userFormName => 'الاسم';

  @override
  String get userFormNameTaken => 'يوجد مستخدم آخر بهذا الاسم';

  @override
  String get userFormRole => 'الدور';

  @override
  String get userFormActive => 'يمكنه الدخول';

  @override
  String get userFormActiveHint => 'أوقفه لمنع هذا المستخدم من الدخول دون حذفه';

  @override
  String get userFormColor => 'لون البطاقة';

  @override
  String get userFormInitials => 'حروف البطاقة (اختياري)';

  @override
  String get userFormNewPin => 'رمز جديد';

  @override
  String userFormPinTitle(String name) {
    return 'رمز جديد لـ $name';
  }

  @override
  String get userFormOwnerPin =>
      'يدخل المالك برمز قفل المحل. يُغيَّر من الإعدادات ← الأمان ← رمز القفل.';

  @override
  String get userFormOwnerLocked =>
      'لا يمكن إيقاف المالك أو حذفه أو تغيير دوره.';

  @override
  String get userFormRemove => 'حذف المستخدم';

  @override
  String userFormRemoveTitle(String name) {
    return 'حذف $name؟';
  }

  @override
  String get userFormRemoveMessage =>
      'لن يستطيع الدخول بعد الآن. كل ما قام به يبقى باسمه.';

  @override
  String get userFormSelf => 'أنت داخل بهذا المستخدم: اطلب ذلك من مستخدم آخر.';

  @override
  String get userFormRemoved => 'تم حذف المستخدم';

  @override
  String get roleEditNew => 'دور جديد';

  @override
  String get roleEditAdd => 'إضافة دور';

  @override
  String get roleEditName => 'اسم الدور';

  @override
  String get roleEditOwnerNote =>
      'المالك مسموح له بكل شيء. هذا الدور لا يُعدَّل.';

  @override
  String get roleEditPermissions => 'الصلاحيات';

  @override
  String get roleEditDiscountMax => 'أكبر خصم (%)';

  @override
  String get roleEditDiscountHint => '100 = بلا حد';

  @override
  String get roleEditDiscountInvalid => 'أدخل رقماً من 0 إلى 100';

  @override
  String get roleEditReset => 'إعادة الافتراضي';

  @override
  String get roleEditDelete => 'حذف الدور';

  @override
  String roleEditDeleteTitle(String name) {
    return 'حذف الدور «$name»؟';
  }

  @override
  String get roleEditInUse =>
      'ما زال لمستخدمين هذا الدور. أعطهم دوراً آخر أولاً.';

  @override
  String roleEditSummary(int allowed, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$allowed من $total صلاحية',
      many: '$allowed من $total صلاحية',
      few: '$allowed من $total صلاحيات',
      two: '$allowed من صلاحيتين',
      one: '$allowed من صلاحية واحدة',
    );
    return '$_temp0';
  }

  @override
  String get roleEditAll => 'كل شيء';

  @override
  String get shiftTitle => 'الوردية';

  @override
  String get shiftsTitle => 'الورديات';

  @override
  String get shiftNone => 'لا توجد وردية مفتوحة';

  @override
  String shiftOpenSince(String time) {
    return 'مفتوحة منذ $time';
  }

  @override
  String shiftNumber(String number) {
    return 'وردية $number';
  }

  @override
  String get shiftOpenAction => 'فتح وردية';

  @override
  String get shiftOpenTitle => 'فتح وردية';

  @override
  String get shiftOpeningCash => 'النقد الافتتاحي';

  @override
  String shiftOpeningCashIn(String currency) {
    return 'النقد الافتتاحي ($currency)';
  }

  @override
  String get shiftOpeningHint =>
      'النقد الموجود في الدرج الآن. اتركه فارغاً إن لم يوجد.';

  @override
  String get shiftAlreadyOpen => 'توجد وردية مفتوحة.';

  @override
  String get shiftOpened => 'فُتحت الوردية';

  @override
  String get shiftCloseAction => 'إغلاق الوردية';

  @override
  String get shiftCloseTitle => 'إغلاق الوردية';

  @override
  String get shiftCashIn => 'إيداع نقدي';

  @override
  String get shiftCashOut => 'سحب نقدي';

  @override
  String get shiftReasonRequired => 'اكتب السبب';

  @override
  String get shiftCashInSaved => 'سُجّل الإيداع';

  @override
  String get shiftCashOutSaved => 'سُجّل السحب';

  @override
  String get shiftHistory => 'كل الورديات';

  @override
  String get shiftStatusOpen => 'مفتوحة';

  @override
  String get shiftStatusClosed => 'مغلقة';

  @override
  String get shiftExpected => 'المتوقع';

  @override
  String get shiftCounted => 'المعدود';

  @override
  String get shiftDifference => 'زيادة / عجز';

  @override
  String shiftOver(String amount) {
    return 'زيادة $amount';
  }

  @override
  String shiftShort(String amount) {
    return 'عجز $amount';
  }

  @override
  String get shiftExact => 'مطابق';

  @override
  String shiftCountedIn(String currency) {
    return 'النقد المعدود ($currency)';
  }

  @override
  String get shiftCountByNotes => 'عدّ بالفئات';

  @override
  String get shiftCountAsAmount => 'اكتب المجموع';

  @override
  String shiftCountTotal(String amount) {
    return 'المجموع $amount';
  }

  @override
  String shiftCountRequired(String currency) {
    return 'عُدّ النقد بعملة $currency';
  }

  @override
  String get shiftCountInvalid => 'أدخل ما تم عدّه (0 إن لم يوجد)';

  @override
  String get shiftCloseConfirmTitle => 'إغلاق الوردية؟';

  @override
  String get shiftCloseConfirmBody =>
      'الوردية المغلقة لا تُعدَّل. أي خطأ يُكتشف لاحقاً يُسجَّل كتصحيح.';

  @override
  String get shiftClosedMessage => 'أُغلقت الوردية';

  @override
  String get shiftBlindNote =>
      'إغلاق أعمى: يظهر النقد المتوقع بعد تأكيد العدّ.';

  @override
  String get shiftNoteLabel => 'ملاحظة';

  @override
  String get shiftTotalDifference => 'إجمالي الزيادة / العجز';

  @override
  String get shiftReportTitle => 'تقرير الوردية';

  @override
  String get shiftReportUser => 'الكاشير';

  @override
  String get shiftReportOpened => 'فُتحت';

  @override
  String get shiftReportClosed => 'أُغلقت';

  @override
  String get shiftReportClosedBy => 'أغلقها';

  @override
  String get shiftReportCreditSales => 'منها بالدين';

  @override
  String get shiftReportDiscounts => 'الخصومات';

  @override
  String get shiftReportVoids => 'فواتير ملغاة';

  @override
  String get shiftReportPayments => 'دفعات الديون';

  @override
  String get shiftReportMovements => 'الإيداع والسحب';

  @override
  String get shiftReportAdjustments => 'التصحيحات';

  @override
  String get shiftReportBlind => 'إغلاق أعمى';

  @override
  String shiftReportWithCount(String label, String count) {
    return '$label ($count)';
  }

  @override
  String get shiftReportA4 => 'على ورق A4';

  @override
  String get shiftAdjustAction => 'تصحيح';

  @override
  String get shiftAdjustTitle => 'تصحيح هذه الوردية';

  @override
  String get shiftAdjustMore => 'النقد أكثر مما عُدّ';

  @override
  String get shiftAdjustLess => 'النقد أقل مما عُدّ';

  @override
  String get shiftAdjustSaved => 'سُجّل التصحيح';

  @override
  String get shiftAdjustedDifference => 'الزيادة / العجز بعد التصحيحات';

  @override
  String shiftApprovedBy(String name) {
    return 'بموافقة $name';
  }

  @override
  String get shiftFilterEveryone => 'الجميع';

  @override
  String get shiftListEmpty => 'لا توجد ورديات هنا';

  @override
  String get shiftNoUser => 'المحل';

  @override
  String get shiftSaleBanner => 'لا توجد وردية مفتوحة';

  @override
  String get shiftSalePromptBody =>
      'افتح وردية الآن، أو احفظ هذه الفاتورة بدون وردية.';

  @override
  String get shiftSaleForbidBody => 'لا يمكن حفظ فاتورة بدون وردية مفتوحة.';

  @override
  String get shiftSaleWithout => 'بيع بدون وردية';

  @override
  String get shiftSettingsUse => 'استخدام الورديات';

  @override
  String get shiftSettingsUseHint =>
      'افتح وردية بالنقد الموجود في الدرج، وعُدّه عند الإغلاق، واعرف الزيادة أو العجز.';

  @override
  String get shiftSettingsBlind => 'إغلاق أعمى';

  @override
  String get shiftSettingsBlindHint => 'لا يظهر النقد المتوقع قبل تأكيد العدّ.';

  @override
  String get shiftSettingsNoShift => 'البيع بدون وردية مفتوحة';

  @override
  String get shiftNoShiftPrompt => 'اسأل عن فتح وردية';

  @override
  String get shiftNoShiftForbid => 'لا تسمح بالبيع';

  @override
  String get shiftSettingsDenominations => 'فئات النقد للعدّ';

  @override
  String get shiftSettingsDenominationsHint =>
      'ما يُعرض عند عدّ الدرج بالفئات.';

  @override
  String get shiftDenominationsAdd => 'إضافة فئة';

  @override
  String shiftDenominationsValue(String currency) {
    return 'القيمة ($currency)';
  }

  @override
  String get shiftDenominationsReset => 'العودة إلى الافتراضي';

  @override
  String get shiftDenominationsEmpty =>
      'لا توجد فئات: تُعدّ هذه العملة كمبلغ واحد.';

  @override
  String get shiftDenominationInvalid => 'أدخل قيمة أكبر من صفر';

  @override
  String get shiftDenominationExists => 'موجودة في القائمة';

  @override
  String get shiftDailyOpenNow => 'ما زالت مفتوحة';

  @override
  String gateDiscountLimit(String percent) {
    return 'حدّك: $percent%';
  }

  @override
  String gateDiscountOver(String percent) {
    return 'أعلى من حدّك ($percent%). يلزم إذن المدير.';
  }

  @override
  String get gateDiscountNeedsManager => 'الخصم يحتاج إذن المدير.';

  @override
  String gateDiscountDetail(String percent) {
    return 'خصم $percent%';
  }

  @override
  String get userReportTitle => 'حسب المستخدم';

  @override
  String get userReportNoUser => 'بدون مستخدم';

  @override
  String get userReportEmpty => 'لا شيء مسجّل في هذه الفترة';

  @override
  String userReportReturns(String count, String amount) {
    return 'المرتجعات: $count · $amount';
  }

  @override
  String userReportDiscounts(String count, String amount) {
    return 'الحسومات: $count · $amount';
  }

  @override
  String userReportVoids(String count, String amount) {
    return 'الملغاة: $count · $amount';
  }

  @override
  String userReportShifts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count وردية',
      many: '$count وردية',
      few: '$count ورديات',
      two: 'ورديتان',
      one: 'وردية واحدة',
    );
    return '$_temp0';
  }

  @override
  String userReportOver(String amount) {
    return 'زيادة: $amount';
  }

  @override
  String userReportShort(String amount) {
    return 'نقص: $amount';
  }

  @override
  String get userReportBalanced => 'الصندوق مطابق';

  @override
  String get userReportArchivedNote => 'الفواتير المؤرشفة ليست ضمن هذا الجدول';

  @override
  String auditUserBy(String name) {
    return 'بواسطة $name';
  }

  @override
  String get auditUserFilterAll => 'كل المستخدمين';

  @override
  String auditUserRole(String role) {
    return 'الدور: $role';
  }

  @override
  String auditUserApprovedBy(String name) {
    return 'بموافقة $name';
  }

  @override
  String auditUserFor(String name) {
    return 'المستخدم: $name';
  }

  @override
  String auditUserShiftNo(String no) {
    return 'وردية $no';
  }

  @override
  String auditUserClosedBy(String name) {
    return 'أغلقها $name';
  }

  @override
  String auditUserOpening(String amounts) {
    return 'رصيد الافتتاح: $amounts';
  }

  @override
  String auditUserDifference(String amounts) {
    return 'زيادة/نقص: $amounts';
  }

  @override
  String get auditUserBlind => 'إغلاق أعمى';

  @override
  String get auditUserRoleAdded => 'دور جديد';

  @override
  String get auditUserRoleDeleted => 'حُذف الدور';

  @override
  String auditUserPermsOn(String list) {
    return 'سُمح: $list';
  }

  @override
  String auditUserPermsOff(String list) {
    return 'مُنع: $list';
  }

  @override
  String auditUserDiscountMax(String percent) {
    return 'أقصى حسم: $percent%';
  }

  @override
  String get auditUserOwnerOnly => 'إجراء للمالك فقط';

  @override
  String get shiftSettingsCloseFirst => 'أغلق الوردية المفتوحة أولاً';

  @override
  String get deviceTitle => 'هذا الجهاز';

  @override
  String get deviceTileHint => 'اسمه وبادئة أرقامه';

  @override
  String get deviceName => 'اسم الجهاز';

  @override
  String get deviceNameHint => 'مثال: الكاشير 1';

  @override
  String get deviceNameNone => 'بدون اسم';

  @override
  String get deviceNameHelp =>
      'اسم تختاره لتميّز هذا الهاتف عن بقية هواتف المحل.';

  @override
  String get devicePrefix => 'بادئة الأرقام';

  @override
  String get devicePrefixNone => 'بدون';

  @override
  String get devicePrefixHelp =>
      'حتى 4 أحرف لاتينية أو أرقام، مثل B. توضع قبل أرقام الفواتير والمرتجعات وسندات القبض الجديدة على هذا الهاتف: B-123. الأرقام السابقة لا تتغيّر. اتركها فارغة لتبقى الأرقام بدون بادئة.';

  @override
  String get devicePrefixInvalid => 'أحرف لاتينية وأرقام فقط، 4 على الأكثر';

  @override
  String devicePrefixExample(String example) {
    return 'الأرقام الجديدة: $example';
  }

  @override
  String get deviceId => 'معرّف الجهاز';

  @override
  String get deviceIdCopy => 'نسخ';

  @override
  String get deviceIdCopied => 'تم نسخ معرّف الجهاز';

  @override
  String get deviceCashierLabel => 'الكاشير';

  @override
  String get deviceShowCashierName => 'اسم الكاشير';

  @override
  String get auditDeviceHub => 'تشغيل أو إيقاف المشاركة بين الأجهزة';

  @override
  String get auditDevicePair => 'إضافة جهاز إلى المحل';

  @override
  String get auditDeviceRevoke => 'إزالة جهاز من المحل';

  @override
  String get auditDeviceJoin => 'انضمام هذا الجهاز إلى محل';

  @override
  String get auditDeviceLeave => 'خروج هذا الجهاز من المحل';

  @override
  String get hubOnlyMessage =>
      'هذا يُغيَّر من الجهاز الرئيسي فقط. افتحه من هناك.';

  @override
  String get hubOnlyCredit =>
      'الديون تُسجَّل على الجهاز الرئيسي: البيع بالدين أو بدفعة جزئية أو ردّ المبلغ إلى الحساب يتم من هناك. هذا الجهاز يبيع نقداً بالكامل.';

  @override
  String get hubOnlyRenewal =>
      'تجديد بطاقة أو حساب الزبون — أو التراجع عن التجديد — يتم من الجهاز الرئيسي.';

  @override
  String get hubOnlyCardStock =>
      'مخزون البطاقات يُدار من الجهاز الرئيسي: تحميل الرموز وإلغاؤها وإرجاعها إلى المخزون يتم من هناك.';

  @override
  String get hubOnlyOtherDevice =>
      'هذه الفاتورة صدرت من جهاز آخر. إلغاؤها أو إرجاع أصنافها يتم من الجهاز الرئيسي.';

  @override
  String get hubOnlyDeleteInvoices =>
      'حذف الفواتير يتم من الجهاز الرئيسي فقط. هذا الجهاز يحتفظ بالنسخة التي يرسلها الجهاز الرئيسي.';

  @override
  String get hubOnlyBanner => 'يُغيَّر من الجهاز الرئيسي فقط';

  @override
  String get pairedNoRestore =>
      'هذا الجهاز يشارك بياناته مع أجهزة المحل الأخرى. لا يمكن استعادة نسخة احتياطية هنا: الأجهزة الأخرى لن تعلم بها. أزِل الأجهزة الأخرى أولاً (أو أخرِج هذا الجهاز من المحل) ثم استعِد النسخة.';

  @override
  String get pairedNoArchive =>
      'هذا الجهاز يشارك بياناته مع أجهزة المحل الأخرى. لا يمكن أرشفة سنة هنا: الأجهزة الأخرى ستحتفظ بفواتيرها. أزِل الأجهزة الأخرى أولاً (أو أخرِج هذا الجهاز من المحل) ثم أرشِف.';

  @override
  String get syncHubNoticeTitle => 'سوقي — الجهاز الرئيسي';

  @override
  String get syncHubNoticeText =>
      'أجهزة المحل الأخرى تتزامن مع هذا الهاتف عبر الواي فاي.';

  @override
  String get syncHubNoticeChannel => 'الأجهزة والمزامنة';

  @override
  String get syncDevicesTitle => 'الأجهزة والمزامنة';

  @override
  String get syncPinReason => 'أدخل رمز PIN لإدارة أجهزة المحل.';

  @override
  String get syncTileAlone => 'هذا الهاتف يعمل وحده';

  @override
  String get syncTileHub => 'هذا الهاتف هو الجهاز الرئيسي';

  @override
  String get syncTileClient => 'هذا الهاتف يأخذ بيانات المحل من الجهاز الرئيسي';

  @override
  String get syncLanOnlyNote =>
      'سوقي يتواصل فقط مع الأجهزة الموجودة في محلك، ولا يتصل بالإنترنت أبداً.';

  @override
  String get syncAloneTitle => 'استخدم سوقي على أكثر من هاتف';

  @override
  String get syncAloneIntro =>
      'هاتف واحد يكون الجهاز الرئيسي للمحل: عليه بيانات المحل. الهواتف الأخرى تعرض هذه البيانات وتبيع نقداً. كل شيء يبقى على واي فاي المحل.';

  @override
  String get syncMakeHub => 'اجعل هذا الهاتف الجهاز الرئيسي';

  @override
  String get syncMakeHubHint =>
      'للهاتف الذي عليه منتجات المحل وأسعاره وزبائنه.';

  @override
  String get syncJoinShop => 'الانضمام إلى محل';

  @override
  String get syncJoinShopHint =>
      'لهاتف ثانٍ: يأخذ بيانات المحل من الجهاز الرئيسي.';

  @override
  String get syncOneDeviceTitle => 'الترخيص لجهاز واحد';

  @override
  String get syncOneDeviceText =>
      'ترخيص هذا المحل لجهاز واحد. لاستخدام سوقي على أكثر من هاتف، اطلب ترخيصاً لأجهزة أكثر.';

  @override
  String get syncMakeHubConfirmTitle => 'جعل هذا الهاتف الجهاز الرئيسي؟';

  @override
  String get syncMakeHubConfirmText =>
      'لا يتغير شيء على هذا الهاتف: يحتفظ بكل بياناته. هواتف المحل الأخرى ستأخذ بياناتها منه. ما دام يشارك، يبقى إشعار ظاهراً.';

  @override
  String get syncMakeHubConfirm => 'اجعله الرئيسي';

  @override
  String get syncNeedsLocalNetwork =>
      'يحتاج سوقي إلى إذن الهاتف للوصول إلى الأجهزة على واي فاي المحل. اسمح به ثم حاول مجدداً.';

  @override
  String syncHubListening(String address) {
    return 'الهواتف الأخرى تصل إليه على $address';
  }

  @override
  String get syncHubNoWifi =>
      'لا يوجد واي فاي: صِل هذا الهاتف بواي فاي المحل أو شغّل نقطة الاتصال فيه.';

  @override
  String get syncNotRunning => 'المزامنة لا تعمل. أغلق سوقي وافتحه من جديد.';

  @override
  String syncHubConnected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count جهاز متصل الآن',
      many: '$count جهازاً متصلاً الآن',
      few: '$count أجهزة متصلة الآن',
      two: 'جهازان متصلان الآن',
      one: 'جهاز واحد متصل الآن',
      zero: 'لا يوجد جهاز آخر متصل الآن',
    );
    return '$_temp0';
  }

  @override
  String syncSeats(int used, int max) {
    return 'الأجهزة المستخدمة: $used من $max';
  }

  @override
  String get syncSeatsFull =>
      'كل أجهزة ترخيصك مستخدمة. أزِل جهازاً لتضيف غيره.';

  @override
  String get syncDevicesSection => 'أجهزة المحل';

  @override
  String get syncThisDevice => 'هذا الجهاز';

  @override
  String get syncMainDevice => 'الجهاز الرئيسي';

  @override
  String get syncDeviceRemoved => 'أُزيل';

  @override
  String get syncDeviceNoName => 'جهاز بلا اسم';

  @override
  String syncDeviceNo(int number) {
    return 'الجهاز $number';
  }

  @override
  String syncDevicePrefix(String prefix) {
    return 'البادئة $prefix';
  }

  @override
  String syncDeviceApp(String version) {
    return 'سوقي $version';
  }

  @override
  String syncLastSeen(String when) {
    return 'آخر ظهور $when';
  }

  @override
  String get syncNeverSeen => 'لم يظهر بعد';

  @override
  String get syncAgoNow => 'الآن';

  @override
  String syncAgoMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'قبل $count دقيقة',
      many: 'قبل $count دقيقة',
      few: 'قبل $count دقائق',
      two: 'قبل دقيقتين',
      one: 'قبل دقيقة',
    );
    return '$_temp0';
  }

  @override
  String syncAgoHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'قبل $count ساعة',
      many: 'قبل $count ساعة',
      few: 'قبل $count ساعات',
      two: 'قبل ساعتين',
      one: 'قبل ساعة',
    );
    return '$_temp0';
  }

  @override
  String syncAgoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'قبل $count يوم',
      many: 'قبل $count يوماً',
      few: 'قبل $count أيام',
      two: 'قبل يومين',
      one: 'أمس',
    );
    return '$_temp0';
  }

  @override
  String get syncRemoveDevice => 'إزالة من المحل';

  @override
  String syncRemoveConfirmTitle(String name) {
    return 'إزالة «$name» من المحل؟';
  }

  @override
  String get syncRemoveConfirmText =>
      'يتوقف عن المزامنة. ما باعه يبقى عليه. ومكانه يصبح متاحاً من جديد لجهاز آخر.';

  @override
  String get syncRemoveConfirm => 'إزالة';

  @override
  String syncRemovedDone(String name) {
    return 'أُزيل «$name» من المحل.';
  }

  @override
  String get syncAddDevice => 'إضافة جهاز';

  @override
  String get syncAddNeedsWifi =>
      'لإضافة جهاز، صِل هذا الهاتف بواي فاي المحل أو شغّل نقطة الاتصال فيه.';

  @override
  String get syncKeepReachableTitle => 'أبقِ الجهاز الرئيسي متاحاً';

  @override
  String get syncKeepReachableText =>
      'الهواتف الأخرى لا تصلها التغييرات إلا وسوقي يعمل على هذا الهاتف، لذلك يجب أن يبقى إشعاره ظاهراً. إن كان في الهاتف موفّر بطارية يغلق التطبيقات، فاستثنِ سوقي منه.';

  @override
  String get syncStopSharing => 'إيقاف المشاركة';

  @override
  String get syncStopSharingHint => 'يعود هذا الهاتف ليعمل وحده، بكل بياناته.';

  @override
  String get syncStopBlockedTitle => 'أزِل الأجهزة الأخرى أولاً';

  @override
  String syncStopBlockedText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'ما زال $count جهاز آخر ضمن المحل. أزِلها من المحل أولاً ثم أوقف المشاركة.',
      many:
          'ما زال $count جهازاً آخر ضمن المحل. أزِلها من المحل أولاً ثم أوقف المشاركة.',
      few:
          'ما زالت $count أجهزة أخرى ضمن المحل. أزِلها من المحل أولاً ثم أوقف المشاركة.',
      two: 'ما زال جهازان آخران ضمن المحل. أزِلهما من المحل أولاً ثم أوقف المشاركة.',
      one: 'ما زال جهاز آخر واحد ضمن المحل. أزِله من المحل أولاً ثم أوقف المشاركة.',
    );
    return '$_temp0';
  }

  @override
  String get syncStopConfirmTitle => 'إيقاف المشاركة؟';

  @override
  String get syncStopConfirmText =>
      'يحتفظ هذا الهاتف بكل بياناته ويعود ليعمل وحده. لا يستطيع أي هاتف آخر أخذ بيانات المحل منه حتى تجعله الجهاز الرئيسي من جديد.';

  @override
  String syncClientHub(String name) {
    return 'الجهاز الرئيسي: $name';
  }

  @override
  String syncHubAddress(String address) {
    return 'العنوان: $address';
  }

  @override
  String get syncStateSearching =>
      'جارٍ البحث عن الجهاز الرئيسي على الواي فاي…';

  @override
  String get syncStateConnecting => 'جارٍ الاتصال بالجهاز الرئيسي…';

  @override
  String get syncStateSyncing => 'جارٍ جلب تغييرات المحل…';

  @override
  String get syncStateUpToDate => 'مطابق للجهاز الرئيسي.';

  @override
  String get syncStateOffline =>
      'تعذّر الوصول إلى الجهاز الرئيسي الآن. هذا الهاتف يواصل البيع ويحاول من جديد تلقائياً. تأكد أن الهاتفين على واي فاي المحل.';

  @override
  String get syncProblemRemoved =>
      'أُزيل هذا الهاتف من المحل على الجهاز الرئيسي، فلم تعد تصله التغييرات. لاستخدامه في المحل من جديد: غادر المحل ثم انضم مرة أخرى.';

  @override
  String get syncProblemNotKnown =>
      'الجهاز الرئيسي لا يعرف هذا الهاتف. ربما أُعيد إعداده أو أوقف المشاركة. غادر المحل ثم انضم مرة أخرى.';

  @override
  String get syncProblemBehind =>
      'غاب هذا الهاتف طويلاً ففاتته تغييرات كثيرة. غادر المحل ثم انضم مرة أخرى ليأخذ نسخة جديدة.';

  @override
  String get syncProblemUpdate =>
      'إصدار سوقي على هذا الهاتف يختلف عنه على الجهاز الرئيسي. حدّث سوقي على الأقدم منهما ثم اضغط «مزامنة الآن».';

  @override
  String get syncProblemRechecking => 'جارٍ سؤال الجهاز الرئيسي من جديد…';

  @override
  String syncLastSynced(String ago, String time) {
    return 'آخر مزامنة $ago ($time)';
  }

  @override
  String get syncNeverSynced => 'لم تتم المزامنة بعد';

  @override
  String syncWaitingRows(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تغيير بانتظار التطبيق',
      many: '$count تغييراً بانتظار التطبيق',
      few: '$count تغييرات بانتظار التطبيق',
      two: 'تغييران بانتظار التطبيق',
      one: 'تغيير واحد بانتظار التطبيق',
    );
    return '$_temp0';
  }

  @override
  String get syncNow => 'مزامنة الآن';

  @override
  String get syncLeaveShop => 'مغادرة المحل';

  @override
  String get syncLeaveShopHint => 'يعود هذا الهاتف ليعمل وحده ويحتفظ بما عليه.';

  @override
  String get syncLeaveConfirmTitle => 'مغادرة المحل؟';

  @override
  String get syncLeaveConfirmText =>
      'يحتفظ هذا الهاتف بنسخة المحل التي عليه الآن وبالمبيعات التي أجراها. يعود هاتفاً يعمل وحده ولا تصله بعد ذلك تغييرات الجهاز الرئيسي.';

  @override
  String get syncLeaveConfirm => 'مغادرة';

  @override
  String get syncAddScanHint =>
      'على الهاتف الآخر افتح الإعدادات ← الأجهزة والمزامنة ← الانضمام إلى محل، وامسح هذا الرمز.';

  @override
  String get syncAddTypedTitle => 'أو اكتبه على الهاتف الآخر';

  @override
  String get syncAddressLabel => 'العنوان';

  @override
  String get syncPortLabel => 'المنفذ';

  @override
  String get syncCodeLabel => 'الرمز';

  @override
  String syncAddExpiresIn(String time) {
    return 'يعمل هذا الرمز لمدة $time أخرى، ولجهاز واحد.';
  }

  @override
  String get syncAddExpired => 'انتهت صلاحية هذا الرمز. أنشئ رمزاً جديداً.';

  @override
  String get syncAddUsed =>
      'استُخدم هذا الرمز لكن لم يُضف أي جهاز. أنشئ رمزاً جديداً للمحاولة من جديد.';

  @override
  String syncAddCopying(String name) {
    return 'جارٍ إرسال بيانات المحل إلى «$name»… أبقِ الهاتفين مفتوحين.';
  }

  @override
  String syncAddNotAdded(String name) {
    return 'لم يُضف «$name».';
  }

  @override
  String syncAddAdded(String name) {
    return 'أُضيف «$name» إلى المحل.';
  }

  @override
  String get syncNewCode => 'رمز جديد';

  @override
  String syncApproveTitle(String name) {
    return 'إضافة «$name» إلى هذا المحل؟';
  }

  @override
  String syncApproveTitleModel(String name, String model) {
    return 'إضافة «$name» ($model) إلى هذا المحل؟';
  }

  @override
  String get syncApproveText =>
      'سيأخذ نسخة من بيانات المحل ويستطيع البيع نقداً. لا تُضف إلا هاتفاً تعرفه.';

  @override
  String get syncApproveAdd => 'إضافة';

  @override
  String get syncApproveDeny => 'لا تُضف';

  @override
  String get syncJoinIntro =>
      'على الجهاز الرئيسي افتح الإعدادات ← الأجهزة والمزامنة ← إضافة جهاز. ثم امسح الرمز الذي يعرضه.';

  @override
  String get syncJoinScan => 'مسح الرمز';

  @override
  String get syncJoinType => 'كتابة الرمز بدل المسح';

  @override
  String get syncJoinTypeHint => 'اكتب ما يعرضه الجهاز الرئيسي تحت الرمز.';

  @override
  String get syncJoinPortHint => 'اتركه فارغاً ما لم يعرض الجهاز الرئيسي غيره';

  @override
  String get syncJoinNotACode =>
      'هذا ليس رمز الجهاز الرئيسي. امسح الرمز المعروض في «إضافة جهاز».';

  @override
  String get syncJoinTypedInvalid =>
      'تحقق من العنوان والرمز: هناك شيء غير صحيح.';

  @override
  String get syncJoinConfirmTitle => 'استبدال بيانات هذا الهاتف؟';

  @override
  String get syncJoinConfirmText =>
      'الانضمام يستبدل بيانات هذا الهاتف ببيانات المحل. أولاً تُؤخذ نسخة احتياطية كاملة من هذا الهاتف وتُحفظ في Download/Souqi/Backups. الإلغاء يُبقي كل شيء كما هو.';

  @override
  String get syncJoinBackUpAndJoin => 'انسخ احتياطياً وانضم';

  @override
  String get syncJoinBackupSavedTitle => 'حُفظت النسخة الاحتياطية';

  @override
  String get syncJoinBackupSavedText =>
      'كل ما كان على هذا الهاتف موجود في هذا الملف، في Download/Souqi/Backups. احتفظ بكلمة مروره. «متابعة» تستبدل بيانات هذا الهاتف ببيانات المحل، والإلغاء يُبقي كل شيء كما هو.';

  @override
  String get syncJoinBackupFailed =>
      'تعذّر أخذ النسخة الاحتياطية، فلم ينضم هذا الهاتف. لم يتغير شيء.';

  @override
  String get syncJoinProgressTitle => 'جارٍ الانضمام إلى المحل';

  @override
  String get syncJoinStepAsking =>
      'بانتظار الضغط على «إضافة» في الجهاز الرئيسي';

  @override
  String get syncJoinStepCopying => 'جلب بيانات المحل';

  @override
  String syncJoinStepCopyingPercent(int percent) {
    return 'جلب بيانات المحل — $percent%';
  }

  @override
  String get syncJoinStepChecking => 'التحقق من النسخة';

  @override
  String get syncJoinStepReplacing => 'استبدال بيانات هذا الهاتف';

  @override
  String get syncJoinKeepOpen => 'أبقِ الهاتفين مفتوحين وقريبين من بعضهما.';

  @override
  String get syncJoinFailNotFound =>
      'لم يُجب الجهاز الرئيسي. قد يكون الرمز خاطئاً أو منتهياً، أو أن الهاتفين ليسا على الواي فاي نفسه. لم يتغير شيء على هذا الهاتف.';

  @override
  String get syncJoinFailDeclined =>
      'لم يُضف الجهاز الرئيسي هذا الهاتف. لم يتغير شيء على هذا الهاتف.';

  @override
  String get syncJoinFailFull =>
      'لا يوجد في المحل مكان متاح لجهاز آخر. أزِل جهازاً من الجهاز الرئيسي، أو اطلب ترخيصاً لأجهزة أكثر. لم يتغير شيء على هذا الهاتف.';

  @override
  String get syncJoinFailVersion =>
      'إصدار سوقي على هذا الهاتف يختلف عنه على الجهاز الرئيسي. حدّث سوقي على الأقدم منهما وحاول مجدداً. لم يتغير شيء على هذا الهاتف.';

  @override
  String get syncJoinFailLost =>
      'انقطع الاتصال قبل وصول بيانات المحل. لم يتغير شيء على هذا الهاتف. أبقِ الهاتفين قريبين وحاول مجدداً.';

  @override
  String get syncJoinFailOther =>
      'لم ينجح الانضمام. لم يتغير شيء على هذا الهاتف.';

  @override
  String get syncJoinAlreadyPaired => 'هذا الهاتف تابع لمحل بالفعل.';

  @override
  String get syncJoinedTitle => 'انضم هذا الهاتف إلى المحل';

  @override
  String syncJoinedText(String shop) {
    return 'هذا الهاتف يعرض الآن بيانات «$shop» ويبيع نقداً. ما كان عليه من قبل موجود في النسخة الاحتياطية في Download/Souqi/Backups.';
  }

  @override
  String get syncJoinedTextNoName =>
      'هذا الهاتف يعرض الآن بيانات المحل ويبيع نقداً. ما كان عليه من قبل موجود في النسخة الاحتياطية في Download/Souqi/Backups.';

  @override
  String get syncJoinFailedTitle => 'لم ينجح الانضمام';

  @override
  String get syncJoinFailedText =>
      'تعذّر استبدال بيانات هذا الهاتف، فأُعيد كل شيء كما كان. لم يُفقد شيء.';

  @override
  String get syncChipSynced => 'تمت المزامنة';

  @override
  String get syncChipSyncing => 'جارٍ المزامنة…';

  @override
  String get syncChipOffline => 'غير متصل';

  @override
  String get syncChipAttention => 'يحتاج انتباهك';

  @override
  String syncChipHub(int count) {
    return 'الجهاز الرئيسي · المتصل: $count';
  }

  @override
  String get syncAddConnecting => 'هاتف يطلب الانضمام…';

  @override
  String get auditLinkRepair => 'حذف روابط قديمة في السجل (تحديث التطبيق)';

  @override
  String auditDetailLinks(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رابط',
      many: '$count رابطاً',
      few: '$count روابط',
      two: 'رابطان',
      one: 'رابط واحد',
    );
    return '$_temp0';
  }

  @override
  String get hubOnlyCardCodes =>
      'هذا الجهاز يبيع البطاقات التي يسلّمها له الجهاز الرئيسي. تحميل المخزون وإدارته من الجهاز الرئيسي.';

  @override
  String get hubOnlySettingsDetail =>
      'الإعدادات الباهتة تخصّ المحل كله. إعدادات هذا الجهاز نفسه — الطابعة واللغة والنسخ الاحتياطي — تُغيَّر من هنا.';

  @override
  String get hubOnlyPinChoose =>
      'رمز قفل المحل يُختار من الجهاز الرئيسي. اختَر رمزاً هناك أولاً.';

  @override
  String get hubOnlyPinForgot => 'نسيت الرمز؟ يُعاد ضبطه من الجهاز الرئيسي.';

  @override
  String get reportDeviceAll => 'كل الأجهزة';

  @override
  String reportDeviceRemoved(String device) {
    return '$device (أُزيل)';
  }

  @override
  String reportDeviceLine(String device) {
    return 'الجهاز: $device';
  }

  @override
  String get reportDeviceOwnNote =>
      'أرقام هذا الهاتف فقط. أرقام المحل كله على الجهاز الرئيسي.';

  @override
  String get reportDeviceShiftsNote =>
      'ورديات هذا الهاتف فقط. ورديات كل الأجهزة على الجهاز الرئيسي.';

  @override
  String get reportDeviceBalancesNote =>
      'أرصدة المحل كله كما وصلت إلى هذا الهاتف آخر مرة من الجهاز الرئيسي.';

  @override
  String get reportDeviceDebtorsNote =>
      'الزبائن الذين لهم قيود سُجّلت على هذا الجهاز. كل رصيد هو رصيد الزبون الكامل في المحل.';

  @override
  String get reportDeviceDebtStatsNote =>
      'الدين الجديد والدفعات لهذا الجهاز. ما على الزبائن هو للمحل كله.';

  @override
  String get reportDeviceArchivedNote =>
      'الأيام المؤرشفة لا تُحسب عند اختيار جهاز واحد.';

  @override
  String get auditSyncConflict => 'جهازان عدّلا الشيء نفسه';

  @override
  String get auditSyncDuplicate => 'باركود أو رمز مستخدم من قبل — لم يُحفظ';

  @override
  String get auditSyncDropped => 'لم يُحفظ: يتبع لشيء حُذف من الجهاز الرئيسي';

  @override
  String get auditSyncOverLimit => 'بيع بالدين من جهاز آخر تجاوز الحد';

  @override
  String get auditHubAbsenceExtend => 'تمديد البيع بدون الجهاز الرئيسي';

  @override
  String get auditBackupHandover =>
      'النسخ الاحتياطي التلقائي صار على الجهاز الرئيسي';

  @override
  String get auditDeviceUnsentLost => 'جهاز خرج وعليه عمل لم يُرفع';

  @override
  String get hubOnlyNeedsHub =>
      'هذه الفاتورة وصلت إلى الجهاز الرئيسي. لتصحيحها أو إلغائها يجب أن يكون هذا الجهاز متصلاً بالجهاز الرئيسي الآن (نفس شبكة الواي فاي).';

  @override
  String syncUpChipWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سجل بالانتظار',
      many: '$count سجلاً بالانتظار',
      few: '$count سجلات بالانتظار',
      two: 'سجلان بالانتظار',
      one: 'سجل واحد بالانتظار',
    );
    return '$_temp0';
  }

  @override
  String syncUpWaitingToUpload(int count) {
    return 'بانتظار الرفع إلى الجهاز الرئيسي: $count';
  }

  @override
  String get syncUpAllOnHub => 'كل شيء موجود على الجهاز الرئيسي';

  @override
  String syncUpLastUpload(String ago, String time) {
    return 'آخر رفع كامل $ago ($time)';
  }

  @override
  String syncUpDevicePending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سجل بانتظار الرفع',
      many: '$count سجلاً بانتظار الرفع',
      few: '$count سجلات بانتظار الرفع',
      two: 'سجلان بانتظار الرفع',
      one: 'سجل واحد بانتظار الرفع',
    );
    return '$_temp0';
  }

  @override
  String get syncUpDeviceAllUploaded => 'تم رفع كل شيء';

  @override
  String get syncUpDeviceUnknown =>
      'لا يُعرف بعد ما لم يُرفع — حدِّث سوقي على ذلك الجهاز';

  @override
  String syncUpDeviceHeld(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سجل وصلت ناقصة وتنتظر البقية',
      many: '$count سجلاً وصلت ناقصة وتنتظر البقية',
      few: '$count سجلات وصلت ناقصة وتنتظر البقية',
      two: 'سجلان وصلا ناقصين وينتظران البقية',
      one: 'سجل واحد وصل ناقصاً وينتظر البقية',
    );
    return '$_temp0';
  }

  @override
  String get syncUpChecking => 'جارٍ التحقق مما بقي على هذا الجهاز إرساله…';

  @override
  String syncUpRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجل على «$name» لم تصل إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فلن تدخل في دفاتر المحل.',
      many:
          '$count سجلاً على «$name» لم تصل إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فلن تدخل في دفاتر المحل.',
      few:
          '$count سجلات على «$name» لم تصل إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فلن تدخل في دفاتر المحل.',
      two:
          'سجلان على «$name» لم يصلا إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فلن يدخلا في دفاتر المحل.',
      one:
          'سجل واحد على «$name» لم يصل إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فلن يدخل في دفاتر المحل.',
    );
    return '$_temp0';
  }

  @override
  String syncUpRemoveHeard(String when) {
    return 'آخر اتصال للجهاز كان $when؛ وما باعه بعد ذلك غير محسوب هنا وسيضيع أيضاً.';
  }

  @override
  String get syncUpRemoveNotConnected =>
      'الجهاز غير متصل الآن؛ وما باعه منذ آخر مزامنة غير محسوب هنا وسيضيع أيضاً.';

  @override
  String syncUpRemoveUnknown(String name) {
    return 'لا يُعرف كم على «$name» من سجلات لم تصل إلى الجهاز الرئيسي. إذا أزلت الجهاز الآن فكل ما لم يرسله لن يدخل في دفاتر المحل.';
  }

  @override
  String syncUpRemoveNotHere(String name) {
    return '«$name» غير متصل الآن فلا يمكن سؤاله. في آخر اتصال له كان قد أرسل كل شيء.';
  }

  @override
  String get syncUpLostTick =>
      'أفهم ذلك: ما لم يصل إلى الجهاز الرئيسي يضيع على المحل.';

  @override
  String get syncUpRemoveAnyway => 'إزالة على أي حال';

  @override
  String get syncUpLeaveBlockedTitle => 'لم يصل كل شيء إلى الجهاز الرئيسي';

  @override
  String syncUpLeaveUnsent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجل لم تصل إلى الجهاز الرئيسي بعد. إذا غادر هذا الهاتف المحل الآن فلن تدخل في دفاتر المحل.',
      many:
          '$count سجلاً لم تصل إلى الجهاز الرئيسي بعد. إذا غادر هذا الهاتف المحل الآن فلن تدخل في دفاتر المحل.',
      few:
          '$count سجلات لم تصل إلى الجهاز الرئيسي بعد. إذا غادر هذا الهاتف المحل الآن فلن تدخل في دفاتر المحل.',
      two: 'سجلان لم يصلا إلى الجهاز الرئيسي بعد. إذا غادر هذا الهاتف المحل الآن فلن يدخلا في دفاتر المحل.',
      one: 'سجل واحد لم يصل إلى الجهاز الرئيسي بعد. إذا غادر هذا الهاتف المحل الآن فلن يدخل في دفاتر المحل.',
    );
    return '$_temp0';
  }

  @override
  String get syncUpLeaveHow =>
      'ضع هذا الهاتف على واي فاي المحل قرب الجهاز الرئيسي واضغط «مزامنة الآن». يمكنه المغادرة فور وصول كل شيء.';

  @override
  String get syncUpLeaveAllSent =>
      'وصل كل شيء إلى الجهاز الرئيسي الآن. يمكن لهذا الهاتف مغادرة المحل.';

  @override
  String get syncUpLeaveAnyway => 'مغادرة على أي حال';

  @override
  String get syncUpLeavePinReason =>
      'أدخل رمز PIN لمغادرة المحل دون رفع كل شيء.';

  @override
  String get syncUpEntryNeedsHub =>
      'هذه الحركة وصلت إلى الجهاز الرئيسي. لعكسها يجب أن يكون هذا الجهاز متصلاً بالجهاز الرئيسي الآن (نفس شبكة الواي فاي).';

  @override
  String get hubAbsenceBlockedTitle => 'البيع متوقف على هذا الجهاز';

  @override
  String hubAbsenceBlocked(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ $days يوم.',
      many: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ $days يوماً.',
      few: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ $days أيام.',
      two: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ يومين.',
      one: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ يوم واحد.',
      zero: 'هذا الجهاز لم يتصل بالجهاز الرئيسي منذ مدة طويلة.',
    );
    return '$_temp0 صِله بشبكة الواي فاي في المحل، أو اطلب من المالك.';
  }

  @override
  String get hubAbsenceBlockedDetail =>
      'لا يضيع شيء: كل ما على هذا الجهاز يبقى ويمكن فتحه وطباعته ونسخه احتياطياً، وما لم يُرسَل بعد يصل إلى الجهاز الرئيسي فور اتصال الجهازين.';

  @override
  String hubAbsenceExtendAction(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'المالك: السماح بـ $days يوم إضافي',
      many: 'المالك: السماح بـ $days يوماً إضافياً',
      few: 'المالك: السماح بـ $days أيام إضافية',
      two: 'المالك: السماح بيومين إضافيين',
      one: 'المالك: السماح بيوم واحد إضافي',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceExtendReason =>
      'أدخل الرمز للسماح لهذا الجهاز بالبيع دون الجهاز الرئيسي.';

  @override
  String get hubAbsenceExtendConfirmTitle =>
      'السماح لهذا الجهاز بمتابعة البيع؟';

  @override
  String hubAbsenceExtendConfirm(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'سيبيع هذا الجهاز $days يوم إضافي دون الجهاز الرئيسي.',
      many: 'سيبيع هذا الجهاز $days يوماً إضافياً دون الجهاز الرئيسي.',
      few: 'سيبيع هذا الجهاز $days أيام إضافية دون الجهاز الرئيسي.',
      two: 'سيبيع هذا الجهاز يومين إضافيين دون الجهاز الرئيسي.',
      one: 'سيبيع هذا الجهاز يوماً واحداً إضافياً دون الجهاز الرئيسي.',
    );
    return '$_temp0 يُكتب ذلك في سجل النشاط.';
  }

  @override
  String get hubAbsenceExtendConfirmYes => 'سماح';

  @override
  String hubAbsenceExtendDone(String date) {
    return 'يمكن لهذا الجهاز البيع حتى $date.';
  }

  @override
  String hubAbsenceCountdown(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'بقي $days يوم: صِل هذا الجهاز بالجهاز الرئيسي.',
      many: 'بقي $days يوماً: صِل هذا الجهاز بالجهاز الرئيسي.',
      few: 'بقيت $days أيام: صِل هذا الجهاز بالجهاز الرئيسي.',
      two: 'بقي يومان: صِل هذا الجهاز بالجهاز الرئيسي.',
      one: 'بقي يوم واحد: صِل هذا الجهاز بالجهاز الرئيسي.',
      zero: 'اليوم الأخير: صِل هذا الجهاز بالجهاز الرئيسي اليوم وإلا توقف عن البيع.',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceDismiss => 'إخفاء لهذا اليوم';

  @override
  String get hubAbsenceSettingsSection => 'أجهزة المحل الأخرى';

  @override
  String get hubAbsenceSettingTitle => 'إيقاف البيع دون الجهاز الرئيسي';

  @override
  String get hubAbsenceSettingHint =>
      'الجهاز الذي لم يتصل بالجهاز الرئيسي هذه المدة يتوقف عن البيع إلى أن يتصل من جديد. يمكن للمالك السماح بأيام إضافية على ذلك الجهاز.';

  @override
  String get creditOfflineRuleTitle => 'البيع بالدين فوق الحد';

  @override
  String get creditOfflineRuleHint =>
      'عندما تتجاوز فاتورة حد دين الزبون، على كل جهاز، متصلاً كان أم لا. مع الموافقة، الجهاز الذي لم يزامن منذ أكثر من ساعة يطلبها أيضاً لكل بيع بالدين لزبون له حد.';

  @override
  String get creditOfflineRuleWarn => 'تنبيه فقط';

  @override
  String get creditOfflineRuleStrict => 'طلب موافقة مدير';

  @override
  String creditOfflineBalanceAsOf(String time) {
    return 'الرصيد كما كان $time — هذا الجهاز غير متصل';
  }

  @override
  String get creditOfflineBalanceUnknown =>
      'هذا الجهاز غير متصل — قد يكون الرصيد قديماً';

  @override
  String get creditOfflineApprovalNotice =>
      'هذا الجهاز لم يزامن منذ أكثر من ساعة. البيع بالدين لهذا الزبون يحتاج موافقة مدير.';

  @override
  String get creditOfflineApproveAndSave => 'موافقة وحفظ';

  @override
  String get creditOfflinePinReason =>
      'أدخل الرمز للبيع بالدين وهذا الجهاز غير متصل.';

  @override
  String get creditOfflineConfirmTitle => 'البيع بالدين دون اتصال؟';

  @override
  String get auditDetailOfflineRule => 'جهاز غير متصل: تمت الموافقة';

  @override
  String auditDetailUntil(String date) {
    return 'حتى $date';
  }

  @override
  String get clientJobsReportNote =>
      'تقرير الديون اليومي يُعَدّ على الجهاز الرئيسي، فعنده أرقام المحل كله. لا يعمل على هذا الجهاز.';

  @override
  String get clientJobsSummaryNote =>
      'الملخص اليومي يصدر من الجهاز الرئيسي، فعنده أرقام المحل كله. لا يعمل على هذا الجهاز.';

  @override
  String get clientJobsRunsOnMain => 'يعمل على الجهاز الرئيسي';

  @override
  String get clientJobsBackupNote =>
      'النسخ الاحتياطي التلقائي يعمل على الجهاز الرئيسي. هذا الجهاز ينسخ نفسه فقط ما دامت عليه مبيعات لم تصل إلى الجهاز الرئيسي.';

  @override
  String clientJobsBackupWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عملية لم تصل إلى الجهاز الرئيسي — النسخ ما زال يعمل',
      many: '$count عملية لم تصل إلى الجهاز الرئيسي — النسخ ما زال يعمل',
      few: '$count عمليات لم تصل إلى الجهاز الرئيسي — النسخ ما زال يعمل',
      two: 'عمليتان لم تصلا إلى الجهاز الرئيسي — النسخ ما زال يعمل',
      one: 'عملية واحدة لم تصل إلى الجهاز الرئيسي — النسخ ما زال يعمل',
    );
    return '$_temp0';
  }

  @override
  String get clientJobsBackupDone =>
      'كل شيء وصل إلى الجهاز الرئيسي — النسخ التلقائي متوقف هنا';

  @override
  String devicePrefixTaken(String prefix) {
    return 'جهاز في المحل يستخدم $prefix أو استخدمها من قبل. اختر بادئة مختلفة.';
  }

  @override
  String leaseNoneHere(String name) {
    return '$name: لم تبقَ بطاقات على هذا الجهاز. تصله بطاقات جديدة عند اتصاله بالجهاز الرئيسي.';
  }

  @override
  String leaseShortHere(String name, String wanted, String available) {
    return '«$name»: المطلوب $wanted وعلى هذا الجهاز $available';
  }

  @override
  String get leaseNoneHereShort => 'لا بطاقات على هذا الجهاز';

  @override
  String leaseHere(String count) {
    return 'على هذا الجهاز: $count';
  }

  @override
  String get hubOnlyBeingCorrected =>
      'جهاز آخر في المحل لم ينتهِ من هذه الحركة بعد. حاول مجدداً بعد أن يتصل ذلك الجهاز.';

  @override
  String get auditCodeLease => 'تسليم بطاقات لجهاز';

  @override
  String get auditCodeLeaseReturn => 'إعادة بطاقات من جهاز';

  @override
  String get auditCodeLeaseRecall => 'إيقاف أو استئناف تسليم البطاقات لجهاز';

  @override
  String get auditCodeLeaseFrozen => 'تجميد بطاقات مع جهاز أُزيل';

  @override
  String get auditCodeLeaseRelease =>
      'تحرير البطاقات المجمّدة إلى الجهاز الرئيسي';

  @override
  String get auditCodeLeaseKeep => 'إبقاء البطاقات مجمّدة';

  @override
  String get auditCodeLateSale => 'تسجيل مبيعات بطاقات لجهاز أُزيل';

  @override
  String get auditCodeSoldTwice => 'بطاقة بيعت مرتين';

  @override
  String get auditSyncProductKept => 'الإبقاء على منتج محذوف: بيع على جهاز آخر';

  @override
  String get auditSyncSoldDeleted => 'بيع منتج محذوف على الجهاز الرئيسي';

  @override
  String get auditReviewDecision => 'قائمة المراجعة: قرار';

  @override
  String get devicePrefixNeedsHub =>
      'البادئة يمنحها الجهاز الرئيسي. صِل هذا الجهاز بالجهاز الرئيسي ثم غيّرها.';

  @override
  String get reverseHeldElsewhere =>
      'جهاز آخر لم ينتهِ من هذه الحركة بعد. حاول مجدداً بعد أن يتصل بالجهاز الرئيسي.';

  @override
  String reverseHeldBy(String name) {
    return '«$name» لم ينتهِ من هذه الحركة بعد. حاول مجدداً بعد أن يتصل بالجهاز الرئيسي.';
  }

  @override
  String get reverseAlreadyDone => 'هذه الحركة عُكست من قبل على جهاز آخر.';

  @override
  String syncStopCodesText(String count) {
    return 'بطاقات مجمّدة مع أجهزة أُزيلت: $count. تعود بطاقاتٍ لهذا الهاتف. إذا كان أحد تلك الأجهزة ما زال يبيع فستُباع البطاقة نفسها مرتين.';
  }

  @override
  String syncRemoveCodesText(String count, String name) {
    return 'بطاقات غير مباعة ما زالت مع «$name»: $count. تُجمَّد — لا يبيعها أحد — حتى تقرر بشأنها من مخزون البطاقات.';
  }

  @override
  String get reviewFieldName => 'الاسم';

  @override
  String get reviewFieldPrice => 'السعر';

  @override
  String get reviewFieldCost => 'التكلفة';

  @override
  String get reviewFieldLimit => 'حد الدين';

  @override
  String get reviewFieldBarcode => 'الباركود';

  @override
  String get reviewFieldCode => 'الرمز';

  @override
  String get reviewFieldPhone => 'الهاتف';

  @override
  String get reviewFieldOther => 'تفاصيل أخرى';

  @override
  String get reviewListSeparator => '، ';

  @override
  String get reviewNameless => '(بلا اسم)';

  @override
  String reviewConflictTitle(String label) {
    return '«$label» عُدّل على جهازين';
  }

  @override
  String reviewConflictText(String fields) {
    return 'اعتُمد التعديل الأحدث. ما خسر: $fields.';
  }

  @override
  String get reviewConflictRestore => 'أعد ما خسر';

  @override
  String reviewDuplicateTitle(String label) {
    return '«$label» حُفظ من دون قيمة';
  }

  @override
  String reviewDuplicateText(String field, String value) {
    return '$field $value مستخدم في سجل آخر، فحُفظ هذا من دونه.';
  }

  @override
  String get reviewDuplicateRestore => 'أعطه لهذا';

  @override
  String reviewOverLimitTitle(String customer) {
    return '«$customer» تجاوز حد الدين';
  }

  @override
  String reviewOverLimitText(String balance, String limit) {
    return 'اجتمعت مبيعات بالدين من أكثر من جهاز. الرصيد: $balance · الحد: $limit';
  }

  @override
  String reviewProductKeptTitle(String name) {
    return '«$name» حُذف هنا وبيع على جهاز آخر';
  }

  @override
  String get reviewProductKeptText =>
      'أُبقي المنتج كي يبقى البيع صحيحاً، وأُوقف بيعه.';

  @override
  String get reviewProductKeptRestore => 'أعده إلى البيع';

  @override
  String reviewSoldDeletedTitle(String name) {
    return '«$name» بيع بعد حذفه';
  }

  @override
  String get reviewSoldDeletedText =>
      'البيع قائم. المنتج لم يعد في قائمة المنتجات.';

  @override
  String reviewExtendTitle(String name) {
    return '«$name» واصل البيع من دون الجهاز الرئيسي';
  }

  @override
  String reviewExtendText(String date) {
    return 'سُمح له بالبيع حتى $date.';
  }

  @override
  String reviewApprovedBy(String name) {
    return 'بموافقة $name.';
  }

  @override
  String reviewFrozenTitle(String name) {
    return 'بطاقات مجمّدة مع «$name»';
  }

  @override
  String leaseFrozenText(String count) {
    return 'أُزيل قبل التمكن من الوصول إليه. البطاقات التي كانت معه: $count. جُمّدت لأنه ربما باع بعضها.';
  }

  @override
  String get leaseRelease => 'حرّرها إلى هذا الجهاز';

  @override
  String get leaseKeepFrozen => 'أبقِها مجمّدة';

  @override
  String reviewTwiceTitle(String name) {
    return 'بطاقة من «$name» بيعت مرتين';
  }

  @override
  String reviewTwiceText(String first, String second) {
    return 'الفاتورتان $first و$second. البيع الأول هو المثبت في الدفاتر؛ سوِّ الثاني مع الزبون.';
  }

  @override
  String get leaseReleaseTitle => 'تحرير البطاقات المجمّدة؟';

  @override
  String get leaseKeepTitle => 'إبقاء البطاقات مجمّدة؟';

  @override
  String leaseReleaseText(String name) {
    return 'تعود بطاقاتٍ لهذا الجهاز ويمكن بيعها. إذا كان «$name» قد باع بعضها وهو بعيد فستُباع تلك البطاقات مرتين — يخبرك التطبيق إذا عاد ذلك الجهاز للاتصال. حرّرها فقط إذا ضاع الجهاز نهائياً أو أُعيد ضبطه.';
  }

  @override
  String leaseKeepText(String name) {
    return 'لا يبيعها أحد. إذا عاد «$name» للاتصال تُسجَّل البطاقات التي باعها مباعةً. يمكنك تحرير الباقي لاحقاً من مخزون البطاقات.';
  }

  @override
  String get leasePinReason => 'أدخل الرمز لاتخاذ قرار بشأن البطاقات المجمّدة.';

  @override
  String get leaseReleasedSnack => 'عادت البطاقات إلى مخزون هذا الجهاز';

  @override
  String get leaseKeptSnack => 'البطاقات تبقى مجمّدة';

  @override
  String get reviewTitle => 'للمراجعة';

  @override
  String get reviewHomeText => 'ما قرره التطبيق عند التقاء عمل الأجهزة';

  @override
  String get reviewEmpty =>
      'لا شيء للمراجعة.\n\nعندما يعدّل جهازان الشيء نفسه يظهر هنا ما قرره التطبيق.';

  @override
  String get reviewIntro =>
      'ما قرره التطبيق وحده عند التقاء عمل الأجهزة. أبقِه كما هو، أو أعد ما خسر.';

  @override
  String get reviewKeptSnack => 'أُبقي كما هو';

  @override
  String get reviewRestoredSnack => 'أُعيد. يصل إلى كل الأجهزة.';

  @override
  String get reviewGoneSnack => 'لم يعد موجوداً. أُزيل من القائمة.';

  @override
  String get reviewRefusedSnack =>
      'تعذّرت الإعادة: القيمة مستخدمة في مكان آخر.';

  @override
  String reviewDeviceLine(String name) {
    return 'الجهاز: $name';
  }

  @override
  String get reviewSeen => 'حسناً';

  @override
  String get reviewKeep => 'أبقِه';

  @override
  String leaseTakeBackTitle(String name) {
    return 'سحب البطاقات من «$name»؟';
  }

  @override
  String get leaseTakeBackText =>
      'تعود البطاقات التي لم يبعها إلى هذا الجهاز عند اتصاله القادم، ولا يُسلَّم غيرها حتى تسلّمه بطاقات من جديد. وإلى أن يتصل يستطيع بيع ما معه.';

  @override
  String get leaseTakeBack => 'اسحب بطاقاته';

  @override
  String get leaseTakeBackSnack => 'تعود بطاقاته غير المباعة عند اتصاله';

  @override
  String get leaseGiveAgainSnack => 'يُسلَّم بطاقات من جديد عند اتصاله';

  @override
  String get leaseDevicesTitle => 'البطاقات على كل جهاز';

  @override
  String get leaseThisDevice => 'هذا الجهاز (الرئيسي)';

  @override
  String get leaseRemovedTag => 'أُزيل';

  @override
  String leaseCountsHub(String sold, String free) {
    return 'المباع: $sold · المتبقي: $free';
  }

  @override
  String leaseCounts(String leased, String sold, String free) {
    return 'المسلَّم: $leased · المباع: $sold · المتبقي: $free';
  }

  @override
  String leaseFrozenCount(String count) {
    return 'مجمّدة: $count';
  }

  @override
  String get leaseHeldNote => 'سُحبت بطاقاته — لا يُسلَّم أي بطاقة';

  @override
  String get leaseGiveAgain => 'سلّمه بطاقات من جديد';

  @override
  String get leaseSizeNone => 'لا تُسلَّم بطاقات للأجهزة الأخرى';

  @override
  String leaseSizeLabel(String count) {
    return 'عدد البطاقات المسلَّمة كل مرة، لكل منتج: $count';
  }

  @override
  String get leaseSizeChange => 'غيّر العدد';

  @override
  String get leaseSizeOptionNone => 'لا شيء';

  @override
  String get leaseSizeHint =>
      'الجهاز المتصل يستلم المزيد عندما يبيع نصف ما معه. ويبيع ما معه من دون شبكة.';

  @override
  String get diagConnTitle => 'فحص الاتصال';

  @override
  String get diagConnHint =>
      'يبيّن هل تصل أجهزة المحل إلى بعضها وما الذي يمنع ذلك. لا يغيّر شيئاً.';

  @override
  String get diagConnAgain => 'افحص مرة أخرى';

  @override
  String get diagConnCopy => 'انسخ التقرير';

  @override
  String get diagConnCopied => 'تم نسخ التقرير. الصقه في رسالة إلى الدعم.';

  @override
  String get diagConnChecking => 'جارٍ الفحص…';

  @override
  String get diagConnSearching => 'جارٍ البحث عن الجهاز الرئيسي على الواي فاي…';

  @override
  String get diagConnReadOnly => 'هذه الصفحة تفحص فقط ولا تغيّر شيئاً.';

  @override
  String get diagConnClientOk => 'هذا الجهاز متصل بالجهاز الرئيسي.';

  @override
  String get diagConnNoWifi => 'هذا الجهاز غير متصل بأي واي فاي.';

  @override
  String get diagConnNoWifiHint =>
      'صِله بواي فاي المحل — نفس الشبكة التي عليها الجهاز الرئيسي — أو بنقطة اتصال الجهاز الرئيسي.';

  @override
  String get diagConnNoPermission =>
      'سوقي غير مسموح له بالوصول إلى الأجهزة على الواي فاي.';

  @override
  String get diagConnNoPermissionHint =>
      'في إعدادات الهاتف افتح التطبيقات ← سوقي ← الأذونات واسمح بـ«الأجهزة المجاورة».';

  @override
  String get diagConnBlocked =>
      'الجهاز الرئيسي موجود على هذا الواي فاي، لكن تعذّر الوصول إليه.';

  @override
  String get diagConnBlockedHint =>
      'الراوتر لا يسمح للأجهزة بالتحدث إلى بعضها (يسمّى غالباً عزل الأجهزة AP isolation أو شبكة الضيوف). استخدم الواي فاي الأساسي لا شبكة الضيوف.';

  @override
  String get diagConnBlockedHotspot =>
      'طريقة أخرى: شغّل نقطة الاتصال في الجهاز الرئيسي وصِل هذا الجهاز بها.';

  @override
  String get diagConnNotFound =>
      'لم يُعثر على الجهاز الرئيسي على هذا الواي فاي.';

  @override
  String get diagConnNotFoundHint =>
      'تأكد أن الجهاز الرئيسي يعمل، وأن سوقي مفتوح عليه، وأن الجهازين على الواي فاي نفسه (لا شبكة الضيوف).';

  @override
  String diagConnBatteryHint(String notice) {
    return 'إذا اختفى الإشعار «$notice» من الجهاز الرئيسي فقد أغلق موفّر البطارية سوقي هناك. افتح سوقي عليه من جديد واستثنِه من توفير البطارية.';
  }

  @override
  String get diagConnStranger =>
      'هناك جهاز يردّ على عنوان الجهاز الرئيسي، لكنه ليس الجهاز الرئيسي لهذا المحل.';

  @override
  String get diagConnStrangerHint =>
      'ربما تغيّر عنوان الجهاز الرئيسي: هذا الجهاز يواصل البحث تلقائياً. وإن أُعيد إعداد الجهاز الرئيسي فعلى هذا الجهاز أن يغادر المحل ثم ينضم إليه من جديد.';

  @override
  String get diagConnKeepsSelling =>
      'هذا الجهاز يواصل البيع. ما يبيعه يُرسل فور الوصول إلى الجهاز الرئيسي.';

  @override
  String get diagConnSlow =>
      'الواي فاي بين الجهازين بطيء. المزامنة تأخذ وقتاً أطول ولا يضيع شيء. الاقتراب من الراوتر يساعد.';

  @override
  String get diagConnHubOk => 'الأجهزة الأخرى تستطيع الوصول إلى هذا الجهاز.';

  @override
  String get diagConnHubNobody =>
      'لا يوجد جهاز آخر متصل الآن. على الجهاز الذي يُفترض أن يكون متصلاً افتح «فحص الاتصال»: سيبيّن ما الذي يمنعه.';

  @override
  String get diagConnServiceOff =>
      'الإشعار الذي يُبقي هذا الجهاز قابلاً للوصول متوقف.';

  @override
  String get diagConnServiceOffHint =>
      'أوقفه أندرويد أو موفّر البطارية. عند إطفاء الشاشة لا تستطيع الأجهزة الأخرى الوصول إلى هذا الجهاز. أغلق سوقي وافتحه من جديد، ثم استثنِ سوقي من توفير البطارية في إعدادات الهاتف.';

  @override
  String diagConnFactWifi(String address) {
    return 'العنوان على الواي فاي: $address';
  }

  @override
  String get diagConnFactNoWifi => 'الواي فاي: غير متصل';

  @override
  String get diagConnFactHotspot => 'هذا الجهاز يشغّل نقطة الاتصال.';

  @override
  String diagConnFactGateway(String address) {
    return 'الراوتر: $address';
  }

  @override
  String diagConnFactAt(String address) {
    return 'متصل على العنوان $address';
  }

  @override
  String diagConnFactLastAt(String address) {
    return 'آخر وصول إليه على العنوان $address';
  }

  @override
  String diagConnFactFoundBy(String how) {
    return 'عُثر عليه عبر: $how';
  }

  @override
  String get diagConnStepLastKnown => 'آخر عنوان';

  @override
  String get diagConnStepNsd => 'الإعلان على الواي فاي';

  @override
  String get diagConnStepGateway => 'عنوان نقطة الاتصال';

  @override
  String get diagConnStepProbe => 'البحث في الشبكة';

  @override
  String get diagConnStepManual => 'العنوان المكتوب';

  @override
  String diagConnRoundTrip(String ms) {
    return 'زمن الرد: $ms ms';
  }

  @override
  String get diagConnNoAnswer =>
      'لم يردّ الجهاز الرئيسي على الاختبار في الوقت المحدد. ربما كان مشغولاً؛ افحص مرة أخرى بعد قليل.';

  @override
  String get diagConnClockSame => 'الساعتان متطابقتان.';

  @override
  String diagConnClockAhead(String time) {
    return 'ساعة هذا الجهاز متقدمة $time عن ساعة الجهاز الرئيسي.';
  }

  @override
  String diagConnClockBehind(String time) {
    return 'ساعة هذا الجهاز متأخرة $time عن ساعة الجهاز الرئيسي.';
  }

  @override
  String get diagConnClockMeaning =>
      'لا شيء يحتاج إلى إصلاح: الأوقات على الإيصالات تتبع الجهاز الرئيسي.';

  @override
  String diagConnDurSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ثانية',
      many: '$count ثانية',
      few: '$count ثوانٍ',
      two: 'ثانيتين',
      one: 'ثانية واحدة',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دقيقة',
      many: '$count دقيقة',
      few: '$count دقائق',
      two: 'دقيقتين',
      one: 'دقيقة واحدة',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة',
      many: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتين',
      one: 'ساعة واحدة',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count يوم',
      many: '$count يوماً',
      few: '$count أيام',
      two: 'يومين',
      one: 'يوم واحد',
    );
    return '$_temp0';
  }

  @override
  String diagConnVersions(String mine, String hub) {
    return 'سوقي على هذا الجهاز: $mine · على الجهاز الرئيسي: $hub';
  }

  @override
  String diagConnVersionMine(String version) {
    return 'سوقي على هذا الجهاز: $version';
  }

  @override
  String diagConnPhone(String model, String sdk) {
    return 'الهاتف: $model، أندرويد API $sdk';
  }

  @override
  String get diagConnSearchTitle => 'ما وجده آخر بحث';

  @override
  String get diagConnNoSearch => 'لم ينتهِ أي بحث بعد.';

  @override
  String diagConnTryAnswered(String how, String address) {
    return '$how ($address): ردّ';
  }

  @override
  String diagConnTryNoAnswer(String how, String address) {
    return '$how ($address): لا ردّ';
  }

  @override
  String diagConnTryRefused(String how, String address) {
    return '$how ($address): ردّ، لكنه ليس الجهاز الرئيسي لهذا المحل';
  }

  @override
  String get diagConnWalkNothing => 'البحث في الشبكة: لم يردّ أي عنوان';

  @override
  String get diagConnSectionSync => 'المزامنة';

  @override
  String diagConnHubAddresses(String addresses) {
    return 'العناوين: $addresses';
  }

  @override
  String diagConnHubPort(String port) {
    return 'المنفذ: $port';
  }

  @override
  String get diagConnNoticeOn => 'الإشعار الذي يُبقيه قابلاً للوصول: يعمل';

  @override
  String get diagConnNoticeOff => 'الإشعار الذي يُبقيه قابلاً للوصول: متوقف';

  @override
  String get diagConnBatteryOk => 'توفير البطارية: سوقي مستثنى';

  @override
  String get diagConnBatteryRisk =>
      'توفير البطارية: سوقي غير مستثنى — قد يغلقه الهاتف عند إطفاء الشاشة';

  @override
  String get diagConnAnnounced => 'مُعلَن على الواي فاي: نعم';

  @override
  String get diagConnNotAnnounced =>
      'مُعلَن على الواي فاي: لا — الأجهزة تجد هذا الجهاز عبر عنوانه';

  @override
  String diagConnDevConnectedFrom(String address) {
    return 'متصل الآن، من $address';
  }

  @override
  String get diagConnDevConnected => 'متصل الآن';

  @override
  String diagConnDevSeenFrom(String when, String address) {
    return 'آخر ظهور $when، من $address';
  }

  @override
  String diagConnSkewDeviceOlder(String name, String theirs, String mine) {
    return '«$name» يحتاج إلى التحديث: عليه سوقي $theirs وعلى هذا الجهاز $mine. حدّث سوقي على ذلك الجهاز. الجهازان يواصلان البيع؛ ومبيعاته تصل بعد التحديث.';
  }

  @override
  String diagConnSkewHubOlder(String name, String theirs, String mine) {
    return 'على «$name» إصدار أحدث من سوقي ($theirs)؛ وعلى هذا الجهاز $mine. حدّث سوقي على هذا الجهاز. الجهازان يواصلان البيع؛ ومبيعاته تصل بعد التحديث.';
  }

  @override
  String diagConnSkewUnknown(String name) {
    return 'على «$name» إصدار آخر من سوقي ولا يستطيع المزامنة. حدّث سوقي على الجهازين. الجهازان يواصلان البيع في هذه الأثناء.';
  }

  @override
  String diagConnSkewUpdateThis(String hub, String mine) {
    return 'على الجهاز الرئيسي سوقي $hub؛ وعلى هذا الجهاز $mine. حدّث سوقي على هذا الجهاز. هو يواصل البيع؛ ومبيعاته تُرفع بعد التحديث.';
  }

  @override
  String diagConnSkewUpdateMain(String mine, String hub) {
    return 'على هذا الجهاز سوقي $mine؛ وعلى الجهاز الرئيسي $hub. حدّث سوقي على الجهاز الرئيسي. الجهازان يواصلان البيع؛ ومبيعات هذا الجهاز تُرفع بعد التحديث.';
  }

  @override
  String get diagConnReportTitle => 'سوقي — فحص الاتصال';

  @override
  String get diagConnReportRoleMain => 'الدور: الجهاز الرئيسي';

  @override
  String diagConnReportRoleCounter(String number) {
    return 'الدور: الجهاز رقم $number في المحل';
  }

  @override
  String diagConnReportShop(String prefix) {
    return 'المحل: $prefix…';
  }

  @override
  String corrHeldBy(String name) {
    return '«$name» لم ينتهِ من هذه الفاتورة بعد. حاول مجدداً بعد أن يتصل بالجهاز الرئيسي.';
  }

  @override
  String get corrHeldElsewhere =>
      'جهاز آخر لم ينتهِ من هذه الفاتورة بعد. حاول مجدداً بعد أن يتصل بالجهاز الرئيسي.';

  @override
  String corrBusyBy(String name) {
    return '«$name» لم ينتهِ من هذه الفاتورة بعد. حاول مجدداً بعد أن يتصل بهذا الجهاز.';
  }

  @override
  String get corrBusy =>
      'جهاز آخر في المحل لم ينتهِ من هذه الفاتورة بعد. حاول مجدداً بعد أن يتصل ذلك الجهاز.';

  @override
  String get prodHandMenu => 'سلّمه بطاقات…';

  @override
  String prodHandTitle(String name) {
    return 'تسليم بطاقات إلى $name';
  }

  @override
  String get prodHandProduct => 'البطاقة';

  @override
  String prodHandHas(String count) {
    return 'على الجهاز الرئيسي: $count';
  }

  @override
  String get prodHandCount => 'العدد';

  @override
  String get prodHandHint =>
      'تصبح البطاقات لذلك الجهاز فوراً: لا يبيعها الجهاز الرئيسي بعد ذلك، ويستلمها الجهاز عند أول اتصال به.';

  @override
  String get prodHandHeld =>
      'سُحبت بطاقات هذا الجهاز. تسليمه بطاقات يعيد تزويده بها.';

  @override
  String get prodHandConfirm => 'تسليم';

  @override
  String prodHandTooMany(String count) {
    return 'لدى الجهاز الرئيسي $count فقط';
  }

  @override
  String get prodHandEnterNumber => 'أدخل العدد';

  @override
  String get prodHandNone => 'لا توجد لدى الجهاز الرئيسي بطاقات يمكن تسليمها.';

  @override
  String prodHandDone(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'سُلّمت $count بطاقة إلى $name.',
      many: 'سُلّمت $count بطاقة إلى $name.',
      few: 'سُلّمت $count بطاقات إلى $name.',
      two: 'سُلّمت بطاقتان إلى $name.',
      one: 'سُلّمت بطاقة واحدة إلى $name.',
    );
    return '$_temp0 يستلمها عند أول اتصال به.';
  }

  @override
  String prodHandShort(String name, String given, String asked) {
    return 'سُلّم إلى $name: $given من أصل $asked — لم يكن لدى الجهاز الرئيسي أكثر من ذلك.';
  }

  @override
  String get prodHandNothing =>
      'لم تُسلَّم أي بطاقة: لم يبقَ لدى الجهاز الرئيسي شيء منها.';

  @override
  String get prodAuditHand => 'تسليم بطاقات لجهاز يدوياً';

  @override
  String prodAuditAsked(String count) {
    return 'المطلوب: $count';
  }

  @override
  String get prodAuditGivenAgain => 'يُسلَّم بطاقات من جديد';

  @override
  String get prodAuditRelinked => 'ربط مبيعات منتج محذوف';

  @override
  String prodAuditLines(String count) {
    return 'الأسطر المرتبطة: $count';
  }

  @override
  String get prodAuditMade => 'أُعيد إنشاء المنتج';

  @override
  String get prodAuditOnSaleAgain => 'أُعيد إلى البيع';

  @override
  String get prodAuditTwin => 'أنشأ جهازان المنتج نفسه — صار منتجاً واحداً';

  @override
  String get prodBringBack => 'أعِد المنتج';

  @override
  String get prodSoldDeletedText =>
      'البيع قائم، من دون منتج. «أعِد المنتج» يعيده إلى قائمة المنتجات ويربط به ما بيع منه.';

  @override
  String prodBroughtBackSnack(String name) {
    return 'عاد «$name». رُبطت به مبيعاته، على كل الأجهزة.';
  }

  @override
  String get reconAuditReconcile => 'جهاز طابق كل ما لديه مع الجهاز الرئيسي';

  @override
  String reconAuditRows(String up, String down) {
    return 'أُرسل إلى الجهاز الرئيسي: $up · أُخذ منه: $down';
  }

  @override
  String get reconStateChecking =>
      'جارٍ مطابقة كل شيء مع الجهاز الرئيسي… يستمر هذا الهاتف بالبيع في هذه الأثناء.';

  @override
  String get custTwinTitle => 'العميل نفسه مرتين؟';

  @override
  String custTwinByPhone(String name, String phone, String other) {
    return 'أُضيف «$name» برقم الهاتف $phone، و«$other» مسجَّل بالرقم نفسه.';
  }

  @override
  String custTwinByName(String name) {
    return 'أُضيف «$name» مرة ثانية: يوجد عميل بهذا الاسم وبلا رقم هاتف.';
  }

  @override
  String get custTwinMerge => 'هما شخص واحد — ادمج';

  @override
  String get custTwinKeep => 'شخصان مختلفان';

  @override
  String custRenewedTwiceTitle(String account) {
    return 'جُدِّد على جهازين: $account';
  }

  @override
  String custRenewedTwiceText(
    String customer,
    String first,
    String second,
    String date,
  ) {
    return '$customer: الفاتورتان $first و$second جدّدتاه والجهازان غير متصلين. البيعتان قائمتان، وهو مدفوع الآن حتى $date.';
  }

  @override
  String custRenewedTwiceTextNoDate(
    String customer,
    String first,
    String second,
  ) {
    return '$customer: الفاتورتان $first و$second جدّدتاه والجهازان غير متصلين. البيعتان قائمتان.';
  }

  @override
  String custMergedSnack(String name) {
    return 'تم الدمج في «$name». يمكن التراجع من صفحة العميل.';
  }

  @override
  String custMergeNoteInto(String name) {
    return 'دُمج مع «$name»';
  }

  @override
  String custMergeNoteFrom(String name) {
    return 'مدموج من «$name»';
  }

  @override
  String get custMergeNoteUndo => 'تراجع عن الدمج';

  @override
  String get custMergePinReason => 'دمج العملاء';

  @override
  String custMergedIntoBanner(String name) {
    return 'مدموج في «$name». كل ما يخص هذا العميل صار هناك.';
  }

  @override
  String custAbsorbedLine(String name) {
    return 'دُمج «$name» في هذا العميل.';
  }

  @override
  String get custUndoMerge => 'تراجع عن الدمج';

  @override
  String get custUndoMergeTitle => 'التراجع عن الدمج؟';

  @override
  String custUndoMergeText(String name, String other) {
    return 'يعود «$name» عميلاً مستقلاً ويستعيد ما نُقل إلى «$other»: الحسابات والفواتير والرصيد. الدفعات التي استُلمت من «$other» بعد الدمج تبقى عنده.';
  }

  @override
  String get custUndoneSnack => 'تم التراجع عن الدمج.';

  @override
  String custUndoBlocked(String name) {
    return 'دُمج «$name» نفسه في عميل آخر بعد ذلك. تراجع عن ذلك الدمج أولاً.';
  }

  @override
  String get custUndoNothing => 'لم يعد هنا دمج يمكن التراجع عنه.';

  @override
  String get custAuditTwin => 'العميل نفسه على جهازين';

  @override
  String get custAuditMerge => 'دمج عميلين';

  @override
  String get custAuditMergeUndo => 'تراجع عن دمج عميلين';

  @override
  String get custAuditDoubleRenewal => 'تجديد حساب على جهازين';

  @override
  String custAuditMergedOne(String name) {
    return 'المدموج: «$name»';
  }

  @override
  String custAuditOutOf(String name) {
    return 'فُصل عن «$name»';
  }

  @override
  String custAuditSameAs(String name) {
    return 'قد يكون «$name»';
  }

  @override
  String get custAuditLate => 'وصل بعد الدمج';

  @override
  String custAuditPaidUntil(String date) {
    return 'مدفوع الآن حتى $date';
  }

  @override
  String get handinRemovedRefusal =>
      'أُزيل هذا الهاتف من المحل. استخدمه وحده (مغادرة المحل) أو انضم إلى المحل من جديد.';

  @override
  String get handinBannerTitle => 'أُزيل هذا الهاتف من المحل';

  @override
  String handinBannerWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجل ما زالت على هذا الهاتف فقط. اتصل بالجهاز الرئيسي مرة أخرى لتسليمها.',
      many:
          '$count سجلاً ما زالت على هذا الهاتف فقط. اتصل بالجهاز الرئيسي مرة أخرى لتسليمها.',
      few:
          '$count سجلات ما زالت على هذا الهاتف فقط. اتصل بالجهاز الرئيسي مرة أخرى لتسليمها.',
      two: 'سجلان ما زالا على هذا الهاتف فقط. اتصل بالجهاز الرئيسي مرة أخرى لتسليمهما.',
      one: 'سجل واحد ما زال على هذا الهاتف فقط. اتصل بالجهاز الرئيسي مرة أخرى لتسليمه.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerFinish =>
      'اتصل بالجهاز الرئيسي مرة أخرى ليأخذ كل ما لم يرسله هذا الهاتف.';

  @override
  String handinBannerDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'سُلِّم $count سجل إلى الجهاز الرئيسي. لم يضع شيء.',
      many: 'سُلِّم $count سجلاً إلى الجهاز الرئيسي. لم يضع شيء.',
      few: 'سُلِّمت $count سجلات إلى الجهاز الرئيسي. لم يضع شيء.',
      two: 'سُلِّم سجلان إلى الجهاز الرئيسي. لم يضع شيء.',
      one: 'سُلِّم سجل واحد إلى الجهاز الرئيسي. لم يضع شيء.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerDoneNone =>
      'كل ما سجّله هذا الهاتف موجود على الجهاز الرئيسي. لم يضع شيء.';

  @override
  String handinBannerStranded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجل موجودة على هذا الهاتف فقط: الجهاز الرئيسي لم يعد يأخذ منه شيئاً. ما زالت هنا — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      many:
          '$count سجلاً موجودة على هذا الهاتف فقط: الجهاز الرئيسي لم يعد يأخذ منه شيئاً. ما زالت هنا — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      few:
          '$count سجلات موجودة على هذا الهاتف فقط: الجهاز الرئيسي لم يعد يأخذ منه شيئاً. ما زالت هنا — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      two: 'سجلان موجودان على هذا الهاتف فقط: الجهاز الرئيسي لم يعد يأخذ منه شيئاً. ما زالا هنا — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      one: 'سجل واحد موجود على هذا الهاتف فقط: الجهاز الرئيسي لم يعد يأخذ منه شيئاً. ما زال هنا — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
    );
    return '$_temp0';
  }

  @override
  String get handinLeaveHow =>
      'اتصل بالجهاز الرئيسي أولاً — فهو يأخذ كل ما لم يرسله هذا الهاتف. ضع هذا الهاتف على واي فاي المحل قرب الجهاز الرئيسي واضغط «مزامنة الآن».';

  @override
  String get handinDeviceWaiting =>
      'ما لم يرسله يدخل عندما يصل إلى الجهاز الرئيسي من جديد.';

  @override
  String handinDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يسلّم ما لديه: وصل $count مستند حتى الآن.',
      many: 'يسلّم ما لديه: وصل $count مستنداً حتى الآن.',
      few: 'يسلّم ما لديه: وصلت $count مستندات حتى الآن.',
      two: 'يسلّم ما لديه: وصل مستندان حتى الآن.',
      one: 'يسلّم ما لديه: وصل مستند واحد حتى الآن.',
    );
    return '$_temp0';
  }

  @override
  String handinDeviceDone(String when) {
    return 'سلّم كل ما لديه في $when.';
  }

  @override
  String handinRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجل على «$name» لم تصل إلى الجهاز الرئيسي. لن تضيع: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمها، وتظهر في «للمراجعة».',
      many:
          '$count سجلاً على «$name» لم تصل إلى الجهاز الرئيسي. لن تضيع: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمها، وتظهر في «للمراجعة».',
      few:
          '$count سجلات على «$name» لم تصل إلى الجهاز الرئيسي. لن تضيع: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمها، وتظهر في «للمراجعة».',
      two:
          'سجلان على «$name» لم يصلا إلى الجهاز الرئيسي. لن يضيعا: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمهما، ويظهران في «للمراجعة».',
      one:
          'سجل واحد على «$name» لم يصل إلى الجهاز الرئيسي. لن يضيع: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمه، ويظهر في «للمراجعة».',
    );
    return '$_temp0';
  }

  @override
  String handinRemoveUnknown(String name) {
    return 'لا يُعرف كم على «$name» من سجلات لم تصل إلى الجهاز الرئيسي. ما لم يرسله لن يضيع: عندما يصل ذلك الهاتف إلى الجهاز الرئيسي في المرة القادمة يسلّمه.';
  }

  @override
  String handinRemoveHeard(String when) {
    return 'آخر اتصال للجهاز كان $when؛ وما باعه بعد ذلك غير محسوب هنا — ويُسلَّم هو أيضاً.';
  }

  @override
  String get handinRemoveNotConnected =>
      'الجهاز غير متصل الآن؛ وما باعه منذ آخر مزامنة غير محسوب هنا — ويُسلَّم هو أيضاً.';

  @override
  String get handinRemoveText =>
      'يتوقف عن المزامنة ولا يستطيع البيع في المحل بعد الآن. عندما يصل إلى الجهاز الرئيسي في المرة القادمة يسلّم كل ما لم يرسله — مرة واحدة — ثم يُغلق. ومكانه يصبح متاحاً من جديد لجهاز آخر.';

  @override
  String get handinRemoveTick =>
      'أفهم ذلك: إلى أن يصل ذلك الهاتف إلى الجهاز الرئيسي من جديد، ما لم يرسله ليس في دفاتر المحل.';

  @override
  String handinReviewSale(String number) {
    return 'فاتورة $number';
  }

  @override
  String handinReviewReturn(String number) {
    return 'مرتجع $number';
  }

  @override
  String handinReviewVoid(String number) {
    return 'إلغاء الفاتورة $number';
  }

  @override
  String handinReviewPayment(String number) {
    return 'سند قبض $number';
  }

  @override
  String get handinReviewDebt => 'قيد في دفتر الديون';

  @override
  String get handinReviewReversal => 'عكس قيد في دفتر الديون';

  @override
  String handinReviewExpense(String label) {
    return 'مصروف: $label';
  }

  @override
  String handinReviewExpenseEdited(String label) {
    return 'تعديل مصروف: $label';
  }

  @override
  String handinReviewExpenseDeleted(String label) {
    return 'حذف مصروف: $label';
  }

  @override
  String handinReviewShift(String number) {
    return 'وردية $number';
  }

  @override
  String handinReviewCards(String number) {
    return 'بطاقات مباعة على الفاتورة $number';
  }

  @override
  String get handinReviewOther => 'سجل من جهاز أُزيل';

  @override
  String get handinReviewBody => 'استُلم من جهاز أُزيل من المحل.';

  @override
  String get handinFactVoided => 'أُلغيت على ذلك الجهاز';

  @override
  String get handinFactOpen => 'ما زالت مفتوحة';

  @override
  String get handinFactChanged => 'عُدّل على ذلك الجهاز';

  @override
  String handinGroupText(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مستند استُلمت من «$device»، وهو جهاز أُزيل من المحل.',
      many: '$count مستنداً استُلمت من «$device»، وهو جهاز أُزيل من المحل.',
      few: '$count مستندات استُلمت من «$device»، وهو جهاز أُزيل من المحل.',
      two: 'مستندان استُلما من «$device»، وهو جهاز أُزيل من المحل.',
      one: 'مستند واحد استُلم من «$device»، وهو جهاز أُزيل من المحل.',
    );
    return '$_temp0';
  }

  @override
  String handinOkAll(String device) {
    return 'حسناً لكل ما جاء من «$device»';
  }

  @override
  String handinOkAllSnack(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'عُلّم $count مستند كمُراجَع',
      many: 'عُلّم $count مستنداً كمُراجَع',
      few: 'عُلّمت $count مستندات كمُراجَعة',
      two: 'عُلّم مستندان كمُراجَعين',
      one: 'عُلّم مستند واحد كمُراجَع',
    );
    return '$_temp0';
  }

  @override
  String handinConflictTitle(String label) {
    return '«$label» عُدّل على جهاز أُزيل';
  }

  @override
  String handinConflictText(String fields) {
    return 'لم يُطبَّق التعديل. ما كان على ذلك الجهاز: $fields.';
  }

  @override
  String get handinConflictRestore => 'اعتمد قيم ذلك الجهاز';

  @override
  String handinFrozenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count بطاقة مجمّدة.',
      many: '$count بطاقة مجمّدة.',
      few: '$count بطاقات مجمّدة.',
      two: 'بطاقتان مجمّدتان.',
      one: 'بطاقة واحدة مجمّدة.',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRisk(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'إذا كان «$name» ما زال يبيع هذه البطاقات الـ$count، فكل بطاقة تُحرَّر هنا وتُباع من جديد تكون قد بيعت مرتين. حرّرها فقط عندما تتأكد أن ذلك الهاتف لن يبيع أبداً بعد الآن (هو بين يديك، أو سلّم كل ما لديه).',
      many:
          'إذا كان «$name» ما زال يبيع هذه البطاقات الـ$count، فكل بطاقة تُحرَّر هنا وتُباع من جديد تكون قد بيعت مرتين. حرّرها فقط عندما تتأكد أن ذلك الهاتف لن يبيع أبداً بعد الآن (هو بين يديك، أو سلّم كل ما لديه).',
      few:
          'إذا كان «$name» ما زال يبيع هذه البطاقات الـ$count، فكل بطاقة تُحرَّر هنا وتُباع من جديد تكون قد بيعت مرتين. حرّرها فقط عندما تتأكد أن ذلك الهاتف لن يبيع أبداً بعد الآن (هو بين يديك، أو سلّم كل ما لديه).',
      two:
          'إذا كان «$name» ما زال يبيع هاتين البطاقتين، فكل بطاقة تُحرَّر هنا وتُباع من جديد تكون قد بيعت مرتين. حرّرهما فقط عندما تتأكد أن ذلك الهاتف لن يبيع أبداً بعد الآن (هو بين يديك، أو سلّم كل ما لديه).',
      one:
          'إذا كان «$name» ما زال يبيع هذه البطاقة، فتحريرها هنا وبيعها من جديد يعني أنها بيعت مرتين. حرّرها فقط عندما تتأكد أن ذلك الهاتف لن يبيع أبداً بعد الآن (هو بين يديك، أو سلّم كل ما لديه).',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRetired(String name) {
    return '«$name» سلّم كل ما لديه ولم يعد يستطيع بيع هذه البطاقات.';
  }

  @override
  String get handinFrozenKeepHint =>
      'لا يبيعها أحد. يمكنك تحريرها لاحقاً من مخزون البطاقات.';

  @override
  String get handinFrozenReleaseHint => 'تعود بطاقاتٍ لهذا الجهاز ويمكن بيعها.';

  @override
  String get handinFrozenDecide => 'قرِّر…';

  @override
  String get handinAuditHandedIn => 'استُلم من جهاز أُزيل';

  @override
  String get handinAuditDeviceHandIn => 'جهاز أُزيل سلّم عمله غير المُرسَل';

  @override
  String get handinAuditUnsent =>
      'أُزيل جهاز وعليه عمل لم يُرسَل بعد — يدخل عندما يتصل الجهاز من جديد';

  @override
  String handinAuditDocuments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مستند',
      many: '$count مستنداً',
      few: '$count مستندات',
      two: 'مستندان',
      one: 'مستند واحد',
    );
    return '$_temp0';
  }

  @override
  String handinAuditRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سجل',
      many: '$count سجلاً',
      few: '$count سجلات',
      two: 'سجلان',
      one: 'سجل واحد',
    );
    return '$_temp0';
  }

  @override
  String get handinAuditUnfinished =>
      'أُضيف إلى المحل من جديد قبل أن يسلّم كل ما لديه';

  @override
  String handinAuditNotPlaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سجل تعذّر إدخالها',
      many: '$count سجلاً تعذّر إدخالها',
      few: '$count سجلات تعذّر إدخالها',
      two: 'سجلان تعذّر إدخالهما',
      one: 'سجل واحد تعذّر إدخاله',
    );
    return '$_temp0';
  }

  @override
  String prodBringBackName(String name) {
    return 'أعِد «$name»';
  }

  @override
  String get auditHubMove => 'نُقل الجهاز الرئيسي إلى جهاز آخر';

  @override
  String get auditHubPromote => 'أصبح جهاز هو الجهاز الرئيسي';

  @override
  String get auditDeviceReplace => 'استُبدل جهاز بهاتف جديد';

  @override
  String get auditDeviceField => 'تغيّر نوع جهاز: هاتف موزّع أو جهاز عادي';

  @override
  String get fieldOn => 'هاتف موزّع';

  @override
  String get fieldOff => 'جهاز عادي';

  @override
  String get fieldNoFigures =>
      'هذا هاتف موزّع: التكاليف والأرباح والموردون على الجهاز الرئيسي فقط.';

  @override
  String get fieldSwitchHint =>
      'لا تصل إليه التكاليف ولا الأرباح ولا الموردون ولا المشتريات ولا مخزون الأماكن الأخرى.';

  @override
  String get fieldMakeButton => 'اجعله هاتف موزّع';

  @override
  String fieldMakeTitle(String name) {
    return 'جعل «$name» هاتف موزّع؟';
  }

  @override
  String get fieldMakeText =>
      'ينسى التكاليف والأرباح والموردين والمشتريات ومخزون الأماكن الأخرى وسجل ما فعله غيره، ولا تصل إليه بعد ذلك.\n\nيبقى عليه: المنتجات وأسعار بيعها، والزبائن وديونهم، والفواتير بدون تكاليفها، وأسماء المستخدمين والأماكن.\n\nيحدث هذا عند اتصاله القادم، بعد أن يرسل كل ما عنده.';

  @override
  String get fieldMakeConfirm => 'هاتف موزّع';

  @override
  String get fieldStopButton => 'أعطه نسخة المحل كاملة';

  @override
  String fieldStopTitle(String name) {
    return 'إعطاء «$name» نسخة المحل كاملة؟';
  }

  @override
  String get fieldStopText =>
      'تصل إليه عند اتصاله القادم التكاليف والأرباح والموردون والمشتريات ومخزون كل الأماكن.';

  @override
  String get fieldStopConfirm => 'أعطه النسخة كاملة';

  @override
  String fieldChanged(String name) {
    return 'تم الحفظ. يُطبَّق عند اتصال «$name».';
  }

  @override
  String fieldNoMove(String name) {
    return '«$name» هاتف موزّع وليس عليه كل ما في المحل، فلا يمكن أن يصبح الجهاز الرئيسي. أعطه أولاً نسخة المحل كاملة وانتظر حتى تكتمل المزامنة.';
  }

  @override
  String get fieldNoPromote =>
      'لا يمكن لهاتف الموزّع أن يصبح الجهاز الرئيسي لأنه لا يحمل كل ما في المحل. إذا ضاع الجهاز الرئيسي فاستعمل جهازاً آخر من المحل أو نسخة احتياطية.';

  @override
  String get fieldNote =>
      'هاتف موزّع: عليه المنتجات وأسعار بيعها والزبائن وديونهم والفواتير بدون تكاليفها ومخزون مكانه فقط. لا تكاليف ولا أرباح ولا موردين.';

  @override
  String get fieldBackupNote =>
      'نسخة احتياطية من هاتف موزّع لا تكفي لإعادة المحل: ليس فيها التكاليف ولا الموردون ولا المشتريات. النسخة الكاملة هي نسخة الجهاز الرئيسي.';

  @override
  String get vanTitle => 'السيارات';

  @override
  String get vanNone => 'لا توجد سيارات. أضف سيارة من «الأماكن» في الإعدادات.';

  @override
  String get vanNoPhone => 'لا يبيع منها أي هاتف';

  @override
  String vanContact(String device, String when) {
    return '$device · آخر اتصال $when';
  }

  @override
  String vanContactNever(String device) {
    return '$device · لم يتصل بعد';
  }

  @override
  String get vanAsOf =>
      'كل ما هنا كما كان عند آخر اتصال. ما بيع بعد ذلك يظهر عندما يتصل الهاتف بشبكة المحل.';

  @override
  String get vanEmpty => 'السيارة فارغة';

  @override
  String vanLoadsWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count حمولة لم تُستلم في السيارة',
      many: '$count حمولة لم تُستلم في السيارة',
      few: '$count حمولات لم تُستلم في السيارة',
      two: 'حمولتان لم تُستلما في السيارة',
      one: 'حمولة واحدة لم تُستلم في السيارة',
    );
    return '$_temp0';
  }

  @override
  String vanBackWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count دفعة عائدة تنتظر الاستلام في المحل',
      many: '$count دفعة عائدة تنتظر الاستلام في المحل',
      few: '$count دفعات عائدة تنتظر الاستلام في المحل',
      two: 'بضاعتان عائدتان تنتظران الاستلام في المحل',
      one: 'بضاعة عائدة تنتظر الاستلام في المحل',
    );
    return '$_temp0';
  }

  @override
  String get vanLoad => 'تحميل السيارة';

  @override
  String get vanLoadHint =>
      'اختر من أين تبدأ القائمة، أو ابحث عن المنتجات أو امسحها.';

  @override
  String get vanFillToday => 'مبيعات اليوم';

  @override
  String get vanFillYesterday => 'مبيعات الأمس';

  @override
  String vanFillDay(String day) {
    return 'مبيعات $day';
  }

  @override
  String get vanFillLast => 'آخر حمولة';

  @override
  String get vanFillNothing => 'لا يوجد ما يُضاف.';

  @override
  String vanLineHave(String van, String shop) {
    return 'في السيارة $van · عند المُرسِل $shop';
  }

  @override
  String get vanOpenStock => 'مخزون السيارة';

  @override
  String vanFigInvoices(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count فاتورة',
      many: '$count فاتورة',
      few: '$count فواتير',
      two: 'فاتورتان',
      one: 'فاتورة واحدة',
      zero: 'لا فواتير',
    );
    return '$_temp0';
  }

  @override
  String get vanFigSold => 'المبيعات';

  @override
  String get vanFigReturns => 'المرتجعات';

  @override
  String get vanFigCash => 'النقد المحصّل';

  @override
  String get vanFigCashToday => 'النقد المحصّل اليوم';

  @override
  String get vanFigCashHidden =>
      'عُدّ النقد أولاً: المبلغ المتوقع يظهر بعد إغلاق الوردية.';

  @override
  String get vanFigLosses => 'تالف وناقص';

  @override
  String get vanFigNet => 'ربح السيارة بعد الخسائر';

  @override
  String get vanFigNetHint => 'بدون المصاريف: المصاريف تخص المحل كله.';

  @override
  String get vanDayTitle => 'نهاية اليوم';

  @override
  String get vanDayWaiting =>
      'استلم الحمولة أولاً: ما لم يُستلم ليس في مخزون السيارة.';

  @override
  String get vanDayGoods => 'ما بقي في السيارة';

  @override
  String get vanDayAllBack => 'يعود إلى المحل';

  @override
  String get vanDayAllStays => 'يبقى في السيارة';

  @override
  String get vanDayTo => 'يعود إلى';

  @override
  String get vanDayHint => 'انظر إلى البضاعة واضغط على كل صنف فيه فرق أو تلف.';

  @override
  String get vanDayNothing => 'لا بضاعة في السيارة.';

  @override
  String vanDayShould(String qty) {
    return 'المفروض $qty';
  }

  @override
  String get vanDayUncounted => 'لم يُعدّ في السيارة بعد';

  @override
  String vanDayLoaded(String qty) {
    return 'حُمّل $qty';
  }

  @override
  String vanDaySold(String qty) {
    return 'بيع $qty';
  }

  @override
  String vanDayBackQty(String qty) {
    return 'يعود $qty';
  }

  @override
  String vanDayStaysQty(String qty) {
    return 'يبقى $qty';
  }

  @override
  String vanDayDamagedQty(String qty) {
    return 'تالف $qty';
  }

  @override
  String vanDayMissingQty(String qty) {
    return 'ناقص $qty';
  }

  @override
  String vanDayExtraQty(String qty) {
    return 'زائد $qty';
  }

  @override
  String get vanDayBackField => 'يعود إلى المحل';

  @override
  String get vanDayDamagedField => 'تالف';

  @override
  String get vanDayStaysField => 'يبقى في السيارة';

  @override
  String get vanDayFinish => 'إنهاء اليوم';

  @override
  String get vanDayConfirm => 'إنهاء اليوم؟';

  @override
  String vanDayConfirmBack(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count صنف يعود إلى المحل، ويعدّه المحل عند الاستلام.',
      many: '$count صنفاً يعود إلى المحل، ويعدّه المحل عند الاستلام.',
      few: '$count أصناف تعود إلى المحل، ويعدّها المحل عند الاستلام.',
      two: 'صنفان يعودان إلى المحل، ويعدّهما المحل عند الاستلام.',
      one: 'صنف واحد يعود إلى المحل، ويعدّه المحل عند الاستلام.',
      zero: 'لا يعود شيء إلى المحل.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmDamaged(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count صنف فيه تالف: يُشطب من المخزون.',
      many: '$count صنفاً فيه تالف: يُشطب من المخزون.',
      few: '$count أصناف فيها تالف: يُشطب من المخزون.',
      two: 'صنفان فيهما تالف: يُشطب من المخزون.',
      one: 'صنف واحد فيه تالف: يُشطب من المخزون.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count صنف فيه فرق: يُسجّل باسمك.',
      many: '$count صنفاً فيه فرق: يُسجّل باسمك.',
      few: '$count أصناف فيها فرق: يُسجّل باسمك.',
      two: 'صنفان فيهما فرق: يُسجّل باسمك.',
      one: 'صنف واحد فيه فرق: يُسجّل باسمك.',
    );
    return '$_temp0';
  }

  @override
  String get vanDayDone => 'انتهى يوم السيارة.';

  @override
  String get vanDayDoneBack =>
      'أُرسلت البضاعة إلى المحل، ويستلمها المحل ويعدّها.';

  @override
  String get vanDayToShift => 'الوردية والصندوق';

  @override
  String vanHomeLoad(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count حمولة تنتظر أن تستلمها',
      many: '$count حمولة تنتظر أن تستلمها',
      few: '$count حمولات تنتظر أن تستلمها',
      two: 'حمولتان تنتظران أن تستلمهما',
      one: 'حمولة تنتظر أن تستلمها',
    );
    return '$_temp0';
  }

  @override
  String get auditCodeKeyImport => 'استُلم مفتاح البطاقات من نسخة احتياطية';

  @override
  String get auditHubRestore => 'استُعيدت نسخة احتياطية على الجهاز الرئيسي';

  @override
  String get auditSyncLateSale => 'وصل بيع من سنة مؤرشفة';

  @override
  String get archCounterNotice =>
      'تُؤرشف السنوات على الجهاز الرئيسي. عندما يؤرشف سنة، يحذف هذا الجهاز نسخته من تلك السنة بنفسه بعد أن يستلم كل شيء — ولا يحذف أبداً عملية بيع لم يرسلها بعد.';

  @override
  String archBehindTitle(String year) {
    return 'أجهزة قد تحمل مبيعات من $year';
  }

  @override
  String archBehindLine(String name, String when) {
    return 'آخر مزامنة لـ«$name»: $when.';
  }

  @override
  String archBehindNever(String name) {
    return '«$name» لم يُزامن أبداً.';
  }

  @override
  String archBehindUnsent(String name) {
    return 'لدى «$name» سجلات لم يرسلها بعد.';
  }

  @override
  String archBehindHint(String year) {
    return 'أي عملية بيع من $year تصل بعد الأرشفة تُحفظ فاتورةً عادية، وتُحسب في الإحصائيات، وتظهر في قائمة المراجعة. لتكون ضمن الأرشيف، صِل تلك الأجهزة أولاً.';
  }

  @override
  String get archBehindGo => 'أرشِف على أي حال';

  @override
  String archWaitsCorrection(String count) {
    return 'فواتير من هذه الفترة يصححها جهاز آخر الآن: $count. تُؤرشف حالما يصل ذلك التصحيح.';
  }

  @override
  String archLateSaleTitle(String year) {
    return 'وصلت عملية بيع من $year بعد الأرشفة';
  }

  @override
  String archLateSaleText(
    String number,
    String amount,
    String device,
    String year,
  ) {
    return 'الفاتورة $number ($amount) أُنشئت على «$device» في $year، وهي سنة مؤرشفة. حُفظت فاتورةً عادية وتُحسب في الإحصائيات، وليست في أي ملف أرشيف.';
  }

  @override
  String archLateChangeText(String device, String number, String year) {
    return 'عدّل «$device» الفاتورة $number من $year بعد أرشفة تلك السنة. لم يُطبَّق التعديل: يحتفظ الأرشيف بالفاتورة كما كانت.';
  }

  @override
  String get archRestoreTitle => 'الاستعادة على الجهاز الرئيسي';

  @override
  String archRestoreBackupAt(String when) {
    return 'هذه النسخة الاحتياطية من $when.';
  }

  @override
  String archRestoreWitness(String name, String when) {
    return 'زامن «$name» في $when.';
  }

  @override
  String get archRestoreExplain =>
      'كل ما تحمله الأجهزة الأخرى يعود منها بعد الاستعادة؛ وما كان على هذا الجهاز وحده منذ النسخة الاحتياطية يضيع. يبقى هذا الجهاز هو الجهاز الرئيسي. وإلى أن يتصل كل جهاز مرة واحدة، لا يبيع أي بطاقة ولا يسلّمها.';

  @override
  String get archRestoreGo => 'استعِد على أي حال';

  @override
  String get archForeignBackup =>
      'هذه النسخة الاحتياطية من محل آخر. الجهاز الرئيسي لهذا المحل لا يستعيد إلا نسخة احتياطية من هذا المحل. لم يتغير شيء.';

  @override
  String archCardsWait(String devices) {
    return 'لا تُباع أي بطاقة ولا تُسلَّم على هذا الجهاز إلى أن تتصل هذه الأجهزة مرة واحدة منذ استعادة النسخة الاحتياطية: $devices. يجب أن تعود البطاقات التي باعتها أولاً. يمكن إزالة جهاز لن يعود أبداً من «الأجهزة والمزامنة».';
  }

  @override
  String archAuditBackupOf(String date) {
    return 'نسخة احتياطية من $date';
  }

  @override
  String archAuditAwaited(String count) {
    return 'أجهزة للمطابقة: $count';
  }

  @override
  String archAuditLateYear(String year) {
    return 'سنة مؤرشفة $year';
  }

  @override
  String get archAuditNotApplied => 'لم يُطبَّق التعديل';

  @override
  String get reconCheckButton => 'مطابقة كل شيء مع الجهاز الرئيسي';

  @override
  String get reconCheckHint =>
      'يقارن كل سجل على هذا الهاتف مع الجهاز الرئيسي ويأخذ ما يختلف. لا يُمسّ شيء لم يرسله هذا الهاتف بعد، ويستمر بالبيع في هذه الأثناء.';

  @override
  String get reconCheckNotConnected =>
      'غير متصل بالجهاز الرئيسي. اضغط «مزامنة الآن» ثم حاول مجددًا.';

  @override
  String get reconCheckSame => 'كل ما على هذا الهاتف مطابق للجهاز الرئيسي.';

  @override
  String reconCheckDone(String count) {
    return 'تمت المطابقة. السجلات التي صُحّحت على هذا الهاتف: $count';
  }

  @override
  String get handinFactGone => 'كان قد حُذف على هذا الجهاز';

  @override
  String get handinReviewGoneBody =>
      'استُلم من جهاز أُزيل من المحل، وكان قد عدّله بعد حذفه هنا. لم يُعَد إلى مكانه؛ ما كان على ذلك الجهاز محفوظ في سجل النشاط.';

  @override
  String get hubmPromoteButton => 'اجعل هذا الهاتف الجهاز الرئيسي';

  @override
  String get hubmPromoteHint =>
      'فقط إذا ضاع الجهاز الرئيسي أو تعطّل نهائياً. يتابع هذا الهاتف بالنسخة التي عليه.';

  @override
  String get hubmPromoteTitle => 'جعل هذا الهاتف الجهاز الرئيسي؟';

  @override
  String hubmPromoteText(String hub) {
    return 'لن يبقى «$hub» الجهاز الرئيسي. تتصل الأجهزة الأخرى بهذا الهاتف: يمسح كل منها رمزه مرة واحدة. ما كان على «$hub» وحده ولم يُرسله يبقى عليه، ويصل إلى هنا إن شُغّل مرة أخرى.';
  }

  @override
  String hubmCopyFrom(String when) {
    return 'نسخة المحل على هذا الهاتف من $when.';
  }

  @override
  String get hubmCopyUnknown =>
      'لم يستلم هذا الهاتف كل شيء من الجهاز الرئيسي من قبل.';

  @override
  String get hubmPromoteWord => 'رئيسي';

  @override
  String hubmTypeToConfirm(String word) {
    return 'اكتب $word للتأكيد';
  }

  @override
  String get hubmPromoteConfirm => 'اجعله الجهاز الرئيسي';

  @override
  String get hubmPromoted => 'هذا الهاتف هو الجهاز الرئيسي الآن.';

  @override
  String get hubmFollowButton => 'الاتصال بالجهاز الرئيسي الجديد';

  @override
  String get hubmFollowHint =>
      'إذا جُعل هاتف آخر الجهاز الرئيسي: امسح الرمز الذي يعرضه في الأجهزة والمزامنة ← إضافة جهاز. يحتفظ هذا الهاتف ببياناته وبرقمه.';

  @override
  String hubmFollowDone(String name) {
    return 'يتبع هذا الهاتف الآن «$name».';
  }

  @override
  String get hubmFollowOtherShop => 'هذا الرمز لمحل آخر.';

  @override
  String get hubmFollowTyped =>
      'امسح الرمز بالكاميرا: الرمز المكتوب لا يُعرف منه أي جهاز هو.';

  @override
  String get hubmFollowItself => 'هذا رمز هذا الهاتف نفسه.';

  @override
  String hubmCardsLockedTitle(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count بطاقة من «$name» مقفلة',
      many: '$count بطاقة من «$name» مقفلة',
      few: '$count بطاقات من «$name» مقفلة',
      two: 'بطاقتان من «$name» مقفلتان',
      one: 'بطاقة واحدة من «$name» مقفلة',
    );
    return '$_temp0';
  }

  @override
  String hubmCardsLockedText(String name) {
    return 'شُفّرت بمفتاح الجهاز الرئيسي القديم. أحضر المفتاح من نسخة احتياطية لـ«$name»، أو اشطب البطاقات. حتى ذلك الحين لا يبيعها أحد.';
  }

  @override
  String get hubmImportKey => 'استيراد مفتاح البطاقات';

  @override
  String hubmImportKeyHint(String name) {
    return 'اختر نسخة احتياطية صُنعت على «$name» واكتب كلمة مرورها. يُؤخذ منها مفتاح البطاقات فقط، ولا يتغير شيء آخر.';
  }

  @override
  String hubmImportKeyRisk(String name) {
    return 'فقط إذا كان «$name» لن يبيع مجدداً أبداً: البطاقة التي ما زال يبيعها ستُباع مرتين عندها.';
  }

  @override
  String get hubmImportPick => 'اختر النسخة الاحتياطية';

  @override
  String get hubmImportConfirm => 'استيراد';

  @override
  String hubmImportWrongKey(String name) {
    return 'لا تحمل هذه النسخة مفتاح هذه البطاقات. اختر نسخة صُنعت على «$name».';
  }

  @override
  String get hubmImportNoKey => 'لا تحمل هذه النسخة أي مفتاح للبطاقات.';

  @override
  String hubmImportDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يمكن بيع $count بطاقة مجدداً.',
      many: 'يمكن بيع $count بطاقة مجدداً.',
      few: 'يمكن بيع $count بطاقات مجدداً.',
      two: 'يمكن بيع بطاقتين مجدداً.',
      one: 'يمكن بيع بطاقة واحدة مجدداً.',
    );
    return '$_temp0';
  }

  @override
  String get hubmImportFailed =>
      'تعذّرت قراءة النسخة الاحتياطية. تحقق من الملف وكلمة المرور.';

  @override
  String get hubmWriteOff => 'شطبها';

  @override
  String hubmWriteOffTitle(String name) {
    return 'شطب بطاقات «$name»؟';
  }

  @override
  String hubmWriteOffText(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'تُعلَّم $count بطاقة غير مباعة ملغاة نهائياً. افعل هذا فقط إذا لم توجد أي نسخة احتياطية لـ«$name».',
      many:
          'تُعلَّم $count بطاقة غير مباعة ملغاة نهائياً. افعل هذا فقط إذا لم توجد أي نسخة احتياطية لـ«$name».',
      few:
          'تُعلَّم $count بطاقات غير مباعة ملغاة نهائياً. افعل هذا فقط إذا لم توجد أي نسخة احتياطية لـ«$name».',
      two:
          'تُعلَّم بطاقتان غير مباعتين ملغاتين نهائياً. افعل هذا فقط إذا لم توجد أي نسخة احتياطية لـ«$name».',
      one:
          'تُعلَّم بطاقة واحدة غير مباعة ملغاة نهائياً. افعل هذا فقط إذا لم توجد أي نسخة احتياطية لـ«$name».',
    );
    return '$_temp0';
  }

  @override
  String get hubmWriteOffConfirm => 'شطب';

  @override
  String hubmWriteOffDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'شُطبت $count بطاقة.',
      many: 'شُطبت $count بطاقة.',
      few: 'شُطبت $count بطاقات.',
      two: 'شُطبت بطاقتان.',
      one: 'شُطبت بطاقة واحدة.',
    );
    return '$_temp0';
  }

  @override
  String hubmReplacedTitle(String name) {
    return '«$name» هو الجهاز الرئيسي الآن';
  }

  @override
  String hubmReplacedText(String name) {
    return 'لم يعد هذا الهاتف يخدم الأجهزة الأخرى ولا يبيع البطاقات. اجعله جهازاً من أجهزة المحل: كل ما عليه ولا يملكه «$name» يذهب إليه، ومعه بطاقاته.';
  }

  @override
  String get hubmDemoteButton => 'اجعل هذا الهاتف جهازاً من أجهزة المحل';

  @override
  String hubmDemoted(String name) {
    return 'هذا الهاتف جهاز من أجهزة المحل الآن. يطابق كل شيء مع «$name».';
  }

  @override
  String hubmHandOverWaiting(String name) {
    return 'تذهب بطاقات هذا الهاتف إلى «$name» حالما يتصل به.';
  }

  @override
  String get hubmMoveButton => 'انقل الجهاز الرئيسي إلى هنا';

  @override
  String hubmMoveTitle(String name) {
    return 'جعل «$name» الجهاز الرئيسي؟';
  }

  @override
  String hubmMoveText(String name) {
    return 'يبقى الهاتفان مشغّلين. يأخذ «$name» كل شيء، البطاقات وقائمة الأجهزة، ويصبح الجهاز الرئيسي؛ ويصبح هذا الهاتف جهازاً من أجهزة المحل. الأجهزة المتصلة الآن تتبعه من تلقاء نفسها، والبقية تمسح الرمز الجديد مرة واحدة.';
  }

  @override
  String get hubmMoveConfirm => 'نقل';

  @override
  String hubmMoveNotConnected(String name) {
    return 'يجب أن يكون «$name» متصلاً الآن.';
  }

  @override
  String hubmMoving(String name) {
    return 'جارٍ نقل الجهاز الرئيسي إلى «$name»… لا تُباع بطاقات هنا في هذه الأثناء.';
  }

  @override
  String get hubmMoveCancel => 'إلغاء النقل';

  @override
  String get hubmMoveCancelled =>
      'أُلغي النقل. ما زال هذا الهاتف الجهاز الرئيسي.';

  @override
  String hubmCardsWait(String name) {
    return 'لا تُباع بطاقات على هذا الهاتف الآن: بطاقاته تذهب إلى «$name».';
  }

  @override
  String get hubmReplaceButton => 'استبدل بهاتف جديد';

  @override
  String hubmReplaceTitle(String name) {
    return 'استبدال «$name» بهاتف جديد؟';
  }

  @override
  String hubmReplaceText(String name) {
    return 'يأخذ الهاتف الجديد اسم «$name» وبادئة أرقامه، وتستمر أرقام أوراقه بعد آخر رقم لـ«$name» بألف. يُزال «$name»: وإن شُغّل مرة أخرى يسلّم ما لم يرسله قط.';
  }

  @override
  String get hubmReplaceConfirm => 'اعرض الرمز';

  @override
  String hubmReplacing(String name) {
    return 'الهاتف الجديد يحل محل «$name». امسح هذا الرمز عليه.';
  }

  @override
  String hubmAuditStep(String step) {
    return 'الخطوة: $step';
  }

  @override
  String get hubmStepStarted => 'بدأ النقل';

  @override
  String get hubmStepCancelled => 'أُلغي النقل';

  @override
  String get hubmStepTookOver => 'تسلّم';

  @override
  String get hubmStepDemoted => 'أصبح جهازاً من أجهزة المحل';

  @override
  String get hubmStepFollow => 'يتبع الجهاز الرئيسي الجديد';

  @override
  String hubmAuditCopyAt(String when) {
    return 'نسخة المحل من: $when';
  }

  @override
  String hubmAuditCards(String count) {
    return 'البطاقات: $count';
  }

  @override
  String get auditCodeWriteOff => 'شُطبت بطاقات جهاز رئيسي قديم';

  @override
  String get hubmFollowUnknownTitle => 'هذا الهاتف لا يعرف ذلك الجهاز';

  @override
  String hubmFollowUnknownText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. $count سجل من هذا الهاتف لم تُرسل قط: لن تصل إلى المحل. تبقى في النسخة الاحتياطية التي يصنعها الهاتف عند الانضمام.',
      many:
          'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. $count سجلاً من هذا الهاتف لم تُرسل قط: لن تصل إلى المحل. تبقى في النسخة الاحتياطية التي يصنعها الهاتف عند الانضمام.',
      few:
          'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. $count سجلات من هذا الهاتف لم تُرسل قط: لن تصل إلى المحل. تبقى في النسخة الاحتياطية التي يصنعها الهاتف عند الانضمام.',
      two: 'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. سجلان من هذا الهاتف لم يُرسلا قط: لن يصلا إلى المحل. يبقيان في النسخة الاحتياطية التي يصنعها الهاتف عند الانضمام.',
      one: 'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. سجل واحد من هذا الهاتف لم يُرسل قط: لن يصل إلى المحل. يبقى في النسخة الاحتياطية التي يصنعها الهاتف عند الانضمام.',
      zero: 'أُضيف إلى المحل بعد آخر مزامنة لهذا الهاتف، لذلك لا يستطيع هذا الهاتف الاتصال به وحده. اضغط «مغادرة المحل» أدناه، ثم انضم إلى المحل من جديد بهذا الرمز. أرسل هذا الهاتف كل شيء: لا يضيع شيء.',
    );
    return '$_temp0';
  }

  @override
  String get hubmFollowTaken =>
      'لدى الجهاز الرئيسي هاتف آخر برقم هذا الهاتف. غادر المحل، ثم انضم من جديد برمزه.';

  @override
  String get hubmFollowRemoved =>
      'أُزيل هذا الهاتف من المحل على الجهاز الرئيسي.';

  @override
  String get custUndoAfterHandOver =>
      'يمكن التراجع عن الدمج هنا بعد أن يتصل الجهاز الرئيسي السابق مرة أخرى.';

  @override
  String get invoiceItemsLayoutLabel => 'شكل المنتجات بالفاتورة';

  @override
  String get invoiceItemsLayoutList => 'قائمة';

  @override
  String get invoiceItemsLayoutTable => 'جدول';

  @override
  String get invoiceTableItem => 'الصنف';

  @override
  String get invoiceTableQty => 'الكمية';

  @override
  String get invoiceTablePrice => 'السعر';

  @override
  String get invoiceTableTotal => 'المجموع';

  @override
  String get invoiceItemsLayoutA4Hint =>
      'لطابعة الإيصالات. الفواتير التي تخرج بحجم A4 تكون جدولاً دائماً.';

  @override
  String get invoiceTableRefund => 'المردود';

  @override
  String get hubrBannerTitle => 'استُبدل هذا الهاتف كجهاز رئيسي';

  @override
  String hubrBannerWaiting(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$device» هو الجهاز الرئيسي الآن. $count سجل من هذا الهاتف تنتظر تسليمها إليه — أبقِ هذا الهاتف على شبكة المحل.',
      many:
          '«$device» هو الجهاز الرئيسي الآن. $count سجلاً من هذا الهاتف تنتظر تسليمها إليه — أبقِ هذا الهاتف على شبكة المحل.',
      few:
          '«$device» هو الجهاز الرئيسي الآن. $count سجلات من هذا الهاتف تنتظر تسليمها إليه — أبقِ هذا الهاتف على شبكة المحل.',
      two:
          '«$device» هو الجهاز الرئيسي الآن. سجلان من هذا الهاتف ينتظران تسليمهما إليه — أبقِ هذا الهاتف على شبكة المحل.',
      one:
          '«$device» هو الجهاز الرئيسي الآن. سجل واحد من هذا الهاتف ينتظر تسليمه إليه — أبقِ هذا الهاتف على شبكة المحل.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerFinish(String device) {
    return '«$device» هو الجهاز الرئيسي الآن. يسلّم هذا الهاتف ما تبقّى بمجرد أن يصل إليه.';
  }

  @override
  String hubrBannerDone(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'سُلِّم كل شيء إلى «$device»: $count سجل. أُحيل هذا الهاتف إلى التقاعد.',
      many:
          'سُلِّم كل شيء إلى «$device»: $count سجلاً. أُحيل هذا الهاتف إلى التقاعد.',
      few:
          'سُلِّم كل شيء إلى «$device»: $count سجلات. أُحيل هذا الهاتف إلى التقاعد.',
      two: 'سُلِّم كل شيء إلى «$device»: سجلان. أُحيل هذا الهاتف إلى التقاعد.',
      one:
          'سُلِّم كل شيء إلى «$device»: سجل واحد. أُحيل هذا الهاتف إلى التقاعد.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerDoneNone(String device) {
    return 'كان لدى «$device» كل ما على هذا الهاتف. أُحيل هذا الهاتف إلى التقاعد.';
  }

  @override
  String hubrBannerStranded(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'أحال «$device» هذا الهاتف إلى التقاعد، لكن $count سجل لم يمكن وضعها هناك وما زالت هنا فقط. لم يُحذف شيء — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      many:
          'أحال «$device» هذا الهاتف إلى التقاعد، لكن $count سجلاً لم يمكن وضعها هناك وما زالت هنا فقط. لم يُحذف شيء — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      few:
          'أحال «$device» هذا الهاتف إلى التقاعد، لكن $count سجلات لم يمكن وضعها هناك وما زالت هنا فقط. لم يُحذف شيء — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      two:
          'أحال «$device» هذا الهاتف إلى التقاعد، لكن سجلين لم يمكن وضعهما هناك وما زالا هنا فقط. لم يُحذف شيء — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
      one:
          'أحال «$device» هذا الهاتف إلى التقاعد، لكن سجلاً واحداً لم يمكن وضعه هناك وما زال هنا فقط. لم يُحذف شيء — خذ نسخة احتياطية من هذا الهاتف وأخبر المالك.',
    );
    return '$_temp0';
  }

  @override
  String get hubrRefusal =>
      'استُبدل هذا الهاتف كجهاز رئيسي، ولا يأخذ عملاً جديداً. القراءة والطباعة والمشاركة ما زالت تعمل. لاستخدامه من جديد، انضم إلى المحل كجهاز جديد.';

  @override
  String get hubrWaitingTitle => 'جهاز آخر هو الجهاز الرئيسي الآن';

  @override
  String get hubrWaitingText =>
      'لا يأخذ هذا الهاتف عملاً جديداً. يسلّم ما لم يرسله بمجرد أن يصل إلى الجهاز الرئيسي الجديد — أبقِه على شبكة المحل.';

  @override
  String hubrHandInText(String device) {
    return 'لا يأخذ هذا الهاتف عملاً جديداً. كل ما عليه ولا يملكه «$device» يُسلَّم إليه مرة واحدة، ثم يُحال هذا الهاتف إلى التقاعد.';
  }

  @override
  String get hubrHandInButton => 'سلّم الآن';

  @override
  String get hubrDeviceWaiting =>
      'استُبدل كجهاز رئيسي — يسلّم ما لم يرسله عندما يتصل.';

  @override
  String hubrDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'استُبدل كجهاز رئيسي — يسلّم الآن: وصل $count مستند حتى الآن.',
      many: 'استُبدل كجهاز رئيسي — يسلّم الآن: وصل $count مستنداً حتى الآن.',
      few: 'استُبدل كجهاز رئيسي — يسلّم الآن: وصلت $count مستندات حتى الآن.',
      two: 'استُبدل كجهاز رئيسي — يسلّم الآن: وصل مستندان حتى الآن.',
      one: 'استُبدل كجهاز رئيسي — يسلّم الآن: وصل مستند واحد حتى الآن.',
    );
    return '$_temp0';
  }

  @override
  String hubrDeviceDone(String when) {
    return 'استُبدل كجهاز رئيسي — سلّم كل ما لديه وأُحيل إلى التقاعد في $when.';
  }

  @override
  String hubrDeleteKeptTitle(String invoice) {
    return 'أُبقيت الفاتورة $invoice';
  }

  @override
  String hubrDeleteKeptText(String invoice, String device) {
    return 'حُذفت الفاتورة $invoice على «$device» أثناء غيابه، وهي باقية هنا.';
  }

  @override
  String hubrDeleteKeptReturns(String returns) {
    return 'مرتجعاتها هناك لم تصل إلى المحل: $returns — راجع النقود.';
  }

  @override
  String hubrDeleteKeptReturn(String number, String amount) {
    return 'المرتجع $number، أُعيد $amount';
  }

  @override
  String get hubrDeleteIt => 'احذفها';

  @override
  String get hubrDeleteKeptConfirm =>
      'تُحذف من كل الأجهزة، مع موادها والمرتجعات الموجودة على هذا الهاتف. تبقى قيود الدفتر، بدون الربط.';

  @override
  String get hubrAuditDeleteKept => 'أُبقيت فاتورة حُذفت على جهاز آخر';

  @override
  String get prmPermSellPartial => 'البيع بدفعة جزئية';

  @override
  String get prmPermViewDebts => 'فتح الديون';

  @override
  String get prmPermViewCustomers => 'فتح الزبائن';

  @override
  String get prmPermAddCustomers => 'إضافة زبائن';

  @override
  String get prmPermAddProducts => 'إضافة منتجات';

  @override
  String get prmPermEditPrices => 'تغيير أسعار المنتجات';

  @override
  String get prmPermManageExpenses => 'تعديل المصاريف وحذفها';

  @override
  String get prmPermManageDevices => 'الأجهزة والمزامنة';

  @override
  String get prmPermCloseShift => 'إغلاق ورديته وعدّ النقد';

  @override
  String get prmGroupSelling => 'البيع';

  @override
  String get prmGroupInvoices => 'الفواتير والمرتجعات والإلغاء';

  @override
  String get prmGroupDebts => 'الديون والدفعات';

  @override
  String get prmGroupCustomers => 'الزبائن';

  @override
  String get prmGroupProducts => 'المنتجات والأسعار';

  @override
  String get prmGroupCards => 'أكواد البطاقات';

  @override
  String get prmGroupExpenses => 'المصاريف';

  @override
  String get prmGroupShifts => 'الورديات ودرج النقد';

  @override
  String get prmGroupReports => 'الإحصائيات والأرباح';

  @override
  String get prmGroupAdmin => 'الإعدادات والمستخدمون والنسخ الاحتياطي والأجهزة';

  @override
  String get prmScopeTitle => 'ما الذي يراه في القوائم';

  @override
  String get prmScopeHint =>
      'لكل قائمة: كل المحل، أو الجهاز الذي يعمل عليه فقط، أو ما سجّله هو فقط.';

  @override
  String get prmScopeInvoices => 'الفواتير';

  @override
  String get prmScopeReturns => 'المرتجعات';

  @override
  String get prmScopePayments => 'دفعات الديون';

  @override
  String get prmScopeShifts => 'الورديات';

  @override
  String get prmScopeExpenses => 'المصاريف';

  @override
  String get prmScopeAll => 'كل المحل';

  @override
  String get prmScopeDevice => 'هذا الجهاز فقط';

  @override
  String get prmScopeOwn => 'ما سجّله هو فقط';

  @override
  String get prmScopeNoteOwn => 'ترى ما سجّلته أنت فقط.';

  @override
  String get prmScopeNoteDevice => 'ترى ما سُجّل على هذا الجهاز فقط.';

  @override
  String get prmAppLockTitle => 'أدخل الرمز لفتح التطبيق';

  @override
  String get prmAskPinOnOpenTitle => 'طلب الرمز عند فتح التطبيق';

  @override
  String get prmAskPinOnOpenSubtitle =>
      'على هذا الجهاز فقط. عند الإيقاف: يفتح التطبيق مباشرة ولا يُطلب الرمز إلا للأجزاء المحمية.';

  @override
  String get prmCountersCatalogTitle =>
      'الأجهزة الأخرى يمكنها إضافة منتجات وتغيير الأسعار';

  @override
  String get prmCountersCatalogSubtitle =>
      'عند الإيقاف: المنتجات وأسعارها تُغيَّر من الجهاز الرئيسي فقط. الأجهزة الأخرى تستمر في بيع كل شيء.';

  @override
  String get prmCountersCatalogUsers =>
      'في هذا المحل مستخدمون: دور كل مستخدم هو الذي يحدد («إضافة منتجات»، «تغيير أسعار المنتجات»).';

  @override
  String get prmCountersCatalogOff =>
      'إضافة المنتجات وتغيير أسعارها متوقفة على هذا الجهاز. تُفعَّل من الجهاز الرئيسي: الإعدادات ← أجهزة المحل الأخرى.';

  @override
  String get prmOpenCounterNote =>
      'هذا المحل بلا مستخدمين: هذا الجهاز يبيع ويستلم الدفعات ويسجّل المرتجعات والمصاريف بدون رمز. الإعدادات والنسخ الاحتياطي والأجهزة تطلب رمز المحل.';

  @override
  String get sfxChipConnecting => 'جارٍ الاتصال…';

  @override
  String get sfxLeftTitle => 'غادر هذا الهاتف المحل';

  @override
  String get sfxLeftText =>
      'ما زال عليه مستخدمو المحل ورمز قفل المالك: سيبقى يسأل «من يبيع الآن؟» ويطلب ذلك الرمز في الأماكن المحمية.';

  @override
  String get sfxLeftResetHint =>
      '«إعادة تعيين المستخدمين والرمز» تجعل هذا الهاتف يبدأ من جديد: تُؤخذ أولاً نسخة احتياطية كاملة، ثم يُزال المستخدمون ورمز القفل. تبقى المبيعات وكل البيانات الأخرى.';

  @override
  String get sfxLeftNeedsPin =>
      'يلزم لذلك رمز قفل مالك المحل. بدونه لا يتغيّر شيء: يستطيع مالك المحل فعل ذلك على هذا الهاتف. ولاستخدام الهاتف لشيء آخر تماماً، امسح بيانات سوقي من إعدادات أندرويد (التطبيقات ← سوقي ← التخزين).';

  @override
  String get sfxResetAction => 'إعادة تعيين المستخدمين والرمز';

  @override
  String get sfxLeftLater => 'ليس الآن';

  @override
  String get sfxLeftHide => 'إخفاء';

  @override
  String get sfxLeftHidden =>
      'أُخفي من هنا. يبقى في الإعدادات ← الأجهزة والمزامنة.';

  @override
  String get sfxResetConfirmTitle => 'إعادة تعيين المستخدمين والرمز؟';

  @override
  String get sfxResetConfirmText =>
      'أولاً تُؤخذ نسخة احتياطية كاملة من هذا الهاتف وتُحفظ في Download/Souqi/Backups. ثم يُزال كل المستخدمين ما عدا المالك، ويُمسح رمز القفل ورمز استرجاعه. تبقى المبيعات والعملاء وكل شيء آخر.';

  @override
  String get sfxResetPinReason =>
      'أدخل رمز قفل مالك المحل لإعادة تعيين المستخدمين والرمز.';

  @override
  String get sfxResetBackupSavedText =>
      'كل ما على هذا الهاتف موجود في هذا الملف، في Download/Souqi/Backups. احتفظ بكلمة سره. «إعادة التعيين الآن» تزيل المستخدمين ورمز القفل، والإلغاء لا يغيّر شيئاً.';

  @override
  String get sfxResetNow => 'إعادة التعيين الآن';

  @override
  String get sfxResetNothingTitle => 'لم يتغيّر شيء';

  @override
  String get sfxResetBackupFailed =>
      'تعذّر أخذ النسخة الاحتياطية، فلم يُعَد تعيين المستخدمين ولا الرمز.';

  @override
  String get sfxResetDone =>
      'أُعيد تعيين المستخدمين والرمز. هذا الهاتف لا يسأل من يبيع، ولا رمز قفل عليه.';

  @override
  String get sfxAuditUsersPinReset => 'إعادة تعيين المستخدمين ورمز القفل';

  @override
  String sfxAuditUsersRemoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'أُزيل $count مستخدم',
      many: 'أُزيل $count مستخدماً',
      few: 'أُزيل $count مستخدمين',
      two: 'أُزيل مستخدمان',
      one: 'أُزيل مستخدم واحد',
      zero: 'لم يُزَل أي مستخدم',
    );
    return '$_temp0';
  }

  @override
  String get sfxAuditPinCleared => 'مُسح رمز القفل';

  @override
  String get grdDamagedTitle => 'ملف بيانات المحل تالف';

  @override
  String get grdDamagedBody =>
      'فحص سوقي ملف بياناته على هذا الهاتف فوجده تالفاً، فلم يفتحه. لم يُحذف شيء: وُضع الملف التالف جانباً كما هو.';

  @override
  String grdDamagedKept(String name) {
    return 'محفوظ على هذا الهاتف باسم «$name». سوقي لا يحذفه أبداً؛ لا يزول إلا بحذف التطبيق أو بياناته.';
  }

  @override
  String grdDamagedReason(String reason) {
    return 'للمطوّر: $reason';
  }

  @override
  String get grdDamagedRestore => 'استعادة نسخة احتياطية';

  @override
  String get grdDamagedRestoreHint =>
      'اختر ملف نسخة احتياطية من سوقي (.souqi). يعود المحل كما كان عند إنشاء تلك النسخة. ترخيص هذا الهاتف يبقى.';

  @override
  String grdDamagedLatestWhere(String where) {
    return 'تلك النسخة موجودة في: $where';
  }

  @override
  String get grdDamagedRetryHint => '«إعادة المحاولة» تفحص الملف مرة أخرى.';

  @override
  String get grdDamagedStill => 'ما زال الملف تالفاً.';

  @override
  String get grdDamagedStartEmpty => 'البدء بمحل فارغ';

  @override
  String get grdStartEmptyTitle => 'البدء بمحل فارغ؟';

  @override
  String get grdStartEmptyText =>
      'سيفتح سوقي كما على هاتف جديد: بلا منتجات ولا زبائن ولا فواتير ولا ديون. يبقى الملف التالف محفوظاً جانباً، لكن التطبيق لن يستطيع قراءته. إن كانت لديك نسخة احتياطية فاستعدها بدلاً من ذلك.';

  @override
  String get grdStartEmptyCheck => 'فهمت: سيبدأ المحل فارغاً';

  @override
  String get grdStartEmptyConfirm => 'ابدأ فارغاً';

  @override
  String get grdDamagedCounterNote =>
      'كان هذا الهاتف أحد أجهزة محل. ما باعه ولم يرسله بعد إلى الجهاز الرئيسي موجود في الملف التالف فقط. ابدأ فارغاً ثم انضمّ إلى المحل من جديد (الإعدادات ← الأجهزة والمزامنة ← الانضمام إلى محل) — أو استعد نسخة احتياطية صُنعت على هذا الهاتف: يعمل عندها وحده، ببياناته حتى تلك النسخة.';

  @override
  String get grdDamagedMainNote =>
      'كان هذا الهاتف الجهاز الرئيسي للمحل. الأسلم: على أحد الأجهزة الأخرى افتح الإعدادات ← الأجهزة والمزامنة واختر «اجعل هذا الهاتف الجهاز الرئيسي»، ثم ابدأ هنا فارغاً وانضمّ إلى المحل من جديد. إذا استعدت نسخة احتياطية هنا فسيعمل هذا الهاتف وحده، وعلى الأجهزة الأخرى أن تنضمّ إليه من جديد.';

  @override
  String get grdLostTitle => 'ملف بيانات المحل غير موجود';

  @override
  String get grdLostBody =>
      'الملف الذي كان يحفظ بيانات المحل على هذا الهاتف لم يعد موجوداً — أندرويد يزيل ملف البيانات الذي يجده تالفاً. لا تعود البيانات إلا من نسخة احتياطية.';

  @override
  String get sfxLeftKeep => 'إبقاء المستخدمين والرمز';

  @override
  String get sfxLeftKept => 'لم يتغيّر شيء. لن يظهر هذا التنبيه مرة أخرى.';

  @override
  String get sfxResetBackUpAndReset => 'نسخ احتياطي ثم إعادة تعيين';

  @override
  String lstUserRemoved(String name) {
    return '$name (أُزيل)';
  }

  @override
  String lstVoidedBy(String name) {
    return 'ألغاها $name';
  }

  @override
  String get lstFilterDeviceTip => 'تصفية حسب الجهاز';

  @override
  String get lstFilterUserTip => 'تصفية حسب المستخدم';

  @override
  String get lstFactDevice => 'الجهاز';

  @override
  String get lstFactUser => 'سُجّل بواسطة';

  @override
  String get lstRefusedInvoiceOwn =>
      'هذه الفاتورة سجّلها مستخدم آخر. يمكنك فتح الفواتير التي سجّلتها أنت فقط.';

  @override
  String get lstRefusedInvoiceDevice =>
      'هذه الفاتورة سُجّلت على جهاز آخر. على هذا الجهاز يمكنك فتح فواتيره فقط.';

  @override
  String get lstRefusedReturnOwn =>
      'هذا المرتجع سجّله مستخدم آخر. يمكنك فتح المرتجعات التي سجّلتها أنت فقط.';

  @override
  String get lstRefusedReturnDevice =>
      'هذا المرتجع سُجّل على جهاز آخر. على هذا الجهاز يمكنك فتح مرتجعاته فقط.';

  @override
  String get lstRefusedReceiptOwn =>
      'هذه الدفعة سجّلها مستخدم آخر. يمكنك فتح الدفعات التي سجّلتها أنت فقط.';

  @override
  String get lstRefusedReceiptDevice =>
      'هذه الدفعة سُجّلت على جهاز آخر. على هذا الجهاز يمكنك فتح دفعاته فقط.';

  @override
  String get lstLedgerBalanceNote =>
      'الرصيد هو رصيد الزبون الكامل في المحل. القائمة تعرض جزءًا من حركاته فقط.';

  @override
  String get lstDeleteNeedsNoFilter =>
      'اختر كل الأجهزة وكل المستخدمين لحذف مدة';

  @override
  String shxOtherOpen(String count) {
    return 'ورديات أخرى مفتوحة: $count';
  }

  @override
  String shxOtherOpenMore(String count) {
    return 'وغيرها: $count';
  }

  @override
  String get shxNotYours => 'هذه الوردية ليست من الورديات التي يمكنك رؤيتها.';

  @override
  String get shxZTitle => 'تقرير Z';

  @override
  String get shxZClosedShifts => 'الورديات المغلقة';

  @override
  String get shxZOpenShifts => 'ما زالت مفتوحة';

  @override
  String get shxZOpenNote =>
      'الورديات المفتوحة مذكورة في القائمة لكنها غير محسوبة في الإجماليات.';

  @override
  String get shxZByOpening => 'تُحسب الوردية في اليوم الذي فُتحت فيه.';

  @override
  String get shxZByDevice => 'حسب الجهاز';

  @override
  String get shxZDevice => 'الجهاز';

  @override
  String get shxZShopTotal => 'إجمالي المحل';

  @override
  String get shxZShiftList => 'ورديات هذا التقرير';

  @override
  String shxZNotListed(String count) {
    return 'ورديات غير مذكورة هنا: $count';
  }

  @override
  String get shxZEmpty => 'لا توجد ورديات في هذه الفترة';

  @override
  String get sfxLeftTextPin =>
      'ما زال عليه رمز قفل مالك المحل، ويطلبه في الأماكن المحمية.';

  @override
  String get sfxLeftTextQuiet =>
      'ما زال عليه مستخدمو المحل ورمز قفل المالك. لا يسأل «من يبيع الآن؟»، لكنه يطلب ذلك الرمز في الأماكن المحمية.';

  @override
  String get sfxLeftTextUsers =>
      'ما زال عليه مستخدمو المحل: سيبقى يسأل «من يبيع الآن؟».';

  @override
  String get sfxLeftTextUsersQuiet =>
      'ما زال عليه مستخدمو المحل. لا يسأل «من يبيع الآن؟».';

  @override
  String get sfxLeftResetHintPin =>
      '«إزالة رمز قفل المحل» تجعل هذا الهاتف يبدأ من جديد: تُؤخذ أولاً نسخة احتياطية كاملة، ثم يُزال رمز القفل ورمز استرجاعه. تبقى المبيعات وكل البيانات الأخرى.';

  @override
  String get sfxResetActionPin => 'إزالة رمز قفل المحل';

  @override
  String get sfxLeftKeepPin => 'إبقاء الرمز';

  @override
  String get sfxResetConfirmTitlePin => 'إزالة رمز قفل المحل؟';

  @override
  String get sfxResetConfirmTextPin =>
      'أولاً تُؤخذ نسخة احتياطية كاملة من هذا الهاتف وتُحفظ في Download/Souqi/Backups. ثم يُمسح رمز القفل ورمز استرجاعه. تبقى المبيعات والعملاء وكل شيء آخر.';

  @override
  String get sfxResetBackUpAndRemove => 'نسخ احتياطي ثم إزالة';

  @override
  String get sfxResetPinReasonPin =>
      'أدخل رمز قفل مالك المحل لإزالته من هذا الهاتف.';

  @override
  String get sfxResetBackupSavedTextPin =>
      'كل ما على هذا الهاتف موجود في هذا الملف، في Download/Souqi/Backups. احتفظ بكلمة سره. «الإزالة الآن» تزيل رمز القفل، والإلغاء لا يغيّر شيئاً.';

  @override
  String get sfxResetNowPin => 'الإزالة الآن';

  @override
  String get sfxResetBackupFailedPin =>
      'تعذّر أخذ النسخة الاحتياطية، فلم يُزَل رمز القفل.';

  @override
  String get sfxResetDonePin =>
      'أُزيل رمز القفل. لا رمز قفل على هذا الهاتف الآن.';

  @override
  String get fixAuditOverpaid => 'دفعة أكبر من الدين';

  @override
  String fixOverpaidTitle(String customer) {
    return '«$customer» دفع أكثر من الدين';
  }

  @override
  String fixOverpaidText(String paid, String extra) {
    return 'سجّل جهازان دفعة دون أن يعلم أحدهما بالآخر. كانت الدفعة الأخيرة $paid؛ منها $extra أكثر مما على الزبون وأصبحت رصيداً له.';
  }

  @override
  String fixOverpaidRefund(String amount) {
    return 'إرجاع $amount';
  }

  @override
  String get fixOverpaidKeep => 'إبقاؤه رصيداً للزبون';

  @override
  String get fixOverpaidNote => 'إرجاع مبلغ زائد';

  @override
  String fixOverpaidRefunded(String amount) {
    return 'أعد $amount للزبون. تم تصحيح الحساب.';
  }

  @override
  String fixPaymentReversedOn(String device) {
    return 'هذه الدفعة أُلغيت من قبل على «$device».';
  }

  @override
  String fixEntryReversedOn(String device) {
    return 'هذه الحركة أُلغيت من قبل على «$device».';
  }

  @override
  String get fixPayOverTitle => 'أكثر مما على الزبون';

  @override
  String fixPayOwesOnly(String amount) {
    return 'على الزبون $amount فقط.';
  }

  @override
  String get fixPayOwesNothing => 'ليس على الزبون أي دين.';

  @override
  String fixPayHasCredit(String amount) {
    return 'ليس على الزبون أي دين، وله رصيد $amount.';
  }

  @override
  String fixPayExtraCredit(String paid, String extra) {
    return 'هذه الدفعة $paid. الزائد $extra يصبح رصيداً للزبون.';
  }

  @override
  String get fixPaySaveCredit => 'حفظ مع الرصيد';

  @override
  String get fixInvoicePaid => 'مدفوعة بالكامل';

  @override
  String fixInvoiceRemaining(String left, String total) {
    return 'المتبقي $left من $total';
  }

  @override
  String fixInvoiceUnpaid(String left) {
    return 'غير مدفوعة بعد: $left';
  }

  @override
  String get fixPayChecking => 'جارٍ التحقق من الرصيد…';

  @override
  String get fixAskWhoTitle => 'السؤال عمن يبيع في كل مرة';

  @override
  String get fixAskWhoSubtitle =>
      'على هذا الجهاز فقط. عند الإيقاف: يبقى المستخدم مسجلاً حتى يغلق ورديته أو يضغط «تبديل المستخدم». الأماكن المحمية تطلب الرمز من جديد.';

  @override
  String get fixOwnPinTitle => 'رمزك من جديد';

  @override
  String get fixOwnPinText =>
      'سجلت الدخول منذ مدة. هذا الجزء من التطبيق يطلب رمزك من جديد.';

  @override
  String get fixZPerDevice => 'تقرير Z لكل جهاز';

  @override
  String get fixZWholeShop => 'تقرير Z للمحل كله';

  @override
  String get fixProductEnable => 'إعادة التفعيل';

  @override
  String fixProductEnabled(String name) {
    return '«$name» معروض للبيع من جديد.';
  }

  @override
  String get fixProductOffNote => 'هذا المنتج معطّل: لا يظهر عند البيع.';

  @override
  String fixBarcodeOfInactive(String name) {
    return 'هذا الباركود يخص المنتج المحذوف أو المعطّل «$name».';
  }

  @override
  String fixProductRestore(String name) {
    return 'استعادة «$name»';
  }

  @override
  String get fixPermCorrectOthers => 'إرجاع أو إلغاء مبيعات مستخدمين آخرين';

  @override
  String get fixOthersHint =>
      'لإرجاع أو إلغاء عملية بيع لمستخدم آخر، ابحث برقم فاتورتها.';

  @override
  String get fixPaymentsTitle => 'المدفوعات';

  @override
  String get fixPaymentsTotal => 'المقبوض';

  @override
  String fixPaymentsCount(int count, String shown) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$shown دفعة',
      many: '$shown دفعة',
      few: '$shown دفعات',
      two: 'دفعتان',
      one: 'دفعة واحدة',
      zero: 'لا دفعات',
    );
    return '$_temp0';
  }

  @override
  String get fixPaymentsEmpty => 'لا توجد دفعات في هذه الفترة.';

  @override
  String get stkAuditWriteOff => 'شطب بضاعة';

  @override
  String get stkAuditWriteOffCancel => 'إلغاء شطب بضاعة';

  @override
  String get stkAuditSettings => 'تغيير إعدادات المخزون';

  @override
  String get stkAuditRestZero => 'ما لم يُجرد أصبح صفراً';

  @override
  String get stkAuditBelowZero => 'بيع أكثر من الموجود بإذن مدير';

  @override
  String get stkAuditOversold => 'بيع أكثر من الموجود';

  @override
  String get stkAuditCountAgain => 'يلزم جرد منتج من جديد';

  @override
  String stkReviewOversoldTitle(String name) {
    return '«$name»: بيع أكثر من الموجود';
  }

  @override
  String stkReviewOversoldText(String qty) {
    return 'بيع $qty زيادة عمّا كان موجوداً. عمليات البيع باقية كما هي. عُدّ المنتج عند الرف.';
  }

  @override
  String stkReviewCountAgainTitle(String name) {
    return 'اجرد «$name» من جديد';
  }

  @override
  String stkReviewCountAgainText(String old, String unit) {
    return 'سجّله جهاز آخر بوحدة «$old»، ووحدته الآن «$unit». قد لا يكون العدد صحيحاً حتى تعدّه.';
  }

  @override
  String stkHandInCount(String name, String qty) {
    return 'جرد «$name»: $qty';
  }

  @override
  String stkHandInWriteOff(String name, String qty) {
    return 'شطب «$name»: $qty';
  }

  @override
  String stkHandInOther(String name) {
    return 'حركة مخزون «$name»';
  }

  @override
  String get stkReasonDamaged => 'تالف';

  @override
  String get stkReasonExpired => 'منتهي الصلاحية';

  @override
  String get stkReasonOwnUse => 'استعمال المحل';

  @override
  String get stkReasonTheft => 'سرقة';

  @override
  String get stkReasonOther => 'سبب آخر';

  @override
  String get stkFactOn => 'تم تشغيل المخزون';

  @override
  String get stkFactOff => 'تم إيقاف المخزون';

  @override
  String get stkBelowWarn => 'تنبيه فقط';

  @override
  String get stkBelowForbid => 'منع';

  @override
  String get stkBelowOff => 'بلا تنبيه';

  @override
  String stkFactBelow(String mode) {
    return 'البيع بأكثر من الموجود: $mode';
  }

  @override
  String get stkFactCountersOn => 'الأجهزة الأخرى تجرد المخزون';

  @override
  String get stkFactCountersOff => 'الأجهزة الأخرى لا تجرد المخزون';

  @override
  String get licenseFeatureInventory => 'المخزون';

  @override
  String get licenseFeaturePurchases => 'الموردون والمشتريات';

  @override
  String get licenseFeatureMultiLocation => 'عدة مستودعات';

  @override
  String get stkPermView => 'فتح قائمة المخزون وسجل حركة المنتج';

  @override
  String get stkPermCount => 'جرد المخزون الأول';

  @override
  String get stkPermAdjust => 'جرد منتج وشطب البضاعة وتحديد الحد الأدنى';

  @override
  String get stkPermSellBelow => 'البيع بأكثر من المتوفر حيث يكون ممنوعاً';

  @override
  String get stkTitle => 'المخزون';

  @override
  String get stkSettingsUse => 'متابعة المخزون';

  @override
  String get stkSettingsUseHint =>
      'كم بقي من كل منتج. كل منتج يبدأ «لم يُجرد بعد»، ولا يتغير شيء في البيع حتى تجرده.';

  @override
  String get stkSwitchOffTitle => 'إيقاف متابعة المخزون؟';

  @override
  String get stkSwitchOffText =>
      'تختفي الأعداد ولا يُحذف شيء. إذا فعّلتها لاحقًا يجب جرد كل المنتجات من جديد، لأن المبيعات في هذه الفترة لا تُحسب.';

  @override
  String get stkSwitchOff => 'إيقاف';

  @override
  String get stkSettingsBelowZero => 'البيع بأكثر من الموجود';

  @override
  String get stkForbidOffline =>
      'كل جهاز يعرف أعداده فقط: إذا انقطع الاتصال قد يبيع جهازان آخر قطعة. يبقى البيعان صحيحين ويخبرك الجهاز الرئيسي بذلك.';

  @override
  String get stkSettingsCounters => 'الأجهزة الأخرى تجرد المخزون';

  @override
  String get stkSettingsCountersHint =>
      'لمحل بلا مستخدمين. مع وجود مستخدمين تحدد الأدوار ذلك.';

  @override
  String get stkCountersOff =>
      'جرد المخزون متوقف على هذا الجهاز. يُفعَّل من الجهاز الرئيسي: الإعدادات ← المخزون.';

  @override
  String get stkRestZero => 'كل ما لم يُجرد = 0';

  @override
  String get stkRestZeroHint =>
      'لمحل جديد رفوفه فارغة، أو في نهاية الجرد الأول.';

  @override
  String stkRestZeroText(String count) {
    return 'منتجات لم تُجرد بعد: $count. سيُسجَّل عددها 0. ما جردته يبقى كما هو.';
  }

  @override
  String get stkRestZeroNone => 'كل المنتجات مجرودة.';

  @override
  String stkRestZeroDone(String count) {
    return 'منتجات سُجِّل عددها 0: $count';
  }

  @override
  String get stkSetZero => 'سجّل 0';

  @override
  String get stkAskRolesTitle => 'إعطاء المديرين صلاحيات المخزون؟';

  @override
  String get stkAskRolesText =>
      'الأدوار الموجودة لا تأخذ شيئًا جديدًا وحدها. يستطيع المديرون بعدها رؤية المخزون والجرد وتسجيل التالف والبيع بأكثر من الموجود.';

  @override
  String get stkAskRolesCosts => 'ورؤية التكلفة وقيمة المخزون أيضًا';

  @override
  String get stkAskRolesYes => 'أعطهم';

  @override
  String get stkAskRolesNo => 'لا';

  @override
  String stkProgress(String counted, String total) {
    return 'جُرد $counted من $total';
  }

  @override
  String stkFilterLow(String count) {
    return 'قارب النفاد ($count)';
  }

  @override
  String stkFilterNotCounted(String count) {
    return 'لم يُجرد ($count)';
  }

  @override
  String stkFilterBelow(String count) {
    return 'تحت الصفر ($count)';
  }

  @override
  String get stkNotCounted => 'لم يُجرد بعد';

  @override
  String stkMinimumIs(String qty) {
    return 'الحد الأدنى $qty';
  }

  @override
  String get stkListEmpty => 'لا منتجات هنا';

  @override
  String get stkCountAction => 'جرد';

  @override
  String get stkInStock => 'الموجود';

  @override
  String stkCountedOn(String date) {
    return 'جُرد في $date';
  }

  @override
  String stkLastSale(String date) {
    return 'آخر بيع $date';
  }

  @override
  String get stkICounted => 'جردتُ…';

  @override
  String get stkWriteOff => 'تسجيل تالف أو فاقد';

  @override
  String get stkMinimum => 'الحد الأدنى';

  @override
  String get stkMinimumHint => 'ينبّهك التطبيق عندما يبقى هذا العدد أو أقل.';

  @override
  String get stkMinimumNone => 'بلا حد: ينبّهك عند 0';

  @override
  String get stkMinimumRemove => 'بلا حد';

  @override
  String get stkHistory => 'الحركات';

  @override
  String get stkHistoryEmpty => 'لا حركات بعد';

  @override
  String stkLeft(String qty) {
    return 'بقي $qty';
  }

  @override
  String get stkLeftArchived => 'سنة مؤرشفة';

  @override
  String get stkMoveOpening => 'الجرد الأول';

  @override
  String get stkMoveCount => 'جرد';

  @override
  String get stkMoveCountFix => 'تصحيح جرد';

  @override
  String get stkMoveSale => 'بيع';

  @override
  String get stkMoveSaleVoid => 'إلغاء بيع';

  @override
  String get stkMoveReturn => 'مرتجع';

  @override
  String get stkMovePurchase => 'شراء';

  @override
  String get stkMovePurchaseVoid => 'إلغاء شراء';

  @override
  String get stkMovePurchaseReturn => 'مرتجع إلى المورّد';

  @override
  String get stkMoveTransferOut => 'نقل إلى مكان آخر';

  @override
  String get stkMoveTransferIn => 'نقل من مكان آخر';

  @override
  String get stkMoveWriteOff => 'تالف أو فاقد';

  @override
  String get stkMoveMerge => 'دمج منتجين';

  @override
  String get stkMoveCost => 'تغيير التكلفة';

  @override
  String get stkMoveReversal => 'إلغاء تالف أو فاقد';

  @override
  String get stkMoveOther => 'حركة مخزون';

  @override
  String get stkCancelWriteOff => 'إلغاء التسجيل';

  @override
  String stkCancelWriteOffText(String qty) {
    return 'تعود $qty إلى المخزون.';
  }

  @override
  String get stkCancelled => 'أُلغي';

  @override
  String get stkCountTitle => 'كم الموجود؟';

  @override
  String stkCountNow(String qty) {
    return 'في التطبيق الآن: $qty';
  }

  @override
  String get stkCountedLabel => 'العدد';

  @override
  String get stkQtyInvalid => 'اكتب عددًا';

  @override
  String get stkHowMany => 'الكمية';

  @override
  String get stkReason => 'السبب';

  @override
  String get stkNote => 'ملاحظة (اختياري)';

  @override
  String get stkCountTitlePage => 'جرد المخزون';

  @override
  String get stkCountHint => 'امسح منتجًا، اكتب عدده، ثم امسح التالي.';

  @override
  String get stkModeType => 'اكتب العدد';

  @override
  String get stkModeOne => '+1 لكل مسحة';

  @override
  String get stkSaveScan => 'احفظ وامسح التالي';

  @override
  String get stkNotThisOne => 'ليس هذا';

  @override
  String stkAlreadyTitle(String name, String qty) {
    return '«$name»: الموجود $qty';
  }

  @override
  String get stkAlreadyText =>
      'هل تضيف إليه ما تجرده الآن (رف ثانٍ)، أم تستبدله؟';

  @override
  String get stkAlreadyAdd => 'أضف';

  @override
  String get stkAlreadyReplace => 'استبدل';

  @override
  String stkAddsTo(String qty) {
    return 'يُضاف إلى $qty';
  }

  @override
  String stkPerPackage(String package, String qty) {
    return 'بالـ $package: كل واحد = $qty';
  }

  @override
  String stkIsInAll(String qty) {
    return '= $qty';
  }

  @override
  String get stkCountedJustNow => 'جُرد الآن';

  @override
  String get stkNextUncounted => 'لم يُجرد بعد';

  @override
  String get stkAllCounted => 'كل المنتجات مجرودة';

  @override
  String stkNotTracked(String name) {
    return '«$name» لا يُتابَع مخزونه. غيّر ذلك في صفحة المنتج.';
  }

  @override
  String get stkNotFound => 'لا منتج بهذا الاسم أو الباركود';

  @override
  String stkSavedLine(String name, String qty) {
    return '«$name»: $qty';
  }

  @override
  String stkCostOne(String currency) {
    return 'تكلفة الواحد ($currency)';
  }

  @override
  String get stkValueTitle => 'قيمة المخزون';

  @override
  String get stkValueTotal => 'القيمة بالتكلفة';

  @override
  String stkValueUnknown(String count) {
    return 'بلا تكلفة وغير محسوبة: $count';
  }

  @override
  String get stkValueBelow => 'تحت الصفر: اجردها من جديد';

  @override
  String get stkValueBelowHint =>
      'هذه الأعداد خطأ وليست بضاعة، ولا تُطرح من القيمة.';

  @override
  String get stkValueEmpty => 'لا شيء مجرود بعد';

  @override
  String stkValueDevice(String time) {
    return 'كما يعرفها هذا الجهاز، الساعة $time';
  }

  @override
  String stkHomeLow(String count) {
    return 'قارب النفاد: $count';
  }

  @override
  String stkOnlyLeft(String qty) {
    return 'بقي $qty فقط';
  }

  @override
  String stkWillBe(String qty) {
    return 'سيصبح المخزون $qty';
  }

  @override
  String stkShortLine(String name, String qty) {
    return '$name: الموجود $qty';
  }

  @override
  String stkForbidden(String items) {
    return 'لا يكفي المخزون. $items';
  }

  @override
  String stkPinReason(String items) {
    return 'البيع بأكثر من الموجود. $items';
  }

  @override
  String get stkReturnShelf => 'إلى الرف';

  @override
  String get stkReturnDamaged => 'تالف';

  @override
  String get stkTrack => 'متابعة مخزون هذا المنتج';

  @override
  String get stkUnitChangedTitle => 'اجرده بالوحدة الجديدة';

  @override
  String stkUnitChangedText(String qty, String unit) {
    return 'كان المخزون $qty. الوحدة الآن «$unit»، والعدد القديم لم يعد صحيحًا.';
  }

  @override
  String get stkSummaryLow => 'منتجات قاربت النفاد';

  @override
  String get costAverage => 'متوسط التكلفة';

  @override
  String get costAverageHelper =>
      'محسوب من مشترياتك. المبيعات السابقة تحتفظ بالتكلفة التي بيعت بها.';

  @override
  String get costCorrect => 'تصحيح التكلفة';

  @override
  String get costCorrectText =>
      'من الآن يبدأ المتوسط من هذه التكلفة من جديد. ما بعته لا يتغيّر.';

  @override
  String get costCorrectReason => 'لماذا؟';

  @override
  String get costCorrectReasonRequired => 'اكتب السبب';

  @override
  String get docKindPurchase => 'المشتريات والموردون';

  @override
  String get grpAll => 'كل المجموعات';

  @override
  String get grpNone => 'بلا مجموعة';

  @override
  String get grpField => 'المجموعة';

  @override
  String get grpNew => 'مجموعة جديدة';

  @override
  String get grpRename => 'تغيير اسم المجموعة';

  @override
  String get grpName => 'اسم المجموعة';

  @override
  String get grpNameRequired => 'أدخل اسماً';

  @override
  String get grpTitle => 'مجموعات المنتجات';

  @override
  String grpTaken(String name) {
    return 'توجد مجموعة باسم «$name» من قبل';
  }

  @override
  String get grpEmpty =>
      'لا توجد مجموعات بعد. اجمع المنتجات — مشروبات، منظفات، هواتف — ثم اعرض مجموعة واحدة في المنتجات والمخزون والتقارير.';

  @override
  String grpProducts(String count) {
    return 'المنتجات: $count';
  }

  @override
  String get grpOffBadge => 'موقوفة';

  @override
  String get grpSwitchOff => 'إيقاف';

  @override
  String get grpSwitchOn => 'تشغيل';

  @override
  String get grpUntickAll => 'إلغاء تحديد كل المعروض';

  @override
  String get grpTickAll => 'تحديد كل المعروض';

  @override
  String grpNowIn(String name) {
    return 'الآن في «$name»';
  }

  @override
  String get profitLosses => 'الخسائر';

  @override
  String get profitLossesHint =>
      'بضاعة سُجّلت تالفة أو ناقصة عند الجرد، بتكلفتها';

  @override
  String get profitNetHintLosses =>
      'الربح الإجمالي ناقص مصاريف المدة وخسائرها.';

  @override
  String get shiftCashSuppliers => 'مدفوع للموردين';

  @override
  String get dailySummaryCashHintSuppliers =>
      'المبيعات النقدية − المرتجعات النقدية − المصاريف والمدفوع للموردين من الصندوق + تسديدات الديون نقداً. عُدّ الصندوق وقارن.';

  @override
  String get stkCheckTitle => 'من أين تأتي القيمة';

  @override
  String get stkCheckEven => 'الحساب مطابق';

  @override
  String stkCheckDiffers(String amount) {
    return 'فروق التكلفة: $amount';
  }

  @override
  String get stkCheckOpening => 'الجرد الأول';

  @override
  String get stkCheckPurchases => 'المشتريات';

  @override
  String get stkCheckSales => 'تكلفة ما بيع';

  @override
  String get stkCheckLosses => 'الخسائر';

  @override
  String get stkCheckOther => 'أخرى';

  @override
  String get stkCheckExpected => 'القيمة المتوقعة';

  @override
  String get stkCheckNow => 'القيمة الآن';

  @override
  String get stkCheckHint =>
      'وجود فرق أمر طبيعي: البضاعة التي بيعت قبل إدخال الشراء تحتفظ بالتكلفة المعروفة وقتها، والتكاليف تُقرّب. لا يدخل الفرق في الربح.';

  @override
  String get purTitle => 'المشتريات';

  @override
  String get purSuppliers => 'الموردون';

  @override
  String get purReceiveGoods => 'استلام بضاعة';

  @override
  String get purToPay => 'للدفع';

  @override
  String get purCashSupplier => 'شراء نقدي (بلا مورد)';

  @override
  String purWeOwe(String amount) {
    return 'علينا $amount';
  }

  @override
  String purTheyOwe(String amount) {
    return 'لنا عندهم $amount';
  }

  @override
  String purPaidInFull(String amount) {
    return 'مدفوع بالكامل: $amount';
  }

  @override
  String purPayAll(String amount) {
    return 'الكل: $amount';
  }

  @override
  String purAllOfIt(String amount) {
    return 'الكل: $amount';
  }

  @override
  String get purPaidWith => 'الدفع بعملة';

  @override
  String get purHandedOver => 'المبلغ المسلَّم';

  @override
  String get purFromDrawer => 'من الصندوق';

  @override
  String get purFromDrawerHint => 'يُخصم من نقد الوردية المفتوحة';

  @override
  String get purEntryPurchase => 'شراء';

  @override
  String get purEntryPayment => 'دفعة';

  @override
  String get purEntryReturn => 'بضاعة مُعادة';

  @override
  String get purEntryOpening => 'رصيد افتتاحي';

  @override
  String get purEntryAdjustment => 'تصحيح';

  @override
  String get purEntryReversal => 'إلغاء';

  @override
  String get purEntryRefund => 'مبلغ مسترد من المورد';

  @override
  String get purEntryOther => 'حركة أخرى';

  @override
  String get purErrVoided => 'هذا الشراء ملغى من قبل.';

  @override
  String get purErrReturned =>
      'أُعيدت بضاعة من هذا الشراء، فلا يمكن إلغاؤه أو تصحيحه.';

  @override
  String get purErrTooMuch => 'أكثر مما وصل ويمكن إعادته';

  @override
  String get purErrNothing => 'أدخل الكمية التي وصلت';

  @override
  String get purErrCash =>
      'الشراء النقدي بلا مورد يُدان له: ادفع المبلغ كاملاً الآن.';

  @override
  String get purErrPaidTooMuch => 'أكثر من قيمة الشراء';

  @override
  String get purErrSupplierGone => 'هذا المورد لم يعد موجوداً. اختر غيره.';

  @override
  String purErrGone(String name) {
    return '«$name» لم يعد موجوداً. احذف السطر وأضفه من جديد.';
  }

  @override
  String purErrNoRate(String currency) {
    return 'لا يوجد سعر صرف لعملة $currency بعد. أدخله من الإعدادات ← العملات.';
  }

  @override
  String purErrWaiting(String device) {
    return 'بانتظار وصول بقية هذا الشراء من $device';
  }

  @override
  String get purErrEntry => 'لا يمكن إلغاء هذه الحركة.';

  @override
  String get purErrNotFound => 'هذا الشراء غير موجود على هذا الجهاز.';

  @override
  String get purFactOn => 'تم التشغيل';

  @override
  String get purFactOff => 'تم الإيقاف';

  @override
  String get purFactTaxIn => 'الضريبة جزء من التكلفة';

  @override
  String get purFactTaxOut => 'الضريبة ليست من التكلفة';

  @override
  String purReviewDeliveryTitle(String supplier) {
    return '«$supplier»: هل أُدخلت البضاعة نفسها مرتين؟';
  }

  @override
  String purReviewDeliveryText(String doc, String other) {
    return 'الشراءان $doc و$other بنفس رقم فاتورة المورد ونفس المبلغ. إن كانا بضاعة واحدة فألغِ أحدهما: تُخصم بضاعته وما عليك بسببه.';
  }

  @override
  String get purReviewVoidOne => 'بضاعة واحدة: ألغِ هذا';

  @override
  String get purReviewTwo => 'بضاعتان مختلفتان';

  @override
  String get purReviewVoidNote => 'أُدخل مرتين';

  @override
  String purReviewSupplierTitle(String name) {
    return 'أُضيف «$name» مرتين';
  }

  @override
  String get purReviewSupplierText =>
      'أنشأ جهازان مورداً بهذا الاسم أو الهاتف. إن كانا واحداً ينتقل كل ما يخص الأحدث إلى الأقدم: المشتريات والمنتجات وما عليك. ويمكن التراجع.';

  @override
  String get purReviewOneSupplier => 'هو واحد — ادمجهما';

  @override
  String get purReviewTwoSuppliers => 'هما اثنان';

  @override
  String purHandInPurchase(String doc, String supplier) {
    return 'شراء $doc من «$supplier»';
  }

  @override
  String purHandInVoid(String doc, String supplier) {
    return 'إلغاء الشراء $doc من «$supplier»';
  }

  @override
  String purHandInReturn(String doc, String supplier) {
    return 'بضاعة مُعادة $doc إلى «$supplier»';
  }

  @override
  String purHandInEntry(String amount, String supplier) {
    return '$amount في حساب «$supplier»';
  }

  @override
  String get purNewSupplier => 'مورد جديد';

  @override
  String get purEditSupplier => 'تعديل المورد';

  @override
  String get purUsualCurrency => 'العملة المعتادة';

  @override
  String get purDeliveryDays => 'عدد الأيام حتى تصل البضاعة';

  @override
  String purDeliversIn(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'يوصل خلال $nString يوم',
      many: 'يوصل خلال $nString يوماً',
      few: 'يوصل خلال $nString أيام',
      two: 'يوصل خلال يومين',
      one: 'يوصل خلال يوم',
    );
    return '$_temp0';
  }

  @override
  String get purSupplierActive => 'مستخدم';

  @override
  String get purSupplierActiveHint =>
      'عند الإيقاف لا يظهر المورد للاختيار، ويبقى حسابه.';

  @override
  String purSameSupplierTitle(String name) {
    return 'هل هو «$name»؟';
  }

  @override
  String get purSameSupplierText => 'يوجد مورد بهذا الاسم أو الهاتف من قبل.';

  @override
  String get purSameSupplierNo => 'لا، أضف جديداً';

  @override
  String get purSameSupplierYes => 'نعم، استخدمه';

  @override
  String get purNoSuppliers => 'لا يوجد موردون بعد';

  @override
  String get purPickSupplier => 'اختر المورد';

  @override
  String get purChooseSupplier => 'اختر المورد أولاً';

  @override
  String get purSearchSupplier => 'ابحث بالاسم أو الهاتف';

  @override
  String purAbout(String amount) {
    return 'نحو $amount إجمالاً';
  }

  @override
  String get purShowInactive => 'إظهار الموقوفين';

  @override
  String get purSwitchedOff => 'موقوف';

  @override
  String get purNothingToPay => 'لا يوجد ما يُدفع';

  @override
  String purOf(String amount) {
    return 'من أصل $amount';
  }

  @override
  String purWasDue(String date) {
    return 'كان مستحقاً في $date';
  }

  @override
  String purDue(String date) {
    return 'يستحق في $date';
  }

  @override
  String get purCancelDrawer =>
      'تبقى الحركة في الحساب مشطوبة وتلغيها حركة ثانية. كانت مدفوعة من الصندوق: يُحسب المبلغ عائداً إلى صندوق الوردية المفتوحة.';

  @override
  String get purCashHint =>
      'لما تشتريه بلا مورد، مثل السوق. يُدفع دائماً في الحال، فلا دين هنا.';

  @override
  String get purOweNothing => 'لا دين بينكما';

  @override
  String get purPay => 'دفع';

  @override
  String get purAccount => 'الحساب';

  @override
  String get purCorrectBalance => 'تصحيح الرصيد';

  @override
  String purNumber(String no) {
    return 'شراء $no';
  }

  @override
  String purPaidAs(String amount) {
    return 'دُفع بقيمة $amount';
  }

  @override
  String get purPayWhichDebt => 'أي دين يُسدَّد';

  @override
  String purMoreThanOwed(String amount) {
    return 'أكثر مما عليك بمقدار $amount. يبقى الفرق لصالحك في الحساب.';
  }

  @override
  String get purOweThem => 'علينا لهم';

  @override
  String get purOweUs => 'لنا عندهم';

  @override
  String get purOweMore => 'علينا أكثر';

  @override
  String get purOweLess => 'علينا أقل';

  @override
  String get purNoDate => 'بلا تاريخ';

  @override
  String get purSameDeliveryTitle => 'هل أُدخلت هذه البضاعة من قبل؟';

  @override
  String purSameDeliveryText(
    String doc,
    String supplier,
    String no,
    String day,
  ) {
    return 'الرقم $doc من «$supplier» موجود في الشراء $no بتاريخ $day.';
  }

  @override
  String get purSameDeliveryBack => 'رجوع';

  @override
  String get purSameDeliveryAnyway => 'استلم على كل حال';

  @override
  String get purRemoveLine => 'حذف السطر';

  @override
  String get purPiece => 'قطعة';

  @override
  String purPriceOf(String unit) {
    return 'سعر الـ $unit';
  }

  @override
  String get purBuyingPrice => 'سعر الشراء';

  @override
  String purIsFor(String price, String unit) {
    return '= $price للـ $unit';
  }

  @override
  String get purFree => 'وصل مجاناً أيضاً';

  @override
  String get purLineDiscount => 'خصم على هذا السطر';

  @override
  String get purExpires => 'تاريخ الصلاحية';

  @override
  String get purShelfBefore => 'الموجود على الرف قبل هذه البضاعة';

  @override
  String get purShelfHint =>
      'هذا المنتج لم يُجرد بعد. أدخل ما كان لديك قبلها فيصبح مجروداً، أو اتركه فارغاً لتجرده لاحقاً.';

  @override
  String get purCorrectTitle => 'تصحيح الشراء';

  @override
  String get purAddProduct => 'امسح أو ابحث عن منتج';

  @override
  String purNewProduct(String name) {
    return 'منتج جديد «$name»';
  }

  @override
  String get purDocNo => 'رقم فاتورة المورد';

  @override
  String get purCurrency => 'العملة';

  @override
  String get purNoLines => 'القائمة فارغة. امسح أو ابحث عمّا وصل.';

  @override
  String get purSameDay => 'الشراء المصحَّح يحتفظ بتاريخه';

  @override
  String get purDay => 'يوم الوصول';

  @override
  String get purToday => 'اليوم';

  @override
  String get purMoreCosts =>
      'تاريخ الفاتورة والاستحقاق والخصم والنقل والضريبة وملاحظة';

  @override
  String get purMorePlain => 'تاريخ الفاتورة والاستحقاق وملاحظة';

  @override
  String get purPaidNow => 'مدفوع الآن';

  @override
  String get purPaidNowHint => 'الكل أو جزء. ما يبقى يصبح ديناً للمورد.';

  @override
  String get purSaveCorrection => 'حفظ التصحيح';

  @override
  String get purReceive => 'استلام';

  @override
  String get purDiscount => 'الخصم';

  @override
  String get purTransport => 'النقل';

  @override
  String get purTransportElsewhere => 'أجرة النقل دُفعت لشخص آخر';

  @override
  String get purTransportElsewhereHint =>
      'تدخل في تكلفة البضاعة، لكنها ليست ديناً للمورد.';

  @override
  String get purTransportApart => 'النقل، مدفوع على حدة';

  @override
  String get purNotAnExpense => 'لا تسجّله كمصروف أيضاً: فهو محسوب في التكلفة.';

  @override
  String get purTax => 'الضريبة';

  @override
  String get purTaxInCost => 'الضريبة جزء من التكلفة';

  @override
  String get purTaxInCostHint => 'أوقفه إن كنت تسترد ضريبة المشتريات';

  @override
  String get purTaxNotInCost => 'خارج التكلفة';

  @override
  String get purDocDay => 'تاريخ فاتورة المورد';

  @override
  String get purSomePricesMissing => 'بعض الأسعار ناقصة. يمكن إدخالها لاحقاً.';

  @override
  String purFreeCount(String qty) {
    return '+ $qty مجاناً';
  }

  @override
  String purExpiresOn(String date) {
    return 'ينتهي في $date';
  }

  @override
  String get purPriceMissing => 'بلا سعر';

  @override
  String get purPaperPurchase => 'سند استلام بضاعة';

  @override
  String get purPaperReturn => 'سند إعادة بضاعة';

  @override
  String purPaperPurchaseNo(String no) {
    return 'شراء رقم $no';
  }

  @override
  String purPaperReturnNo(String no) {
    return 'إعادة بضاعة رقم $no';
  }

  @override
  String purPaperFromPurchase(String no) {
    return 'من الشراء رقم $no';
  }

  @override
  String purPaperFree(String qty) {
    return '+ $qty مجاناً';
  }

  @override
  String get purPaperSupplier => 'المورد';

  @override
  String get purPaperCashBack => 'مبلغ مسترد';

  @override
  String get purPaperRest => 'الباقي علينا';

  @override
  String get purPaperOffDebt => 'خُصم من الدين';

  @override
  String get purPaperVoucher => 'سند دفع لمورد';

  @override
  String purPaperVoucherNo(String no) {
    return 'سند رقم $no';
  }

  @override
  String get purPaperPaidTo => 'دُفع إلى';

  @override
  String get purPaperPaidAs => 'دُفع بقيمة';

  @override
  String get purPaperStatement => 'كشف حساب مورد';

  @override
  String purVoidTitle(String no) {
    return 'إلغاء الشراء $no؟';
  }

  @override
  String get purVoidText =>
      'تُخصم بضاعته من المخزون ولا تعود مديناً به. يبقى الشراء في القائمة بعلامة ملغى.';

  @override
  String get purVoidTextPaid =>
      'تُخصم بضاعته من المخزون ولا تعود مديناً به. وتُلغى الدفعة التي سُجّلت معه أيضاً: ما دُفع من الصندوق يُحسب عائداً إليه.';

  @override
  String get purVoid => 'إلغاء الشراء';

  @override
  String get purReasonPrices => 'إدخال الأسعار';

  @override
  String get purCorrectText =>
      'يُلغى الشراء القديم ويحل المصحَّح محله بالتاريخ نفسه.';

  @override
  String get purCorrect => 'تصحيح';

  @override
  String get purVoidedBadge => 'ملغى';

  @override
  String get purPricesMissingBadge => 'الأسعار ناقصة';

  @override
  String get purReturnedBadge => 'أُعيدت بضاعة منه';

  @override
  String get purReturnGoods => 'إعادة بضاعة للمورد';

  @override
  String get purCorrectedBy => 'عرض الشراء المصحَّح';

  @override
  String get purCorrects => 'عرض الشراء الذي صحّحه';

  @override
  String purUnpaid(String amount) {
    return 'الباقي للدفع: $amount';
  }

  @override
  String get purFillPrices => 'إدخال الأسعار';

  @override
  String purChangedCosts(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'تغيّرت تكلفة $nString منتج',
      many: 'تغيّرت تكلفة $nString منتجاً',
      few: 'تغيّرت تكلفة $nString منتجات',
      two: 'تغيّرت تكلفة منتجين',
      one: 'تغيّرت تكلفة منتج واحد',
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
      other: 'حمّل رموز $nString بطاقة',
      many: 'حمّل رموز $nString بطاقة',
      few: 'حمّل رموز $nString بطاقات',
      two: 'حمّل رمزي بطاقتين',
      one: 'حمّل رمز بطاقة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get purSentBack => 'المُعاد';

  @override
  String purCameBack(String amount) {
    return 'استُردّ $amount';
  }

  @override
  String purReturnedCount(String qty) {
    return 'أُعيد $qty';
  }

  @override
  String purCostsEach(String amount) {
    return 'تكلفة الواحد: $amount';
  }

  @override
  String purNoMoreThan(String amount) {
    return 'ليس أكثر من $amount';
  }

  @override
  String get purNothingLeft => 'لم يبق من هذا الشراء ما يُعاد';

  @override
  String purReturnWorth(String amount) {
    return 'القيمة $amount';
  }

  @override
  String get purPaidBack => 'أعاد المورد مالاً';

  @override
  String get purPaidBackHint => 'وإلا ينقص ما عليك بهذا المقدار';

  @override
  String get purCashGivesBack =>
      'الشراء النقدي بلا حساب، لذلك يعود المبلغ في الحال.';

  @override
  String get purToDrawer => 'وُضع في الصندوق';

  @override
  String get purSendBack => 'إعادة';

  @override
  String purLeftToReturn(String qty) {
    return 'حتى $qty';
  }

  @override
  String get purHowManyBack => 'الكمية المُعادة';

  @override
  String get purSellingPrice => 'سعر البيع';

  @override
  String get purChangedTitle => 'تكاليف تغيّرت';

  @override
  String get purNoChanges => 'لم تتغيّر أي تكلفة';

  @override
  String get purChangedHint =>
      'السعر المقترح يحافظ على هامش ربحك. لا يتغيّر شيء حتى تضغط عليه.';

  @override
  String purCostWas(String cost) {
    return 'التكلفة $cost';
  }

  @override
  String purCostNow(String cost) {
    return 'الآن $cost';
  }

  @override
  String purPriceToday(String price) {
    return 'يُباع بـ $price';
  }

  @override
  String purMarginLeft(String percent) {
    return 'الهامش الآن $percent';
  }

  @override
  String purPriceSet(String price) {
    return 'أصبح السعر $price';
  }

  @override
  String purSetPrice(String price) {
    return 'بيع بـ $price';
  }

  @override
  String get purOtherPrice => 'سعر آخر';

  @override
  String get purNoPurchases =>
      'لا توجد مشتريات بعد. اضغط «استلام بضاعة» عند وصول بضاعة.';

  @override
  String get purNothingFound => 'لا توجد نتائج';

  @override
  String get purSearchHint => 'المورد أو الرقم أو المنتج';

  @override
  String purFilterMissing(String count) {
    return 'أسعار ناقصة ($count)';
  }

  @override
  String get purDraft => 'لم يُستلم بعد';

  @override
  String purLineCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString منتج',
      many: '$nString منتجاً',
      few: '$nString منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
      zero: 'بلا منتجات',
    );
    return '$_temp0';
  }

  @override
  String get purDraftDelete => 'حذف هذه البضاعة غير المستلمة؟';

  @override
  String get purDraftDeleteText => 'يُحذف ما كُتب. لم يُستلم شيء بعد.';

  @override
  String get purAskRolesTitle => 'إعطاء المديرين صلاحيات المشتريات؟';

  @override
  String get purAskRolesText =>
      'الأدوار الموجودة لا تأخذ شيئاً جديداً وحدها. سيتمكن المديرون من استلام البضاعة وإدارة الموردين والدفع لهم.';

  @override
  String get purSettingsUse => 'تسجيل المشتريات';

  @override
  String get purSettingsUseHint =>
      'الموردون والبضاعة الواصلة وما عليك لهم ومتوسط تكلفة كل منتج';

  @override
  String get purOnTitle => 'تسجيل المشتريات من الآن؟';

  @override
  String get purOnText =>
      'من الآن تأتي تكلفة المنتج مما تشتريه، وتبدأ من تكلفته الحالية.';

  @override
  String get purOnExpenses =>
      'لا تسجّل البضاعة كمصاريف بعد الآن. الربح يحسب تكلفة ما تبيعه، فتُحسب مرتين.';

  @override
  String get purOffTitle => 'إيقاف تسجيل المشتريات؟';

  @override
  String get purOffText =>
      'تُخفى المشتريات والموردون ولا يُحذف شيء. يحتفظ كل منتج بمتوسط تكلفته الحالي كتكلفة له.';

  @override
  String get purSwitchOn => 'تشغيل';

  @override
  String get purSwitchOff => 'إيقاف';

  @override
  String get purPermReceive => 'استلام البضاعة وإعادتها وإلغاء شراء';

  @override
  String get purPermSuppliers => 'إضافة الموردين وتعديلهم وتصحيح ما علينا لهم';

  @override
  String get purPermPay => 'رؤية ما علينا للموردين والدفع لهم';

  @override
  String get purAuditVoid => 'إلغاء شراء';

  @override
  String get purAuditReturn => 'إعادة بضاعة إلى مورد';

  @override
  String get purAuditReversal => 'إلغاء حركة مورد';

  @override
  String get purAuditAdjustment => 'تصحيح رصيد مورد';

  @override
  String get purAuditCostSet => 'تصحيح تكلفة';

  @override
  String get purAuditSettings => 'تغيير إعداد المشتريات';

  @override
  String get purAuditSameDelivery => 'بضاعة ربما أُدخلت مرتين';

  @override
  String get purAuditSameSupplier => 'مورد ربما أُضيف مرتين';

  @override
  String get locUnknown => 'مكان غير معروف';

  @override
  String get locOnTheWay => 'في الطريق';

  @override
  String get locShop => 'المحل';

  @override
  String get locNameTaken => 'يوجد مكان آخر بهذا الاسم.';

  @override
  String get locNoName => 'اكتب اسماً.';

  @override
  String locInUse(String names) {
    return 'جهاز يبيع من هذا المكان: $names. اختر له مكاناً آخر أولاً.';
  }

  @override
  String get locFixed => 'لا يمكن تغيير هذا المكان بهذه الطريقة.';

  @override
  String get locAskRolesTitle => 'إعطاء المدراء صلاحيات الأماكن؟';

  @override
  String get locAskRolesText =>
      'الأدوار الحالية لا تأخذ شيئاً جديداً وحدها. سيستطيع المدراء إرسال البضاعة واستلامها بين الأماكن واعتماد الجرد.';

  @override
  String get locSettingsUse => 'عدة أماكن';

  @override
  String get locSettingsUseHint =>
      'مستودعات وسيارات، نقل بينها، وجرد بعدة أشخاص';

  @override
  String get locPlacesTitle => 'الأماكن';

  @override
  String get locPlacesHint => 'المستودعات والسيارات، ومن أين يبيع كل جهاز';

  @override
  String get locOnTitle => 'استخدام عدة أماكن؟';

  @override
  String get locOffTitle => 'إيقاف عدة أماكن؟';

  @override
  String get locOnText =>
      'يمكنك بعدها إضافة مستودعات وسيارات، واختيار من أين يبيع كل جهاز، ونقل البضاعة بين الأماكن، والجرد بعدة أشخاص. لا يتغير شيء حتى تضيف مكاناً.';

  @override
  String get locOffText =>
      'تعود كل الأجهزة للبيع من المحل ولا تذكر أي شاشة الأماكن. لا يُحذف شيء؛ وما في الطريق يبقى في الطريق.';

  @override
  String get locSwitchOn => 'استخدام';

  @override
  String get locSwitchOff => 'إيقاف';

  @override
  String get locAdd => 'مكان جديد';

  @override
  String get locSwitchedOff => 'متوقف';

  @override
  String get locNeedsReceiptShort => 'يستلم بتأكيد';

  @override
  String get locOneStepShort => 'يستلم بخطوة واحدة';

  @override
  String get locDevicesTitle => 'من أين يبيع كل جهاز';

  @override
  String get locDevicesHint =>
      'البيع يأخذ بضاعته من هذا المكان. لا يتغير شيء في الماضي.';

  @override
  String get locKindShop => 'المحل';

  @override
  String get locKindVan => 'سيارة';

  @override
  String get locKindWarehouse => 'مستودع';

  @override
  String get locName => 'الاسم';

  @override
  String get locNeedsReceipt => 'الاستلام بتأكيد';

  @override
  String get locNeedsReceiptHint =>
      'البضاعة المرسلة إلى هنا تبقى «في الطريق» حتى يقول أحد هنا ما وصل. عند الإيقاف: تصل فوراً (مستودع بجانب المحل).';

  @override
  String get locEmptyNow => 'فارغ الآن';

  @override
  String get locEmptyNowHint => 'كل منتج يبدأ هنا من 0؛ لا حاجة للجرد';

  @override
  String get locActive => 'مستخدم';

  @override
  String get locActiveHint =>
      'عند الإيقاف يحتفظ المكان بسجله ولا يُعرض في أي مكان';

  @override
  String get locTakeFrom => 'الأخذ من';

  @override
  String locTakeFromPlace(String place) {
    return 'من: $place';
  }

  @override
  String get locChoose => 'اختر مكاناً';

  @override
  String get sttClosed => 'انتهى هذا الجرد. لا يُعدّ فيه شيء آخر.';

  @override
  String get sttWhere => 'أين (اختياري)';

  @override
  String get sttWhereHint => 'الثلاجة، الغرفة الخلفية…';

  @override
  String get sttCountHintHidden =>
      'امسح أو ابحث، ثم اكتب كم ترى. أسطر المنتج الواحد تُجمع. الجهاز الرئيسي يقارنها لاحقاً.';

  @override
  String get sttCountHint =>
      'امسح أو ابحث، ثم اكتب كم ترى. أسطر المنتج الواحد تُجمع.';

  @override
  String get sttMyLines =>
      'ما عُدّ على هذا الجهاز — اضغط على خطأ لعدّه من جديد';

  @override
  String sttExpected(String qty) {
    return 'يجب أن يكون $qty';
  }

  @override
  String get xfrTitle => 'النقل بين الأماكن';

  @override
  String get xfrSend => 'إرسال بضاعة';

  @override
  String xfrSendCount(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجين',
      one: 'منتج واحد',
    );
    return 'إرسال $_temp0';
  }

  @override
  String get xfrWaiting => 'بانتظار الاستلام';

  @override
  String get xfrNone => 'لا يوجد نقل بعد.';

  @override
  String get xfrNoneWaiting => 'لا شيء في الطريق.';

  @override
  String get xfrFrom => 'من';

  @override
  String get xfrTo => 'إلى';

  @override
  String get xfrAddHint => 'ابحث عن المنتجات المراد إرسالها أو امسحها.';

  @override
  String get xfrHowMany => 'كم سترسل؟';

  @override
  String xfrThereIs(String qty) {
    return 'الموجود: $qty';
  }

  @override
  String get xfrQty => 'الكمية';

  @override
  String get xfrStatusMoved => 'نُقل';

  @override
  String get xfrStatusOnTheWay => 'في الطريق';

  @override
  String get xfrStatusShort => 'استُلم، وجزء منه ما زال في الطريق';

  @override
  String get xfrStatusReceived => 'استُلم';

  @override
  String get xfrStatusCancelled => 'أُلغي';

  @override
  String get xfrKindReceived => 'استلام';

  @override
  String get xfrKindLater => 'وصل لاحقاً';

  @override
  String get xfrKindReturned => 'لم يخرج أصلاً';

  @override
  String get xfrKindLost => 'ضائع';

  @override
  String get xfrKindCancelled => 'إلغاء';

  @override
  String get xfrRefusedPlaces => 'اختر مكانين مختلفين مستخدمين.';

  @override
  String get xfrRefusedEmpty => 'أضف منتجاً واحداً على الأقل.';

  @override
  String xfrAlreadyDone(String what, String device) {
    return 'تم من قبل: «$what» على $device.';
  }

  @override
  String get xfrRefusedTooMuch => 'أكثر مما بقي في الطريق.';

  @override
  String get xfrRefusedNotOpen => 'لا يمكن تسجيل شيء على هذا النقل الآن.';

  @override
  String xfrSaved(String what) {
    return 'تم الحفظ: $what';
  }

  @override
  String get xfrReceive => 'استلام';

  @override
  String get xfrCancel => 'إلغاء النقل';

  @override
  String get xfrCancelTitle => 'إلغاء هذا النقل؟';

  @override
  String get xfrCancelText =>
      'لم يُستلم شيء: كل شيء يعود إلى المكان الذي أُرسل منه.';

  @override
  String xfrSentQty(String qty) {
    return 'أُرسل $qty';
  }

  @override
  String xfrReceivedQty(String qty) {
    return 'استُلم $qty';
  }

  @override
  String xfrWayQty(String qty) {
    return 'في الطريق $qty';
  }

  @override
  String xfrExtraQty(String qty) {
    return 'زيادة $qty';
  }

  @override
  String xfrBackQty(String qty) {
    return 'عاد $qty';
  }

  @override
  String xfrLostQty(String qty) {
    return 'ضاع $qty';
  }

  @override
  String get xfrPapers => 'ما حدث له';

  @override
  String get xfrUndone => 'لم يُحتسب: سُجّل مرتين';

  @override
  String get xfrReceiveHint =>
      'اكتب ما وصل فعلاً. الناقص يبقى في الطريق؛ والزيادة تُستلم.';

  @override
  String get xfrLaterHint => 'ما الذي وصل من الباقي بعد ذلك؟';

  @override
  String get xfrReturnedHint => 'ما الذي لم يخرج من الباقي؟ يعود إلى المُرسِل.';

  @override
  String get xfrLostHint => 'ما الذي ضاع من الباقي؟ يُشطب.';

  @override
  String get xfrPaperTitle => 'سند نقل';

  @override
  String xfrPaperNo(String no) {
    return 'نقل رقم $no';
  }

  @override
  String get xfrPaperLines => 'عدد المنتجات';

  @override
  String get xfrPaperHandedOver => 'المُسلِّم';

  @override
  String get xfrPaperTakenOver => 'المُستلِم';

  @override
  String xfrHomeForgotten(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count عملية نقل',
      many: '$count عملية نقل',
      few: '$count عمليات نقل',
      two: 'عمليتا نقل',
      one: 'عملية نقل واحدة',
    );
    return '$_temp0 لم تُستلم منذ 3 أيام';
  }

  @override
  String get sttTitle => 'الجرد';

  @override
  String get sttNew => 'جرد جديد';

  @override
  String get sttNone =>
      'لا يوجد جرد بعد. الجرد يتيح لعدة أشخاص العدّ، والجهاز الرئيسي يقارن قبل أن يتغير شيء.';

  @override
  String sttDefaultName(String date) {
    return 'جرد $date';
  }

  @override
  String get sttStatusOpen => 'مفتوح — جارٍ العدّ';

  @override
  String get sttStatusApplied => 'مُعتمد';

  @override
  String get sttStatusCancelled => 'ملغى';

  @override
  String get sttScopeAll => 'كل شيء';

  @override
  String get sttScopeGroup => 'مجموعات';

  @override
  String get sttScopeSupplier => 'بضاعة مورّد';

  @override
  String get sttScopeShelf => 'رفّ';

  @override
  String get sttScopeList => 'قائمة';

  @override
  String get sttName => 'الاسم (اختياري)';

  @override
  String get sttNameHint => 'نهاية السنة، المشروبات…';

  @override
  String get sttPlace => 'المكان';

  @override
  String get sttWhat => 'ما الذي يُعدّ';

  @override
  String get sttShelf => 'الرفّ';

  @override
  String get sttShelfHint => 'يُعدّ كل ما يوجد هناك؛ لا يوجد «غير معدود».';

  @override
  String get sttHide => 'إخفاء الكمية المتوقعة';

  @override
  String get sttHideHint => 'يُنصح به: يعدّ الناس ما يرونه لا ما يقوله التطبيق';

  @override
  String get sttStart => 'بدء العدّ';

  @override
  String sttAt(String place) {
    return 'في: $place';
  }

  @override
  String sttSize(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
    );
    return '$_temp0 للعدّ';
  }

  @override
  String sttLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count سطر معدود',
      many: '$count سطراً معدوداً',
      few: '$count أسطر معدودة',
      two: 'سطران معدودان',
      one: 'سطر واحد معدود',
    );
    return '$_temp0';
  }

  @override
  String get sttHidden => 'من يعدّ لا يرى الكمية المتوقعة.';

  @override
  String get sttShown => 'من يعدّ يرى الكمية المتوقعة.';

  @override
  String sttClosedAt(String time) {
    return 'انتهى $time';
  }

  @override
  String get sttCount => 'عدّ';

  @override
  String get sttReview => 'المراجعة والاعتماد';

  @override
  String get sttCancel => 'إلغاء الجرد';

  @override
  String get sttCancelTitle => 'إلغاء هذا الجرد؟';

  @override
  String get sttCancelText =>
      'لن يُحتسب شيء مما عُدّ فيه. ولا يمكن فتحه مرة أخرى.';

  @override
  String get sttReplaceTitle => 'عدّه من جديد';

  @override
  String sttReplaceWas(String qty) {
    return 'كان السطر $qty. الرقم الجديد يحل محله.';
  }

  @override
  String sttMatches(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج مطابق',
      many: '$count منتجاً مطابقاً',
      few: '$count منتجات مطابقة',
      two: 'منتجان مطابقان',
      one: 'منتج واحد مطابق',
    );
    return '$_temp0';
  }

  @override
  String get sttMatchesTitle => 'مطابقة';

  @override
  String sttTotalDifference(String amount) {
    return 'قيمة الفروقات $amount';
  }

  @override
  String get sttQuietDevices => 'أجهزة لم ترسل بعد';

  @override
  String sttDifferences(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count فرق، الأكبر قيمة أولاً',
      many: '$count فرقاً، الأكبر قيمة أولاً',
      few: '$count فروقات، الأكبر قيمة أولاً',
      two: 'فرقان، الأكبر قيمة أولاً',
      one: 'فرق واحد',
    );
    return '$_temp0';
  }

  @override
  String sttDifferenceLine(String expected, String counted) {
    return 'المتوقع $expected، المعدود $counted';
  }

  @override
  String get sttCountAgainHint =>
      'لست متأكداً من رقم؟ اذهب وتحقق، ثم اضغط «عُدّ من جديد» واكتب الرقم الصحيح: يحل محل الخطأ.';

  @override
  String get sttTwice => 'عُدّ على جهازين';

  @override
  String sttTwiceLine(String counts) {
    return '$counts. نفس الرفّ مرتين؟';
  }

  @override
  String get sttAddThem => 'جمعهما';

  @override
  String sttKeepOne(String device, String qty) {
    return '$device فقط: $qty';
  }

  @override
  String sttDeviceNo(String no) {
    return 'جهاز $no';
  }

  @override
  String get sttSoldMeanwhile => 'بيع أثناء العدّ';

  @override
  String sttSoldLine(String qty, String from, String to) {
    return 'بيع $qty بين $from و$to';
  }

  @override
  String get sttCountedAfter => 'عُدّ بعد البيع';

  @override
  String get sttCountedBefore => 'عُدّ قبل البيع';

  @override
  String sttMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج غير معدود',
      many: '$count منتجاً غير معدود',
      few: '$count منتجات غير معدودة',
      two: 'منتجان غير معدودين',
      one: 'منتج واحد غير معدود',
    );
    return '$_temp0';
  }

  @override
  String get sttMissingZero => 'اجعلها 0';

  @override
  String get sttMissingZeroHint => 'عند الإيقاف: تبقى كما هي';

  @override
  String get sttApply => 'اعتماد';

  @override
  String get sttApplyTitle => 'اعتماد الجرد؟';

  @override
  String sttApplyText(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج يأخذ',
      many: '$count منتجاً يأخذ',
      few: '$count منتجات تأخذ',
      two: 'منتجان يأخذان',
      one: 'منتج واحد يأخذ',
    );
    return '$_temp0 الرقم المعدود. لا يتغير الجرد بعد ذلك أبداً؛ والرقم الخاطئ يُعدّ من جديد.';
  }

  @override
  String get sttApplyQuiet =>
      'بعض الأجهزة لم ترسل بعد. ما عدّته دون اتصال سيصل متأخراً ويذهب إلى قائمة المراجعة.';

  @override
  String sttApplied(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
    );
    return 'اعتُمد: $_temp0';
  }

  @override
  String get sttEmpty => 'لم يُعدّ شيء بعد.';

  @override
  String locElsewhere(String place, String qty) {
    return '$place: $qty';
  }

  @override
  String locElsewhereMove(String place, String qty, String move) {
    return '$place: $qty ← انقل $move';
  }

  @override
  String get locReportTitle => 'تقرير الأماكن';

  @override
  String get locReport7 => '7 أيام';

  @override
  String get locReport30 => '30 يوماً';

  @override
  String get locReport90 => '90 يوماً';

  @override
  String get locReportNothing => 'لا شيء بعد.';

  @override
  String get locReportStock => 'المخزون والقيمة لكل مكان';

  @override
  String locReportProducts(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
    );
    return '$_temp0';
  }

  @override
  String locReportBelowZero(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجاً',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
    );
    return '$_temp0 تحت الصفر، غير مطروحة';
  }

  @override
  String locReportNoCost(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج بلا تكلفة',
      many: '$count منتجاً بلا تكلفة',
      few: '$count منتجات بلا تكلفة',
      two: 'منتجان بلا تكلفة',
      one: 'منتج واحد بلا تكلفة',
    );
    return '$_temp0';
  }

  @override
  String get locReportPeriod => 'الفترة والمكان';

  @override
  String get locReportAllPlaces => 'كل الأماكن';

  @override
  String get locReportMoves => 'الحركات حسب النوع';

  @override
  String locReportLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count سطر',
      many: '$count سطراً',
      few: '$count أسطر',
      two: 'سطران',
      one: 'سطر واحد',
    );
    return '$_temp0';
  }

  @override
  String get locReportLosses => 'الخسائر';

  @override
  String get locReportCountDifference => 'فرق الجرد';

  @override
  String get locAuditPlaces => 'الأماكن';

  @override
  String get locAuditStocktakeApplied => 'اعتماد جرد';

  @override
  String get locAuditStocktakeCancelled => 'إلغاء جرد';

  @override
  String get locAuditTransferTwice => 'نقل سُجّل مرتين';

  @override
  String get locAuditTransferExtra => 'استُلم أكثر مما أُرسل';

  @override
  String get locAuditLateCount => 'عدّ بعد انتهاء جرد';

  @override
  String get locFactOn => 'تشغيل عدة أماكن';

  @override
  String get locFactOff => 'إيقاف عدة أماكن';

  @override
  String locFactAdded(String name) {
    return 'مكان جديد: $name';
  }

  @override
  String locFactReceiptOn(String name) {
    return '$name: يستلم بتأكيد';
  }

  @override
  String locFactReceiptOff(String name) {
    return '$name: يستلم بخطوة واحدة';
  }

  @override
  String locFactActive(String name) {
    return '$name مستخدم';
  }

  @override
  String locFactInactive(String name) {
    return '$name متوقف';
  }

  @override
  String locFactDevice(String device, String place) {
    return '$device يبيع من $place';
  }

  @override
  String locFactZeroed(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count منتج صار 0',
      many: '$count منتجاً صار 0',
      few: '$count منتجات صارت 0',
      two: 'منتجان صارا 0',
      one: 'منتج واحد صار 0',
    );
    return '$_temp0';
  }

  @override
  String locHandInTransfer(String doc) {
    return 'نقل $doc';
  }

  @override
  String locHandInReceipt(String what, String transfer) {
    return '$what للنقل $transfer';
  }

  @override
  String locHandInStocktake(String name, int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count سطر',
      many: '$count سطراً',
      few: '$count أسطر',
      two: 'سطران',
      one: 'سطر واحد',
    );
    return 'جرد $name: $_temp0';
  }

  @override
  String get locPermTransfer => 'إرسال واستلام البضاعة بين الأماكن';

  @override
  String get locPermApprove => 'مراجعة الجرد واعتماده';

  @override
  String get locScopeStock => 'مخزون';

  @override
  String get locReasonLost => 'ضاع في الطريق';

  @override
  String locReviewTwiceTitle(String transfer) {
    return 'النقل $transfer سُجّل مرتين';
  }

  @override
  String locReviewTwiceText(String what, String device) {
    return '«$what» على $device جاء بعد الكلمة الأولى ولم يُحتسب. تحقق من البضاعة إن كان المقصود كليهما.';
  }

  @override
  String locReviewExtraTitle(String transfer) {
    return 'وصل مع النقل $transfer أكثر مما أُرسل';
  }

  @override
  String locReviewExtraText(String goods, String from) {
    return '$goods. خُصمت من $from.';
  }

  @override
  String locReviewLateTitle(String name) {
    return 'عُدّ بعد انتهاء الجرد $name';
  }

  @override
  String locReviewLateText(int nCount, String count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count سطر',
      many: '$count سطراً',
      few: '$count أسطر',
      two: 'سطران',
      one: 'سطر واحد',
    );
    return '$_temp0 من $device لم تُحتسب. عدّ المنتج من جديد إن كان الرقم خاطئاً.';
  }

  @override
  String get purPlace => 'المكان';

  @override
  String get purWaitHint =>
      'إذا لم يعد هذا الجهاز أبداً، يستطيع المالك إلغاء هذا الشراء أو تصحيحه على أي حال — من الجهاز الرئيسي.';

  @override
  String get purAnywayTitle => 'جزء من هذا الشراء لم يصل بعد';

  @override
  String purAnywayText(String device) {
    return 'ما زالت بقية هذا الشراء على $device. إذا كان الجهاز مطفأً أو بعيداً فقط، فانتظر: شغّله بالقرب من الجهاز الرئيسي وسيرسل البقية وحده.\n\nأما إذا ضاع أو تعطّل ولن يعود، فيمكنك إلغاء الشراء على أي حال. يلزم رمز PIN الخاص بالمالك.';
  }

  @override
  String get purAnywayWait => 'انتظار';

  @override
  String get purAnywayDo => 'إلغاء على أي حال';

  @override
  String purAnywayWarning(String device) {
    return 'يُلغى الشراء كله: تخرج البضاعة التي وصلت من المخزون، ولا يبقى منه دين ولا دفعة. وإذا عاد $device رغم ذلك، فإن ما يرسله من هذا الشراء يُلغى أيضاً. لا يمكن التراجع عن هذا، ويُكتب في سجل النشاط.';
  }

  @override
  String get purAuditVoidAnyway => 'إلغاء شراء دون انتظار بقيته';

  @override
  String purAuditMissingFrom(String device) {
    return 'الناقص من: $device';
  }

  @override
  String get ownerPinReason => 'هذا للمالك فقط.';

  @override
  String get actPerm => 'عرض سجل النشاط';

  @override
  String get actScopeLabel => 'سجل النشاط: لمن';

  @override
  String get actScopeAll => 'كل شيء';

  @override
  String get actScopeOwn => 'ما قام به المستخدم نفسه فقط';

  @override
  String actScopeDevice(String device) {
    return 'الجهاز $device فقط';
  }

  @override
  String actScopeUser(String name) {
    return 'المستخدم $name فقط';
  }

  @override
  String get actScopeNote => 'أنت ترى جزءاً من السجل.';

  @override
  String get actNotAllowed => 'لا يُسمح لك بفتح سجل النشاط.';

  @override
  String get actSale => 'بيع';

  @override
  String get actSaleDiscount => 'منح خصم';

  @override
  String get actSaleBelowCost => 'بيع بأقل من التكلفة';

  @override
  String get actInvoiceDelete => 'حذف فواتير';

  @override
  String get actPriceChange => 'تغيير سعر';

  @override
  String get actCostChange => 'تغيير تكلفة';

  @override
  String get actProductCreate => 'إضافة منتج';

  @override
  String get actProductEdit => 'تعديل منتج';

  @override
  String get actProductOff => 'إيقاف منتج';

  @override
  String get actProductOn => 'إعادة تفعيل منتج';

  @override
  String get actProductDelete => 'حذف منتج';

  @override
  String get actCustomerCreate => 'إضافة زبون';

  @override
  String get actCustomerEdit => 'تعديل زبون';

  @override
  String get actCustomerOff => 'إزالة زبون من القائمة';

  @override
  String get actCustomerOn => 'إعادة زبون إلى القائمة';

  @override
  String get actDebtPayment => 'استلام دفعة دين';

  @override
  String get actDebtAdd => 'إدخال دين يدوياً';

  @override
  String get actExpenseAdd => 'تسجيل مصروف';

  @override
  String get actStockCount => 'جرد كمية منتج';

  @override
  String get actStocktakeOpen => 'بدء جرد';

  @override
  String get actPurchaseReceive => 'استلام بضاعة';

  @override
  String get actTransferSend => 'إرسال تحويل';

  @override
  String get actTransferReceive => 'تحويل: وصول البضاعة';

  @override
  String get actTransferLost => 'تحويل: بضاعة فُقدت في الطريق';

  @override
  String get actTransferReturned => 'تحويل: بضاعة لم تغادر';

  @override
  String get actTransferCancel => 'إلغاء تحويل';

  @override
  String get actVanDayEnd => 'نهاية يوم السيارة';

  @override
  String actFactVanBack(String count) {
    return 'أصناف عادت إلى المحل: $count';
  }

  @override
  String actFactVanDamaged(String count) {
    return 'أصناف تالفة: $count';
  }

  @override
  String actFactVanMissing(String count) {
    return 'أصناف فيها فرق: $count';
  }

  @override
  String get actSupplierPayment => 'دفعة لمورّد';

  @override
  String get actSupplierSave => 'إضافة أو تعديل مورّد';

  @override
  String get actSignIn => 'تسجيل دخول';

  @override
  String get actSignOut => 'تسجيل خروج';

  @override
  String get actPinFailed => 'إدخال رمز PIN خاطئ';

  @override
  String get actSettingChange => 'تغيير إعداد';

  @override
  String get actRateChange => 'تغيير سعر الصرف';

  @override
  String get actCurrencyChange => 'تعديل عملة';

  @override
  String actFactItems(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count صنف',
      many: '$count صنفاً',
      few: '$count أصناف',
      two: 'صنفان',
      one: 'صنف واحد',
    );
    return '$_temp0';
  }

  @override
  String actFactUnpaid(String amount) {
    return 'على الحساب: $amount';
  }

  @override
  String actFactOffline(String time) {
    return 'دون اتصال بالجهاز الرئيسي منذ $time';
  }

  @override
  String actFactSoldFor(String amount) {
    return 'بيع بمبلغ $amount';
  }

  @override
  String actFactCost(String amount) {
    return 'التكلفة $amount';
  }

  @override
  String actFactPercent(String percent) {
    return '$percent %';
  }

  @override
  String actFactPaidIn(String amount) {
    return 'المدفوع: $amount';
  }

  @override
  String actFactCounted(String amounts) {
    return 'المعدود: $amounts';
  }

  @override
  String actFactAttempts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count محاولة خاطئة متتالية',
      many: '$count محاولة خاطئة متتالية',
      few: '$count محاولات خاطئة متتالية',
      two: 'محاولتان خاطئتان متتاليتان',
      one: 'محاولة خاطئة واحدة',
    );
    return '$_temp0';
  }

  @override
  String actFactLocked(String time) {
    return 'قُفل لمدة $time';
  }

  @override
  String get actFactRecovery => 'رمز الاستعادة';

  @override
  String get actFactIdle => 'لم يستخدم أحد التطبيق';

  @override
  String get actFactNew => 'جديد';

  @override
  String get actFactCorrects => 'يحلّ محل شراء سابق';

  @override
  String get actFactVoided => 'كانت ملغاة';

  @override
  String actFactOf(String date) {
    return 'بتاريخ $date';
  }

  @override
  String actFactAccount(String number) {
    return 'الحساب $number';
  }

  @override
  String actFactPlace(String name) {
    return 'المكان: $name';
  }

  @override
  String get actFieldActive => 'قيد الاستخدام';

  @override
  String get actFieldLowStock => 'التنبيه عند بلوغ عدد البطاقات';

  @override
  String get actFieldMinStock => 'الحد الأدنى للمخزون';

  @override
  String get actFieldNeedsAccount => 'يطلب رقم بطاقة أو حساب';

  @override
  String get actFieldFromCodes => 'يُباع من مخزون البطاقات';

  @override
  String get actFieldTracked => 'يُتابَع مخزونه';

  @override
  String get actFieldDueDays => 'أيام السداد';

  @override
  String get actFieldNextDue => 'التجديد القادم';

  @override
  String get actFieldDeliveryDays => 'أيام التوصيل';

  @override
  String get actFieldNameAr => 'الاسم بالعربية';

  @override
  String get actFieldNameEn => 'الاسم بالإنكليزية';

  @override
  String get actFieldRound => 'تقريب الأسعار إلى';

  @override
  String get actFieldFactor => 'كم تحتوي';

  @override
  String get actListUnit => 'وحدة';

  @override
  String get actListExpenseCategory => 'فئة مصروف';

  @override
  String get actListRecurring => 'مصروف شهري';

  @override
  String get actListGroup => 'مجموعة منتجات';

  @override
  String get actValueOn => 'مفعّل';

  @override
  String get actValueOff => 'متوقف';

  @override
  String get actValueNone => '(فارغ)';

  @override
  String get actValueAuto => 'حسب نوعه';

  @override
  String get actValuePicture => 'صورة';

  @override
  String get actKindSales => 'المبيعات';

  @override
  String get actKindVoids => 'الإلغاءات والمرتجعات';

  @override
  String get actKindDiscounts => 'الخصومات والبيع بخسارة';

  @override
  String get actKindPrices => 'الأسعار والتكاليف';

  @override
  String get actKindProducts => 'المنتجات';

  @override
  String get actKindCustomers => 'الزبائن';

  @override
  String get actKindDebts => 'الديون والدفعات';

  @override
  String get actKindCash => 'الورديات والصندوق والمصاريف';

  @override
  String get actKindStock => 'المخزون';

  @override
  String get actKindPurchases => 'المشتريات والمورّدون';

  @override
  String get actKindCards => 'رموز البطاقات';

  @override
  String get actKindDeletes => 'عمليات الحذف';

  @override
  String get actKindSignIns => 'الدخول ورموز PIN';

  @override
  String get actKindUsers => 'المستخدمون والصلاحيات';

  @override
  String get actKindSettings => 'الإعدادات والترخيص';

  @override
  String get actKindDevices => 'الأجهزة والمزامنة';

  @override
  String get actKindBackups => 'النسخ الاحتياطية';

  @override
  String get actSearchHint => 'بحث: اسم أو رقم أو سبب…';

  @override
  String get actFilter => 'تصفية';

  @override
  String get actFilterClear => 'إزالة التصفية';

  @override
  String get actFilterType => 'النوع';

  @override
  String get actFilterUser => 'المستخدم';

  @override
  String get actFilterDevice => 'الجهاز';

  @override
  String get actFilterProduct => 'المنتج';

  @override
  String get actFilterCustomer => 'الزبون';

  @override
  String get actFilterAny => 'الكل';

  @override
  String get actFilterMin => 'المبلغ من';

  @override
  String get actFilterMax => 'المبلغ إلى';

  @override
  String get actFilterShow => 'عرض';

  @override
  String get actEmptyFiltered => 'لا شيء في السجل يطابق هذه التصفية.';

  @override
  String actSince(String date) {
    return 'يحتوي هذا السجل كل بيع وتغيير منذ $date. أما قبل ذلك ففيه العمليات الحساسة فقط.';
  }

  @override
  String get actDetailsTitle => 'النشاط';

  @override
  String get actDetailWho => 'من';

  @override
  String get actDetailWhere => 'الجهاز';

  @override
  String get actDetailWhen => 'متى';

  @override
  String get actDetailWhat => 'التفاصيل';

  @override
  String get actDetailChanged => 'ما الذي تغيّر';

  @override
  String get actDetailBefore => 'قبل';

  @override
  String get actDetailAfter => 'بعد';

  @override
  String get actDetailNoUser => 'لم يكن أي مستخدم مسجلاً';

  @override
  String get actDetailFixed => 'لا يمكن تعديل سطور هذا السجل أو حذفها.';

  @override
  String get actOpenInvoice => 'فتح الفاتورة';

  @override
  String get actOpenReturn => 'فتح المرتجع';

  @override
  String get actOpenCustomer => 'فتح الزبون';

  @override
  String get actOpenProduct => 'فتح المنتج';

  @override
  String get actOpenPurchase => 'فتح الشراء';

  @override
  String get actOpenSupplier => 'فتح المورّد';

  @override
  String get actOpenTransfer => 'فتح التحويل';

  @override
  String get actOpenStocktake => 'فتح الجرد';

  @override
  String get actOpenShift => 'فتح الوردية';

  @override
  String get actOpenReceipt => 'فتح الإيصال';

  @override
  String get actOpenGone =>
      'لم يعد هذا المستند موجوداً على هذا الجهاز: إما حُذف أو أصبح في سنة مؤرشفة (الإعدادات ← أرشفة سنة).';

  @override
  String get actExport => 'تصدير';

  @override
  String get actExportExcel => 'تصدير إلى Excel';

  @override
  String get actExportPdf => 'تصدير إلى PDF';

  @override
  String get actExportWorking => 'جارٍ إنشاء الملف…';

  @override
  String get actExportFailed => 'تعذّر إنشاء الملف.';

  @override
  String actExportCut(String count) {
    return 'يحتوي الملف على أحدث الأسطر فقط (العدد: $count). للباقي اختر فترة أقصر.';
  }

  @override
  String actExportFilter(String text) {
    return 'التصفية: $text';
  }

  @override
  String get actColWhat => 'النشاط';

  @override
  String get actAlertsTitle => 'تنبيهات';

  @override
  String actAlertsHome(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count أمر يستحق النظر',
      many: '$count أمراً يستحق النظر',
      few: '$count أمور تستحق النظر',
      two: 'أمران يستحقان النظر',
      one: 'أمر واحد يستحق النظر',
    );
    return '$_temp0';
  }

  @override
  String actAlertsNone(String count) {
    return 'لا شيء غير معتاد. الأيام المفحوصة: $count.';
  }

  @override
  String actAlertVoids(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count إلغاء',
      many: '$count إلغاءً',
      few: '$count إلغاءات',
      two: 'إلغاءان',
      one: 'إلغاء واحد',
    );
    return '$_temp0';
  }

  @override
  String actAlertDiscount(int n, String count, String percent) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count خصم كبير، حتى $percent',
      many: '$count خصماً كبيراً، حتى $percent',
      few: '$count خصومات كبيرة، حتى $percent',
      two: 'خصمان كبيران، حتى $percent',
      one: 'خصم كبير واحد، $percent',
    );
    return '$_temp0';
  }

  @override
  String actAlertBelowCost(int n, String count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count صنف بيع بأقل من التكلفة',
      many: '$count صنفاً بيع بأقل من التكلفة',
      few: '$count أصناف بيعت بأقل من التكلفة',
      two: 'صنفان بيعا بأقل من التكلفة',
      one: 'صنف واحد بيع بأقل من التكلفة',
    );
    return '$_temp0، الخسارة $amount';
  }

  @override
  String actAlertShortage(String amount) {
    return 'نقص في الصندوق $amount';
  }

  @override
  String actAlertPriceBack(String product, String time) {
    return 'تغيّر سعر $product ثم أُعيد خلال $time';
  }

  @override
  String actAlertOffline(int n, String count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count عملية بيع',
      many: '$count عملية بيع',
      few: '$count عمليات بيع',
      two: 'عمليتا بيع',
      one: 'عملية بيع واحدة',
    );
    return '$_temp0 دون اتصال بالجهاز الرئيسي ($time)';
  }

  @override
  String actAlertPin(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count رمز PIN خاطئ',
      many: '$count رمز PIN خاطئاً',
      few: '$count رموز PIN خاطئة',
      two: 'رمزا PIN خاطئان',
      one: 'رمز PIN خاطئ واحد',
    );
    return '$_temp0';
  }

  @override
  String actAlertBy(String what, String name) {
    return '$what — $name';
  }

  @override
  String actAlertOn(String what, String device) {
    return '$what على $device';
  }

  @override
  String actAlertByOn(String what, String name, String device) {
    return '$what — $name على $device';
  }

  @override
  String actMinutes(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count دقيقة',
      many: '$count دقيقة',
      few: '$count دقائق',
      two: 'دقيقتين',
      one: 'دقيقة',
    );
    return '$_temp0';
  }

  @override
  String actHours(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count ساعة',
      many: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتين',
      one: 'ساعة',
    );
    return '$_temp0';
  }

  @override
  String get actSetTitle => 'التنبيهات';

  @override
  String get actSetHint =>
      'ما يتم تنبيهك إليه في الصفحة الرئيسية وفي الملخص اليومي';

  @override
  String get actSetVoids => 'إلغاءات كثيرة من مستخدم واحد في يوم';

  @override
  String get actSetVoidsLimit => 'ابتداءً من كم إلغاء';

  @override
  String get actSetDiscount => 'الخصومات الكبيرة';

  @override
  String get actSetDiscountPercent => 'أكثر من نسبة (%)';

  @override
  String get actSetDiscountAmount => 'أكثر من مبلغ (اختياري)';

  @override
  String get actSetBelowCost => 'البيع بأقل من التكلفة';

  @override
  String get actSetShortage => 'نقص الصندوق عند إغلاق الوردية';

  @override
  String get actSetShortageLimit => 'أكثر من مبلغ (0 = أي نقص)';

  @override
  String get actSetPriceBack => 'سعر تغيّر ثم أُعيد';

  @override
  String get actSetPriceBackLimit => 'خلال كم دقيقة';

  @override
  String get actSetOffline => 'البيع دون اتصال بالجهاز الرئيسي';

  @override
  String get actSetOfflineLimit => 'أطول من كم دقيقة (30 على الأقل)';

  @override
  String get actSetPin => 'رموز PIN خاطئة';

  @override
  String get actSetPinLimit => 'ابتداءً من كم في اليوم';

  @override
  String get actSetSummary => 'أيضاً في الملخص اليومي';

  @override
  String get actSetInvalid => 'أدخل رقماً صحيحاً.';

  @override
  String get auditCurrencyField => 'العملة';

  @override
  String get actFieldDecimals => 'عدد الخانات العشرية';

  @override
  String get actColAmount => 'المبلغ';

  @override
  String get actFilterAmountWrong => 'هذا ليس مبلغاً.';

  @override
  String get actOpenExpense => 'فتح المصروف';

  @override
  String get drwTitle => 'درج النقد';

  @override
  String get drwHint => 'درج نقد موصول بهذه الطابعة';

  @override
  String get drwLabelMode =>
      'غير ممكن في وضع الملصقات (TSPL): لا يوجد في هذا الوضع أمر لفتح الدرج. حوّل الطابعة إلى وضع الإيصالات (ESC/POS).';

  @override
  String get drwWhen => 'فتح الدرج';

  @override
  String get drwNone => 'لا يوجد درج';

  @override
  String get drwNever => 'لا يُفتح تلقائياً';

  @override
  String get drwOnCash => 'مع كل بيع نقدي';

  @override
  String get drwOnAll => 'مع كل بيع';

  @override
  String get drwOpenNow => 'افتح الدرج';

  @override
  String get drwOpened => 'أُرسل أمر فتح الدرج إلى الطابعة.';

  @override
  String get drwNotOpened => 'حُفظ البيع، لكن الدرج لم يُفتح.';

  @override
  String get drwPerm => 'فتح درج النقد من دون بيع';

  @override
  String get drwAuditOpen => 'فُتح درج النقد';

  @override
  String get drwFactByHand => 'من دون بيع';

  @override
  String purAnywayTextCorrect(String device) {
    return 'ما زالت بقية هذا الشراء على $device. إذا كان الجهاز مطفأً أو بعيداً فقط، فانتظر: شغّله بالقرب من الجهاز الرئيسي وسيرسل البقية وحده.\n\nأما إذا ضاع أو تعطّل ولن يعود، فيمكنك تصحيح الشراء على أي حال وإدخال ما ينقص بنفسك. يلزم رمز PIN الخاص بالمالك.';
  }

  @override
  String get purAnywayCorrect => 'تصحيح على أي حال';

  @override
  String purAnywayCorrectWarning(String device) {
    return 'يحل الشراء المصحَّح محل القديم بالتاريخ نفسه. لا يظهر فيه إلا ما وصل: قارنه بورقة المورّد وأضف ما ينقص. وإذا عاد $device رغم ذلك، فإن ما يرسله من الشراء القديم يُلغى. يُكتب هذا في سجل النشاط.';
  }

  @override
  String get purAnywayIncomplete =>
      'جزء من الشراء القديم لم يصل. قارن الأسطر والدفعة بورقة المورّد وأضف ما ينقص.';

  @override
  String purAnywayOldTotal(String total) {
    return 'كان مجموع الشراء القديم $total.';
  }

  @override
  String get purAuditCorrectAnyway => 'تصحيح شراء دون انتظار بقيته';

  @override
  String get actNotifyChannel => 'تنبيهات سجل النشاط';

  @override
  String get actNotifyTitle => 'إشعار على هذا الهاتف';

  @override
  String get actNotifyHint =>
      'إشعار فور ملاحظة أحد هذه الأمور، حتى عندما يكون Souqi في الخلفية. لهذا الهاتف فقط.';

  @override
  String get actNotifyOpen => 'افتح Souqi لمعرفة التفاصيل.';

  @override
  String locLineFrom(String place, String names) {
    return 'من $place: $names';
  }

  @override
  String get sttAgain => 'عُدّ من جديد';

  @override
  String sttAgainWas(String qty) {
    return 'المعدود حتى الآن: $qty. الرقم الجديد يحل محل كل ما عُدّ لهذا المنتج على كل الأجهزة.';
  }

  @override
  String get sttOpenHere =>
      'كل الأجهزة تستطيع العدّ فيه. الجهاز الرئيسي يراجع النتيجة ويعتمدها.';

  @override
  String get purMergeMenu => 'دمج مع مورد آخر';

  @override
  String get purMergePick => 'أي مورد هو؟';

  @override
  String purMergeTitle(String name, String other) {
    return 'دمج «$name» في «$other»؟';
  }

  @override
  String purMergeText(String name, String other) {
    return 'ينتقل إلى «$other» كل ما يخص «$name»: المشتريات والبضاعة المُعادة والمنتجات وما عليك بكل عملة. يوقف «$name» وتبقى حركاته القديمة للقراءة. يمكنك التراجع من صفحة المورد.';
  }

  @override
  String get purMergeDo => 'دمج';

  @override
  String get purMergePinReason => 'دمج الموردين';

  @override
  String purMergedSnack(String name) {
    return 'تم الدمج في «$name». يمكن التراجع من صفحة المورد.';
  }

  @override
  String purMergedIntoBanner(String name) {
    return 'مدموج في «$name». كل ما يخص هذا المورد صار هناك.';
  }

  @override
  String purAbsorbedLine(String name) {
    return 'دُمج «$name» في هذا المورد.';
  }

  @override
  String purUndoMergeText(String name, String other) {
    return 'يعود «$name» مورداً مستقلاً ويستعيد ما نُقل إلى «$other»: المشتريات والمنتجات والأرصدة. الدفعات التي دُفعت لـ«$other» بعد الدمج تبقى عنده.';
  }

  @override
  String purUndoBlocked(String name) {
    return 'دُمج «$name» نفسه في مورد آخر بعد ذلك. تراجع عن ذلك الدمج أولاً.';
  }

  @override
  String get purAuditMerge => 'دمج موردين';

  @override
  String get purAuditMergeUndo => 'تراجع عن دمج موردين';

  @override
  String get costCorrectOf => 'تكلفة ماذا؟';

  @override
  String costCorrectEach(String amount, String unit) {
    return 'نحو $amount لكل $unit';
  }

  @override
  String get costPackageAverage =>
      'متوسط التكلفة × ما تحتويه العبوة. يمكنك تصحيحها هنا للعبوة كاملة، وتتبعها تكلفة الوحدة.';

  @override
  String get actOrderSend => 'طلب بضاعة';

  @override
  String get actOrderCancel => 'إلغاء طلب بضاعة';

  @override
  String get actProductImport => 'استيراد منتجات من Excel';

  @override
  String get actProductImportUndo => 'تراجع عن استيراد منتجات';

  @override
  String impFactCreated(String n) {
    return 'جديدة: $n';
  }

  @override
  String impFactUpdated(String n) {
    return 'تغيّرت: $n';
  }

  @override
  String impFactCounted(String n) {
    return 'مخزون افتتاحي: $n';
  }

  @override
  String impFactFailed(String n) {
    return 'لم تُستورد: $n';
  }

  @override
  String impFactDeleted(String n) {
    return 'حُذفت: $n';
  }

  @override
  String impFactOff(String n) {
    return 'أُوقفت: $n';
  }

  @override
  String impFactRestored(String n) {
    return 'عادت كما كانت: $n';
  }

  @override
  String impFactKept(String n) {
    return 'بقي فيها ما تغيّر بعد الاستيراد: $n';
  }

  @override
  String ordHandIn(String doc, String supplier) {
    return 'الطلب $doc من «$supplier»';
  }

  @override
  String ordHandInCancel(String doc, String supplier) {
    return 'إلغاء الطلب $doc من «$supplier»';
  }

  @override
  String get stkMoveCountUndone => 'إلغاء جرد';

  @override
  String get ordWhatTitle => 'ما يجب طلبه';

  @override
  String get ordOrders => 'الطلبات';

  @override
  String ordOrdersOpen(String count) {
    return 'الطلبات ($count)';
  }

  @override
  String get ordCover => 'يكفي بعد وصوله';

  @override
  String get ordWhatHint =>
      'التعبئة حتى، ناقص الموجود وما في الطريق وما طُلب من قبل. بعبوات كاملة.';

  @override
  String get ordSoldHint =>
      'المبيع في اليوم من آخر 30 يوماً، محسوباً على الأيام التي كان فيها المنتج متوفراً. المنتج الذي ينفد كثيراً يُقترح أكثر.';

  @override
  String get ordNotCountedHint =>
      'ما لم يُجرد لا يُقترح. يمكنك إضافته إلى الطلب.';

  @override
  String get ordNothing => 'لا شيء يحتاج إلى طلب';

  @override
  String get ordNoSupplier => 'بلا مورد';

  @override
  String get ordNew => 'طلب جديد';

  @override
  String ordHave(String qty) {
    return 'الموجود $qty';
  }

  @override
  String ordWay(String qty) {
    return 'في الطريق $qty';
  }

  @override
  String ordOrdered(String qty) {
    return 'مطلوب من قبل $qty';
  }

  @override
  String ordFill(String qty) {
    return 'التعبئة حتى $qty';
  }

  @override
  String ordSold(String qty, String days) {
    return 'بيع $qty في $days';
  }

  @override
  String ordSoldInStock(String qty, String days) {
    return 'بيع $qty في $days كان فيها متوفراً';
  }

  @override
  String ordOut(String n, String days) {
    return 'نفد في $n من $days';
  }

  @override
  String get ordBelow => 'تحت الصفر: اجرده أولاً';

  @override
  String ordTo(String supplier) {
    return 'طلب من $supplier';
  }

  @override
  String get ordChooseSupplier => 'اختر المورد';

  @override
  String get ordSendPrint => 'إرسال أو طباعة';

  @override
  String get ordPrices => 'إظهار الأسعار في الطلب';

  @override
  String get ordPricesHint => 'آخر سعر اشتريت به كل منتج';

  @override
  String get ordDiscardTitle => 'الخروج دون حفظ الطلب؟';

  @override
  String get ordDiscardText => 'ما غيّرته في القائمة يضيع.';

  @override
  String get ordDiscard => 'خروج';

  @override
  String get ordStay => 'متابعة التعديل';

  @override
  String get ordRemove => 'إزالة من الطلب';

  @override
  String get ordErrEmpty => 'أضف منتجاً واحداً على الأقل';

  @override
  String get ordEmpty => 'لا منتجات في الطلب بعد';

  @override
  String ordSaved(String no) {
    return 'حُفظ الطلب $no';
  }

  @override
  String get ordNone => 'لا طلبات هنا';

  @override
  String get ordFilterOpen => 'مفتوحة';

  @override
  String get ordFilterCancelled => 'ملغاة';

  @override
  String get ordStateOpen => 'لم يصل شيء بعد';

  @override
  String get ordStatePartly => 'وصل جزء منه';

  @override
  String get ordStateReceived => 'وصل كله';

  @override
  String get ordStateCancelled => 'ملغى';

  @override
  String get ordStateRest => 'أُلغي الباقي';

  @override
  String ordNumber(String no) {
    return 'الطلب $no';
  }

  @override
  String get ordCancel => 'إلغاء الطلب';

  @override
  String get ordCancelRest => 'إلغاء الباقي';

  @override
  String get ordCancelText =>
      'لن يُنتظر منه شيء بعد الآن. ما وصل يبقى كما هو. لا يمكن التراجع عن ذلك.';

  @override
  String get ordKeep => 'إبقاء الطلب';

  @override
  String ordCame(String qty, String total) {
    return 'وصل $qty من $total';
  }

  @override
  String get ordDeliveries => 'ما استُلم منه';

  @override
  String get ordPaperTitle => 'طلب بضاعة';

  @override
  String ordPaperNo(String no) {
    return 'طلب رقم $no';
  }

  @override
  String get ordPaperTotal => 'المجموع التقديري';

  @override
  String get ordUsualSupplier => 'مورد هذا المنتج';

  @override
  String get ordSupplierAuto => 'آخر من اشتريته منه';

  @override
  String get ordQtyIn => 'اطلبه بـ';

  @override
  String get stkFillTo => 'التعبئة حتى';

  @override
  String get stkFillToHint =>
      'لصفحة «ما يجب طلبه». اتركه فارغاً ليُحسب من المبيعات.';

  @override
  String get stkFillToLess => 'لا يكون أقل من الحد الأدنى';

  @override
  String stkMinimumFill(String min, String fill) {
    return '$min · التعبئة حتى $fill';
  }

  @override
  String get expTitle => 'صلاحية تنتهي قريباً';

  @override
  String get expHint =>
      'هذا تقدير: يُفترض أن الأقدم يُباع أولاً. للمحل كله، لا لكل مكان.';

  @override
  String get expNone => 'لا شيء تنتهي صلاحيته في هذه المدة';

  @override
  String expWas(String date) {
    return 'انتهت في $date';
  }

  @override
  String expProbably(String qty) {
    return 'بقي نحو $qty';
  }

  @override
  String expWorth(String amount) {
    return 'قيمتها $amount';
  }

  @override
  String get expWhere => 'من أين؟';

  @override
  String get repTitle => 'تقارير المخزون';

  @override
  String get repSlow => 'بضاعة لا تُباع';

  @override
  String get repSlowHint => 'موجودة ولم تُبع منذ 30 أو 60 أو 90 يوماً';

  @override
  String get repExpiryHint => 'ما كُتب له تاريخ صلاحية، وكم بقي منه تقريباً';

  @override
  String get repPurchases => 'المشتريات في فترة';

  @override
  String get repPurchasesHint => 'حسب المورد أو المنتج أو الشهر';

  @override
  String get repPrices => 'أسعار شراء منتج';

  @override
  String get repPricesHint => 'كل مرة اشتريته فيها، وممن، وبكم';

  @override
  String get repOwed => 'ما علينا حسب المدة';

  @override
  String get repOwedHint => 'لكل مورد، منذ متى لم يُدفع';

  @override
  String get repPast => 'المخزون في يوم سابق';

  @override
  String get repPastHint => 'كم كان لديك من كل منتج في نهاية ذلك اليوم';

  @override
  String get repNotSoldFor => 'لم تُبع منذ';

  @override
  String get repNeverSold => 'لم يُبع بعد';

  @override
  String get repBySupplier => 'حسب المورد';

  @override
  String get repByProduct => 'حسب المنتج';

  @override
  String get repByMonth => 'حسب الشهر';

  @override
  String repPurchaseCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString عملية شراء',
      many: '$nString عملية شراء',
      few: '$nString عمليات شراء',
      two: 'عمليتا شراء',
      one: 'عملية شراء واحدة',
      zero: 'بلا مشتريات',
    );
    return '$_temp0';
  }

  @override
  String repSentBack(String amount) {
    return 'أُعيد $amount';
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
      other: '$nString عملية بلا سعر',
      many: '$nString عملية بلا سعر',
      few: '$nString عمليات بلا سعر',
      two: 'عمليتان بلا سعر',
      one: 'عملية بلا سعر',
    );
    return '$_temp0';
  }

  @override
  String get repPickProduct => 'اختر المنتج';

  @override
  String get repPriceNone => 'لم يُشترَ هذا المنتج بعد';

  @override
  String repOverdue(String amount) {
    return 'تأخر منها $amount';
  }

  @override
  String get repDay => 'اليوم';

  @override
  String get repPastBefore =>
      'في ذلك اليوم لم تكن تتابع المخزون بعد: ما يظهر ناقص.';

  @override
  String repPastArchived(String date) {
    return 'أُرشفت مبيعات ما قبل $date، لذلك لا يمكن معرفة المخزون في يوم أقدم.';
  }

  @override
  String repMovesArchived(String date) {
    return 'المبيعات والمرتجعات قبل $date مؤرشفة وليست في هذه القائمة.';
  }

  @override
  String get repPastRates => 'القيمة بأسعار صرف اليوم';

  @override
  String get repColProduct => 'المنتج';

  @override
  String get repColQty => 'الكمية';

  @override
  String get repColUnit => 'الوحدة';

  @override
  String get repColValue => 'القيمة';

  @override
  String get repColLastSale => 'آخر بيع';

  @override
  String get repColExpires => 'تاريخ الصلاحية';

  @override
  String get repColSupplier => 'المورد';

  @override
  String get repColPurchases => 'عدد المشتريات';

  @override
  String get repColBought => 'المشترى';

  @override
  String get repColReturned => 'المُعاد';

  @override
  String get repColNet => 'الصافي';

  @override
  String get repColMonth => 'الشهر';

  @override
  String get repColDate => 'التاريخ';

  @override
  String get repColPrice => 'السعر';

  @override
  String get repColCurrency => 'العملة';

  @override
  String get repColCostOne => 'تكلفة الواحدة';

  @override
  String get repColChange => 'التغير';

  @override
  String get repColOverdue => 'المتأخر';

  @override
  String get impTitle => 'استيراد منتجات من Excel';

  @override
  String get impIntro =>
      'احفظ النموذج واملأه بمنتجاتك، ثم اختر الملف. لا يتغير شيء قبل أن ترى ما سيحدث وتوافق عليه.';

  @override
  String get impRuleMatch =>
      'المنتج الموجود لديك يُعرف بباركوده أو رمزه أو اسمه.';

  @override
  String get impRuleEmpty => 'الخلية الفارغة لا تغير شيئاً في منتج موجود.';

  @override
  String get impRuleStock =>
      'المخزون الافتتاحي يُكتب فقط لما لم يُجرد بعد، بوحدة المنتج.';

  @override
  String impRuleNew(String unit, String currency) {
    return 'المنتج الجديد يحتاج إلى اسم وسعر. بلا وحدة تُستعمل «$unit»، وبلا عملة «$currency».';
  }

  @override
  String get impRulePackage =>
      'العبوة: وحدتها، وكم من وحدة المنتج فيها، وباركودها وسعرها إن وُجدا.';

  @override
  String get impTemplate => 'حفظ النموذج';

  @override
  String get impPick => 'اختيار الملف';

  @override
  String get impReading => 'تُقرأ محتويات الملف…';

  @override
  String get impErrOld =>
      'هذا ملف Excel قديم أو محمي بكلمة سر. احفظه بصيغة xlsx وبلا كلمة سر.';

  @override
  String get impErrNot => 'هذا ليس ملف Excel، أو أنه تالف.';

  @override
  String get impErrLarge => 'الملف كبير جداً. قسّمه إلى ملفات أصغر.';

  @override
  String impErrRows(String n, String max) {
    return 'عدد الصفوف في الملف: $n، والحد $max. قسّمه إلى ملفات أصغر.';
  }

  @override
  String get impErrHeader =>
      'لم نجد صف العناوين. استعمل عناوين النموذج كما هي.';

  @override
  String get impErrEmpty => 'لا منتجات في هذا الملف';

  @override
  String impCountNew(String count) {
    return 'جديدة ($count)';
  }

  @override
  String impCountUpdate(String count) {
    return 'تتغير ($count)';
  }

  @override
  String impCountSame(String count) {
    return 'كما هي ($count)';
  }

  @override
  String impCountError(String count) {
    return 'أخطاء ($count)';
  }

  @override
  String get impCreate => 'إضافة المنتجات الجديدة';

  @override
  String get impUpdate => 'تعديل المنتجات الموجودة';

  @override
  String get impSkipHint => 'عند الإيقاف تُترك هذه الصفوف.';

  @override
  String impIgnored(String names) {
    return 'أعمدة غير معروفة لن تُقرأ: $names';
  }

  @override
  String impNewGroups(String names) {
    return 'مجموعات ستُضاف: $names';
  }

  @override
  String impNewSuppliers(String names) {
    return 'موردون سيُضافون: $names';
  }

  @override
  String impAndMore(String names, String n) {
    return '$names و$n غيرها';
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
          '$nString صف فيها أخطاء ولن تُستورد. صححها في الملف واختره من جديد.',
      many:
          '$nString صفاً فيها أخطاء ولن تُستورد. صححها في الملف واختره من جديد.',
      few:
          '$nString صفوف فيها أخطاء ولن تُستورد. صححها في الملف واختره من جديد.',
      two: 'صفان فيهما خطأ ولن يُستوردا. صححهما في الملف واختره من جديد.',
      one: 'صف واحد فيه خطأ ولن يُستورد. صححه في الملف واختره من جديد.',
    );
    return '$_temp0';
  }

  @override
  String impRow(String n) {
    return 'الصف $n';
  }

  @override
  String get impOnAgain => 'كان موقوفاً، وسيُعرض من جديد';

  @override
  String get impStockKept => 'مجرود من قبل: يبقى مخزونه كما هو';

  @override
  String impStart(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'استيراد $nString منتج',
      many: 'استيراد $nString منتجاً',
      few: 'استيراد $nString منتجات',
      two: 'استيراد منتجين',
      one: 'استيراد منتج واحد',
    );
    return '$_temp0';
  }

  @override
  String get impNothing => 'لا شيء يُستورد';

  @override
  String get impSureText =>
      'يمكنك متابعة البيع أثناء الاستيراد، والتراجع عنه كله بعد ذلك.';

  @override
  String get impSureOld => 'لن يعود التراجع عن الاستيراد السابق ممكناً.';

  @override
  String impRunning(String done, String total) {
    return 'يُستورد: $done من $total';
  }

  @override
  String impUndoing(String left) {
    return 'يجري التراجع. بقي $left';
  }

  @override
  String get impMeanwhile => 'يمكنك متابعة البيع. لا تغلق التطبيق.';

  @override
  String get impDone => 'اكتمل الاستيراد';

  @override
  String get impLast => 'آخر استيراد';

  @override
  String impStopped(String done, String total) {
    return 'توقف الاستيراد عند $done من $total';
  }

  @override
  String get impUndoStopped => 'توقف التراجع قبل أن يكتمل';

  @override
  String get impResume => 'متابعة الاستيراد';

  @override
  String get impUndo => 'التراجع عن الاستيراد كله';

  @override
  String get impUndoResume => 'متابعة التراجع';

  @override
  String get impUndoText =>
      'المنتجات الجديدة تُحذف. ما كُتب له مخزون أو بيع منها يُوقف ولا يُحذف. ما تغيّر يعود كما كان، إلا ما غيّرته أنت بعد الاستيراد.';

  @override
  String get impUndone => 'تم التراجع عن الاستيراد';

  @override
  String get impFailedText =>
      'توقف العمل. ما استُورد حتى الآن باقٍ، ويمكنك المتابعة أو التراجع.';

  @override
  String get impBadName => 'الاسم ناقص';

  @override
  String get impBadPrice => 'السعر ناقص';

  @override
  String impBadNumber(String column, String text) {
    return '$column: «$text» ليس رقماً صالحاً';
  }

  @override
  String impBadUnit(String column, String text) {
    return '$column: لا وحدة باسم «$text»';
  }

  @override
  String impBadCurrency(String column, String text) {
    return '$column: لا عملة باسم «$text»';
  }

  @override
  String impBarcodeTwice(String text, String row) {
    return 'الباركود $text مكرر في الملف (الصف $row)';
  }

  @override
  String impCodeTwice(String text, String row) {
    return 'الرمز $text مكرر في الملف (الصف $row)';
  }

  @override
  String impNameTwice(String row) {
    return 'الاسم مكرر في الملف (الصف $row)';
  }

  @override
  String impProductTwice(String row) {
    return 'هذا هو المنتج نفسه في الصف $row';
  }

  @override
  String impBarcodeTaken(String text, String name) {
    return 'الباركود $text لمنتج آخر: «$name»';
  }

  @override
  String impCodeTaken(String text, String name) {
    return 'الرمز $text لمنتج آخر: «$name»';
  }

  @override
  String impBarcodeDiffers(String barcode) {
    return 'لديك منتج بهذا الاسم باركوده $barcode. غيّر الاسم أو الباركود.';
  }

  @override
  String get impNameAmbiguous =>
      'لديك أكثر من منتج بهذا الاسم. اكتب الباركود أو الرمز.';

  @override
  String impUnitDiffers(String name) {
    return 'وحدة هذا المنتج «$name». لا يغيّرها الاستيراد.';
  }

  @override
  String impCurrencyDiffers(String column, String name) {
    return '$column: أسعار هذا المنتج بعملة $name. لا يغيّرها الاستيراد.';
  }

  @override
  String impPackageUnitMissing(String column) {
    return '$column: وحدة العبوة ناقصة';
  }

  @override
  String impPackageUnitTwice(String column, String text) {
    return '$column: «$text» هي وحدة المنتج، أو مكررة';
  }

  @override
  String impPackageFactorMissing(String column, String text) {
    return '$column: كم في «$text»؟ المحتوى ناقص';
  }

  @override
  String impTooManyPackages(String n) {
    return 'العبوات أكثر من المسموح ($n)';
  }

  @override
  String impNotGoods(String column) {
    return '$column: لا مخزون لهذا المنتج (خدمة أو بطاقات، أو لا يُتابع مخزونه)';
  }

  @override
  String get impColCode => 'الرمز';

  @override
  String get impColName => 'اسم المنتج';

  @override
  String get impColBarcode => 'الباركود';

  @override
  String get impColUnit => 'الوحدة';

  @override
  String get impColPrice => 'السعر';

  @override
  String get impColCurrency => 'العملة';

  @override
  String get impColCost => 'التكلفة';

  @override
  String get impColCostCurrency => 'عملة التكلفة';

  @override
  String get impColGroup => 'المجموعة';

  @override
  String get impColSupplier => 'المورد';

  @override
  String impColPackageUnit(String n) {
    return 'العبوة $n';
  }

  @override
  String impColPackageFactor(String n) {
    return 'محتوى العبوة $n';
  }

  @override
  String impColPackageBarcode(String n) {
    return 'باركود العبوة $n';
  }

  @override
  String impColPackagePrice(String n) {
    return 'سعر العبوة $n';
  }

  @override
  String impColStock(String place) {
    return 'المخزون: $place';
  }

  @override
  String get impSheet => 'المنتجات';

  @override
  String get impSheetHelp => 'شرح';

  @override
  String get impHelpUnits => 'الوحدات';

  @override
  String get impHelpCurrencies => 'العملات';

  @override
  String get impPinReason => 'أدخل الرمز السري لاستيراد المنتجات.';

  @override
  String impUndoneMany(String deleted, String off, String restored) {
    return '$deleted حُذفت · $off أُوقفت · $restored عادت كما كانت';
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
      other: '$nString منتج تغيّر بعد الاستيراد وبقي فيه ما غيّرته',
      many: '$nString منتجاً تغيّر بعد الاستيراد وبقي فيه ما غيّرته',
      few: '$nString منتجات تغيّرت بعد الاستيراد وبقي فيها ما غيّرته',
      two: 'منتجان تغيّرا بعد الاستيراد وبقي فيهما ما غيّرته',
      one: 'منتج واحد تغيّر بعد الاستيراد وبقي فيه ما غيّرته',
    );
    return '$_temp0';
  }
}
