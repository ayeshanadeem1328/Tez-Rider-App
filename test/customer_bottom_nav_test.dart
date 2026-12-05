import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/widgets/customer/customer_bottom_nav.dart';

const _active = Color(0xFF1B5E20);
const _inactive = Color(0xFF6B6B8A);

Future<void> _pump(WidgetTester tester,
    {required double width, int selected = 0, double textScale = 1.0, ValueChanged<int>? onSelect}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        bottomNavigationBar: CustomerBottomNavBar(
          selectedIndex: selected,
          onSelect: onSelect ?? (_) {},
          activeColor: _active,
          inactiveColor: _inactive,
          backgroundColor: Colors.white,
        ),
      ),
    ),
  ));
}

void main() {
  const labels = ['Home', 'Orders', 'Personal Services', 'Profile'];

  test('exactly four destinations in the required order', () {
    expect(CustomerBottomNavBar.destinations.map((d) => d.label), labels);
    expect(CustomerBottomNavBar.destinations[2].activeIcon, Icons.two_wheeler_rounded);
    expect(CustomerBottomNavBar.destinations.any((d) => d.activeIcon == Icons.bolt_rounded), isFalse);
  });

  testWidgets('all four labels are always visible, each directly under its icon', (tester) async {
    await _pump(tester, width: 412, selected: 1);
    for (var i = 0; i < labels.length; i++) {
      final label = find.text(labels[i]);
      expect(label, findsOneWidget);
      final d = CustomerBottomNavBar.destinations[i];
      final icon = find.byIcon(i == 1 ? d.activeIcon : d.inactiveIcon);
      expect(icon, findsOneWidget);
      final iconBox = tester.getRect(icon);
      final labelBox = tester.getRect(label);
      expect(labelBox.top, greaterThanOrEqualTo(iconBox.bottom)); // below the icon
      expect((labelBox.center.dx - iconBox.center.dx).abs(), lessThan(2)); // centred under it
    }
    // Icons share one baseline.
    final tops = [
      for (var i = 0; i < 4; i++)
        tester.getRect(find.byIcon(i == 1
                ? CustomerBottomNavBar.destinations[i].activeIcon
                : CustomerBottomNavBar.destinations[i].inactiveIcon))
            .top,
    ];
    expect(tops.toSet().length, 1);
  });

  testWidgets('selected item uses the active colour, others the inactive colour', (tester) async {
    await _pump(tester, width: 412, selected: 2);
    Text t(String s) => tester.widget<Text>(find.text(s));
    expect(t('Personal Services').style!.color, _active);
    expect(t('Personal Services').style!.fontWeight, FontWeight.w800);
    expect(t('Home').style!.color, _inactive);
    expect(t('Profile').style!.color, _inactive);
  });

  testWidgets('tapping each item reports its index (Personal Services = 2)', (tester) async {
    final taps = <int>[];
    await _pump(tester, width: 412, onSelect: taps.add);
    for (final l in labels) {
      await tester.tap(find.text(l));
    }
    expect(taps, [0, 1, 2, 3]);
  });

  for (final width in [320.0, 360.0, 412.0, 600.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('no overflow or clipping at ${width.toInt()} px, text x$scale', (tester) async {
        await _pump(tester, width: width, textScale: scale);
        expect(tester.takeException(), isNull);
        for (final l in labels) {
          expect(find.text(l), findsOneWidget);
        }
        // Each destination gives at least a 48 dp touch target.
        final item = tester.getSize(find.ancestor(of: find.text('Orders'), matching: find.byType(InkWell)).first);
        expect(item.width, greaterThanOrEqualTo(48));
        expect(item.height, greaterThanOrEqualTo(48));
      });
    }
  }
}
