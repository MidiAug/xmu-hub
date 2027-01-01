import 'package:flutter/services.dart';

enum PinState { pending, pinned, unavailable, interrupted, expired, failed }

class AndroidFocusPin {
  static const _channel = MethodChannel('xmu_hub/focus_pin');

  Future<PinState> _call(String method, DateTime end) async {
    try {
      final value = await _channel
          .invokeMethod<String>(method, end.millisecondsSinceEpoch)
          .timeout(const Duration(seconds: 3));
      return PinState.values.byName(value!);
    } catch (_) {
      return method == 'release' ? PinState.failed : PinState.unavailable;
    }
  }

  Future<PinState> request(DateTime end) => _call('request', end);
  Future<PinState> status(DateTime end) => _call('status', end);
  Future<PinState> release(DateTime end) => _call('release', end);
}
