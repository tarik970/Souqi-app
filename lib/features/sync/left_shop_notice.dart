import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/sync/left_shop.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import '../users/user_session.dart';
import '../users/users_providers.dart';
import 'backup_first.dart';
import 'join_shop_screen.dart' show JoinBackupSavedDialog;
import 'sync_dialogs.dart';
import 'sync_providers.dart';

/// A PHONE THAT LEFT ITS SHOP, ON THE SCREENS (app 1.4.5; what it remembers
/// and the reset itself are `lib/data/sync/left_shop.dart`).
///
/// Leaving a shop keeps everything on the phone — also the shop's PIN and,
/// where the shop had any, its users. So it goes on asking for a PIN that
/// whoever holds the phone now may not know (and, in a shop with users, who
/// is selling). The app says so:
///
/// - [LeftShopNoticeDialog], once, over the first screen after the leave;
/// - [LeftShopCard] on the home screen (until "Hide") and on Settings →
///   Devices & sync (until it is dismissed there) — or until it is done;
/// - and offers "RESET USERS AND PIN" ([resetUsersAndPin]).
///
/// IT SAYS ONLY WHAT IS TRUE OF THIS PHONE ([LeftShopWords]): most shops
/// have no users, only a PIN — there nothing is said about users or about
/// "who is selling", and the reset is worded as what it is, removing the
/// PIN.
///
/// THE RESET KEEPS THE DATA, SO IT IS THE OWNER'S ACT: it asks for the
/// shop's PIN when there is one — in a shop with users too, whoever is
/// signed in: the primary owner's PIN is the shop's —, makes a full backup
/// first, and only then removes the users and the PIN. Without the PIN
/// nothing is changed; the notice says who can do it, and that a phone
/// meant for something else entirely is emptied in Android's settings.
///
/// Only on a phone ON ITS OWN: never on a counter, never on a main device,
/// never in the demo.

/// What there is to say on this phone ([LeftShopNotice.none] nearly
/// everywhere). Read again when the phone's role changes and after every
/// step taken here.
final leftShopNoticeProvider = FutureProvider<LeftShopNotice>((ref) async {
  if (ref.watch(demoModeProvider)) return LeftShopNotice.none;
  ref.watch(deviceIdentityProvider);
  return LeftShop.notice(ref.watch(databaseProvider).db);
});

/// THE WORDS OF THE NOTICE AND OF THE RESET — only what is true of this
/// phone:
///
/// - [users]: users of the shop other than the Owner are still on it.
///   Without any, nothing is said about users and the reset is "Remove the
///   shop's PIN".
/// - [pin]: the shop's PIN is still on it.
/// - [asksWho]: this phone asks who is selling (`UserSession.multiUser`:
///   two or more users who can sign in AND its own license has users — once
///   it has left, it no longer follows the shop's license). A phone that
///   holds the users but does not ask is told so.
class LeftShopWords {
  const LeftShopWords(
    this._l10n, {
    required this.users,
    required this.pin,
    required this.asksWho,
  });

  LeftShopWords.of(
    AppLocalizations l10n,
    LeftShopNotice notice, {
    required bool asksWho,
  }) : this(
          l10n,
          users: notice.users > 0,
          pin: notice.pinSet,
          asksWho: asksWho,
        );

  final AppLocalizations _l10n;
  final bool users;
  final bool pin;
  final bool asksWho;

  /// What the phone still holds, and what that means on it.
  String get text {
    if (!users) return _l10n.sfxLeftTextPin;
    if (pin) return asksWho ? _l10n.sfxLeftText : _l10n.sfxLeftTextQuiet;
    // (Users without a shop PIN: not a state the app makes, but the truth
    // is said of it all the same.)
    return asksWho ? _l10n.sfxLeftTextUsers : _l10n.sfxLeftTextUsersQuiet;
  }

  /// What the reset does, in a sentence.
  String get resetHint =>
      users ? _l10n.sfxLeftResetHint : _l10n.sfxLeftResetHintPin;

  /// The button: "Reset users and PIN" / "Remove the shop's PIN".
  String get action => users ? _l10n.sfxResetAction : _l10n.sfxResetActionPin;

  /// The other button on Devices & sync: "Keep users and PIN" / "Keep the
  /// PIN".
  String get keep => users ? _l10n.sfxLeftKeep : _l10n.sfxLeftKeepPin;

  // ---- The reset, step by step ----

  String get confirmTitle =>
      users ? _l10n.sfxResetConfirmTitle : _l10n.sfxResetConfirmTitlePin;

  String get confirmText =>
      users ? _l10n.sfxResetConfirmText : _l10n.sfxResetConfirmTextPin;

  String get confirm =>
      users ? _l10n.sfxResetBackUpAndReset : _l10n.sfxResetBackUpAndRemove;

  String get pinReason =>
      users ? _l10n.sfxResetPinReason : _l10n.sfxResetPinReasonPin;

  String get backupSavedText =>
      users ? _l10n.sfxResetBackupSavedText : _l10n.sfxResetBackupSavedTextPin;

  /// "Reset now" / "Remove now".
  String get now => users ? _l10n.sfxResetNow : _l10n.sfxResetNowPin;

  String get backupFailed =>
      users ? _l10n.sfxResetBackupFailed : _l10n.sfxResetBackupFailedPin;
}

/// "RESET USERS AND PIN" (on a phone that holds no users of the shop:
/// "Remove the shop's PIN" — [users] picks the words): the question, the
/// shop's PIN, the backup, the reset — in that order, and each one can still
/// stop it with nothing changed. Returns whether the users and the PIN were
/// reset.
Future<bool> resetUsersAndPin(
  BuildContext context, {
  required bool users,
}) async {
  // Read before the first dialog: nothing is asked of the scope after an
  // await.
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final database = container.read(databaseProvider);
  final pins = container.read(pinRepositoryProvider);
  // (Whether the phone asks who is selling changes nothing in these words.)
  final words = LeftShopWords(l10n, users: users, pin: true, asksWho: false);

  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('left-shop-reset-dialog'),
      icon: Icons.manage_accounts_outlined,
      title: words.confirmTitle,
      message: words.confirmText,
      confirm: words.confirm,
      danger: true,
    ),
  );
  if (yes != true || !context.mounted) return false;

  // THE SHOP'S PIN, WHATEVER ITS USERS SAY: not the permission check of a
  // shop with users (`requirePinIfSet`) — a manager of the shop this phone
  // left is not its owner. The prompt counts wrong attempts and locks like
  // every other one (`PinRepository.verify`).
  if (await pins.isSet()) {
    if (!context.mounted) return false;
    final entered = await showDialog<bool>(
      context: context,
      builder: (_) => PinEntryDialog(reason: words.pinReason),
    );
    if (!context.mounted) return false;
    if (entered != true) {
      // Nothing happens without it — and what can be done instead.
      await showDialog<void>(
        context: context,
        builder: (_) => SyncMessageDialog(
          key: const ValueKey('left-shop-no-pin'),
          icon: Icons.lock_outline,
          title: l10n.sfxResetNothingTitle,
          message: l10n.sfxLeftNeedsPin,
        ),
      );
      return false;
    }
  }
  if (!context.mounted) return false;

  // A FULL BACKUP FIRST, the way joining a shop makes one: without the
  // file there is no reset.
  final backup = await backUpFirst(
    context,
    container,
    what: 'reset users: backup',
    failedKey: const ValueKey('left-shop-backup-failed'),
    failedTitle: l10n.sfxResetNothingTitle,
    failedNote: words.backupFailed,
  );
  if (backup == null || !context.mounted) return false;
  final go = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => JoinBackupSavedDialog(
      name: backup,
      text: words.backupSavedText,
      confirm: words.now,
    ),
  );
  if (go != true || !context.mounted) return false;

  final done = await runSave<UsersPinReset>(
    context,
    () => LeftShop.reset(database.db, backupFile: backup),
    what: 'reset users and pin',
  );
  if (done == null) return false;
  // A shop without users and without a PIN from here on: nobody is asked
  // anything.
  refreshPinState(container);
  container.invalidate(leftShopNoticeProvider);
  await refreshUsers(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // What it DID: no word about users where none was removed.
        content: Text(
          done.users.isEmpty ? l10n.sfxResetDonePin : l10n.sfxResetDone,
        ),
      ),
    );
  return true;
}

/// "THIS PHONE HAS LEFT THE SHOP", once, over the first screen after the
/// leave: what it still holds, what the reset does and what it needs. Pops
/// true for the reset; anything else leaves it to the card.
class LeftShopNoticeDialog extends StatelessWidget {
  const LeftShopNoticeDialog({
    super.key,
    required this.pinSet,
    this.users = 0,
    this.asksWho = false,
  });

  /// The shop's PIN is on this phone: the reset will ask for it.
  final bool pinSet;

  /// The shop's users other than the Owner that are still on this phone.
  final int users;

  /// This phone asks who is selling (see [LeftShopWords]).
  final bool asksWho;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = LeftShopWords(
      l10n,
      users: users > 0,
      pin: pinSet,
      asksWho: asksWho,
    );
    return AlertDialog(
      key: const ValueKey('left-shop-dialog'),
      icon: const Icon(Icons.manage_accounts_outlined),
      title: Text(l10n.sfxLeftTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(words.text, key: const ValueKey('left-shop-dialog-text')),
          const SizedBox(height: 12),
          Text(words.resetHint),
          if (pinSet) ...[
            const SizedBox(height: 12),
            Text(
              l10n.sfxLeftNeedsPin,
              key: const ValueKey('left-shop-needs-pin'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('left-shop-later'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.sfxLeftLater),
        ),
        FilledButton(
          key: const ValueKey('left-shop-dialog-reset'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(words.action),
        ),
      ],
    );
  }
}

/// THE CARD: "This phone has left the shop" and what it still holds of it,
/// with the reset. No height at all on a phone that has nothing of the kind
/// to say.
///
/// It is also what shows [LeftShopNoticeDialog] the first time it appears
/// after the leave: the app has started over by then, and the home screen
/// is the first thing built.
class LeftShopCard extends ConsumerStatefulWidget {
  const LeftShopCard({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
    this.home = true,
  });

  final EdgeInsetsGeometry padding;

  /// The home screen's form: short, and "Hide" takes it off the home screen
  /// only. False = Settings → Devices & sync: all of it, and dismissing it
  /// there ends the notice.
  final bool home;

  @override
  ConsumerState<LeftShopCard> createState() => _LeftShopCardState();
}

class _LeftShopCardState extends ConsumerState<LeftShopCard> {
  bool _announced = false;
  bool _busy = false;

  /// The dialog that is owed once. Written down BEFORE it is shown: if the
  /// app is closed over it, the card still says everything.
  Future<void> _announce(LeftShopNotice notice, bool asksWho) async {
    if (!mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final db = container.read(databaseProvider).db;
    try {
      await LeftShop.markShown(db);
    } on DatabaseException {
      // Not written: it is offered again at the next start.
    }
    if (!mounted) return;
    container.invalidate(leftShopNoticeProvider);
    final reset = await showDialog<bool>(
      context: context,
      builder: (_) => LeftShopNoticeDialog(
        pinSet: notice.pinSet,
        users: notice.users,
        asksWho: asksWho,
      ),
    );
    if (reset == true && mounted) await _reset(notice);
  }

  Future<void> _reset(LeftShopNotice notice) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await resetUsersAndPin(context, users: notice.users > 0);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Hide" (home) or "Keep users and PIN" (Devices & sync).
  Future<void> _putAway() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final db = container.read(databaseProvider).db;
    final home = widget.home;
    final done = await runSave<bool>(
      context,
      () async {
        await (home ? LeftShop.hide(db) : LeftShop.dismiss(db));
        return true;
      },
      what: 'left shop notice',
    );
    if (done != true) return;
    if (mounted) container.invalidate(leftShopNoticeProvider);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(home ? l10n.sfxLeftHidden : l10n.sfxLeftKept)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final notice = ref.watch(leftShopNoticeProvider).value;
    if (notice == null || !notice.isOn) return const SizedBox.shrink();
    final asksWho = ref.watch(multiUserProvider);
    if (notice.isNew && !_announced) {
      _announced = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _announce(notice, asksWho),
      );
    }
    if (widget.home && !notice.onHome) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = scheme.onSecondaryContainer;
    final words = LeftShopWords.of(l10n, notice, asksWho: asksWho);
    return Padding(
      padding: widget.padding,
      child: Container(
        key: const ValueKey('left-shop-card'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.manage_accounts_outlined,
                    size: 20,
                    color: foreground,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.sfxLeftTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: foreground,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        words.text,
                        key: const ValueKey('left-shop-text'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: foreground,
                        ),
                      ),
                      if (!widget.home) ...[
                        const SizedBox(height: 8),
                        Text(
                          words.resetHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: foreground,
                          ),
                        ),
                        if (notice.pinSet) ...[
                          const SizedBox(height: 4),
                          Text(
                            l10n.sfxLeftNeedsPin,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: foreground,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                TextButton(
                  key: const ValueKey('left-shop-hide'),
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  onPressed: _busy ? null : _putAway,
                  child: Text(widget.home ? l10n.sfxLeftHide : words.keep),
                ),
                FilledButton(
                  key: const ValueKey('left-shop-reset'),
                  onPressed: _busy ? null : () => _reset(notice),
                  child: Text(words.action),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
