import 'package:flutter_test/flutter_test.dart';
import 'package:careerwise_ai/main.dart';

void main() {
  group('CareerWise Application Tests', () {
    test('CareerWiseApp can be instantiated', () {
      const app = CareerWiseApp();

      expect(app, isA<CareerWiseApp>());
    });

    test('AuthGate can be instantiated', () {
      const authGate = AuthGate();

      expect(authGate, isA<AuthGate>());
    });
  });
}