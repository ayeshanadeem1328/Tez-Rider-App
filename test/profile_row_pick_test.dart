import 'package:flutter_application_1/controllers/current_user_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List rows = <Map<String, dynamic>>[
    {'id': 1, 'role': 'customer', 'name': 'Sara'},
    {'id': 2, 'role': 'Rider', 'name': 'Sara'},
  ];

  test('picks the row whose role matches, from a typed Supabase list', () {
    expect(CurrentUserController.pickProfileRow(rows, 'rider')['id'], 2);
    expect(CurrentUserController.pickProfileRow(rows, 'customer')['id'], 1);
  });

  test('falls back to the first row when no role matches', () {
    expect(CurrentUserController.pickProfileRow(rows, 'vendor')['id'], 1);
    expect(CurrentUserController.pickProfileRow(rows, '')['id'], 1);
  });

  test('the old firstWhere/orElse pattern really failed on this list', () {
    expect(
      () => rows.firstWhere((r) => r['role'] == 'vendor', orElse: () => rows.first),
      throwsA(isA<TypeError>()),
    );
  });
}
