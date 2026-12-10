import 'package:nocsis/features/console/displays/register/camera.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'touch_device_provider.g.dart';

@riverpod
bool touchDevice(Ref ref) => isTouchDevice();
