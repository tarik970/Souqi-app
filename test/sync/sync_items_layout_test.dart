import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// THE ITEMS LAYOUT IN A SHOP WITH SEVERAL DEVICES (app 1.4.4): the shop's
/// setting, not a device's — the main device chooses Table, and a counter
/// prints a table from its next connection on, at its OWN paper width.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;

  setUp(() async => sim = await Sim.open());
  tearDown(() => sim.close());

  ProviderContainer on(AppDatabase database) {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the main device changes it; the counter\'s next sync reads table, '
      'and its own paper width stays its own', () async {
    final counter = await sim.join('Counter');
    // The counter prints on 58 mm; the main device on 80 mm.
    await SettingsRepository(counter.db)
        .setString(SettingsKeys.paperWidthMm, '58');
    expect(SettingsKeys.scopeOf(SettingsKeys.paperWidthMm),
        isNot(SettingScope.shop));

    final before = await on(counter.database).read(invoiceSettingsProvider.future);
    expect(before.itemsLayout, InvoiceItemsLayout.list);

    // On the main device, through the settings screen's own notifier.
    final hub = on(sim.hub.database);
    await hub.read(invoiceSettingsProvider.future);
    await hub
        .read(invoiceSettingsProvider.notifier)
        .change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.table));
    expect(
      (await sim.hub.db.query('settings',
              where: 'key = ?', whereArgs: [SettingsKeys.invoiceItemsLayout]))
          .single['value'],
      'table',
    );

    final sync = await sim.sync(counter);
    expect(sync.caughtUp, isTrue);

    // The app on the counter reads its settings again (a fresh container,
    // as after the sync's refresh).
    final after = await on(counter.database).read(invoiceSettingsProvider.future);
    expect(after.itemsLayout, InvoiceItemsLayout.table);
    expect(after.paperWidthMm, 58, reason: 'the paper is the device\'s own');

    // And back to List the same way.
    await hub
        .read(invoiceSettingsProvider.notifier)
        .change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.list));
    await sim.sync(counter);
    final again = await on(counter.database).read(invoiceSettingsProvider.future);
    expect(again.itemsLayout, InvoiceItemsLayout.list);
  });
}
