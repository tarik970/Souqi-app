// Reads a REVIEWED translations file back into lib/l10n/app_tr.arb.
//
// The round-trip:
//   1. Settings → About → "Export translations" (a debug build) shares
//      souqi-translations.csv: key, ar, en, tr.
//   2. The reviewer corrects the "tr" column in a spreadsheet program and
//      saves the file again (CSV; UTF-8).
//   3. This script puts the corrected Turkish back:
//
//        dart run tool/import_translations.dart path\to\souqi-translations.csv
//
//      then, as after any change to an ARB file:
//
//        flutter gen-l10n
//        dart run tool/gen_translation_table.dart
//        flutter test test/l10n
//
// A correction that would break the app — a lost or renamed {placeholder},
// an unbalanced brace — is NOT taken: it is listed, the old text stays, and
// the script ends with exit code 1 so it cannot be missed. Keys the app
// does not have are listed too. Only the "tr" column is ever read: the
// Arabic and English columns are there for the reviewer to compare with.
//
// `--dry-run` reports what would change without writing the file.
import 'dart:convert';
import 'dart:io';

import 'package:souqi/core/l10n/translations_csv.dart';

const _enPath = 'lib/l10n/app_en.arb';
const _trPath = 'lib/l10n/app_tr.arb';

void main(List<String> args) {
  final dryRun = args.contains('--dry-run');
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.length != 1) {
    stderr.writeln('usage: dart run tool/import_translations.dart '
        '[--dry-run] <reviewed.csv>');
    exit(64);
  }
  final file = File(paths.single);
  if (!file.existsSync()) {
    stderr.writeln('No such file: ${file.path}');
    exit(66);
  }
  final String csv;
  try {
    csv = utf8.decode(file.readAsBytesSync());
  } on FormatException {
    stderr.writeln('${file.path} is not UTF-8. Save it from the spreadsheet '
        'program as "CSV UTF-8" and run this again.');
    exit(65);
  }

  final TranslationImport result;
  try {
    result = importTranslationsCsv(
      csv: csv,
      enArb: File(_enPath).readAsStringSync(),
      trArb: File(_trPath).readAsStringSync(),
    );
  } on FormatException catch (error) {
    stderr.writeln('Cannot read ${file.path}: ${error.message}');
    exit(65);
  }

  stdout.writeln('${result.changed.length} Turkish text(s) '
      '${dryRun ? 'would be changed' : 'changed'}.');
  for (final key in result.changed) {
    stdout.writeln('  ~ $key');
  }
  if (result.unknownKeys.isNotEmpty) {
    stdout.writeln('${result.unknownKeys.length} key(s) the app does not '
        'have (ignored):');
    for (final key in result.unknownKeys) {
      stdout.writeln('  ? $key');
    }
  }
  if (result.rejected.isNotEmpty) {
    stderr.writeln('${result.rejected.length} correction(s) NOT taken — the '
        'old text stays:');
    result.rejected.forEach((key, why) => stderr.writeln('  ! $key: $why'));
  }
  if (!dryRun && result.changed.isNotEmpty) {
    File(_trPath).writeAsStringSync(result.arb);
    stdout.writeln('$_trPath written. Now run: flutter gen-l10n && '
        'dart run tool/gen_translation_table.dart');
  }
  if (result.rejected.isNotEmpty) exit(1);
}
