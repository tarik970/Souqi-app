import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/platform/external_action_bridge.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/demo/demo_marks.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';

/// DEMO MODE ON THE PAPERS (app 1.2.0): everything printed or shared out of
/// a demo says DEMO — the thermal invoice and its card slips, the papers of
/// the debt ledger and the returns (one frame), the A4 documents, and every
/// text handed to WhatsApp or the share sheet — in the paper's language,
/// and nothing of it outside a demo.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  const mark = ValueKey('paper-demo-mark');
  const line = ValueKey('paper-demo-line');

  /// The word in the box, and the line at the foot of the paper.
  const lines = {
    'en': 'Demo mode — not a real document',
    'ar': 'وضع العرض — ليس مستنداً حقيقياً',
    'tr': 'Demo modu — gerçek belge değildir',
  };

  InvoiceSettings settingsIn(String language, {bool demo = true}) =>
      InvoiceSettings(
        language: language,
        shopName: 'Hope Store',
        footerText: 'Thank you',
      ).copyWith(demoNotice: demo);

  Future<void> pumpPaper(
    WidgetTester tester,
    InvoiceSettings settings,
    Widget paper,
  ) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: settings.printableDots.toDouble(),
            child: paper,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  String textOf(WidgetTester tester, Finder finder) {
    final text = tester.widget<Text>(
      find.descendant(of: finder, matching: find.byType(Text)).evaluate().isEmpty
          ? finder
          : find.descendant(of: finder, matching: find.byType(Text)).first,
    );
    return text.data ?? text.textSpan!.toPlainText();
  }

  group('the thermal invoice', () {
    for (final language in lines.keys) {
      testWidgets('says DEMO on top and at the foot ($language)',
          (tester) async {
        final settings = settingsIn(language);
        await pumpPaper(
          tester,
          settings,
          InvoiceView(
            invoice: crossCurrencyInvoice(customerName: 'Ahmad'),
            settings: settings,
            currencies: testCurrencies,
          ),
        );
        expect(find.byKey(mark), findsOneWidget);
        expect(textOf(tester, find.byKey(mark)), 'DEMO');
        expect(find.byKey(line), findsOneWidget);
        expect(textOf(tester, find.byKey(line)), lines[language]);
        // On top of the paper, above the first line of the sale; the line
        // under everything else.
        final paper = tester.getRect(find.byType(InvoiceView));
        expect(
          tester.getRect(find.byKey(mark)).center.dy,
          lessThan(paper.top + paper.height / 3),
        );
        expect(
          tester.getRect(find.byKey(line)).center.dy,
          greaterThan(paper.top + paper.height * 2 / 3),
        );
        // As wide as the paper allows: nothing is cut off at its edges.
        expect(tester.getRect(find.byKey(mark)).left, greaterThanOrEqualTo(0));
        expect(
          tester.getRect(find.byKey(mark)).right,
          lessThanOrEqualTo(settings.printableDots.toDouble()),
        );
      });
    }

    testWidgets('a copy made in a demo carries both marks', (tester) async {
      final settings = settingsIn('en');
      await pumpPaper(
        tester,
        settings,
        InvoiceView(
          invoice: sypInvoice(),
          settings: settings,
          currencies: testCurrencies,
          isCopy: true,
        ),
      );
      expect(find.byKey(mark), findsOneWidget);
      expect(find.byType(PaperCopyMark), findsNWidgets(2));
    });

    testWidgets('a paper out of an archive file carries ARCHIVE and DEMO',
        (tester) async {
      const archive = ValueKey('paper-archive-mark');
      final settings = settingsIn('en');
      await pumpPaper(
        tester,
        settings,
        InvoiceView(
          invoice: sypInvoice().copyWith(fromArchive: true),
          settings: settings,
          currencies: testCurrencies,
          isCopy: true,
        ),
      );
      expect(find.byKey(archive), findsOneWidget);
      expect(find.byKey(mark), findsOneWidget);
      expect(find.byKey(line), findsOneWidget);
      // One under the other, neither over the other.
      expect(
        tester
            .getRect(find.byKey(archive))
            .overlaps(tester.getRect(find.byKey(mark))),
        isFalse,
      );

      await pumpPaper(
        tester,
        settings,
        PaperFrame(
          settings: settings,
          logo: null,
          padding: const EdgeInsets.symmetric(vertical: 8),
          isCopy: true,
          archived: true,
          title: 'Receipt',
          builder: (style) => const [Text('the body of the paper')],
        ),
      );
      expect(find.byKey(archive), findsOneWidget);
      expect(find.byKey(mark), findsOneWidget);
      expect(find.byKey(line), findsOneWidget);
      expect(
        tester
            .getRect(find.byKey(archive))
            .overlaps(tester.getRect(find.byKey(mark))),
        isFalse,
      );
    });

    testWidgets('the demo line stands in for the trial line, never beside it',
        (tester) async {
      final settings = settingsIn('en').copyWith(trialNotice: true);
      await pumpPaper(
        tester,
        settings,
        InvoiceView(
          invoice: sypInvoice(),
          settings: settings,
          currencies: testCurrencies,
        ),
      );
      expect(find.byKey(line), findsOneWidget);
    });

    testWidgets('outside a demo there is nothing of it', (tester) async {
      for (final language in lines.keys) {
        final settings = settingsIn(language, demo: false);
        await pumpPaper(
          tester,
          settings,
          InvoiceView(
            invoice: sypInvoice(),
            settings: settings,
            currencies: testCurrencies,
          ),
        );
        expect(find.byKey(mark), findsNothing);
        expect(find.byKey(line), findsNothing);
        expect(find.textContaining('DEMO'), findsNothing);
      }
    });

    test('the flag is never stored with the invoice settings', () {
      final stored = settingsIn('en').toMap();
      expect(stored.values.join(' '), isNot(contains('demo')));
      expect(stored.keys.join(' ').toLowerCase(), isNot(contains('demo')));
      expect(InvoiceSettings.fromMap(stored).demoNotice, isFalse);
    });
  });

  group('the other thermal papers', () {
    testWidgets('a card slip says DEMO', (tester) async {
      for (final demo in [true, false]) {
        final settings = settingsIn('en', demo: demo);
        await pumpPaper(
          tester,
          settings,
          CodeSlipView(
            invoice: sypInvoice(),
            code: const InvoiceCode(
              id: 1,
              productName: 'Card 5000',
              code: '1234 5678 9012',
              masked: '•••• 9012',
            ),
            settings: settings,
          ),
        );
        expect(find.byKey(mark), demo ? findsOneWidget : findsNothing);
        if (demo) expect(textOf(tester, find.byKey(mark)), 'DEMO');
      }
    });

    for (final language in lines.keys) {
      testWidgets(
          'the frame of returns, receipts and statements says DEMO '
          '($language)', (tester) async {
        for (final demo in [true, false]) {
          final settings = settingsIn(language, demo: demo);
          await pumpPaper(
            tester,
            settings,
            PaperFrame(
              settings: settings,
              logo: null,
              padding: const EdgeInsets.symmetric(vertical: 8),
              isCopy: false,
              title: 'Receipt',
              builder: (style) => const [Text('the body of the paper')],
            ),
          );
          expect(find.text('the body of the paper'), findsOneWidget);
          expect(find.byKey(mark), demo ? findsOneWidget : findsNothing);
          expect(find.byKey(line), demo ? findsOneWidget : findsNothing);
          if (demo) {
            expect(textOf(tester, find.byKey(mark)), 'DEMO');
            expect(textOf(tester, find.byKey(line)), lines[language]);
            expect(
              tester.getRect(find.byKey(mark)).bottom,
              lessThanOrEqualTo(
                tester.getRect(find.text('the body of the paper')).top,
              ),
            );
            expect(
              tester.getRect(find.byKey(line)).top,
              greaterThanOrEqualTo(
                tester.getRect(find.text('the body of the paper')).bottom,
              ),
            );
          }
        }
      });
    }
  });

  group('the printed bitmap', () {
    late AppDatabase database;

    Future<T> real<T extends Object>(
      WidgetTester tester,
      Future<T> Function() action,
    ) async {
      final result = await tester.runAsync(action);
      if (result == null) throw StateError('runAsync returned no result');
      return result;
    }

    testWidgets(
        'what goes to the printer and to the share sheet out of a demo is '
        'the paper WITH the mark and the line', (tester) async {
      database = await real(tester, openTestDb);
      await tester.runAsync(
        () => database.db.insert(
          'settings',
          {
            'key': SettingsKeys.invoiceLanguage,
            'value': 'tr',
            'updated_at': 0,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        ),
      );
      ProviderContainer scope({required bool demo}) {
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            demoModeProvider.overrideWithValue(demo),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      addTearDown(database.close);
      final plain = scope(demo: false);
      final demo = scope(demo: true);
      expect(
        (await real(tester, () => plain.read(invoiceRenderContextProvider.future)))
            .settings
            .demoNotice,
        isFalse,
      );
      final context = await real(
        tester,
        () => demo.read(invoiceRenderContextProvider.future),
      );
      expect(context.settings.demoNotice, isTrue);
      expect(context.settings.language, 'tr');

      final invoice = sypInvoice();
      final printedPlain = await real(
        tester,
        () => plain.read(invoiceOutputProvider).renderForPrinter(invoice),
      );
      final printedDemo = await real(
        tester,
        () => demo.read(invoiceOutputProvider).renderForPrinter(invoice),
      );
      expect(printedDemo.width, printedPlain.width);
      // The box on top and the line at the foot: two more rows of text.
      final base = context.settings.baseFontSize;
      expect(printedDemo.height, greaterThan(printedPlain.height + 2 * base));

      // The same paper is what is shared.
      final sharedPlain = await real(
        tester,
        () => plain.read(invoiceOutputProvider).sharePng(invoice),
      );
      final sharedDemo = await real(
        tester,
        () => demo.read(invoiceOutputProvider).sharePng(invoice),
      );
      expect(sharedDemo.length, isNot(sharedPlain.length));
    });
  });

  group('the A4 documents', () {
    A4Context contextOf(InvoiceSettings settings, ReportFonts fonts) =>
        A4Context(
          settings: settings,
          currencies: testCurrencies,
          fonts: fonts,
        );

    late A4Probe probe;
    setUpAll(() => probe = A4Probe(a4RealFonts()));

    for (final language in ['en', 'tr']) {
      test('an invoice says DEMO on every page ($language)', () async {
        final capture = await A4Capture.of(
          (fonts) => buildA4Invoice(
            sypInvoice(lines: 150),
            context: contextOf(settingsIn(language), fonts),
          ),
        );
        expect(capture.warnings, isEmpty);
        expect(capture.pageCount, greaterThan(1));
        for (var page = 0; page < capture.pageCount; page++) {
          final text = capture.pageText(page);
          expect(text, contains('DEMO'), reason: 'page $page');
          for (final word in lines[language]!.split(' ')) {
            expect(capture.pages[page], contains(word), reason: 'page $page');
          }
          // Instead of the Souqi line, like the trial line.
          expect(text, isNot(contains('Powered by')));
        }
      });
    }

    test('an Arabic invoice says DEMO, with its line in Arabic', () async {
      final capture = await A4Capture.of(
        (fonts) => buildA4Invoice(
          sypInvoice(),
          context: contextOf(settingsIn('ar'), fonts),
        ),
      );
      expect(capture.warnings, isEmpty);
      expect(capture.words, contains('DEMO'));
      expect(
        capture.words,
        containsAll(probe.shaped('وضع العرض')),
      );
      expect(
        capture.words,
        containsAll(probe.shaped('ليس مستنداً حقيقياً')),
      );
    });

    test('an invoice out of an archive file says ARCHIVE and DEMO', () async {
      final label = lookupAppLocalizations(const Locale('en')).archiveFilePaperMark;
      final capture = await A4Capture.of(
        (fonts) => buildA4Invoice(
          sypInvoice().copyWith(fromArchive: true),
          context: contextOf(settingsIn('en'), fonts),
        ),
      );
      expect(capture.warnings, isEmpty);
      expect(capture.count('DEMO'), 1);
      expect(capture.words, containsAll(label.split(' ')));
    });

    test('a copy made in a demo carries both marks; outside there is none',
        () async {
      final copy = await A4Capture.of(
        (fonts) => buildA4Invoice(
          sypInvoice(),
          context: contextOf(settingsIn('en'), fonts),
          copy: true,
        ),
      );
      expect(copy.count('DEMO'), 1);
      expect(copy.count('COPY'), 1);

      final plain = await A4Capture.of(
        (fonts) => buildA4Invoice(
          sypInvoice(),
          context: contextOf(settingsIn('en', demo: false), fonts),
        ),
      );
      expect(plain.text, isNot(contains('DEMO')));
      expect(plain.text, isNot(contains('Demo')));
    });
  });

  group('texts that leave the app', () {
    test('the mark is in the language of the papers', () {
      expect(demoTextMark('en'), '[DEMO] Demo mode — not a real document');
      expect(demoTextMark('ar'), '[DEMO] وضع العرض — ليس مستنداً حقيقياً');
      expect(demoTextMark('tr'), '[DEMO] Demo modu — gerçek belge değildir');
    });

    test('every text and caption is marked first; nothing else changes',
        () async {
      final phone = FakeNativeBridge();
      final bridge = ExternalActionBridge(
        phone,
        onStarting: () {},
        onNotStarted: () {},
        textMark: () => demoTextMark('en'),
      );
      const first = '[DEMO] Demo mode — not a real document';

      await bridge.shareText('Your balance is 5,000');
      expect(phone.sharedTexts.single.text, '$first\nYour balance is 5,000');

      await bridge.openWhatsAppChat(
        package: whatsAppPackage,
        internationalPhone: '963944123456',
        text: 'Reminder',
      );
      expect(phone.chats.single.text, '$first\nReminder');
      expect(phone.chats.single.phone, '963944123456');

      // A file with a caption, and one without: the caption is the mark.
      await bridge.shareFile(
        filePath: 'invoice.png',
        mimeType: 'image/png',
        text: 'Invoice 7',
      );
      await bridge.shareFile(filePath: 'invoice.pdf', mimeType: 'application/pdf');
      expect(phone.shared[0].text, '$first\nInvoice 7');
      expect(phone.shared[0].path, 'invoice.png');
      expect(phone.shared[1].text, first);
    });

    test('outside a demo the texts are the shop\'s own, untouched', () async {
      final phone = FakeNativeBridge();
      final bridge = ExternalActionBridge(
        phone,
        onStarting: () {},
        onNotStarted: () {},
      );
      await bridge.shareText('Your balance is 5,000');
      await bridge.shareFile(filePath: 'invoice.pdf', mimeType: 'application/pdf');
      await bridge.shareFile(
        filePath: 'invoice.png',
        mimeType: 'image/png',
        text: 'Invoice 7',
      );
      expect(phone.sharedTexts.single.text, 'Your balance is 5,000');
      expect(phone.shared[0].text, isNull);
      expect(phone.shared[1].text, 'Invoice 7');
    });

    test('the app\'s own doorway marks by the demo of its scope', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      for (final demo in [true, false]) {
        final phone = FakeNativeBridge();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            platformBridgeProvider.overrideWithValue(phone),
            demoModeProvider.overrideWithValue(demo),
            appLocaleProvider
                .overrideWith(() => AppLocaleNotifier(const Locale('tr'))),
          ],
        );
        addTearDown(container.dispose);
        await container.read(nativeBridgeProvider).shareText('Merhaba');
        expect(
          phone.sharedTexts.single.text,
          demo
              ? '[DEMO] Demo modu — gerçek belge değildir\nMerhaba'
              : 'Merhaba',
        );
      }
    });
  });
}
