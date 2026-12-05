import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_application_1/widgets/customer/customer_errands_widgets.dart';

Widget _host(Widget child, {double textScale = 1.0}) => GetMaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

PersonalServicesSection _section(List<PersonalErrand> errands) => PersonalServicesSection(
      errands: errands,
      cardColor: Colors.white,
      textColor: const Color(0xFF1A1340),
      textSubColor: const Color(0xFF6B6B8A),
    );

void main() {
  testWidgets('shows the Personal Services section with the Personal Errands card', (tester) async {
    await tester.pumpWidget(_host(_section(const [])));
    expect(find.text('Personal Services'), findsOneWidget);
    expect(find.text('Tasks a rider does for you'), findsOneWidget);
    expect(find.text('Personal Errands'), findsOneWidget);
    expect(find.text('Request a Rider'), findsOneWidget);
    expect(find.textContaining('Active:'), findsNothing);
  });

  testWidgets('primary action has an accessible touch target (>= 48 dp)', (tester) async {
    await tester.pumpWidget(_host(_section(const [])));
    // `is FilledButton`, not the exact type: on some Flutter versions
    // FilledButton.icon builds a private subclass.
    final button = find.ancestor(
      of: find.text('Request a Rider'),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    );
    final size = tester.getSize(button.first);
    expect(size.height, greaterThanOrEqualTo(48));
    expect(size.width, greaterThanOrEqualTo(48));
  });

  testWidgets('service card and its button both open the service', (tester) async {
    var opened = 0;
    final entry = CustomerServiceEntry(
      title: 'Test Service',
      description: 'Short description',
      icon: Icons.two_wheeler_rounded,
      actionLabel: 'Open',
      onOpen: () => opened++,
    );
    await tester.pumpWidget(_host(CustomerServiceCard(
      entry: entry,
      accent: Colors.green,
      cardColor: Colors.white,
      textColor: Colors.black,
      textSubColor: Colors.black54,
    )));
    await tester.tap(find.text('Open'));
    await tester.tap(find.text('Short description'));
    expect(opened, 2);
  });

  testWidgets('shows a live errand row only while an errand is active', (tester) async {
    final live = PersonalErrand.fromJson({
      'id': 7,
      'customer_id': 1,
      'title': 'Buy items from the bazaar',
      'description': 'x',
      'status': 'ACCEPTED',
    });
    final done = PersonalErrand.fromJson({'id': 8, 'customer_id': 1, 'title': 'Old', 'status': 'COMPLETED'});
    await tester.pumpWidget(_host(_section([done, live])));
    expect(find.text('Active: Buy items from the bazaar'), findsOneWidget);
    expect(find.textContaining('Rider Assigned'), findsOneWidget);
  });

  testWidgets('stays readable without overflow at large text size', (tester) async {
    await tester.pumpWidget(_host(_section(const []), textScale: 1.3));
    expect(tester.takeException(), isNull);
    expect(find.text('Request a Rider'), findsOneWidget);
  });

  test('services list is data-driven (one entry today)', () {
    final services = PersonalServicesSection.services;
    expect(services.map((s) => s.title), ['Personal Errands']);
    expect(services.first.actionLabel, 'Request a Rider');
  });
}
