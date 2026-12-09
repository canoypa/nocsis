import 'package:nocsis/features/console/displays/register/camera_availability.dart';

Stream<CameraAvailability> watchCamera() =>
    Stream.value(CameraAvailability.none);

bool isTouchDevice() => false;
