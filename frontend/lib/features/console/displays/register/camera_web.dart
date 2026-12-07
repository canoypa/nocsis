import 'dart:js_interop';

import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:web/web.dart' as web;

extension type _PermissionDescriptor._(JSObject _) implements JSObject {
  external factory _PermissionDescriptor({String name});
}

/// 指で操作する端末か。幅で決めると、スマホを横にしただけで読み取りの欄が消える
bool isTouchDevice() => web.window.matchMedia('(pointer: coarse)').matches;

/// 読み取りの欄を出すのは、指で操作する端末にカメラがあるときだけ
Future<CameraAvailability> checkCamera() async {
  if (!isTouchDevice()) return CameraAvailability.none;

  try {
    final devices = await web.window.navigator.mediaDevices
        .enumerateDevices()
        .toDart;
    if (!devices.toDart.any((device) => device.kind == 'videoinput')) {
      return CameraAvailability.none;
    }
  } catch (_) {
    // https でないページでは mediaDevices が無い
    return CameraAvailability.none;
  }

  try {
    final status = await web.window.navigator.permissions
        .query(_PermissionDescriptor(name: 'camera'))
        .toDart;
    return switch (status.state) {
      'granted' => CameraAvailability.granted,
      'denied' => CameraAvailability.denied,
      _ => CameraAvailability.prompt,
    };
  } catch (_) {
    // Firefox は camera の許可を問い合わせられない
    return CameraAvailability.prompt;
  }
}
