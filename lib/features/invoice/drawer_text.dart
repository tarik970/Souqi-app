import '../../domain/models/invoice_settings.dart';
import '../../l10n/generated/app_localizations.dart';

/// When the cash drawer opens by itself, in words.
String drawerOpeningLabel(AppLocalizations l10n, DrawerOpening opening) =>
    switch (opening) {
      DrawerOpening.none => l10n.drwNone,
      DrawerOpening.never => l10n.drwNever,
      DrawerOpening.cash => l10n.drwOnCash,
      DrawerOpening.all => l10n.drwOnAll,
    };
