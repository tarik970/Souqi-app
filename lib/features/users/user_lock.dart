import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../app.dart' show appNavigatorKeyProvider;
import '../../core/security/pin_hash.dart';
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

/// WHO IS USING THE APP: a big tile per user, then that user's PIN.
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

  Future<void> _submit(AppUser user) async {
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
    final result =
        await ref.read(userSessionProvider.notifier).signIn(user.id!, pin);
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
      case PinLocked(:final until):
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinLocked(
            formatLockTime(until.difference(DateTime.now())),
          );
        });
    }
  }

  /// The Owner forgot the shop's PIN: the recovery code, then a new PIN —
  /// and choosing it counts as entering it.
  Future<void> _forgot(AppUser owner) async {
    final session = ref.read(userSessionProvider.notifier);
    final reset = await showDialog<bool>(
      context: context,
      builder: (_) => const PinRecoveryDialog(),
    );
    if (reset == true) await session.signInVerified(owner.id!);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(userSessionProvider);
    AppUser? selected;
    for (final user in session.users) {
      if (user.id == _selectedId) selected = user;
    }

    return PopScope(
      // Back from the PIN goes to the tiles; from the tiles, nowhere.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selected != null && !_checking) _select(null);
      },
      child: Scaffold(
        key: const ValueKey('user-login'),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: selected == null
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
            child: Text(l10n.userLoginTitle, maxLines: 1),
          ),
        ),
        body: SafeArea(
          child: selected == null
              ? _tiles(session)
              : _pinStep(l10n, theme, session, selected),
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

  Widget _pinStep(
    AppLocalizations l10n,
    ThemeData theme,
    UserSession session,
    AppUser user,
  ) {
    // With the keyboard up on a small phone there are some 300 px for this
    // step: the badge and the margins give way, so that "Continue" stays
    // above the keyboard.
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(compact ? 12 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              SizedBox(height: compact ? 8 : 16),
              TextField(
                key: const ValueKey('user-login-pin'),
                controller: _pin,
                focusNode: _pinFocus,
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
                  labelText: l10n.pinLabel,
                  errorText: _error,
                  errorMaxLines: 3,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('user-login-ok'),
                  onPressed: _checking ? null : () => _submit(user),
                  child: Text(l10n.pinConfirmAction),
                ),
              ),
              // (On a client of a shop the Owner's PIN is reset on the main
              // device: said here, never a reset that is refused on Save.)
              if (user.isPrimary && DeviceGate.isClient)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    l10n.hubOnlyPinForgot,
                    key: const ValueKey('user-login-forgot-hub-only'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              else if (user.isPrimary)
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
