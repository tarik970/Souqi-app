import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/list_filter.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import 'list_filter_bar.dart';

/// A SINGLE DOCUMENT HONOURS THE SCOPE OF ITS LIST (app 1.4.5).
///
/// A user who sees only their own invoices — or only this device's — does
/// not see another one by coming at it sideways: from a search, a
/// customer's page, a ledger entry, a card code, the profit report. The
/// check is made by the document's own screen, so every way in passes it,
/// and the refusal is said in plain words on that screen.
///
/// Whoever sees the whole shop (and every shop without users) is asked
/// nothing and nothing is read for it. Neither is whoever may correct other
/// users' sales (`Permission.correctOthers`), for an invoice.
enum ScopedDocument {
  invoice(ScopeArea.invoices),
  returnDocument(ScopeArea.returns),

  /// A payment's receipt (a ledger entry).
  receipt(ScopeArea.payments);

  const ScopedDocument(this.area);

  /// The list whose scope decides.
  final ScopeArea area;
}

/// Whether whoever is signed in may open document (kind, id). True at once
/// — nothing is read — when their scope is the whole shop.
final documentCoveredProvider =
    FutureProvider.autoDispose.family<bool, (ScopedDocument, int)>((ref, key) {
  final (kind, id) = key;
  final who = ref.watch(listWhoProvider((kind.area, ListFilter.none)));
  if (who.isNone) return true;
  // Whoever may correct other users' sales opens them (app 1.4.6).
  if (kind == ScopedDocument.invoice &&
      ref.watch(allowsProvider(Permission.correctOthers))) {
    return true;
  }
  return switch (kind) {
    ScopedDocument.invoice =>
      ref.watch(archiveRepositoryProvider).covers(id, who),
    ScopedDocument.returnDocument =>
      ref.watch(invoiceCorrectionRepositoryProvider).returnCovered(id, who),
    ScopedDocument.receipt =>
      ref.watch(debtRepositoryProvider).entryCovered(id, who),
  };
});

/// Why document [kind] is not shown to whoever has [scope], in plain words.
String scopeRefusalText(
  AppLocalizations l10n,
  ScopedDocument kind,
  ListScope scope,
) {
  final own = scope.userId != null;
  return switch (kind) {
    ScopedDocument.invoice =>
      own ? l10n.lstRefusedInvoiceOwn : l10n.lstRefusedInvoiceDevice,
    ScopedDocument.returnDocument =>
      own ? l10n.lstRefusedReturnOwn : l10n.lstRefusedReturnDevice,
    ScopedDocument.receipt =>
      own ? l10n.lstRefusedReceiptOwn : l10n.lstRefusedReceiptDevice,
  };
}

/// THE BODY OF A DOCUMENT'S SCREEN, BEHIND ITS SCOPE: [builder] when the
/// signed-in user may see document ([kind], [id]); the refusal, in plain
/// words, when not; nothing while that is being read (it is one lookup by
/// id).
class ScopeGuard extends ConsumerWidget {
  const ScopeGuard({
    super.key,
    required this.kind,
    required this.id,
    required this.builder,
  });

  final ScopedDocument kind;
  final int id;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final covered = ref.watch(documentCoveredProvider((kind, id)));
    if (covered.hasError && covered.value == null) {
      return LoadErrorView(covered.error!, covered.stackTrace);
    }
    return switch (covered.value) {
      true => builder(context),
      false => ScopeRefusedView(
          scopeRefusalText(
            AppLocalizations.of(context),
            kind,
            ref.watch(listScopeProvider(kind.area)),
          ),
        ),
      null => const SizedBox.shrink(),
    };
  }
}

/// "This invoice was recorded by another user…" — all a document's screen
/// shows of a document outside the signed-in user's scope.
class ScopeRefusedView extends StatelessWidget {
  const ScopeRefusedView(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              key: const ValueKey('scope-refused'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}
