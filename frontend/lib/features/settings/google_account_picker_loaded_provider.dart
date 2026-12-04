import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token.dart';

final googleAccountPickerLoadedProvider = FutureProvider.autoDispose(
  (ref) => loadGoogleAccountPicker(),
);
