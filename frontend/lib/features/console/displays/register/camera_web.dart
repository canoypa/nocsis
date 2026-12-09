import 'dart:js_interop';

import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:web/web.dart' as web;

extension type _PermissionDescriptor._(JSObject _) implements JSObject {
  external factory _PermissionDescriptor({String name});
}

/// 指で操作する端末か。幅で決めると、スマホを横にしただけで読み取りの欄が消える
bool isTouchDevice() => web.window.matchMedia('(pointer: coarse)').matches;

/// 読み取りの欄を出すのは、指で操作する端末にカメラがあるときだけ。
/// 許可が変わるたびに流す。拒まれた後にサイトの設定で許可されたら、読み込み直さずに使える
Stream<CameraAvailability> watchCamera() async* {
  if (!isTouchDevice()) {
    yield CameraAvailability.none;
    return;
  }

  try {
    final devices = await web.window.navigator.mediaDevices
        .enumerateDevices()
        .toDart;
    if (!devices.toDart.any((device) => device.kind == 'videoinput')) {
      yield CameraAvailability.none;
      return;
    }
  } catch (_) {
    // https でないページでは mediaDevices が無い
    yield CameraAvailability.none;
    return;
  }

  final web.PermissionStatus status;
  try {
    status = await web.window.navigator.permissions
        .query(_PermissionDescriptor(name: 'camera'))
        .toDart;
  } catch (_) {
    // Firefox は camera の許可を問い合わせられない
    yield CameraAvailability.prompt;
    return;
  }

  CameraAvailability availability() => switch (status.state) {
    'granted' => CameraAvailability.granted,
    'denied' => CameraAvailability.denied,
    _ => CameraAvailability.prompt,
  };
  yield availability();
  yield* web.EventStreamProviders.changeEvent
      .forTarget(status)
      .map((_) => availability());
}
