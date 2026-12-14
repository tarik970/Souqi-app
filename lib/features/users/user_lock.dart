import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../app.dart' show appNavigatorKeyProvider;
import '../../core/security/pin_hash.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/pin_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart' show formatLockTime;
import '../security/pin_recovery.dart';
import 'permission_labels.dart';
import 'user_session.dart';

/// The Android back button while the sign-in screen is up.
///
/// The sign-in screen is drawn OVER the app, not pushed onto its navigator
/// (so that nothing the app opens meanwhile — a notification's screen, a
/// restart notice — can land on top of it). Left alone, "back" would
/// therefore close the screens UNDER the lock. This observer answers first:
/// while locked, back only ever closes something of the sign-in screen
/// itself. It must be registered before the app's own (`main` does it; the
/// gate does it again for a test that pumps the gate alone).
class UserBackBlock with WidgetsBindingObserver {
  UserBackBlock._();

  static final UserBackBlock instance = UserBackBlock._();

  bool _installed = false;

  /// Set by [UserLockGate] while the sign-in screen is up: what "back"
  /// does there. Null = not locked.
  Future<void> Function()? onBack;

  static void install() {
    if (instance._installed) return;
    WidgetsBinding.instance.addObserver(instance);
    instance._installed = true;
  }

  @override
  Future<bool> didPopRoute() async {
    final handler = onBack;
    if (handler == null) return false;
    await handler();
    return true;
  }
}

/// Mounted once above every screen (`SouqiApp`). In a shop without a second
/// user it is [child] and nothing else — no listener that matters, no
/// query, no frame of difference.
///
/// "ASK FOR A PIN WHEN THE APP OPENS" (app 1.4.5, a setting of each device
/// for a shop WITHOUT users): the same cover, with the shop's PIN on it
/// instead of the users' tiles — up when the app starts, and again when it
/// comes back to the front after longer than the "lock again after" time
/// away (`UserSessionNotifier`). Never while somebody is using the app: a
/// till does not lock between two customers.
///
/// In a multi-user shop:
/// - NOBODY SIGNED IN: the sign-in screen covers the app. What is under it
///   stays alive (a sale half typed is there again for the same user) but
///   takes no touch, no key and no focus.
/// - SOMEBODY ELSE SIGNS IN: the app goes back to its home screen first —
///   nobody inherits the screen another user left open.
/// - Every touch anywhere counts as using the app (the auto-lock's idle
///   time).
class UserLockGate extends ConsumerStatefulWidget {
  const UserLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UserLockGate> createState() => _UserLockGateState();
}

class _UserLockGateState extends ConsumerState<UserLockGate> {
  final _loginNavigator = GlobalKey<NavigatorState>();
  int? _lastUser;

  @override
  void initState() {
    super.initState();
    UserBackBlock.install();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    final session = ref.read(userSessionProvider);
    _lastUser = session.currentId;
    _setBlock(session.locked);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    if (UserBackBlock.instance.onBack == _back) {
      UserBackBlock.instance.onBack = null;
    }
    super.dispose();
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent || !mounted) return;
    ref.read(userSessionProvider.notifier).touch();
  }

  Future<void> _back() async {
    await _loginNavigator.currentState?.maybePop();
  }

  void _setBlock(bool locked) =>
      UserBackBlock.instance.onBack = locked ? _back : null;

  void _sessionChanged(UserSession? previous, UserSession next) {
    _setBlock(next.locked && !ref.read(customerScreenProvider));
    if (next.locked && previous?.locked != true) {
      // Nothing under the sign-in screen keeps the keyboard.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    final now = next.currentId;
    if (now == null) return;
    if (next.multiUser && _lastUser != null && _lastUser != now) {
      ref
          .read(appNavigatorKeyProvider)
          .currentState
          ?.popUntil((route) => route.isFirst);
    }
    _lastUser = now;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userSessionProvider, _sessionChanged);
    // The customer's screen (price checker) shows on a locked session: the
    // sign-in screen waits until it is left.
    ref.listen(
      customerScreenProvider,
      (_, showing) =>
          _setBlock(ref.read(userSessionProvider).locked && !showing),
    );
    final locked = ref.watch(userSessionProvider.select((s) => s.locked)) &&
        !ref.watch(customerScreenProvider);
    // ONE shape of tree whatever the state: the app keeps its place.
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: locked,
          child: ExcludeSemantics(
            excluding: locked,
            child: IgnorePointer(
              ignoring: locked,
              child: TickerMode(enabled: !locked, child: widget.child),
            ),
          ),
        ),
        if (locked)
          // A navigator of its own: the sign-in screen opens dialogs
          // ("Forgot PIN?"), and they must be ITS dialogs, above it.
          HeroControllerScope.none(
            child: Navigator(
              key: _loginNavigator,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const UserLoginScreen(),
              ),
            ),
          ),
      ],
    );
  }
}

/// Digits only — Western, Arabic-Indic or Persian.
final _pinDigits = FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]'));

/// The colour of a user's tile.
Color userColor(AppUser user) =>
    Color(user.color ?? userTileColors[(user.id ?? 0) % userTileColors.length]);

/// The round badge with a user's letters.
class UserBadge extends StatelessWidget {
  const UserBadge({super.key, required this.user, this.radius = 28});

  final AppUser user;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        backgroundColor: userColor(user),
        foregroundColor: Colors.white,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              user.badge,
              style: TextStyle(
                fontSize: radius * 0.8,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
}

/// WHO IS SELLING: a big tile per user, then that user's PIN.
///
/// In a shop WITHOUT users this screen is the lock of "ask for a PIN when
/// the app opens" (`UserSession.appLocked`): no tiles — the shop's PIN, the
/// one the Owner's tile asks for, straight away.
///
/// Wrong PINs count against the user they were typed for, with the rules of
/// the shop's PIN (five free attempts, then a lock that doubles). The Owner
/// — whose PIN is the shop's — has "Forgot PIN?" here: the recovery code,
/// as always. Anybody else asks someone who manages users for a new PIN.
class UserLoginScreen extends ConsumerStatefulWidget {
  const UserLoginScreen({super.key});

  @override
  ConsumerState<UserLoginScreen> createState() => _UserLoginScreenState();
}

class _UserLoginScreenState extends ConsumerState<UserLoginScreen> {
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  int? _selectedId;
  String? _error;
  bool _checking = false;

  @override
  void dispose() {
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  void _select(AppUser? user) {
    setState(() {
      _selectedId = user?.id;
      _error = null;
      _pin.clear();
    });
    if (user != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pinFocus.requestFocus();
      });
    }
  }

  /// [user] null = the app's lock: the shop's PIN, nobody to sign in.
  Future<void> _submit(AppUser? user) async {
    if (_checking) return;
    final l10n = AppLocalizations.of(context);
    final pin = _pin.text;
    if (!isValidPin(pin)) {
      setState(() => _error = l10n.pinInvalid);
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final notifier = ref.read(userSessionProvider.notifier);
    final result = user == null
        ? await notifier.unlockApp(pin)
        : await notifier.signIn(user.id!, pin);
    if (!mounted) return;
    switch (result) {
      case PinCorrect():
        // The gate takes this screen away.
        break;
      case PinWrong(:final attemptsLeft):
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinWrong(attemptsLeft);
        });
      case PinLocked(:final remaining):
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinLocked(
            formatLockTime(remaining),
          );
        });
    }
  }

  /// The Owner forgot the shop's PIN: the recovery code, then a new PIN —
  /// and choosing it counts as entering it. [owner] null = the app's lock.
  Future<void> _forgot(AppUser? owner) async {
    final session = ref.read(userSessionProvider.notifier);
    final reset = await showDialog<bool>(
      context: context,
      builder: (_) => const PinRecoveryDialog(),
    );
    if (reset != true) return;
    if (owner == null) {
      session.appUnlocked();
    } else {
      await session.signInVerified(owner.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(userSessionProvider);
    // The shop's PIN, nobody to choose (a shop without users — which
    // usually has no user at all: the lock never needs one).
    final appLock = !session.multiUser;
    AppUser? selected;
    if (!appLock) {
      for (final user in session.users) {
        if (user.id == _selectedId) selected = user;
      }
    }

    return PopScope(
      // Back from the PIN goes to the tiles; from the tiles, nowhere.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !appLock && selected != null && !_checking) {
          _select(null);
        }
      },
      child: Scaffold(
        key: const ValueKey('user-login'),
        // A PHONE HELD SIDEWAYS with the keyboard up, at the PIN: the title
        // bar gives its 56 dp to the PIN field and "Continue" — a number
        // keyboard leaves some 90 under the status bar. (Back to the tiles
        // is the phone's back button, and the bar returns with the
        // keyboard gone.)
        appBar: isSidewaysPhone(context) &&
                MediaQuery.viewInsetsOf(context).bottom > 0 &&
                (appLock || selected != null)
            ? null
            : AppBar(
          automaticallyImplyLeading: false,
          leading: selected == null || appLock
              ? null
              : IconButton(
                  key: const ValueKey('user-login-back'),
                  tooltip: l10n.userLoginBack,
                  icon: const BackButtonIcon(),
                  onPressed: _checking ? null : () => _select(null),
                ),
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              appLock ? l10n.prmAppLockTitle : l10n.userLoginTitle,
              maxLines: 1,
            ),
          ),
        ),
        body: SafeArea(
          child: appLock
              ? _pinStep(l10n, theme, null)
              : selected == null
                  ? _tiles(session)
                  : _pinStep(l10n, theme, selected),
        ),
      ),
    );
  }

  Widget _tiles(UserSession session) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        final width =
            (constraints.maxWidth - 32 - gap * (columns - 1)) / columns;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final user in session.users)
                SizedBox(
                  width: width,
                  child: Card(
                    key: ValueKey('user-tile-${user.id}'),
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _select(user),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 16,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            UserBadge(user: user, radius: 32),
                            const SizedBox(height: 10),
                            Text(
                              user.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              roleLabel(l10n, session.roleOf(user)),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// [user] null = the app's lock (the shop's PIN).
  Widget _pinStep(AppLocalizations l10n, ThemeData theme, AppUser? user) {
    final appLock = user == null;
    // The shop's PIN is the Owner's: "Forgot PIN?" is theirs.
    final ownersPin = user == null || user.isPrimary;
    // With the keyboard up on a small phone there are some 300 px for this
    // step: the badge and the margins give way, so that "Continue" stays
    // above the keyboard.
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    // A PHONE HELD SIDEWAYS (app 1.4.5): the PIN field and "Continue" stand
    // side by side — and with the keyboard up, when some 90 dp are all
    // there is under the status bar, they are ALL that is shown: the lock
    // or the badge give way, the name goes into the field's label and the
    // screen's title bar is gone (see `build`). Typing a PIN and seeing
    // "wrong PIN" then needs no scrolling.
    final sideways = isSidewaysPhone(context);
    final tight = sideways && compact;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(tight ? 6 : compact ? 12 : 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: sideways ? 480 : 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // (As many widgets as below, each without a size: the PIN
              // field must keep its place in this column while the
              // keyboard comes and goes, or it would lose its focus — and
              // the keyboard with it.)
              if (tight) ...[
                const SizedBox.shrink(),
                if (user != null) ...const [
                  SizedBox.shrink(),
                  SizedBox.shrink(),
                ],
              ] else if (user == null)
                Icon(
                  Icons.lock_outline,
                  key: const ValueKey('app-lock-icon'),
                  size: compact ? 28 : 48,
                  color: theme.colorScheme.primary,
                )
              else ...[
                UserBadge(user: user, radius: compact ? 20 : 36),
                const SizedBox(height: 8),
                Text(
                  user.name,
                  key: const ValueKey('user-login-name'),
                  textAlign: TextAlign.center,
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: compact
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.titleLarge,
                ),
              ],
              SizedBox(height: tight ? 0 : compact ? 8 : 16),
              // The field over the button upright, the field beside the
              // button sideways: ONE widget of one shape either way, so
              // turning the phone keeps what was typed and the keyboard.
              Flex(
                direction: sideways ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: sideways
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  Flexible(
                    flex: sideways ? 1 : 0,
                    fit: sideways ? FlexFit.tight : FlexFit.loose,
                    child: TextField(
                      key: const ValueKey('user-login-pin'),
                      controller: _pin,
                      focusNode: _pinFocus,
                      // The app lock has no tile to tap first.
                      autofocus: appLock,
                      enabled: !_checking,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      maxLength: pinMaxLength,
                      inputFormatters: [_pinDigits],
                      onSubmitted: (_) => _submit(user),
                      decoration: InputDecoration(
                        // (Whose PIN, where the name above has no room.)
                        labelText: tight && user != null
                            ? '${user.name} · ${l10n.pinLabel}'
                            : l10n.pinLabel,
                        errorText: _error,
                        errorMaxLines: 3,
                        counterText: '',
                      ),
                    ),
                  ),
                  SizedBox(width: sideways ? 12 : 0, height: sideways ? 0 : 12),
                  SizedBox(
                    width: sideways ? null : double.infinity,
                    child: Padding(
                      // Beside the field: level with its box.
                      padding: EdgeInsets.only(top: sideways ? 4 : 0),
                      child: FilledButton(
                        key: const ValueKey('user-login-ok'),
                        onPressed: _checking ? null : () => _submit(user),
                        child: Text(l10n.pinConfirmAction),
                      ),
                    ),
                  ),
                ],
              ),
              // (Neither of the two while a sideways phone has its keyboard
              // up: with a line more the step is taller than the 86 dp
              // there are, and Flutter then scrolls the field's top under
              // the status bar to make room below the cursor. They are
              // back as soon as the keyboard is gone.)
              // (On a client of a shop the Owner's PIN is reset on the main
              // device: said here, never a reset that is refused on Save.)
              if (!tight && ownersPin && DeviceGate.isClient)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    l10n.hubOnlyPinForgot,
                    key: const ValueKey('user-login-forgot-hub-only'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              else if (!tight && ownersPin)
                TextButton(
                  key: const ValueKey('user-login-forgot'),
                  onPressed: _checking ? null : () => _forgot(user),
                  child: Text(l10n.pinForgot),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
