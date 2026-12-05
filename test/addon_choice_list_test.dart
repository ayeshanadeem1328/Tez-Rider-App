import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:flutter_application_1/models/addon_model.dart';
import 'package:flutter_application_1/widgets/addon_choice_list.dart';
import 'package:flutter_application_1/widgets/addon_image.dart';

void main() {
  AddonGroup group(String id, String name, List<String> options,
          {int max = 1, bool required = false, double price = 100}) =>
      AddonGroup(
        id: id,
        vendorId: '1',
        name: name,
        isRequired: required,
        minSelections: required ? 1 : 0,
        maxSelections: max,
        options: [
          for (var i = 0; i < options.length; i++)
            AddonOption(id: '$id-$i', groupId: id, name: options[i], price: price),
        ],
      );

  Widget host(List<AddonGroup> groups, Map<String, int> chosen) => GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => AddonChoiceList(
                groups: groups,
                qtyOf: (id) => chosen[id] ?? 0,
                onSetQty: (g, o, q) {
                  setState(() => q <= 0 ? chosen.remove(o.id) : chosen[o.id] = q);
                  return true;
                },
              ),
            ),
          ),
        ),
      );

  test('only drinks count as drinks (pictures)', () {
    expect(AddonArt.isDrink('Pepsi Regular', 'Soft Drinks — Regular'), isTrue);
    expect(AddonArt.isDrink('Mineral Water Small (500ml)'), isTrue);
    expect(AddonArt.isDrink('Fresh Lime'), isTrue);
    expect(AddonArt.isDrink('Ketchup', 'Sauces'), isFalse);
    expect(AddonArt.isDrink('Mayo', 'Sauces'), isFalse);
    expect(AddonArt.isDrink('Raita', 'Raita'), isFalse);
  });

  test('the four menu drinks use their bundled photos', () {
    expect(AddonImage.assetFor('Coca-Cola 345ml'), 'assets/images/drink_coca_cola.png');
    expect(AddonImage.assetFor('Mirinda 345ml'), 'assets/images/drink_mirinda.png');
    expect(AddonImage.assetFor('7Up 345ml'), 'assets/images/drink_7up.png');
    expect(AddonImage.assetFor('Mineral Water Regular'), 'assets/images/drink_mineral_water.png');
    expect(AddonImage.assetFor('Raita'), 'assets/images/side_raita.png');
    expect(AddonImage.assetFor('White Sauce'), 'assets/images/side_white_sauce.png');
    expect(AddonImage.assetFor('Ketchup'), isNull);
  });

  testWidgets('single-choice group switches like a radio', (tester) async {
    final chosen = <String, int>{};
    await tester.pumpWidget(host([group('d', 'Choose your drink', ['Pepsi', '7Up'], required: true)], chosen));

    expect(find.text('Required'), findsOneWidget);
    await tester.tap(find.text('Pepsi'));
    await tester.pump();
    expect(chosen, {'d-0': 1});

    await tester.tap(find.text('7Up'));
    await tester.pump();
    expect(chosen, {'d-1': 1});

    // A required single choice cannot be cleared by tapping it again.
    await tester.tap(find.text('7Up'));
    await tester.pump();
    expect(chosen, {'d-1': 1});
  });

  testWidgets('multi-choice group toggles checkboxes and shows prices', (tester) async {
    final chosen = <String, int>{};
    await tester.pumpWidget(host([group('s', 'Sauces', ['Garlic Dip', 'White Sauce'], max: 2, price: 40)], chosen));

    expect(find.text('Optional'), findsOneWidget);
    expect(find.text('+ Rs. 40'), findsNWidgets(2));
    // Only the sauce with a bundled photo (White Sauce) gets a picture.
    expect(find.byType(AddonImage), findsOneWidget);

    await tester.tap(find.text('Garlic Dip'));
    await tester.tap(find.text('White Sauce'));
    await tester.pump();
    expect(chosen, {'s-0': 1, 's-1': 1});

    await tester.tap(find.text('Garlic Dip'));
    await tester.pump();
    expect(chosen, {'s-1': 1});
  });

  testWidgets('long lists collapse behind "Show more"', (tester) async {
    final chosen = <String, int>{};
    await tester.pumpWidget(host([
      group('d', 'Soft Drinks — Regular',
          ['Coca-Cola Regular', 'Pepsi Regular', 'Sprite Regular', '7Up Regular', 'Fanta Regular', 'Mirinda Regular', 'Mountain Dew Regular'],
          max: 5),
    ], chosen));

    expect(find.text('Mountain Dew Regular'), findsNothing);
    expect(find.byType(AddonImage), findsNWidgets(5)); // drinks have pictures
    await tester.tap(find.textContaining('Show more'));
    await tester.pump();
    expect(find.text('Mountain Dew Regular'), findsOneWidget);
  });
}
