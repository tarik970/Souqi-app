import 'dart:io';

import 'package:flutter/services.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/text/app_fonts.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/legal_settings.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:souqi/features/debts/debt_papers.dart';

/// A TURKISH SHOP, for the tests of what a Turkish customer is handed (app
/// 1.1.1): a wholesaler in Kadıköy that sells in lira, prints Turkish
/// papers, shows the KDV and has filled in its tax identity. Every name in
/// it carries the letters Turkish adds to the Latin alphabet.

/// 1 TRY = 1 (the base currency), two decimals, the lira sign.
final lira = Currency(
  code: 'TRY',
  nameAr: 'ليرة تركية',
  nameEn: 'Turkish Lira',
  symbol: '₺',
  decimalPlaces: 2,
  rate: RateFraction.one,
  rateUpdatedAt: DateTime.utc(2026),
);

/// 1 USD = 40 TRY.
final dollar = Currency(
  code: 'USD',
  nameAr: 'دولار أمريكي',
  nameEn: 'US Dollar',
  symbol: r'$',
  decimalPlaces: 2,
  rate: const RateFraction(40, 1),
  rateUpdatedAt: DateTime.utc(2026),
  sortOrder: 1,
);

final turkishCurrencies = {'TRY': lira, 'USD': dollar};

const turkishShopName = 'Işık Toptan Gıda';

/// The shop's tax identity, all five fields.
const turkishIdentity = LegalSettings(
  taxNumber: '1234567890',
  taxOffice: 'Kadıköy',
  mersisNo: '0123456789012345',
  tradeRegistryNo: '98765',
  address: 'Çarşı Cad. No: 5, Kadıköy / İstanbul',
);

/// Turkish papers with every built-in default: the titles, the legal
/// footer, no tax.
const turkishSettings = InvoiceSettings(
  language: 'tr',
  shopName: turkishShopName,
  headerText: 'Tel: 0216 555 44 33',
  footerText: 'Teşekkür ederiz, yine bekleriz',
);

/// The same shop with its identity printed and the KDV shown (prices
/// include it, 20 % unless the product says otherwise).
final turkishTaxSettings = turkishSettings.copyWith(
  legal: turkishIdentity.copyWith(tax: const TaxConfig(enabled: true)),
);

/// A sale of 2 × 1.250,50 ₺ (20 %), 3 × 12,50 ₺ of bread (1 %) and half a
/// kilo at 99,90 ₺ (10 %): 2.588,45 ₺.
Invoice turkishInvoice({
  TaxConfig tax = TaxConfig.off,
  Discount? discount,
  int invoiceNo = 152,
  String? customerName = 'Şükrü Öztürk',
}) {
  final ctx = CurrencyContext.of(
    [lira, dollar],
    baseCode: 'TRY',
    tax: tax,
  );
  final cart = const Cart()
      .add(const CartLine(
        name: 'Çay 500 g (İthal)',
        code: '101',
        unitName: 'Koli',
        unitPriceMinor: 125050,
        priceCurrencyCode: 'TRY',
        qtyThousandths: 2000,
      ))
      .add(const CartLine(
        name: 'Köy ekmeği',
        unitName: 'Adet',
        unitPriceMinor: 1250,
        priceCurrencyCode: 'TRY',
        qtyThousandths: 3000,
        taxRateBp: 100,
      ))
      .add(const CartLine(
        name: 'Süzme yoğurt',
        unitName: 'kg',
        unitPriceMinor: 9990,
        priceCurrencyCode: 'TRY',
        qtyThousandths: 500,
        taxRateBp: 1000,
      ))
      .withDiscount(discount);
  return Invoice.fromCart(
    cart: cart,
    ctx: ctx,
    createdAt: DateTime(2026, 11, 24, 14, 35),
    customerId: customerName == null ? null : 1,
    customerName: customerName,
    customerPhone: customerName == null ? null : '0532 111 22 33',
    customerAddress:
        customerName == null ? null : 'Bağdat Cad. 12, Kadıköy / İstanbul',
  ).copyWith(invoiceNo: invoiceNo);
}

/// One box of tea of invoice 152 taken back for cash.
InvoiceReturn turkishReturn() => InvoiceReturn(
      id: 5,
      returnNo: 12,
      invoiceId: 3,
      invoiceNo: 152,
      createdAt: DateTime(2026, 11, 27, 16, 30),
      currencyCode: 'TRY',
      baseCurrencyCode: 'TRY',
      rate: RateFraction.one,
      refundMinor: 125050,
      refundBaseMinor: 125050,
      method: RefundMethod.cash,
      cashMinor: 125050,
      debtMinor: 0,
      creditMinor: 0,
      reason: 'Koli ezilmiş',
      customerId: 1,
      customerName: 'Şükrü Öztürk',
      customerPhone: '0532 111 22 33',
      items: const [
        InvoiceReturnItem(
          id: 1,
          invoiceItemId: 1,
          productName: 'Çay 500 g (İthal)',
          productCode: '101',
          kind: ProductKind.goods,
          unitName: 'Koli',
          qtyThousandths: 1000,
          grossMinor: 125050,
          refundMinor: 125050,
        ),
      ],
    );

/// A payment of 1.250,50 ₺ against a balance of 5.000,00 ₺.
ReceiptData turkishReceipt({int? reversedById}) => ReceiptData(
      payment: DebtEntry(
        id: 9,
        customerId: 1,
        type: DebtEntryType.payment,
        direction: -1,
        amountBaseMinor: 125050,
        paymentMethod: PaymentMethod.cash,
        receiptNo: 37,
        balanceBeforeBaseMinor: 500000,
        note: 'Kasım ayı için',
        createdAt: DateTime(2026, 11, 25, 14, 35),
        recordedAt: DateTime(2026, 11, 25, 14, 35),
        reversedById: reversedById,
      ),
      customerName: 'Şükrü Öztürk',
      customerPhone: '0532 111 22 33',
      customerAddress: 'Bağdat Cad. 12, Kadıköy / İstanbul',
      baseCurrencyCode: 'TRY',
    );

/// November: 1.500,00 ₺ brought forward, an invoice of 800,00 ₺ and a
/// payment of 300,50 ₺.
StatementData turkishStatement() {
  DebtEntry entry(int id, bool debit, int amount, int day) => DebtEntry(
        id: id,
        customerId: 1,
        type: debit ? DebtEntryType.debt : DebtEntryType.payment,
        direction: debit ? 1 : -1,
        amountBaseMinor: amount,
        invoiceNo: debit ? 152 : null,
        receiptNo: debit ? null : 37,
        createdAt: DateTime(2026, 11, day),
        recordedAt: DateTime(2026, 11, day),
      );
  return StatementData(
    statement: AccountStatement(
      from: DateTime(2026, 11),
      to: DateTime(2026, 12),
      openingBalanceBaseMinor: 150000,
      lines: [
        LedgerLine(
          entry: entry(1, true, 80000, 5),
          balanceAfterBaseMinor: 230000,
        ),
        LedgerLine(
          entry: entry(2, false, 30050, 6),
          balanceAfterBaseMinor: 199950,
        ),
      ],
    ),
    customerName: 'Şükrü Öztürk',
    customerPhone: '0532 111 22 33',
    customerAddress: 'Bağdat Cad. 12, Kadıköy / İstanbul',
    baseCurrencyCode: 'TRY',
    printedAt: DateTime(2026, 11, 25, 16),
  );
}

ByteData _font(String asset) =>
    ByteData.sublistView(File(asset).readAsBytesSync());

/// Loads Tajawal and Barlow, so a widget test draws the letters the phone
/// draws (the test font draws a square for every letter, Turkish or not).
Future<void> loadAppFonts() async {
  for (final (family, assets) in [
    (
      arabicFontFamily,
      [
        FontAssets.arabicRegular,
        FontAssets.arabicMedium,
        FontAssets.arabicBold,
      ]
    ),
    (
      latinFontFamily,
      [FontAssets.latinRegular, FontAssets.latinMedium, FontAssets.latinBold]
    ),
  ]) {
    final loader = FontLoader(family);
    for (final asset in assets) {
      loader.addFont(Future.value(_font(asset)));
    }
    await loader.load();
  }
}
