import 'package:nocsis/features/console/displays/register/camera.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'camera_availability_provider.g.dart';

@riverpod
Stream<CameraAvailability> cameraAvailability(Ref ref) => watchCamera();
