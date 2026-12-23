import '../../core/format/series_number.dart';
import '../../core/utils/normalize.dart';

/// WHAT A LINE OF THE ACTIVITY LOG IS FOUND BY (app 2.0.4): the columns
/// `audit_log.search` and `audit_log.amount_minor`, worked out from the line's
/// own facts — the same on every device, for a line written now and for one
/// from before version 16 (the migration fills them with this).
abstract final class ActivityIndex {
  /// The keys of a line's facts that hold the STORED number of a document.
  static const Set<String> numberKeys = {
    'invoice_no',
    'return_no',
    'receipt_no',
    'shift_no',
  };

  /// The numbers another way of writing a document has: "B-17".
  static const Set<String> _writtenNumberKeys = {'doc', 'other_doc'};

  /// The facts a person looks a line up by. (Not the technical words: a
  /// currency, a permission, how something was paid.)
  static const Set<String> _textKeys = {
    'customer',
    'name',
    'new_name',
    'old_name',
    'product',
    'user',
    'closed_by',
    'approved_by',
    'supplier',
    'reason',
    'note',
    'device',
    'device_name',
    'account',
    'shop',
    'file',
    'kept',
    'merged',
    'role',
    'category',
    'package',
    'location_name',
    'from_name',
    'to_name',
  };

  static const int _maxLength = 240;

  /// The text of a line, ready for a LIKE: names as `normalizeName` writes
  /// them, document numbers as "#17 " — so that 17 does not find 170.
  static String? searchText(Map<String, Object?> details, {String? product}) {
    final out = StringBuffer();
    void add(Object? value) {
      if (value is List) return value.forEach(add);
      if (value is! String || value.isEmpty || out.length > _maxLength) return;
      final text = normalizeName(value);
      if (text.isNotEmpty) out.write('$text ');
    }

    for (final MapEntry(:key, :value) in details.entries) {
      if (value is int && numberKeys.contains(key)) {
        out.write('#${seriesNumberOf(value)} ');
      } else if (value is String && _writtenNumberKeys.contains(key)) {
        final digits = RegExp(r'\d+$').stringMatch(value);
        if (digits != null) out.write('#${int.tryParse(digits) ?? digits} ');
      }
    }
    add(product);
    for (final key in _textKeys) {
      if (details[key] != product) add(details[key]);
    }
    // What a field was and what it is.
    if (details['changes'] case final Map<Object?, Object?> changes) {
      changes.values.forEach(add);
    }
    if (out.isEmpty) return null;
    final text = out.toString();
    return text.length > _maxLength ? text.substring(0, _maxLength) : text;
  }

  /// The words a person types; every one of them must be found.
  static List<String> words(String typed) => [
        for (final word in normalizeName(typed).split(' '))
          if (word.isNotEmpty) word,
      ];

  /// The number of a document [word] can be, else null.
  static String? documentOf(String word) {
    final match = RegExp(r'^(?:#|[a-z0-9]{1,4}-)?(\d{1,12})$').firstMatch(word);
    final digits = match?.group(1);
    return digits == null ? null : '${int.parse(digits)}';
  }

  /// The amount of a line in the BASE currency, where its facts name one:
  /// the total of a sale, a payment, what a drawer was short of (below 0).
  /// An amount in another currency says nothing here.
  static int? amount(Map<String, Object?> details, {String? baseCurrency}) {
    for (final key in const [
      'amount',
      'total',
      'difference_base',
      'amount_base',
    ]) {
      if (details[key] case final int value) return value;
    }
    if (baseCurrency != null && details['currency'] == baseCurrency) {
      for (final key in const ['cash_amount', 'to']) {
        if (details[key] case final int value) return value;
      }
    }
    return null;
  }
}
