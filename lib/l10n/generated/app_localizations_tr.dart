// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get appTitle => 'Souqi';

  @override
  String get navSale => 'Satış';

  @override
  String get navProducts => 'Ürünler';

  @override
  String get navArchive => 'Arşiv';

  @override
  String get navStats => 'İstatistikler';

  @override
  String get navSettings => 'Ayarlar';

  @override
  String get save => 'Kaydet';

  @override
  String get cancel => 'Vazgeç';

  @override
  String get delete => 'Sil';

  @override
  String get edit => 'Düzenle';

  @override
  String get add => 'Ekle';

  @override
  String get fieldRequired => 'Bu alan zorunlu';

  @override
  String get activeLabel => 'Aktif';

  @override
  String get setupWelcome => 'Souqi\'ye hoş geldiniz';

  @override
  String get setupIntro =>
      'Uygulama dilini ve dükkân türünü seçin. İkisini de sonra Ayarlar\'dan değiştirebilirsiniz.';

  @override
  String get setupLanguage => 'Uygulama dili';

  @override
  String get languageArabic => 'العربية';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageTurkish => 'Türkçe';

  @override
  String get setupShopType => 'Dükkân türü';

  @override
  String get shopTypeGrocery => 'Bakkal / market';

  @override
  String get shopTypeCards => 'Kart ve abonelik';

  @override
  String get shopTypeBoth => 'İkisi de';

  @override
  String get setupStart => 'Başla';

  @override
  String get searchProductsHint => 'Ad veya kodla ara';

  @override
  String get filterAll => 'Tümü';

  @override
  String get filterGoods => 'Mallar';

  @override
  String get filterServices => 'Kart ve hizmetler';

  @override
  String get addProduct => 'Ürün ekle';

  @override
  String get editProduct => 'Ürünü düzenle';

  @override
  String get productName => 'Ad';

  @override
  String get productCode => 'Kod (isteğe bağlı)';

  @override
  String get productCodeTaken => 'Bu kod zaten kullanılıyor';

  @override
  String get productKind => 'Tür';

  @override
  String get kindGoods => 'Mal';

  @override
  String get kindService => 'Kart / hizmet';

  @override
  String get productUnit => 'Birim';

  @override
  String get productPrice => 'Fiyat';

  @override
  String get invalidPrice => 'Geçersiz fiyat';

  @override
  String get productCurrency => 'Fiyat para birimi';

  @override
  String get favoriteLabel => 'Favori';

  @override
  String get requiresAccount => 'Müşteri hesabı gerektirir';

  @override
  String get requiresAccountHint =>
      'Bu ürünün satışı müşterinin kart veya hesap numarasına bağlanmalıdır';

  @override
  String get showInactive => 'Pasifleri göster';

  @override
  String get inactiveBadge => 'Pasif';

  @override
  String get deleteProductTitle => 'Ürün silinsin mi?';

  @override
  String deleteProductMessage(String name) {
    return '\"$name\" silinsin mi?';
  }

  @override
  String get productDeactivatedMessage =>
      'Bu ürün fişlerde veya bir hesabın varsayılan paketi olarak kullanıldığı için silinmedi, pasife alındı.';

  @override
  String get noProducts => 'Henüz ürün yok';

  @override
  String get unitsTitle => 'Birimler';

  @override
  String get addUnit => 'Birim ekle';

  @override
  String get editUnit => 'Birimi düzenle';

  @override
  String get unitName => 'Birim adı';

  @override
  String get presetBadge => 'Hazır';

  @override
  String get deleteUnitTitle => 'Birim silinsin mi?';

  @override
  String deleteUnitMessage(String name) {
    return '\"$name\" silinsin mi?';
  }

  @override
  String unitInUse(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return 'Silinemez: bu birimi $_temp0 kullanıyor';
  }

  @override
  String get settingsCurrencies => 'Para birimleri ve kurlar';

  @override
  String get showPoweredBy =>
      'Fişlerde \"Souqi ile hazırlanmıştır\" yazısını göster';

  @override
  String get poweredByFooter => 'Souqi ile hazırlanmıştır';

  @override
  String get aboutTitle => 'Souqi hakkında';

  @override
  String get aboutTagline => 'Souqi — Satış ve fiş sistemi';

  @override
  String versionLabel(String version) {
    return 'Sürüm $version';
  }

  @override
  String get currenciesTitle => 'Para birimleri';

  @override
  String get addCurrency => 'Para birimi ekle';

  @override
  String get editCurrency => 'Para birimini düzenle';

  @override
  String get currencyCode => 'Kod (örn. USD)';

  @override
  String get currencyCodeExists => 'Bu kod zaten var';

  @override
  String get currencyNameAr => 'Arapça ad';

  @override
  String get currencyNameEn => 'İngilizce ad';

  @override
  String get currencySymbol => 'Sembol';

  @override
  String get currencyDecimals => 'Ondalık basamak sayısı';

  @override
  String get exchangeRate => 'Kur';

  @override
  String rateHint(String code, String base) {
    return '1 $code = ? $base';
  }

  @override
  String rateDisplay(String code, String value, String base) {
    return '1 $code = $value $base';
  }

  @override
  String get invalidRate => 'Geçersiz kur';

  @override
  String rateUpdatedAt(String date) {
    return 'Kur güncellendi: $date';
  }

  @override
  String get rateNeverUpdated => 'Kur henüz girilmedi';

  @override
  String get updateRate => 'Kuru güncelle';

  @override
  String get baseBadge => 'Ana';

  @override
  String get setAsBase => 'Ana para birimi yap';

  @override
  String get baseChangeTitle => 'Ana para birimi değişsin mi?';

  @override
  String baseChangeWarning(String code) {
    return 'Tüm toplamlar ve istatistikler ana para birimiyle hesaplanır. Diğer para birimlerinin kurları $code karşılığı yeniden girilmelidir.';
  }

  @override
  String get baseChangeLocked =>
      'Kayıtlı fiş veya borç olduğu için ana para birimi kilitli.';

  @override
  String get cannotDisableBase => 'Ana para birimi pasife alınamaz.';

  @override
  String get saleFavorites => 'Favoriler';

  @override
  String get saleFavoritesHint =>
      'Yıldızlı ürünler ve en çok satanlar burada tek dokunuşluk düğmeler olarak görünür';

  @override
  String get saleSearchHint => 'Ürün adı veya kodu yazın';

  @override
  String get cartEmpty => 'Sepet boş';

  @override
  String get cartEmptyHint =>
      'Satmak için ürün adını yazın veya bir favoriye dokunun';

  @override
  String get noMatchingProducts => 'Eşleşen ürün yok';

  @override
  String codeNotFound(String code) {
    return '$code kodlu ürün yok';
  }

  @override
  String get invoiceCurrency => 'Fiş para birimi';

  @override
  String get subtotalLabel => 'Ara toplam';

  @override
  String get discountLabel => 'İndirim';

  @override
  String get totalLabel => 'Toplam';

  @override
  String itemsCount(int count) {
    return 'Kalem: $count';
  }

  @override
  String get quantityLabel => 'Miktar';

  @override
  String get unitPriceLabel => 'Birim fiyat';

  @override
  String get unitPriceThisSaleOnly =>
      'Yalnızca bu satış için — ürünün kayıtlı fiyatı değişmez';

  @override
  String get lineTotalLabel => 'Satır toplamı';

  @override
  String get addToCart => 'Ekle';

  @override
  String get updateLine => 'Güncelle';

  @override
  String get clearCartTitle => 'Sepet boşaltılsın mı?';

  @override
  String get clearCartMessage => 'Bu satıştaki tüm kalemler kaldırılacak.';

  @override
  String get clearCart => 'Sepeti boşalt';

  @override
  String get removeLine => 'Kaldır';

  @override
  String get invalidQuantity => 'Geçersiz miktar';

  @override
  String get quantityMustBePositive => 'Miktar sıfırdan büyük olmalı';

  @override
  String get discountTitle => 'Fiş indirimi';

  @override
  String get discountTypeAmount => 'Tutar';

  @override
  String get discountTypePercent => 'Yüzde';

  @override
  String get discountNone => 'İndirim yok';

  @override
  String get invalidDiscount => 'Geçersiz indirim';

  @override
  String get discountCappedNote => 'İndirim ara toplamı aşamaz.';

  @override
  String get quickItemTitle => 'Hızlı kalem';

  @override
  String get quickItemHint => 'Ürünlere kaydedilmeden bir kez satılır';

  @override
  String get quickItemName => 'Kalem adı';

  @override
  String get saveAsProduct => 'Ürünlere de kaydet';

  @override
  String get unitOptional => 'Birim (isteğe bağlı)';

  @override
  String get unitNone => 'Birimsiz';

  @override
  String get ratesTitle => 'Kurlar';

  @override
  String rateNeeded(String code) {
    return 'Bu satışı kaydetmeden önce $code kurunu girin';
  }

  @override
  String get secondaryTotalTitle => 'İkinci para biriminde toplam';

  @override
  String get secondaryTotalNone => 'Yok';

  @override
  String get done => 'Bitti';

  @override
  String addNewItem(String name) {
    return '«$name» ekle';
  }

  @override
  String get newItemDontSave => 'Ürünlere kaydetme';

  @override
  String get newItemMore => 'Daha fazla';

  @override
  String get newItemLess => 'Daha az';

  @override
  String get unitPriceUpdatesProduct =>
      'Değiştirilen fiyat, fiş kaydedilince ürüne de kaydedilir';

  @override
  String get cartNewProduct => 'Yeni ürün';

  @override
  String get cartPriceWillUpdate => 'Yeni fiyat kaydedilecek';

  @override
  String get sectionSelling => 'Satış';

  @override
  String get settingSaveNewItems => 'Yeni kalemleri ürünlere kaydet';

  @override
  String get settingSaveNewItemsHint =>
      'Satış sırasında yazılan kalem, fişi kaydedilince ürünlere eklenir';

  @override
  String get settingUpdatePrices => 'Ürün fiyatını satıştan güncelle';

  @override
  String get settingUpdatePricesHint =>
      'Satışta değiştirilen fiyat, ürünün kayıtlı fiyatı olur';

  @override
  String get settingAutoFavorites => 'Otomatik favoriler';

  @override
  String get settingAutoFavoritesHint =>
      'Favori çubuğu, yıldızlı ürünlerden sonra son 30 günün en çok satanlarını gösterir';

  @override
  String get invoiceSavedTitle => 'Fiş kaydedildi';

  @override
  String invoiceNoLabel(String no) {
    return 'Fiş no $no';
  }

  @override
  String get printInvoice => 'Yazdır';

  @override
  String get sharePdf => 'PDF olarak paylaş';

  @override
  String get newSale => 'Yeni satış';

  @override
  String get backToHome => 'Ana sayfaya dön';

  @override
  String get setupPrinterQuestion => 'Fiş yazıcınız var mı?';

  @override
  String get setupPrinterYes => 'Evet, fişleri yazdırıyorum';

  @override
  String get setupPrinterNo => 'Hayır, paylaşıyorum (resim / WhatsApp)';

  @override
  String get invoiceSettingsTitle => 'Fiş ve yazdırma';

  @override
  String get previewTitle => 'Önizleme';

  @override
  String get sectionOutput => 'Satış kaydedildikten sonra';

  @override
  String get outputModePrint => 'Yazdır';

  @override
  String get outputModeShare => 'Paylaş';

  @override
  String get outputModeBoth => 'Yazdır + Paylaş';

  @override
  String get outputModeHint =>
      'Satış kaydedildikten sonraki ana düğmeyi belirler. Diğer işlemler menüde kalır.';

  @override
  String get sectionPrinter => 'Bluetooth yazıcı';

  @override
  String get printerNone => 'Yazıcı seçilmedi';

  @override
  String get choosePrinter => 'Yazıcı seç';

  @override
  String get forgetPrinter => 'Bu yazıcıyı unut';

  @override
  String get pairedDevicesTitle => 'Eşleştirilmiş cihazlar';

  @override
  String get noPairedDevices =>
      'Eşleştirilmiş cihaz yok. Önce yazıcıyı telefonun Bluetooth ayarlarından eşleştirin (PIN genellikle 0000 veya 1234), sonra buraya dönün.';

  @override
  String get openBluetoothSettings => 'Bluetooth ayarları';

  @override
  String get openAppSettings => 'Uygulama ayarları';

  @override
  String get refresh => 'Yenile';

  @override
  String get testPrint => 'Test baskısı';

  @override
  String get feedLinesLabel => 'Yazdırma sonrası boş satır';

  @override
  String get cutPaperLabel => 'Yazdırdıktan sonra kâğıdı kes';

  @override
  String get cutPaperHint => 'Yalnızca kesicili yazıcılar için';

  @override
  String get sectionPaper => 'Kâğıt';

  @override
  String get paperWidthLabel => 'Kâğıt genişliği';

  @override
  String paperWidthPreset(String mm) {
    return '$mm mm';
  }

  @override
  String get paperCustom => 'Özel';

  @override
  String get paperWidthMmLabel => 'Kâğıt genişliği (mm)';

  @override
  String get printerDpiLabel => 'Yazıcı çözünürlüğü (DPI)';

  @override
  String get sideMarginLabel => 'Yan boşluk (mm)';

  @override
  String printableWidthInfo(String dots, String mm) {
    return 'Baskı genişliği: $dots nokta ($mm mm)';
  }

  @override
  String get advancedSection => 'Gelişmiş';

  @override
  String get printableDotsOverrideLabel => 'Baskı genişliği (nokta)';

  @override
  String get printableDotsOverrideHint =>
      'Boş bırakırsanız kâğıt genişliği, yan boşluk ve DPI\'ya göre hesaplanır';

  @override
  String get invalidNumber => 'Geçersiz sayı';

  @override
  String get sectionShop => 'Dükkân bilgileri';

  @override
  String get shopNameLabel => 'Dükkân adı';

  @override
  String get logoLabel => 'Logo';

  @override
  String get logoHint =>
      'Beyaz zemin üzerinde sade, koyu bir logo en iyi basılır';

  @override
  String get pickLogo => 'Resim seç';

  @override
  String get removeLogo => 'Kaldır';

  @override
  String get logoError => 'Bu resim okunamadı';

  @override
  String get headerTextLabel => 'Üst yazı';

  @override
  String get footerTextLabel => 'Alt yazı';

  @override
  String get sectionContent => 'Fiş içeriği';

  @override
  String get invoiceLanguageLabel => 'Fiş dili';

  @override
  String get baseFontSizeLabel => 'Yazı boyutu';

  @override
  String get showItemCodeLabel => 'Ürün kodu';

  @override
  String get showUnitLabel => 'Birim';

  @override
  String get showUnitPriceLabel => 'Birim fiyat';

  @override
  String get showDateTimeLabel => 'Tarih ve saat';

  @override
  String get showInvoiceNumberLabel => 'Fiş no';

  @override
  String get showCustomerNameLabel => 'Müşteri adı';

  @override
  String get showCustomerPhoneLabel => 'Müşteri telefonu';

  @override
  String get showAccountNumberLabel => 'Hesap / kart no';

  @override
  String get maskAccountLabel => 'Son 4 hane dışında gizle';

  @override
  String get sectionCurrency => 'Fişteki para birimleri';

  @override
  String get currencyDisplayLabel => 'Para birimi gösterimi';

  @override
  String get currencyDisplaySymbol => 'Sembol';

  @override
  String get currencyDisplayCode => 'Kod';

  @override
  String get extraCurrenciesLabel => 'Toplamı şu para biriminde de göster';

  @override
  String get extraCurrenciesHint =>
      'En fazla 2 para birimi. Kullanılan kur toplamın altına yazdırılır.';

  @override
  String get extraCurrenciesNone =>
      'Bunu kullanmak için başka bir para biriminin kurunu girin.';

  @override
  String get sectionSharing => 'Paylaşım';

  @override
  String get shareWidthLabel => 'Paylaşılan resmin genişliği';

  @override
  String get shareWidthSameAsPaper => 'Kâğıtla aynı';

  @override
  String get shareWidthMmLabel => 'Paylaşım genişliği (mm)';

  @override
  String get defaultCountryCodeLabel => 'Varsayılan ülke kodu';

  @override
  String defaultCountryCodeHint(String code) {
    return 'WhatsApp ile gönderim için: 09… diye yazılan numara +$code 9… numarasına gönderilir';
  }

  @override
  String get invoiceCustomerLabel => 'Müşteri';

  @override
  String get invoicePhoneLabel => 'Telefon';

  @override
  String get invoiceAccountLabel => 'Hesap no';

  @override
  String get sampleItemSugar => 'Şeker';

  @override
  String get sampleItemTea => 'Çay';

  @override
  String get sampleItemPackage => 'İnternet paketi 100 GB';

  @override
  String get sampleUnitKg => 'kg';

  @override
  String get sampleUnitBox => 'kutu';

  @override
  String get sampleCustomerName => 'Ahmet';

  @override
  String get shareInvoice => 'Paylaş';

  @override
  String get shareAsImage => 'Resim olarak paylaş';

  @override
  String get sendOnWhatsApp => 'WhatsApp ile gönder';

  @override
  String get saveImageToPhone => 'Resmi telefona kaydet';

  @override
  String get savePdfToPhone => 'PDF\'yi telefona kaydet';

  @override
  String get moreActions => 'Daha fazla';

  @override
  String get printSent => 'Yazıcıya gönderildi';

  @override
  String savedToPhone(String path) {
    return 'Kaydedildi: $path';
  }

  @override
  String get whatsAppNotInstalled =>
      'WhatsApp yüklü değil — bunun yerine paylaşım menüsü açılıyor';

  @override
  String get whatsAppUnsupported =>
      'Sohbet doğrudan açılamadı — bunun yerine paylaşım menüsü açılıyor';

  @override
  String get whatsAppChooseTitle => 'Şununla gönder';

  @override
  String get whatsAppRegular => 'WhatsApp';

  @override
  String get whatsAppBusiness => 'WhatsApp Business';

  @override
  String get whatsAppPhoneTitle => 'WhatsApp numarası';

  @override
  String get whatsAppPhoneHint => 'örn. 0944 123 456';

  @override
  String get invalidPhone => 'Geçersiz telefon numarası';

  @override
  String get send => 'Gönder';

  @override
  String get errorNoPrinter =>
      'Yazıcı seçilmedi. Ayarlar → Fiş ve yazdırma bölümünden seçin.';

  @override
  String get errorBluetoothUnsupported => 'Bu cihazda Bluetooth yok.';

  @override
  String get errorBluetoothOff => 'Bluetooth kapalı. Açıp tekrar deneyin.';

  @override
  String get errorBluetoothPermission =>
      'Souqi\'nin Bluetooth kullanma izni yok. Uygulama ayarlarından \"Yakındaki cihazlar\" iznini verin.';

  @override
  String errorPrinterUnreachable(String name) {
    return '$name yazıcısına ulaşılamıyor. Başka bir telefon ondan yazdırıyor olabilir — biraz bekleyip tekrar deneyin. Değilse yazıcının açık, yakında ve eşleştirilmiş olduğunu kontrol edin.';
  }

  @override
  String get errorPrinterWrite =>
      'Yazdırma sırasında yazıcı bağlantısı koptu. Tekrar deneyin.';

  @override
  String get errorStoragePermission =>
      'Souqi\'nin dosya kaydetme izni yok. Uygulama ayarlarından depolama iznini verin.';

  @override
  String errorOutputUnknown(String detail) {
    return 'Bir sorun oluştu: $detail';
  }

  @override
  String get storageTitle => 'Depolama';

  @override
  String get storageInvoiceCount => 'Kayıtlı fişler';

  @override
  String get storageDatabaseSize => 'Veritabanı boyutu';

  @override
  String get optimizingStorage => 'İyileştiriliyor…';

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
  String get archiveSearchProductHint => 'Satılan ürün';

  @override
  String get archiveSearchCustomerHint => 'Müşteri, telefon veya kart no';

  @override
  String get archiveInvoiceNoHint => 'Fiş no';

  @override
  String get archiveFilters => 'Filtreler';

  @override
  String get archiveClearFilters => 'Filtreleri temizle';

  @override
  String get periodAll => 'Tümü';

  @override
  String get periodToday => 'Bugün';

  @override
  String get periodYesterday => 'Dün';

  @override
  String get periodThisWeek => 'Bu hafta';

  @override
  String get periodThisMonth => 'Bu ay';

  @override
  String get periodCustom => 'Özel';

  @override
  String periodRangeLabel(String from, String to) {
    return '$from — $to';
  }

  @override
  String get archiveNoInvoices => 'Henüz fiş yok';

  @override
  String get archiveNoMatches => 'Bu filtrelere uyan fiş yok';

  @override
  String archiveItemsLabel(String count) {
    return 'Kalem: $count';
  }

  @override
  String archiveMatchCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return '$_temp0 · $total';
  }

  @override
  String get archiveDeleteRange => 'Bu fişleri sil';

  @override
  String get archiveDeleteRangeTitle => 'Fişler silinsin mi?';

  @override
  String archiveDeleteRangeMessage(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return 'Toplamı $total olan $_temp0 silinecek. Ürünler, fiş numaralandırması ve satılan kart kodları korunur.';
  }

  @override
  String get archiveDeleteWholeArchive =>
      'Tarih aralığı seçilmedi; bu işlem arşivdeki TÜM fişleri siler.';

  @override
  String get archiveDeleteRangeEmpty => 'Bu aralıkta fiş yok.';

  @override
  String archiveDeletedMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiş silindi',
      one: '1 fiş silindi',
    );
    return '$_temp0';
  }

  @override
  String get deleteInvoiceTitle => 'Fiş silinsin mi?';

  @override
  String deleteInvoiceMessage(String number) {
    return '$number numaralı fiş silinecek. Ürünler ve satılan kart kodları korunur; numara bir daha kullanılmaz.';
  }

  @override
  String invoiceDeletedMessage(String number) {
    return '$number numaralı fiş silindi';
  }

  @override
  String get invoiceNotFound => 'Bu fiş artık arşivde yok.';

  @override
  String get invoiceCopyMark => 'KOPYA';

  @override
  String get invoiceCopyNotice =>
      'Buradan yazdırılan veya paylaşılan her şey kopya olarak işaretlenir.';

  @override
  String get sectionArchive => 'Arşiv';

  @override
  String get settingAutoDelete => 'Eski fişleri otomatik sil';

  @override
  String get settingAutoDeleteHint =>
      'Bundan eski fişler her günün ilk açılışında silinir. Ürünler, fiş numaralandırması ve satılan kart kodları korunur.';

  @override
  String get retentionOff => 'Kapalı';

  @override
  String retentionDays(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days gün sonra',
      one: '1 gün sonra',
    );
    return '$_temp0';
  }

  @override
  String get retentionCustom => 'Özel…';

  @override
  String get retentionCustomTitle => 'Kaç günden eski fişler silinsin?';

  @override
  String get retentionCustomHint => 'Gün';

  @override
  String retentionNotice(int nCount, int nDays, String count, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days günden',
      one: '1 günden',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return '$_temp0 eski $_temp1 silindi';
  }

  @override
  String statsBaseCurrencyNote(String code) {
    return 'Tüm tutarlar $code cinsinden, her fişle kaydedilen kur üzerinden.';
  }

  @override
  String get statsTotalSales => 'Toplam satış';

  @override
  String get statsInvoiceCount => 'Fiş sayısı';

  @override
  String get statsAverageInvoice => 'Ortalama fiş';

  @override
  String get statsTotalDiscounts => 'İndirimler';

  @override
  String statsPreviousValue(String value) {
    return 'Önceki dönem: $value';
  }

  @override
  String statsTrendUp(String percent) {
    return '%$percent artış';
  }

  @override
  String statsTrendDown(String percent) {
    return '%$percent düşüş';
  }

  @override
  String get statsTrendFlat => 'Değişmedi';

  @override
  String get statsTrendNew => 'Yeni — önceki dönemde yoktu';

  @override
  String get statsTrendGone => 'Bu dönemde yok';

  @override
  String get statsTopBySales => 'Satış sayısına göre ilk 10';

  @override
  String get statsTopByAmount => 'Tutara göre ilk 10';

  @override
  String statsSalesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count satış',
      one: '1 satış',
    );
    return '$_temp0';
  }

  @override
  String get statsUnsavedItemBadge => 'kayıtlı ürün değil';

  @override
  String get statsNoData => 'Bu dönemde satış yok';

  @override
  String get statsByCurrency => 'Fiş para birimine göre satışlar';

  @override
  String get statsShowByCurrency => 'Fiş para birimine göre ayır';

  @override
  String get debugTools => 'Geliştirici araçları (hata ayıklama sürümü)';

  @override
  String get debugSeedInvoices => 'Test fişleri oluştur';

  @override
  String get debugSeedTitle => 'Kaç fiş?';

  @override
  String get debugSeedHint => 'Performans testi için son 365 güne yayılır';

  @override
  String debugSeedDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test fişi oluşturuldu',
      one: '1 test fişi oluşturuldu',
    );
    return '$_temp0';
  }

  @override
  String get archiveCounting => 'Sayılıyor…';

  @override
  String get archiveDeletingTitle => 'Fişler siliniyor';

  @override
  String get archiveDeletingHint => 'Bitene kadar uygulamayı açık tutun.';

  @override
  String progressCount(String done, String total) {
    return '$done / $total';
  }

  @override
  String archiveDeletePartial(int n, String deleted, String remaining) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$deleted fiş',
      one: '1 fiş',
    );
    return '$_temp0 silindi, $remaining fiş duruyor. Tekrar deneyin.';
  }

  @override
  String archiveDeleteFailed(String detail) {
    return 'Temizlik durdu: $detail';
  }

  @override
  String get housekeepingBusy => 'Başka bir temizlik hâlâ sürüyor.';

  @override
  String get debugSeedingTitle => 'Test fişleri oluşturuluyor';

  @override
  String get archiveDeleteNeedsNoSearch =>
      'Dönem silmek için aramayı temizleyin';

  @override
  String get navCustomers => 'Müşteriler';

  @override
  String get navDue => 'Yenilemesi gelenler';

  @override
  String get customerName => 'Ad';

  @override
  String get customerPhone => 'Telefon (isteğe bağlı)';

  @override
  String get notesLabel => 'Notlar';

  @override
  String get addCustomer => 'Müşteri ekle';

  @override
  String get editCustomer => 'Müşteriyi düzenle';

  @override
  String get newCustomer => 'Yeni müşteri';

  @override
  String get searchCustomersHint => 'Ad veya telefonla ara';

  @override
  String get noCustomers => 'Henüz müşteri yok';

  @override
  String get deactivate => 'Pasife al';

  @override
  String get reactivate => 'Aktife al';

  @override
  String get deactivateCustomerTitle => 'Müşteri pasife alınsın mı?';

  @override
  String deactivateCustomerMessage(String name) {
    return '\"$name\" artık aramada ve yenileme listesinde görünmeyecek. Fişleri ve hesapları saklanır; istediğiniz zaman yeniden aktife alabilirsiniz.';
  }

  @override
  String get customerNotFound => 'Bu müşteri artık yok';

  @override
  String get callCustomer => 'Telefon et';

  @override
  String get whatsAppCustomer => 'WhatsApp';

  @override
  String get cannotDial => 'Telefon uygulaması açılamadı';

  @override
  String get whatsAppChatNotInstalled => 'Bu telefonda WhatsApp yüklü değil';

  @override
  String get whatsAppChatFailed => 'WhatsApp sohbeti açılamadı';

  @override
  String get accountsTitle => 'Kartlar ve hesaplar';

  @override
  String get addAccount => 'Kart / hesap ekle';

  @override
  String get editAccount => 'Kartı / hesabı düzenle';

  @override
  String get noAccounts => 'Henüz kart veya hesap yok';

  @override
  String accountsCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString kart / hesap',
      one: '1 kart / hesap',
      zero: 'Kart yok',
    );
    return '$_temp0';
  }

  @override
  String get accountNumberLabel => 'Kart / hesap no';

  @override
  String get accountLabelLabel => 'Tür (örn. internet kartı, ADSL hattı)';

  @override
  String get accountProviderLabel => 'Sağlayıcı';

  @override
  String get accountPackageLabel => 'Varsayılan paket';

  @override
  String get accountNoPackage => 'Yok';

  @override
  String get accountRenewalDaysLabel => 'Yenileme süresi (gün)';

  @override
  String get accountRenewalDaysHint =>
      'Örn. 30. Düzenli yenileme yoksa boş bırakın.';

  @override
  String get accountLastRenewalLabel => 'Son yenileme';

  @override
  String get accountNextDueLabel => 'Sonraki yenileme tarihi';

  @override
  String get accountNextDueHint =>
      'Son yenileme + süre. Elle de ayarlayabilirsiniz.';

  @override
  String get accountNotSet => 'Belirlenmedi';

  @override
  String get clearDate => 'Temizle';

  @override
  String get accountDuplicateTitle => 'Numara zaten kayıtlı';

  @override
  String accountDuplicateMessage(String number, String customer) {
    return '$number aynı sağlayıcıda şu müşteriye kayıtlı: $customer. Yine de kaydedilsin mi?';
  }

  @override
  String get saveAnyway => 'Yine de kaydet';

  @override
  String get firstAccountSection => 'İlk kart / hesap (isteğe bağlı)';

  @override
  String get historyTitle => 'Alışverişler ve yenilemeler';

  @override
  String get noHistory => 'Henüz fiş yok';

  @override
  String get showMore => 'Daha fazla göster';

  @override
  String get customerInvoiceCount => 'Fişler';

  @override
  String get customerTotalSpent => 'Toplam';

  @override
  String get customerLastPurchase => 'Son alışveriş';

  @override
  String historyMoreItems(String count) {
    return '+$count daha';
  }

  @override
  String get quickSearchHint => 'Müşteri, telefon veya kart no';

  @override
  String quickSearchEmpty(String query) {
    return '\"$query\" ile eşleşen müşteri veya kart yok';
  }

  @override
  String get quickSearchPrompt =>
      'Ad, telefon numarası veya kart / hesap no yazın';

  @override
  String get renew => 'Yenile';

  @override
  String packageLabel(String name) {
    return 'Paket: $name';
  }

  @override
  String lastRenewalLabel(String date) {
    return 'Son yenileme: $date';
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
      other: '$daysString gün gecikti',
      one: '1 gün gecikti',
    );
    return '$_temp0';
  }

  @override
  String get dueToday => 'Bugün doluyor';

  @override
  String dueInDays(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$daysString gün sonra doluyor',
      one: 'Yarın doluyor',
    );
    return '$_temp0';
  }

  @override
  String get dueOk => 'Geçerli';

  @override
  String get dueNoDate => 'Yenileme tarihi yok';

  @override
  String dueSectionOverdue(String count) {
    return 'Gecikmiş ($count)';
  }

  @override
  String dueSectionToday(String count) {
    return 'Bugün doluyor ($count)';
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
      other: '$daysString gün içinde doluyor ($count)',
      one: 'Yarın doluyor ($count)',
    );
    return '$_temp0';
  }

  @override
  String get dueEmpty => 'Yenilemesi gelen yok';

  @override
  String dueSeeAll(String count) {
    return 'Tümünü gör ($count)';
  }

  @override
  String get sendReminder => 'WhatsApp ile hatırlat';

  @override
  String get sectionCustomers => 'Müşteriler ve yenilemeler';

  @override
  String get settingDueSoonDays => 'Yenileme uyarı süresi';

  @override
  String get settingDueSoonDaysHint =>
      'Bu kadar gün içinde dolacak hesaplar \"Yenilemesi gelenler\" altında listelenir';

  @override
  String daysCount(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$daysString gün',
      one: '1 gün',
    );
    return '$_temp0';
  }

  @override
  String get settingReminderText => 'Yenileme hatırlatma mesajı';

  @override
  String get settingReminderTextHint =>
      'Yenileme listesinden müşterinin WhatsApp sohbetinde açılır. Göndermeden önce orada düzenleyebilirsiniz.';

  @override
  String get reminderDialogTitle => 'Hatırlatma mesajı';

  @override
  String reminderPlaceholdersHint(String placeholders) {
    return 'Şunlar her müşteriye göre doldurulur: $placeholders';
  }

  @override
  String get reminderResetDefault => 'Varsayılanı kullan';

  @override
  String reminderDefaultText(String name, String account, String date) {
    return 'Merhaba $name, aboneliğinizin ($account) yenileme tarihi $date; hatırlatmak istedik.';
  }

  @override
  String get saleCustomerChip => 'Müşteri';

  @override
  String get saleCustomerRemove => 'Müşteriyi kaldır';

  @override
  String accountRequiredMessage(String name) {
    return '\"$name\" bir müşterinin kartına veya hesabına bağlanmalı';
  }

  @override
  String get chooseAccount => 'Hesap seç';

  @override
  String get customerPickerTitle => 'Müşteri seç';

  @override
  String newCustomerNamed(String text) {
    return 'Yeni müşteri \"$text\"';
  }

  @override
  String newCustomerWithPhone(String text) {
    return 'Yeni müşteri (telefon: $text)';
  }

  @override
  String newCustomerWithAccount(String text) {
    return 'Yeni müşteri (kart no: $text)';
  }

  @override
  String packageChangedNotice(String name) {
    return 'Bu yenilemede \"$name\" satıldı; bu, hesabın varsayılan paketi değil.';
  }

  @override
  String get makeDefaultPackage => 'Bu hesabın varsayılan paketi yap';

  @override
  String get defaultPackageUpdated => 'Varsayılan paket güncellendi';

  @override
  String get renewNewSaleTitle => 'Yeni satış başlatılsın mı?';

  @override
  String get renewNewSaleMessage =>
      'Mevcut satışta kalemler var. Yenilemeye başlarsanız kaldırılırlar.';

  @override
  String get renewNoPackage =>
      'Bu hesabın varsayılan paketi yok. Satılacak ürünü ekleyin.';

  @override
  String get statsRenewals => 'Yenilemeler';

  @override
  String get statsTopPackages => 'En çok satan paketler';

  @override
  String get statsTopCustomers => 'Müşteriye göre satışlar';

  @override
  String statsInvoicesCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return '$_temp0';
  }

  @override
  String get debugSeedCustomers => 'Test müşterileri oluştur';

  @override
  String get debugSeedCustomersHint =>
      'Her birinde 2 kart / hesap; hızlı aramayı ve yenileme listesini test etmek için';

  @override
  String debugSeedCustomersDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test müşterisi oluşturuldu',
      one: '1 test müşterisi oluşturuldu',
    );
    return '$_temp0';
  }

  @override
  String get debugSeedingCustomersTitle => 'Test müşterileri oluşturuluyor';

  @override
  String get sectionSecurity => 'Güvenlik';

  @override
  String get pinLockTitle => 'PIN kilidi';

  @override
  String get pinNotSet => 'PIN belirlenmedi';

  @override
  String get pinIsSet => 'PIN belirlendi';

  @override
  String get pinSetTitle => 'PIN belirleyin';

  @override
  String get pinChangeTitle => 'Yeni PIN';

  @override
  String get pinSetIntro =>
      'PIN, kart kodlarını ve diğer hassas işlemleri korur. 4-6 hane kullanın.';

  @override
  String get pinNeededIntro =>
      'Burada PIN gerekiyor ama henüz belirlenmedi. Şimdi belirleyin: 4-6 hane.';

  @override
  String get pinNewLabel => 'PIN';

  @override
  String get pinConfirmLabel => 'PIN\'i tekrarlayın';

  @override
  String get pinInvalid => 'PIN 4-6 haneli olmalı';

  @override
  String get pinMismatch => 'İki PIN aynı değil';

  @override
  String get pinEnterTitle => 'PIN\'i girin';

  @override
  String get pinLabel => 'PIN';

  @override
  String pinWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deneme hakkı kaldı',
      one: '1 deneme hakkı kaldı',
      zero: 'Deneme hakkı kalmadı',
    );
    return 'Yanlış PIN. $_temp0';
  }

  @override
  String pinLocked(String time) {
    return 'Çok fazla yanlış deneme. $time sonra tekrar deneyin.';
  }

  @override
  String get pinConfirmAction => 'Devam';

  @override
  String get pinForgetWarning =>
      'Ardından bir kurtarma kodu alacaksınız: PIN unutulursa içeri girmenin tek yolu budur.';

  @override
  String get pinChangeAction => 'PIN\'i değiştir';

  @override
  String get pinRemoveAction => 'PIN\'i kaldır';

  @override
  String get pinRemoveTitle => 'PIN kaldırılsın mı?';

  @override
  String get pinRemoveMessage =>
      'PIN olmadan, bu telefonu eline alan herkes yeni bir PIN belirleyip kart kodlarını gösterebilir veya yeniden yazdırabilir.';

  @override
  String get pinSaved => 'PIN kaydedildi';

  @override
  String get pinRemoved => 'PIN kaldırıldı';

  @override
  String get pinReasonReprint =>
      'Bu fişte kart kodları var. Yeniden yazdırmak veya paylaşmak için PIN gerekir ve fiş kopya olarak işaretlenir.';

  @override
  String get pinReasonCodes => 'Kart kodları PIN ile korunur.';

  @override
  String get auditLogTitle => 'Etkinlik günlüğü';

  @override
  String get auditLogHint => 'Kim, neyi, ne zaman, hangi cihazda yaptı';

  @override
  String get auditEmpty => 'Bu dönemde kayıt yok';

  @override
  String get loadMore => 'Daha fazla göster';

  @override
  String get auditCodeImport => 'Kodlar yüklendi';

  @override
  String get auditCodeReveal => 'Kod ekranda gösterildi';

  @override
  String get auditCodeLookup => 'Kodla arama';

  @override
  String get auditCodeVoid => 'Kod iptal edildi';

  @override
  String get auditCodeRestore => 'Kod stoğa geri alındı';

  @override
  String get auditCodeExport => 'Kodlar dışa aktarıldı';

  @override
  String get auditCodeExpiryChange => 'Son kullanma tarihi değiştirildi';

  @override
  String get auditBatchDelete => 'Parti silindi';

  @override
  String get auditInvoiceReprint => 'Kodlu fiş yeniden yazdırıldı';

  @override
  String get auditPinSet => 'PIN belirlendi';

  @override
  String get auditPinChange => 'PIN değiştirildi';

  @override
  String get auditPinRemove => 'PIN kaldırıldı';

  @override
  String auditDetailFound(String count) {
    return '$count bulundu';
  }

  @override
  String auditDetailReason(String reason) {
    return 'Neden: $reason';
  }

  @override
  String cardsCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kart',
      one: '1 kart',
    );
    return '$_temp0';
  }

  @override
  String serialLabel(String serial) {
    return 'Seri no $serial';
  }

  @override
  String get navCardStock => 'Kart stoğu';

  @override
  String get stockAvailable => 'Mevcut';

  @override
  String get stockSold => 'Satılan';

  @override
  String get stockVoid => 'İptal';

  @override
  String get stockExpired => 'Süresi dolan';

  @override
  String stockCount(String count) {
    return 'Stokta: $count';
  }

  @override
  String get stockOut => 'Stok tükendi';

  @override
  String stockLowWarning(String name, String count) {
    return '$name: yalnızca $count kaldı';
  }

  @override
  String stockOutWarning(String name) {
    return '$name: stok tükendi';
  }

  @override
  String get cardStockEmpty =>
      'Henüz kod stoğundan satılan ürün yok. Bir kart / hizmet ürününü açıp \"Kod stoğundan satılır\" seçeneğini açın.';

  @override
  String get cardStockLookup => 'Koduyla kart bul';

  @override
  String get expiredCodesTitle => 'Süresi dolan kodlar';

  @override
  String expiredCodesNotice(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          'Süresi dolan $count kod satılmıyor. Bunlarla ne yapılacağına karar verin.',
      one:
          'Süresi dolan 1 kod satılmıyor. Bununla ne yapılacağına karar verin.',
    );
    return '$_temp0';
  }

  @override
  String get expiredEmpty => 'Süresi dolan kod yok';

  @override
  String get batchesTitle => 'Partiler';

  @override
  String get batchAdd => 'Kod yükle';

  @override
  String get batchEmpty => 'Henüz kod yüklenmedi';

  @override
  String batchCostEach(String amount) {
    return 'Kart başı maliyet $amount';
  }

  @override
  String batchExpires(String date) {
    return 'Son kullanma: $date';
  }

  @override
  String get batchDelete => 'Partiyi sil';

  @override
  String get batchDeleteTitle => 'Bu parti silinsin mi?';

  @override
  String batchDeleteMessage(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Satılmamış $count kodu kalıcı olarak silinecek.',
    );
    return '$_temp0';
  }

  @override
  String get batchDeleteBlocked => 'Bu partide satılmış kodlar var, silinemez.';

  @override
  String batchDeleted(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kod silindi',
      one: '1 kod silindi',
    );
    return '$_temp0';
  }

  @override
  String get batchShowCodes => 'Kodları göster';

  @override
  String get batchChangeExpiry => 'Son kullanma tarihini değiştir';

  @override
  String get expiryChanged => 'Son kullanma tarihi değiştirildi';

  @override
  String get exportCodes => 'Satılmamış kodları dışa aktar';

  @override
  String get exportWarning =>
      'Dosyada kodlar açık hâlde durur. Dosyayı ele geçiren herkes kartları kullanabilir.';

  @override
  String get exportShare => 'Dosyayı paylaş';

  @override
  String get exportSave => 'Telefona kaydet';

  @override
  String exportDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kod dışa aktarıldı',
      one: '1 kod dışa aktarıldı',
    );
    return '$_temp0';
  }

  @override
  String get exportNothing => 'Dışa aktarılacak satılmamış kod yok';

  @override
  String get addBatchTitle => 'Kod yükle';

  @override
  String get loadMethodPaste => 'Yapıştır';

  @override
  String get loadMethodFile => 'Dosya';

  @override
  String get loadMethodScan => 'Tara';

  @override
  String get pasteLabel => 'Kodlar';

  @override
  String get pasteHint => 'Her satıra bir kart';

  @override
  String get pickFile => '.txt veya .csv dosyası seçin';

  @override
  String get fileReadFailed => 'Dosya okunamadı';

  @override
  String get columnsLabel => 'Her satırın içeriği';

  @override
  String get columnsCodeOnly => 'Kod';

  @override
  String get columnsSerialCode => 'Seri no, kod';

  @override
  String get columnsCodeSerial => 'Kod, seri no';

  @override
  String importToAdd(String count) {
    return '$count eklenecek';
  }

  @override
  String importAdded(String count) {
    return '$count eklendi';
  }

  @override
  String importDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mükerrer kod atlandı',
      one: '1 mükerrer kod atlandı',
    );
    return '$_temp0';
  }

  @override
  String importEmpty(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count boş satır',
      one: '1 boş satır',
    );
    return '$_temp0';
  }

  @override
  String importInvalid(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count satırda kod yok',
      one: '1 satırda kod yok',
    );
    return '$_temp0';
  }

  @override
  String get importHeaderSkipped => 'başlık satırı atlandı';

  @override
  String get batchExpiryLabel => 'Son kullanma tarihi (isteğe bağlı)';

  @override
  String get noExpiry => 'Süresiz';

  @override
  String batchCostLabel(String currency) {
    return 'Kart başı maliyet, $currency (isteğe bağlı)';
  }

  @override
  String get saveBatch => 'Partiyi kaydet';

  @override
  String get nothingToAdd => 'Eklenecek yeni bir şey yok';

  @override
  String get scanStart => 'Kartları kamerayla tara';

  @override
  String get scanTitle => 'Kart tara';

  @override
  String scanCount(String count) {
    return '$count tarandı';
  }

  @override
  String get scanDuplicate => 'Zaten tarandı';

  @override
  String get scanHint => 'Kamerayı karttaki QR koda veya barkoda tutun';

  @override
  String get scanCameraError =>
      'Kamera açılamadı. Telefon ayarlarından Souqi için kamera iznini verin.';

  @override
  String scannedCards(String count) {
    return 'Taranan kartlar: $count';
  }

  @override
  String get clearScanned => 'Temizle';

  @override
  String get codesTitle => 'Kart kodları';

  @override
  String get codesMaskedNote =>
      'Kodlar ekranda gizlenir. Yazdırırken ve paylaşırken tam görünür.';

  @override
  String get codeStatusAvailable => 'Stokta';

  @override
  String get codeStatusSold => 'Satıldı';

  @override
  String get codeStatusVoid => 'İptal';

  @override
  String get codeStatusExpired => 'Süresi doldu';

  @override
  String get codeReveal => 'Kodu göster';

  @override
  String get codeVoid => 'İptal et';

  @override
  String get codeReturn => 'Stoğa geri al';

  @override
  String get codeRevealedTitle => 'Kart kodu';

  @override
  String get codeUnreadable => 'Bu kod bu cihazda okunamıyor.';

  @override
  String get voidCodeTitle => 'Bu kod iptal edilsin mi?';

  @override
  String get voidCodeMessage =>
      'Kart ne satılmış ne de stokta sayılır. Bu, etkinlik günlüğüne yazılır.';

  @override
  String get returnCodeTitle => 'Bu kod stoğa geri alınsın mı?';

  @override
  String get returnCodeMessage =>
      'Kart yeniden satışa açılır. Bu, etkinlik günlüğüne yazılır.';

  @override
  String get reasonLabel => 'Neden';

  @override
  String get codeVoided => 'Kod iptal edildi';

  @override
  String get codeReturned => 'Kod stoğa geri alındı';

  @override
  String get voidExpiredAction => 'İptal et';

  @override
  String get voidExpiredTitle => 'Süresi dolan kodlar iptal edilsin mi?';

  @override
  String voidExpiredMessage(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kodu',
      one: '1 kodu',
    );
    return '\"$name\" ürününün süresi dolan $_temp0 iptal edilecek.';
  }

  @override
  String expiredVoided(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kod iptal edildi',
      one: '1 kod iptal edildi',
    );
    return '$_temp0';
  }

  @override
  String get batchCodesTitle => 'Partinin kodları';

  @override
  String get lookupTitle => 'Kart bul';

  @override
  String get lookupHint => 'Kodun tamamını yazın veya yapıştırın';

  @override
  String get lookupAction => 'Ara';

  @override
  String get lookupNotFound => 'Bu kodla kart yok';

  @override
  String lookupSoldOn(String date) {
    return 'Satış tarihi: $date';
  }

  @override
  String lookupCustomer(String name) {
    return 'Müşteri: $name';
  }

  @override
  String lookupAccount(String number) {
    return 'Hesap: $number';
  }

  @override
  String get lookupOpenInvoice => 'Fişi aç';

  @override
  String get lookupInvoiceDeleted => 'Fişin kendisi arşivden silinmiş';

  @override
  String codeStockOnly(String count) {
    return 'Stokta yalnızca $count var';
  }

  @override
  String codeStockShort(String name, String wanted, String available) {
    return '\"$name\": istenen $wanted, stokta $available';
  }

  @override
  String get codeStockUnreadable =>
      'Kart kodları bu cihazda okunamıyor; hiçbir şey satılmadı.';

  @override
  String codeStockWholeCards(String name) {
    return '\"$name\" yalnızca tam kart olarak satılır';
  }

  @override
  String get soldFromCodeStock => 'Kod stoğundan satılır';

  @override
  String get soldFromCodeStockHint =>
      'Her satış, yüklenen stoktan bir kart kodu alır ve fişe yazdırır';

  @override
  String get lowStockThresholdLabel => 'Stok bu sayıya düşünce uyar';

  @override
  String get lowStockThresholdHint => 'Boş = uyarı yok';

  @override
  String get manageStock => 'Bu ürünün kart stoğu';

  @override
  String get sectionCardCodes => 'Kart kodları';

  @override
  String get printCodeQrLabel => 'Her kart kodunun QR kodunu yazdır';

  @override
  String get codesSeparateSlipsLabel => 'Her kartı ayrı kâğıda yazdır';

  @override
  String get codesSeparateSlipsHint =>
      'Yazıcı her kartın ardından kâğıdı ilerletir (ve keser). Paylaşılan resim veya PDF her zaman hepsini içerir.';

  @override
  String get invoiceSerialLabel => 'Seri no';

  @override
  String invoiceExpiryLabel(String date) {
    return 'Son kullanma: $date';
  }

  @override
  String get invoiceCodeUnreadable => 'Kod bu cihazda okunamıyor';

  @override
  String get statsCardsSold => 'Satılan kartlar';

  @override
  String statsCardsProfit(String amount) {
    return 'Kâr $amount';
  }

  @override
  String statsCardsProfitPartial(String amount, String count) {
    return 'Kâr $amount (maliyeti bilinen $count kartta)';
  }

  @override
  String get debugSeedCards => 'Test kart kodları oluştur';

  @override
  String get debugSeedCardsHint =>
      'Uydurma kodlu iki kart ürünü, bir partisi son kullanmaya yakın; kart satışını denemek için';

  @override
  String debugSeedCardsDone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count test kodu oluşturuldu',
      one: '1 test kodu oluşturuldu',
    );
    return '$_temp0';
  }

  @override
  String get batchSaveFailed => 'Parti kaydedilemedi. Hiçbir şey eklenmedi.';

  @override
  String get importPreviewTitle => 'Önizleme (ilk 5)';

  @override
  String get recoveryCodeTitle => 'Kurtarma kodu';

  @override
  String get recoveryCodeIntro =>
      'PIN unutulursa yenisini seçmenin tek yolu bu koddur. Yalnızca bir kez, şimdi gösterilir. Yazdırın veya kaydedin ve bu telefondan ayrı bir yerde saklayın.';

  @override
  String get recoveryCodeSaved => 'Kaydettim';

  @override
  String get recoveryPrint => 'Yazdır';

  @override
  String get recoveryShare => 'Paylaş';

  @override
  String get recoverySlipTitle => 'PIN kurtarma kodu';

  @override
  String get recoverySlipHint =>
      'Bunu güvenli bir yerde saklayın. Bu kodla PIN sıfırlanabilir.';

  @override
  String get pinForgot => 'PIN\'i unuttunuz mu?';

  @override
  String get recoveryEnterTitle => 'PIN\'i sıfırla';

  @override
  String get recoveryEnterIntro =>
      'PIN seçilirken size verilen kurtarma kodunu girin.';

  @override
  String get recoveryEnterIntroSigned =>
      'PIN seçilirken size verilen kurtarma kodunu veya geliştiriciden aldığınız sıfırlama kodunu girin.';

  @override
  String get recoveryInvalid => 'Kurtarma kodu 12 harf ve rakamdan oluşur';

  @override
  String recoveryWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deneme hakkı kaldı',
      one: '1 deneme hakkı kaldı',
      zero: 'Deneme hakkı kalmadı',
    );
    return 'Kurtarma kodu yanlış. $_temp0';
  }

  @override
  String get recoveryRefused => 'Bu kod geçerli değil';

  @override
  String get auditPinRecover => 'PIN kurtarma koduyla sıfırlandı';

  @override
  String get auditPinResetSigned => 'PIN geliştirici koduyla sıfırlandı';

  @override
  String get recoveryMissingTitle => 'Bu PIN\'in kurtarma kodu yok';

  @override
  String get recoveryMissingMessage =>
      'PIN unutulursa yeniden girmenin yolu olmaz.';

  @override
  String get recoveryCreateNow => 'Şimdi kurtarma kodu oluştur';

  @override
  String get recoveryCreateArmed =>
      'PIN\'i girin. Ardından kurtarma kodu gösterilir.';

  @override
  String get auditRecoveryCodeCreate => 'Kurtarma kodu oluşturuldu';

  @override
  String get debtsTitle => 'Veresiye';

  @override
  String get debtorsTitle => 'Borçlular';

  @override
  String get accountTab => 'Hesap';

  @override
  String get customerDetailsTab => 'Bilgiler';

  @override
  String get balanceLabel => 'Bakiye';

  @override
  String balanceOwes(String amount) {
    return '$amount borçlu';
  }

  @override
  String balanceCredit(String amount) {
    return '$amount alacaklı';
  }

  @override
  String get balanceSettled => 'Bakiye yok';

  @override
  String get creditLimitLabel => 'Veresiye limiti';

  @override
  String get lastPaymentLabel => 'Son ödeme';

  @override
  String get neverPaid => 'Henüz ödeme yok';

  @override
  String get overdueBadge => 'Gecikmiş';

  @override
  String overdueAmount(String amount) {
    return 'Gecikmiş: $amount';
  }

  @override
  String oldestDebtAge(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days gün',
      one: '1 gün',
    );
    return 'En eski borç: $_temp0';
  }

  @override
  String get oldestDebtToday => 'En eski borç: bugün';

  @override
  String get overLimitBadge => 'Limit aşıldı';

  @override
  String get recordPayment => 'Ödeme kaydet';

  @override
  String get addDebt => 'Borç ekle';

  @override
  String get openingBalance => 'Açılış bakiyesi';

  @override
  String get adjustment => 'Düzeltme';

  @override
  String get accountStatement => 'Hesap ekstresi';

  @override
  String get sendDebtReminder => 'WhatsApp ile hatırlat';

  @override
  String get debtReminderNoPhone => 'Bu müşterinin telefon numarası yok';

  @override
  String entryInvoice(String no) {
    return 'Fiş $no';
  }

  @override
  String entryReceipt(String no) {
    return 'Makbuz $no';
  }

  @override
  String get entryPayment => 'Ödeme';

  @override
  String get entryManualDebt => 'Borç';

  @override
  String entryReversalOf(String what) {
    return 'Ters kayıt: $what';
  }

  @override
  String get entryReversed => 'Ters kayıtlı';

  @override
  String get ledgerEmpty => 'Henüz kayıt yok';

  @override
  String get ledgerNoMatch => 'Filtreye uyan kayıt yok';

  @override
  String get ledgerDebit => 'Borç';

  @override
  String get ledgerCredit => 'Alacak';

  @override
  String get dateLabel => 'Tarih';

  @override
  String get descriptionLabel => 'Açıklama';

  @override
  String get typeFilterDebts => 'Borçlar';

  @override
  String get typeFilterPayments => 'Ödemeler';

  @override
  String get typeFilterOther => 'Diğer';

  @override
  String invoiceDeletedNote(String no) {
    return 'Fiş $no arşivden silindi. Borç hesapta kalır.';
  }

  @override
  String get openInvoice => 'Fişi aç';

  @override
  String get viewReceipt => 'Makbuz';

  @override
  String get reverseEntry => 'Ters kayıt yap';

  @override
  String get reverseTitle => 'Bu kayda ters kayıt yapılsın mı?';

  @override
  String get reverseMessage =>
      'Kayıt defterde üstü çizili olarak kalır ve bir ters kayıt onu geçersiz kılar. Bu işlem geri alınamaz.';

  @override
  String get reasonRequired => 'Nedeni yazın';

  @override
  String get pinReasonReverse =>
      'Defterde ters kayıt yapmak için PIN\'i girin.';

  @override
  String get pinReasonAdjustment => 'Bakiyeyi düzeltmek için PIN\'i girin.';

  @override
  String get pinReasonCreditLimit =>
      'Veresiye limitinin üstünde satış için PIN\'i girin.';

  @override
  String get pinReasonDebtAccess => 'Veresiyeyi açmak için PIN\'i girin.';

  @override
  String get entryReversedSnack => 'Ters kayıt yapıldı';

  @override
  String dueOnLabel(String date) {
    return 'Vade: $date';
  }

  @override
  String get paymentMethodLabel => 'Ödeme yöntemi';

  @override
  String get methodCash => 'Nakit';

  @override
  String get methodTransfer => 'Havale';

  @override
  String get methodOther => 'Diğer';

  @override
  String get amountLabel => 'Tutar';

  @override
  String get amountInvalid => 'Sıfırdan büyük bir tutar girin';

  @override
  String get payFullBalance => 'Bakiyenin tamamını öde';

  @override
  String get paymentCurrencyLabel => 'Para birimi';

  @override
  String paymentRateLabel(String base, String code) {
    return 'Kur: 1 $code kaç $base';
  }

  @override
  String paymentCountsAs(String amount) {
    return '$amount olarak sayılır';
  }

  @override
  String paymentOverBalance(String amount) {
    return 'Bakiyeden fazla: müşterinin $amount alacağı olacak.';
  }

  @override
  String get noteOptional => 'Not (isteğe bağlı)';

  @override
  String get receiptTitle => 'Tahsilat makbuzu';

  @override
  String receiptNoLabel(String no) {
    return 'Makbuz no $no';
  }

  @override
  String get receiptReceivedFrom => 'Ödeyen';

  @override
  String get receiptAmountLabel => 'Ödenen tutar';

  @override
  String get receiptPaidAs => 'Alınan';

  @override
  String get receiptMethodLabel => 'Yöntem';

  @override
  String get receiptNoteLabel => 'Not';

  @override
  String get receiptReversedMark => 'İPTAL';

  @override
  String get previousBalanceLabel => 'Önceki bakiye';

  @override
  String get newBalanceLabel => 'Yeni bakiye';

  @override
  String get paperOwes => 'borçlu';

  @override
  String get paperCredit => 'alacaklı';

  @override
  String get statementOpening => 'Devreden bakiye';

  @override
  String get statementClosing => 'Kapanış bakiyesi';

  @override
  String get statementTotalDebits => 'Toplam borç';

  @override
  String get statementTotalCredits => 'Toplam alacak';

  @override
  String get statementNoEntries => 'Bu dönemde kayıt yok';

  @override
  String get statementWholeAccount => 'Tüm hesap';

  @override
  String get statementLast30 => 'Son 30 gün';

  @override
  String statementUntil(String date) {
    return '$date tarihine kadar';
  }

  @override
  String get debtorsTotalOutstanding => 'Toplam veresiye';

  @override
  String debtorsOwingCount(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count müşteri borçlu',
      one: '1 müşteri borçlu',
    );
    return '$_temp0';
  }

  @override
  String debtorsCreditTotal(String amount) {
    return 'Müşterilere borcumuz: $amount';
  }

  @override
  String get agingTitle => 'Borçların yaşı';

  @override
  String get aging0to30 => '0–30 gün';

  @override
  String get aging31to60 => '31–60 gün';

  @override
  String get aging61to90 => '61–90 gün';

  @override
  String get agingOver90 => '90 günden fazla';

  @override
  String get sortLabel => 'Sırala';

  @override
  String get sortByAmount => 'En yüksek tutar';

  @override
  String get sortByOldest => 'En eski borç';

  @override
  String get sortByLastPayment => 'En uzun süredir ödemeyen';

  @override
  String get filterOverdue => 'Gecikmiş';

  @override
  String get filterOverLimit => 'Limiti aşan';

  @override
  String get filterCreditBalances => 'Alacak bakiyeleri';

  @override
  String get debtorsEmpty => 'Kimsenin borcu yok';

  @override
  String get debtorsNoMatch => 'Eşleşen müşteri yok';

  @override
  String lastPaymentOn(String date) {
    return 'Son ödeme $date';
  }

  @override
  String get paymentSheetTitle => 'Ödeme';

  @override
  String get payFull => 'Tamamı ödendi';

  @override
  String get payPartial => 'Kısmi';

  @override
  String get payCredit => 'Veresiye';

  @override
  String get amountPaidLabel => 'Ödenen tutar';

  @override
  String remainingAsDebt(String amount) {
    return 'Veresiye yazılacak: $amount';
  }

  @override
  String get cashReceivedLabel => 'Alınan nakit (isteğe bağlı)';

  @override
  String changeDue(String amount) {
    return 'Para üstü: $amount';
  }

  @override
  String get cashShort => 'Ödenecek tutardan az';

  @override
  String get customerRequiredForDebt => 'Veresiye satış için müşteri seçin';

  @override
  String get chooseCustomer => 'Müşteri seç';

  @override
  String get changeCustomer => 'Değiştir';

  @override
  String useCreditBalance(String amount) {
    return 'Alacak bakiyesini kullan ($amount)';
  }

  @override
  String toPayNow(String amount) {
    return 'Şimdi ödenecek: $amount';
  }

  @override
  String get dueDateLabel => 'Vade';

  @override
  String get creditLimitWarningTitle => 'Veresiye limiti aşılıyor';

  @override
  String creditLimitWarning(
    String balance,
    String sale,
    String newBalance,
    String limit,
  ) {
    return 'Bakiye $balance + bu satış $sale = $newBalance. Limit $limit.';
  }

  @override
  String get overrideAndSave => 'Limiti aşarak kaydet';

  @override
  String get creditLimitConfirmTitle => 'Limit aşılarak satılsın mı?';

  @override
  String get creditLimitBlocked =>
      'Bu satış müşterinin veresiye limitini aşıyor.';

  @override
  String get partialInvalid => 'Ödenecek tutardan küçük bir tutar girin';

  @override
  String salePaidLine(String paid, String remaining) {
    return 'Ödenen $paid · veresiye $remaining';
  }

  @override
  String get invoicePaidLabel => 'Ödenen';

  @override
  String get invoiceFromCreditLabel => 'Alacak bakiyesinden';

  @override
  String get invoiceRemainingLabel => 'Kalan (borç)';

  @override
  String get debtLinesSection => 'Borç satırları';

  @override
  String get debtLinesHint =>
      'Ödenen ve kalan yalnızca tamamı ödenmemiş satışta, bakiyeler yalnızca fişte müşteri varsa yazdırılır.';

  @override
  String get showPaidAmount => 'Ödenen tutar';

  @override
  String get showRemainingAmount => 'Kalan (borç) tutar';

  @override
  String get showPreviousBalance => 'Müşterinin önceki bakiyesi';

  @override
  String get showNewBalance => 'Müşterinin yeni bakiyesi';

  @override
  String get debtSettingsSection => 'Veresiye';

  @override
  String get defaultDueDaysLabel => 'Ödeme süresi (gün)';

  @override
  String get defaultDueDaysHint =>
      'Müşterinin kendi süresi yoksa yeni borç bu kadar gün sonra gecikmiş sayılır.';

  @override
  String get debtRequirePinTitle => 'Veresiyeyi açmak için PIN';

  @override
  String get debtRequirePinSubtitle =>
      'Borçlular listesi ve müşteri hesabı açılmadan önce PIN sorulur. Veresiye satışta sorulmaz.';

  @override
  String get debtReminderTitle => 'Borç hatırlatma mesajı';

  @override
  String get debtReminderHint =>
      'Müşteriye bakiyesini hatırlatırken WhatsApp\'ın açıldığı metin';

  @override
  String debtReminderDefaultText(
    String name,
    String shop,
    String balance,
    String lastPayment,
  ) {
    return 'Merhaba $name, $shop olarak hatırlatıyoruz: borç bakiyeniz $balance. Son ödeme: $lastPayment. Teşekkür ederiz.';
  }

  @override
  String get customerCreditLimitLabel => 'Veresiye limiti (isteğe bağlı)';

  @override
  String get customerDueDaysLabel => 'Ödeme süresi (gün, isteğe bağlı)';

  @override
  String customerDueDaysHint(String days) {
    return 'Boş = dükkânın varsayılanı ($days)';
  }

  @override
  String deactivateWithBalanceMessage(String name, String balance) {
    return '\"$name\" adlı müşterinin açık bakiyesi var: $balance. Pasife alınınca aramada görünmez; bakiye borçlular listesinde kalır.';
  }

  @override
  String deleteCarriesDebt(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          'Bu fişlerin $count tanesinde borç var. Borçlar silinmez: müşterilerin hesaplarında kalır.',
    );
    return '$_temp0';
  }

  @override
  String get deleteInvoiceCarriesDebt =>
      'Bu fişte borç var. Borç silinmez: müşterinin hesabında kalır.';

  @override
  String get statsOutstandingNow => 'Güncel veresiye';

  @override
  String get statsNewDebt => 'Yeni borç';

  @override
  String get statsCollected => 'Tahsil edilen';

  @override
  String get statsCollectionRate => 'Tahsilat oranı';

  @override
  String get statsTopDebtors => 'En büyük borçlular';

  @override
  String homeDebtsOverdue(String count) {
    return '$count gecikmiş';
  }

  @override
  String get homeDebtsNoOverdue => 'Geciken yok';

  @override
  String get debtLockedMessage => 'Veresiye PIN ile korunuyor.';

  @override
  String get unlock => 'Kilidi aç';

  @override
  String get openingBalancesTitle => 'Açılış bakiyeleri';

  @override
  String get openingBalancesIntro =>
      'Kâğıt defterden geçiş: her müşterinin borcunu sırayla girin.';

  @override
  String openingExistingBalance(String balance) {
    return 'Mevcut müşteri · $balance';
  }

  @override
  String get openingOwesToggle => 'Dükkâna borçlu';

  @override
  String get openingCreditToggle => 'Dükkândan alacaklı';

  @override
  String get openingDateLabel => 'Tarih (isteğe bağlı)';

  @override
  String get openingAddedNew => 'Yeni müşteri';

  @override
  String get openingAddedExisting => 'Mevcut müşteri';

  @override
  String openingSessionTotal(String count) {
    return '$count girildi';
  }

  @override
  String get openingNameRequired => 'Müşterinin adını girin';

  @override
  String openingPickedCustomer(String name) {
    return '$name hesabına ekleniyor';
  }

  @override
  String get manualDebtNoteHint => 'Ne için? (isteğe bağlı)';

  @override
  String get adjustmentIncrease => 'Borcu artır';

  @override
  String get adjustmentDecrease => 'Borcu azalt';

  @override
  String get entrySaved => 'Kaydedildi';

  @override
  String get auditDebtReversal => 'Defterde ters kayıt yapıldı';

  @override
  String get auditDebtAdjustment => 'Bakiye düzeltildi';

  @override
  String get auditCreditLimitOverride => 'Veresiye limiti aşıldı';

  @override
  String get seedDebtsTitle => 'Test veresiye defteri oluştur (debug)';

  @override
  String get seedDebtsSubtitle =>
      'Borçlular listesini tam boyutta denemek için 5.000 müşteri ve 200.000 defter kaydı';

  @override
  String seedingDebts(String done, String total) {
    return 'Defter kayıtları yazılıyor: $done / $total';
  }

  @override
  String get pinAutoLockTitle => 'Yeniden kilitlenme süresi';

  @override
  String get pinAutoLockHint =>
      'PIN\'in açtıkları — veresiye, etkinlik günlüğü, kart kodları — bu süre boyunca dokunulmazsa, uygulamadan çıkınca ise hemen yeniden kilitlenir.';

  @override
  String minutesCount(int minutes) {
    final intl.NumberFormat minutesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutesString dakika',
      one: '1 dakika',
    );
    return '$_temp0';
  }

  @override
  String get saleCreditButton => 'Veresiye / Kısmi';

  @override
  String get settingCashReceived => 'Alınan nakit alanı';

  @override
  String get settingCashReceivedHint =>
      'Toplamın altında, para üstünü hesaplayan küçük bir \"alınan nakit\" alanı göster';

  @override
  String get cashReceivedTitle => 'Alınan nakit';

  @override
  String cashReceivedValue(String amount) {
    return 'Alınan $amount';
  }

  @override
  String changeShort(String amount) {
    return 'Para üstü $amount';
  }

  @override
  String get cashReceivedClear => 'Temizle';

  @override
  String get printerLanguageLabel => 'Yazıcı dili';

  @override
  String get printerLanguageReceipt => 'Fiş (ESC/POS)';

  @override
  String get printerLanguageReceiptHint => 'Fiş yazıcıları — çoğu yazıcı';

  @override
  String get printerLanguageTspl => 'Etiket (TSPL)';

  @override
  String get printerLanguageTsplHint =>
      'Etiket yazıcıları veya etiket modunda bırakılmış çift modlu yazıcı';

  @override
  String get printerLanguageHint =>
      'Emin değilseniz Fiş kalsın. Hiçbir şey yazdırılmazsa Yazıcı tanılama bölümünde ikisini de deneyin.';

  @override
  String get cutPaperTsplHint => 'Etiket modunda (TSPL) gönderilmez';

  @override
  String get printerDiagnosticsTitle => 'Yazıcı tanılama';

  @override
  String get printerDiagnosticsSubtitle =>
      'Hiç yazdırmıyor veya anlamsız karakterler mi basıyor? Çalışan ayarları bulun.';

  @override
  String get diagLanguageSection => 'Yazıcı hangi dili anlıyor?';

  @override
  String get diagLanguageIntro =>
      'İki testi de yazdırın. Okunaklı çıkan, yazıcının dilidir.';

  @override
  String get testReceiptMode => 'Fiş modunu dene (ESC/POS)';

  @override
  String get testLabelMode => 'Etiket modunu dene (TSPL)';

  @override
  String get diagLanguageHint =>
      'Yalnızca etiket testi yazdırılırsa Etiket (TSPL) seçin veya yazıcıyı fiş moduna alın (kılavuzuna bakın).';

  @override
  String get diagDidItPrint => 'Bu test yazdırıldı mı?';

  @override
  String get diagPrintedUseThis => 'Yazdırıldı — bunu kullan';

  @override
  String get diagDidNotPrint => 'Yazdırılmadı';

  @override
  String get diagWorks => 'Bu test yazdırıldı';

  @override
  String get diagWorksInUse => 'Bu test yazdırıldı — kullanımda';

  @override
  String get diagNotPrinted => 'Bu test yazdırılmadı';

  @override
  String get diagImageModeSection => 'Görüntü modu (ESC/POS)';

  @override
  String get diagImageModeHint =>
      'Bağlanan ama hiç yazdırmayan veya anlamsız karakterler basan fiş yazıcısı için: her modu deneyin, yazdıranı seçin.';

  @override
  String imageModeDefault(String mode) {
    return '$mode (varsayılan)';
  }

  @override
  String imageModeEscStar(String mode) {
    return '$mode (24 nokta, satır satır)';
  }

  @override
  String testImageMode(String mode) {
    return '$mode testi';
  }

  @override
  String get diagCompatSection => 'Uyumluluk';

  @override
  String get diagChunkSizeLabel => 'Parça boyutu (bayt)';

  @override
  String get diagChunkDelayLabel => 'Parçalar arası bekleme (ms)';

  @override
  String get diagCompatHint =>
      'Uzun fişler yarıda kesiliyor veya satır kaybediyorsa daha küçük parça ve daha uzun bekleme deneyin.';

  @override
  String get tsplOneIsBlackLabel => 'Siyah-beyazı ters çevir (etiket modu)';

  @override
  String get tsplOneIsBlackHint =>
      'Etiket testi siyah zemine beyaz yazı basıyorsa açın.';

  @override
  String widthTooWideWarning(String dots, String paper, String head) {
    return 'Resim $dots nokta genişliğinde, ama $paper mm kâğıt için baskı kafası genellikle $head noktadır. Daha geniş resim kesilir veya anlamsız karakterler basar.';
  }

  @override
  String widthUseHead(String head) {
    return '$head nokta kullan';
  }

  @override
  String get printerTestSlipTitle => 'Yazdırma testi';

  @override
  String get diagCalibrationSection => 'Kâğıt üzerindeki konum';

  @override
  String get diagCalibrationHint =>
      'Kalibrasyon testini yazdırın: üstünde cetvel olan bir çerçeve; bir ucunda LEFT (sol), diğer ucunda RIGHT (sağ) yazar. Çerçevenin iki ucu da kâğıtta görünmelidir. Bir taraf kesikse oklarla baskıyı o taraftan uzaklaştırın. Hâlâ kesikse − ile daraltın. Her dokunuş testi yeniden yazdırır.';

  @override
  String get calibrationTest => 'Kalibrasyon testi';

  @override
  String horizontalOffsetValue(String offset) {
    return 'Yatay kaydırma: $offset nokta';
  }

  @override
  String printableWidthValue(String dots) {
    return 'Baskı genişliği: $dots nokta';
  }

  @override
  String get calibrationShiftLeft => 'Baskıyı sola kaydır';

  @override
  String get calibrationShiftRight => 'Baskıyı sağa kaydır';

  @override
  String get calibrationNarrower => 'Daha dar';

  @override
  String get calibrationWider => 'Daha geniş';

  @override
  String get calibrationReceiptNote =>
      'Fiş modunda (ESC/POS) baskı yalnızca sağa kaydırılabilir: 0\'ın altındaki kaydırma hiçbir şeyi değiştirmez.';

  @override
  String printerCalibrationInfo(String dots, String offset) {
    return 'Genişlik $dots nokta · kaydırma $offset';
  }

  @override
  String get reportTitle => 'Veresiye raporu';

  @override
  String get reportSheetSummary => 'Özet';

  @override
  String get reportSheetDebtors => 'Borçlular';

  @override
  String get reportSheetMovements => 'Bugünün hareketleri';

  @override
  String get reportSheetBalances => 'Tüm bakiyeler';

  @override
  String get reportGeneratedAt => 'Oluşturulma tarihi';

  @override
  String get reportShop => 'Dükkân';

  @override
  String get reportCurrency => 'Para birimi';

  @override
  String get reportTotalOutstanding => 'Toplam veresiye';

  @override
  String get reportDebtorsCount => 'Borçlu sayısı';

  @override
  String get reportOverdueCount => 'Gecikmiş borçlular';

  @override
  String get reportCreditBalances => 'Alacak bakiyeleri (müşterilere borç)';

  @override
  String get reportAgingHeading => 'Ödenmemiş borcun yaşı';

  @override
  String get reportCollectedToday => 'Bugün tahsil edilen';

  @override
  String get reportNewDebtToday => 'Bugünkü yeni borç';

  @override
  String get reportColCustomer => 'Müşteri';

  @override
  String get reportColPhone => 'Telefon';

  @override
  String get reportColBalance => 'Bakiye';

  @override
  String get reportColOldestUnpaid => 'En eski ödenmemiş';

  @override
  String get reportColOverdue => 'Gecikmiş';

  @override
  String get reportColTime => 'Kayıt zamanı';

  @override
  String get reportColDate => 'Tarih';

  @override
  String get reportColEntry => 'Kayıt';

  @override
  String get reportColDebit => 'Borç (borcu artar)';

  @override
  String get reportColCredit => 'Alacak (borcu azalır)';

  @override
  String get reportColReceiptNo => 'Makbuz no';

  @override
  String get reportColInvoiceNo => 'Fiş no';

  @override
  String get reportColMethod => 'Yöntem';

  @override
  String get reportColNote => 'Not';

  @override
  String get reportColStatus => 'Durum';

  @override
  String get reportColActive => 'Aktif';

  @override
  String get reportYes => 'Evet';

  @override
  String get reportNo => 'Hayır';

  @override
  String get reportReversed => 'Ters kayıtlı';

  @override
  String get reportStatusOwes => 'Borçlu';

  @override
  String get reportStatusCredit => 'Alacaklı';

  @override
  String get reportStatusSettled => 'Ödendi';

  @override
  String get reportNoDebtors => 'Hiçbir müşterinin borcu yok.';

  @override
  String reportPageOf(String page, String pages) {
    return 'Sayfa $page / $pages';
  }

  @override
  String get debtReportTitle => 'Günlük veresiye raporu';

  @override
  String get debtReportIntro =>
      'Souqi her gün tüm borçları kendiliğinden bir dosyaya kaydeder — bu telefona veya seçtiğiniz bir klasöre. Uygulamadan hiçbir şey gönderilmez.';

  @override
  String get debtReportOff => 'Kapalı';

  @override
  String get debtReportTimeLabel => 'Rapor saati';

  @override
  String get debtReportTimeHint =>
      'Yaklaşık bu saatte: pil tasarrufu geciktirebilir.';

  @override
  String get debtReportFormatsLabel => 'Biçimler';

  @override
  String get debtReportFormatXlsx => 'Excel (.xlsx)';

  @override
  String get debtReportFormatPdf => 'PDF';

  @override
  String get debtReportFormatNeedOne => 'En az bir biçim seçili kalsın.';

  @override
  String get debtReportFolderLabel => 'Kayıt klasörü';

  @override
  String get debtReportFolderDownloads =>
      'Download/Souqi/Reports (bu telefonda)';

  @override
  String get debtReportFolderWhy =>
      'SD kartta, USB bellekte veya bir bulut uygulamasında (örn. Google Drive) klasör seçin: telefon bozulur veya kaybolursa borçları koruyan budur.';

  @override
  String get debtReportFolderOnPhone =>
      'Bu klasör telefonda: telefon bozulur veya kaybolursa raporlar da gider.';

  @override
  String get debtReportFolderKindPhone => 'Bu telefonda';

  @override
  String get debtReportFolderKindRemovable => 'SD kart / USB bellek';

  @override
  String get debtReportFolderKindCloud => 'Bulut uygulaması';

  @override
  String get debtReportChooseFolder => 'Klasör seç';

  @override
  String get debtReportUseDownloads => 'İndirilenler\'i kullan';

  @override
  String get debtReportFolderChanged => 'Klasör değiştirildi';

  @override
  String get debtReportKeepLabel => 'Rapor saklama süresi';

  @override
  String get debtReportKeepHint =>
      'Raporu olan son günlerin raporları kalır; daha eskiler klasörden silinir. Yalnızca Souqi\'nin kendi rapor dosyaları silinir.';

  @override
  String get debtReportNotifyLabel => 'Hazır olunca bildir';

  @override
  String get debtReportNotifyHint =>
      'Paylaş ve Klasörü aç seçenekli bir bildirim.';

  @override
  String get debtReportNotificationsBlocked =>
      'Souqi bildirimleri telefon ayarlarında kapalı.';

  @override
  String get debtReportAllowNotifications => 'İzin ver';

  @override
  String get debtReportBatteryTitle => 'Pil tasarrufu raporu geciktirebilir';

  @override
  String get debtReportBatteryHint =>
      'Android pil tasarrufu için işleri saatlerce bekletebilir. Souqi\'yi muaf tutarsanız rapor saatine yakın oluşturulur. Souqi arka planda başka hiçbir şey yapmaz.';

  @override
  String get debtReportBatteryButton => 'Souqi\'yi muaf tut';

  @override
  String get debtReportBatteryOk => 'Souqi pil optimizasyonundan muaf.';

  @override
  String get debtReportBatteryLater => 'Şimdi değil';

  @override
  String get debtReportRunNow => 'Raporu şimdi oluştur';

  @override
  String get debtReportRunning => 'Rapor oluşturuluyor…';

  @override
  String get debtReportBusy => 'Şu anda zaten bir rapor oluşturuluyor.';

  @override
  String debtReportRunDone(String location) {
    return 'Rapor kaydedildi: $location';
  }

  @override
  String debtReportRunFallback(String location) {
    return 'Klasör kullanılamıyor — rapor şuraya kaydedildi: $location';
  }

  @override
  String debtReportRunFailed(String reason) {
    return 'Rapor kaydedilemedi: $reason';
  }

  @override
  String debtReportLastOk(String when) {
    return 'Son rapor: $when ✓';
  }

  @override
  String debtReportLastFallback(String when) {
    return 'Son rapor: $when — İndirilenler\'e kaydedildi (klasör kullanılamıyor)';
  }

  @override
  String debtReportLastFailed(String reason) {
    return 'Başarısız: $reason';
  }

  @override
  String get debtReportNever => 'Henüz rapor yok';

  @override
  String debtReportNext(String when) {
    return 'Sonraki rapor: $when';
  }

  @override
  String debtReportToday(String time) {
    return 'bugün $time';
  }

  @override
  String debtReportYesterday(String time) {
    return 'dün $time';
  }

  @override
  String debtReportTomorrow(String time) {
    return 'yarın $time';
  }

  @override
  String get debtReportProblemFolder => 'klasör kullanılamıyor';

  @override
  String get debtReportProblemWrite => 'dosya yazılamadı';

  @override
  String get debtReportProblemUnknown => 'beklenmeyen hata';

  @override
  String get debtReportShare => 'Paylaş';

  @override
  String get debtReportOpenFolder => 'Klasörü aç';

  @override
  String get debtReportFilesGone =>
      'Rapor dosyaları artık bu telefonda değil. Raporu yeniden oluşturun.';

  @override
  String get debtReportFolderCannotOpen =>
      'Bu telefonda klasörü açabilecek uygulama yok.';

  @override
  String get debtReportFolderPickFailed => 'Klasör seçici açılamadı.';

  @override
  String get pinReasonDebtReport =>
      'Raporda müşterilerin adları, telefonları ve bakiyeleri var. PIN\'i girin.';

  @override
  String get auditDebtReportOn => 'Günlük veresiye raporu açıldı';

  @override
  String get auditDebtReportOff => 'Günlük veresiye raporu kapatıldı';

  @override
  String get auditDebtReportFolder => 'Veresiye raporu klasörü değiştirildi';

  @override
  String auditDetailFolder(String name) {
    return 'Klasör: $name';
  }

  @override
  String get debtReportChannelName => 'Veresiye raporları';

  @override
  String get debtReportNoticeReady => 'Veresiye raporu hazır';

  @override
  String debtReportNoticeReadyText(int count, String amount) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString borçlu, $amount borç',
      one: '1 borçlu, $amount borç',
      zero: 'Hiçbir müşterinin borcu yok',
    );
    return '$_temp0';
  }

  @override
  String get debtReportNoticeFallback =>
      'Veresiye raporu İndirilenler\'e kaydedildi';

  @override
  String debtReportNoticeFallbackText(String location) {
    return 'Seçilen klasör kullanılamıyor (izni kaldırılmış veya SD kart ya da USB bellek takılı değil). Rapor şuraya kaydedildi: $location. Klasörü Ayarlar → Veresiye → Günlük veresiye raporu bölümünden yeniden seçin.';
  }

  @override
  String get debtReportNoticeFailed => 'Veresiye raporu oluşturulamadı';

  @override
  String debtReportNoticeFailedText(String reason) {
    return '$reason. Tekrar denemek için Ayarlar → Veresiye → Günlük veresiye raporu bölümünü açın.';
  }

  @override
  String get auditPriceBulkChange => 'Fiyatlar toplu değiştirildi';

  @override
  String get auditPriceBulkUndo => 'Toplu fiyat değişikliği geri alındı';

  @override
  String get auditBackupCreate => 'Yedek oluşturuldu';

  @override
  String get auditBackupRestore => 'Yedek geri yüklendi';

  @override
  String get auditBackupAutoOn => 'Günlük yedek açıldı';

  @override
  String get auditBackupAutoOff => 'Günlük yedek kapatıldı';

  @override
  String get auditBackupPasswordChange => 'Günlük yedek parolası değiştirildi';

  @override
  String auditDetailProducts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return '$_temp0';
  }

  @override
  String auditDetailSkipped(String count) {
    return '$count olduğu gibi bırakıldı';
  }

  @override
  String auditDetailBackupDate(String date) {
    return '$date tarihli yedek';
  }

  @override
  String auditDetailInvoices(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return '$_temp0';
  }

  @override
  String get productBarcode => 'Barkod (isteğe bağlı)';

  @override
  String get productBarcodeHint =>
      'Yazın, kamerayla tarayın veya barkod okuyucu kullanın';

  @override
  String get productBarcodeTaken => 'Bu barkod başka bir üründe var';

  @override
  String get scanBarcodeTitle => 'Barkod tara';

  @override
  String get scanBarcodeHint => 'Barkodu kameraya tutun';

  @override
  String get newProductWithBarcode => 'Bu barkodla yeni ürün';

  @override
  String barcodeUnknown(String code) {
    return '$code barkodlu ürün yok. Adı ne?';
  }

  @override
  String get bulkTitle => 'Fiyatları değiştir';

  @override
  String get bulkWhich => 'Hangi ürünler';

  @override
  String get bulkScopeAll => 'Tüm ürünler';

  @override
  String get bulkScopeCurrency => 'Tek bir para birimindeki ürünler';

  @override
  String get bulkScopeSelected => 'Seçeceğim ürünler';

  @override
  String bulkChosen(String count) {
    return '$count seçildi';
  }

  @override
  String get bulkChooseFirst => 'Önce ürünleri seçin';

  @override
  String get bulkSelectAllShown => 'Görünenleri seç';

  @override
  String get bulkSelectNone => 'Seçimi temizle';

  @override
  String get bulkRaise => 'Artır';

  @override
  String get bulkLower => 'Düşür';

  @override
  String get bulkPercentLabel => 'Ne kadar (yüzde)';

  @override
  String get bulkPercentInvalid =>
      'Bir yüzde girin, örn. 10 veya 7.5 (düşürürken: 100\'den az)';

  @override
  String get bulkRounding => 'Yeni fiyatları yuvarla';

  @override
  String get bulkRoundNone => 'Yuvarlama yok';

  @override
  String bulkRoundNearest(String step) {
    return 'En yakın $step';
  }

  @override
  String get bulkRoundingHint =>
      'Her ürünün kendi para biriminin en küçük biriminde: SYP için en yakın 500 liraya; USD için en yakın 500 sente (5.00).';

  @override
  String get bulkPreview => 'Önizleme';

  @override
  String bulkPreviewCount(String changing, String total) {
    return '$total fiyattan $changing tanesi değişiyor';
  }

  @override
  String bulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count ürüne',
      one: '1 ürüne',
    );
    return '$_temp0 uygula';
  }

  @override
  String bulkApplied(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count ürünün',
      one: '1 ürünün',
    );
    return '$_temp0 yeni fiyatı kaydedildi';
  }

  @override
  String get bulkFailed => 'Fiyatlar değiştirilemedi. Hiçbir şey değişmedi.';

  @override
  String get bulkUndo => 'Geri al';

  @override
  String bulkLast(int n, String percent, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count üründe',
      one: '1 üründe',
    );
    return 'Son değişiklik: $_temp0 $percent';
  }

  @override
  String bulkUndone(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count ürünün',
      one: '1 ürünün',
    );
    return '$_temp0 eski fiyatı geri geldi';
  }

  @override
  String bulkUndoneSkipped(int n, String restored, String skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$restored ürünün',
      one: '1 ürünün',
    );
    return '$_temp0 eski fiyatı geri geldi; $skipped ürün sonradan yeniden değiştiği için olduğu gibi bırakıldı';
  }

  @override
  String get pinReasonBulkPrice =>
      'Çok sayıda fiyatı birden değiştirmek için PIN\'i girin.';

  @override
  String get pinReasonBackup =>
      'Yedek almak veya yedek ayarlarını değiştirmek için PIN\'i girin.';

  @override
  String get pinReasonBackupPassword =>
      'Günlük yedek parolasını değiştirmek için PIN\'i girin.';

  @override
  String get pinReasonRestore =>
      'Tüm verileri yedektekilerle değiştirmek için PIN\'i girin.';

  @override
  String get backupSection => 'Yedekleme';

  @override
  String get backupTitle => 'Yedekleme ve geri yükleme';

  @override
  String get backupNever => 'Henüz yedek yok';

  @override
  String backupLast(String when) {
    return 'Son yedek: $when';
  }

  @override
  String get backupReminderNever => 'Bu dükkân hiç yedeklenmedi';

  @override
  String get backupReminderOld => 'Son 7 günde yedek alınmadı';

  @override
  String get backupReminderHint =>
      'Telefon kaybolur, bozulur veya sıfırlanırsa içindeki her şey gider. Yedek alın ve telefonun dışında saklayın.';

  @override
  String get backupCreateSection => 'Yedek al';

  @override
  String get backupCreateHint =>
      'Her şeyi içeren tek bir .souqi dosyası: fişler, ürünler, müşteriler, borçlar, kart kodları, ayarlar ve logo. Dosyanın tamamı şifrelidir ve yalnızca yedek parolasıyla açılır.';

  @override
  String get backupCreateButton => 'Yedek oluştur';

  @override
  String get backupCreateTitle => 'Yedek parolası';

  @override
  String get backupCreateIntro =>
      'Bu yedek için bir parola seçin. Yedeği bu telefonda veya başka birinde geri yüklemek için gerekir.';

  @override
  String get backupPasswordLabel => 'Yedek parolası';

  @override
  String get backupPasswordAgain => 'Aynı parola tekrar';

  @override
  String backupPasswordMin(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'En az $count karakter',
    );
    return '$_temp0';
  }

  @override
  String backupPasswordTooShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Parola en az $count karakter olmalı',
    );
    return '$_temp0';
  }

  @override
  String get backupPasswordMismatch => 'İki parola aynı değil';

  @override
  String get backupPasswordWarning =>
      'Bu parolayı unutursanız yedekteki HİÇBİR ŞEY bir daha geri yüklenemez — kimse kurtaramaz. Bir yere yazın ve telefondan uzakta saklayın.';

  @override
  String get backupPasswordShow => 'Parolayı göster';

  @override
  String get backupPasswordHide => 'Parolayı gizle';

  @override
  String get backupPasswordOk => 'Devam';

  @override
  String get backupWhereTitle => 'Yedek nereye kaydedilsin?';

  @override
  String get backupToShare => 'Paylaş';

  @override
  String get backupToShareHint => 'WhatsApp, Telegram, e-posta, Google Drive…';

  @override
  String get backupToPhone => 'Telefona kaydet';

  @override
  String get backupToPhoneHint => 'Download/Souqi/Backups';

  @override
  String get backupToFolder => 'Günlük rapor klasörü';

  @override
  String get backupCreating => 'Yedek oluşturuluyor…';

  @override
  String get backupCreateFailed =>
      'Yedek oluşturulamadı. Hiçbir şey değişmedi.';

  @override
  String backupSavedTo(String where) {
    return 'Yedek kaydedildi: $where';
  }

  @override
  String get backupSaveFailed => 'Yedek dosyası oraya kaydedilemedi';

  @override
  String get backupStorageDenied => 'Kaydetmek için depolama izni gerekli';

  @override
  String get backupFolderUnavailable =>
      'Klasör kullanılamıyor (izni kaldırılmış veya kart ya da bellek takılı değil). Yeniden seçin veya telefona kaydedin.';

  @override
  String get backupPreparing => 'Parola hazırlanıyor…';

  @override
  String get backupKeystoreFailed =>
      'Telefonun güvenli deposu yanıt vermedi. Tekrar deneyin.';

  @override
  String get restoreSection => 'Geri yükleme';

  @override
  String get restoreHint =>
      'Bu telefondaki TÜM verileri bir yedek dosyasıyla değiştirir — bu telefondan veya başka birinden. Geri yükleme tamamen başarılı olana kadar mevcut veriler korunur.';

  @override
  String get restoreButton => 'Yedek dosyasından geri yükle';

  @override
  String get restoreTitle => 'Bu yedek geri yüklensin mi?';

  @override
  String get restoreChecking => 'Dosya kontrol ediliyor…';

  @override
  String get restorePickFailed => 'Dosya açılamadı';

  @override
  String get restoreNext => 'İleri';

  @override
  String get restoreCorruptTitle => 'Kullanılabilir bir yedek değil';

  @override
  String get restoreCorruptText =>
      'Bu dosya bir Souqi yedeği değil veya bozuk (örneğin kopyalanırken yarıda kesilmiş). Hiçbir şey değişmedi.';

  @override
  String get restoreTamperedText =>
      'Parola doğru, ancak dosya yedek alındıktan sonra değiştirilmiş. Geri yüklenmedi. Hiçbir şey değişmedi.';

  @override
  String get restoreNewerTitle => 'Daha yeni sürümden yedek';

  @override
  String restoreNewerText(String version) {
    return 'Bu yedek Souqi\'nin daha yeni bir sürümüyle ($version) alınmış. Önce bu telefondaki uygulamayı güncelleyin, sonra geri yükleyin. Hiçbir şey değişmedi.';
  }

  @override
  String get backupWrongPassword =>
      'Parola yanlış. Hiçbir şey değişmedi — tekrar deneyin.';

  @override
  String backupInfoDate(String date) {
    return 'Alındığı tarih: $date';
  }

  @override
  String backupInfoApp(String version) {
    return 'Uygulama sürümü $version';
  }

  @override
  String backupInfoInvoices(String count) {
    return 'Fişler: $count';
  }

  @override
  String backupInfoCustomers(String count) {
    return 'Müşteriler: $count';
  }

  @override
  String backupInfoProducts(String count) {
    return 'Ürünler: $count';
  }

  @override
  String backupInfoCodes(String count) {
    return 'Kart kodları: $count';
  }

  @override
  String backupInfoDebts(String count) {
    return 'Veresiye kayıtları: $count';
  }

  @override
  String get restoreConfirmTitle => 'Tüm veriler değiştirilsin mi?';

  @override
  String get restoreConfirmWarning =>
      'Şu anda bu telefonda olan her şey — her fiş, ürün, müşteri, borç, kart kodu ve ayar — yedektekilerle değiştirilir. Bu işlem geri alınamaz.';

  @override
  String get restoreConfirmCheck =>
      'Anladım: bu telefondaki mevcut veriler değiştirilecek';

  @override
  String get restoreConfirmButton => 'Tüm verileri değiştir';

  @override
  String get restoreRunning => 'Geri yükleniyor… Uygulamayı kapatmayın.';

  @override
  String get restoreBusy =>
      'Günlük rapor veya yedek şu anda oluşturuluyor. Bir dakika sonra tekrar deneyin.';

  @override
  String get restoreDoneTitle => 'Yedek geri yüklendi';

  @override
  String get restoreDoneText =>
      'Dükkânın verileri artık yedekteki veriler. PIN de yedekteki PIN. Başka bir telefonda: günlük rapor klasörünü yeniden seçin, günlük yedek parolasını yeniden belirleyin ve yazıcıyı yeniden seçin.';

  @override
  String get restoreFailedTitle => 'Geri yükleme başarısız oldu';

  @override
  String get restoreFailedText =>
      'Bu telefondaki veriler olduğu gibi kaldı. Hiçbir şey değişmedi.';

  @override
  String get backupAutoTitle => 'Günlük otomatik yedek';

  @override
  String get backupAutoIntro =>
      'Her gün, günlük raporla birlikte: aynı klasörde, kendi parolasıyla korunan tek bir yedek dosyası.';

  @override
  String backupAutoLast(String when) {
    return 'Son günlük yedek: $when';
  }

  @override
  String get backupAutoNoKey =>
      'Bu telefonda günlük yedek parolası belirlenmemiş, bu yüzden yedek alınmıyor.';

  @override
  String get backupAutoSetPassword => 'Günlük yedek parolasını belirle';

  @override
  String get backupAutoChangePassword => 'Günlük yedek parolasını değiştir';

  @override
  String get backupAutoPasswordIntro =>
      'Bir kez belirlenir; günlük yedekler sormadan kullanır. Telefonun güvenli deposunda yalnızca ondan üretilen bir anahtar saklanır — parolanın kendisi asla.';

  @override
  String get backupAutoPasswordChanged =>
      'Parola değiştirildi. Sonraki günlük yedek bunu kullanır; eski yedekler eski parolalarıyla kalır.';

  @override
  String get backupAutoSharedHint =>
      'Günlük veresiye raporuyla aynı saatte: tek çalıştırma ikisini de oluşturur.';

  @override
  String get backupAutoOnPhoneWarning =>
      'Yedekler bu telefonda kalır ve telefonla birlikte kaybolur. SD kart, USB bellek veya bulut klasörü seçin.';

  @override
  String get backupAutoKeepLabel => 'Saklanacak günlük yedek sayısı';

  @override
  String get backupAutoKeepHint =>
      'Daha eski günlük yedekler klasörden silinir. Elle alınan yedekler asla silinmez.';

  @override
  String get backupNoticeFallback => 'Günlük yedek İndirilenler\'e kaydedildi';

  @override
  String backupNoticeFallbackText(String location) {
    return 'Seçilen klasör kullanılamıyor. Yedek şuraya kaydedildi: $location. Klasörü Ayarlar → Yedekleme ve geri yükleme bölümünden yeniden seçin.';
  }

  @override
  String get backupNoticeFailed => 'Günlük yedek alınamadı';

  @override
  String backupNoticeFailedText(String reason) {
    return '$reason. Elle yedek almak için Ayarlar → Yedekleme ve geri yükleme bölümünü açın.';
  }

  @override
  String get licenseTitle => 'Etkinleştirme';

  @override
  String get licenseStatusLicensed => 'Etkinleştirildi';

  @override
  String get licenseStatusTrial => 'Deneme sürümü';

  @override
  String get licenseStatusUnlicensed => 'Etkinleştirilmedi';

  @override
  String licenseShopLine(String shop) {
    return 'Lisans sahibi: $shop';
  }

  @override
  String licenseExpiresLine(String date) {
    return '$date tarihine kadar geçerli';
  }

  @override
  String get licenseLifetime => 'Süresiz lisans';

  @override
  String licenseIdLine(String id) {
    return 'Lisans no $id';
  }

  @override
  String get licenseFeaturesLabel => 'Dahil olanlar';

  @override
  String get licenseFeatureDebt => 'Veresiye defteri';

  @override
  String get licenseFeatureCustomers => 'Müşteriler';

  @override
  String get licenseFeatureAccounts => 'Kartlar ve yenilemeler';

  @override
  String get licenseFeatureVouchers => 'Kart kodu stoğu';

  @override
  String get licenseFeatureBarcode => 'Barkodlar';

  @override
  String get licenseFeatureDiscount => 'İndirimler';

  @override
  String get licenseFeatureMultiCurrency => 'Birden çok para birimi';

  @override
  String get licenseFeatureDailyReport => 'Günlük veresiye raporu';

  @override
  String get licenseFeatureBackup => 'Yedekleme ve geri yükleme';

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
      other: '$days gün',
      one: '1 gün',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices fiş',
      one: '1 fiş',
    );
    return 'Denemede kalan: $_temp0 veya $_temp1, hangisi önce biterse. Tüm özellikler açık.';
  }

  @override
  String get licenseReasonTrialDays => '7 günlük deneme süresi doldu.';

  @override
  String get licenseReasonTrialInvoices => 'Denemenin 30 fişi tükendi.';

  @override
  String licenseReasonExpired(String date) {
    return 'Lisansın süresi $date tarihinde doldu.';
  }

  @override
  String get licenseReasonWrongDevice =>
      'Bu verilerle kayıtlı etkinleştirme başka bir telefona ait. Bu telefon için ayrı bir etkinleştirme kodu gerekli.';

  @override
  String get licenseReasonModified =>
      'Souqi\'nin bu kopyası değiştirilmiş, özgün uygulama değil. Yeniden satış yapmak için özgün uygulamayı kurun.';

  @override
  String get licenseReasonUnsealed =>
      'Bu derlemenin henüz imza parmak izi yok (geliştirici: expectedSigningCertSha256 alanını doldurun). Onsuz yalnızca hata ayıklama derlemeleri çalışır.';

  @override
  String get licenseLockedNote =>
      'Satış, yazdırma ve yeni veresiye kayıtları kilitli. Verileriniz güvende: arşiv, müşteri bakiyeleri, yedekler ve günlük rapor çalışmaya devam eder.';

  @override
  String get licenseRequestTitle => 'İstek kodu';

  @override
  String get licenseRequestHint =>
      'Bu telefonun etkinleştirme kodunu almak için bu kodu geliştiriciye gönderin.';

  @override
  String get licenseRequestUnavailable =>
      'Bu telefon tanımlanamadı. Uygulamayı kapatıp yeniden açın ve tekrar deneyin.';

  @override
  String licenseRequestMessage(String code) {
    return 'Souqi — etkinleştirme isteği\nİstek kodu: $code';
  }

  @override
  String get licenseCopy => 'Kopyala';

  @override
  String get licenseCopied => 'İstek kodu kopyalandı';

  @override
  String get licenseShareFailed =>
      'WhatsApp veya paylaşım menüsü açılamadı. Bunun yerine kodu kopyalayın.';

  @override
  String get licenseEnterTitle => 'Etkinleştirme kodu';

  @override
  String get licenseEnterHint =>
      'Aldığınız kodu yapıştırın veya QR kodunu tarayın. Boşluklar, tireler ve satır sonları önemli değil.';

  @override
  String get licensePaste => 'Yapıştır';

  @override
  String get licenseScan => 'QR tara';

  @override
  String get licenseActivate => 'Etkinleştir';

  @override
  String licenseActivatedFor(String shop) {
    return '$shop için etkinleştirildi';
  }

  @override
  String get licenseErrorNotConfigured =>
      'Bu derleme henüz etkinleştirme kodu kabul edemiyor (açık anahtarı yok).';

  @override
  String get licenseErrorMalformed =>
      'Bu, tam bir etkinleştirme kodu değil. Kodun tamamını yapıştırın.';

  @override
  String get licenseErrorPinReset =>
      'Bu bir PIN sıfırlama kodu, etkinleştirme kodu değil. \"PIN\'i unuttunuz mu?\" bölümünden girin.';

  @override
  String get licenseErrorNewer =>
      'Bu kod için Souqi\'nin daha yeni bir sürümü gerekli.';

  @override
  String get licenseErrorSignature =>
      'Bu kod geçerli değil. Tamamının kopyalandığından emin olun.';

  @override
  String get licenseErrorWrongDevice =>
      'Bu kod başka bir telefon için verilmiş. Yukarıda görünen istek kodunu gönderin.';

  @override
  String get licenseErrorExpired => 'Bu kodun süresi dolmuş.';

  @override
  String get licenseErrorOlder =>
      'Bu telefonda zaten daha yeni bir etkinleştirme var.';

  @override
  String get licenseBrowse => 'Verilerime göz at (salt okunur)';

  @override
  String get licenseClockWarning =>
      'Telefonun tarihi geri alınmış. Doğru tarih ve saati ayarlayın. O zamana kadar deneme ve lisans, bu telefonun gösterdiği en son tarihten sayılır.';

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
      other: '$days gün',
      one: '1 gün',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nInvoices,
      locale: localeName,
      other: '$invoices fiş',
      one: '1 fiş',
    );
    return 'Deneme sürümü — $_temp0 / $_temp1 kaldı';
  }

  @override
  String get licenseBannerLocked => 'Etkinleştirilmedi — satış kilitli';

  @override
  String get licenseNeededTitle => 'Etkinleştirme gerekli';

  @override
  String get licenseNeededSell => 'Souqi etkinleştirilene kadar satış kilitli.';

  @override
  String get licenseNeededPrint =>
      'Souqi etkinleştirilene kadar yazdırma ve paylaşma kilitli.';

  @override
  String get licenseNeededDebt =>
      'Souqi etkinleştirilene kadar yeni borç ve ödeme kaydı kilitli. Bakiyeler görüntülenebilir.';

  @override
  String get licenseActivatedTitle => 'Souqi etkinleştirildi';

  @override
  String get licenseActivatedText =>
      'Teşekkürler. Lisansınızın kapsadığı her şey artık açık.';

  @override
  String get invoiceTrialLine => 'Deneme sürümü';

  @override
  String get shopNameFromLicense =>
      'Etkinleştirmeden gelir. Buradan değiştirilemez.';

  @override
  String get auditLicenseActivate => 'Souqi etkinleştirildi';

  @override
  String get recoveryRequestIntro =>
      'Kurtarma kodunu da mı kaybettiniz? Bu telefonun istek kodunu geliştiriciye gönderin ve aldığınız sıfırlama kodunu girin:';

  @override
  String licenseBannerEnding(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Lisans $days gün sonra bitiyor',
      one: 'Lisans 1 gün sonra bitiyor',
      zero: 'Lisans bugün bitiyor',
    );
    return '$_temp0. Geliştiriciden yeni bir etkinleştirme kodu isteyin.';
  }

  @override
  String get printerDetecting => 'Yazıcı kontrol ediliyor…';

  @override
  String printerDetectedProfile(String model) {
    return 'Bilinen yazıcı ($model): denenmiş ayarları kullanılıyor.';
  }

  @override
  String printerDetectedAnswered(String language) {
    return 'Yazıcı yanıt verdi: $language.';
  }

  @override
  String get printerDetectedSilent =>
      'Yazıcı yanıt vermedi, bu yüzden Fiş (ESC/POS) kullanılıyor. Hiçbir şey yazdırılmazsa Etiket (TSPL) seçin.';

  @override
  String get printerDetectUnreachable =>
      'Yazıcıya şu anda ulaşılamadı. Dili ilk yazdırmada kontrol edilecek.';

  @override
  String get printerDetectButton => 'Yazıcının dilini algıla';

  @override
  String get diagAdvancedSubtitle =>
      'Kâğıt üzerindeki konum ve neredeyse hiçbir yazıcının gerek duymadığı ayarlar';

  @override
  String get auditBarcodeDedup =>
      'Mükerrer barkodlar temizlendi (uygulama güncellemesi)';

  @override
  String get aboutVersion => 'Sürüm';

  @override
  String get aboutBuildNumber => 'Derleme numarası';

  @override
  String get aboutSupportSection => 'Destek';

  @override
  String get errorLogShare => 'Hata günlüğünü paylaş';

  @override
  String get errorLogShareHint =>
      'Bu telefonda oluşan hataların, geliştiriciye göndermek için teknik ayrıntıları. Hiçbir şey kendiliğinden gönderilmez.';

  @override
  String get errorLogNone => 'Kayıtlı hata yok';

  @override
  String errorLogCount(String count) {
    return 'Kayıtlı hata: $count';
  }

  @override
  String get errorLogShareFailed => 'Paylaşım menüsü açılamadı.';

  @override
  String get startupFailedTitle => 'Souqi verilerini açamadı';

  @override
  String get startupFailedBody =>
      'Verileriniz silinmedi: hâlâ bu telefonda. Uygulamayı tamamen kapatıp yeniden açın veya Tekrar dene\'ye dokunun. Sürekli oluyorsa hata günlüğünü geliştiriciye gönderin.';

  @override
  String get startupFailedNewerData =>
      'Bu veriler, kurulu olandan daha yeni bir Souqi sürümüyle kaydedilmiş. Uygulamanın en son sürümünü kurun. Verileriniz hâlâ bu telefonda.';

  @override
  String get retry => 'Tekrar dene';

  @override
  String get loadErrorMessage =>
      'Bu sayfa yüklenemedi. Geri dönüp yeniden açın. Sürekli oluyorsa Ayarlar → Souqi hakkında bölümünden hata günlüğünü gönderin.';

  @override
  String get saleSaveFailed =>
      'Satış kaydedilemedi. Hiçbir şey kaydedilmedi ve sepet olduğu gibi duruyor. Tekrar deneyin; sürekli oluyorsa Ayarlar → Souqi hakkında bölümünden hata günlüğünü gönderin.';

  @override
  String get saveFailedGeneric =>
      'Kaydedilemedi. Hiçbir kayıt yapılmadı. Tekrar deneyin.';

  @override
  String get errorSeeLog =>
      'ayrıntılar hata günlüğünde (Ayarlar → Souqi hakkında)';

  @override
  String get currencyDecimalsLocked =>
      'Ondalık basamaklar değiştirilemez: bu para biriminde kayıtlı fiyat, fiş veya borç var ve bu tutarların her biri farklı okunurdu.';

  @override
  String get retentionConfirmTitle => 'Eski fişler silinsin mi?';

  @override
  String retentionConfirmMessage(
    int nCount,
    int nDays,
    String count,
    String days,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      nDays,
      locale: localeName,
      other: '$days günden',
      one: '1 günden',
    );
    String _temp1 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
    );
    return '$_temp0 eski $_temp1 şimdi silinecek ve bundan sonra eski fişler her gün silinecek. Bu işlem geri alınamaz. Ürünler, fiş numaralandırması ve satılan kart kodları korunur.';
  }

  @override
  String rateSuspicious(String entered, String current) {
    return '$entered, geçerli kurdan ($current) çok farklı. Virgül veya nokta ondalık ayırıcı olarak okunur: 13,500 değil 13500 yazın. $entered doğruysa Kaydet\'e tekrar dokunun.';
  }

  @override
  String get invoiceVoidMark => 'İPTAL';

  @override
  String get invoiceVoidedOnLabel => 'İptal tarihi';

  @override
  String invoiceVoidedOn(String date) {
    return '$date tarihinde iptal edildi';
  }

  @override
  String get invoiceVoidedSnack => 'Fiş iptal edildi';

  @override
  String get voidInvoice => 'Fişi iptal et';

  @override
  String voidInvoiceTitle(String no) {
    return 'Fiş $no iptal edilsin mi?';
  }

  @override
  String get voidReasonQuestion => 'İptal nedeni nedir?';

  @override
  String get voidReasonWrongItems => 'Yanlış ürün';

  @override
  String get voidReasonWrongPrice => 'Yanlış fiyat';

  @override
  String get voidReasonCustomerCancelled => 'Müşteri vazgeçti';

  @override
  String get voidReasonDuplicate => 'Mükerrer fiş';

  @override
  String get voidReasonOther => 'Diğer';

  @override
  String voidCodesQuestion(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fişteki $countString kart kodu',
      one: 'Fişteki kart kodu',
    );
    return '$_temp0';
  }

  @override
  String get voidCodesVoid => 'Kodları iptal et';

  @override
  String get voidCodesToStock => 'Stoğa geri al';

  @override
  String get voidCodesVoidHint =>
      'Yazdırılan veya teslim edilen kartlar için: bir daha asla satılamaz.';

  @override
  String get voidCodesToStockHint =>
      'Yalnızca müşteri kartları hiç almadıysa: yeniden satışa çıkar.';

  @override
  String get voidConfirmIntro => 'Şunlar olacak:';

  @override
  String get voidEffectKept =>
      'Fiş, İPTAL damgasıyla arşivde kalır. Numarası bir daha kullanılmaz.';

  @override
  String voidEffectDebt(String amount, String customer) {
    return '$amount tutarındaki borç, $customer hesabında ters kayıtla geri alınır.';
  }

  @override
  String voidEffectCredit(String amount) {
    return 'Müşterinin alacak bakiyesinden kullanılan $amount bakiyeye geri eklenir.';
  }

  @override
  String voidEffectCash(String amount) {
    return 'Müşteriye $amount geri verin.';
  }

  @override
  String voidEffectCodesVoid(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString kart kodu iptal edilir.',
      one: '1 kart kodu iptal edilir.',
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
      other: '$countString kart kodu stoğa geri döner.',
      one: '1 kart kodu stoğa geri döner.',
    );
    return '$_temp0';
  }

  @override
  String voidEffectRenewal(String account, String date) {
    return 'Hesap $account: yenileme geri alınır. Vadesi yeniden $date olur.';
  }

  @override
  String voidEffectRenewalNone(String account) {
    return 'Hesap $account: yenileme geri alınır. Yeniden vadesiz olur.';
  }

  @override
  String voidEffectRenewalKept(String account) {
    return 'Hesap $account: daha yeni bir yenileme geçerli, tarihleri aynı kalır.';
  }

  @override
  String get voidAlready => 'Bu fiş zaten iptal edilmiş.';

  @override
  String get voidHasReturns =>
      'Bu fişte iade var. İptal etmek yerine kalanını iade alın.';

  @override
  String voidTooOld(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Bu fiş $daysString günden eski',
      one: 'Bu fiş 1 günden eski',
    );
    return '$_temp0 ve artık iptal edilemez. Süre sınırı Ayarlar → Arşiv bölümünde.';
  }

  @override
  String get pinReasonVoid => 'Fişi iptal etmek için PIN\'i girin.';

  @override
  String get pinReasonReturn => 'İadeyi kaydetmek için PIN\'i girin.';

  @override
  String get pinReasonVoidAge =>
      'Fiş iptal süresini değiştirmek için PIN\'i girin.';

  @override
  String get pinReasonAdminAccess =>
      'Ayarlar, arşiv ve istatistikleri açmak için PIN\'i girin.';

  @override
  String get settingVoidAge => 'Fiş iptali';

  @override
  String get settingVoidAgeHint =>
      'Fiş, bu süreden eski değilse iptal edilebilir. İadede süre sınırı yoktur.';

  @override
  String get voidAgeNoLimit => 'Sınırsız';

  @override
  String get returnTitle => 'İade';

  @override
  String get returnsTitle => 'İadeler';

  @override
  String returnNoLabel(String no) {
    return 'İade no $no';
  }

  @override
  String returnFromInvoice(String no) {
    return 'Fiş $no üzerinden';
  }

  @override
  String get returnItems => 'Ürün iade al';

  @override
  String get returnItemsTitle => 'Ürün iadesi';

  @override
  String returnItemsHint(String no) {
    return 'Fiş no $no — bir satıra dokunup iade edilen miktarı yazın.';
  }

  @override
  String get returnNothingLeft => 'Bu fişteki her şey zaten iade edilmiş.';

  @override
  String get returnAll => 'Tümünü iade al';

  @override
  String returnLineLeft(String sold, String left) {
    return 'Satılan $sold · İade edilebilir $left';
  }

  @override
  String returnLineDone(String sold) {
    return 'Satılan $sold · tamamı iade edildi';
  }

  @override
  String get returnRefundTotal => 'İade tutarı';

  @override
  String get returnRefundMethod => 'İade şekli';

  @override
  String get refundMethodCash => 'Nakit';

  @override
  String get refundMethodDebt => 'Müşterinin borcundan düş';

  @override
  String get refundMethodCredit => 'Müşteri alacak bakiyesi';

  @override
  String get refundCashBack => 'Nakit iade';

  @override
  String get returnReasonOptional => 'Neden (isteğe bağlı)';

  @override
  String get returnConfirmTitle => 'İadeyi onaylayın';

  @override
  String get returnConfirmAction => 'İadeyi kaydet';

  @override
  String get returnChanged =>
      'Bu fiş bu arada değişti. Miktarları yeniden kontrol edin.';

  @override
  String get returnNotFound => 'Bu iade artık yok.';

  @override
  String get viewReturn => 'İade belgesi';

  @override
  String get continueAction => 'Devam';

  @override
  String deleteInvoiceHasReturns(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fişin $countString iade belgesi de birlikte silinir.',
      one: 'Fişin iade belgesi de birlikte silinir.',
    );
    return '$_temp0';
  }

  @override
  String get archiveStatusAll => 'Tümü';

  @override
  String get archiveStatusVoided => 'İptal edilenler';

  @override
  String get archiveHasReturns => 'İadesi var';

  @override
  String get archiveNoReturns => 'Bu dönemde iade yok.';

  @override
  String archiveReturnsCount(int n, String count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count iade',
      one: '1 iade',
    );
    return '$_temp0 · $total geri verildi';
  }

  @override
  String get statsNetSales => 'Net satış';

  @override
  String get statsSalesBeforeReturns => 'İade öncesi satış';

  @override
  String statsReturnsCount(String count) {
    return 'İadeler ($count)';
  }

  @override
  String get auditInvoiceVoid => 'Fiş iptal edildi';

  @override
  String get auditInvoiceReturn => 'İade kaydedildi';

  @override
  String get auditVoidAgeLimit => 'Fiş iptal süresi değiştirildi';

  @override
  String get auditAdminLockOn =>
      'Ayarlar, arşiv ve istatistikler için PIN açıldı';

  @override
  String get auditAdminLockOff =>
      'Ayarlar, arşiv ve istatistikler için PIN kapatıldı';

  @override
  String get adminRequirePinTitle => 'Ayarlar, arşiv ve istatistikler için PIN';

  @override
  String get adminRequirePinSubtitle =>
      'Bu üç ekran açılmadan önce PIN sorulur. Satışta asla sorulmaz.';

  @override
  String get adminLockedMessage => 'Bu ekran PIN ile korunuyor.';

  @override
  String get paymentQrSection => 'Ödeme QR kodu';

  @override
  String get paymentQrSwitch => 'Ödeme QR kodu yazdır';

  @override
  String get paymentQrSwitchHint =>
      'Müşterinin size para göndermek için taradığı QR kodu: bankanızın, cüzdanınızın veya ödeme uygulamanızın kodu.';

  @override
  String get paymentQrReplace => 'Değiştir';

  @override
  String get paymentQrRemove => 'Kaldır';

  @override
  String get paymentQrFromText =>
      'Resimden okundu: temiz ve net bir kod olarak yazdırılır';

  @override
  String get paymentQrFromImage => 'Resim olduğu gibi: okunmayabilir';

  @override
  String get paymentQrTooDense =>
      'Bu kod çok fazla metin içeriyor: bu kâğıtta kareleri çok küçük çıkar ve okunmayabilir.';

  @override
  String get paymentQrSourceTitle => 'QR kodu nerede?';

  @override
  String get paymentQrSourceGallery => 'Galeri';

  @override
  String get paymentQrSourceFile => 'Dosyalar';

  @override
  String get paymentQrSourceCamera => 'Fotoğraf çek';

  @override
  String get paymentQrConfirmTitle => 'Bu ödeme kodu kullanılsın mı?';

  @override
  String get paymentQrConfirmHint => 'Böyle yazdırılacak. Kodun içeriği:';

  @override
  String get paymentQrUse => 'Bu kodu kullan';

  @override
  String get paymentQrNotReadTitle => 'QR kodu okunamadı';

  @override
  String get paymentQrNotReadBody =>
      'Bu resimden QR kodu okunamadı. Kodun tamamının göründüğü daha net bir resim deneyin veya resmi olduğu gibi kullanın.';

  @override
  String get paymentQrUseImage => 'Resmi olduğu gibi kullan';

  @override
  String get paymentQrUseImageWarning =>
      'Yalnızca siyah beyaz yazdırılır ve okunmayabilir. Güvenmeden önce bir telefonla deneyin.';

  @override
  String get paymentQrChooseAnother => 'Başka resim seç';

  @override
  String get paymentQrNotAnImage => 'Bu dosya bir resim değil.';

  @override
  String get paymentQrPickError => 'Resim açılamadı.';

  @override
  String get paymentQrCaptionLabel => 'Kodun üstündeki satır';

  @override
  String get paymentQrNoteLabel => 'Kodun altındaki satır';

  @override
  String get paymentQrNoteHint => 'Örneğin banka adı veya hesap sahibi';

  @override
  String get paymentQrDefaultCaption => 'Ödemek için tarayın';

  @override
  String get paymentQrTextNone => 'Yok';

  @override
  String get paymentQrWhenLabel => 'Göründüğü yer';

  @override
  String get paymentQrWhenAlways => 'Her fişte';

  @override
  String get paymentQrWhenUnpaid =>
      'Yalnızca ödenecek tutar kaldıysa (veresiye / kısmi)';

  @override
  String get paymentQrOnReceipts => 'Tahsilat makbuzlarında da';

  @override
  String get paymentQrOnStatements => 'Hesap ekstrelerinde de';

  @override
  String get pinReasonPaymentQr => 'Ödeme QR kodunu değiştirme';

  @override
  String get paymentQrImageKind => 'resim';

  @override
  String get auditPaymentQrSet => 'Ödeme QR kodu ayarlandı';

  @override
  String get auditPaymentQrRemove => 'Ödeme QR kodu kaldırıldı';

  @override
  String get auditPaymentQrOn => 'Ödeme QR kodu açıldı';

  @override
  String get auditPaymentQrOff => 'Ödeme QR kodu kapatıldı';

  @override
  String get auditPaymentQrText => 'Ödeme QR kodu metni değiştirildi';

  @override
  String get contactsSection => 'İletişim numaraları';

  @override
  String get contactsSwitch => 'İletişim numaralarını yazdır';

  @override
  String get contactsHint =>
      'Telefon numarasıyla en fazla 3 isim, her biri bir satırda.';

  @override
  String get contactsEmpty => 'Henüz numara yok.';

  @override
  String get contactsAdd => 'Numara ekle';

  @override
  String get contactsMax => 'En fazla 3 numara.';

  @override
  String get contactsPositionLabel => 'Yazdırılacağı yer';

  @override
  String get contactsPositionHeader => 'Üst yazının altında';

  @override
  String get contactsPositionFooter => 'Alt yazının üstünde';

  @override
  String get contactMoveUp => 'Yukarı taşı';

  @override
  String get contactMoveDown => 'Aşağı taşı';

  @override
  String get contactAddTitle => 'İletişim numarası ekle';

  @override
  String get contactEditTitle => 'İletişim numarasını düzenle';

  @override
  String get contactNameLabel => 'Ad (isteğe bağlı)';

  @override
  String get contactPhoneLabel => 'Telefon numarası';

  @override
  String get contactPhoneInvalid => 'Telefon numarası girin';

  @override
  String get pendingItemInSale => 'Bu satışta yeni kalem';

  @override
  String productNameTaken(String name) {
    return 'Bu adda bir ürün zaten var: «$name»';
  }

  @override
  String get mergeDuplicatesTitle => 'Mükerrerleri birleştir';

  @override
  String get mergeDuplicatesHint =>
      'Yazım farkı yok sayıldığında adları aynı olan ürünler (ş/s, ç/c, ğ/g, ı/i, ö/o, ü/u; أ/ا, ة/ه, ى/ي, baştaki ال). Her grupta kalacak ürünü seçin: diğerlerinin barkodunu, kodunu, yıldızını ve müşteri paketlerini alır, diğerleri pasife alınır. Eski fişler aynen kalır.';

  @override
  String get mergeDuplicatesEmpty => 'Mükerrer ürün yok.';

  @override
  String get mergeKeep => 'Kalsın';

  @override
  String get mergeAction => 'Birleştir';

  @override
  String mergeTimesSold(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count× satıldı',
      zero: 'Hiç satılmadı',
    );
    return '$_temp0';
  }

  @override
  String mergeConfirmTitle(String name) {
    return '«$name» ürününde birleştirilsin mi?';
  }

  @override
  String mergeConfirmMessage(String name) {
    return 'Bu gruptaki diğer ürünler pasife alınır. Barkod, kod, yıldız ve müşteri paketleri, kendisinde yoksa «$name» ürününe geçer. Eski fişler değişmez.';
  }

  @override
  String mergeDone(String name) {
    return '«$name» ürününde birleştirildi';
  }

  @override
  String mergeBlockedStock(int n, String name, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kartı',
      one: '1 kartı',
    );
    return '«$name» ürününün stokta hâlâ $_temp0 var. Onu tutun veya önce kartlarını satın. Hiçbir şey birleştirilmedi.';
  }

  @override
  String get mergeFailed => 'Ürünler birleştirilemedi. Hiçbir şey değişmedi.';

  @override
  String get pinReasonMergeProducts =>
      'Mükerrer ürünleri birleştirmek için PIN\'i girin.';

  @override
  String get auditProductMerge => 'Mükerrer ürünler birleştirildi';

  @override
  String get scanBarcodeFrameHint =>
      'Barkodu çerçevenin içine alın ve telefonu sabit tutun. Netlemek için görüntüye dokunun; ortam karanlıksa ışığı açın.';

  @override
  String get scanTorchOn => 'Işığı aç';

  @override
  String get scanTorchOff => 'Işığı kapat';

  @override
  String get barcodeUnknownTitle => 'Bilinmeyen barkod';

  @override
  String get barcodeUnknownHint =>
      'Bu barkodlu ürün henüz yok. Çizgilerin altındaki rakamlarla karşılaştırın, sonra yeni ürüne ad verin veya kodu mevcut bir ürüne bağlayın.';

  @override
  String get barcodeNewProductName => 'Yeni ürünün adı';

  @override
  String get barcodeLinkExisting => 'Mevcut ürüne bağla';

  @override
  String get barcodeNewProduct => 'Yeni ürün';

  @override
  String get barcodeLinkPickTitle => 'Bu barkod hangi ürünün?';

  @override
  String get barcodeReplaceTitle => 'Barkod değiştirilsin mi?';

  @override
  String barcodeReplaceMessage(String name, String oldCode, String newCode) {
    return '“$name” ürününün barkodu zaten $oldCode. Bir ürünün yalnızca bir barkodu olabilir, ikisi birden tutulamaz.\n\n$newCode ile değiştirilsin mi?';
  }

  @override
  String get barcodeReplace => 'Değiştir';

  @override
  String barcodeBelongsTo(String code, String name) {
    return '$code barkodu zaten “$name” ürününe ait.';
  }

  @override
  String get productPickerHint => 'Ada veya koda göre ara';

  @override
  String get productPickerEmpty => 'Ürün bulunamadı';

  @override
  String get productPickerNoBarcode => 'Henüz barkod yok';

  @override
  String productPickerBarcode(String code) {
    return 'Barkod: $code';
  }

  @override
  String get newItemSavedWithBarcode => 'Bu barkodla ürün olarak kaydedilir';

  @override
  String get printerBusyRetrying =>
      'Yazıcı başka bir cihazla meşgul — tekrar deneniyor…';

  @override
  String get printCancelled => 'Yazdırma durduruldu.';

  @override
  String get keepPrinterConnectedLabel =>
      'Yazıcı bağlı kalsın (yalnızca tek telefon)';

  @override
  String get keepPrinterConnectedHint =>
      'Her yazdırmada yaklaşık bir saniye kazandırır. Bu yazıcıya birden fazla telefon yazdırıyorsa kapalı bırakın: bir telefon bağlantıyı tutarken diğerleri yazdıramaz.';

  @override
  String get licenseFeaturePriceLevels => 'Fiyat seviyeleri (toptan)';

  @override
  String get licenseFeaturePackages => 'Koli satışı (koli, paket…)';

  @override
  String get licenseFeatureA4 => 'A4 belgeler';

  @override
  String get shopTypeWholesale => 'Toptan';

  @override
  String get wholesaleSection => 'Toptan';

  @override
  String get wholesaleSwitchPriceLevels => 'Fiyat seviyeleri';

  @override
  String get wholesaleSwitchPriceLevelsHint =>
      'Perakende, toptan, distribütör: her biri için ayrı fiyat, her müşteri için varsayılan seviye ve özel fiyatlar.';

  @override
  String get wholesaleSwitchPackages => 'Koliler';

  @override
  String get wholesaleSwitchPackagesHint =>
      'Adetin yanında koli veya paketle de satın; her birinin kendi barkodu ve fiyatı olur.';

  @override
  String get wholesaleSwitchA4 => 'A4 belgeler';

  @override
  String get wholesaleSwitchA4Hint =>
      'Fişler, iadeler, makbuzlar ve hesap ekstreleri A4 sayfa (PDF) olarak.';

  @override
  String get wholesaleLevelsSettings => 'Fiyat seviyesi ayarları';

  @override
  String get customerLevelLabel => 'Fiyat seviyesi';

  @override
  String customerLevelNotInUse(String name) {
    return '$name (kullanılmıyor)';
  }

  @override
  String customerLevelLine(String name) {
    return 'Fiyat seviyesi: $name';
  }

  @override
  String get customerAddressLabel => 'Adres';

  @override
  String get customerAddressHint => 'A4 belgelere yazdırılır';

  @override
  String get specialPricesTitle => 'Özel fiyatlar';

  @override
  String get specialPricesNone => 'Özel fiyat yok';

  @override
  String specialPricesCount(String count) {
    return 'Özel fiyatlı ürün: $count';
  }

  @override
  String specialPricesPrecedence(String retail) {
    return 'Önce özel fiyat, sonra müşterinin fiyat seviyesi, sonra $retail gelir.';
  }

  @override
  String get specialPricesEmpty =>
      'Bu müşterinin özel fiyatı yok. Anlaşılan fiyattan aldığı bir ürün için ekleyin.';

  @override
  String get specialPriceAdd => 'Özel fiyat ekle';

  @override
  String get specialPricePickProduct => 'Ürün seçin';

  @override
  String get specialPriceDialogTitle => 'Özel fiyat';

  @override
  String get specialPriceUnitLabel => 'Birim veya koli';

  @override
  String get specialPriceBaseUnit => 'Ana birim';

  @override
  String get specialPriceRemove => 'Özel fiyatı kaldır';

  @override
  String specialPriceRemoveMessage(String name) {
    return '«$name» için bu müşterinin özel fiyatı kaldırılsın mı? Yeniden kendi seviyesinin fiyatını öder.';
  }

  @override
  String get specialPricePinReason => 'Müşterinin özel fiyatlarını değiştirme';

  @override
  String get specialPriceAuditSet => 'Özel fiyat belirlendi';

  @override
  String get specialPriceAuditRemove => 'Özel fiyat kaldırıldı';

  @override
  String get a4InvoiceTitle => 'Satış Belgesi';

  @override
  String get a4ColNo => '#';

  @override
  String get a4ColItem => 'Ürün';

  @override
  String get a4ColUnit => 'Birim';

  @override
  String get a4ColQty => 'Miktar';

  @override
  String get a4ColUnitPrice => 'Birim fiyat';

  @override
  String get a4ColTotal => 'Toplam';

  @override
  String get a4ColRefund => 'İade tutarı';

  @override
  String get a4ColDescription => 'Açıklama';

  @override
  String get a4AddressLabel => 'Adres';

  @override
  String get a4PriceLevelLabel => 'Fiyat seviyesi';

  @override
  String get a4PeriodLabel => 'Dönem';

  @override
  String get a4PrintedOnLabel => 'Yazdırma tarihi';

  @override
  String get a4CardCodesTitle => 'Kart kodları';

  @override
  String get a4ReceivedBy => 'Teslim alan';

  @override
  String get a4Seller => 'Satıcı';

  @override
  String get a4Print => 'Yazdır (A4)';

  @override
  String get a4PrintUnavailable =>
      'Bu telefonda yazdırma hizmeti yok. PDF dosyasını paylaşın veya kaydedin.';

  @override
  String get a4OutputNotice =>
      'A4 sayfa (PDF) olarak çıkar: telefonun yazdırma penceresinden herhangi bir WiFi veya USB yazıcıya. Aşağıda aynı içerik fiş şeridi olarak görünür.';

  @override
  String get a4SectionTitle => 'Belge biçimi';

  @override
  String get a4SectionHint =>
      'Termal: her zamanki gibi fiş yazıcısı ve fiş resmi. A4: telefonun yazdırma penceresinden herhangi bir WiFi veya USB yazıcı için PDF sayfası.';

  @override
  String get docFormatThermal => 'Termal';

  @override
  String get docFormatA4 => 'A4';

  @override
  String get docKindInvoice => 'Fişler';

  @override
  String get docKindReturn => 'İadeler';

  @override
  String get docKindReceipt => 'Tahsilat makbuzları';

  @override
  String get docKindStatement => 'Hesap ekstreleri';

  @override
  String get a4NotesSettingLabel => 'A4 fişlerdeki notlar';

  @override
  String get a4NotesSettingHint =>
      'Her A4 fişte toplamların altına yazdırılır: koşullar, banka bilgileri, iade koşulları.';

  @override
  String get a4SignatureLinesLabel => 'İmza alanları';

  @override
  String get a4SignatureLinesHint =>
      'A4 belgelerin sonunda “Teslim alan” ve “Satıcı”';

  @override
  String get a4SamplePrint => 'A4 örneği yazdır';

  @override
  String get showPriceLevelLabel => 'Fiyat seviyesini göster';

  @override
  String newItemAlsoRetail(String level, String retail) {
    return 'Fiyat «$level» içindir. «$retail» fiyatı olarak da ayarla';
  }

  @override
  String get salePriceLevel => 'Fiyat seviyesi';

  @override
  String get cartManualPrice => 'Elle fiyat';

  @override
  String get cartSpecialPrice => 'Özel fiyat';

  @override
  String get invoicePriceLevelLabel => 'Fiyat seviyesi';

  @override
  String get priceLevelsTitle => 'Fiyat seviyeleri';

  @override
  String priceLevelsIntro(String retail) {
    return 'Bir ürünün her seviyede fiyatı olabilir. $retail, her üründe bulunan fiyattır; başka bir seviyede fiyatı olmayan ürün $retail fiyatından veya o seviyenin kuralına göre satılır.';
  }

  @override
  String get priceLevelEditTitle => 'Fiyat seviyesi';

  @override
  String get priceLevelNameAr => 'Arapça ad';

  @override
  String get priceLevelNameEn => 'İngilizce ad';

  @override
  String get priceLevelAlwaysOn => 'Her zaman açık: her üründe bulunan fiyat';

  @override
  String get priceLevelRuleLabel =>
      'Bu seviyede fiyatı olmayan ürünün satış fiyatı';

  @override
  String priceLevelRuleSame(String retail) {
    return '$retail fiyatı';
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
  String get priceLevelRulePercent => 'Yüzde';

  @override
  String priceLevelRuleSummary(String rule) {
    return 'Kendi fiyatı yoksa: $rule';
  }

  @override
  String get priceLevelPinReason =>
      'Fiyat seviyelerini değiştirmek için PIN\'i girin.';

  @override
  String get priceLevelAuditChange => 'Fiyat seviyesi değiştirildi';

  @override
  String get priceLevelRoundingLabel => 'Hesaplanan fiyatları yuvarla';

  @override
  String get priceLevelRoundingHint =>
      'Uygulamanın kendi hesapladığı fiyatlar için: fiyat seviyesi kuralı ve birim fiyat × miktar olarak fiyatlanan koli.';

  @override
  String get priceLevelPricesTitle => 'Seviyeye göre fiyatlar';

  @override
  String priceLevelPriceLabel(String level) {
    return '$level fiyatı';
  }

  @override
  String priceLevelEmptyFallback(String price) {
    return 'Boş = $price';
  }

  @override
  String get packagesTitle => 'Koliler';

  @override
  String get packagesHint =>
      'Aynı ürünü koli, paket veya kutuyla satın — her birinin kendi barkodu ve fiyatı olur.';

  @override
  String get packageAdd => 'Koli ekle';

  @override
  String get packageEditTitle => 'Koli';

  @override
  String get packageNeedsUnit =>
      'Önce ürünün birimini seçin: koli bu birimle sayılır.';

  @override
  String packageLimitReached(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Bir ürünün en fazla $count kolisi olabilir',
    );
    return '$_temp0';
  }

  @override
  String get packageUnitLabel => 'Koli birimi (koli, paket, kutu)';

  @override
  String get packageUnitNew => 'Yeni birim';

  @override
  String get packageUnitTaken => 'Bu ürünün bu birimde bir kolisi zaten var';

  @override
  String get packageUnitIsBase =>
      'Aşağıdaki kolilerden biri bu birimin adını taşıyor';

  @override
  String packageFactorLabel(String unit) {
    return 'Birinde kaç $unit var';
  }

  @override
  String get packageFactorInvalid =>
      'Sıfırdan büyük bir miktar girin (en fazla 3 ondalık)';

  @override
  String get packageBarcodeLabel => 'Koli barkodu (isteğe bağlı)';

  @override
  String packageBarcodeTaken(String owner) {
    return 'Bu barkod «$owner» ürününe ait';
  }

  @override
  String get packageBarcodeSameProduct =>
      'Bu barkod zaten bu üründe veya başka bir kolisinde var';

  @override
  String get packagePriceTitle => 'Koli fiyatı';

  @override
  String get packagePriceComputed => 'Birim fiyat × miktar';

  @override
  String get packagePriceOwn => 'Kendi fiyatı';

  @override
  String get packageRoundPrice => 'Hesaplanan fiyatı yuvarla';

  @override
  String packageRoundNoStep(String code) {
    return '$code için yuvarlama adımı ayarlanmamış (Para birimleri → Para birimini düzenle)';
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
    return '$example · fiyat $price';
  }

  @override
  String get packageMoveUp => 'Yukarı taşı';

  @override
  String get packageMoveDown => 'Aşağı taşı';

  @override
  String get packageRemove => 'Koliyi kaldır';

  @override
  String get bulkLevelTitle => 'Hangi fiyat';

  @override
  String get bulkLevelHintRetailPackages =>
      'Kolilere verilen fiyatları da değiştirir. Birim fiyat × miktar olarak fiyatlanan koli, ürününü izler.';

  @override
  String bulkLevelHintOther(String level, String retail) {
    return 'Yalnızca $level için belirlenen fiyatları değiştirir. $level fiyatı olmayan ürün $retail fiyatını izler.';
  }

  @override
  String bulkLevelApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count fiyata',
      one: '1 fiyata',
    );
    return '$_temp0 uygula';
  }

  @override
  String bulkLevelApplied(String count) {
    return 'Yeni fiyatlar kaydedildi: $count';
  }

  @override
  String bulkLevelLast(String level) {
    return 'Fiyat seviyesi: $level';
  }

  @override
  String get packagesRemoveTitle => 'Koliler kaldırılsın mı?';

  @override
  String packagesRemoveBody(String count) {
    return 'Bu ürünün kolileri var ($count). Kart / hizmet kolisiz satılır: böyle kaydederseniz koliler, barkodları ve fiyatlarıyla birlikte kaldırılır.';
  }

  @override
  String get packagesRemoveConfirm => 'Kaldır ve kaydet';

  @override
  String get docTitleThermalDefault => 'Bilgi Fişi';

  @override
  String get docTitleA4Default => 'Satış Belgesi';

  @override
  String get legalFooterDefault => 'Bilgi Fişi — Mali değeri yoktur';

  @override
  String get taxNameDefault => 'KDV';

  @override
  String get legalTaxOfficeLabel => 'Vergi Dairesi';

  @override
  String get legalTaxNumberLabel => 'VKN/TCKN';

  @override
  String get legalTaxNumberField => 'Vergi numarası (VKN / TCKN)';

  @override
  String get legalMersisLabel => 'MERSİS No';

  @override
  String get legalTradeRegistryLabel => 'Ticaret Sicil No';

  @override
  String get legalAddressLabel => 'Adres';

  @override
  String percentValue(String value) {
    return '%$value';
  }

  @override
  String taxBaseLine(String rate) {
    return 'Matrah $rate';
  }

  @override
  String taxAmountLine(String name, String rate) {
    return '$name $rate';
  }

  @override
  String taxTotalLine(String name) {
    return 'Toplam $name';
  }

  @override
  String get legalSettingsTitle => 'Yasal bilgiler ve vergi';

  @override
  String get legalSettingsSubtitle =>
      'Belge başlıkları, yasal alt bilgi, vergi kimliği, KDV';

  @override
  String get legalNotOfficialNote =>
      'Souqi belgeleri resmî mali belge değildir; mali müşavirinize danışın.';

  @override
  String get legalTextsLanguage => 'Şu dildeki fişlerin metinleri';

  @override
  String get legalTextsLanguageHint =>
      'Aşağıdaki her metin, her fiş dili için ayrı saklanır.';

  @override
  String get legalTitlesSection => 'Belge başlığı';

  @override
  String get legalTitleThermal => 'Termal fiş';

  @override
  String get legalTitleA4 => 'A4 belge';

  @override
  String get legalTitlesHint =>
      'Souqi resmî e-Fatura / e-Arşiv belgesi düzenlemez. Bunu ima etmeyen bir başlık seçin.';

  @override
  String get legalFooterSection => 'Yasal alt bilgi';

  @override
  String get legalFooterSwitch => 'Yasal alt bilgi satırını yazdır';

  @override
  String get legalFooterSwitchHint =>
      'Fişlerde ve iade belgelerinde. Türkçe fişlerde varsayılan olarak açıktır.';

  @override
  String get legalFooterText => 'Alt bilgi metni';

  @override
  String get legalFooterPinReason => 'Yasal alt bilgiyi değiştirme';

  @override
  String get legalIdentitySection => 'İşletme bilgileri';

  @override
  String get legalIdentityHint =>
      'Hepsi isteğe bağlıdır. Doldurduklarınız dükkân adının altına yazdırılır.';

  @override
  String get legalTextNone => 'Yazdırılmaz';

  @override
  String get legalTextEmptyHint =>
      'Hiçbir şey yazdırılmaması için boş bırakın.';

  @override
  String get faturaWarningTitle => 'Resmî fatura değildir';

  @override
  String get faturaWarningMessage =>
      'Souqi resmî e-Fatura veya e-Arşiv belgesi düzenlemez. Bu uygulamadan çıkan “Fatura” başlıklı bir belge resmî fatura değildir. Bu başlığı kullanmadan önce mali müşavirinize danışın.';

  @override
  String get faturaWarningOk => 'Anladım';

  @override
  String get auditLegalFooterChange => 'Yasal alt bilgi değiştirildi';

  @override
  String get taxSection => 'Vergi (KDV)';

  @override
  String get taxSwitch => 'Fişlerde KDV göster';

  @override
  String get taxSwitchHint =>
      'Her fişte oran bazında matrah ve KDV gösterilir. Kapalıyken fişler eskisi gibi yazdırılır.';

  @override
  String get taxNameLabel => 'Belgelerde verginin adı';

  @override
  String get taxPricesInclude => 'Fiyatlara KDV dahil';

  @override
  String get taxPricesIncludeOn =>
      'Girdiğiniz fiyat, müşterinin ödediği tutardır.';

  @override
  String get taxPricesIncludeOff => 'KDV, fiyatlarınızın üzerine eklenir.';

  @override
  String get taxDefaultRate => 'Varsayılan oran';

  @override
  String get taxDefaultRateHint =>
      'Kendi oranı olmayan ürünler için. Bir ürünün oranı ürün formundan belirlenir.';

  @override
  String get taxRatesLabel => 'Oranlar';

  @override
  String get taxRatesHint => 'Bir ürüne verilebilecek oranlar.';

  @override
  String get taxAddRate => 'Oran ekle';

  @override
  String get taxRateFieldLabel => 'Oran';

  @override
  String get taxRateInvalid => '0 ile 100 arasında bir oran girin';

  @override
  String get productTaxRateLabel => 'KDV oranı';

  @override
  String productTaxRateDefault(String rate) {
    return 'Varsayılan ($rate)';
  }

  @override
  String get productTaxRateHintIncluded => 'Fiyata bu KDV dahildir.';

  @override
  String get productTaxRateHintExcluded => 'Bu KDV fiyata eklenir.';

  @override
  String statsSalesExTax(String name) {
    return '$name hariç net satış';
  }

  @override
  String statsTaxTotal(String name) {
    return 'Satışlardaki $name';
  }

  @override
  String get regionTitle => 'Bölge';

  @override
  String get regionSubtitle => 'Ülke, sayı ve tarih biçimi, haftanın ilk günü';

  @override
  String get regionCountryLabel => 'Ülke';

  @override
  String get regionPresetNote =>
      'Ülke seçimi yalnızca varsayılanları doldurur. Her birini istediğiniz zaman değiştirebilirsiniz.';

  @override
  String get countrySyria => 'Suriye';

  @override
  String get countryTurkey => 'Türkiye';

  @override
  String get countryOther => 'Diğer';

  @override
  String regionApplyTitle(String country) {
    return '$country varsayılanları kullanılsın mı?';
  }

  @override
  String get regionApplyMessage =>
      'Uygulama dili, fiş dili, tarih biçimi, haftanın ilk günü ve telefon ülke kodu bu ülkede alışılmış olana göre ayarlanır. Ana para birimi yalnızca dükkânda henüz ürün, satış veya borç yoksa değiştirilir.\n\nKaydettiğiniz hiçbir şey değişmez; her ayarı sonradan değiştirebilirsiniz.';

  @override
  String get regionApplyButton => 'Varsayılanları kullan';

  @override
  String regionCurrencyKept(String code) {
    return 'Ana para birimi $code olarak kaldı: dükkânda ürün, satış veya borç varken değiştirilemez.';
  }

  @override
  String get regionFormatsSection => 'Sayılar ve tarihler';

  @override
  String get regionNumberFormat => 'Sayı biçimi';

  @override
  String get regionNumberFormatHint =>
      'Otomatik, dile göre belirlenir: ekranlarda uygulama dili, belgelerde fiş dili. Yazarken hem 1.250,50 hem 1250.50 anlaşılır.';

  @override
  String get regionDateFormat => 'Tarih biçimi';

  @override
  String get regionWeekStart => 'Haftanın ilk günü';

  @override
  String get regionWeekStartHint =>
      'Arşiv ve istatistiklerdeki “Bu hafta” için kullanılır.';

  @override
  String regionAutomatic(String sample) {
    return 'Otomatik ($sample)';
  }

  @override
  String get debugExportTranslations => 'Çevirileri dışa aktar';

  @override
  String debugExportTranslationsHint(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$count metin tek bir CSV dosyasında: anahtar, Arapça, İngilizce, Türkçe',
    );
    return '$_temp0';
  }

  @override
  String get debugExportTranslationsFailed => 'Çeviriler dışa aktarılamadı';

  @override
  String get licenseFeatureProfit => 'Kâr ve giderler';

  @override
  String get licenseFeatureDailySummary => 'Günlük özet';

  @override
  String get auditCostBulkChange => 'Maliyetler toplu değiştirildi';

  @override
  String get auditCostBulkUndo => 'Toplu maliyet değişikliği geri alındı';

  @override
  String get auditExpenseEdit => 'Gider düzenlendi';

  @override
  String get auditExpenseDelete => 'Gider silindi';

  @override
  String get auditArchiveYear => 'Eski fişler arşivlendi';

  @override
  String get auditDailySummaryOn => 'Günlük özet açıldı';

  @override
  String get auditDailySummaryOff => 'Günlük özet kapatıldı';

  @override
  String auditDetailWas(String amount) {
    return 'önceki: $amount';
  }

  @override
  String get expenseCategoryRent => 'Kira';

  @override
  String get expenseCategoryElectricity => 'Elektrik';

  @override
  String get expenseCategorySalaries => 'Maaşlar';

  @override
  String get expenseCategoryTransport => 'Nakliye';

  @override
  String get expenseCategoryOther => 'Diğer';

  @override
  String get profitTitle => 'Kâr';

  @override
  String get profitOpenReport => 'Kâr raporu';

  @override
  String get profitSectionOverview => 'Özet';

  @override
  String get profitSectionProducts => 'Ürünler';

  @override
  String get profitSectionCustomers => 'Müşteriler';

  @override
  String get profitSectionBelowCost => 'Maliyetin altında satılanlar';

  @override
  String get profitNetSales => 'Net satış';

  @override
  String get profitNetSalesHint => 'İndirim ve iadelerden sonra, vergi hariç.';

  @override
  String get profitCogs => 'Satılan malın maliyeti';

  @override
  String get profitGross => 'Brüt kâr';

  @override
  String get profitMargin => 'Kâr marjı';

  @override
  String profitMarginValue(String percent) {
    return 'Marj $percent';
  }

  @override
  String get profitExpenses => 'Giderler';

  @override
  String get profitNet => 'Net kâr';

  @override
  String get profitNetHint => 'Brüt kârdan dönemin giderleri düşülür.';

  @override
  String profitCoverage(String percent) {
    return 'Kâr, satışların $percent kadarını kapsıyor. Maliyeti olmayan ürünler hesaba katılmadı.';
  }

  @override
  String get profitNoCost =>
      'Bu dönemde satılanların maliyeti bilinmiyor. Kârı görmek için ürünlerinizin maliyetini girin.';

  @override
  String get profitArchivedNote => 'Arşivlenen günler dahil.';

  @override
  String get profitStatsArchivedNote =>
      'Arşivlenen günler dahil. Ürün ve müşteri tabloları yalnızca bu telefonda duran fişleri sayar.';

  @override
  String get profitByDay => 'Günlere göre';

  @override
  String get profitByMonth => 'Aylara göre';

  @override
  String get profitByKind => 'Türe göre';

  @override
  String get profitMostProfitable => 'En kârlı ürünler';

  @override
  String get profitSortProfit => 'Kâr';

  @override
  String get profitSortMargin => 'Marj';

  @override
  String get profitSortSales => 'Satış';

  @override
  String get profitCostUnknown => 'Maliyet bilinmiyor';

  @override
  String profitRowSales(String amount) {
    return 'Satış $amount';
  }

  @override
  String profitRowCost(String amount) {
    return 'Maliyet $amount';
  }

  @override
  String profitRowCovers(String percent) {
    return 'kâr, satışının $percent kadarını kapsıyor';
  }

  @override
  String get profitNoBelowCost => 'Bu dönemde maliyetinin altında satış yok.';

  @override
  String get profitBelowCostHint =>
      'Fiş indirimindeki payı düşüldükten sonra ve vergi hariç, maliyetinden az kazandıran satırlar.';

  @override
  String profitBelowEarned(String amount) {
    return 'Gelir $amount';
  }

  @override
  String profitBelowLoss(String amount) {
    return 'Zarar $amount';
  }

  @override
  String get profitInvoiceShow => 'Kârı göster';

  @override
  String get profitInvoiceTitle => 'Bu fişin kârı';

  @override
  String get profitInvoiceNoData =>
      'Maliyet verisi yok: bu fiş, kâr takibi başlamadan önce kaydedildi.';

  @override
  String get profitInvoiceVoided => 'İptal edilen fişin kârı yoktur.';

  @override
  String profitInvoiceUnknownLines(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Maliyeti olmayan $count satır hesaba katılmadı',
      one: 'Maliyeti olmayan 1 satır hesaba katılmadı',
    );
    return '$_temp0';
  }

  @override
  String get profitInvoiceAfterReturns => 'İadelerden sonra.';

  @override
  String get profitMonthNetTitle => 'Bu ayın net kârı';

  @override
  String get profitChartTitle => 'Aylara göre net kâr';

  @override
  String get profitChartHint => 'Son on iki ay. Bir aya dokunun.';

  @override
  String get expensesTitle => 'Giderler';

  @override
  String get expenseAdd => 'Gider ekle';

  @override
  String get expenseRecordMenu => 'Gider kaydet';

  @override
  String get expenseEditTitle => 'Gideri düzenle';

  @override
  String get expenseCategoryLabel => 'Kategori';

  @override
  String get expenseFromDrawer => 'Kasadan ödendi';

  @override
  String get expenseFromDrawerHint => 'Günün kasada beklenen nakdinden düşülür';

  @override
  String get expenseDrawerMark => 'Kasadan';

  @override
  String get expenseSaved => 'Gider kaydedildi';

  @override
  String get expenseDeleted => 'Gider silindi';

  @override
  String get expenseDeleteTitle => 'Bu gider silinsin mi?';

  @override
  String expenseDeleteMessage(String category, String amount) {
    return '$category — $amount. Silme işlemi etkinlik günlüğüne yazılır.';
  }

  @override
  String get expensePinReasonEdit => 'Bir gideri düzenlemek için PIN\'i girin.';

  @override
  String get expensePinReasonDelete => 'Bir gideri silmek için PIN\'i girin.';

  @override
  String expenseRateNeeded(String code) {
    return 'Önce $code kurunu girin (Ayarlar → Para birimleri)';
  }

  @override
  String get expenseNoneInPeriod => 'Bu dönemde gider yok';

  @override
  String get expenseTotalLabel => 'Toplam gider';

  @override
  String expenseDrawerTotal(String amount) {
    return 'Kasadan: $amount';
  }

  @override
  String get expenseByCategory => 'Kategoriye göre';

  @override
  String get expensePrevMonth => 'Önceki ay';

  @override
  String get expenseNextMonth => 'Sonraki ay';

  @override
  String get expenseChooseDates => 'Tarih seç';

  @override
  String get expenseThisMonth => 'Bu ay';

  @override
  String get expenseCategoriesTitle => 'Gider kategorileri';

  @override
  String get expenseCategoryAdd => 'Kategori ekle';

  @override
  String get expenseCategoryRename => 'Yeniden adlandır';

  @override
  String get expenseCategoryNameLabel => 'Kategori adı';

  @override
  String get expenseCategoryNameRequired => 'Bir ad girin';

  @override
  String get expenseCategoryNameExists => 'Bu adda bir kategori zaten var';

  @override
  String expenseCategoryPresetHint(String name) {
    return 'Hazır adı ($name) kullanmak için boş bırakın';
  }

  @override
  String get expenseCategoryHidden => 'Gizli';

  @override
  String expenseCategoryDeleteTitle(String name) {
    return '\"$name\" silinsin mi?';
  }

  @override
  String get expenseCategoryInUseTitle => 'Bu kategori kullanılıyor';

  @override
  String get expenseCategoryInUseMessage =>
      'Bu kategoride gider olduğu için silinemez. Gizleyebilirsiniz: yeni giderlerde artık önerilmez.';

  @override
  String get expenseCategoryHide => 'Gizle';

  @override
  String get expenseRecurringTitle => 'Aylık giderler';

  @override
  String get expenseRecurringAdd => 'Aylık gider ekle';

  @override
  String get expenseRecurringEdit => 'Aylık gideri düzenle';

  @override
  String get expenseRecurringEmpty =>
      'Aylık gider yok. Kirayı veya maaşları ekleyin, Souqi her ay hatırlatsın — kendiliğinden hiçbir şey kaydetmez.';

  @override
  String get expenseRecurringDayLabel => 'Ayın günü';

  @override
  String get expenseRecurringDayHint =>
      'Daha kısa aylarda ayın son günü geçerli olur.';

  @override
  String expenseRecurringLine(String day, String amount) {
    return 'Her ayın $day. günü · $amount';
  }

  @override
  String get expenseRecurringActive => 'Her ay hatırlat';

  @override
  String get expenseRecurringPaused => 'Duraklatıldı';

  @override
  String get expenseRecurringSaved => 'Aylık gider kaydedildi';

  @override
  String get expenseRecurringDeleteTitle => 'Bu aylık gider silinsin mi?';

  @override
  String get expenseRecurringDeleteMessage =>
      'Bundan kaydedilmiş giderler kalır.';

  @override
  String get expenseDueTitle => 'Zamanı gelen aylık giderler';

  @override
  String expenseDueLine(String category, String amount) {
    return '$category — $amount bu ay ödenecek';
  }

  @override
  String get expenseDueRecord => 'Kaydet';

  @override
  String get expenseDueChange => 'Tutarı değiştir';

  @override
  String expenseDueRecorded(String category) {
    return '$category kaydedildi';
  }

  @override
  String expenseDueCount(String count) {
    return 'Zamanı gelen aylık gider: $count';
  }

  @override
  String get expenseDueOpen => 'Aç';

  @override
  String get costLabel => 'Maliyet';

  @override
  String get costHelper =>
      'İsteğe bağlı — bir birimin size maliyeti. Kâr raporlarında kullanılır; bilmiyorsanız boş bırakın.';

  @override
  String get costCurrencyLabel => 'Maliyet para birimi';

  @override
  String get costInvalid => 'Bir maliyet girin veya boş bırakın';

  @override
  String get costHidden => 'Maliyet gizli';

  @override
  String get costShow => 'Göster';

  @override
  String get costUnknown => 'Maliyet bilinmiyor';

  @override
  String get costBelowPrice => 'Fiyat bu maliyetin altında';

  @override
  String costProfitHint(String amount, String percent) {
    return 'Birim başına kâr: $amount ($percent)';
  }

  @override
  String get costPackageLabel => 'Bir paketin maliyeti';

  @override
  String costPackageHelper(String currency) {
    return '$currency olarak. Boş bırakırsanız birim maliyet × miktar sayılır.';
  }

  @override
  String costPackageEmptyFallback(String amount) {
    return 'Boş = $amount (birim maliyet × miktar)';
  }

  @override
  String get costBelowWarning => 'Maliyetin altında';

  @override
  String get costSettingsSwitchHint =>
      'Maliyet fiyatları, kâr raporları ve dükkân giderleri. Kapalıyken hiçbiri gösterilmez.';

  @override
  String get costSettingsWarn => 'Maliyetin altında satışta uyar';

  @override
  String get costSettingsWarnHint =>
      'Satış ekranında satırda sessiz bir not. Satışı asla durdurmaz.';

  @override
  String get costBulkTitle => 'Maliyetleri değiştir';

  @override
  String get costBulkHint =>
      'Kayıtlı maliyetleri artırır veya azaltır; örneğin tedarikçi fiyatları değişince. Yapılmış satışlar kaydedildikleri maliyetle kalır.';

  @override
  String get costBulkScopeCurrency =>
      'Maliyeti tek bir para biriminde olan ürünler';

  @override
  String get costBulkRounding => 'Yeni maliyetleri yuvarla';

  @override
  String costBulkPreviewCount(String changing, String total) {
    return '$total maliyetten $changing tanesi değişiyor';
  }

  @override
  String costBulkWithoutCost(String count) {
    return 'Maliyeti olmayan (olduğu gibi kalır): $count';
  }

  @override
  String get costBulkNone =>
      'Bu seçimde henüz maliyeti olan ürün yok. Önce ürün sayfasından maliyet girin.';

  @override
  String costBulkApply(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count maliyete',
      one: '1 maliyete',
    );
    return '$_temp0 uygula';
  }

  @override
  String costBulkApplied(String count) {
    return 'Yeni maliyetler kaydedildi: $count';
  }

  @override
  String get costBulkFailed =>
      'Maliyetler değiştirilemedi. Hiçbir şey değişmedi.';

  @override
  String costBulkLast(String percent, String count) {
    return 'Son değişiklik: $percent · maliyet: $count';
  }

  @override
  String costBulkUndone(String count) {
    return 'Eski maliyetler geri geldi: $count';
  }

  @override
  String costBulkUndoneSkipped(String restored, String skipped) {
    return 'Eski maliyetler geri geldi: $restored. Sonradan yeniden değiştiği için olduğu gibi bırakılan: $skipped';
  }

  @override
  String get costPinReasonBulk =>
      'Çok sayıda maliyeti birden değiştirmek için PIN\'i girin.';

  @override
  String get priceCheckTitle => 'Fiyat sorgulama';

  @override
  String get priceCheckSettingHint =>
      'Ürünü satmadan fiyatlarını görmek için okutun veya adını yazın: ana ekranda bir kutu ve satış menüsünde bir seçenek';

  @override
  String get priceCheckSearchHint => 'Okutun ya da ad veya kod yazın';

  @override
  String get priceCheckIdle => 'Fiyatını görmek için ürünü okutun';

  @override
  String get priceCheckIdleHint => 'Bu ekrandan satış yapılmaz.';

  @override
  String priceCheckNotFound(String query) {
    return '$query için ürün bulunamadı';
  }

  @override
  String get priceCheckNoPrice => 'Fiyat girilmemiş';

  @override
  String get priceCheckAllPrices => 'Tüm fiyatlar';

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
    return '$name için fiyat';
  }

  @override
  String priceCheckCustomerLevel(String level) {
    return 'Fiyat seviyesi: $level';
  }

  @override
  String get priceCheckCounterMode => 'Fiyat gör modu';

  @override
  String get priceCheckCounterStartMessage =>
      'Bu telefon tam ekranda yalnızca fiyat gösterir — tezgâhtaki müşteriler için. Çıkış\'a dokunana kadar uygulamanın başka hiçbir yeri açılamaz.';

  @override
  String get priceCheckCounterStartPin => 'Çıkarken PIN sorulur.';

  @override
  String get priceCheckCounterStart => 'Başlat';

  @override
  String get priceCheckCounterExit => 'Çıkış';

  @override
  String get priceCheckExitPinReason =>
      'Fiyat gör modundan çıkmak için PIN\'i girin.';

  @override
  String get priceCheckCounterPrompt => 'Fiyatı görmek için barkodu okutun';

  @override
  String get priceCheckScanCamera => 'Kamerayla okut';

  @override
  String get dailySummaryTitle => 'Günlük özet';

  @override
  String get dailySummaryToday => 'Bugün';

  @override
  String dailySummaryNoticeText(
    String day,
    String sales,
    String profit,
    String cash,
  ) {
    return '$day: satış $sales, kâr $profit, kasa $cash';
  }

  @override
  String dailySummaryNoticeTextNoProfit(String day, String sales, String cash) {
    return '$day: satış $sales, kasa $cash';
  }

  @override
  String get dailySummarySales => 'Satış';

  @override
  String get dailySummaryReturns => 'İadeler';

  @override
  String get dailySummaryNetSales => 'Net satış';

  @override
  String get dailySummaryInvoices => 'Fiş sayısı';

  @override
  String get dailySummaryGrossProfit => 'Brüt kâr';

  @override
  String dailySummaryMargin(String percent) {
    return 'Marj %$percent';
  }

  @override
  String dailySummaryProfitCoverage(String percent) {
    return 'Kâr, satışların %$percent kadarını kapsıyor';
  }

  @override
  String get dailySummaryProfitUnknown => 'Maliyet bilinmiyor';

  @override
  String get dailySummaryExpenses => 'Giderler';

  @override
  String get dailySummaryExpectedCash => 'Kasada beklenen nakit';

  @override
  String get dailySummaryCashSales => 'Nakit satış';

  @override
  String get dailySummaryCashPayments => 'Nakit veresiye tahsilatı';

  @override
  String get dailySummaryCashRefunds => 'Nakit iadeler';

  @override
  String get dailySummaryCashExpenses => 'Kasadan ödenen giderler';

  @override
  String get dailySummaryCashHint =>
      'Nakit satış − nakit iadeler − kasadan ödenen giderler + nakit veresiye tahsilatı. Kasayı sayın ve karşılaştırın.';

  @override
  String get dailySummaryDebts => 'Veresiye';

  @override
  String get dailySummaryNewDebt => 'Yeni veresiye';

  @override
  String get dailySummaryCollected => 'Tahsilat';

  @override
  String get dailySummaryTopProducts => 'En çok satanlar';

  @override
  String get dailySummaryNoSales => 'Bu gün satış yok';

  @override
  String get dailySummaryLoadFailed => 'Özet yüklenemedi';

  @override
  String get dailySummaryShare => 'Paylaş';

  @override
  String get dailySummaryShareText => 'Metin olarak paylaş';

  @override
  String get dailySummaryShareImage => 'Resim olarak paylaş';

  @override
  String get dailySummaryPreviousDay => 'Önceki gün';

  @override
  String get dailySummaryNextDay => 'Sonraki gün';

  @override
  String get dailySummarySettingTitle => 'Günlük özet bildirimi';

  @override
  String dailySummarySettingOn(String time) {
    return 'Her gün $time: satış, kâr ve kasa';
  }

  @override
  String dailySummarySettingOnNoProfit(String time) {
    return 'Her gün $time: satış ve kasa';
  }

  @override
  String get dailySummarySettingOff => 'Kapalı';

  @override
  String get dailySummarySettingHint =>
      'Kilit ekranında yalnızca başlık görünür. Hiçbir yere bir şey gönderilmez.';

  @override
  String get dailySummarySettingTime => 'Saat';

  @override
  String get dailySummarySettingTimeHint =>
      'Özet, günlük veresiye raporu ve otomatik yedekleme için tek saat.';

  @override
  String get dailySummaryOpenToday => 'Bugünün özetini aç';

  @override
  String get dailySummaryPinReason =>
      'Özet, dükkânın satışını, kârını ve kasasını gösterir. PIN girin.';

  @override
  String get expenseCategoryRequired => 'Bir kategori seçin';

  @override
  String get expenseCategoryShown => 'Yeni giderlerde önerilir';

  @override
  String get demoBanner => 'DEMO MODU';

  @override
  String get demoBannerLeave => 'Verilerime dön';

  @override
  String get demoPaperMark => 'DEMO';

  @override
  String get demoPaperLine => 'Demo modu — gerçek belge değildir';

  @override
  String get demoTileTitle => 'Demo modu';

  @override
  String get demoTileHint =>
      'Uygulamayı örnek verilerle deneyin. Kendi verilerinize dokunulmaz.';

  @override
  String get demoTileLeave => 'Demo modundan çık';

  @override
  String get demoTileLeaveHint => 'Kendi verilerinize dönün.';

  @override
  String get demoSheetIntro =>
      'Bir yıllık örnek satış, müşteri, veresiye ve gider içeren ayrı bir demo dükkânı açılır. Orada yaptığınız hiçbir şey saklanmaz; gerçek verileriniz olduğu gibi kalır.';

  @override
  String get demoSheetStart => 'Demoyu başlat';

  @override
  String get demoSheetPreparing => 'Demo dükkânı hazırlanıyor…';

  @override
  String get demoStartFailed => 'Demo başlatılamadı.';

  @override
  String get demoLicenseButton => 'Demoyu dene';

  @override
  String get demoSettingsNote =>
      'Demo modunda yedekleme, etkinleştirme, arşivleme ve günlük raporlar kapalıdır.';

  @override
  String get archiveYearTitle => 'Eski yılları arşivle';

  @override
  String get archiveYearTileHint =>
      'Geçmiş bir yılın fişlerini şifreli bir dosyaya taşıyın veya bir arşiv dosyası açın';

  @override
  String get archiveYearIntro =>
      'Arşivleme, geçmiş bir yılın fişlerini iadeleriyle birlikte şifreli bir dosyaya yazar ve sonra bu telefondan kaldırır; uygulama hafif kalır. Borçlar, müşteriler, ürünler ve satılan kartlar asla silinmez; arşivlenen günlerin toplamları istatistiklerde ve kârda kalır.';

  @override
  String get archiveYearChoose => 'Arşivlenebilecek yıllar';

  @override
  String get archiveYearNoYears =>
      'Fişi olan geçmiş bir yıl yok. İçinde bulunulan yıl asla arşivlenmez.';

  @override
  String archiveYearRowFacts(int n, String invoices, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$invoices fiş · $total',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearCustom => 'Başka bir dönem…';

  @override
  String get archiveYearCustomHint => 'İlk ve son günü kendiniz seçin';

  @override
  String archiveYearRefusedCurrent(String date) {
    return 'İçinde bulunulan yıl arşivlenemez. $date tarihinden önce biten bir dönem seçin.';
  }

  @override
  String get archiveYearRefusedEmpty => 'Bu dönemde fiş yok.';

  @override
  String get archiveYearRefusedPending =>
      'Önceki bir arşivin fişleri henüz kaldırılmadı. Önce onu tamamlayın.';

  @override
  String get archiveYearRefusedChanged =>
      'Dosya yazılırken bu dönemin fişleri değişti. Hiçbir şey silinmedi — tekrar deneyin.';

  @override
  String get archiveYearRefusedStocktake =>
      'Bu dönemde başlatılan bir sayım hâlâ açık. Önce onu bitirin veya iptal edin.';

  @override
  String archiveYearConfirmTitle(String label) {
    return '$label arşivlensin mi?';
  }

  @override
  String archiveYearConfirmFacts(
    String invoices,
    String returns,
    String total,
  ) {
    return 'Fişler: $invoices · İadeler: $returns · Satışlar: $total';
  }

  @override
  String get archiveYearConfirmWarning =>
      'Şifreli bir dosyaya yazılır ve sonra bu telefondan SİLİNİR. O dosya ve parolası olmadan bir daha asla görülemezler.';

  @override
  String get archiveYearConfirmKeeps =>
      'Borçlar, müşteriler, ürünler ve satılan kartlar kalır. Bu toplamlar istatistiklerde ve kârda kalır.';

  @override
  String get archiveYearConfirmCheck =>
      'Dosyayı ve parolasını güvenli bir yerde saklayacağım';

  @override
  String get archiveYearConfirmButton => 'Arşivle';

  @override
  String get archiveYearPinReason =>
      'Eski fişleri arşivlemek için PIN\'i girin.';

  @override
  String get archiveYearPasswordTitle => 'Arşiv parolası';

  @override
  String get archiveYearPasswordIntro =>
      'Arşiv dosyası için bir parola seçin. Arşivi daha sonra bu telefonda veya başka birinde açmak için gerekir.';

  @override
  String get archiveYearPasswordWarning =>
      'Bu parolayı unutursanız arşivlenen fişler bir daha ASLA açılamaz — kimse kurtaramaz. Bir yere yazın ve telefondan ayrı saklayın.';

  @override
  String get archiveYearDestinationTitle => 'Arşiv dosyası nereye kaydedilsin?';

  @override
  String get archiveYearWriting =>
      'Arşiv dosyası yazılıyor ve kontrol ediliyor…';

  @override
  String get archiveYearWriteFailed =>
      'Arşiv dosyası yazılamadı. Hiçbir şey silinmedi.';

  @override
  String get archiveYearVerifyFailed =>
      'Arşiv dosyası yazıldığı gibi okunamadı. Hiçbir şey silinmedi — tekrar deneyin.';

  @override
  String get archiveYearSaveFailed =>
      'Arşiv dosyası oraya kaydedilemedi. Hiçbir şey silinmedi.';

  @override
  String archiveYearRemovingTitle(String label) {
    return '$label arşivleniyor';
  }

  @override
  String get archiveYearRemovingHint =>
      'Dosya kaydedildi. Fişleri şimdi bu telefondan kaldırılıyor — bitene kadar uygulamayı açık tutun.';

  @override
  String get archiveYearRemoveFailed =>
      'Kaldırma işlemi bitmeden durdu. Dosya kaydedildi; kalanlar uygulama bir sonraki açılışında kaldırılır.';

  @override
  String archiveYearDoneTitle(String label) {
    return '$label arşivlendi';
  }

  @override
  String archiveYearDoneText(String invoices) {
    return 'Dosyaya taşınan fişler: $invoices';
  }

  @override
  String archiveYearDoneSavedTo(String where) {
    return 'Kaydedildi: $where';
  }

  @override
  String get archiveYearDoneKeep =>
      'Bu dosyayı güvenli bir yere de kopyalayın (bilgisayar, hafıza kartı). Yalnızca parolasıyla açılır.';

  @override
  String get archiveYearShareFile => 'Dosyayı paylaş';

  @override
  String get archiveYearPendingTitle => 'Tamamlanmamış bir arşiv var';

  @override
  String archiveYearPendingText(int n, String label, String left) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$label: dosya kaydedildi, fişlerinden $left tanesi hâlâ bu telefonda.',
    );
    return '$_temp0';
  }

  @override
  String get archiveYearPendingContinue => 'Şimdi tamamla';

  @override
  String get archiveYearRunsTitle => 'Arşivlenen dönemler';

  @override
  String archiveYearRunFacts(String invoices, String total, String date) {
    return 'Fişler: $invoices · $total · $date';
  }

  @override
  String get archiveFileOpen => 'Arşiv dosyası aç';

  @override
  String get archiveFileOpenHint =>
      'Salt okunur: arşivlenen fişleri arayın, yazdırın veya paylaşın';

  @override
  String get archiveFileUnlockTitle => 'Arşivi aç';

  @override
  String get archiveFilePasswordLabel => 'Arşiv parolası';

  @override
  String get archiveFileOpening => 'Arşiv açılıyor…';

  @override
  String get archiveFileCorruptTitle => 'Kullanılabilir bir arşiv değil';

  @override
  String get archiveFileCorruptText =>
      'Bu dosya bir Souqi arşivi değil veya bozuk (örneğin kopyalanırken yarıda kesilmiş).';

  @override
  String get archiveFileNewerTitle => 'Daha yeni sürümden arşiv';

  @override
  String archiveFileNewerText(String version) {
    return 'Bu arşiv Souqi\'nin daha yeni bir sürümüyle ($version) oluşturulmuş. Önce bu telefondaki uygulamayı güncelleyin, sonra açın.';
  }

  @override
  String get archiveFileWrongPassword => 'Parola yanlış — tekrar deneyin.';

  @override
  String archiveFileViewerTitle(String label) {
    return 'Arşiv $label';
  }

  @override
  String get archiveFileReadOnly =>
      'Salt okunur arşiv dosyası. İçindekiler değiştirilemez, iptal veya iade edilemez.';

  @override
  String get archiveFileCopyNotice =>
      'Buradan yazdırılan veya paylaşılan her şey ARŞİV ve KOPYA olarak işaretlenir.';

  @override
  String get archiveFilePaperMark => 'ARŞİV';

  @override
  String archiveFileInfoPeriod(String from, String to) {
    return 'Dönem: $from – $to';
  }

  @override
  String archiveFileInfoCounts(String invoices, String returns) {
    return 'Fişler: $invoices · İadeler: $returns';
  }

  @override
  String archiveFileInfoTotal(String total) {
    return 'Satışlar: $total';
  }

  @override
  String archiveFileInfoShop(String name) {
    return 'Dükkân: $name';
  }

  @override
  String get archiveFileSearchHint => 'Fiş no, müşteri veya ürün';

  @override
  String get archiveFileFilterDates => 'Tarihe göre filtrele';

  @override
  String get archiveFileClearDates => 'Tüm tarihler';

  @override
  String get usersTitle => 'Kullanıcılar';

  @override
  String get roleOwner => 'Sahip';

  @override
  String get roleManager => 'Yönetici';

  @override
  String get roleCashier => 'Kasiyer';

  @override
  String get permSell => 'Peşin satış';

  @override
  String get permDiscount => 'İndirim yapma';

  @override
  String get permChangePrice => 'Satışta fiyat değiştirme';

  @override
  String get permSellBelowCost => 'Maliyetin altında satma';

  @override
  String get permSellOnCredit => 'Veresiye satış';

  @override
  String get permDebtPayments => 'Veresiye ödemesi alma';

  @override
  String get permDebtAdjust =>
      'Veresiyeyi elle yazma (elle borç, açılış bakiyesi, ters kayıt)';

  @override
  String get permReturns => 'İadeler';

  @override
  String get permVoidInvoices => 'Fiş iptali';

  @override
  String get permDeleteInvoices => 'Fiş silme ve yıl arşivleme';

  @override
  String get permViewCostProfit => 'Maliyeti ve kârı görme';

  @override
  String get permViewStatistics => 'İstatistikleri görme';

  @override
  String get permViewArchive => 'Fişleri açma';

  @override
  String get permManageProducts => 'Ürünleri düzenleme ve silme';

  @override
  String get permBulkPriceCost => 'Toplu fiyat ve maliyet değişikliği';

  @override
  String get permManageCustomers => 'Müşterileri ve özel fiyatları düzenleme';

  @override
  String get permCardCodes => 'Kart kodları (gösterme, iptal, yükleme)';

  @override
  String get permExpenses => 'Gider kaydetme';

  @override
  String get permShifts => 'Kendi vardiyasını açma';

  @override
  String get permCashInOut => 'Kasaya nakit girişi ve çıkışı';

  @override
  String get permManageShifts =>
      'Başkalarının vardiyasını kapatma, beklenen nakdi görme, vardiya düzeltme';

  @override
  String get permSettings => 'Ayarlar';

  @override
  String get permBackupRestore => 'Yedekleme, geri yükleme ve arşiv dosyaları';

  @override
  String get permManageUsers => 'Kullanıcıları ve yetkileri yönetme';

  @override
  String get userLoginTitle => 'Satışı kim yapıyor?';

  @override
  String userLoginPin(String name) {
    return '$name için PIN';
  }

  @override
  String get userLoginBack => 'Başka kullanıcı';

  @override
  String get userSwitch => 'Kullanıcı değiştir';

  @override
  String get overrideTitle => 'İzin yok';

  @override
  String overrideMessage(String user, String action) {
    return '$user için bu yetki yok: $action';
  }

  @override
  String get overrideOwnerOnly => 'Bunu yalnızca sahip yapabilir.';

  @override
  String get overrideHint =>
      'Bir yönetici veya sahip, kendi PIN\'i ile bu seferlik izin verebilir.';

  @override
  String get overrideAskManager => 'Yöneticiye sor';

  @override
  String get overrideApprover => 'İzin veren';

  @override
  String get overrideAllow => 'İzin ver';

  @override
  String get auditUserCreate => 'Kullanıcı eklendi';

  @override
  String get auditUserUpdate => 'Kullanıcı değiştirildi';

  @override
  String get auditUserPinSet => 'Kullanıcı PIN\'i değiştirildi';

  @override
  String get auditUserDeactivate => 'Kullanıcı devre dışı bırakıldı';

  @override
  String get auditUserActivate => 'Kullanıcı etkinleştirildi';

  @override
  String get auditUserRemove => 'Kullanıcı kaldırıldı';

  @override
  String get auditRoleChange => 'Yetkiler değiştirildi';

  @override
  String get auditManagerOverride => 'Yönetici izin verdi';

  @override
  String get auditShiftOpen => 'Vardiya açıldı';

  @override
  String get auditShiftClose => 'Vardiya kapatıldı';

  @override
  String get auditCashIn => 'Nakit girişi';

  @override
  String get auditCashOut => 'Nakit çıkışı';

  @override
  String get auditShiftAdjustment => 'Kapalı vardiya düzeltildi';

  @override
  String get auditShiftSettings => 'Vardiya ayarları değiştirildi';

  @override
  String get auditDeviceIdentity => 'Cihaz adı veya numara öneki değiştirildi';

  @override
  String get licenseFeatureUsers => 'Kullanıcılar ve yetkiler';

  @override
  String get licenseFeatureShifts => 'Vardiyalar ve kasa';

  @override
  String get usersSettingsHint =>
      'Uygulamayı kim kullanıyor, PIN\'leri ve her birinin yetkileri';

  @override
  String usersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kullanıcı',
      one: '1 kullanıcı',
      zero: 'Kullanıcı yok',
    );
    return '$_temp0';
  }

  @override
  String get usersPinReason => 'Kullanıcıları yönetmek için PIN\'i girin.';

  @override
  String get usersOwnerIntro =>
      'İlk kullanıcı sahiptir. Sahip, dükkânın PIN\'i ile girer — bugün kullandığınız PIN aynen geçerli kalır.';

  @override
  String get usersOwnerName => 'Sahibin adı';

  @override
  String get usersSingleNote =>
      'Uygulama, ancak iki veya daha fazla kullanıcı giriş yapabildiğinde kimin kullandığını sorar. O zamana kadar hiçbir şey değişmez.';

  @override
  String get usersAdd => 'Kullanıcı ekle';

  @override
  String get usersRoles => 'Roller ve yetkiler';

  @override
  String get usersStopped => 'Durduruldu';

  @override
  String get usersShopPin => 'Dükkân PIN\'i';

  @override
  String get usersSignedIn => 'Giriş yapan';

  @override
  String get usersOwnerOnly => 'Bir sahibi yalnızca bir sahip değiştirebilir.';

  @override
  String get usersPinRemoveRefused =>
      'Sahip bu PIN ile giriyor; dükkânda başka kullanıcılar varken kaldırılamaz.';

  @override
  String get usersPinOwners => 'Sahip bununla girer';

  @override
  String get userFormNew => 'Yeni kullanıcı';

  @override
  String get userFormEdit => 'Kullanıcıyı düzenle';

  @override
  String get userFormName => 'Ad';

  @override
  String get userFormNameTaken => 'Bu adla başka bir kullanıcı var';

  @override
  String get userFormRole => 'Rol';

  @override
  String get userFormActive => 'Giriş yapabilir';

  @override
  String get userFormActiveHint =>
      'Kullanıcıyı silmeden durdurmak için kapatın';

  @override
  String get userFormColor => 'Kutu rengi';

  @override
  String get userFormInitials => 'Kutudaki harfler (isteğe bağlı)';

  @override
  String get userFormNewPin => 'Yeni PIN';

  @override
  String userFormPinTitle(String name) {
    return '$name için yeni PIN';
  }

  @override
  String get userFormOwnerPin =>
      'Sahip, dükkân PIN\'i ile girer. Ayarlar → Güvenlik → PIN kilidi bölümünden değiştirilir.';

  @override
  String get userFormOwnerLocked =>
      'Sahip durdurulamaz, silinemez ve rolü değiştirilemez.';

  @override
  String get userFormRemove => 'Kullanıcıyı sil';

  @override
  String userFormRemoveTitle(String name) {
    return '$name silinsin mi?';
  }

  @override
  String get userFormRemoveMessage =>
      'Artık giriş yapamaz. Yaptığı her şey onun adıyla kalır.';

  @override
  String get userFormSelf =>
      'Bu kullanıcıyla giriş yaptınız: bunu başka bir kullanıcıdan isteyin.';

  @override
  String get userFormRemoved => 'Kullanıcı silindi';

  @override
  String get roleEditNew => 'Yeni rol';

  @override
  String get roleEditAdd => 'Rol ekle';

  @override
  String get roleEditName => 'Rol adı';

  @override
  String get roleEditOwnerNote =>
      'Sahip her şeyi yapabilir. Bu rol değiştirilemez.';

  @override
  String get roleEditPermissions => 'Yetkiler';

  @override
  String get roleEditDiscountMax => 'En yüksek indirim (%)';

  @override
  String get roleEditDiscountHint => '100 = sınırsız';

  @override
  String get roleEditDiscountInvalid => '0 ile 100 arasında bir sayı girin';

  @override
  String get roleEditReset => 'Varsayılana döndür';

  @override
  String get roleEditDelete => 'Rolü sil';

  @override
  String roleEditDeleteTitle(String name) {
    return '\"$name\" rolü silinsin mi?';
  }

  @override
  String get roleEditInUse =>
      'Bu role sahip kullanıcılar var. Önce onlara başka bir rol verin.';

  @override
  String roleEditSummary(int allowed, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total yetkiden $allowed',
    );
    return '$_temp0';
  }

  @override
  String get roleEditAll => 'Her şey';

  @override
  String get shiftTitle => 'Vardiya';

  @override
  String get shiftsTitle => 'Vardiyalar';

  @override
  String get shiftNone => 'Açık vardiya yok';

  @override
  String shiftOpenSince(String time) {
    return '$time saatinden beri açık';
  }

  @override
  String shiftNumber(String number) {
    return 'Vardiya $number';
  }

  @override
  String get shiftOpenAction => 'Vardiya aç';

  @override
  String get shiftOpenTitle => 'Vardiya aç';

  @override
  String get shiftOpeningCash => 'Açılış nakdi';

  @override
  String shiftOpeningCashIn(String currency) {
    return 'Açılış nakdi ($currency)';
  }

  @override
  String get shiftOpeningHint =>
      'Şu anda kasada bulunan nakit. Yoksa boş bırakın.';

  @override
  String get shiftAlreadyOpen => 'Zaten açık bir vardiya var.';

  @override
  String get shiftOpened => 'Vardiya açıldı';

  @override
  String get shiftCloseAction => 'Vardiyayı kapat';

  @override
  String get shiftCloseTitle => 'Vardiyayı kapat';

  @override
  String get shiftCashIn => 'Nakit girişi';

  @override
  String get shiftCashOut => 'Nakit çıkışı';

  @override
  String get shiftReasonRequired => 'Nedenini yazın';

  @override
  String get shiftCashInSaved => 'Nakit girişi kaydedildi';

  @override
  String get shiftCashOutSaved => 'Nakit çıkışı kaydedildi';

  @override
  String get shiftHistory => 'Tüm vardiyalar';

  @override
  String get shiftStatusOpen => 'Açık';

  @override
  String get shiftStatusClosed => 'Kapalı';

  @override
  String get shiftExpected => 'Beklenen';

  @override
  String get shiftCounted => 'Sayılan';

  @override
  String get shiftDifference => 'Fazla / eksik';

  @override
  String shiftOver(String amount) {
    return 'Fazla $amount';
  }

  @override
  String shiftShort(String amount) {
    return 'Eksik $amount';
  }

  @override
  String get shiftExact => 'Tam';

  @override
  String shiftCountedIn(String currency) {
    return 'Sayılan nakit ($currency)';
  }

  @override
  String get shiftCountByNotes => 'Banknotlara göre say';

  @override
  String get shiftCountAsAmount => 'Toplamı yaz';

  @override
  String shiftCountTotal(String amount) {
    return 'Toplam $amount';
  }

  @override
  String shiftCountRequired(String currency) {
    return '$currency nakdini sayın';
  }

  @override
  String get shiftCountInvalid => 'Sayılan tutarı girin (yoksa 0)';

  @override
  String get shiftCloseConfirmTitle => 'Vardiya kapatılsın mı?';

  @override
  String get shiftCloseConfirmBody =>
      'Kapatılan vardiya değiştirilemez. Sonradan bulunan hata düzeltme olarak kaydedilir.';

  @override
  String get shiftClosedMessage => 'Vardiya kapatıldı';

  @override
  String get shiftBlindNote =>
      'Kör kapanış: beklenen nakit, sayım onaylanınca gösterilir.';

  @override
  String get shiftNoteLabel => 'Not';

  @override
  String get shiftTotalDifference => 'Toplam fazla / eksik';

  @override
  String get shiftReportTitle => 'Vardiya raporu';

  @override
  String get shiftReportUser => 'Kasiyer';

  @override
  String get shiftReportOpened => 'Açılış';

  @override
  String get shiftReportClosed => 'Kapanış';

  @override
  String get shiftReportClosedBy => 'Kapatan';

  @override
  String get shiftReportCreditSales => 'Bunun veresiyesi';

  @override
  String get shiftReportDiscounts => 'İndirimler';

  @override
  String get shiftReportVoids => 'İptal edilen fişler';

  @override
  String get shiftReportPayments => 'Borç ödemeleri';

  @override
  String get shiftReportMovements => 'Nakit giriş ve çıkışları';

  @override
  String get shiftReportAdjustments => 'Düzeltmeler';

  @override
  String get shiftReportBlind => 'Kör kapanış';

  @override
  String shiftReportWithCount(String label, String count) {
    return '$label ($count)';
  }

  @override
  String get shiftReportA4 => 'A4 kâğıda';

  @override
  String get shiftAdjustAction => 'Düzeltme';

  @override
  String get shiftAdjustTitle => 'Bu vardiyayı düzelt';

  @override
  String get shiftAdjustMore => 'Nakit sayılandan fazla';

  @override
  String get shiftAdjustLess => 'Nakit sayılandan az';

  @override
  String get shiftAdjustSaved => 'Düzeltme kaydedildi';

  @override
  String get shiftAdjustedDifference => 'Düzeltmelerden sonra fazla / eksik';

  @override
  String shiftApprovedBy(String name) {
    return '$name izin verdi';
  }

  @override
  String get shiftFilterEveryone => 'Herkes';

  @override
  String get shiftListEmpty => 'Burada vardiya yok';

  @override
  String get shiftNoUser => 'Dükkân';

  @override
  String get shiftSaleBanner => 'Açık vardiya yok';

  @override
  String get shiftSalePromptBody =>
      'Şimdi bir vardiya açın veya bu satışı vardiyasız kaydedin.';

  @override
  String get shiftSaleForbidBody => 'Açık vardiya olmadan satış kaydedilemez.';

  @override
  String get shiftSaleWithout => 'Vardiyasız sat';

  @override
  String get shiftSettingsUse => 'Vardiya kullan';

  @override
  String get shiftSettingsUseHint =>
      'Kasadaki nakitle vardiya açın, kapatırken sayın, fazlayı veya eksiği görün.';

  @override
  String get shiftSettingsBlind => 'Kör kapanış';

  @override
  String get shiftSettingsBlindHint =>
      'Beklenen nakit, sayım onaylanana kadar gösterilmez.';

  @override
  String get shiftSettingsNoShift => 'Açık vardiya yokken satış';

  @override
  String get shiftNoShiftPrompt => 'Vardiya açmayı sor';

  @override
  String get shiftNoShiftForbid => 'Satışa izin verme';

  @override
  String get shiftSettingsDenominations =>
      'Sayım için banknot ve madeni paralar';

  @override
  String get shiftSettingsDenominationsHint =>
      'Kasa banknotlara göre sayılırken sunulanlar.';

  @override
  String get shiftDenominationsAdd => 'Banknot veya madeni para ekle';

  @override
  String shiftDenominationsValue(String currency) {
    return 'Değer ($currency)';
  }

  @override
  String get shiftDenominationsReset => 'Varsayılanlara dön';

  @override
  String get shiftDenominationsEmpty =>
      'Banknot yok: bu para birimi tek tutar olarak sayılır.';

  @override
  String get shiftDenominationInvalid => 'Sıfırdan büyük bir değer girin';

  @override
  String get shiftDenominationExists => 'Listede zaten var';

  @override
  String get shiftDailyOpenNow => 'hâlâ açık';

  @override
  String gateDiscountLimit(String percent) {
    return 'Sınırınız: %$percent';
  }

  @override
  String gateDiscountOver(String percent) {
    return 'Sınırınızın (%$percent) üstünde. Yönetici onayı gerekir.';
  }

  @override
  String get gateDiscountNeedsManager => 'İndirim için yönetici onayı gerekir.';

  @override
  String gateDiscountDetail(String percent) {
    return 'İndirim %$percent';
  }

  @override
  String get userReportTitle => 'Kullanıcıya göre';

  @override
  String get userReportNoUser => 'Kullanıcısız';

  @override
  String get userReportEmpty => 'Bu dönemde kayıt yok';

  @override
  String userReportReturns(String count, String amount) {
    return 'İadeler: $count · $amount';
  }

  @override
  String userReportDiscounts(String count, String amount) {
    return 'İndirimler: $count · $amount';
  }

  @override
  String userReportVoids(String count, String amount) {
    return 'İptaller: $count · $amount';
  }

  @override
  String userReportShifts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count vardiya',
      one: '1 vardiya',
    );
    return '$_temp0';
  }

  @override
  String userReportOver(String amount) {
    return 'Fazla: $amount';
  }

  @override
  String userReportShort(String amount) {
    return 'Eksik: $amount';
  }

  @override
  String get userReportBalanced => 'Kasa tuttu';

  @override
  String get userReportArchivedNote => 'Arşivlenen fişler bu tabloda yok';

  @override
  String auditUserBy(String name) {
    return 'Yapan: $name';
  }

  @override
  String get auditUserFilterAll => 'Tüm kullanıcılar';

  @override
  String auditUserRole(String role) {
    return 'Rol: $role';
  }

  @override
  String auditUserApprovedBy(String name) {
    return 'İzin veren: $name';
  }

  @override
  String auditUserFor(String name) {
    return 'Kullanıcı: $name';
  }

  @override
  String auditUserShiftNo(String no) {
    return 'Vardiya $no';
  }

  @override
  String auditUserClosedBy(String name) {
    return 'Kapatan: $name';
  }

  @override
  String auditUserOpening(String amounts) {
    return 'Açılış nakdi: $amounts';
  }

  @override
  String auditUserDifference(String amounts) {
    return 'Fazla/eksik: $amounts';
  }

  @override
  String get auditUserBlind => 'Kör kapanış';

  @override
  String get auditUserRoleAdded => 'Yeni rol';

  @override
  String get auditUserRoleDeleted => 'Rol silindi';

  @override
  String auditUserPermsOn(String list) {
    return 'İzin verildi: $list';
  }

  @override
  String auditUserPermsOff(String list) {
    return 'Kaldırıldı: $list';
  }

  @override
  String auditUserDiscountMax(String percent) {
    return 'En fazla indirim: %$percent';
  }

  @override
  String get auditUserOwnerOnly => 'Yalnızca sahibin işlemi';

  @override
  String get shiftSettingsCloseFirst => 'Önce açık vardiyayı kapatın';

  @override
  String get deviceTitle => 'Bu cihaz';

  @override
  String get deviceTileHint => 'Adı ve numaralarının ön eki';

  @override
  String get deviceName => 'Cihaz adı';

  @override
  String get deviceNameHint => 'Örnek: Kasa 1';

  @override
  String get deviceNameNone => 'Adsız';

  @override
  String get deviceNameHelp =>
      'Bu telefonu dükkânın diğer telefonlarından ayırmak için seçtiğiniz bir ad.';

  @override
  String get devicePrefix => 'Numara ön eki';

  @override
  String get devicePrefixNone => 'Yok';

  @override
  String get devicePrefixHelp =>
      'En çok 4 Latin harfi veya rakam, örneğin B. Bu telefonun yeni fiş, iade ve makbuz numaralarının önüne gelir: B-123. Verilmiş numaralar değişmez. Ön eksiz numaralar için boş bırakın.';

  @override
  String get devicePrefixInvalid =>
      'Yalnızca Latin harfleri ve rakamlar, en çok 4';

  @override
  String devicePrefixExample(String example) {
    return 'Yeni numaralar: $example';
  }

  @override
  String get deviceId => 'Cihaz kimliği';

  @override
  String get deviceIdCopy => 'Kopyala';

  @override
  String get deviceIdCopied => 'Cihaz kimliği kopyalandı';

  @override
  String get deviceCashierLabel => 'Kasiyer';

  @override
  String get deviceShowCashierName => 'Kasiyer adı';

  @override
  String get auditDeviceHub => 'Cihazlar arası paylaşım açıldı veya kapatıldı';

  @override
  String get auditDevicePair => 'Dükkâna cihaz eklendi';

  @override
  String get auditDeviceRevoke => 'Cihaz dükkândan çıkarıldı';

  @override
  String get auditDeviceJoin => 'Bu cihaz bir dükkâna katıldı';

  @override
  String get auditDeviceLeave => 'Bu cihaz dükkândan ayrıldı';

  @override
  String get hubOnlyMessage =>
      'Bu yalnızca ana cihazdan değiştirilir. Oradan açın.';

  @override
  String get hubOnlyCredit =>
      'Borçlar ana cihazda tutulur: veresiye satış, kısmi ödeme veya hesaba iade oradan yapılır. Bu cihaz yalnızca tamamı ödenen peşin satış yapar.';

  @override
  String get hubOnlyRenewal =>
      'Müşterinin kartı veya hesabı ana cihazdan yenilenir; yenilemenin geri alınması da oradan yapılır.';

  @override
  String get hubOnlyCardStock =>
      'Kart stoğu ana cihazda yönetilir: kodlar orada yüklenir, iptal edilir ve stoğa iade edilir.';

  @override
  String get hubOnlyOtherDevice =>
      'Bu fiş başka bir cihazda kesildi. İptali veya iadesi ana cihazdan yapılır.';

  @override
  String get hubOnlyDeleteInvoices =>
      'Fişler yalnızca ana cihazdan silinir. Bu cihaz, ana cihazın gönderdiği kopyayı saklar.';

  @override
  String get hubOnlyBanner => 'Yalnızca ana cihazdan değiştirilir';

  @override
  String get pairedNoRestore =>
      'Bu cihaz verilerini dükkânın diğer cihazlarıyla paylaşıyor. Burada yedek geri yüklenemez: diğer cihazların bundan haberi olmaz. Önce diğer cihazları kaldırın (veya bu cihazı dükkândan çıkarın), sonra geri yükleyin.';

  @override
  String get pairedNoArchive =>
      'Bu cihaz verilerini dükkânın diğer cihazlarıyla paylaşıyor. Burada yıl arşivlenemez: diğer cihazlar o yılın fişlerini saklamaya devam eder. Önce diğer cihazları kaldırın (veya bu cihazı dükkândan çıkarın), sonra arşivleyin.';

  @override
  String get syncHubNoticeTitle => 'Souqi — ana cihaz';

  @override
  String get syncHubNoticeText =>
      'Dükkânın diğer cihazları bu telefonla Wi-Fi üzerinden eşitlenir.';

  @override
  String get syncHubNoticeChannel => 'Cihazlar ve eşitleme';

  @override
  String get syncDevicesTitle => 'Cihazlar ve eşitleme';

  @override
  String get syncPinReason =>
      'Dükkânın cihazlarını yönetmek için PIN\'i girin.';

  @override
  String get syncTileAlone => 'Bu telefon tek başına çalışıyor';

  @override
  String get syncTileHub => 'Bu telefon ana cihaz';

  @override
  String get syncTileClient =>
      'Bu telefon dükkânın verilerini ana cihazdan alıyor';

  @override
  String get syncLanOnlyNote =>
      'Souqi yalnızca dükkânınızdaki cihazlarla konuşur; internete asla bağlanmaz.';

  @override
  String get syncAloneTitle => 'Souqi\'yi birden fazla telefonda kullanın';

  @override
  String get syncAloneIntro =>
      'Bir telefon dükkânın ana cihazı olur: dükkânın verileri ondadır. Diğer telefonlar bu verileri gösterir ve peşin satış yapar. Her şey dükkânın Wi-Fi ağında kalır.';

  @override
  String get syncMakeHub => 'Bu telefonu ana cihaz yap';

  @override
  String get syncMakeHubHint =>
      'Dükkânın ürünlerinin, fiyatlarının ve müşterilerinin bulunduğu telefon için.';

  @override
  String get syncJoinShop => 'Bir dükkâna katıl';

  @override
  String get syncJoinShopHint =>
      'İkinci bir telefon için: dükkânın verilerini ana cihazdan alır.';

  @override
  String get syncOneDeviceTitle => 'Lisans tek cihaz için';

  @override
  String get syncOneDeviceText =>
      'Bu dükkânın lisansı tek cihaz içindir. Souqi\'yi daha fazla telefonda kullanmak için daha çok cihazlı bir lisans isteyin.';

  @override
  String get syncMakeHubConfirmTitle => 'Bu telefon ana cihaz yapılsın mı?';

  @override
  String get syncMakeHubConfirmText =>
      'Bu telefonda hiçbir şey değişmez: bütün verileri kalır. Dükkânın diğer telefonları verilerini ondan alır. Paylaştığı sürece bir bildirim açık kalır.';

  @override
  String get syncMakeHubConfirm => 'Ana cihaz yap';

  @override
  String get syncNeedsLocalNetwork =>
      'Souqi\'nin dükkânın Wi-Fi ağındaki cihazlara ulaşması için telefonun izni gerekiyor. İzin verin, sonra tekrar deneyin.';

  @override
  String syncHubListening(String address) {
    return 'Diğer telefonlar ona şu adresten ulaşır: $address';
  }

  @override
  String get syncHubNoWifi =>
      'Wi-Fi yok: bu telefonu dükkânın Wi-Fi ağına bağlayın veya telefonun erişim noktasını açın.';

  @override
  String get syncNotRunning =>
      'Eşitleme çalışmıyor. Souqi\'yi kapatıp yeniden açın.';

  @override
  String syncHubConnected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Şu anda $count cihaz bağlı',
      zero: 'Şu anda bağlı başka cihaz yok',
    );
    return '$_temp0';
  }

  @override
  String syncSeats(int used, int max) {
    return 'Kullanılan cihaz: $used / $max';
  }

  @override
  String get syncSeatsFull =>
      'Lisansınızdaki bütün cihazlar kullanılıyor. Başka bir cihaz eklemek için birini kaldırın.';

  @override
  String get syncDevicesSection => 'Dükkânın cihazları';

  @override
  String get syncThisDevice => 'Bu cihaz';

  @override
  String get syncMainDevice => 'Ana cihaz';

  @override
  String get syncDeviceRemoved => 'Kaldırıldı';

  @override
  String get syncDeviceNoName => 'Adsız cihaz';

  @override
  String syncDeviceNo(int number) {
    return 'Cihaz $number';
  }

  @override
  String syncDevicePrefix(String prefix) {
    return 'Ön ek $prefix';
  }

  @override
  String syncDeviceApp(String version) {
    return 'Souqi $version';
  }

  @override
  String syncLastSeen(String when) {
    return 'Son görülme: $when';
  }

  @override
  String get syncNeverSeen => 'Henüz görülmedi';

  @override
  String get syncAgoNow => 'az önce';

  @override
  String syncAgoMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dakika önce',
    );
    return '$_temp0';
  }

  @override
  String syncAgoHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count saat önce',
    );
    return '$_temp0';
  }

  @override
  String syncAgoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gün önce',
      one: 'dün',
    );
    return '$_temp0';
  }

  @override
  String get syncRemoveDevice => 'Dükkândan kaldır';

  @override
  String syncRemoveConfirmTitle(String name) {
    return '«$name» dükkândan kaldırılsın mı?';
  }

  @override
  String get syncRemoveConfirmText =>
      'Eşitlemeyi bırakır. Sattıkları üzerinde kalır. Yeri başka bir cihaz için yeniden boşalır.';

  @override
  String get syncRemoveConfirm => 'Kaldır';

  @override
  String syncRemovedDone(String name) {
    return '«$name» dükkândan kaldırıldı.';
  }

  @override
  String get syncAddDevice => 'Cihaz ekle';

  @override
  String get syncAddNeedsWifi =>
      'Cihaz eklemek için bu telefonu dükkânın Wi-Fi ağına bağlayın veya telefonun erişim noktasını açın.';

  @override
  String get syncKeepReachableTitle => 'Ana cihaz ulaşılabilir kalsın';

  @override
  String get syncKeepReachableText =>
      'Diğer telefonlar değişiklikleri yalnızca Souqi bu telefonda çalışırken alır; bu yüzden bildirimi açık kalmalıdır. Telefonda uygulamaları kapatan bir pil tasarrufu varsa Souqi\'yi bunun dışında tutun.';

  @override
  String get syncStopSharing => 'Paylaşımı durdur';

  @override
  String get syncStopSharingHint =>
      'Bu telefon bütün verileriyle yeniden tek başına çalışır.';

  @override
  String get syncStopBlockedTitle => 'Önce diğer cihazları kaldırın';

  @override
  String syncStopBlockedText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Başka $count cihaz hâlâ dükkânda. Önce onları dükkândan kaldırın, sonra paylaşımı durdurun.',
      one: 'Başka 1 cihaz hâlâ dükkânda. Önce onu dükkândan kaldırın, sonra paylaşımı durdurun.',
    );
    return '$_temp0';
  }

  @override
  String get syncStopConfirmTitle => 'Paylaşım durdurulsun mu?';

  @override
  String get syncStopConfirmText =>
      'Bu telefon bütün verilerini korur ve yeniden tek başına çalışır. Onu yeniden ana cihaz yapana kadar başka hiçbir telefon dükkânın verilerini ondan alamaz.';

  @override
  String syncClientHub(String name) {
    return 'Ana cihaz: $name';
  }

  @override
  String syncHubAddress(String address) {
    return 'Adres: $address';
  }

  @override
  String get syncStateSearching => 'Ana cihaz Wi-Fi\'de aranıyor…';

  @override
  String get syncStateConnecting => 'Ana cihaza bağlanılıyor…';

  @override
  String get syncStateSyncing => 'Dükkânın değişiklikleri alınıyor…';

  @override
  String get syncStateUpToDate => 'Ana cihazla aynı durumda.';

  @override
  String get syncStateOffline =>
      'Ana cihaza şu anda ulaşılamıyor. Bu telefon satışa devam eder ve kendiliğinden yeniden dener. İki telefonun da dükkânın Wi-Fi ağında olduğunu kontrol edin.';

  @override
  String get syncProblemRemoved =>
      'Bu telefon ana cihazda dükkândan kaldırıldı; artık değişiklik almıyor. Dükkânda yeniden kullanmak için: dükkândan ayrılın, sonra yeniden katılın.';

  @override
  String get syncProblemNotKnown =>
      'Ana cihaz bu telefonu tanımıyor. Yeniden kurulmuş veya paylaşımı durdurmuş olabilir. Dükkândan ayrılın, sonra yeniden katılın.';

  @override
  String get syncProblemBehind =>
      'Bu telefon çok uzun süre uzak kaldı ve çok fazla değişikliği kaçırdı. Dükkândan ayrılın, sonra yeni bir kopya almak için yeniden katılın.';

  @override
  String get syncProblemUpdate =>
      'Bu telefondaki Souqi sürümü ana cihazdakinden farklı. Eski olanda Souqi\'yi güncelleyin, sonra “Şimdi eşitle”ye dokunun.';

  @override
  String get syncProblemRechecking => 'Ana cihaza yeniden soruluyor…';

  @override
  String syncLastSynced(String ago, String time) {
    return 'Son eşitleme: $ago ($time)';
  }

  @override
  String get syncNeverSynced => 'Henüz eşitlenmedi';

  @override
  String syncWaitingRows(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count değişiklik uygulanmayı bekliyor',
    );
    return '$_temp0';
  }

  @override
  String get syncNow => 'Şimdi eşitle';

  @override
  String get syncLeaveShop => 'Dükkândan ayrıl';

  @override
  String get syncLeaveShopHint =>
      'Bu telefon yeniden tek başına çalışır ve üzerindekileri korur.';

  @override
  String get syncLeaveConfirmTitle => 'Dükkândan ayrılınsın mı?';

  @override
  String get syncLeaveConfirmText =>
      'Bu telefon, şu anda üzerinde olan dükkân kopyasını ve yaptığı satışları korur. Yeniden tek başına çalışan bir telefon olur ve artık ana cihazdan değişiklik almaz.';

  @override
  String get syncLeaveConfirm => 'Ayrıl';

  @override
  String get syncAddScanHint =>
      'Diğer telefonda Ayarlar → Cihazlar ve eşitleme → Bir dükkâna katıl\'ı açın ve bu kodu okutun.';

  @override
  String get syncAddTypedTitle => 'Ya da diğer telefonda elle yazın';

  @override
  String get syncAddressLabel => 'Adres';

  @override
  String get syncPortLabel => 'Port';

  @override
  String get syncCodeLabel => 'Kod';

  @override
  String syncAddExpiresIn(String time) {
    return 'Bu kod $time daha, tek bir cihaz için geçerli.';
  }

  @override
  String get syncAddExpired => 'Bu kodun süresi doldu. Yeni bir kod oluşturun.';

  @override
  String get syncAddUsed =>
      'Bu kod kullanıldı ama hiçbir cihaz eklenmedi. Yeniden denemek için yeni bir kod oluşturun.';

  @override
  String syncAddCopying(String name) {
    return 'Dükkânın verileri «$name» cihazına gönderiliyor… İki telefonu da açık tutun.';
  }

  @override
  String syncAddNotAdded(String name) {
    return '«$name» eklenmedi.';
  }

  @override
  String syncAddAdded(String name) {
    return '«$name» dükkâna eklendi.';
  }

  @override
  String get syncNewCode => 'Yeni kod';

  @override
  String syncApproveTitle(String name) {
    return '«$name» bu dükkâna eklensin mi?';
  }

  @override
  String syncApproveTitleModel(String name, String model) {
    return '«$name» ($model) bu dükkâna eklensin mi?';
  }

  @override
  String get syncApproveText =>
      'Dükkânın verilerinin bir kopyasını alır ve peşin satış yapabilir. Yalnızca tanıdığınız bir telefonu ekleyin.';

  @override
  String get syncApproveAdd => 'Ekle';

  @override
  String get syncApproveDeny => 'Ekleme';

  @override
  String get syncJoinIntro =>
      'Ana cihazda Ayarlar → Cihazlar ve eşitleme → Cihaz ekle\'yi açın. Sonra gösterdiği kodu okutun.';

  @override
  String get syncJoinScan => 'Kodu okut';

  @override
  String get syncJoinType => 'Kodu elle yaz';

  @override
  String get syncJoinTypeHint =>
      'Ana cihazın kodun altında gösterdiklerini yazın.';

  @override
  String get syncJoinPortHint =>
      'Ana cihaz başka bir değer göstermiyorsa boş bırakın';

  @override
  String get syncJoinNotACode =>
      'Bu, ana cihazın kodu değil. “Cihaz ekle” altında gösterilen kodu okutun.';

  @override
  String get syncJoinTypedInvalid =>
      'Adresi ve kodu kontrol edin: bir şey doğru değil.';

  @override
  String get syncJoinConfirmTitle => 'Bu telefonun verileri değiştirilsin mi?';

  @override
  String get syncJoinConfirmText =>
      'Katılmak, bu telefonun verilerini dükkânın verileriyle DEĞİŞTİRİR. Önce bu telefonun tam bir yedeği alınır ve Download/Souqi/Backups klasörüne kaydedilir. Vazgeçerseniz her şey olduğu gibi kalır.';

  @override
  String get syncJoinBackUpAndJoin => 'Yedekle ve katıl';

  @override
  String get syncJoinBackupSavedTitle => 'Yedek kaydedildi';

  @override
  String get syncJoinBackupSavedText =>
      'Bu telefonda olan her şey Download/Souqi/Backups klasöründeki bu dosyada. Parolasını saklayın. “Devam” bu telefonun verilerini dükkânın verileriyle değiştirir; vazgeçerseniz her şey olduğu gibi kalır.';

  @override
  String get syncJoinBackupFailed =>
      'Yedek alınamadı; bu yüzden telefon katılmadı. Hiçbir şey değişmedi.';

  @override
  String get syncJoinProgressTitle => 'Dükkâna katılınıyor';

  @override
  String get syncJoinStepAsking => 'Ana cihazda “Ekle”ye basılması bekleniyor';

  @override
  String get syncJoinStepCopying => 'Dükkânın verileri alınıyor';

  @override
  String syncJoinStepCopyingPercent(int percent) {
    return 'Dükkânın verileri alınıyor — %$percent';
  }

  @override
  String get syncJoinStepChecking => 'Kopya kontrol ediliyor';

  @override
  String get syncJoinStepReplacing => 'Bu telefonun verileri değiştiriliyor';

  @override
  String get syncJoinKeepOpen =>
      'İki telefonu da açık ve birbirine yakın tutun.';

  @override
  String get syncJoinFailNotFound =>
      'Ana cihaz yanıt vermedi. Kod yanlış ya da süresi dolmuş olabilir veya iki telefon aynı Wi-Fi ağında değildir. Bu telefonda hiçbir şey değişmedi.';

  @override
  String get syncJoinFailDeclined =>
      'Ana cihaz bu telefonu eklemedi. Bu telefonda hiçbir şey değişmedi.';

  @override
  String get syncJoinFailFull =>
      'Dükkânda başka bir cihaz için boş yer yok. Ana cihazdan bir cihazı kaldırın veya daha çok cihazlı bir lisans isteyin. Bu telefonda hiçbir şey değişmedi.';

  @override
  String get syncJoinFailVersion =>
      'Bu telefondaki Souqi sürümü ana cihazdakinden farklı. Eski olanda Souqi\'yi güncelleyip tekrar deneyin. Bu telefonda hiçbir şey değişmedi.';

  @override
  String get syncJoinFailLost =>
      'Dükkânın verileri gelmeden bağlantı koptu. Bu telefonda hiçbir şey değişmedi. İki telefonu yakın tutup tekrar deneyin.';

  @override
  String get syncJoinFailOther =>
      'Katılma başarısız oldu. Bu telefonda hiçbir şey değişmedi.';

  @override
  String get syncJoinAlreadyPaired => 'Bu telefon zaten bir dükkâna bağlı.';

  @override
  String get syncJoinedTitle => 'Bu telefon dükkâna katıldı';

  @override
  String syncJoinedText(String shop) {
    return 'Bu telefon artık «$shop» verilerini gösteriyor ve peşin satış yapıyor. Daha önce üzerinde olanlar Download/Souqi/Backups klasöründeki yedekte.';
  }

  @override
  String get syncJoinedTextNoName =>
      'Bu telefon artık dükkânın verilerini gösteriyor ve peşin satış yapıyor. Daha önce üzerinde olanlar Download/Souqi/Backups klasöründeki yedekte.';

  @override
  String get syncJoinFailedTitle => 'Katılma başarısız oldu';

  @override
  String get syncJoinFailedText =>
      'Bu telefonun verileri değiştirilemedi; her şey eski hâline getirildi. Hiçbir şey kaybolmadı.';

  @override
  String get syncChipSynced => 'Eşitlendi';

  @override
  String get syncChipSyncing => 'Eşitleniyor…';

  @override
  String get syncChipOffline => 'Bağlı değil';

  @override
  String get syncChipAttention => 'İlgi gerekiyor';

  @override
  String syncChipHub(int count) {
    return 'Ana cihaz · $count bağlı';
  }

  @override
  String get syncAddConnecting => 'Bir telefon katılmak istiyor…';

  @override
  String get auditLinkRepair =>
      'Kayıttaki eski bağlantılar temizlendi (uygulama güncellemesi)';

  @override
  String auditDetailLinks(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count bağlantı',
      one: '1 bağlantı',
    );
    return '$_temp0';
  }

  @override
  String get hubOnlyCardCodes =>
      'Bu cihaz, ana cihazın verdiği kartları satar. Stok ana cihazda yüklenir ve yönetilir.';

  @override
  String get hubOnlySettingsDetail =>
      'Soluk görünen ayarlar tüm dükkâna aittir. Bu cihazın kendi ayarları — yazıcı, dil, yedekleme — buradan değiştirilir.';

  @override
  String get hubOnlyPinChoose =>
      'Dükkânın PIN\'i ana cihazdan belirlenir. Önce orada bir PIN belirleyin.';

  @override
  String get hubOnlyPinForgot =>
      'PIN\'i unuttunuz mu? Ana cihazdan sıfırlanır.';

  @override
  String get reportDeviceAll => 'Tüm cihazlar';

  @override
  String reportDeviceRemoved(String device) {
    return '$device (kaldırıldı)';
  }

  @override
  String reportDeviceLine(String device) {
    return 'Cihaz: $device';
  }

  @override
  String get reportDeviceOwnNote =>
      'Yalnızca bu telefonun rakamları. Tüm dükkânın rakamları ana cihazdadır.';

  @override
  String get reportDeviceShiftsNote =>
      'Yalnızca bu telefonun vardiyaları. Tüm cihazların vardiyaları ana cihazdadır.';

  @override
  String get reportDeviceBalancesNote =>
      'Tüm dükkânın bakiyeleri; bu telefona ana cihazdan en son geldiği haliyle.';

  @override
  String get reportDeviceDebtorsNote =>
      'Bu cihazda kaydı yapılan müşteriler. Her bakiye, müşterinin dükkândaki tam bakiyesidir.';

  @override
  String get reportDeviceDebtStatsNote =>
      'Yeni borç ve ödemeler bu cihaza aittir. Müşterilerin borcu tüm dükkânındır.';

  @override
  String get reportDeviceArchivedNote =>
      'Tek cihaz seçildiğinde arşivlenen günler sayılmaz.';

  @override
  String get auditSyncConflict => 'İki cihaz aynı şeyi değiştirdi';

  @override
  String get auditSyncDuplicate =>
      'Barkod veya kod zaten kullanılıyor — alınmadı';

  @override
  String get auditSyncDropped =>
      'Alınmadı: bağlı olduğu kayıt ana cihazda silinmiş';

  @override
  String get auditSyncOverLimit => 'Başka cihazdan veresiye satış limiti aştı';

  @override
  String get auditHubAbsenceExtend => 'Ana cihaz olmadan satış uzatıldı';

  @override
  String get auditBackupHandover => 'Otomatik yedekleme ana cihaza devredildi';

  @override
  String get auditDeviceUnsentLost => 'Bir cihaz, yüklenmemiş işlerle ayrıldı';

  @override
  String get hubOnlyNeedsHub =>
      'Bu satış ana cihaza ulaştı. Düzeltmek veya iptal etmek için bu cihaz şu anda ana cihaza bağlı olmalı (aynı Wi-Fi).';

  @override
  String syncUpChipWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bekliyor',
    );
    return '$_temp0';
  }

  @override
  String syncUpWaitingToUpload(int count) {
    return 'Yüklenmeyi bekleyen: $count';
  }

  @override
  String get syncUpAllOnHub => 'Her şey ana cihazda';

  @override
  String syncUpLastUpload(String ago, String time) {
    return 'Son tam yükleme: $ago ($time)';
  }

  @override
  String syncUpDevicePending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt yüklenmeyi bekliyor',
    );
    return '$_temp0';
  }

  @override
  String get syncUpDeviceAllUploaded => 'Her şey yüklendi';

  @override
  String get syncUpDeviceUnknown =>
      'Bekleyen yükleme henüz bilinmiyor — o cihazda Souqi\'yi güncelleyin';

  @override
  String syncUpDeviceHeld(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt eksik geldi, kalanını bekliyor',
    );
    return '$_temp0';
  }

  @override
  String get syncUpChecking =>
      'Bu cihazın daha göndermesi gerekenler denetleniyor…';

  @override
  String syncUpRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$name» cihazındaki $count kayıt ana cihaza ulaşmadı. Cihazı şimdi kaldırırsanız dükkânın defterlerinde yer almayacak.',
    );
    return '$_temp0';
  }

  @override
  String syncUpRemoveHeard(String when) {
    return 'Cihazdan en son $when haber alındı; o zamandan sonra sattıkları burada sayılmadı ve onlar da kaybolur.';
  }

  @override
  String get syncUpRemoveNotConnected =>
      'Cihaz şu anda bağlı değil; son eşitlemeden sonra sattıkları burada sayılmadı ve onlar da kaybolur.';

  @override
  String syncUpRemoveUnknown(String name) {
    return '«$name» cihazında ana cihaza ulaşmamış ne kadar kayıt olduğu bilinmiyor. Cihazı şimdi kaldırırsanız göndermedikleri dükkânın defterlerinde yer almayacak.';
  }

  @override
  String syncUpRemoveNotHere(String name) {
    return '«$name» şu anda bağlı değil, bu yüzden sorulamıyor. Son haber alındığında her şeyi göndermişti.';
  }

  @override
  String get syncUpLostTick =>
      'Anladım: ana cihaza ulaşmayanlar dükkân için kaybolur.';

  @override
  String get syncUpRemoveAnyway => 'Yine de kaldır';

  @override
  String get syncUpLeaveBlockedTitle => 'Her şey ana cihaza ulaşmadı';

  @override
  String syncUpLeaveUnsent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count kayıt henüz ana cihaza ulaşmadı. Bu telefon şimdi dükkândan ayrılırsa dükkânın defterlerinde yer almayacak.',
    );
    return '$_temp0';
  }

  @override
  String get syncUpLeaveHow =>
      'Bu telefonu dükkânın Wi-Fi ağına, ana cihazın yakınına getirin ve “Şimdi eşitle”ye dokunun. Her şey ulaşınca ayrılabilir.';

  @override
  String get syncUpLeaveAllSent =>
      'Artık her şey ana cihaza ulaştı. Bu telefon dükkândan ayrılabilir.';

  @override
  String get syncUpLeaveAnyway => 'Yine de ayrıl';

  @override
  String get syncUpLeavePinReason =>
      'Her şeyi yüklemeden dükkândan ayrılmak için PIN\'i girin.';

  @override
  String get syncUpEntryNeedsHub =>
      'Bu kayıt ana cihaza ulaştı. Ters kayıt yapmak için bu cihaz şu anda ana cihaza bağlı olmalı (aynı Wi-Fi).';

  @override
  String get hubAbsenceBlockedTitle => 'Bu cihazda satış durduruldu';

  @override
  String hubAbsenceBlocked(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Bu cihaz $days gündür ana cihaza ulaşmadı.',
      one: 'Bu cihaz 1 gündür ana cihaza ulaşmadı.',
      zero: 'Bu cihaz uzun süredir ana cihaza ulaşmadı.',
    );
    return '$_temp0 Dükkânın Wi-Fi ağına bağlayın veya sahibine sorun.';
  }

  @override
  String get hubAbsenceBlockedDetail =>
      'Hiçbir şey kaybolmaz: bu cihazdaki her şey açılabilir, yazdırılabilir ve yedeklenebilir; henüz gönderilmeyenler iki cihaz bağlanır bağlanmaz ana cihaza gider.';

  @override
  String hubAbsenceExtendAction(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Sahip: $days gün daha izin ver',
      one: 'Sahip: 1 gün daha izin ver',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceExtendReason =>
      'Bu cihazın ana cihaz olmadan satış yapmasına izin vermek için PIN\'i girin.';

  @override
  String get hubAbsenceExtendConfirmTitle => 'Bu cihaz satışa devam etsin mi?';

  @override
  String hubAbsenceExtendConfirm(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Bu cihaz ana cihaz olmadan $days gün daha satış yapacak.',
      one: 'Bu cihaz ana cihaz olmadan 1 gün daha satış yapacak.',
    );
    return '$_temp0 Bu, etkinlik günlüğüne yazılır.';
  }

  @override
  String get hubAbsenceExtendConfirmYes => 'İzin ver';

  @override
  String hubAbsenceExtendDone(String date) {
    return 'Bu cihaz $date tarihine kadar satış yapabilir.';
  }

  @override
  String hubAbsenceCountdown(int n, String days) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$days gün kaldı: bu cihazı ana cihaza bağlayın.',
      one: '1 gün kaldı: bu cihazı ana cihaza bağlayın.',
      zero: 'Son gün: bu cihazı bugün ana cihaza bağlayın, yoksa satış durur.',
    );
    return '$_temp0';
  }

  @override
  String get hubAbsenceDismiss => 'Bugünlük gizle';

  @override
  String get hubAbsenceSettingsSection => 'Dükkânın diğer cihazları';

  @override
  String get hubAbsenceSettingTitle => 'Ana cihaz olmadan satışı durdur';

  @override
  String get hubAbsenceSettingHint =>
      'Bu süre boyunca ana cihaza ulaşmayan cihaz, yeniden bağlanana kadar satışı durdurur. Sahip o cihazda ek gün verebilir.';

  @override
  String get creditOfflineRuleTitle => 'Limit üstü veresiye satış';

  @override
  String get creditOfflineRuleHint =>
      'Bir satış müşterinin veresiye limitini aştığında — bağlı olsun olmasın her cihazda. Onay istenirse, bir saatten uzun süredir eşitlenmemiş bir cihaz limiti olan müşteriye her veresiye satışta da sorar.';

  @override
  String get creditOfflineRuleWarn => 'Yalnızca uyar';

  @override
  String get creditOfflineRuleStrict => 'Yönetici onayı iste';

  @override
  String creditOfflineBalanceAsOf(String time) {
    return 'Bakiye $time itibarıyla — bu cihaz bağlı değil';
  }

  @override
  String get creditOfflineBalanceUnknown =>
      'Bu cihaz bağlı değil — bakiye güncel olmayabilir';

  @override
  String get creditOfflineApprovalNotice =>
      'Bu cihaz bir saatten uzun süredir eşitlenmedi. Bu müşteriye veresiye satış için yönetici onayı gerekir.';

  @override
  String get creditOfflineApproveAndSave => 'Onayla ve kaydet';

  @override
  String get creditOfflinePinReason =>
      'Bu cihaz bağlı değilken veresiye satış için PIN\'i girin.';

  @override
  String get creditOfflineConfirmTitle =>
      'Bağlı değilken veresiye satılsın mı?';

  @override
  String get auditDetailOfflineRule => 'Bağlı olmayan cihaz: onaylandı';

  @override
  String auditDetailUntil(String date) {
    return '$date tarihine kadar';
  }

  @override
  String get clientJobsReportNote =>
      'Günlük veresiye raporu, tüm dükkânın rakamlarına sahip olan ana cihazda hazırlanır. Bu cihazda çalışmaz.';

  @override
  String get clientJobsSummaryNote =>
      'Günlük özet, tüm dükkânın rakamlarına sahip olan ana cihazdan gelir. Bu cihazda çalışmaz.';

  @override
  String get clientJobsRunsOnMain => 'Ana cihazda çalışır';

  @override
  String get clientJobsBackupNote =>
      'Otomatik yedekleme ana cihazda çalışır. Bu cihaz yalnızca ana cihaza ulaşmamış satışları varken kendini yedekler.';

  @override
  String clientJobsBackupWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt ana cihazı bekliyor — yedekleme hâlâ açık',
    );
    return '$_temp0';
  }

  @override
  String get clientJobsBackupDone =>
      'Hepsi ana cihaza yüklendi — otomatik yedekleme burada kapalı';

  @override
  String devicePrefixTaken(String prefix) {
    return 'Dükkânın bir cihazı $prefix ön ekini kullanıyor veya daha önce kullandı. Başka bir ön ek seçin.';
  }

  @override
  String leaseNoneHere(String name) {
    return '$name: bu cihazda kart kalmadı. Ana cihaza bağlanınca yenileri gelir.';
  }

  @override
  String leaseShortHere(String name, String wanted, String available) {
    return '\"$name\": istenen $wanted, bu cihazda $available';
  }

  @override
  String get leaseNoneHereShort => 'Bu cihazda yok';

  @override
  String leaseHere(String count) {
    return 'Bu cihazda: $count';
  }

  @override
  String get hubOnlyBeingCorrected =>
      'Dükkânın başka bir cihazı bu kayıtla işini bitirmedi. O cihaz bağlandıktan sonra tekrar deneyin.';

  @override
  String get auditCodeLease => 'Cihaza kart verildi';

  @override
  String get auditCodeLeaseReturn => 'Cihaz kartları geri verdi';

  @override
  String get auditCodeLeaseRecall =>
      'Cihaza kart verme durduruldu veya sürdürüldü';

  @override
  String get auditCodeLeaseFrozen => 'Kaldırılan cihazdaki kartlar donduruldu';

  @override
  String get auditCodeLeaseRelease => 'Dondurulan kartlar ana cihaza bırakıldı';

  @override
  String get auditCodeLeaseKeep => 'Dondurulan kartlar öyle bırakıldı';

  @override
  String get auditCodeLateSale =>
      'Kaldırılan cihazın kart satışları kaydedildi';

  @override
  String get auditCodeSoldTwice => 'Bir kart iki kez satıldı';

  @override
  String get auditSyncProductKept =>
      'Silinen ürün tutuldu: başka cihazda satılmış';

  @override
  String get auditSyncSoldDeleted => 'Ana cihazda silinen ürünün satışı';

  @override
  String get auditReviewDecision => 'İnceleme listesi: karar';

  @override
  String get devicePrefixNeedsHub =>
      'Ön eki ana cihaz verir. Bu cihazı ana cihaza bağlayın, sonra değiştirin.';

  @override
  String get reverseHeldElsewhere =>
      'Başka bir cihaz bu kayıtla işini bitirmedi. Ana cihaza bağlandıktan sonra tekrar deneyin.';

  @override
  String reverseHeldBy(String name) {
    return '«$name» bu kayıtla işini bitirmedi. Ana cihaza bağlandıktan sonra tekrar deneyin.';
  }

  @override
  String get reverseAlreadyDone =>
      'Bu kayda başka bir cihazda zaten ters kayıt yapıldı.';

  @override
  String syncStopCodesText(String count) {
    return 'Kaldırılan cihazlarda dondurulan kartlar: $count. Yeniden bu telefonun kartları olur. O cihazlardan biri hâlâ satış yapıyorsa aynı kart iki kez satılır.';
  }

  @override
  String syncRemoveCodesText(String count, String name) {
    return '«$name» cihazında kalan satılmamış kartlar: $count. Siz Kart stoğu ekranında karar verene kadar dondurulur; kimse satamaz.';
  }

  @override
  String get reviewFieldName => 'Ad';

  @override
  String get reviewFieldPrice => 'Fiyat';

  @override
  String get reviewFieldCost => 'Maliyet';

  @override
  String get reviewFieldLimit => 'Veresiye limiti';

  @override
  String get reviewFieldBarcode => 'Barkod';

  @override
  String get reviewFieldCode => 'Kod';

  @override
  String get reviewFieldPhone => 'Telefon';

  @override
  String get reviewFieldOther => 'diğer ayrıntılar';

  @override
  String get reviewListSeparator => ', ';

  @override
  String get reviewNameless => '(adsız)';

  @override
  String reviewConflictTitle(String label) {
    return '«$label» iki cihazda değiştirildi';
  }

  @override
  String reviewConflictText(String fields) {
    return 'Sonraki değişiklik tutuldu. Kaybeden: $fields.';
  }

  @override
  String get reviewConflictRestore => 'Kaybedeni geri koy';

  @override
  String reviewDuplicateTitle(String label) {
    return '«$label» bir değer olmadan kaydedildi';
  }

  @override
  String reviewDuplicateText(String field, String value) {
    return '$field $value başka bir kayıtta kullanılıyor; bu kayıt onsuz kaydedildi.';
  }

  @override
  String get reviewDuplicateRestore => 'Buna ver';

  @override
  String reviewOverLimitTitle(String customer) {
    return '«$customer» veresiye limitini aştı';
  }

  @override
  String reviewOverLimitText(String balance, String limit) {
    return 'Birden fazla cihazdan yapılan veresiye satışlar toplandı. Bakiye: $balance · Limit: $limit';
  }

  @override
  String reviewProductKeptTitle(String name) {
    return '«$name» burada silindi, başka cihazda satıldı';
  }

  @override
  String get reviewProductKeptText =>
      'Satış geçerli kalsın diye ürün tutuldu ve satışa kapatıldı.';

  @override
  String get reviewProductKeptRestore => 'Yeniden satışa aç';

  @override
  String reviewSoldDeletedTitle(String name) {
    return '«$name» silindikten sonra satıldı';
  }

  @override
  String get reviewSoldDeletedText =>
      'Satış geçerli. Ürün artık ürün listesinde değil.';

  @override
  String reviewExtendTitle(String name) {
    return '«$name» ana cihaz olmadan satmaya devam etti';
  }

  @override
  String reviewExtendText(String date) {
    return '$date tarihine kadar satmasına izin verildi.';
  }

  @override
  String reviewApprovedBy(String name) {
    return 'Onaylayan: $name.';
  }

  @override
  String reviewFrozenTitle(String name) {
    return '«$name» cihazında dondurulan kartlar';
  }

  @override
  String leaseFrozenText(String count) {
    return 'Cihaza ulaşılamadan kaldırıldı. Elindeki kartlar: $count. Bazılarını satmış olabileceği için donduruldu.';
  }

  @override
  String get leaseRelease => 'Bu cihaza bırak';

  @override
  String get leaseKeepFrozen => 'Dondurulmuş kalsın';

  @override
  String reviewTwiceTitle(String name) {
    return '«$name» ürününün bir kartı iki kez satıldı';
  }

  @override
  String reviewTwiceText(String first, String second) {
    return 'Fişler: $first ve $second. Defterlerde ilk satış geçerlidir; ikincisini müşteriyle çözün.';
  }

  @override
  String get leaseReleaseTitle => 'Dondurulan kartlar bırakılsın mı?';

  @override
  String get leaseKeepTitle => 'Kartlar dondurulmuş kalsın mı?';

  @override
  String leaseReleaseText(String name) {
    return 'Yeniden bu cihazın kartları olur ve satılabilir. «$name» uzaktayken bazılarını sattıysa o kartlar iki kez satılmış olur — o cihazdan yeniden haber alınırsa uygulama size bildirir. Yalnızca cihaz tamamen kaybolduysa veya sıfırlandıysa bırakın.';
  }

  @override
  String leaseKeepText(String name) {
    return 'Kimse satamaz. «$name» cihazından yeniden haber alınırsa sattığı kartlar satılmış olarak kaydedilir. Kalanları sonra Kart stoğu ekranından bırakabilirsiniz.';
  }

  @override
  String get leasePinReason =>
      'Dondurulan kartlar hakkında karar vermek için PIN\'i girin.';

  @override
  String get leaseReleasedSnack => 'Kartlar bu cihazın stoğuna döndü';

  @override
  String get leaseKeptSnack => 'Kartlar dondurulmuş kalıyor';

  @override
  String get reviewTitle => 'İncelenecekler';

  @override
  String get reviewHomeText =>
      'Cihazların işleri birleşirken uygulamanın verdiği kararlar';

  @override
  String get reviewEmpty =>
      'İncelenecek bir şey yok.\n\nİki cihaz aynı şeyi değiştirdiğinde uygulamanın verdiği karar burada listelenir.';

  @override
  String get reviewIntro =>
      'Cihazların işleri birleşirken uygulamanın kendi başına verdiği kararlar. Olduğu gibi bırakın veya kaybedeni geri koyun.';

  @override
  String get reviewKeptSnack => 'Olduğu gibi bırakıldı';

  @override
  String get reviewRestoredSnack => 'Geri konuldu. Bütün cihazlara gider.';

  @override
  String get reviewGoneSnack => 'Artık yok. Listeden çıkarıldı.';

  @override
  String get reviewRefusedSnack =>
      'Geri konulamadı: değer başka bir yerde kullanılıyor.';

  @override
  String reviewDeviceLine(String name) {
    return 'Cihaz: $name';
  }

  @override
  String get reviewSeen => 'Tamam';

  @override
  String get reviewKeep => 'Böyle kalsın';

  @override
  String leaseTakeBackTitle(String name) {
    return '«$name» cihazından kartlar geri alınsın mı?';
  }

  @override
  String get leaseTakeBackText =>
      'Satmadığı kartlar bir sonraki bağlantısında bu cihaza döner ve siz yeniden kart verene kadar yenisi verilmez. Bağlanana kadar elindekileri satmaya devam edebilir.';

  @override
  String get leaseTakeBack => 'Kartlarını geri al';

  @override
  String get leaseTakeBackSnack =>
      'Satılmamış kartları bağlandığında geri gelir';

  @override
  String get leaseGiveAgainSnack => 'Bağlandığında yeniden kart verilir';

  @override
  String get leaseDevicesTitle => 'Her cihazdaki kartlar';

  @override
  String get leaseThisDevice => 'Bu cihaz (ana)';

  @override
  String get leaseRemovedTag => 'kaldırıldı';

  @override
  String leaseCountsHub(String sold, String free) {
    return 'Satılan: $sold · Kalan: $free';
  }

  @override
  String leaseCounts(String leased, String sold, String free) {
    return 'Verilen: $leased · Satılan: $sold · Kalan: $free';
  }

  @override
  String leaseFrozenCount(String count) {
    return 'Dondurulan: $count';
  }

  @override
  String get leaseHeldNote => 'Kartları geri alındı — yenisi verilmiyor';

  @override
  String get leaseGiveAgain => 'Yeniden kart ver';

  @override
  String get leaseSizeNone => 'Diğer cihazlara kart verilmiyor';

  @override
  String leaseSizeLabel(String count) {
    return 'Ürün başına bir seferde verilen kart: $count';
  }

  @override
  String get leaseSizeChange => 'Sayıyı değiştir';

  @override
  String get leaseSizeOptionNone => 'Hiç';

  @override
  String get leaseSizeHint =>
      'Bağlı bir cihaz, elindekilerin yarısını sattığında yenilerini alır. Elindeki kartları ağ olmadan satar.';

  @override
  String get diagConnTitle => 'Bağlantıyı kontrol et';

  @override
  String get diagConnHint =>
      'Dükkânın cihazlarının birbirine ulaşıp ulaşamadığını ve neyin engel olduğunu gösterir. Hiçbir şeyi değiştirmez.';

  @override
  String get diagConnAgain => 'Yeniden kontrol et';

  @override
  String get diagConnCopy => 'Raporu kopyala';

  @override
  String get diagConnCopied =>
      'Rapor kopyalandı. Destek için yazacağınız mesaja yapıştırın.';

  @override
  String get diagConnChecking => 'Kontrol ediliyor…';

  @override
  String get diagConnSearching => 'Ana cihaz Wi-Fi ağında aranıyor…';

  @override
  String get diagConnReadOnly =>
      'Bu sayfa yalnızca bakar. Hiçbir şeyi değiştirmez.';

  @override
  String get diagConnClientOk => 'Bu cihaz ana cihaza bağlı.';

  @override
  String get diagConnNoWifi => 'Bu cihaz bir Wi-Fi ağına bağlı değil.';

  @override
  String get diagConnNoWifiHint =>
      'Dükkânın Wi-Fi ağına — ana cihazın bağlı olduğu ağa — veya ana cihazın erişim noktasına bağlayın.';

  @override
  String get diagConnNoPermission =>
      'Souqi\'nin Wi-Fi ağındaki cihazlara ulaşma izni yok.';

  @override
  String get diagConnNoPermissionHint =>
      'Telefonun ayarlarında Uygulamalar → Souqi → İzinler bölümünü açın ve “Yakındaki cihazlar” iznini verin.';

  @override
  String get diagConnBlocked =>
      'Ana cihaz bu Wi-Fi ağında, ama ona ulaşılamıyor.';

  @override
  String get diagConnBlockedHint =>
      'Modem cihazların birbiriyle konuşmasına izin vermiyor (çoğu zaman AP izolasyonu / misafir ağı denir). Misafir ağını değil, ana Wi-Fi ağını kullanın.';

  @override
  String get diagConnBlockedHotspot =>
      'Başka bir yol: ana cihazın erişim noktasını açın ve bu cihazı ona bağlayın.';

  @override
  String get diagConnNotFound => 'Ana cihaz bu Wi-Fi ağında bulunamadı.';

  @override
  String get diagConnNotFoundHint =>
      'Ana cihazın açık olduğunu, üzerinde Souqi\'nin açık olduğunu ve iki cihazın da aynı Wi-Fi ağında (misafir ağında değil) olduğunu kontrol edin.';

  @override
  String diagConnBatteryHint(String notice) {
    return 'Ana cihazda “$notice” bildirimi kaybolduysa pil tasarrufu Souqi\'yi orada kapatmıştır. Souqi\'yi o cihazda yeniden açın ve pil tasarrufunun dışında tutun.';
  }

  @override
  String get diagConnStranger =>
      'Ana cihazın adresinde bir cihaz yanıt veriyor, ama bu dükkânın ana cihazı değil.';

  @override
  String get diagConnStrangerHint =>
      'Ana cihazın adresi değişmiş olabilir: bu cihaz kendiliğinden aramaya devam eder. Ana cihaz yeniden kurulduysa bu cihazın dükkândan ayrılıp yeniden katılması gerekir.';

  @override
  String get diagConnKeepsSelling =>
      'Bu cihaz satışa devam eder. Sattıkları, ana cihaza ulaşılır ulaşılmaz gönderilir.';

  @override
  String get diagConnSlow =>
      'İki cihaz arasındaki Wi-Fi yavaş. Eşitleme daha uzun sürer; hiçbir şey kaybolmaz. Modeme yaklaşmak işe yarar.';

  @override
  String get diagConnHubOk => 'Diğer cihazlar bu cihaza ulaşabilir.';

  @override
  String get diagConnHubNobody =>
      'Şu anda bağlı başka cihaz yok. Bağlı olması gereken cihazda “Bağlantıyı kontrol et”i açın: neyin engel olduğunu söyler.';

  @override
  String get diagConnServiceOff =>
      'Bu cihazı ulaşılabilir tutan bildirim kapalı.';

  @override
  String get diagConnServiceOffHint =>
      'Android veya pil tasarrufu onu durdurdu. Ekran kapalıyken diğer cihazlar bu cihaza ulaşamaz. Souqi\'yi kapatıp yeniden açın, sonra telefonun ayarlarında Souqi\'yi pil tasarrufunun dışında tutun.';

  @override
  String diagConnFactWifi(String address) {
    return 'Wi-Fi ağındaki adres: $address';
  }

  @override
  String get diagConnFactNoWifi => 'Wi-Fi: bağlı değil';

  @override
  String get diagConnFactHotspot => 'Erişim noktasını bu cihaz çalıştırıyor.';

  @override
  String diagConnFactGateway(String address) {
    return 'Modem: $address';
  }

  @override
  String diagConnFactAt(String address) {
    return 'Bağlı olduğu adres: $address';
  }

  @override
  String diagConnFactLastAt(String address) {
    return 'Son ulaşılan adres: $address';
  }

  @override
  String diagConnFactFoundBy(String how) {
    return 'Bulunma yolu: $how';
  }

  @override
  String get diagConnStepLastKnown => 'Son adres';

  @override
  String get diagConnStepNsd => 'Wi-Fi ağındaki duyuru';

  @override
  String get diagConnStepGateway => 'Erişim noktası adresi';

  @override
  String get diagConnStepProbe => 'Ağda arama';

  @override
  String get diagConnStepManual => 'Yazılan adres';

  @override
  String diagConnRoundTrip(String ms) {
    return 'Yanıt süresi: $ms ms';
  }

  @override
  String get diagConnNoAnswer =>
      'Ana cihaz teste zamanında yanıt vermedi. Meşgul olabilir; biraz sonra yeniden kontrol edin.';

  @override
  String get diagConnClockSame => 'İki saat aynı.';

  @override
  String diagConnClockAhead(String time) {
    return 'Bu cihazın saati ana cihazın saatinden $time ileride.';
  }

  @override
  String diagConnClockBehind(String time) {
    return 'Bu cihazın saati ana cihazın saatinden $time geride.';
  }

  @override
  String get diagConnClockMeaning =>
      'Düzeltilecek bir şey yok: fişlerdeki saatler ana cihazı izler.';

  @override
  String diagConnDurSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count saniye',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dakika',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count saat',
    );
    return '$_temp0';
  }

  @override
  String diagConnDurDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gün',
    );
    return '$_temp0';
  }

  @override
  String diagConnVersions(String mine, String hub) {
    return 'Bu cihazdaki Souqi: $mine · ana cihazdaki: $hub';
  }

  @override
  String diagConnVersionMine(String version) {
    return 'Bu cihazdaki Souqi: $version';
  }

  @override
  String diagConnPhone(String model, String sdk) {
    return 'Telefon: $model, Android API $sdk';
  }

  @override
  String get diagConnSearchTitle => 'Son aramanın bulduğu';

  @override
  String get diagConnNoSearch => 'Henüz tamamlanan bir arama yok.';

  @override
  String diagConnTryAnswered(String how, String address) {
    return '$how ($address): yanıt verdi';
  }

  @override
  String diagConnTryNoAnswer(String how, String address) {
    return '$how ($address): yanıt yok';
  }

  @override
  String diagConnTryRefused(String how, String address) {
    return '$how ($address): yanıt verdi, ama bu dükkânın ana cihazı değil';
  }

  @override
  String get diagConnWalkNothing => 'Ağda arama: hiçbir adres yanıt vermedi';

  @override
  String get diagConnSectionSync => 'Eşitleme';

  @override
  String diagConnHubAddresses(String addresses) {
    return 'Adresler: $addresses';
  }

  @override
  String diagConnHubPort(String port) {
    return 'Bağlantı noktası: $port';
  }

  @override
  String get diagConnNoticeOn => 'Ulaşılabilir tutan bildirim: açık';

  @override
  String get diagConnNoticeOff => 'Ulaşılabilir tutan bildirim: kapalı';

  @override
  String get diagConnBatteryOk => 'Pil tasarrufu: Souqi kapsam dışında';

  @override
  String get diagConnBatteryRisk =>
      'Pil tasarrufu: Souqi kapsam dışında değil — telefon ekran kapalıyken onu kapatabilir';

  @override
  String get diagConnAnnounced => 'Wi-Fi ağında duyuruluyor: evet';

  @override
  String get diagConnNotAnnounced =>
      'Wi-Fi ağında duyuruluyor: hayır — cihazlar bu cihazı adresinden bulur';

  @override
  String diagConnDevConnectedFrom(String address) {
    return 'Şu anda bağlı, adresi $address';
  }

  @override
  String get diagConnDevConnected => 'Şu anda bağlı';

  @override
  String diagConnDevSeenFrom(String when, String address) {
    return 'Son görülme: $when, adresi $address';
  }

  @override
  String diagConnSkewDeviceOlder(String name, String theirs, String mine) {
    return '«$name» güncellenmeli: onda Souqi $theirs, bu cihazda $mine var. Souqi\'yi o cihazda güncelleyin. İkisi de satışa devam eder; satışları güncellemeden sonra gelir.';
  }

  @override
  String diagConnSkewHubOlder(String name, String theirs, String mine) {
    return '«$name» cihazında daha yeni bir Souqi var ($theirs); bu cihazda $mine var. Souqi\'yi bu cihazda güncelleyin. İkisi de satışa devam eder; satışları güncellemeden sonra gelir.';
  }

  @override
  String diagConnSkewUnknown(String name) {
    return '«$name» cihazında Souqi\'nin başka bir sürümü var ve eşitleyemiyor. Souqi\'yi iki cihazda da güncelleyin. Bu arada ikisi de satışa devam eder.';
  }

  @override
  String diagConnSkewUpdateThis(String hub, String mine) {
    return 'Ana cihazda Souqi $hub, bu cihazda $mine var. Souqi\'yi bu cihazda güncelleyin. Satışa devam eder; satışları güncellemeden sonra yüklenir.';
  }

  @override
  String diagConnSkewUpdateMain(String mine, String hub) {
    return 'Bu cihazda Souqi $mine, ana cihazda $hub var. Souqi\'yi ana cihazda güncelleyin. İkisi de satışa devam eder; bu cihazın satışları güncellemeden sonra yüklenir.';
  }

  @override
  String get diagConnReportTitle => 'Souqi — bağlantı kontrolü';

  @override
  String get diagConnReportRoleMain => 'Görev: ana cihaz';

  @override
  String diagConnReportRoleCounter(String number) {
    return 'Görev: dükkânın $number numaralı cihazı';
  }

  @override
  String diagConnReportShop(String prefix) {
    return 'Dükkân: $prefix…';
  }

  @override
  String corrHeldBy(String name) {
    return '«$name» bu fişle işini bitirmedi. Ana cihaza bağlandıktan sonra tekrar deneyin.';
  }

  @override
  String get corrHeldElsewhere =>
      'Başka bir cihaz bu fişle işini bitirmedi. Ana cihaza bağlandıktan sonra tekrar deneyin.';

  @override
  String corrBusyBy(String name) {
    return '«$name» bu fişle işini bitirmedi. Bu cihaza bağlandıktan sonra tekrar deneyin.';
  }

  @override
  String get corrBusy =>
      'Dükkânın başka bir cihazı bu fişle işini bitirmedi. O cihaz bağlandıktan sonra tekrar deneyin.';

  @override
  String get prodHandMenu => 'Kart ver…';

  @override
  String prodHandTitle(String name) {
    return '$name cihazına kart ver';
  }

  @override
  String get prodHandProduct => 'Kart';

  @override
  String prodHandHas(String count) {
    return 'Ana cihazda: $count';
  }

  @override
  String get prodHandCount => 'Adet';

  @override
  String get prodHandHint =>
      'Kartlar hemen o cihazın olur: ana cihaz artık onları satmaz, cihaz da kendisine ilk ulaşıldığında kartları alır.';

  @override
  String get prodHandHeld =>
      'Bu cihazın kartları geri alınmıştı. Kart verirseniz yeniden kart almaya başlar.';

  @override
  String get prodHandConfirm => 'Ver';

  @override
  String prodHandTooMany(String count) {
    return 'Ana cihazda yalnızca $count var';
  }

  @override
  String get prodHandEnterNumber => 'Adedi girin';

  @override
  String get prodHandNone => 'Ana cihazda verilebilecek kart yok.';

  @override
  String prodHandDone(int n, String count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$name cihazına $count kart verildi.',
      one: '$name cihazına 1 kart verildi.',
      zero: '$name cihazına kart verilmedi.',
    );
    return '$_temp0 Cihaza ilk ulaşıldığında kartları alır.';
  }

  @override
  String prodHandShort(String name, String given, String asked) {
    return '$name cihazına istenen $asked karttan $given tanesi verildi; ana cihazda daha fazlası yoktu.';
  }

  @override
  String get prodHandNothing => 'Hiç kart verilmedi: ana cihazda kart kalmadı.';

  @override
  String get prodAuditHand => 'Cihaza elle kart verildi';

  @override
  String prodAuditAsked(String count) {
    return 'İstenen: $count';
  }

  @override
  String get prodAuditGivenAgain => 'Yeniden kart veriliyor';

  @override
  String get prodAuditRelinked => 'Silinen ürünün satışları bağlandı';

  @override
  String prodAuditLines(String count) {
    return 'Bağlanan satır: $count';
  }

  @override
  String get prodAuditMade => 'Ürün yeniden oluşturuldu';

  @override
  String get prodAuditOnSaleAgain => 'Yeniden satışa açıldı';

  @override
  String get prodAuditTwin => 'İki cihaz aynı ürünü oluşturdu — tek ürün oldu';

  @override
  String get prodBringBack => 'Ürünü geri getir';

  @override
  String get prodSoldDeletedText =>
      'Satış geçerli, ama ürünsüz. “Ürünü geri getir” ürünü yeniden ürün listesine koyar ve ondan satılanları ona bağlar.';

  @override
  String prodBroughtBackSnack(String name) {
    return '«$name» geri geldi. Satışları ona bağlandı, bütün cihazlarda.';
  }

  @override
  String get reconAuditReconcile =>
      'Bir cihaz elindeki her şeyi ana cihazla karşılaştırdı';

  @override
  String reconAuditRows(String up, String down) {
    return 'Ana cihaza gönderilen: $up · ondan alınan: $down';
  }

  @override
  String get reconStateChecking =>
      'Her şey ana cihazla karşılaştırılıyor… Bu telefon bu sırada satışa devam eder.';

  @override
  String get custTwinTitle => 'Aynı müşteri iki kez mi?';

  @override
  String custTwinByPhone(String name, String phone, String other) {
    return '«$name» $phone numarasıyla eklendi. «$other» zaten bu numarayla kayıtlı.';
  }

  @override
  String custTwinByName(String name) {
    return '«$name» yeniden eklendi: bu adla, telefon numarası olmayan bir müşteri zaten var.';
  }

  @override
  String get custTwinMerge => 'Aynı kişi — birleştir';

  @override
  String get custTwinKeep => 'İki ayrı kişi';

  @override
  String custRenewedTwiceTitle(String account) {
    return 'İki cihazda yenilendi: $account';
  }

  @override
  String custRenewedTwiceText(
    String customer,
    String first,
    String second,
    String date,
  ) {
    return '$customer: $first ve $second numaralı fişler, cihazlar ayrıyken aynı hesabı yeniledi. İki satış da geçerli; hesap artık $date tarihine kadar ödendi.';
  }

  @override
  String custRenewedTwiceTextNoDate(
    String customer,
    String first,
    String second,
  ) {
    return '$customer: $first ve $second numaralı fişler, cihazlar ayrıyken aynı hesabı yeniledi. İki satış da geçerli.';
  }

  @override
  String custMergedSnack(String name) {
    return '«$name» ile birleştirildi. Müşteri sayfasından geri alınabilir.';
  }

  @override
  String custMergeNoteInto(String name) {
    return '«$name» ile birleştirildi';
  }

  @override
  String custMergeNoteFrom(String name) {
    return '«$name» müşterisinden aktarıldı';
  }

  @override
  String get custMergeNoteUndo => 'Birleştirme geri alındı';

  @override
  String get custMergePinReason => 'Müşterileri birleştirme';

  @override
  String custMergedIntoBanner(String name) {
    return '«$name» ile birleştirildi. Bu müşteriye ait her şey artık orada.';
  }

  @override
  String custAbsorbedLine(String name) {
    return '«$name» bu müşteriyle birleştirildi.';
  }

  @override
  String get custUndoMerge => 'Birleştirmeyi geri al';

  @override
  String get custUndoMergeTitle => 'Birleştirme geri alınsın mı?';

  @override
  String custUndoMergeText(String name, String other) {
    return '«$name» yeniden ayrı bir müşteri olur ve «$other» müşterisine taşınanları geri alır: hesaplar, fişler ve bakiye. O günden beri «$other» müşterisinden alınan ödemeler onda kalır.';
  }

  @override
  String get custUndoneSnack => 'Birleştirme geri alındı.';

  @override
  String custUndoBlocked(String name) {
    return '«$name» sonradan başka bir müşteriyle birleştirildi. Önce o birleştirmeyi geri alın.';
  }

  @override
  String get custUndoNothing => 'Burada geri alınacak bir birleştirme kalmadı.';

  @override
  String get custAuditTwin => 'Aynı müşteri iki cihazda';

  @override
  String get custAuditMerge => 'Müşteriler birleştirildi';

  @override
  String get custAuditMergeUndo => 'Müşteri birleştirmesi geri alındı';

  @override
  String get custAuditDoubleRenewal => 'Hesap iki cihazda yenilendi';

  @override
  String custAuditMergedOne(String name) {
    return 'birleştirilen: «$name»';
  }

  @override
  String custAuditOutOf(String name) {
    return '«$name» müşterisinden ayrıldı';
  }

  @override
  String custAuditSameAs(String name) {
    return '«$name» olabilir';
  }

  @override
  String get custAuditLate => 'birleştirmeden sonra geldi';

  @override
  String custAuditPaidUntil(String date) {
    return 'artık $date tarihine kadar ödendi';
  }

  @override
  String get handinRemovedRefusal =>
      'Bu telefon dükkândan kaldırıldı. Tek başına kullanın (Dükkândan ayrıl) veya dükkâna yeniden katılın.';

  @override
  String get handinBannerTitle => 'Bu telefon dükkândan kaldırıldı';

  @override
  String handinBannerWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count kayıt hâlâ yalnızca bu telefonda. Teslim etmek için ana cihaza bir kez daha bağlanın.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerFinish =>
      'Bu telefonun göndermediklerini alması için ana cihaza bir kez daha bağlanın.';

  @override
  String handinBannerDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt ana cihaza teslim edildi. Hiçbir şey kaybolmadı.',
    );
    return '$_temp0';
  }

  @override
  String get handinBannerDoneNone =>
      'Bu telefonun kaydettiği her şey ana cihazda. Hiçbir şey kaybolmadı.';

  @override
  String handinBannerStranded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count kayıt yalnızca bu telefonda: ana cihaz artık bu telefondan bir şey almıyor. Kayıtlar hâlâ burada — bu telefonun yedeğini alın ve dükkân sahibine haber verin.',
    );
    return '$_temp0';
  }

  @override
  String get handinLeaveHow =>
      'Önce ana cihaza bağlanın — bu telefonun göndermediği her şeyi alır. Bu telefonu dükkânın Wi-Fi ağına, ana cihazın yakınına getirin ve “Şimdi eşitle”ye dokunun.';

  @override
  String get handinDeviceWaiting =>
      'Göndermedikleri, ana cihaza yeniden ulaştığında gelir.';

  @override
  String handinDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Teslim ediyor: şimdiye kadar $count belge alındı.',
    );
    return '$_temp0';
  }

  @override
  String handinDeviceDone(String when) {
    return '$when tarihinde her şeyi teslim etti.';
  }

  @override
  String handinRemoveUnsent(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$name» cihazındaki $count kayıt ana cihaza ulaşmadı. Kaybolmaz: o telefon ana cihaza bir daha ulaştığında bunları teslim eder ve “İncelenecekler” listesinde görünür.',
    );
    return '$_temp0';
  }

  @override
  String handinRemoveUnknown(String name) {
    return '«$name» cihazında ana cihaza ulaşmamış ne kadar kayıt olduğu bilinmiyor. Göndermedikleri kaybolmaz: o telefon ana cihaza bir daha ulaştığında teslim eder.';
  }

  @override
  String handinRemoveHeard(String when) {
    return 'Cihazdan en son $when haber alındı; o zamandan sonra sattıkları burada sayılmadı — onlar da teslim edilir.';
  }

  @override
  String get handinRemoveNotConnected =>
      'Cihaz şu anda bağlı değil; son eşitlemeden sonra sattıkları burada sayılmadı — onlar da teslim edilir.';

  @override
  String get handinRemoveText =>
      'Eşitlemeyi bırakır ve artık dükkânda satış yapamaz. Ana cihaza bir daha ulaştığında göndermediği her şeyi — bir kez — teslim eder, sonra kapatılır. Yeri başka bir cihaz için yeniden boşalır.';

  @override
  String get handinRemoveTick =>
      'Anladım: o telefon ana cihaza yeniden ulaşana kadar göndermedikleri dükkânın defterlerinde yer almaz.';

  @override
  String handinReviewSale(String number) {
    return 'Fiş $number';
  }

  @override
  String handinReviewReturn(String number) {
    return 'İade $number';
  }

  @override
  String handinReviewVoid(String number) {
    return 'Fiş $number iptal edildi';
  }

  @override
  String handinReviewPayment(String number) {
    return 'Tahsilat makbuzu $number';
  }

  @override
  String get handinReviewDebt => 'Veresiye kaydı';

  @override
  String get handinReviewReversal => 'Veresiye kaydı geri alındı';

  @override
  String handinReviewExpense(String label) {
    return 'Gider: $label';
  }

  @override
  String handinReviewExpenseEdited(String label) {
    return 'Gider düzenlendi: $label';
  }

  @override
  String handinReviewExpenseDeleted(String label) {
    return 'Gider silindi: $label';
  }

  @override
  String handinReviewShift(String number) {
    return 'Vardiya $number';
  }

  @override
  String handinReviewCards(String number) {
    return '$number numaralı fişte satılan kartlar';
  }

  @override
  String get handinReviewOther => 'Kaldırılan bir cihazın kaydı';

  @override
  String get handinReviewBody => 'Kaldırılan bir cihazdan alındı.';

  @override
  String get handinFactVoided => 'o cihazda iptal edildi';

  @override
  String get handinFactOpen => 'hâlâ açık';

  @override
  String get handinFactChanged => 'o cihazda değiştirildi';

  @override
  String handinGroupText(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Kaldırılan «$device» cihazından $count belge alındı.',
    );
    return '$_temp0';
  }

  @override
  String handinOkAll(String device) {
    return '«$device» için hepsine Tamam';
  }

  @override
  String handinOkAllSnack(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count belge görüldü olarak işaretlendi',
    );
    return '$_temp0';
  }

  @override
  String handinConflictTitle(String label) {
    return '«$label» kaldırılan bir cihazda değiştirildi';
  }

  @override
  String handinConflictText(String fields) {
    return 'Değişiklik uygulanmadı. O cihazdaki değerler: $fields.';
  }

  @override
  String get handinConflictRestore => 'O cihazın değerlerini kullan';

  @override
  String handinFrozenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kart dondurulmuş durumda.',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRisk(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$name» bu $count kartı hâlâ satıyorsa, burada bırakılıp yeniden satılan her kart iki kez satılmış olur. Yalnızca o telefonun bir daha asla satış yapmayacağından emin olduğunuzda bırakın (telefon elinizde ya da her şeyi teslim etti).',
    );
    return '$_temp0';
  }

  @override
  String handinFrozenRetired(String name) {
    return '«$name» her şeyi teslim etti ve bu kartları artık satamaz.';
  }

  @override
  String get handinFrozenKeepHint =>
      'Kimse satamaz. Sonra Kart stoğu ekranından bırakabilirsiniz.';

  @override
  String get handinFrozenReleaseHint =>
      'Yeniden bu cihazın kartları olur ve satılabilir.';

  @override
  String get handinFrozenDecide => 'Karar ver…';

  @override
  String get handinAuditHandedIn => 'Kaldırılan bir cihazdan alındı';

  @override
  String get handinAuditDeviceHandIn =>
      'Kaldırılan bir cihaz gönderilmemiş işlerini teslim etti';

  @override
  String get handinAuditUnsent =>
      'Cihaz, henüz gönderilmemiş işlerle kaldırıldı — cihaz yeniden bağlandığında gelir';

  @override
  String handinAuditDocuments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count belge',
    );
    return '$_temp0';
  }

  @override
  String handinAuditRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt',
    );
    return '$_temp0';
  }

  @override
  String get handinAuditUnfinished =>
      'her şeyi teslim etmeden dükkâna yeniden eklendi';

  @override
  String handinAuditNotPlaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kayıt yerleştirilemedi',
    );
    return '$_temp0';
  }

  @override
  String prodBringBackName(String name) {
    return '«$name» ürününü geri getir';
  }

  @override
  String get auditHubMove => 'Ana cihaz başka bir cihaza taşındı';

  @override
  String get auditHubPromote => 'Bir cihaz ana cihaz oldu';

  @override
  String get auditDeviceReplace => 'Bir cihazın yerine yeni bir telefon geçti';

  @override
  String get auditDeviceField =>
      'Bir cihaz distribütör telefonu yapıldı veya normale döndürüldü';

  @override
  String get fieldOn => 'Distribütör telefonu';

  @override
  String get fieldOff => 'Normal cihaz';

  @override
  String get fieldNoFigures =>
      'Bu bir distribütör telefonu: maliyetler, kâr ve tedarikçiler yalnızca ana cihazdadır.';

  @override
  String get fieldSwitchHint =>
      'Maliyetler, kâr, tedarikçiler, alımlar ve diğer yerlerin stoku ona hiç gitmez.';

  @override
  String get fieldMakeButton => 'Distribütör telefonu yap';

  @override
  String fieldMakeTitle(String name) {
    return '«$name» distribütör telefonu yapılsın mı?';
  }

  @override
  String get fieldMakeText =>
      'Maliyetleri, kârı, tedarikçileri, alımları, diğer yerlerin stokunu ve başkalarının yaptıklarını unutur ve bunları bir daha almaz.\n\nÜzerinde kalanlar: ürünler ve satış fiyatları, müşteriler ve borçları, maliyetleri olmadan fişler, kullanıcı ve yer adları.\n\nBu, bir sonraki bağlantısında, elindeki her şeyi gönderdikten sonra olur.';

  @override
  String get fieldMakeConfirm => 'Distribütör telefonu';

  @override
  String get fieldStopButton => 'Tüm dükkânı yeniden ver';

  @override
  String fieldStopTitle(String name) {
    return '«$name» cihazına tüm dükkân verilsin mi?';
  }

  @override
  String get fieldStopText =>
      'Bir sonraki bağlantısında maliyetleri, kârı, tedarikçileri, alımları ve bütün yerlerin stokunu alır.';

  @override
  String get fieldStopConfirm => 'Hepsini ver';

  @override
  String fieldChanged(String name) {
    return 'Kaydedildi. «$name» bağlandığında uygulanır.';
  }

  @override
  String fieldNoMove(String name) {
    return '«$name» bir distribütör telefonu ve dükkânın tamamını taşımıyor; bu yüzden ana cihaz olamaz. Önce ona tüm dükkânı verin ve eşitlenmesini bekleyin.';
  }

  @override
  String get fieldNoPromote =>
      'Distribütör telefonu ana cihaz olamaz: dükkânın tamamını taşımaz. Ana cihaz kaybolduysa dükkânın başka bir cihazını veya bir yedeği kullanın.';

  @override
  String get fieldNote =>
      'Distribütör telefonu: ürünler ve satış fiyatları, müşteriler ve borçları, maliyetleri olmadan fişler ve yalnızca kendi yerinin stoku vardır. Maliyet, kâr ve tedarikçi yoktur.';

  @override
  String get fieldBackupNote =>
      'Distribütör telefonunun yedeği dükkânı geri getirmeye yetmez: içinde maliyetler, tedarikçiler ve alımlar yoktur. Tam yedek, ana cihazın yedeğidir.';

  @override
  String get vanTitle => 'Araçlar';

  @override
  String get vanNone =>
      'Henüz araç yok. Ayarlardaki Yerler bölümünden ekleyin.';

  @override
  String get vanNoPhone => 'Hiçbir telefon buradan satış yapmıyor';

  @override
  String vanContact(String device, String when) {
    return '$device · son bağlantı $when';
  }

  @override
  String vanContactNever(String device) {
    return '$device · henüz bağlanmadı';
  }

  @override
  String get vanAsOf =>
      'Buradaki her şey son bağlantıdaki hâlidir. Sonraki satışlar, telefon dükkânın Wi-Fi ağına bağlanınca görünür.';

  @override
  String get vanEmpty => 'Araç boş';

  @override
  String vanLoadsWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count yük araçta teslim alınmadı',
      one: '1 yük araçta teslim alınmadı',
    );
    return '$_temp0';
  }

  @override
  String vanBackWaiting(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count kez geri getirilen mal teslim alınmayı bekliyor',
      one: 'Geri getirilen mal teslim alınmayı bekliyor',
    );
    return '$_temp0';
  }

  @override
  String get vanLoad => 'Aracı yükle';

  @override
  String get vanLoadHint =>
      'Listenin neyle başlayacağını seçin ya da ürün arayın veya okutun.';

  @override
  String get vanFillToday => 'Bugünkü satışlar';

  @override
  String get vanFillYesterday => 'Dünkü satışlar';

  @override
  String vanFillDay(String day) {
    return '$day satışları';
  }

  @override
  String get vanFillLast => 'Son yük';

  @override
  String get vanFillNothing => 'Eklenecek bir şey yok.';

  @override
  String vanLineHave(String van, String shop) {
    return 'araçta $van · gönderende $shop';
  }

  @override
  String get vanOpenStock => 'Aracın stoku';

  @override
  String vanFigInvoices(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count fiş',
      one: '1 fiş',
      zero: 'Fiş yok',
    );
    return '$_temp0';
  }

  @override
  String get vanFigSold => 'Satış';

  @override
  String get vanFigReturns => 'Müşteri iadeleri';

  @override
  String get vanFigCash => 'Toplanan nakit';

  @override
  String get vanFigCashToday => 'Bugün toplanan nakit';

  @override
  String get vanFigCashHidden =>
      'Önce nakdi sayın: beklenen tutar vardiya kapandıktan sonra görünür.';

  @override
  String get vanFigLosses => 'Hasarlı ve eksik';

  @override
  String get vanFigNet => 'Kayıplardan sonra araç kârı';

  @override
  String get vanFigNetHint => 'Giderler hariç: onlar tüm dükkâna aittir.';

  @override
  String get vanDayTitle => 'Gün sonu';

  @override
  String get vanDayWaiting =>
      'Önce yükü teslim alın: teslim alınmayan mal aracın stokunda değildir.';

  @override
  String get vanDayGoods => 'Araçta kalanlar';

  @override
  String get vanDayAllBack => 'Dükkâna döner';

  @override
  String get vanDayAllStays => 'Araçta kalır';

  @override
  String get vanDayTo => 'Döneceği yer';

  @override
  String get vanDayHint =>
      'Mallara bakın; hasarlı veya listeden farklı olan her ürüne dokunun.';

  @override
  String get vanDayNothing => 'Araçta mal yok.';

  @override
  String vanDayShould(String qty) {
    return 'olması gereken $qty';
  }

  @override
  String get vanDayUncounted => 'araçta henüz sayılmadı';

  @override
  String vanDayLoaded(String qty) {
    return 'yüklenen $qty';
  }

  @override
  String vanDaySold(String qty) {
    return 'satılan $qty';
  }

  @override
  String vanDayBackQty(String qty) {
    return 'dönen $qty';
  }

  @override
  String vanDayStaysQty(String qty) {
    return 'kalan $qty';
  }

  @override
  String vanDayDamagedQty(String qty) {
    return 'hasarlı $qty';
  }

  @override
  String vanDayMissingQty(String qty) {
    return 'eksik $qty';
  }

  @override
  String vanDayExtraQty(String qty) {
    return 'fazla $qty';
  }

  @override
  String get vanDayBackField => 'Dükkâna dönen';

  @override
  String get vanDayDamagedField => 'Hasarlı';

  @override
  String get vanDayStaysField => 'Araçta kalan';

  @override
  String get vanDayFinish => 'Günü bitir';

  @override
  String get vanDayConfirm => 'Gün bitirilsin mi?';

  @override
  String vanDayConfirmBack(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün dönüyor; dükkân teslim alırken sayar.',
      one: '1 ürün dönüyor; dükkân teslim alırken sayar.',
      zero: 'Dükkâna dönen bir şey yok.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmDamaged(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count üründe hasar var: stoktan düşülür.',
      one: '1 üründe hasar var: stoktan düşülür.',
    );
    return '$_temp0';
  }

  @override
  String vanDayConfirmMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count üründe fark var: adınızla kaydedilir.',
      one: '1 üründe fark var: adınızla kaydedilir.',
    );
    return '$_temp0';
  }

  @override
  String get vanDayDone => 'Aracın günü bitti.';

  @override
  String get vanDayDoneBack =>
      'Mallar dükkâna gönderildi; dükkân teslim alıp sayacak.';

  @override
  String get vanDayToShift => 'Vardiya ve kasa';

  @override
  String vanHomeLoad(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: 'Teslim almanızı bekleyen $count yük var',
      one: 'Teslim almanızı bekleyen bir yük var',
    );
    return '$_temp0';
  }

  @override
  String get auditCodeKeyImport => 'Kart anahtarı bir yedekten alındı';

  @override
  String get auditHubRestore => 'Ana cihazda yedek geri yüklendi';

  @override
  String get auditSyncLateSale => 'Arşivlenmiş bir yıla ait satış geldi';

  @override
  String get archCounterNotice =>
      'Yıllar ana cihazda arşivlenir. Ana cihaz bir yılı arşivlediğinde bu cihaz, her şeyi aldıktan sonra o yılın kendi kopyasını kendiliğinden siler — henüz göndermediği bir satışı asla silmez.';

  @override
  String archBehindTitle(String year) {
    return '$year satışlarını hâlâ tutuyor olabilecek cihazlar';
  }

  @override
  String archBehindLine(String name, String when) {
    return '«$name» en son $when tarihinde eşitlendi.';
  }

  @override
  String archBehindNever(String name) {
    return '«$name» hiç eşitlenmedi.';
  }

  @override
  String archBehindUnsent(String name) {
    return '«$name» cihazının hâlâ göndereceği kayıtları var.';
  }

  @override
  String archBehindHint(String year) {
    return 'Arşivden sonra gelen bir $year satışı normal fiş olarak saklanır, istatistiklerde sayılır ve inceleme listesinde gösterilir. Arşive girmesini istiyorsanız önce bu cihazları bağlayın.';
  }

  @override
  String get archBehindGo => 'Yine de arşivle';

  @override
  String archWaitsCorrection(String count) {
    return 'Bu dönemin şu anda başka bir cihazda düzeltilen fişleri: $count. Düzeltme gelir gelmez arşivlenirler.';
  }

  @override
  String archLateSaleTitle(String year) {
    return '$year satışı arşivden sonra geldi';
  }

  @override
  String archLateSaleText(
    String number,
    String amount,
    String device,
    String year,
  ) {
    return '$number numaralı fiş ($amount) «$device» cihazında $year yılında kesildi; bu yıl zaten arşivlendi. Normal fiş olarak saklandı ve istatistiklerde sayılıyor; hiçbir arşiv dosyasında yok.';
  }

  @override
  String archLateChangeText(String device, String number, String year) {
    return '«$device», $year yılı arşivlendikten sonra $number numaralı fişi değiştirdi. Değişiklik uygulanmadı: arşiv fişi olduğu gibi saklar.';
  }

  @override
  String get archRestoreTitle => 'Ana cihazda geri yükleme';

  @override
  String archRestoreBackupAt(String when) {
    return 'Bu yedek $when tarihli.';
  }

  @override
  String archRestoreWitness(String name, String when) {
    return '«$name» $when tarihinde eşitlendi.';
  }

  @override
  String get archRestoreExplain =>
      'Diğer cihazlardaki her şey geri yüklemeden sonra onlardan geri gelir; yedekten bu yana yalnızca bu cihazda olanlar kaybolur. Bu cihaz ana cihaz olarak kalır. Her cihaz bir kez bağlanana kadar kart satmaz ve dağıtmaz.';

  @override
  String get archRestoreGo => 'Yine de geri yükle';

  @override
  String get archForeignBackup =>
      'Bu yedek başka bir dükkâna ait. Bu dükkânın ana cihazı yalnızca bu dükkânın yedeğini geri yükler. Hiçbir şey değişmedi.';

  @override
  String archCardsWait(String devices) {
    return 'Yedek geri yüklendiğinden beri şu cihazlar bir kez bağlanana kadar bu cihazda kart satılmaz ve dağıtılmaz: $devices. Önce sattıkları kartların geri gelmesi gerekir. Hiç geri gelmeyecek bir cihaz Cihazlar ve eşitleme bölümünden kaldırılabilir.';
  }

  @override
  String archAuditBackupOf(String date) {
    return '$date tarihli yedek';
  }

  @override
  String archAuditAwaited(String count) {
    return 'Karşılaştırılacak cihaz: $count';
  }

  @override
  String archAuditLateYear(String year) {
    return 'Arşivlenmiş yıl $year';
  }

  @override
  String get archAuditNotApplied => 'Değişiklik uygulanmadı';

  @override
  String get reconCheckButton => 'Her şeyi ana cihazla karşılaştır';

  @override
  String get reconCheckHint =>
      'Bu telefondaki her kaydı ana cihazla karşılaştırır ve farklı olanı alır. Bu telefonun henüz göndermediği hiçbir şeye dokunulmaz; bu sırada satışa devam eder.';

  @override
  String get reconCheckNotConnected =>
      'Ana cihaza bağlı değil. “Şimdi eşitle”ye dokunun, sonra tekrar deneyin.';

  @override
  String get reconCheckSame => 'Bu telefondaki her şey ana cihazla aynı.';

  @override
  String reconCheckDone(String count) {
    return 'Karşılaştırıldı. Bu telefonda düzeltilen kayıt: $count';
  }

  @override
  String get handinFactGone => 'bu cihazda daha önce silinmişti';

  @override
  String get handinReviewGoneBody =>
      'Kaldırılan bir cihazdan alındı; o cihaz bunu burada silindikten sonra değiştirmişti. Geri konmadı; o cihazdaki hâli etkinlik günlüğünde saklanıyor.';

  @override
  String get hubmPromoteButton => 'Bu telefonu ana cihaz yap';

  @override
  String get hubmPromoteHint =>
      'Yalnızca ana cihaz kaybolduysa ya da kalıcı olarak bozulduysa. Bu telefon üzerindeki kopyayla devam eder.';

  @override
  String get hubmPromoteTitle => 'Bu telefon ana cihaz yapılsın mı?';

  @override
  String hubmPromoteText(String hub) {
    return '«$hub» artık ana cihaz olmayacak. Diğer cihazlar bu telefona bağlanır: her biri kodunu bir kez tarar. Yalnızca «$hub» üzerinde olup hiç gönderilmeyenler onda kalır ve yeniden açılırsa buraya gelir.';
  }

  @override
  String hubmCopyFrom(String when) {
    return 'Bu telefondaki dükkân kopyası $when tarihli.';
  }

  @override
  String get hubmCopyUnknown =>
      'Bu telefon ana cihazdan hiçbir zaman her şeyi almadı.';

  @override
  String get hubmPromoteWord => 'ANA';

  @override
  String hubmTypeToConfirm(String word) {
    return 'Onaylamak için $word yazın';
  }

  @override
  String get hubmPromoteConfirm => 'Ana cihaz yap';

  @override
  String get hubmPromoted => 'Bu telefon artık ana cihaz.';

  @override
  String get hubmFollowButton => 'Yeni ana cihaza bağlan';

  @override
  String get hubmFollowHint =>
      'Başka bir telefon ana cihaz yapıldıysa: onun Cihazlar ve eşitleme → Cihaz ekle altında gösterdiği kodu tarayın. Bu telefon verilerini ve numarasını korur.';

  @override
  String hubmFollowDone(String name) {
    return 'Bu telefon artık «$name» cihazını izliyor.';
  }

  @override
  String get hubmFollowOtherShop => 'Bu kod başka bir dükkâna ait.';

  @override
  String get hubmFollowTyped =>
      'Kodu kamerayla tarayın: elle yazılan kod hangi cihaz olduğunu söyleyemez.';

  @override
  String get hubmFollowItself => 'Bu, bu telefonun kendi kodu.';

  @override
  String hubmCardsLockedTitle(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '«$name» cihazının $count kartı kilitli',
      one: '«$name» cihazının 1 kartı kilitli',
    );
    return '$_temp0';
  }

  @override
  String hubmCardsLockedText(String name) {
    return 'Eski ana cihazın anahtarıyla şifrelendiler. Anahtarı «$name» cihazının bir yedeğinden getirin ya da kartları silin. O zamana kadar onları kimse satmaz.';
  }

  @override
  String get hubmImportKey => 'Kart anahtarını içe aktar';

  @override
  String hubmImportKeyHint(String name) {
    return '«$name» üzerinde yapılmış bir yedeği seçin ve parolasını yazın. Ondan yalnızca kart anahtarı alınır; başka hiçbir şey değişmez.';
  }

  @override
  String hubmImportKeyRisk(String name) {
    return 'Yalnızca «$name» bir daha hiç satış yapmayacaksa: hâlâ sattığı bir kart o zaman iki kez satılmış olur.';
  }

  @override
  String get hubmImportPick => 'Yedeği seçin';

  @override
  String get hubmImportConfirm => 'İçe aktar';

  @override
  String hubmImportWrongKey(String name) {
    return 'Bu yedek bu kartların anahtarını içermiyor. «$name» üzerinde yapılmış bir yedek seçin.';
  }

  @override
  String get hubmImportNoKey => 'Bu yedekte kart anahtarı yok.';

  @override
  String hubmImportDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kart yeniden satılabilir.',
      one: '1 kart yeniden satılabilir.',
    );
    return '$_temp0';
  }

  @override
  String get hubmImportFailed =>
      'Yedek okunamadı. Dosyayı ve parolayı kontrol edin.';

  @override
  String get hubmWriteOff => 'Kartları sil';

  @override
  String hubmWriteOffTitle(String name) {
    return '«$name» cihazının kartları silinsin mi?';
  }

  @override
  String hubmWriteOffText(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Satılmamış $count kart kalıcı olarak geçersiz sayılır. Bunu yalnızca «$name» cihazının hiç yedeği yoksa yapın.',
      one:
          'Satılmamış 1 kart kalıcı olarak geçersiz sayılır. Bunu yalnızca «$name» cihazının hiç yedeği yoksa yapın.',
    );
    return '$_temp0';
  }

  @override
  String get hubmWriteOffConfirm => 'Sil';

  @override
  String hubmWriteOffDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kart silindi.',
      one: '1 kart silindi.',
    );
    return '$_temp0';
  }

  @override
  String hubmReplacedTitle(String name) {
    return 'Ana cihaz artık «$name»';
  }

  @override
  String hubmReplacedText(String name) {
    return 'Bu telefon artık diğer cihazlara hizmet vermiyor ve kart satmıyor. Onu dükkânın bir cihazı yapın: üzerinde olup «$name» cihazında olmayan her şey oraya gider, kartları da onunla.';
  }

  @override
  String get hubmDemoteButton => 'Bu telefonu dükkânın bir cihazı yap';

  @override
  String hubmDemoted(String name) {
    return 'Bu telefon artık dükkânın bir cihazı. Her şeyi «$name» ile karşılaştırıyor.';
  }

  @override
  String hubmHandOverWaiting(String name) {
    return 'Bu telefonun kartları, bağlandığında «$name» cihazına geçer.';
  }

  @override
  String get hubmMoveButton => 'Ana cihazı buraya taşı';

  @override
  String hubmMoveTitle(String name) {
    return '«$name» ana cihaz yapılsın mı?';
  }

  @override
  String hubmMoveText(String name) {
    return 'İki telefon da açık kalır. «$name» her şeyi, kartları ve cihaz listesini alır ve ana cihaz olur; bu telefon dükkânın bir cihazı olur. Şu anda bağlı olan cihazlar kendiliğinden izler; diğerleri yeni kodu bir kez tarar.';
  }

  @override
  String get hubmMoveConfirm => 'Taşı';

  @override
  String hubmMoveNotConnected(String name) {
    return '«$name» şu anda bağlı olmalı.';
  }

  @override
  String hubmMoving(String name) {
    return 'Ana cihaz «$name» cihazına taşınıyor… Bu sırada burada kart satılmaz.';
  }

  @override
  String get hubmMoveCancel => 'Taşımayı iptal et';

  @override
  String get hubmMoveCancelled =>
      'Taşıma iptal edildi. Bu telefon hâlâ ana cihaz.';

  @override
  String hubmCardsWait(String name) {
    return 'Bu telefonda şu anda kart satılmaz: kartları «$name» cihazına gidiyor.';
  }

  @override
  String get hubmReplaceButton => 'Yeni bir telefonla değiştir';

  @override
  String hubmReplaceTitle(String name) {
    return '«$name» yeni bir telefonla değiştirilsin mi?';
  }

  @override
  String hubmReplaceText(String name) {
    return 'Yeni telefon «$name» cihazının adını ve numara önekini alır; belge numaraları «$name» cihazının son numarasının 1.000 üstünden devam eder. «$name» kaldırılır: yeniden açılırsa hiç göndermediklerini yine teslim eder.';
  }

  @override
  String get hubmReplaceConfirm => 'Kodu göster';

  @override
  String hubmReplacing(String name) {
    return 'Yeni telefon «$name» cihazının yerine geçer. Bu kodu onda tarayın.';
  }

  @override
  String hubmAuditStep(String step) {
    return 'Adım: $step';
  }

  @override
  String get hubmStepStarted => 'taşıma başladı';

  @override
  String get hubmStepCancelled => 'taşıma iptal edildi';

  @override
  String get hubmStepTookOver => 'devraldı';

  @override
  String get hubmStepDemoted => 'dükkânın bir cihazı oldu';

  @override
  String get hubmStepFollow => 'yeni ana cihazı izliyor';

  @override
  String hubmAuditCopyAt(String when) {
    return 'Dükkân kopyasının tarihi: $when';
  }

  @override
  String hubmAuditCards(String count) {
    return 'Kartlar: $count';
  }

  @override
  String get auditCodeWriteOff => 'Eski bir ana cihazın kartları silindi';

  @override
  String get hubmFollowUnknownTitle => 'Bu telefon o cihazı tanımıyor';

  @override
  String hubmFollowUnknownText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Bu telefonun son eşitlemesinden sonra dükkâna eklendi; bu yüzden bu telefon ona kendiliğinden bağlanamaz. Aşağıdaki «Dükkândan ayrıl»a dokunun, sonra bu kodla dükkâna yeniden katılın. Bu telefonun $count kaydı hiç gönderilmedi: dükkâna ulaşmayacak. Telefonun katılırken aldığı yedekte kalır.',
      one: 'Bu telefonun son eşitlemesinden sonra dükkâna eklendi; bu yüzden bu telefon ona kendiliğinden bağlanamaz. Aşağıdaki «Dükkândan ayrıl»a dokunun, sonra bu kodla dükkâna yeniden katılın. Bu telefonun 1 kaydı hiç gönderilmedi: dükkâna ulaşmayacak. Telefonun katılırken aldığı yedekte kalır.',
      zero: 'Bu telefonun son eşitlemesinden sonra dükkâna eklendi; bu yüzden bu telefon ona kendiliğinden bağlanamaz. Aşağıdaki «Dükkândan ayrıl»a dokunun, sonra bu kodla dükkâna yeniden katılın. Bu telefon her şeyi gönderdi: hiçbir şey kaybolmaz.',
    );
    return '$_temp0';
  }

  @override
  String get hubmFollowTaken =>
      'Ana cihazda bu telefonun numarasıyla başka bir telefon var. Dükkândan ayrılın, sonra onun koduyla yeniden katılın.';

  @override
  String get hubmFollowRemoved =>
      'Bu telefon ana cihazda dükkândan kaldırıldı.';

  @override
  String get custUndoAfterHandOver =>
      'Önceki ana cihaz yeniden bağlandığında burada geri alınabilir.';

  @override
  String get invoiceItemsLayoutLabel => 'Ürünlerin görünümü';

  @override
  String get invoiceItemsLayoutList => 'Liste';

  @override
  String get invoiceItemsLayoutTable => 'Tablo';

  @override
  String get invoiceTableItem => 'Ürün';

  @override
  String get invoiceTableQty => 'Miktar';

  @override
  String get invoiceTablePrice => 'Fiyat';

  @override
  String get invoiceTableTotal => 'Tutar';

  @override
  String get invoiceItemsLayoutA4Hint =>
      'Fiş yazıcısı içindir. A4 olarak çıkan fişler her zaman tablodur.';

  @override
  String get invoiceTableRefund => 'İade tutarı';

  @override
  String get hubrBannerTitle => 'Bu telefonun yerine başka bir ana cihaz geçti';

  @override
  String hubrBannerWaiting(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ana cihaz artık «$device». Bu telefonun $count kaydı ona teslim edilmeyi bekliyor — bu telefonu dükkânın Wi-Fi ağında tutun.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerFinish(String device) {
    return 'Ana cihaz artık «$device». Bu telefon kalanları ona ulaşır ulaşmaz teslim eder.';
  }

  @override
  String hubrBannerDone(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Her şey «$device» cihazına teslim edildi: $count kayıt. Bu telefon emekliye ayrıldı.',
    );
    return '$_temp0';
  }

  @override
  String hubrBannerDoneNone(String device) {
    return '«$device» bu telefondaki her şeye zaten sahipti. Bu telefon emekliye ayrıldı.';
  }

  @override
  String hubrBannerStranded(int count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '«$device» bu telefonu emekliye ayırdı, ancak $count kayıt oraya yerleştirilemedi ve hâlâ yalnızca burada. Hiçbir şey silinmedi — bu telefonun yedeğini alın ve dükkân sahibine haber verin.',
    );
    return '$_temp0';
  }

  @override
  String get hubrRefusal =>
      'Bu telefonun yerine başka bir ana cihaz geçti; yeni iş almıyor. Görüntüleme, yazdırma ve paylaşma çalışmaya devam eder. Yeniden kullanmak için dükkâna yeni bir cihaz olarak katılın.';

  @override
  String get hubrWaitingTitle => 'Ana cihaz artık başka bir cihaz';

  @override
  String get hubrWaitingText =>
      'Bu telefon yeni iş almıyor. Göndermediklerini yeni ana cihaza ulaşır ulaşmaz teslim eder — onu dükkânın Wi-Fi ağında tutun.';

  @override
  String hubrHandInText(String device) {
    return 'Bu telefon yeni iş almıyor. Üzerinde olup «$device» cihazında olmayan her şey oraya bir kez teslim edilir; ardından bu telefon emekliye ayrılır.';
  }

  @override
  String get hubrHandInButton => 'Şimdi teslim et';

  @override
  String get hubrDeviceWaiting =>
      'Ana cihazlığı devredildi — bağlandığında göndermediklerini teslim eder.';

  @override
  String hubrDeviceComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ana cihazlığı devredildi — teslim ediyor: şimdiye kadar $count belge geldi.',
    );
    return '$_temp0';
  }

  @override
  String hubrDeviceDone(String when) {
    return 'Ana cihazlığı devredildi — her şeyi teslim etti ve $when tarihinde emekliye ayrıldı.';
  }

  @override
  String hubrDeleteKeptTitle(String invoice) {
    return '$invoice numaralı fiş korundu';
  }

  @override
  String hubrDeleteKeptText(String invoice, String device) {
    return '$invoice numaralı fiş, «$device» uzaktayken orada silindi; burada korunuyor.';
  }

  @override
  String hubrDeleteKeptReturns(String returns) {
    return 'Oradaki iadeleri dükkâna ulaşmadı: $returns — parayı kontrol edin.';
  }

  @override
  String hubrDeleteKeptReturn(String number, String amount) {
    return '$number numaralı iade, $amount geri ödendi';
  }

  @override
  String get hubrDeleteIt => 'Sil';

  @override
  String get hubrDeleteKeptConfirm =>
      'Kalemleri ve bu telefondaki iadeleriyle birlikte her cihazdan silinir. Hesap kayıtları kalır, yalnızca bağlantı kalkar.';

  @override
  String get hubrAuditDeleteKept => 'Başka bir cihazda silinen fiş korundu';

  @override
  String get prmPermSellPartial => 'Kısmi ödemeli satış';

  @override
  String get prmPermViewDebts => 'Veresiyeyi açma';

  @override
  String get prmPermViewCustomers => 'Müşterileri açma';

  @override
  String get prmPermAddCustomers => 'Müşteri ekleme';

  @override
  String get prmPermAddProducts => 'Ürün ekleme';

  @override
  String get prmPermEditPrices => 'Ürün fiyatlarını değiştirme';

  @override
  String get prmPermManageExpenses => 'Giderleri düzenleme ve silme';

  @override
  String get prmPermManageDevices => 'Cihazlar ve eşitleme';

  @override
  String get prmPermCloseShift => 'Kendi vardiyasını kapatma ve nakit sayma';

  @override
  String get prmGroupSelling => 'Satış';

  @override
  String get prmGroupInvoices => 'Fişler, iadeler ve iptaller';

  @override
  String get prmGroupDebts => 'Veresiye ve ödemeler';

  @override
  String get prmGroupCustomers => 'Müşteriler';

  @override
  String get prmGroupProducts => 'Ürünler ve fiyatlar';

  @override
  String get prmGroupCards => 'Kart kodları';

  @override
  String get prmGroupExpenses => 'Giderler';

  @override
  String get prmGroupShifts => 'Vardiyalar ve kasa';

  @override
  String get prmGroupReports => 'İstatistikler ve kâr';

  @override
  String get prmGroupAdmin => 'Ayarlar, kullanıcılar, yedekleme ve cihazlar';

  @override
  String get prmScopeTitle => 'Listelerde neleri görür';

  @override
  String get prmScopeHint =>
      'Her liste için: tüm dükkân, yalnızca çalıştığı cihaz veya yalnızca kendi kaydettikleri.';

  @override
  String get prmScopeInvoices => 'Fişler';

  @override
  String get prmScopeReturns => 'İadeler';

  @override
  String get prmScopePayments => 'Veresiye ödemeleri';

  @override
  String get prmScopeShifts => 'Vardiyalar';

  @override
  String get prmScopeExpenses => 'Giderler';

  @override
  String get prmScopeAll => 'Tüm dükkân';

  @override
  String get prmScopeDevice => 'Yalnızca bu cihaz';

  @override
  String get prmScopeOwn => 'Yalnızca kendi kayıtları';

  @override
  String get prmScopeNoteOwn =>
      'Yalnızca kendi kaydettiklerinizi görüyorsunuz.';

  @override
  String get prmScopeNoteDevice =>
      'Yalnızca bu cihazda kaydedilenleri görüyorsunuz.';

  @override
  String get prmAppLockTitle => 'Uygulamayı açmak için PIN\'i girin';

  @override
  String get prmAskPinOnOpenTitle => 'Uygulama açılırken PIN iste';

  @override
  String get prmAskPinOnOpenSubtitle =>
      'Yalnızca bu cihazda. Kapalıyken uygulama doğrudan açılır, PIN yalnızca korunan bölümlerde sorulur.';

  @override
  String get prmCountersCatalogTitle =>
      'Diğer cihazlar ürün ekleyebilir ve fiyat değiştirebilir';

  @override
  String get prmCountersCatalogSubtitle =>
      'Kapalıyken ürünler ve fiyatları yalnızca ana cihazdan değiştirilir. Diğer cihazlar her şeyi satmaya devam eder.';

  @override
  String get prmCountersCatalogUsers =>
      'Bu dükkânda kullanıcılar var: her kullanıcının rolü belirler (\"Ürün ekleme\", \"Ürün fiyatlarını değiştirme\").';

  @override
  String get prmCountersCatalogOff =>
      'Bu cihazda ürün ekleme ve fiyat değiştirme kapalı. Ana cihazdan açılır: Ayarlar → Dükkânın diğer cihazları.';

  @override
  String get prmOpenCounterNote =>
      'Bu dükkânda kullanıcı yok: bu cihaz PIN sormadan satış yapar, ödeme alır, iade ve gider kaydeder. Ayarlar, yedekleme ve cihazlar dükkânın PIN\'ini ister.';

  @override
  String get sfxChipConnecting => 'Bağlanılıyor…';

  @override
  String get sfxLeftTitle => 'Bu telefon dükkândan ayrıldı';

  @override
  String get sfxLeftText =>
      'Dükkânın kullanıcıları ve sahibin PIN\'i hâlâ bu telefonda: kimin satış yaptığını sormaya devam eder ve korumalı yerlerde o PIN\'i ister.';

  @override
  String get sfxLeftResetHint =>
      '“Kullanıcıları ve PIN\'i sıfırla” bu telefonun temiz bir başlangıç yapmasını sağlar: önce tam bir yedek alınır, sonra kullanıcılar ve PIN kaldırılır. Satışlar ve diğer tüm veriler kalır.';

  @override
  String get sfxLeftNeedsPin =>
      'Bunun için dükkân sahibinin PIN\'i gerekir. PIN olmadan hiçbir şey değişmez: dükkân sahibi bunu bu telefonda yapabilir. Telefonu bambaşka bir iş için kullanmak isterseniz Android ayarlarından Souqi\'nin verilerini silin (Uygulamalar → Souqi → Depolama).';

  @override
  String get sfxResetAction => 'Kullanıcıları ve PIN\'i sıfırla';

  @override
  String get sfxLeftLater => 'Şimdi değil';

  @override
  String get sfxLeftHide => 'Gizle';

  @override
  String get sfxLeftHidden =>
      'Buradan gizlendi. Ayarlar → Cihazlar ve eşitleme altında durmaya devam eder.';

  @override
  String get sfxResetConfirmTitle => 'Kullanıcılar ve PIN sıfırlansın mı?';

  @override
  String get sfxResetConfirmText =>
      'Önce bu telefonun tam bir yedeği alınır ve Download/Souqi/Backups klasörüne kaydedilir. Sonra sahip dışındaki bütün kullanıcılar kaldırılır, PIN ve kurtarma kodu silinir. Satışlar, müşteriler ve diğer her şey kalır.';

  @override
  String get sfxResetPinReason =>
      'Kullanıcıları ve PIN\'i sıfırlamak için dükkân sahibinin PIN\'ini girin.';

  @override
  String get sfxResetBackupSavedText =>
      'Bu telefondaki her şey Download/Souqi/Backups klasöründeki bu dosyada. Parolasını saklayın. “Şimdi sıfırla” kullanıcıları ve PIN\'i kaldırır; vazgeçerseniz hiçbir şey değişmez.';

  @override
  String get sfxResetNow => 'Şimdi sıfırla';

  @override
  String get sfxResetNothingTitle => 'Hiçbir şey değişmedi';

  @override
  String get sfxResetBackupFailed =>
      'Yedek alınamadı; bu yüzden kullanıcılar ve PIN sıfırlanmadı.';

  @override
  String get sfxResetDone =>
      'Kullanıcılar ve PIN sıfırlandı. Bu telefon kimin satış yaptığını sormaz ve PIN\'i yoktur.';

  @override
  String get sfxAuditUsersPinReset => 'Kullanıcılar ve PIN sıfırlandı';

  @override
  String sfxAuditUsersRemoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kullanıcı kaldırıldı',
      zero: 'Kullanıcı kaldırılmadı',
    );
    return '$_temp0';
  }

  @override
  String get sfxAuditPinCleared => 'PIN silindi';

  @override
  String get grdDamagedTitle => 'Dükkânın veri dosyası bozuk';

  @override
  String get grdDamagedBody =>
      'Souqi bu telefondaki veri dosyasını kontrol etti ve bozuk buldu; bu yüzden açmadı. Hiçbir şey silinmedi: bozuk dosya olduğu gibi kenara alındı.';

  @override
  String grdDamagedKept(String name) {
    return 'Bu telefonda «$name» adıyla saklanıyor. Souqi onu asla silmez; yalnızca uygulama veya verileri kaldırılırsa gider.';
  }

  @override
  String grdDamagedReason(String reason) {
    return 'Geliştirici için: $reason';
  }

  @override
  String get grdDamagedRestore => 'Yedeği geri yükle';

  @override
  String get grdDamagedRestoreHint =>
      'Bir Souqi yedek dosyası (.souqi) seçin. Dükkân, o yedek alındığı andaki hâline döner. Bu telefonun lisansı kalır.';

  @override
  String grdDamagedLatestWhere(String where) {
    return 'Bu yedek şurada: $where';
  }

  @override
  String get grdDamagedRetryHint =>
      '«Tekrar dene» dosyayı bir kez daha kontrol eder.';

  @override
  String get grdDamagedStill => 'Dosya hâlâ bozuk.';

  @override
  String get grdDamagedStartEmpty => 'Boş bir dükkânla başla';

  @override
  String get grdStartEmptyTitle => 'Boş bir dükkânla başlansın mı?';

  @override
  String get grdStartEmptyText =>
      'Souqi yeni bir telefondaki gibi açılır: ürün, müşteri, fiş ve veresiye olmadan. Bozuk dosya kenarda saklı kalır, ama uygulama onu bir daha okuyamaz. Yedeğiniz varsa bunun yerine onu geri yükleyin.';

  @override
  String get grdStartEmptyCheck => 'Anladım: dükkân boş başlayacak';

  @override
  String get grdStartEmptyConfirm => 'Boş başla';

  @override
  String get grdDamagedCounterNote =>
      'Bu telefon bir dükkânın cihazlarından biriydi. Sattığı ve henüz ana cihaza göndermediği şeyler yalnızca bozuk dosyada. Boş başlayın ve dükkâna yeniden katılın (Ayarlar → Cihazlar ve eşitleme → Bir dükkâna katıl) — ya da bu telefonda alınmış bir yedeği geri yükleyin: o zaman, o yedeğe kadarki verileriyle tek başına çalışır.';

  @override
  String get grdDamagedMainNote =>
      'Bu telefon dükkânın ana cihazıydı. En güvenlisi: diğer cihazlardan birinde Ayarlar → Cihazlar ve eşitleme\'yi açıp «Bu telefonu ana cihaz yap»ı seçin, sonra burada boş başlayıp dükkâna yeniden katılın. Bunun yerine burada bir yedeği geri yüklerseniz bu telefon tek başına çalışır ve diğer cihazların ona yeniden katılması gerekir.';

  @override
  String get grdLostTitle => 'Dükkânın veri dosyası yok';

  @override
  String get grdLostBody =>
      'Bu telefonda dükkânın verilerini tutan dosya artık yerinde değil — Android, bozuk bulduğu veri dosyasını kaldırır. Veriler yalnızca bir yedekten geri gelir.';

  @override
  String get sfxLeftKeep => 'Kullanıcılar ve PIN kalsın';

  @override
  String get sfxLeftKept =>
      'Hiçbir şey değişmedi. Bu uyarı bir daha gösterilmeyecek.';

  @override
  String get sfxResetBackUpAndReset => 'Yedekle ve sıfırla';

  @override
  String lstUserRemoved(String name) {
    return '$name (kaldırıldı)';
  }

  @override
  String lstVoidedBy(String name) {
    return 'İptal eden: $name';
  }

  @override
  String get lstFilterDeviceTip => 'Cihaza göre filtrele';

  @override
  String get lstFilterUserTip => 'Kullanıcıya göre filtrele';

  @override
  String get lstFactDevice => 'Cihaz';

  @override
  String get lstFactUser => 'Kaydeden';

  @override
  String get lstRefusedInvoiceOwn =>
      'Bu fişi başka bir kullanıcı kaydetti. Yalnızca kendi kaydettiğiniz fişleri açabilirsiniz.';

  @override
  String get lstRefusedInvoiceDevice =>
      'Bu fiş başka bir cihazda kaydedildi. Bu cihazda yalnızca bu cihazın fişlerini açabilirsiniz.';

  @override
  String get lstRefusedReturnOwn =>
      'Bu iadeyi başka bir kullanıcı kaydetti. Yalnızca kendi kaydettiğiniz iadeleri açabilirsiniz.';

  @override
  String get lstRefusedReturnDevice =>
      'Bu iade başka bir cihazda kaydedildi. Bu cihazda yalnızca bu cihazın iadelerini açabilirsiniz.';

  @override
  String get lstRefusedReceiptOwn =>
      'Bu ödemeyi başka bir kullanıcı kaydetti. Yalnızca kendi kaydettiğiniz ödemeleri açabilirsiniz.';

  @override
  String get lstRefusedReceiptDevice =>
      'Bu ödeme başka bir cihazda kaydedildi. Bu cihazda yalnızca bu cihazın ödemelerini açabilirsiniz.';

  @override
  String get lstLedgerBalanceNote =>
      'Bakiye, müşterinin dükkândaki tam bakiyesidir. Liste, kayıtlarının yalnızca bir kısmını gösterir.';

  @override
  String get lstDeleteNeedsNoFilter =>
      'Dönem silmek için tüm cihazları ve tüm kullanıcıları seçin';

  @override
  String shxOtherOpen(String count) {
    return 'Diğer açık vardiyalar: $count';
  }

  @override
  String shxOtherOpenMore(String count) {
    return 'Diğerleri: $count';
  }

  @override
  String get shxNotYours =>
      'Bu vardiya, görebileceğiniz vardiyalar arasında değil.';

  @override
  String get shxZTitle => 'Z raporu';

  @override
  String get shxZClosedShifts => 'Kapalı vardiyalar';

  @override
  String get shxZOpenShifts => 'Hâlâ açık';

  @override
  String get shxZOpenNote =>
      'Açık vardiyalar listelenir, ancak toplamlara dahil değildir.';

  @override
  String get shxZByOpening => 'Vardiya, açıldığı güne sayılır.';

  @override
  String get shxZByDevice => 'Cihaza göre';

  @override
  String get shxZDevice => 'Cihaz';

  @override
  String get shxZShopTotal => 'Dükkân toplamı';

  @override
  String get shxZShiftList => 'Bu rapordaki vardiyalar';

  @override
  String shxZNotListed(String count) {
    return 'Burada listelenmeyen vardiyalar: $count';
  }

  @override
  String get shxZEmpty => 'Bu dönemde vardiya yok';

  @override
  String get sfxLeftTextPin =>
      'Dükkân sahibinin PIN\'i hâlâ bu telefonda: korumalı yerlerde o PIN\'i ister.';

  @override
  String get sfxLeftTextQuiet =>
      'Dükkânın kullanıcıları ve sahibin PIN\'i hâlâ bu telefonda. Kimin satış yaptığını sormaz, ama korumalı yerlerde o PIN\'i ister.';

  @override
  String get sfxLeftTextUsers =>
      'Dükkânın kullanıcıları hâlâ bu telefonda: kimin satış yaptığını sormaya devam eder.';

  @override
  String get sfxLeftTextUsersQuiet =>
      'Dükkânın kullanıcıları hâlâ bu telefonda. Kimin satış yaptığını sormaz.';

  @override
  String get sfxLeftResetHintPin =>
      '“Dükkânın PIN\'ini kaldır” bu telefonun temiz bir başlangıç yapmasını sağlar: önce tam bir yedek alınır, sonra PIN ve kurtarma kodu kaldırılır. Satışlar ve diğer tüm veriler kalır.';

  @override
  String get sfxResetActionPin => 'Dükkânın PIN\'ini kaldır';

  @override
  String get sfxLeftKeepPin => 'PIN kalsın';

  @override
  String get sfxResetConfirmTitlePin => 'Dükkânın PIN\'i kaldırılsın mı?';

  @override
  String get sfxResetConfirmTextPin =>
      'Önce bu telefonun tam bir yedeği alınır ve Download/Souqi/Backups klasörüne kaydedilir. Sonra PIN ve kurtarma kodu silinir. Satışlar, müşteriler ve diğer her şey kalır.';

  @override
  String get sfxResetBackUpAndRemove => 'Yedekle ve kaldır';

  @override
  String get sfxResetPinReasonPin =>
      'Bu telefondan kaldırmak için dükkân sahibinin PIN\'ini girin.';

  @override
  String get sfxResetBackupSavedTextPin =>
      'Bu telefondaki her şey Download/Souqi/Backups klasöründeki bu dosyada. Parolasını saklayın. “Şimdi kaldır” PIN\'i kaldırır; vazgeçerseniz hiçbir şey değişmez.';

  @override
  String get sfxResetNowPin => 'Şimdi kaldır';

  @override
  String get sfxResetBackupFailedPin =>
      'Yedek alınamadı; bu yüzden PIN kaldırılmadı.';

  @override
  String get sfxResetDonePin =>
      'PIN kaldırıldı. Bu telefonun artık PIN\'i yok.';

  @override
  String get fixAuditOverpaid => 'Borçtan fazla ödeme';

  @override
  String fixOverpaidTitle(String customer) {
    return '«$customer» borcundan fazla ödedi';
  }

  @override
  String fixOverpaidText(String paid, String extra) {
    return 'İki cihaz birbirinden habersiz ödeme aldı. Son ödeme $paid; bunun $extra kadarı müşterinin borcundan fazla ve şimdi müşterinin alacağı.';
  }

  @override
  String fixOverpaidRefund(String amount) {
    return '$amount iade et';
  }

  @override
  String get fixOverpaidKeep => 'Alacak olarak bırak';

  @override
  String get fixOverpaidNote => 'Fazla ödeme iade edildi';

  @override
  String fixOverpaidRefunded(String amount) {
    return 'Müşteriye $amount geri verin. Hesap düzeltildi.';
  }

  @override
  String fixPaymentReversedOn(String device) {
    return 'Bu ödeme «$device» cihazında zaten iptal edildi.';
  }

  @override
  String fixEntryReversedOn(String device) {
    return 'Bu kayıt «$device» cihazında zaten iptal edildi.';
  }

  @override
  String get fixPayOverTitle => 'Müşterinin borcundan fazla';

  @override
  String fixPayOwesOnly(String amount) {
    return 'Müşterinin borcu yalnızca $amount.';
  }

  @override
  String get fixPayOwesNothing => 'Müşterinin borcu yok.';

  @override
  String fixPayHasCredit(String amount) {
    return 'Müşterinin borcu yok, $amount alacağı var.';
  }

  @override
  String fixPayExtraCredit(String paid, String extra) {
    return 'Bu ödeme $paid. Fazla olan $extra müşterinin alacağı olur.';
  }

  @override
  String get fixPaySaveCredit => 'Alacakla kaydet';

  @override
  String get fixInvoicePaid => 'Tamamı ödendi';

  @override
  String fixInvoiceRemaining(String left, String total) {
    return 'Kalan $left / $total';
  }

  @override
  String fixInvoiceUnpaid(String left) {
    return 'Henüz ödenmedi: $left';
  }

  @override
  String get fixPayChecking => 'Bakiye denetleniyor…';

  @override
  String get fixAskWhoTitle => 'Satışı kimin yaptığını her seferinde sor';

  @override
  String get fixAskWhoSubtitle =>
      'Yalnızca bu cihazda. Kapalıyken giriş yapan kişi vardiyasını kapatana ya da «Kullanıcı değiştir»e dokunana kadar oturumda kalır. Korunan yerler PIN\'i yeniden sorar.';

  @override
  String get fixOwnPinTitle => 'PIN\'iniz yeniden';

  @override
  String get fixOwnPinText =>
      'Bir süre önce giriş yaptınız. Uygulamanın bu bölümü PIN\'inizi yeniden ister.';

  @override
  String get fixZPerDevice => 'Cihaz başına Z raporu';

  @override
  String get fixZWholeShop => 'Tüm dükkân için Z raporu';

  @override
  String get fixProductEnable => 'Yeniden etkinleştir';

  @override
  String fixProductEnabled(String name) {
    return '«$name» yeniden satışta.';
  }

  @override
  String get fixProductOffNote => 'Bu ürün kapalı: satışta görünmez.';

  @override
  String fixBarcodeOfInactive(String name) {
    return 'Bu barkod silinmiş veya kapatılmış «$name» ürününe ait.';
  }

  @override
  String fixProductRestore(String name) {
    return '«$name» ürününü geri getir';
  }

  @override
  String get fixPermCorrectOthers =>
      'Diğer kullanıcıların satışlarını iade/iptal etme';

  @override
  String get fixOthersHint =>
      'Başka bir kullanıcının satışını iade veya iptal etmek için fiş numarasını arayın.';

  @override
  String get fixPaymentsTitle => 'Ödemeler';

  @override
  String get fixPaymentsTotal => 'Tahsil edilen';

  @override
  String fixPaymentsCount(int count, String shown) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$shown ödeme',
      one: '1 ödeme',
      zero: 'Ödeme yok',
    );
    return '$_temp0';
  }

  @override
  String get fixPaymentsEmpty => 'Bu dönemde ödeme yok.';

  @override
  String get stkAuditWriteOff => 'Mal fire olarak düşüldü';

  @override
  String get stkAuditWriteOffCancel => 'Fire kaydı iptal edildi';

  @override
  String get stkAuditSettings => 'Stok ayarları değişti';

  @override
  String get stkAuditRestZero => 'Sayılmayanlar 0 yapıldı';

  @override
  String get stkAuditBelowZero => 'Stoktan fazla satış, yönetici onayıyla';

  @override
  String get stkAuditOversold => 'Stoktan fazla satıldı';

  @override
  String get stkAuditCountAgain => 'Bir ürün yeniden sayılmalı';

  @override
  String stkReviewOversoldTitle(String name) {
    return '«$name»: olandan fazla satıldı';
  }

  @override
  String stkReviewOversoldText(String qty) {
    return 'Olandan $qty fazla satıldı. Satışlar olduğu gibi kalır. Ürünü rafta sayın.';
  }

  @override
  String stkReviewCountAgainTitle(String name) {
    return '«$name» ürününü yeniden sayın';
  }

  @override
  String stkReviewCountAgainText(String old, String unit) {
    return 'Başka bir cihaz onu «$old» biriminde kaydetti; birimi artık «$unit». Sayana kadar miktar yanlış olabilir.';
  }

  @override
  String stkHandInCount(String name, String qty) {
    return '«$name» sayımı: $qty';
  }

  @override
  String stkHandInWriteOff(String name, String qty) {
    return '«$name» firesi: $qty';
  }

  @override
  String stkHandInOther(String name) {
    return '«$name» stok hareketi';
  }

  @override
  String get stkReasonDamaged => 'Hasarlı';

  @override
  String get stkReasonExpired => 'Süresi geçmiş';

  @override
  String get stkReasonOwnUse => 'Kendi kullanım';

  @override
  String get stkReasonTheft => 'Hırsızlık';

  @override
  String get stkReasonOther => 'Diğer';

  @override
  String get stkFactOn => 'Stok açıldı';

  @override
  String get stkFactOff => 'Stok kapatıldı';

  @override
  String get stkBelowWarn => 'Uyar';

  @override
  String get stkBelowForbid => 'Yasakla';

  @override
  String get stkBelowOff => 'Uyarma';

  @override
  String stkFactBelow(String mode) {
    return 'Stoktan fazla satış: $mode';
  }

  @override
  String get stkFactCountersOn => 'Diğer cihazlar stok sayar';

  @override
  String get stkFactCountersOff => 'Diğer cihazlar stok saymaz';

  @override
  String get licenseFeatureInventory => 'Stok';

  @override
  String get licenseFeaturePurchases => 'Tedarikçiler ve alışlar';

  @override
  String get licenseFeatureMultiLocation => 'Birden fazla depo';

  @override
  String get stkPermView => 'Stok listesini ve ürün geçmişini açma';

  @override
  String get stkPermCount => 'Açılış stokunu sayma';

  @override
  String get stkPermAdjust => 'Tek ürün sayma, fire yazma, alt sınır belirleme';

  @override
  String get stkPermSellBelow => 'Yasak olduğu yerde stoktan fazla satma';

  @override
  String get stkTitle => 'Stok';

  @override
  String get stkSettingsUse => 'Stok takibi';

  @override
  String get stkSettingsUseHint =>
      'Her üründen kaç tane kaldığı. Her ürün “henüz sayılmadı” olarak başlar; siz sayana kadar satışta hiçbir şey değişmez.';

  @override
  String get stkSwitchOffTitle => 'Stok takibi kapatılsın mı?';

  @override
  String get stkSwitchOffText =>
      'Sayılar gizlenir, hiçbir şey silinmez. Daha sonra yeniden açarsanız her şeyin yeniden sayılması gerekir, çünkü bu aradaki satışlar düşülmez.';

  @override
  String get stkSwitchOff => 'Kapat';

  @override
  String get stkSettingsBelowZero => 'Stoktan fazla satış';

  @override
  String get stkForbidOffline =>
      'Her cihaz kendi bildiği sayılara bakar: bağlantı yokken iki cihaz son parçayı ayrı ayrı satabilir. İki satış da geçerli kalır ve ana cihaz size bildirir.';

  @override
  String get stkSettingsCounters => 'Diğer cihazlar stok sayabilir';

  @override
  String get stkSettingsCountersHint =>
      'Kullanıcısı olmayan dükkân için. Kullanıcı varsa roller belirler.';

  @override
  String get stkCountersOff =>
      'Bu cihazda stok sayımı kapalı. Ana cihazdan açılır: Ayarlar → Stok.';

  @override
  String get stkRestZero => 'Sayılmayan her şey 0';

  @override
  String get stkRestZeroHint =>
      'Rafları boş yeni bir dükkân için ya da ilk sayımın sonunda.';

  @override
  String stkRestZeroText(String count) {
    return 'Henüz sayılmayan ürün: $count. Sayıları 0 olur. Saydıklarınız olduğu gibi kalır.';
  }

  @override
  String get stkRestZeroNone => 'Bütün ürünler sayılmış.';

  @override
  String stkRestZeroDone(String count) {
    return '0 olarak kaydedilen ürün: $count';
  }

  @override
  String get stkSetZero => '0 yap';

  @override
  String get stkAskRolesTitle => 'Yöneticilere stok izinleri verilsin mi?';

  @override
  String get stkAskRolesText =>
      'Mevcut roller kendiliğinden yeni izin almaz. Yöneticiler böylece stoku görebilir, sayabilir, zayiat düşebilir ve stoktan fazla satabilir.';

  @override
  String get stkAskRolesCosts => 'Maliyetleri ve stok değerini de görsün';

  @override
  String get stkAskRolesYes => 'Ver';

  @override
  String get stkAskRolesNo => 'Hayır';

  @override
  String stkProgress(String counted, String total) {
    return '$total üründen $counted sayıldı';
  }

  @override
  String stkFilterLow(String count) {
    return 'Azalan ($count)';
  }

  @override
  String stkFilterNotCounted(String count) {
    return 'Sayılmadı ($count)';
  }

  @override
  String stkFilterBelow(String count) {
    return 'Sıfırın altında ($count)';
  }

  @override
  String get stkNotCounted => 'Henüz sayılmadı';

  @override
  String stkMinimumIs(String qty) {
    return 'En az $qty';
  }

  @override
  String get stkListEmpty => 'Burada ürün yok';

  @override
  String get stkCountAction => 'Say';

  @override
  String get stkInStock => 'Stokta';

  @override
  String stkCountedOn(String date) {
    return '$date tarihinde sayıldı';
  }

  @override
  String stkLastSale(String date) {
    return 'Son satış $date';
  }

  @override
  String get stkICounted => 'Saydım…';

  @override
  String get stkWriteOff => 'Zayiat düş';

  @override
  String get stkMinimum => 'En az';

  @override
  String get stkMinimumHint =>
      'Bu kadar ya da daha az kalınca uygulama haber verir.';

  @override
  String get stkMinimumNone => 'Yok: 0 olunca haber verir';

  @override
  String get stkMinimumRemove => 'Sınır yok';

  @override
  String get stkHistory => 'Hareketler';

  @override
  String get stkHistoryEmpty => 'Henüz hareket yok';

  @override
  String stkLeft(String qty) {
    return '$qty kaldı';
  }

  @override
  String get stkLeftArchived => 'Arşivlenen yıl';

  @override
  String get stkMoveOpening => 'İlk sayım';

  @override
  String get stkMoveCount => 'Sayım';

  @override
  String get stkMoveCountFix => 'Sayım düzeltmesi';

  @override
  String get stkMoveSale => 'Satış';

  @override
  String get stkMoveSaleVoid => 'Satış iptali';

  @override
  String get stkMoveReturn => 'İade';

  @override
  String get stkMovePurchase => 'Alış';

  @override
  String get stkMovePurchaseVoid => 'Alış iptali';

  @override
  String get stkMovePurchaseReturn => 'Tedarikçiye iade';

  @override
  String get stkMoveTransferOut => 'Başka yere gönderildi';

  @override
  String get stkMoveTransferIn => 'Başka yerden geldi';

  @override
  String get stkMoveWriteOff => 'Zayiat';

  @override
  String get stkMoveMerge => 'Ürünler birleştirildi';

  @override
  String get stkMoveCost => 'Maliyet değişti';

  @override
  String get stkMoveReversal => 'Zayiat iptali';

  @override
  String get stkMoveOther => 'Stok hareketi';

  @override
  String get stkCancelWriteOff => 'Zayiatı iptal et';

  @override
  String stkCancelWriteOffText(String qty) {
    return '$qty stoka geri döner.';
  }

  @override
  String get stkCancelled => 'İptal edildi';

  @override
  String get stkCountTitle => 'Kaç tane var?';

  @override
  String stkCountNow(String qty) {
    return 'Şu an uygulamada: $qty';
  }

  @override
  String get stkCountedLabel => 'Sayılan';

  @override
  String get stkQtyInvalid => 'Bir sayı girin';

  @override
  String get stkHowMany => 'Kaç tane';

  @override
  String get stkReason => 'Neden';

  @override
  String get stkNote => 'Not (isteğe bağlı)';

  @override
  String get stkCountTitlePage => 'Stok sayımı';

  @override
  String get stkCountHint =>
      'Bir ürün okutun, sayısını yazın, sonrakini okutun.';

  @override
  String get stkModeType => 'Sayıyı yaz';

  @override
  String get stkModeOne => 'Her okutmada +1';

  @override
  String get stkSaveScan => 'Kaydet, sonrakini okut';

  @override
  String get stkNotThisOne => 'Bu değil';

  @override
  String stkAlreadyTitle(String name, String qty) {
    return '«$name»: zaten $qty';
  }

  @override
  String get stkAlreadyText =>
      'Şimdi saydığınız üzerine mi eklensin (ikinci raf), yoksa yerine mi geçsin?';

  @override
  String get stkAlreadyAdd => 'Ekle';

  @override
  String get stkAlreadyReplace => 'Değiştir';

  @override
  String stkAddsTo(String qty) {
    return '$qty üzerine eklenir';
  }

  @override
  String stkPerPackage(String package, String qty) {
    return '$package olarak: her biri = $qty';
  }

  @override
  String stkIsInAll(String qty) {
    return '= $qty';
  }

  @override
  String get stkCountedJustNow => 'Az önce sayıldı';

  @override
  String get stkNextUncounted => 'Henüz sayılmadı';

  @override
  String get stkAllCounted => 'Bütün ürünler sayıldı';

  @override
  String stkNotTracked(String name) {
    return '«$name» için stok tutulmuyor. Bunu ürünün sayfasında değiştirin.';
  }

  @override
  String get stkNotFound => 'Bu ad veya barkodla ürün yok';

  @override
  String stkSavedLine(String name, String qty) {
    return '«$name»: $qty';
  }

  @override
  String stkCostOne(String currency) {
    return 'Birinin maliyeti ($currency)';
  }

  @override
  String get stkValueTitle => 'Stok değeri';

  @override
  String get stkValueTotal => 'Maliyet değeri';

  @override
  String stkValueUnknown(String count) {
    return 'Maliyeti olmayan, toplama girmeyen: $count';
  }

  @override
  String get stkValueBelow => 'Sıfırın altında: bunları yeniden sayın';

  @override
  String get stkValueBelowHint =>
      'Bu sayılar mal değil, hatadır. Değerden düşülmez.';

  @override
  String get stkValueEmpty => 'Henüz hiçbir şey sayılmadı';

  @override
  String stkValueDevice(String time) {
    return 'Bu cihazın bildiği kadarıyla, saat $time';
  }

  @override
  String stkHomeLow(String count) {
    return 'Azalan ürün: $count';
  }

  @override
  String stkOnlyLeft(String qty) {
    return 'Yalnızca $qty kaldı';
  }

  @override
  String stkWillBe(String qty) {
    return 'Stok $qty olacak';
  }

  @override
  String stkShortLine(String name, String qty) {
    return '$name: stokta $qty';
  }

  @override
  String stkForbidden(String items) {
    return 'Stok yetmiyor. $items';
  }

  @override
  String stkPinReason(String items) {
    return 'Stoktan fazla satış. $items';
  }

  @override
  String get stkReturnShelf => 'Rafa geri';

  @override
  String get stkReturnDamaged => 'Hasarlı';

  @override
  String get stkTrack => 'Bu ürünün stokunu tut';

  @override
  String get stkUnitChangedTitle => 'Yeni birimle sayın';

  @override
  String stkUnitChangedText(String qty, String unit) {
    return 'Stok $qty idi. Birim artık «$unit», bu yüzden eski sayı doğru değil.';
  }

  @override
  String get stkSummaryLow => 'Stoku azalan ürünler';

  @override
  String get costAverage => 'Ortalama maliyet';

  @override
  String get costAverageHelper =>
      'Alışlarınızdan hesaplanır. Yapılmış satışlar satıldıkları maliyetle kalır.';

  @override
  String get costCorrect => 'Maliyeti düzelt';

  @override
  String get costCorrectText =>
      'Bundan sonra ortalama bu maliyetten yeniden başlar. Sattıklarınız değişmez.';

  @override
  String get costCorrectReason => 'Neden?';

  @override
  String get costCorrectReasonRequired => 'Nedenini yazın';

  @override
  String get docKindPurchase => 'Alışlar ve tedarikçiler';

  @override
  String get grpAll => 'Tüm gruplar';

  @override
  String get grpNone => 'Grupsuz';

  @override
  String get grpField => 'Grup';

  @override
  String get grpNew => 'Yeni grup';

  @override
  String get grpRename => 'Grubu yeniden adlandır';

  @override
  String get grpName => 'Grubun adı';

  @override
  String get grpNameRequired => 'Bir ad girin';

  @override
  String get grpTitle => 'Ürün grupları';

  @override
  String grpTaken(String name) {
    return '«$name» adında bir grup zaten var';
  }

  @override
  String get grpEmpty =>
      'Henüz grup yok. Ürünleri bir araya getirin — içecek, temizlik, telefon — ve ürünlerde, stokta ve raporlarda tek bir gruba bakın.';

  @override
  String grpProducts(String count) {
    return 'Ürün: $count';
  }

  @override
  String get grpOffBadge => 'Kapalı';

  @override
  String get grpSwitchOff => 'Kapat';

  @override
  String get grpSwitchOn => 'Aç';

  @override
  String get grpUntickAll => 'Gösterilenlerin işaretini kaldır';

  @override
  String get grpTickAll => 'Gösterilenlerin hepsini işaretle';

  @override
  String grpNowIn(String name) {
    return 'Şu an «$name» grubunda';
  }

  @override
  String get profitLosses => 'Kayıplar';

  @override
  String get profitLossesHint =>
      'Zayiat düşülen ve sayımda eksik çıkan mallar, maliyetiyle';

  @override
  String get profitNetHintLosses =>
      'Brüt kârdan dönemin giderleri ve kayıpları düşülür.';

  @override
  String get shiftCashSuppliers => 'Tedarikçilere ödenen';

  @override
  String get dailySummaryCashHintSuppliers =>
      'Nakit satışlar − nakit iadeler − kasadan ödenen giderler ve tedarikçi ödemeleri + nakit borç tahsilatları. Kasayı sayıp karşılaştırın.';

  @override
  String get stkCheckTitle => 'Değer nereden geliyor';

  @override
  String get stkCheckEven => 'Hesap tutuyor';

  @override
  String stkCheckDiffers(String amount) {
    return 'Maliyet farkları: $amount';
  }

  @override
  String get stkCheckOpening => 'İlk sayımlar';

  @override
  String get stkCheckPurchases => 'Alışlar';

  @override
  String get stkCheckSales => 'Satılanların maliyeti';

  @override
  String get stkCheckLosses => 'Kayıplar';

  @override
  String get stkCheckOther => 'Diğer';

  @override
  String get stkCheckExpected => 'Olması gereken değer';

  @override
  String get stkCheckNow => 'Şimdiki değer';

  @override
  String get stkCheckHint =>
      'Fark olması normaldir: alış girilmeden önce satılan mallar o anda bilinen maliyetle kalır ve maliyetler yuvarlanır. Kâra dahil değildir.';

  @override
  String get purTitle => 'Alışlar';

  @override
  String get purSuppliers => 'Tedarikçiler';

  @override
  String get purReceiveGoods => 'Mal al';

  @override
  String get purToPay => 'Ödenecekler';

  @override
  String get purCashSupplier => 'Nakit alış (tedarikçisiz)';

  @override
  String purWeOwe(String amount) {
    return 'Borcumuz $amount';
  }

  @override
  String purTheyOwe(String amount) {
    return 'Bize borçları $amount';
  }

  @override
  String purPaidInFull(String amount) {
    return 'Tamamı ödendi: $amount';
  }

  @override
  String purPayAll(String amount) {
    return 'Tamamı: $amount';
  }

  @override
  String purAllOfIt(String amount) {
    return 'Tamamı: $amount';
  }

  @override
  String get purPaidWith => 'Ödenen para birimi';

  @override
  String get purHandedOver => 'Verilen tutar';

  @override
  String get purFromDrawer => 'Kasadan';

  @override
  String get purFromDrawerHint => 'Açık vardiyanın nakdinden düşer';

  @override
  String get purEntryPurchase => 'Alış';

  @override
  String get purEntryPayment => 'Ödeme';

  @override
  String get purEntryReturn => 'Geri gönderilen mal';

  @override
  String get purEntryOpening => 'Başlangıç bakiyesi';

  @override
  String get purEntryAdjustment => 'Düzeltme';

  @override
  String get purEntryReversal => 'İptal';

  @override
  String get purEntryRefund => 'Tedarikçiden geri alınan para';

  @override
  String get purEntryOther => 'Diğer kayıt';

  @override
  String get purErrVoided => 'Bu alış zaten iptal edilmiş.';

  @override
  String get purErrReturned =>
      'Bu alıştan mal geri gönderildi; artık iptal edilemez veya düzeltilemez.';

  @override
  String get purErrTooMuch => 'Gelen ve geri gönderilebilecek olandan fazla';

  @override
  String get purErrNothing => 'Kaç tane geldiğini girin';

  @override
  String get purErrCash =>
      'Nakit alışta borçlanılacak tedarikçi yok: tamamını şimdi ödeyin.';

  @override
  String get purErrPaidTooMuch => 'Alışın tutarından fazla';

  @override
  String get purErrSupplierGone =>
      'Bu tedarikçi artık yok. Başka birini seçin.';

  @override
  String purErrGone(String name) {
    return '«$name» artık yok. Satırı kaldırıp yeniden ekleyin.';
  }

  @override
  String purErrNoRate(String currency) {
    return '$currency için henüz kur yok. Ayarlar → Para birimleri bölümünden girin.';
  }

  @override
  String purErrWaiting(String device) {
    return 'Bu alışın geri kalanı $device cihazından bekleniyor';
  }

  @override
  String get purErrEntry => 'Bu kayıt iptal edilemez.';

  @override
  String get purErrNotFound => 'Bu alış bu cihazda yok.';

  @override
  String get purFactOn => 'Açıldı';

  @override
  String get purFactOff => 'Kapatıldı';

  @override
  String get purFactTaxIn => 'Vergi maliyete dahil';

  @override
  String get purFactTaxOut => 'Vergi maliyete dahil değil';

  @override
  String purReviewDeliveryTitle(String supplier) {
    return '«$supplier»: aynı teslimat iki kez mi?';
  }

  @override
  String purReviewDeliveryText(String doc, String other) {
    return '$doc ve $other numaralı alışlar aynı tedarikçi numarasını ve aynı tutarı taşıyor. Tek bir teslimatsa birini iptal edin: malı ve borcu geri alınır.';
  }

  @override
  String get purReviewVoidOne => 'Tek teslimat: bunu iptal et';

  @override
  String get purReviewTwo => 'İki ayrı teslimat';

  @override
  String get purReviewVoidNote => 'İki kez girildi';

  @override
  String purReviewSupplierTitle(String name) {
    return '«$name» iki kez eklendi';
  }

  @override
  String get purReviewSupplierText =>
      'İki cihaz bu ad veya telefonla tedarikçi oluşturdu. Tek kişiyse yenisine ait her şey eskisine geçer: alışlar, ürünler ve borcunuz. Geri alınabilir.';

  @override
  String get purReviewOneSupplier => 'Aynı kişi — birleştir';

  @override
  String get purReviewTwoSuppliers => 'İki ayrı kişi';

  @override
  String purHandInPurchase(String doc, String supplier) {
    return '$doc numaralı alış, «$supplier»';
  }

  @override
  String purHandInVoid(String doc, String supplier) {
    return '$doc numaralı alış iptal edildi, «$supplier»';
  }

  @override
  String purHandInReturn(String doc, String supplier) {
    return '$doc numaralı geri gönderme, «$supplier»';
  }

  @override
  String purHandInEntry(String amount, String supplier) {
    return '«$supplier» hesabında $amount';
  }

  @override
  String get purNewSupplier => 'Yeni tedarikçi';

  @override
  String get purEditSupplier => 'Tedarikçiyi düzenle';

  @override
  String get purUsualCurrency => 'Alışılmış para birimi';

  @override
  String get purDeliveryDays => 'Teslimat kaç günde gelir';

  @override
  String purDeliversIn(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString günde teslim eder',
    );
    return '$_temp0';
  }

  @override
  String get purSupplierActive => 'Kullanımda';

  @override
  String get purSupplierActiveHint =>
      'Kapatılınca tedarikçi artık önerilmez; hesabı kalır.';

  @override
  String purSameSupplierTitle(String name) {
    return '«$name» mi?';
  }

  @override
  String get purSameSupplierText =>
      'Bu ad veya telefonla bir tedarikçi zaten var.';

  @override
  String get purSameSupplierNo => 'Hayır, yeni ekle';

  @override
  String get purSameSupplierYes => 'Evet, onu kullan';

  @override
  String get purNoSuppliers => 'Henüz tedarikçi yok';

  @override
  String get purPickSupplier => 'Tedarikçiyi seçin';

  @override
  String get purChooseSupplier => 'Önce tedarikçiyi seçin';

  @override
  String get purSearchSupplier => 'Ad veya telefonla ara';

  @override
  String purAbout(String amount) {
    return 'Toplam yaklaşık $amount';
  }

  @override
  String get purShowInactive => 'Kapatılanları göster';

  @override
  String get purSwitchedOff => 'Kapalı';

  @override
  String get purNothingToPay => 'Ödenecek bir şey yok';

  @override
  String purOf(String amount) {
    return 'toplam $amount';
  }

  @override
  String purWasDue(String date) {
    return 'Vadesi $date idi';
  }

  @override
  String purDue(String date) {
    return 'Vade $date';
  }

  @override
  String get purCancelDrawer =>
      'Kayıt hesapta üstü çizili kalır ve ikinci bir kayıt onu iptal eder. Kasadan ödenmişti: tutar, açık vardiyanın kasasına dönmüş sayılır.';

  @override
  String get purCashHint =>
      'Pazardan alınanlar gibi tedarikçisiz alışlar için. Hemen ödenir, burada borç olmaz.';

  @override
  String get purOweNothing => 'Borç yok';

  @override
  String get purPay => 'Öde';

  @override
  String get purAccount => 'Hesap';

  @override
  String get purCorrectBalance => 'Bakiyeyi düzelt';

  @override
  String purNumber(String no) {
    return 'Alış $no';
  }

  @override
  String purPaidAs(String amount) {
    return '$amount olarak ödendi';
  }

  @override
  String get purPayWhichDebt => 'Hangi borç ödeniyor';

  @override
  String purMoreThanOwed(String amount) {
    return 'Borcunuzdan $amount fazla. Hesapta lehinize kalır.';
  }

  @override
  String get purOweThem => 'Biz borçluyuz';

  @override
  String get purOweUs => 'Onlar borçlu';

  @override
  String get purOweMore => 'Borcumuz artar';

  @override
  String get purOweLess => 'Borcumuz azalır';

  @override
  String get purNoDate => 'Yok';

  @override
  String get purSameDeliveryTitle => 'Bu teslimat zaten girildi mi?';

  @override
  String purSameDeliveryText(
    String doc,
    String supplier,
    String no,
    String day,
  ) {
    return '«$supplier» tedarikçisinin $doc numarası, $day tarihli $no numaralı alışta var.';
  }

  @override
  String get purSameDeliveryBack => 'Geri dön';

  @override
  String get purSameDeliveryAnyway => 'Yine de al';

  @override
  String get purRemoveLine => 'Satırı kaldır';

  @override
  String get purPiece => 'adet';

  @override
  String purPriceOf(String unit) {
    return '$unit fiyatı';
  }

  @override
  String get purBuyingPrice => 'Alış fiyatı';

  @override
  String purIsFor(String price, String unit) {
    return '= $unit başına $price';
  }

  @override
  String get purFree => 'Ayrıca bedava gelen';

  @override
  String get purLineDiscount => 'Bu satırda indirim';

  @override
  String get purExpires => 'Son kullanma tarihi';

  @override
  String get purShelfBefore => 'Bu teslimattan önce rafta olan';

  @override
  String get purShelfHint =>
      'Bu ürün henüz sayılmadı. Önceden elinizde olanı girin, sayılmış olur. Sonra saymak için boş bırakın.';

  @override
  String get purCorrectTitle => 'Alışı düzelt';

  @override
  String get purAddProduct => 'Ürün okutun veya arayın';

  @override
  String purNewProduct(String name) {
    return 'Yeni ürün «$name»';
  }

  @override
  String get purDocNo => 'Tedarikçinin fatura numarası';

  @override
  String get purCurrency => 'Para birimi';

  @override
  String get purNoLines =>
      'Listede henüz bir şey yok. Geleni okutun veya arayın.';

  @override
  String get purSameDay => 'Düzeltilen alış tarihini korur';

  @override
  String get purDay => 'Geldiği gün';

  @override
  String get purToday => 'Bugün';

  @override
  String get purMoreCosts =>
      'Fatura tarihi, vade, indirim, nakliye, vergi, not';

  @override
  String get purMorePlain => 'Fatura tarihi, vade, not';

  @override
  String get purPaidNow => 'Şimdi ödenen';

  @override
  String get purPaidNowHint =>
      'Tamamı veya bir kısmı. Kalanı tedarikçiye borç olur.';

  @override
  String get purSaveCorrection => 'Düzeltmeyi kaydet';

  @override
  String get purReceive => 'Teslim al';

  @override
  String get purDiscount => 'İndirim';

  @override
  String get purTransport => 'Nakliye';

  @override
  String get purTransportElsewhere => 'Nakliye başkasına ödendi';

  @override
  String get purTransportElsewhereHint =>
      'Malların maliyetine girer ama tedarikçiye borç olmaz.';

  @override
  String get purTransportApart => 'Nakliye, ayrı ödendi';

  @override
  String get purNotAnExpense =>
      'Ayrıca gider olarak girmeyin: zaten maliyetin içinde.';

  @override
  String get purTax => 'Vergi';

  @override
  String get purTaxInCost => 'Vergi maliyete dahil';

  @override
  String get purTaxInCostHint => 'Alış vergisini geri alıyorsanız kapatın';

  @override
  String get purTaxNotInCost => 'maliyete dahil değil';

  @override
  String get purDocDay => 'Tedarikçi faturasının tarihi';

  @override
  String get purSomePricesMissing => 'Bazı fiyatlar eksik. Sonra girilebilir.';

  @override
  String purFreeCount(String qty) {
    return '+ $qty bedava';
  }

  @override
  String purExpiresOn(String date) {
    return 'Son kullanma $date';
  }

  @override
  String get purPriceMissing => 'Fiyat yok';

  @override
  String get purPaperPurchase => 'Mal alış fişi';

  @override
  String get purPaperReturn => 'Mal iade fişi';

  @override
  String purPaperPurchaseNo(String no) {
    return 'Alış No $no';
  }

  @override
  String purPaperReturnNo(String no) {
    return 'Geri gönderme No $no';
  }

  @override
  String purPaperFromPurchase(String no) {
    return 'Alış No $no içinden';
  }

  @override
  String purPaperFree(String qty) {
    return '+ $qty bedava';
  }

  @override
  String get purPaperSupplier => 'Tedarikçi';

  @override
  String get purPaperCashBack => 'Geri alınan para';

  @override
  String get purPaperRest => 'Kalan borç';

  @override
  String get purPaperOffDebt => 'Borçtan düşülen';

  @override
  String get purPaperVoucher => 'Tedarikçi ödeme makbuzu';

  @override
  String purPaperVoucherNo(String no) {
    return 'Makbuz No $no';
  }

  @override
  String get purPaperPaidTo => 'Ödenen';

  @override
  String get purPaperPaidAs => 'Ödenen para';

  @override
  String get purPaperStatement => 'Tedarikçi hesap ekstresi';

  @override
  String purVoidTitle(String no) {
    return '$no numaralı alış iptal edilsin mi?';
  }

  @override
  String get purVoidText =>
      'Malları stoktan geri düşülür ve artık borcunuz olmaz. Alış listede iptal edildi işaretiyle kalır.';

  @override
  String get purVoidTextPaid =>
      'Malları stoktan geri düşülür ve artık borcunuz olmaz. Onunla yapılan ödeme de iptal edilir: kasadan çıkan para kasaya dönmüş sayılır.';

  @override
  String get purVoid => 'İptal et';

  @override
  String get purReasonPrices => 'Fiyatlar girildi';

  @override
  String get purCorrectText =>
      'Eski alış iptal edilir, düzeltilmiş olan aynı tarihle yerine geçer.';

  @override
  String get purCorrect => 'Düzelt';

  @override
  String get purVoidedBadge => 'İptal edildi';

  @override
  String get purPricesMissingBadge => 'Fiyatlar eksik';

  @override
  String get purReturnedBadge => 'Mal geri gönderildi';

  @override
  String get purReturnGoods => 'Mal geri gönder';

  @override
  String get purCorrectedBy => 'Düzeltilmiş alışı göster';

  @override
  String get purCorrects => 'Düzelttiği alışı göster';

  @override
  String purUnpaid(String amount) {
    return 'Kalan ödeme: $amount';
  }

  @override
  String get purFillPrices => 'Fiyatları gir';

  @override
  String purChangedCosts(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString maliyet değişti',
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
      other: '$nString kartın kodunu yükle',
    );
    return '$_temp0';
  }

  @override
  String get purSentBack => 'Geri gönderilenler';

  @override
  String purCameBack(String amount) {
    return '$amount geri alındı';
  }

  @override
  String purReturnedCount(String qty) {
    return '$qty geri gönderildi';
  }

  @override
  String purCostsEach(String amount) {
    return 'Birinin maliyeti: $amount';
  }

  @override
  String purNoMoreThan(String amount) {
    return 'En fazla $amount';
  }

  @override
  String get purNothingLeft => 'Bu alıştan geri gönderilecek bir şey kalmadı';

  @override
  String purReturnWorth(String amount) {
    return 'Değeri $amount';
  }

  @override
  String get purPaidBack => 'Tedarikçi para iade etti';

  @override
  String get purPaidBackHint => 'Yoksa borcunuz o kadar azalır';

  @override
  String get purCashGivesBack =>
      'Nakit alışın hesabı yoktur, para hemen geri alınır.';

  @override
  String get purToDrawer => 'Kasaya konuldu';

  @override
  String get purSendBack => 'Geri gönder';

  @override
  String purLeftToReturn(String qty) {
    return 'En çok $qty';
  }

  @override
  String get purHowManyBack => 'Kaç tane geri gidiyor';

  @override
  String get purSellingPrice => 'Satış fiyatı';

  @override
  String get purChangedTitle => 'Değişen maliyetler';

  @override
  String get purNoChanges => 'Hiçbir maliyet değişmedi';

  @override
  String get purChangedHint =>
      'Önerilen fiyat eski kâr marjınızı korur. Dokunmadıkça hiçbir şey değişmez.';

  @override
  String purCostWas(String cost) {
    return 'Maliyet $cost';
  }

  @override
  String purCostNow(String cost) {
    return 'Şimdi $cost';
  }

  @override
  String purPriceToday(String price) {
    return 'Satış fiyatı $price';
  }

  @override
  String purMarginLeft(String percent) {
    return 'Marj şimdi $percent';
  }

  @override
  String purPriceSet(String price) {
    return 'Fiyat artık $price';
  }

  @override
  String purSetPrice(String price) {
    return '$price olarak sat';
  }

  @override
  String get purOtherPrice => 'Başka fiyat';

  @override
  String get purNoPurchases =>
      'Henüz alış yok. Teslimat gelince «Mal al» düğmesine dokunun.';

  @override
  String get purNothingFound => 'Bir şey bulunamadı';

  @override
  String get purSearchHint => 'Tedarikçi, numara veya ürün';

  @override
  String purFilterMissing(String count) {
    return 'Fiyatı eksik ($count)';
  }

  @override
  String get purDraft => 'Henüz teslim alınmadı';

  @override
  String purLineCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString ürün',
      zero: 'Ürün yok',
    );
    return '$_temp0';
  }

  @override
  String get purDraftDelete => 'Bu teslimat silinsin mi?';

  @override
  String get purDraftDeleteText =>
      'Yazılanlar silinir. Henüz bir şey teslim alınmadı.';

  @override
  String get purAskRolesTitle => 'Yöneticilere alış izinleri verilsin mi?';

  @override
  String get purAskRolesText =>
      'Mevcut roller kendiliğinden yeni izin almaz. Yöneticiler mal alabilir, tedarikçileri yönetebilir ve onlara ödeme yapabilir.';

  @override
  String get purSettingsUse => 'Alışları kaydet';

  @override
  String get purSettingsUseHint =>
      'Tedarikçiler, teslimatlar, onlara borcunuz ve her ürünün ortalama maliyeti';

  @override
  String get purOnTitle => 'Bundan sonra alışlar kaydedilsin mi?';

  @override
  String get purOnText =>
      'Bundan sonra ürünün maliyeti aldıklarınızdan gelir. Bugünkü maliyetinden başlar.';

  @override
  String get purOnExpenses =>
      'Teslimatları artık gider olarak girmeyin. Kâr, sattığınızın maliyetini zaten hesaba katar; iki kez sayılmış olur.';

  @override
  String get purOffTitle => 'Alış kaydı durdurulsun mu?';

  @override
  String get purOffText =>
      'Alışlar ve tedarikçiler gizlenir, hiçbir şey silinmez. Her ürün şimdiki ortalama maliyetini maliyet olarak korur.';

  @override
  String get purSwitchOn => 'Aç';

  @override
  String get purSwitchOff => 'Kapat';

  @override
  String get purPermReceive => 'Mal alma, geri gönderme ve alış iptali';

  @override
  String get purPermSuppliers =>
      'Tedarikçi ekleme ve düzenleme, borcu düzeltme';

  @override
  String get purPermPay => 'Tedarikçi borçlarını görme ve ödeme';

  @override
  String get purAuditVoid => 'Alış iptal edildi';

  @override
  String get purAuditReturn => 'Tedarikçiye mal geri gönderildi';

  @override
  String get purAuditReversal => 'Tedarikçi kaydı iptal edildi';

  @override
  String get purAuditAdjustment => 'Tedarikçi bakiyesi düzeltildi';

  @override
  String get purAuditCostSet => 'Maliyet düzeltildi';

  @override
  String get purAuditSettings => 'Alış ayarı değişti';

  @override
  String get purAuditSameDelivery => 'Teslimat iki kez girilmiş olabilir';

  @override
  String get purAuditSameSupplier => 'Tedarikçi iki kez eklenmiş olabilir';

  @override
  String get locUnknown => 'Bilinmeyen yer';

  @override
  String get locOnTheWay => 'Yolda';

  @override
  String get locShop => 'Dükkân';

  @override
  String get locNameTaken => 'Bu adda başka bir yer var.';

  @override
  String get locNoName => 'Bir ad yazın.';

  @override
  String locInUse(String names) {
    return 'Bu yerden satış yapan bir cihaz var: $names. Önce ona başka bir yer verin.';
  }

  @override
  String get locFixed => 'Bu yer bu şekilde değiştirilemez.';

  @override
  String get locAskRolesTitle => 'Yöneticilere yer izinleri verilsin mi?';

  @override
  String get locAskRolesText =>
      'Mevcut roller kendiliğinden yeni bir şey almaz. Yöneticiler yerler arasında mal gönderip alabilir ve sayımları uygulayabilir.';

  @override
  String get locSettingsUse => 'Birden fazla yer';

  @override
  String get locSettingsUseHint =>
      'Depolar ve araçlar, aralarında transfer, birden fazla kişiyle sayım';

  @override
  String get locPlacesTitle => 'Yerler';

  @override
  String get locPlacesHint => 'Depolar, araçlar ve her cihazın nereden sattığı';

  @override
  String get locOnTitle => 'Birden fazla yer kullanılsın mı?';

  @override
  String get locOffTitle => 'Birden fazla yer kapatılsın mı?';

  @override
  String get locOnText =>
      'Ardından depo ve araç ekleyebilir, her cihazın nereden sattığını seçebilir, yerler arasında mal gönderebilir ve birden fazla kişiyle sayım yapabilirsiniz. Bir yer ekleyene kadar hiçbir şey değişmez.';

  @override
  String get locOffText =>
      'Tüm cihazlar yeniden dükkândan satar ve hiçbir ekran yer adı göstermez. Hiçbir şey silinmez; yoldaki mallar yolda kalır.';

  @override
  String get locSwitchOn => 'Kullan';

  @override
  String get locSwitchOff => 'Kapat';

  @override
  String get locAdd => 'Yeni yer';

  @override
  String get locSwitchedOff => 'Kapalı';

  @override
  String get locNeedsReceiptShort => 'Onayla teslim alır';

  @override
  String get locOneStepShort => 'Tek adımda teslim alır';

  @override
  String get locDevicesTitle => 'Her cihaz nereden satar';

  @override
  String get locDevicesHint =>
      'Satış mallarını bu yerden alır. Geçmişte hiçbir şey değişmez.';

  @override
  String get locKindShop => 'Dükkân';

  @override
  String get locKindVan => 'Araç';

  @override
  String get locKindWarehouse => 'Depo';

  @override
  String get locName => 'Ad';

  @override
  String get locNeedsReceipt => 'Onayla teslim al';

  @override
  String get locNeedsReceiptHint =>
      'Buraya gönderilen mallar, burada biri neyin geldiğini söyleyene kadar \"yolda\" kalır. Kapalıyken: hemen ulaşır (dükkânın yanındaki depo).';

  @override
  String get locEmptyNow => 'Şu an boş';

  @override
  String get locEmptyNowHint =>
      'Burada her ürün 0 ile başlar; sayılacak bir şey yok';

  @override
  String get locActive => 'Kullanımda';

  @override
  String get locActiveHint =>
      'Kapatılınca yer geçmişini korur ve hiçbir yerde sunulmaz';

  @override
  String get locTakeFrom => 'Nereden alınsın';

  @override
  String locTakeFromPlace(String place) {
    return 'Nereden: $place';
  }

  @override
  String get locChoose => 'Bir yer seçin';

  @override
  String get sttClosed => 'Bu sayım bitti. Artık içinde bir şey sayılmaz.';

  @override
  String get sttWhere => 'Nerede (isteğe bağlı)';

  @override
  String get sttWhereHint => 'Buzdolabı, arka oda…';

  @override
  String get sttCountHintHidden =>
      'Tarayın veya arayın, sonra kaç tane gördüğünüzü yazın. Bir ürünün satırları toplanır. Ana cihaz sonra karşılaştırır.';

  @override
  String get sttCountHint =>
      'Tarayın veya arayın, sonra kaç tane gördüğünüzü yazın. Bir ürünün satırları toplanır.';

  @override
  String get sttMyLines =>
      'Bu cihazda sayılanlar — bir hatayı yeniden saymak için dokunun';

  @override
  String sttExpected(String qty) {
    return 'Olması gereken $qty';
  }

  @override
  String get xfrTitle => 'Transferler';

  @override
  String get xfrSend => 'Mal gönder';

  @override
  String xfrSendCount(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return '$_temp0 gönder';
  }

  @override
  String get xfrWaiting => 'Bekleyen';

  @override
  String get xfrNone => 'Henüz transfer yok.';

  @override
  String get xfrNoneWaiting => 'Yolda bir şey yok.';

  @override
  String get xfrFrom => 'Nereden';

  @override
  String get xfrTo => 'Nereye';

  @override
  String get xfrAddHint => 'Gönderilecek ürünleri arayın veya tarayın.';

  @override
  String get xfrHowMany => 'Kaç tane gönderilecek?';

  @override
  String xfrThereIs(String qty) {
    return 'Orada: $qty';
  }

  @override
  String get xfrQty => 'Miktar';

  @override
  String get xfrStatusMoved => 'Taşındı';

  @override
  String get xfrStatusOnTheWay => 'Yolda';

  @override
  String get xfrStatusShort => 'Teslim alındı, bir kısmı hâlâ yolda';

  @override
  String get xfrStatusReceived => 'Teslim alındı';

  @override
  String get xfrStatusCancelled => 'İptal edildi';

  @override
  String get xfrKindReceived => 'Teslim alındı';

  @override
  String get xfrKindLater => 'Sonra geldi';

  @override
  String get xfrKindReturned => 'Hiç çıkmadı';

  @override
  String get xfrKindLost => 'Kayıp';

  @override
  String get xfrKindCancelled => 'İptal';

  @override
  String get xfrRefusedPlaces => 'Kullanımda olan iki farklı yer seçin.';

  @override
  String get xfrRefusedEmpty => 'En az bir ürün ekleyin.';

  @override
  String xfrAlreadyDone(String what, String device) {
    return 'Zaten yapıldı: \"$what\", $device üzerinde.';
  }

  @override
  String get xfrRefusedTooMuch => 'Yolda kalandan fazla.';

  @override
  String get xfrRefusedNotOpen =>
      'Bu transfer için şu an bir şey kaydedilemez.';

  @override
  String xfrSaved(String what) {
    return 'Kaydedildi: $what';
  }

  @override
  String get xfrReceive => 'Teslim al';

  @override
  String get xfrCancel => 'Transferi iptal et';

  @override
  String get xfrCancelTitle => 'Bu transfer iptal edilsin mi?';

  @override
  String get xfrCancelText =>
      'Hiçbir şey teslim alınmadı: her şey gönderildiği yere geri döner.';

  @override
  String xfrSentQty(String qty) {
    return 'Gönderilen $qty';
  }

  @override
  String xfrReceivedQty(String qty) {
    return 'teslim alınan $qty';
  }

  @override
  String xfrWayQty(String qty) {
    return 'yolda $qty';
  }

  @override
  String xfrExtraQty(String qty) {
    return 'fazla $qty';
  }

  @override
  String xfrBackQty(String qty) {
    return 'geri dönen $qty';
  }

  @override
  String xfrLostQty(String qty) {
    return 'kayıp $qty';
  }

  @override
  String get xfrPapers => 'Ne oldu';

  @override
  String get xfrUndone => 'sayılmadı: iki kez kaydedildi';

  @override
  String get xfrReceiveHint =>
      'Gerçekten geleni yazın. Eksik olan yolda kalır; gönderilenden fazlası teslim alınır.';

  @override
  String get xfrLaterHint => 'Kalanın ne kadarı sonradan geldi?';

  @override
  String get xfrReturnedHint =>
      'Kalanın ne kadarı hiç çıkmadı? Gönderene geri döner.';

  @override
  String get xfrLostHint => 'Kalanın ne kadarı kayıp? Zarar olarak düşülür.';

  @override
  String get xfrPaperTitle => 'Transfer fişi';

  @override
  String xfrPaperNo(String no) {
    return 'Transfer $no';
  }

  @override
  String get xfrPaperLines => 'Ürün sayısı';

  @override
  String get xfrPaperHandedOver => 'Teslim eden';

  @override
  String get xfrPaperTakenOver => 'Teslim alan';

  @override
  String xfrHomeForgotten(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count transfer',
      one: '1 transfer',
    );
    return '$_temp0 3 gündür teslim alınmadı';
  }

  @override
  String get sttTitle => 'Sayımlar';

  @override
  String get sttNew => 'Yeni sayım';

  @override
  String get sttNone =>
      'Henüz sayım yok. Sayımda birkaç kişi sayar, ana cihaz bir şey değişmeden önce karşılaştırır.';

  @override
  String sttDefaultName(String date) {
    return '$date sayımı';
  }

  @override
  String get sttStatusOpen => 'Açık — sayılıyor';

  @override
  String get sttStatusApplied => 'Uygulandı';

  @override
  String get sttStatusCancelled => 'İptal edildi';

  @override
  String get sttScopeAll => 'Her şey';

  @override
  String get sttScopeGroup => 'Gruplar';

  @override
  String get sttScopeSupplier => 'Bir tedarikçinin malları';

  @override
  String get sttScopeShelf => 'Bir raf';

  @override
  String get sttScopeList => 'Bir liste';

  @override
  String get sttName => 'Ad (isteğe bağlı)';

  @override
  String get sttNameHint => 'Yıl sonu, içecekler…';

  @override
  String get sttPlace => 'Yer';

  @override
  String get sttWhat => 'Ne sayılacak';

  @override
  String get sttShelf => 'Raf';

  @override
  String get sttShelfHint =>
      'Orada ne bulunursa sayılır; \"sayılmamış\" olan yoktur.';

  @override
  String get sttHide => 'Olması gerekeni gizle';

  @override
  String get sttHideHint =>
      'Önerilir: kişiler uygulamanın söylediğini değil, gördüğünü sayar';

  @override
  String get sttStart => 'Saymaya başla';

  @override
  String sttAt(String place) {
    return 'Yer: $place';
  }

  @override
  String sttSize(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return 'Sayılacak $_temp0';
  }

  @override
  String sttLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count satır sayıldı',
      one: '1 satır sayıldı',
    );
    return '$_temp0';
  }

  @override
  String get sttHidden => 'Sayanlar olması gerekeni görmez.';

  @override
  String get sttShown => 'Sayanlar olması gerekeni görür.';

  @override
  String sttClosedAt(String time) {
    return 'Bitti $time';
  }

  @override
  String get sttCount => 'Say';

  @override
  String get sttReview => 'Gözden geçir ve uygula';

  @override
  String get sttCancel => 'Sayımı iptal et';

  @override
  String get sttCancelTitle => 'Bu sayım iptal edilsin mi?';

  @override
  String get sttCancelText =>
      'Sayılan hiçbir şey geçerli olmaz. Yeniden açılamaz.';

  @override
  String get sttReplaceTitle => 'Yeniden say';

  @override
  String sttReplaceWas(String qty) {
    return 'Satırda $qty yazıyordu. Yeni sayı onun yerini alır.';
  }

  @override
  String sttMatches(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün tutuyor',
      one: '1 ürün tutuyor',
    );
    return '$_temp0';
  }

  @override
  String get sttMatchesTitle => 'Tutanlar';

  @override
  String sttTotalDifference(String amount) {
    return 'Farkların değeri $amount';
  }

  @override
  String get sttQuietDevices => 'Henüz bildirmeyen cihazlar';

  @override
  String sttDifferences(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count fark, en büyük değer önce',
      one: '1 fark',
    );
    return '$_temp0';
  }

  @override
  String sttDifferenceLine(String expected, String counted) {
    return 'Olması gereken $expected, sayılan $counted';
  }

  @override
  String get sttCountAgainHint =>
      'Bir sayıdan emin değil misiniz? Gidip bakın, sonra \"Yeniden say\"a dokunup girin: yeni sayı hatanın yerini alır.';

  @override
  String get sttTwice => 'İki cihazda sayıldı';

  @override
  String sttTwiceLine(String counts) {
    return '$counts. Aynı raf iki kez mi?';
  }

  @override
  String get sttAddThem => 'Topla';

  @override
  String sttKeepOne(String device, String qty) {
    return 'Yalnız $device: $qty';
  }

  @override
  String sttDeviceNo(String no) {
    return 'Cihaz $no';
  }

  @override
  String get sttSoldMeanwhile => 'Sayılırken satıldı';

  @override
  String sttSoldLine(String qty, String from, String to) {
    return '$from ile $to arasında $qty satıldı';
  }

  @override
  String get sttCountedAfter => 'Satışlardan sonra sayıldı';

  @override
  String get sttCountedBefore => 'Satışlardan önce sayıldı';

  @override
  String sttMissing(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün sayılmadı',
      one: '1 ürün sayılmadı',
    );
    return '$_temp0';
  }

  @override
  String get sttMissingZero => 'Bunları 0 yap';

  @override
  String get sttMissingZeroHint => 'Kapalı: oldukları gibi kalır';

  @override
  String get sttApply => 'Uygula';

  @override
  String get sttApplyTitle => 'Sayım uygulansın mı?';

  @override
  String sttApplyText(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return '$_temp0 sayılan sayıyı alır. Sayım sonradan asla değişmez; yanlış bir sayı yeniden sayılır.';
  }

  @override
  String get sttApplyQuiet =>
      'Bazı cihazlar henüz bildirmedi. Çevrimdışı saydıkları geç gelir ve inceleme listesine düşer.';

  @override
  String sttApplied(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return 'Uygulandı: $_temp0';
  }

  @override
  String get sttEmpty => 'Henüz bir şey sayılmadı.';

  @override
  String locElsewhere(String place, String qty) {
    return '$place: $qty';
  }

  @override
  String locElsewhereMove(String place, String qty, String move) {
    return '$place: $qty → $move taşı';
  }

  @override
  String get locReportTitle => 'Yerler raporu';

  @override
  String get locReport7 => '7 gün';

  @override
  String get locReport30 => '30 gün';

  @override
  String get locReport90 => '90 gün';

  @override
  String get locReportNothing => 'Henüz bir şey yok.';

  @override
  String get locReportStock => 'Yer başına stok ve değer';

  @override
  String locReportProducts(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return '$_temp0';
  }

  @override
  String locReportBelowZero(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün',
      one: '1 ürün',
    );
    return '$_temp0 sıfırın altında, düşülmedi';
  }

  @override
  String locReportNoCost(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün maliyetsiz',
      one: '1 ürün maliyetsiz',
    );
    return '$_temp0';
  }

  @override
  String get locReportPeriod => 'Dönem ve yer';

  @override
  String get locReportAllPlaces => 'Tüm yerler';

  @override
  String get locReportMoves => 'Türe göre hareketler';

  @override
  String locReportLines(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count satır',
      one: '1 satır',
    );
    return '$_temp0';
  }

  @override
  String get locReportLosses => 'Kayıplar';

  @override
  String get locReportCountDifference => 'Sayım farkı';

  @override
  String get locAuditPlaces => 'Yerler';

  @override
  String get locAuditStocktakeApplied => 'Sayım uygulandı';

  @override
  String get locAuditStocktakeCancelled => 'Sayım iptal edildi';

  @override
  String get locAuditTransferTwice => 'Transfer iki kez kaydedildi';

  @override
  String get locAuditTransferExtra => 'Gönderilenden fazla teslim alındı';

  @override
  String get locAuditLateCount => 'Sayım bittikten sonra sayıldı';

  @override
  String get locFactOn => 'Birden fazla yer açık';

  @override
  String get locFactOff => 'Birden fazla yer kapalı';

  @override
  String locFactAdded(String name) {
    return 'Yeni yer: $name';
  }

  @override
  String locFactReceiptOn(String name) {
    return '$name: onayla teslim alır';
  }

  @override
  String locFactReceiptOff(String name) {
    return '$name: tek adımda teslim alır';
  }

  @override
  String locFactActive(String name) {
    return '$name kullanımda';
  }

  @override
  String locFactInactive(String name) {
    return '$name kapatıldı';
  }

  @override
  String locFactDevice(String device, String place) {
    return '$device, $place yerinden satar';
  }

  @override
  String locFactZeroed(int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count ürün 0 yapıldı',
      one: '1 ürün 0 yapıldı',
    );
    return '$_temp0';
  }

  @override
  String locHandInTransfer(String doc) {
    return 'Transfer $doc';
  }

  @override
  String locHandInReceipt(String what, String transfer) {
    return '$transfer transferi: $what';
  }

  @override
  String locHandInStocktake(String name, int nCount, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count satır',
      one: '1 satır',
    );
    return '$name sayımı: $_temp0';
  }

  @override
  String get locPermTransfer => 'Yerler arasında mal gönderme ve alma';

  @override
  String get locPermApprove => 'Sayımları gözden geçirme ve uygulama';

  @override
  String get locScopeStock => 'Stok';

  @override
  String get locReasonLost => 'Yolda kayboldu';

  @override
  String locReviewTwiceTitle(String transfer) {
    return '$transfer transferi iki kez kaydedildi';
  }

  @override
  String locReviewTwiceText(String what, String device) {
    return '$device üzerindeki \"$what\" ilk kayıttan sonra geldi ve sayılmadı. İkisi de kastedildiyse malları kontrol edin.';
  }

  @override
  String locReviewExtraTitle(String transfer) {
    return '$transfer transferiyle gönderilenden fazlası geldi';
  }

  @override
  String locReviewExtraText(String goods, String from) {
    return '$goods. $from yerinden düşüldü.';
  }

  @override
  String locReviewLateTitle(String name) {
    return '$name sayımı bittikten sonra sayıldı';
  }

  @override
  String locReviewLateText(int nCount, String count, String device) {
    String _temp0 = intl.Intl.pluralLogic(
      nCount,
      locale: localeName,
      other: '$count satır',
      one: '1 satır',
    );
    return '$device cihazından $_temp0 sayılmadı. Sayı yanlışsa ürünü yeniden sayın.';
  }

  @override
  String get purPlace => 'Yer';

  @override
  String get purWaitHint =>
      'Cihaz hiç geri gelmezse, mal sahibi bu alışı yine de iptal edebilir veya düzeltebilir — ana cihazda.';

  @override
  String get purAnywayTitle => 'Bu alışın bir kısmı henüz gelmedi';

  @override
  String purAnywayText(String device) {
    return 'Bu alışın geri kalanı hâlâ $device cihazında. Cihaz yalnızca kapalı veya uzaktaysa bekleyin: ana cihazın yanında açın, geri kalanı kendisi gönderir.\n\nKaybolduysa veya bozulduysa ve geri gelmeyecekse, alışı yine de iptal edebilirsiniz. Mal sahibinin PIN\'i gerekir.';
  }

  @override
  String get purAnywayWait => 'Bekle';

  @override
  String get purAnywayDo => 'Yine de iptal et';

  @override
  String purAnywayWarning(String device) {
    return 'Alışın tamamı iptal edilir: gelen mallar stoktan çıkar, borcu ve ödemesi kalmaz. $device yine de geri gelirse, bu alıştan getirdikleri de geri alınır. Bu işlem geri alınamaz ve etkinlik günlüğüne yazılır.';
  }

  @override
  String get purAuditVoidAnyway => 'Alış, geri kalanı beklenmeden iptal edildi';

  @override
  String purAuditMissingFrom(String device) {
    return 'eksik: $device';
  }

  @override
  String get ownerPinReason => 'Bunu yalnızca mal sahibi yapabilir.';

  @override
  String get actPerm => 'Etkinlik günlüğünü görme';

  @override
  String get actScopeLabel => 'Etkinlik günlüğü: kimin';

  @override
  String get actScopeAll => 'Her şey';

  @override
  String get actScopeOwn => 'Yalnızca kendi yaptıkları';

  @override
  String actScopeDevice(String device) {
    return 'Yalnızca $device cihazı';
  }

  @override
  String actScopeUser(String name) {
    return 'Yalnızca $name kullanıcısı';
  }

  @override
  String get actScopeNote => 'Günlüğün bir bölümünü görüyorsunuz.';

  @override
  String get actNotAllowed => 'Etkinlik günlüğünü açma izniniz yok.';

  @override
  String get actSale => 'Satış';

  @override
  String get actSaleDiscount => 'İndirim yapıldı';

  @override
  String get actSaleBelowCost => 'Maliyetin altında satış';

  @override
  String get actInvoiceDelete => 'Fişler silindi';

  @override
  String get actPriceChange => 'Fiyat değişti';

  @override
  String get actCostChange => 'Maliyet değişti';

  @override
  String get actProductCreate => 'Ürün eklendi';

  @override
  String get actProductEdit => 'Ürün değiştirildi';

  @override
  String get actProductOff => 'Ürün kapatıldı';

  @override
  String get actProductOn => 'Ürün yeniden açıldı';

  @override
  String get actProductDelete => 'Ürün silindi';

  @override
  String get actCustomerCreate => 'Müşteri eklendi';

  @override
  String get actCustomerEdit => 'Müşteri değiştirildi';

  @override
  String get actCustomerOff => 'Müşteri listeden kaldırıldı';

  @override
  String get actCustomerOn => 'Müşteri listeye geri alındı';

  @override
  String get actDebtPayment => 'Borç ödemesi alındı';

  @override
  String get actDebtAdd => 'Elle borç girildi';

  @override
  String get actExpenseAdd => 'Gider kaydedildi';

  @override
  String get actStockCount => 'Stok sayıldı';

  @override
  String get actStocktakeOpen => 'Sayım başlatıldı';

  @override
  String get actPurchaseReceive => 'Mal alındı';

  @override
  String get actTransferSend => 'Transfer gönderildi';

  @override
  String get actTransferReceive => 'Transfer: mallar geldi';

  @override
  String get actTransferLost => 'Transfer: yolda kaybolan mallar';

  @override
  String get actTransferReturned => 'Transfer: hiç çıkmayan mallar';

  @override
  String get actTransferCancel => 'Transfer iptal edildi';

  @override
  String get actVanDayEnd => 'Araç: gün sonu';

  @override
  String actFactVanBack(String count) {
    return 'dükkâna dönen ürün: $count';
  }

  @override
  String actFactVanDamaged(String count) {
    return 'hasarlı ürün: $count';
  }

  @override
  String actFactVanMissing(String count) {
    return 'farkı olan ürün: $count';
  }

  @override
  String get actSupplierPayment => 'Tedarikçiye ödeme';

  @override
  String get actSupplierSave => 'Tedarikçi eklendi veya değiştirildi';

  @override
  String get actSignIn => 'Oturum açıldı';

  @override
  String get actSignOut => 'Oturum kapatıldı';

  @override
  String get actPinFailed => 'Yanlış PIN girildi';

  @override
  String get actSettingChange => 'Ayar değişti';

  @override
  String get actRateChange => 'Döviz kuru değişti';

  @override
  String get actCurrencyChange => 'Para birimi değiştirildi';

  @override
  String actFactItems(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kalem',
      one: '1 kalem',
    );
    return '$_temp0';
  }

  @override
  String actFactUnpaid(String amount) {
    return 'hesaba yazılan: $amount';
  }

  @override
  String actFactOffline(String time) {
    return 'ana cihaza $time ulaşılamadı';
  }

  @override
  String actFactSoldFor(String amount) {
    return 'satış: $amount';
  }

  @override
  String actFactCost(String amount) {
    return 'maliyet $amount';
  }

  @override
  String actFactPercent(String percent) {
    return '%$percent';
  }

  @override
  String actFactPaidIn(String amount) {
    return 'ödenen: $amount';
  }

  @override
  String actFactCounted(String amounts) {
    return 'Sayılan: $amounts';
  }

  @override
  String actFactAttempts(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'art arda $count yanlış deneme',
      one: '1 yanlış deneme',
    );
    return '$_temp0';
  }

  @override
  String actFactLocked(String time) {
    return '$time kilitlendi';
  }

  @override
  String get actFactRecovery => 'kurtarma kodu';

  @override
  String get actFactIdle => 'uygulamaya dokunulmadı';

  @override
  String get actFactNew => 'yeni';

  @override
  String get actFactCorrects => 'eski bir alışın yerine';

  @override
  String get actFactVoided => 'iptal edilmişti';

  @override
  String actFactOf(String date) {
    return 'tarih: $date';
  }

  @override
  String actFactAccount(String number) {
    return 'Hesap $number';
  }

  @override
  String actFactPlace(String name) {
    return 'Yer: $name';
  }

  @override
  String get actFieldActive => 'Kullanımda';

  @override
  String get actFieldLowStock => 'Kart sayısı uyarı sınırı';

  @override
  String get actFieldMinStock => 'En az stok';

  @override
  String get actFieldNeedsAccount => 'Kart veya hesap no ister';

  @override
  String get actFieldFromCodes => 'Kart stokundan satılır';

  @override
  String get actFieldTracked => 'Stoğu tutulur';

  @override
  String get actFieldDueDays => 'Ödeme süresi (gün)';

  @override
  String get actFieldNextDue => 'Sonraki yenileme';

  @override
  String get actFieldDeliveryDays => 'Teslimat süresi (gün)';

  @override
  String get actFieldNameAr => 'Arapça ad';

  @override
  String get actFieldNameEn => 'İngilizce ad';

  @override
  String get actFieldRound => 'Fiyat yuvarlama';

  @override
  String get actFieldFactor => 'İçindeki miktar';

  @override
  String get actListUnit => 'Birim';

  @override
  String get actListExpenseCategory => 'Gider kategorisi';

  @override
  String get actListRecurring => 'Aylık gider';

  @override
  String get actListGroup => 'Ürün grubu';

  @override
  String get actValueOn => 'açık';

  @override
  String get actValueOff => 'kapalı';

  @override
  String get actValueNone => '(boş)';

  @override
  String get actValueAuto => 'türüne göre';

  @override
  String get actValuePicture => 'resim';

  @override
  String get actKindSales => 'Satışlar';

  @override
  String get actKindVoids => 'İptaller ve iadeler';

  @override
  String get actKindDiscounts => 'İndirimler ve zararına satış';

  @override
  String get actKindPrices => 'Fiyatlar ve maliyetler';

  @override
  String get actKindProducts => 'Ürünler';

  @override
  String get actKindCustomers => 'Müşteriler';

  @override
  String get actKindDebts => 'Borçlar ve ödemeler';

  @override
  String get actKindCash => 'Vardiya, kasa ve giderler';

  @override
  String get actKindStock => 'Stok';

  @override
  String get actKindPurchases => 'Alışlar ve tedarikçiler';

  @override
  String get actKindCards => 'Kart kodları';

  @override
  String get actKindDeletes => 'Silmeler';

  @override
  String get actKindSignIns => 'Girişler ve PIN\'ler';

  @override
  String get actKindUsers => 'Kullanıcılar ve izinler';

  @override
  String get actKindSettings => 'Ayarlar ve lisans';

  @override
  String get actKindDevices => 'Cihazlar ve eşitleme';

  @override
  String get actKindBackups => 'Yedekler';

  @override
  String get actSearchHint => 'Ara: ad, numara, neden…';

  @override
  String get actFilter => 'Filtre';

  @override
  String get actFilterClear => 'Filtreyi temizle';

  @override
  String get actFilterType => 'Tür';

  @override
  String get actFilterUser => 'Kullanıcı';

  @override
  String get actFilterDevice => 'Cihaz';

  @override
  String get actFilterProduct => 'Ürün';

  @override
  String get actFilterCustomer => 'Müşteri';

  @override
  String get actFilterAny => 'Tümü';

  @override
  String get actFilterMin => 'Tutar: en az';

  @override
  String get actFilterMax => 'Tutar: en çok';

  @override
  String get actFilterShow => 'Göster';

  @override
  String get actEmptyFiltered => 'Günlükte bu filtreye uyan bir şey yok.';

  @override
  String actSince(String date) {
    return 'Bu günlükte $date tarihinden beri her satış ve değişiklik var. Öncesinde yalnızca hassas işlemler bulunur.';
  }

  @override
  String get actDetailsTitle => 'Etkinlik';

  @override
  String get actDetailWho => 'Kim';

  @override
  String get actDetailWhere => 'Cihaz';

  @override
  String get actDetailWhen => 'Ne zaman';

  @override
  String get actDetailWhat => 'Ayrıntılar';

  @override
  String get actDetailChanged => 'Ne değişti';

  @override
  String get actDetailBefore => 'Önce';

  @override
  String get actDetailAfter => 'Sonra';

  @override
  String get actDetailNoUser => 'Oturum açmış kullanıcı yoktu';

  @override
  String get actDetailFixed =>
      'Bu günlüğün satırları değiştirilemez ve silinemez.';

  @override
  String get actOpenInvoice => 'Fişi aç';

  @override
  String get actOpenReturn => 'İadeyi aç';

  @override
  String get actOpenCustomer => 'Müşteriyi aç';

  @override
  String get actOpenProduct => 'Ürünü aç';

  @override
  String get actOpenPurchase => 'Alışı aç';

  @override
  String get actOpenSupplier => 'Tedarikçiyi aç';

  @override
  String get actOpenTransfer => 'Transferi aç';

  @override
  String get actOpenStocktake => 'Sayımı aç';

  @override
  String get actOpenShift => 'Vardiyayı aç';

  @override
  String get actOpenReceipt => 'Makbuzu aç';

  @override
  String get actOpenGone =>
      'Bu belge artık bu cihazda değil: silinmiş ya da arşivlenmiş bir yılda (Ayarlar → Yıl arşivleme).';

  @override
  String get actExport => 'Dışa aktar';

  @override
  String get actExportExcel => 'Excel\'e aktar';

  @override
  String get actExportPdf => 'PDF\'e aktar';

  @override
  String get actExportWorking => 'Dosya hazırlanıyor…';

  @override
  String get actExportFailed => 'Dosya oluşturulamadı.';

  @override
  String actExportCut(String count) {
    return 'Dosyada en yeni $count satır var. Kalanı için daha kısa bir dönem seçin.';
  }

  @override
  String actExportFilter(String text) {
    return 'Filtre: $text';
  }

  @override
  String get actColWhat => 'Etkinlik';

  @override
  String get actAlertsTitle => 'Uyarılar';

  @override
  String actAlertsHome(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Bakılacak $count konu var',
      one: 'Bakılacak 1 konu var',
    );
    return '$_temp0';
  }

  @override
  String actAlertsNone(String count) {
    return 'Son $count günde olağan dışı bir şey yok.';
  }

  @override
  String actAlertVoids(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count iptal',
      one: '1 iptal',
    );
    return '$_temp0';
  }

  @override
  String actAlertDiscount(int n, String count, String percent) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count büyük indirim, en çok $percent',
      one: '1 büyük indirim, $percent',
    );
    return '$_temp0';
  }

  @override
  String actAlertBelowCost(int n, String count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count kalem maliyetin altında satıldı',
      one: '1 kalem maliyetin altında satıldı',
    );
    return '$_temp0, zarar $amount';
  }

  @override
  String actAlertShortage(String amount) {
    return 'kasa açığı $amount';
  }

  @override
  String actAlertPriceBack(String product, String time) {
    return '$product fiyatı değiştirilip $time içinde geri alındı';
  }

  @override
  String actAlertOffline(int n, String count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count satış',
      one: '1 satış',
    );
    return 'ana cihaza ulaşılamazken $_temp0 ($time)';
  }

  @override
  String actAlertPin(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count yanlış PIN',
      one: '1 yanlış PIN',
    );
    return '$_temp0';
  }

  @override
  String actAlertBy(String what, String name) {
    return '$what — $name';
  }

  @override
  String actAlertOn(String what, String device) {
    return '$what — $device';
  }

  @override
  String actAlertByOn(String what, String name, String device) {
    return '$what — $name, $device';
  }

  @override
  String actMinutes(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count dakika',
      one: '1 dakika',
    );
    return '$_temp0';
  }

  @override
  String actHours(int n, String count) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$count saat',
      one: '1 saat',
    );
    return '$_temp0';
  }

  @override
  String get actSetTitle => 'Uyarılar';

  @override
  String get actSetHint => 'Ana sayfada ve günlük özette size bildirilenler';

  @override
  String get actSetVoids => 'Bir kullanıcının bir günde çok iptali';

  @override
  String get actSetVoidsLimit => 'Kaç iptalden itibaren';

  @override
  String get actSetDiscount => 'Büyük indirimler';

  @override
  String get actSetDiscountPercent => 'Şu yüzdenin üstü (%)';

  @override
  String get actSetDiscountAmount => 'Şu tutarın üstü (isteğe bağlı)';

  @override
  String get actSetBelowCost => 'Maliyetin altında satışlar';

  @override
  String get actSetShortage => 'Vardiya kapanışında kasa açığı';

  @override
  String get actSetShortageLimit => 'Şu tutarın üstü (0 = her açık)';

  @override
  String get actSetPriceBack => 'Değiştirilip geri alınan fiyat';

  @override
  String get actSetPriceBackLimit => 'Kaç dakika içinde';

  @override
  String get actSetOffline => 'Ana cihaza ulaşılamazken satış';

  @override
  String get actSetOfflineLimit => 'Kaç dakikadan uzun (en az 30)';

  @override
  String get actSetPin => 'Yanlış PIN\'ler';

  @override
  String get actSetPinLimit => 'Günde kaç taneden itibaren';

  @override
  String get actSetSummary => 'Günlük özette de';

  @override
  String get actSetInvalid => 'Tam sayı girin.';

  @override
  String get auditCurrencyField => 'Para birimi';

  @override
  String get actFieldDecimals => 'Ondalık basamak';

  @override
  String get actColAmount => 'Tutar';

  @override
  String get actFilterAmountWrong => 'Bu bir tutar değil.';

  @override
  String get actOpenExpense => 'Gideri aç';

  @override
  String get drwTitle => 'Para çekmecesi';

  @override
  String get drwHint => 'Bu yazıcıya bir para çekmecesi bağlı';

  @override
  String get drwLabelMode =>
      'Etiket modunda (TSPL) mümkün değil: yazıcının bu modda çekmece komutu yoktur. Yazıcıyı fiş moduna (ESC/POS) alın.';

  @override
  String get drwWhen => 'Çekmeceyi aç';

  @override
  String get drwNone => 'Çekmece yok';

  @override
  String get drwNever => 'Kendiliğinden asla';

  @override
  String get drwOnCash => 'Her nakit satışta';

  @override
  String get drwOnAll => 'Her satışta';

  @override
  String get drwOpenNow => 'Çekmeceyi aç';

  @override
  String get drwOpened => 'Yazıcıya çekmeceyi açma komutu gönderildi.';

  @override
  String get drwNotOpened => 'Satış kaydedildi, ancak çekmece açılmadı.';

  @override
  String get drwPerm => 'Satış olmadan para çekmecesini açma';

  @override
  String get drwAuditOpen => 'Para çekmecesi açıldı';

  @override
  String get drwFactByHand => 'Satış olmadan';

  @override
  String purAnywayTextCorrect(String device) {
    return 'Bu alışın geri kalanı hâlâ $device cihazında. Cihaz yalnızca kapalı veya uzaktaysa bekleyin: ana cihazın yanında açın, geri kalanı kendisi gönderir.\n\nKaybolduysa veya bozulduysa ve geri gelmeyecekse, alışı yine de düzeltebilir, eksik olanı kendiniz yazabilirsiniz. Mal sahibinin PIN\'i gerekir.';
  }

  @override
  String get purAnywayCorrect => 'Yine de düzelt';

  @override
  String purAnywayCorrectWarning(String device) {
    return 'Düzeltilmiş alış, aynı tarihle eskisinin yerine geçer. Yalnızca gelen kısım doldurulur: tedarikçinin belgesiyle karşılaştırın ve eksik olanı ekleyin. $device yine de geri gelirse, eski alıştan getirdikleri geri alınır. Etkinlik günlüğüne yazılır.';
  }

  @override
  String get purAnywayIncomplete =>
      'Eski alışın bir kısmı hiç gelmedi. Satırları ve ödemeyi tedarikçinin belgesiyle karşılaştırın, eksik olanı ekleyin.';

  @override
  String purAnywayOldTotal(String total) {
    return 'Eski alışın toplamı $total idi.';
  }

  @override
  String get purAuditCorrectAnyway =>
      'Alış, geri kalanı beklenmeden düzeltildi';

  @override
  String get actNotifyChannel => 'Etkinlik günlüğü uyarıları';

  @override
  String get actNotifyTitle => 'Bu telefonda bildir';

  @override
  String get actNotifyHint =>
      'Bunlardan biri fark edilir edilmez bildirim gelir, Souqi arka plandayken de. Yalnızca bu telefon için.';

  @override
  String get actNotifyOpen => 'Ne olduğunu görmek için Souqi\'yi açın.';

  @override
  String locLineFrom(String place, String names) {
    return '$place konumundan: $names';
  }

  @override
  String get sttAgain => 'Yeniden say';

  @override
  String sttAgainWas(String qty) {
    return 'Şimdiye kadar sayılan: $qty. Yeni sayı, bu ürün için tüm cihazlarda sayılanların yerini alır.';
  }

  @override
  String get sttOpenHere =>
      'Her cihaz bu sayım için sayabilir. Sonucu ana cihaz kontrol eder ve uygular.';

  @override
  String get purMergeMenu => 'Başka bir tedarikçiyle birleştir';

  @override
  String get purMergePick => 'Hangi tedarikçi?';

  @override
  String purMergeTitle(String name, String other) {
    return '«$name», «$other» ile birleştirilsin mi?';
  }

  @override
  String purMergeText(String name, String other) {
    return '«$name» tedarikçisine ait her şey «$other» tedarikçisine geçer: alışlar, geri gönderilen mallar, ürünler ve her para birimindeki borcunuz. «$name» kapatılır; eski hareketleri okunabilir. Tedarikçi sayfasından geri alabilirsiniz.';
  }

  @override
  String get purMergeDo => 'Birleştir';

  @override
  String get purMergePinReason => 'Tedarikçileri birleştirme';

  @override
  String purMergedSnack(String name) {
    return '«$name» ile birleştirildi. Tedarikçi sayfasından geri alınabilir.';
  }

  @override
  String purMergedIntoBanner(String name) {
    return '«$name» ile birleştirildi. Bu tedarikçiye ait her şey artık orada.';
  }

  @override
  String purAbsorbedLine(String name) {
    return '«$name» bu tedarikçiyle birleştirildi.';
  }

  @override
  String purUndoMergeText(String name, String other) {
    return '«$name» yeniden ayrı bir tedarikçi olur ve «$other» tedarikçisine taşınanları geri alır: alışlar, ürünler ve bakiyeler. O günden beri «$other» tedarikçisine yapılan ödemeler onda kalır.';
  }

  @override
  String purUndoBlocked(String name) {
    return '«$name» sonradan başka bir tedarikçiyle birleştirildi. Önce o birleştirmeyi geri alın.';
  }

  @override
  String get purAuditMerge => 'Tedarikçiler birleştirildi';

  @override
  String get purAuditMergeUndo => 'Tedarikçi birleştirmesi geri alındı';

  @override
  String get costCorrectOf => 'Neyin maliyeti?';

  @override
  String costCorrectEach(String amount, String unit) {
    return 'Bir $unit için yaklaşık $amount';
  }

  @override
  String get costPackageAverage =>
      'Ortalama maliyet × içindeki miktar. Burada paket olarak düzeltebilirsiniz; birim maliyeti ona uyar.';

  @override
  String get actOrderSend => 'Sipariş verildi';

  @override
  String get actOrderCancel => 'Sipariş iptal edildi';

  @override
  String get actProductImport => 'Ürünler Excel’den alındı';

  @override
  String get actProductImportUndo => 'Ürün alımı geri alındı';

  @override
  String impFactCreated(String n) {
    return 'Yeni: $n';
  }

  @override
  String impFactUpdated(String n) {
    return 'Değişen: $n';
  }

  @override
  String impFactCounted(String n) {
    return 'Açılış stoku: $n';
  }

  @override
  String impFactFailed(String n) {
    return 'Alınmayan: $n';
  }

  @override
  String impFactDeleted(String n) {
    return 'Silinen: $n';
  }

  @override
  String impFactOff(String n) {
    return 'Kapatılan: $n';
  }

  @override
  String impFactRestored(String n) {
    return 'Eski hâline dönen: $n';
  }

  @override
  String impFactKept(String n) {
    return 'Sonradan değiştiği için kısmen kalan: $n';
  }

  @override
  String ordHandIn(String doc, String supplier) {
    return '$doc numaralı sipariş, «$supplier»';
  }

  @override
  String ordHandInCancel(String doc, String supplier) {
    return '$doc numaralı sipariş iptal edildi, «$supplier»';
  }

  @override
  String get stkMoveCountUndone => 'Sayım geri alındı';

  @override
  String get ordWhatTitle => 'Ne sipariş edilmeli';

  @override
  String get ordOrders => 'Siparişler';

  @override
  String ordOrdersOpen(String count) {
    return 'Siparişler ($count)';
  }

  @override
  String get ordCover => 'Geldikten sonra yeteceği süre';

  @override
  String get ordWhatHint =>
      'Doldurma miktarından eldeki, yoldaki ve daha önce sipariş edilen düşülür. Tam paket olarak.';

  @override
  String get ordSoldHint =>
      'Günlük satış son 30 günden, ürünün stokta olduğu günlere göre hesaplanır. Sık biten ürün daha çok önerilir.';

  @override
  String get ordNotCountedHint =>
      'Hiç sayılmamış ürünler önerilmez. Siparişe siz ekleyebilirsiniz.';

  @override
  String get ordNothing => 'Sipariş gereken bir şey yok';

  @override
  String get ordNoSupplier => 'Tedarikçisi yok';

  @override
  String get ordNew => 'Yeni sipariş';

  @override
  String ordHave(String qty) {
    return 'Elde $qty';
  }

  @override
  String ordWay(String qty) {
    return 'Yolda $qty';
  }

  @override
  String ordOrdered(String qty) {
    return 'Daha önce sipariş edilen $qty';
  }

  @override
  String ordFill(String qty) {
    return '$qty miktarına kadar doldur';
  }

  @override
  String ordSold(String qty, String days) {
    return '$days içinde $qty satıldı';
  }

  @override
  String ordSoldInStock(String qty, String days) {
    return 'Stokta olduğu $days içinde $qty satıldı';
  }

  @override
  String ordOut(String n, String days) {
    return '$days içinde $n gün yoktu';
  }

  @override
  String get ordBelow => 'Sıfırın altında: önce sayın';

  @override
  String ordTo(String supplier) {
    return '$supplier siparişi';
  }

  @override
  String get ordChooseSupplier => 'Tedarikçiyi seçin';

  @override
  String get ordSendPrint => 'Gönder ya da yazdır';

  @override
  String get ordPrices => 'Siparişte fiyatları göster';

  @override
  String get ordPricesHint => 'Her ürünün son alış fiyatı';

  @override
  String get ordDiscardTitle => 'Sipariş kaydedilmeden çıkılsın mı?';

  @override
  String get ordDiscardText => 'Listede yaptığınız değişiklikler kaybolur.';

  @override
  String get ordDiscard => 'Çık';

  @override
  String get ordStay => 'Düzenlemeye devam et';

  @override
  String get ordRemove => 'Siparişten çıkar';

  @override
  String get ordErrEmpty => 'En az bir ürün ekleyin';

  @override
  String get ordEmpty => 'Siparişte henüz ürün yok';

  @override
  String ordSaved(String no) {
    return '$no numaralı sipariş kaydedildi';
  }

  @override
  String get ordNone => 'Burada sipariş yok';

  @override
  String get ordFilterOpen => 'Açık';

  @override
  String get ordFilterCancelled => 'İptal edilen';

  @override
  String get ordStateOpen => 'Henüz bir şey gelmedi';

  @override
  String get ordStatePartly => 'Bir kısmı geldi';

  @override
  String get ordStateReceived => 'Tamamı geldi';

  @override
  String get ordStateCancelled => 'İptal edildi';

  @override
  String get ordStateRest => 'Kalanı iptal edildi';

  @override
  String ordNumber(String no) {
    return 'Sipariş $no';
  }

  @override
  String get ordCancel => 'Siparişi iptal et';

  @override
  String get ordCancelRest => 'Kalanı iptal et';

  @override
  String get ordCancelText =>
      'Artık bu siparişten bir şey beklenmez. Gelenler olduğu gibi kalır. Bu işlem geri alınamaz.';

  @override
  String get ordKeep => 'Sipariş kalsın';

  @override
  String ordCame(String qty, String total) {
    return '$total siparişin $qty kadarı geldi';
  }

  @override
  String get ordDeliveries => 'Bu siparişten gelenler';

  @override
  String get ordPaperTitle => 'Sipariş';

  @override
  String ordPaperNo(String no) {
    return 'Sipariş no. $no';
  }

  @override
  String get ordPaperTotal => 'Tahmini toplam';

  @override
  String get ordUsualSupplier => 'Bu ürünün tedarikçisi';

  @override
  String get ordSupplierAuto => 'En son kimden alındıysa';

  @override
  String get ordQtyIn => 'Sipariş birimi';

  @override
  String get stkFillTo => 'Şu miktara kadar doldur';

  @override
  String get stkFillToHint =>
      '«Ne sipariş edilmeli» sayfası için. Boş bırakırsanız satışlardan hesaplanır.';

  @override
  String get stkFillToLess => 'Alt sınırdan küçük olamaz';

  @override
  String stkMinimumFill(String min, String fill) {
    return '$min · $fill miktarına kadar doldur';
  }

  @override
  String get expTitle => 'Süresi yaklaşanlar';

  @override
  String get expHint =>
      'Tahmindir: önce en eski malın satıldığı varsayılır. Her yer için ayrı değil, dükkânın tamamı için.';

  @override
  String get expNone => 'Bu süre içinde süresi dolan bir şey yok';

  @override
  String expWas(String date) {
    return '$date tarihinde doldu';
  }

  @override
  String expProbably(String qty) {
    return 'Yaklaşık $qty kaldı';
  }

  @override
  String expWorth(String amount) {
    return 'Değeri $amount';
  }

  @override
  String get expWhere => 'Nereden?';

  @override
  String get repTitle => 'Stok raporları';

  @override
  String get repSlow => 'Satılmayan mallar';

  @override
  String get repSlowHint => 'Stokta olup 30, 60 veya 90 gündür satılmayanlar';

  @override
  String get repExpiryHint =>
      'Son kullanma tarihi girilen mallar ve yaklaşık kalan miktar';

  @override
  String get repPurchases => 'Bir dönemin alışları';

  @override
  String get repPurchasesHint => 'Tedarikçiye, ürüne veya aya göre';

  @override
  String get repPrices => 'Bir ürünün alış fiyatları';

  @override
  String get repPricesHint => 'Her alış: kimden ve kaça';

  @override
  String get repOwed => 'Borçlarımız, süresine göre';

  @override
  String get repOwedHint => 'Her tedarikçi için ne zamandır ödenmediği';

  @override
  String get repPast => 'Geçmiş bir gündeki stok';

  @override
  String get repPastHint => 'O günün sonunda her üründen kaç tane vardı';

  @override
  String get repNotSoldFor => 'Satılmadığı süre';

  @override
  String get repNeverSold => 'Hiç satılmadı';

  @override
  String get repBySupplier => 'Tedarikçiye göre';

  @override
  String get repByProduct => 'Ürüne göre';

  @override
  String get repByMonth => 'Aya göre';

  @override
  String repPurchaseCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString alış',
      zero: 'Alış yok',
    );
    return '$_temp0';
  }

  @override
  String repSentBack(String amount) {
    return 'Geri gönderilen $amount';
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
      other: '$nString tanesinin fiyatı eksik',
    );
    return '$_temp0';
  }

  @override
  String get repPickProduct => 'Ürünü seçin';

  @override
  String get repPriceNone => 'Bu ürün henüz alınmadı';

  @override
  String repOverdue(String amount) {
    return 'Vadesi geçen: $amount';
  }

  @override
  String get repDay => 'Gün';

  @override
  String get repPastBefore =>
      'O gün stok henüz tutulmuyordu: görünenler eksiktir.';

  @override
  String repPastArchived(String date) {
    return '$date tarihinden önceki satışlar arşivlendi; daha eski bir günün stoku söylenemez.';
  }

  @override
  String repMovesArchived(String date) {
    return '$date tarihinden önceki satış ve iadeler arşivlendi, bu listede yok.';
  }

  @override
  String get repPastRates => 'Değerler bugünkü kurlarla';

  @override
  String get repColProduct => 'Ürün';

  @override
  String get repColQty => 'Miktar';

  @override
  String get repColUnit => 'Birim';

  @override
  String get repColValue => 'Değer';

  @override
  String get repColLastSale => 'Son satış';

  @override
  String get repColExpires => 'Son kullanma tarihi';

  @override
  String get repColSupplier => 'Tedarikçi';

  @override
  String get repColPurchases => 'Alış sayısı';

  @override
  String get repColBought => 'Alınan';

  @override
  String get repColReturned => 'Geri gönderilen';

  @override
  String get repColNet => 'Net';

  @override
  String get repColMonth => 'Ay';

  @override
  String get repColDate => 'Tarih';

  @override
  String get repColPrice => 'Fiyat';

  @override
  String get repColCurrency => 'Para birimi';

  @override
  String get repColCostOne => 'Birim maliyet';

  @override
  String get repColChange => 'Değişim';

  @override
  String get repColOverdue => 'Vadesi geçen';

  @override
  String get impTitle => 'Ürünleri Excel’den al';

  @override
  String get impIntro =>
      'Şablonu kaydedin, ürünlerinizi yazın, sonra dosyayı seçin. Ne olacağını görüp onaylamadan hiçbir şey değişmez.';

  @override
  String get impRuleMatch =>
      'Sizde zaten olan ürün barkodundan, kodundan veya adından bulunur.';

  @override
  String get impRuleEmpty =>
      'Boş hücre, var olan üründe hiçbir şeyi değiştirmez.';

  @override
  String get impRuleStock =>
      'Açılış stoku yalnızca henüz sayılmamış ürüne, ürünün kendi birimiyle yazılır.';

  @override
  String impRuleNew(String unit, String currency) {
    return 'Yeni ürün için ad ve fiyat gerekir. Birim yoksa «$unit», para birimi yoksa «$currency» kullanılır.';
  }

  @override
  String get impRulePackage =>
      'Paket: birimi, içinde ürün biriminden kaç tane olduğu, varsa barkodu ve fiyatı.';

  @override
  String get impTemplate => 'Şablonu kaydet';

  @override
  String get impPick => 'Dosyayı seç';

  @override
  String get impReading => 'Dosya okunuyor…';

  @override
  String get impErrOld =>
      'Bu eski bir Excel dosyası ya da parola korumalı. Parolasız .xlsx olarak kaydedin.';

  @override
  String get impErrNot => 'Bu bir Excel dosyası değil ya da bozuk.';

  @override
  String get impErrLarge => 'Dosya çok büyük. Daha küçük dosyalara bölün.';

  @override
  String impErrRows(String n, String max) {
    return 'Dosyada $n satır var; bir kerede en çok $max satır alınabilir. Dosyayı bölün.';
  }

  @override
  String get impErrHeader =>
      'Sütun başlıkları bulunamadı. Şablondaki başlıkları olduğu gibi kullanın.';

  @override
  String get impErrEmpty => 'Bu dosyada ürün yok';

  @override
  String impCountNew(String count) {
    return 'Yeni ($count)';
  }

  @override
  String impCountUpdate(String count) {
    return 'Değişen ($count)';
  }

  @override
  String impCountSame(String count) {
    return 'Aynı kalan ($count)';
  }

  @override
  String impCountError(String count) {
    return 'Hatalı ($count)';
  }

  @override
  String get impCreate => 'Yeni ürünleri ekle';

  @override
  String get impUpdate => 'Var olan ürünleri değiştir';

  @override
  String get impSkipHint => 'Kapatılırsa bu satırlar atlanır.';

  @override
  String impIgnored(String names) {
    return 'Tanınmayan ve okunmayan sütunlar: $names';
  }

  @override
  String impNewGroups(String names) {
    return 'Eklenecek gruplar: $names';
  }

  @override
  String impNewSuppliers(String names) {
    return 'Eklenecek tedarikçiler: $names';
  }

  @override
  String impAndMore(String names, String n) {
    return '$names ve $n tane daha';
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
          '$nString satırda hata var; alınmayacak. Dosyada düzeltip dosyayı yeniden seçin.',
    );
    return '$_temp0';
  }

  @override
  String impRow(String n) {
    return 'Satır $n';
  }

  @override
  String get impOnAgain => 'Kapatılmıştı, yeniden açılacak';

  @override
  String get impStockKept => 'Zaten sayılmış: stoku olduğu gibi kalır';

  @override
  String impStart(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString ürünü al',
    );
    return '$_temp0';
  }

  @override
  String get impNothing => 'Alınacak bir şey yok';

  @override
  String get impSureText =>
      'Bu sırada satışa devam edebilir, sonra tamamını geri alabilirsiniz.';

  @override
  String get impSureOld => 'Önceki alım artık geri alınamaz.';

  @override
  String impRunning(String done, String total) {
    return 'Alınıyor: $done / $total';
  }

  @override
  String impUndoing(String left) {
    return 'Geri alınıyor: $left kaldı';
  }

  @override
  String get impMeanwhile =>
      'Satışa devam edebilirsiniz. Uygulamayı kapatmayın.';

  @override
  String get impDone => 'Alım tamamlandı';

  @override
  String get impLast => 'Son alım';

  @override
  String impStopped(String done, String total) {
    return 'Alım $done / $total satırda durdu';
  }

  @override
  String get impUndoStopped => 'Geri alma tamamlanmadan durdu';

  @override
  String get impResume => 'Almaya devam et';

  @override
  String get impUndo => 'Alımın tamamını geri al';

  @override
  String get impUndoResume => 'Geri almaya devam et';

  @override
  String get impUndoText =>
      'Yeni ürünler silinir. Stoku veya satışı olanlar silinmez, kapatılır. Değiştirilenler eski hâline döner; sonradan sizin değiştirdikleriniz kalır.';

  @override
  String get impUndone => 'Alım geri alındı';

  @override
  String get impFailedText =>
      'İşlem durdu. Şimdiye kadar alınanlar duruyor. Devam edebilir ya da geri alabilirsiniz.';

  @override
  String get impBadName => 'Ad eksik';

  @override
  String get impBadPrice => 'Fiyat eksik';

  @override
  String impBadNumber(String column, String text) {
    return '$column: «$text» geçerli bir sayı değil';
  }

  @override
  String impBadUnit(String column, String text) {
    return '$column: «$text» diye bir birim yok';
  }

  @override
  String impBadCurrency(String column, String text) {
    return '$column: «$text» diye bir para birimi yok';
  }

  @override
  String impBarcodeTwice(String text, String row) {
    return '$text barkodu dosyada iki kez var (satır $row)';
  }

  @override
  String impCodeTwice(String text, String row) {
    return '$text kodu dosyada iki kez var (satır $row)';
  }

  @override
  String impNameTwice(String row) {
    return 'Ad dosyada iki kez var (satır $row)';
  }

  @override
  String impProductTwice(String row) {
    return 'Bu, $row. satırdaki ürünün aynısı';
  }

  @override
  String impBarcodeTaken(String text, String name) {
    return '$text barkodu başka bir ürünün: «$name»';
  }

  @override
  String impCodeTaken(String text, String name) {
    return '$text kodu başka bir ürünün: «$name»';
  }

  @override
  String impBarcodeDiffers(String barcode) {
    return 'Bu adda, barkodu $barcode olan bir ürününüz var. Adı veya barkodu değiştirin.';
  }

  @override
  String get impNameAmbiguous =>
      'Bu adda birden çok ürününüz var. Barkodu veya kodu yazın.';

  @override
  String impUnitDiffers(String name) {
    return 'Bu ürünün birimi «$name». Alım bunu değiştirmez.';
  }

  @override
  String impCurrencyDiffers(String column, String name) {
    return '$column: bu ürünün fiyatları $name cinsinden. Alım bunu değiştirmez.';
  }

  @override
  String impPackageUnitMissing(String column) {
    return '$column: paketin birimi eksik';
  }

  @override
  String impPackageUnitTwice(String column, String text) {
    return '$column: «$text» ürünün kendi birimi ya da iki kez yazılmış';
  }

  @override
  String impPackageFactorMissing(String column, String text) {
    return '$column: «$text» içinde kaç tane var? Eksik';
  }

  @override
  String impTooManyPackages(String n) {
    return 'Bir üründe olabilecekten çok paket ($n)';
  }

  @override
  String impNotGoods(String column) {
    return '$column: bu ürünün stoku tutulmuyor (hizmet, kart ya da stok takibi kapalı)';
  }

  @override
  String get impColCode => 'Kod';

  @override
  String get impColName => 'Ürün adı';

  @override
  String get impColBarcode => 'Barkod';

  @override
  String get impColUnit => 'Birim';

  @override
  String get impColPrice => 'Fiyat';

  @override
  String get impColCurrency => 'Para birimi';

  @override
  String get impColCost => 'Maliyet';

  @override
  String get impColCostCurrency => 'Maliyet para birimi';

  @override
  String get impColGroup => 'Grup';

  @override
  String get impColSupplier => 'Tedarikçi';

  @override
  String impColPackageUnit(String n) {
    return 'Paket $n';
  }

  @override
  String impColPackageFactor(String n) {
    return 'Paket $n içeriği';
  }

  @override
  String impColPackageBarcode(String n) {
    return 'Paket $n barkodu';
  }

  @override
  String impColPackagePrice(String n) {
    return 'Paket $n fiyatı';
  }

  @override
  String impColStock(String place) {
    return 'Stok: $place';
  }

  @override
  String get impSheet => 'Ürünler';

  @override
  String get impSheetHelp => 'Açıklama';

  @override
  String get impHelpUnits => 'Birimler';

  @override
  String get impHelpCurrencies => 'Para birimleri';

  @override
  String get impPinReason => 'Ürünleri almak için PIN girin.';

  @override
  String impUndoneMany(String deleted, String off, String restored) {
    return '$deleted silindi · $off kapatıldı · $restored geri alındı';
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
      other: '$nString ürün sonradan değiştirildi ve bu değişiklikler kaldı',
    );
    return '$_temp0';
  }
}
