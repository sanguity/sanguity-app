/// The computer's side of a test that `flutter drive` runs: scripts/test_android_measure.sh, as `flutter test` has debug builds only.
library;

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(timeout: const Duration(hours: 3), responseDataCallback: null);
