import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Platform bridge to MainActivity for FLAG_SECURE, Keep Screen On,
/// hardware volume-key reader page turns, and Biometric/PIN App Lock.
class KomaraPlatformBridge {
  static const MethodChannel _method = MethodChannel('ripe.komara/platform');
  static const EventChannel _volumeEvents = EventChannel('ripe.komara/volume_keys');
  final LocalAuthentication _localAuth = LocalAuthentication();

  Future<void> setFlagSecure(bool enabled) async {
    try {
      await _method.invokeMethod('setFlagSecure', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _method.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> setVolumeKeyIntercept(bool enabled) async {
    try {
      await _method.invokeMethod('setVolumeKeyIntercept', {'enabled': enabled});
    } catch (_) {}
  }

  Stream<String> volumeKeyStream() {
    return _volumeEvents.receiveBroadcastStream().map((event) => event.toString());
  }

  Future<bool> authenticateBiometric({required String reason}) async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics || await _localAuth.isDeviceSupported();
      if (!canCheck) return true;
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }
}
