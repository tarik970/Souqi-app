import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/domain/models/voucher.dart';

/// A line of EVERY action the log knows, with the longest names and the
/// largest amounts a real shop has, and what was before and after — for the
/// tests that look whether it all fits. The newest line last.
Future<void> busyActivityLog(AppDatabase database, {int? cashierId}) async {
  final audit = AuditRepository(database.db);
  const customer = 'عبد الرحمن عبد اللطيف الحموي وأولاده للتجارة';
  const product = 'Zeytinyağlı doğal sabun, 12 adet, hediyelik kutuda';
  for (final action in AuditAction.values) {
    await audit.log(
      action,
      productName: product,
      amountMinor: 987654321,
      details: {
        'invoice_no': 1234567,
        'customer': customer,
        'user': 'Muhammed Abdülkadir Şekeroğlu',
        'supplier': 'Al-Baraka for trade and distribution, Damascus',
        'reason': 'The customer brought it back, it was scratched on one side',
        'note': 'مرتجع بسبب عيب في التصنيع بعد مراجعة الزبون مرتين',
        'amount': 987654321,
        'currency': 'SYP',
        'from': 123456789,
        'to': 987654321,
        'discount_bp': 2550,
        'attempts': 4,
        'items': 37,
        'device_name': 'Counter by the back door, upstairs',
      },
    );
  }
  await audit.log(
    AuditAction.customerEdit,
    details: {
      'customer': customer,
      'changes': {
        'name': [customer, '$customer 2'],
        'phone': ['0944 123 456', '0933 111 222'],
        'credit_limit_base_minor': [null, 500000000],
        'address': [
          'شارع الثورة، بناء الحمراء، الطابق الثالث، مقابل الجامع الكبير',
          'Atatürk Bulvarı No: 145/7, Çankaya, Ankara — arka giriş',
        ],
      },
    },
  );
  // Enough of each for an alert.
  for (var i = 0; i < 4; i++) {
    await audit.log(AuditAction.invoiceVoid,
        amountMinor: 987654321, details: {'invoice_no': 100 + i});
    await audit.log(AuditAction.pinFailed, details: {
      'user': 'Muhammed Abdülkadir Şekeroğlu',
      'attempts': i + 1,
    });
    await audit.log(AuditAction.saleBelowCost,
        productName: product,
        details: {'invoice_no': 100 + i, 'amount': -123456789});
  }
  await audit.log(AuditAction.shiftClose, amountMinor: -987654321, details: {
    'user': 'Muhammed Abdülkadir Şekeroğlu',
    'shift_no': 12,
    'counted': {'SYP': 123456789, 'USD': 1234567},
  });
}
