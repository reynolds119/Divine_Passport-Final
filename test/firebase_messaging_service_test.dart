import 'package:divine_passport/core/firebase_messaging_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Firebase setup failures do not escape initialization', () async {
    await expectLater(FirebaseMessagingService.initialize(), completes);
  });
}
