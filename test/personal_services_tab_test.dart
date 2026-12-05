import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_application_1/widgets/customer/customer_track_tab.dart';

Widget _host(Widget child, {double textScale = 1.0}) => GetMaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: child),
      ),
    );

CustomerTrackTab _tab(List<PersonalErrand> errands) => CustomerTrackTab(
      errands: errands,
      cardColor: Colors.white,
      textColor: const Color(0xFF1A1340),
      textSubColor: const Color(0xFF6B6B8A),
    );

void main() {
  final live = PersonalErrand.fromJson({
    'id': 7,
    'customer_id': 1,
    'title': 'Tailor pick & return',
    'category': 'Tailor',
    'status': 'ACCEPTED',
  });
  final done = PersonalErrand.fromJson({
    'id': 8,
    'customer_id': 1,
    'title': 'Market shopping',
    'category': 'Shopping',
    'status': 'COMPLETED',
  });

  testWidgets('shows hero, services, how it works and the restriction note', (tester) async {
    await tester.pumpWidget(_host(_tab(const [])));
    expect(find.text('Personal Services'), findsOneWidget);
    expect(find.text('Request a Rider'), findsOneWidget);
    expect(find.text('Live tracking'), findsOneWidget);
    expect(find.text('What do you need?'), findsOneWidget);
    expect(find.text('8 services'), findsOneWidget);
    expect(find.text('Market Shopping'), findsOneWidget);
    expect(find.text('Custom Request'), findsOneWidget);
    expect(find.text('How it works'), findsOneWidget);
    expect(find.text('ACTIVE REQUEST'), findsNothing);
    expect(find.text('Recent requests'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live request shows the active card; finished ones show Repeat', (tester) async {
    await tester.pumpWidget(_host(_tab([live, done])));
    expect(find.text('ACTIVE REQUEST'), findsOneWidget);
    expect(find.text('Tailor pick & return'), findsOneWidget);
    expect(find.text('Rider assigned'), findsOneWidget);
    expect(find.text('Recent requests'), findsOneWidget);
    expect(find.text('Market shopping'), findsOneWidget);
    expect(find.text('Repeat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no overflow at large text size', (tester) async {
    await tester.pumpWidget(_host(_tab([live, done]), textScale: 1.3));
    expect(tester.takeException(), isNull);
  });
}
