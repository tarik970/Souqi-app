import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/providers.dart';

import '../dialogs_close_test.dart' as dialogs;
import '../translated_text.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'landscape_kit.dart';

/// EVERY DIALOG, SHEET AND PAGE OF THE APP ON A PHONE HELD SIDEWAYS.
///
/// The list is the one of test/features/dialogs_close_test.dart — a dialog
/// added there is looked at here with nothing more to write. Each one is
/// opened exactly as there (upright, in English: that is how its steps find
/// their buttons), and then the phone is turned: both phones, both font
/// sizes, the keyboard up and down where it has a text field, and the
/// language changed to Arabic and Turkish while it is open — see
/// [checkSideways] for what fails.
///
/// The list is long, so it is cut into [of] parts, one test file each
/// (`dialogs_sideways_1_test.dart` …): a part stays a few minutes.
void sidewaysDialogs({required int part, required int of}) {
  setUpAll(loadAppFonts);

  dialogs.dialogMatrixUse = dialogs.DialogMatrixUse(
    app: (home) => SidewaysApp(home: home),
    run: (targets, open) {
      for (var i = 0; i < targets.length; i++) {
        if (i * of ~/ targets.length != part) continue;
        final target = targets[i];
        testWidgets('sideways: ${target.name}', (tester) async {
          resetSidewaysAtEnd(tester);
          await open(tester, target);

          final problems = SidewaysProblems();
          final container = ProviderScope.containerOf(
            tester.element(find.byType(SidewaysApp)),
          );
          for (final language in sidewaysLanguages) {
            if (language != 'en') {
              testLanguage = language;
              await tester.runAsync(
                () => container
                    .read(appLocaleProvider.notifier)
                    .set(Locale(language)),
              );
              await sidewaysSettle(tester, 4);
              collectExceptions(tester, problems, 'changed to $language');
            }
            await checkSideways(
              tester,
              problems,
              language: language,
              everyPhone: language == sidewaysLanguages.first,
            );
          }
          await sidewaysRest(tester);
          problems.expectNone();
        });
      }
    },
  );
  dialogs.main();
}
