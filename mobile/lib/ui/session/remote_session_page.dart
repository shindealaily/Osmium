import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/input/hid_key_map.dart';
import '../../core/models/account_models.dart';
import '../../core/models/osmium_settings.dart';
import '../../core/models/remote_session_profile.dart';
import '../../services/session/remote_session_controller.dart';
import '../../state/app_controller.dart';
import '../auth/captcha_webview_page.dart';
import 'widgets/session_signals.dart';
import 'widgets/session_view.dart';
import 'widgets/virtual_keyboard_overlay.dart';

class RemoteSessionPage extends ConsumerStatefulWidget {
  const RemoteSessionPage({super.key, required this.request});

  final SessionConnectRequest request;

  @override
  ConsumerState<RemoteSessionPage> createState() => _RemoteSessionPageState();
}

class _RemoteSessionPageState extends ConsumerState<RemoteSessionPage> {
  late final RemoteSessionController _session;
  late final SessionSignals _signals;
  late final AppLifecycleListener? _lifecycle;
  bool _panelOpen = false;
  KeyboardOverlayMode _keyboardMode = KeyboardOverlayMode.none;

  @override
  void initState() {
    super.initState();
    final app = ref.read(appControllerProvider);
    final deviceId = widget.request.targetDeviceId;
    final profile = app.sessionProfileFor(deviceId);
    _session = RemoteSessionController(
      engine: ref.read(osmiumEngineProvider),
      platformBridge: ref.read(platformBridgeProvider),
      signaling: ref.read(signalingClientProvider),
      initialSettings: profile.apply(app.settings),
      profile: profile,
      onProfileChanged: (p) => app.saveSessionProfile(deviceId, p),
      solveCaptcha: _solveCaptcha,
      refreshAuthToken: app.refreshLtokenForRemoteConnect,
      onDesktopWallpaperReceived: (deviceId, bytes) {
        app.saveDeviceWallpaper(deviceId, bytes);
      },
    );
    _signals = SessionSignals(_session);
    _lifecycle = Platform.isIOS
        ? AppLifecycleListener(onInactive: _session.releaseHeldInput)
        : null;

    scheduleMicrotask(_startConnect);
  }

  Future<void> _startConnect() async {
    final app = ref.read(appControllerProvider);
    app.recordConnectionHistory(
      deviceId: widget.request.targetDeviceId,
      deviceName: widget.request.targetDeviceName,
      savedAccessCode: widget.request.sameAccount
          ? ''
          : widget.request.accessCode,
      sameAccount: widget.request.sameAccount,
    );
    String ltoken = app.accountService.currentLtoken;
    final sess = app.accountService.session;
    if (app.accountService.isLoggedIn &&
        (ltoken.isEmpty ||
            sess == null ||
            sess.isLtokenExpiringSoon ||
            !app.signaling.isAccountAuthenticated)) {
      ltoken = (await app.refreshLtokenForRemoteConnect()) ??
          app.accountService.currentLtoken;
    } else {
      await app.accountService.ensureAuthenticated();
      ltoken = app.accountService.currentLtoken;
    }
    if (!mounted) return;
    await _session.connect(
      widget.request,
      ltoken: ltoken,
    );
  }

  Future<bool> _solveCaptcha(AccountChallengeInfo challenge) async {
    if (!mounted) return false;
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => CaptchaWebViewPage(
          challenge: challenge,
          accountService: ref.read(accountServiceProvider),
        ),
      ),
    );
    return result != null;
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _signals.dispose();
    _session.dispose();
    super.dispose();
  }

  Future<void> _exitSession() async {
    await _session.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  void _updateSettings(OsmiumSettings next) {
    final changed = RemoteSessionProfile.diff(_session.settings, next);
    _session.applySettings(next);
    if (changed.isEmpty) return;
    final app = ref.read(appControllerProvider);
    _session.profile.settings.addAll(changed);
    app.saveSessionProfile(widget.request.targetDeviceId, _session.profile);
    app.updateSettingsFromSession(changed);
    setState(() {});
  }

  void _toggleControlMode() {
    final cur = _session.settings;
    final nextMode = cur.controlMode == ControlMode.directTouch
        ? ControlMode.precisionMouse
        : ControlMode.directTouch;
    _updateSettings(cur.copyWith(controlMode: nextMode));
  }

  void _openPanel() {
    if (Platform.isIOS) _session.releaseHeldInput();
    if (Platform.isIOS && _session.pointerCaptureActive) {
      unawaited(_session.togglePointerCapture());
    }
    setState(() {
      _keyboardMode = KeyboardOverlayMode.none;
      _panelOpen = true;
    });
  }

  void _closePanel() {
    if (_panelOpen) setState(() => _panelOpen = false);
  }

  void _setKeyboardMode(KeyboardOverlayMode mode) {
    if (Platform.isIOS && mode != KeyboardOverlayMode.none) {
      _session.releaseHeldInput();
    }
    setState(() {
      if (mode != KeyboardOverlayMode.none) _panelOpen = false;
      _keyboardMode = mode;
    });
  }

  KeyEventResult _onPhysicalKey(FocusNode node, KeyEvent event) {
    if (!Platform.isIOS ||
        _panelOpen ||
        _keyboardMode != KeyboardOverlayMode.none ||
        ModalRoute.of(context)?.isCurrent != true ||
        _session.phase != SessionPhase.streaming ||
        _session.viewOnly) {
      return KeyEventResult.ignored;
    }
    final key = HidKeyMap.lookup(event.physicalKey.usbHidUsage);
    if (key == null) return KeyEventResult.ignored;
    _session.sendKey(key, event is! KeyUpEvent);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final settings = _session.settings;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_panelOpen) {
          _closePanel();
          return;
        }
        if (_keyboardMode != KeyboardOverlayMode.none) {
          setState(() => _keyboardMode = KeyboardOverlayMode.none);
          return;
        }
        await _exitSession();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: Focus(
          autofocus: Platform.isIOS,
          canRequestFocus: Platform.isIOS,
          onKeyEvent: _onPhysicalKey,
          onFocusChange: (focused) {
            if (Platform.isIOS && !focused) _session.releaseHeldInput();
          },
          child: SessionView(
            controller: _session,
            signals: _signals,
            settings: settings,
            panelOpen: _panelOpen,
            keyboardMode: _keyboardMode,
            onOpenPanel: _openPanel,
            onClosePanel: _closePanel,
            onToggleControlMode: _toggleControlMode,
            onKeyboardModeChanged: _setKeyboardMode,
            onSettingsChanged: _updateSettings,
            onDisconnect: _exitSession,
            onRetry: _startConnect,
          ),
        ),
      ),
    );
  }
}
