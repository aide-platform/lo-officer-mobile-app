import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liaison_officer/core/services/lo_firebase_monitor.dart';

/// Result of the native checks in `DeviceIntegrity.kt` (Android) and
/// `DeviceIntegrity.swift` (iOS) (VAPT HIGH-05, CIRA audit).
class DeviceIntegrityResult {
  const DeviceIntegrityResult({
    this.rooted = false,
    this.emulator = false,
    this.hooked = false,
    this.debuggerAttached = false,
    this.debuggable = false,
    this.signatureValid,
    this.reasons = const [],
  });

  factory DeviceIntegrityResult.fromMap(Map<dynamic, dynamic> map) =>
      DeviceIntegrityResult(
        rooted: map['rooted'] == true,
        emulator: map['emulator'] == true,
        hooked: map['hooked'] == true,
        debuggerAttached: map['debuggerAttached'] == true,
        debuggable: map['debuggable'] == true,
        signatureValid: map['signatureValid'] as bool?,
        reasons:
            (map['reasons'] as List?)?.map((e) => '$e').toList() ?? const [],
      );

  /// Rooted Android phone or jailbroken iPhone.
  final bool rooted;
  final bool emulator;
  final bool hooked;
  final bool debuggerAttached;

  /// Debug build of the app itself; never warned about.
  final bool debuggable;

  /// False = app re-signed, decrypted or edited; null = not checked.
  final bool? signatureValid;
  final List<String> reasons;

  /// Something worth telling the user about. An emulator alone is not:
  /// testers and auditors use them.
  bool get atRisk =>
      rooted ||
      hooked ||
      signatureValid == false ||
      (debuggerAttached && !debuggable);
}

/// Runs the device checks once at start-up and logs them. Release builds
/// block a rooted, hooked or re-signed device (CIRA audit); there is no
/// warn-only mode any more. MainActivity (Android) and IntegrityBlocker
/// (iOS) enforce the same rule natively.
class DeviceIntegrity {
  DeviceIntegrity._();

  static const _channel = MethodChannel('com.bel.liaison_officer/security');

  static DeviceIntegrityResult? _last;
  static DeviceIntegrityResult? get last => _last;

  /// Leaves the app from the blocking screen. iOS ignores
  /// [SystemNavigator.pop], so there the native side exits.
  static Future<void> closeApp() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        await _channel.invokeMethod<void>('closeApp');
        return;
      } catch (_) {}
    }
    await SystemNavigator.pop();
  }

  /// Platforms with native checks behind [_channel].
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Hardware key attestation for the server-side device check (CIRA / VAPT
  /// root-detection finding). Returns the attestation certificate chain
  /// (leaf first, base64 DER) for [challenge], or null when the device cannot
  /// produce one. Android only for now; iOS App Attest is a separate step.
  static Future<List<String>?> attest(List<int> challenge) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final chain = await _channel.invokeMethod<List<dynamic>>(
        'attest',
        {'challenge': Uint8List.fromList(challenge)},
      );
      return chain?.map((e) => '$e').toList(growable: false);
    } catch (e) {
      if (kDebugMode) debugPrint('Device attestation skipped: $e');
      return null;
    }
  }

  static Future<DeviceIntegrityResult> check() async {
    if (!supported) return _last = const DeviceIntegrityResult();
    try {
      final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('check');
      _last = map == null
          ? const DeviceIntegrityResult()
          : DeviceIntegrityResult.fromMap(map);
    } catch (e) {
      if (kDebugMode) debugPrint('Device integrity check skipped: $e');
      _last = const DeviceIntegrityResult();
    }
    final r = _last!;
    LoFirebaseMonitor.instance.logDeviceIntegrity(
      rooted: r.rooted,
      emulator: r.emulator,
      hooked: r.hooked,
      debuggerAttached: r.debuggerAttached,
      signatureValid: r.signatureValid,
    );
    // Never in release logs: they would tell an attacker which check fired.
    if (kDebugMode && r.reasons.isNotEmpty) {
      debugPrint('Device integrity: ${r.reasons.join(', ')}');
    }
    return r;
  }
}

/// Wraps the app. On an unsafe device in a release build it replaces the
/// whole app with a blocking screen: the app below is never built, so no
/// screen, session or API call is reachable, and the screen cannot be
/// dismissed. Its only action closes the app.
class DeviceIntegrityGate extends StatelessWidget {
  const DeviceIntegrityGate({
    super.key,
    required this.result,
    required this.child,
    this.enforce = kReleaseMode,
  });

  final DeviceIntegrityResult result;
  final Widget child;

  /// Off in debug and profile builds so developers can work on emulators
  /// and rooted test phones. Tests turn it on.
  final bool enforce;

  @override
  Widget build(BuildContext context) {
    final r = result;
    if (!r.atRisk || !enforce) return child;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.gpp_bad_outlined,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text('App blocked', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(
                r.signatureValid == false
                    ? 'This copy of the app has been modified and is not the '
                          'official Aero India LO app. Uninstall it and install '
                          'the app from the official source.'
                    : 'This device is '
                          '${defaultTargetPlatform == TargetPlatform.iOS ? 'jailbroken' : 'rooted'} '
                          'or running tools that can read or change app data. '
                          'For security, the Aero India LO app cannot be used '
                          'on it.',
              ),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: DeviceIntegrity.closeApp,
                  child: const Text('Close app'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
