import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/addon_model.dart';
import 'package:flutter_application_1/widgets/addon_picker.dart';

void main() {
  test('splits product and size', () {
    expect(splitAddonName('Coca-Cola Regular'), ('Coca-Cola', 'Regular'));
    expect(splitAddonName('Coca-Cola 500ml'), ('Coca-Cola', '500ml'));
    expect(splitAddonName('Pepsi 1 Litre'), ('Pepsi', '1 Litre'));
    expect(splitAddonName('7Up 1.5 Litre'), ('7Up', '1.5 Litre'));
    expect(splitAddonName('Mineral Water Small (500ml)'), ('Mineral Water', 'Small (500ml)'));
    expect(splitAddonName('Mineral Water Large (1.5L)'), ('Mineral Water', 'Large (1.5L)'));
    expect(splitAddonName('Fresh Lime'), ('Fresh Lime', ''));
    expect(splitAddonName('Mint Margarita'), ('Mint Margarita', ''));
  });

  test('one tile per drink across size groups, sizes in order', () {
    AddonGroup g(String id, List<String> names) => AddonGroup(
          id: id,
          vendorId: '1',
          name: 'G$id',
          options: [
            for (var i = 0; i < names.length; i++)
              AddonOption(id: '$id$i', groupId: id, name: names[i], price: 100),
          ],
        );
    final items = buildAddonItems([
      g('1', ['Coca-Cola Regular', 'Pepsi Regular']),
      g('2', ['Coca-Cola 500ml', 'Pepsi 500ml']),
      g('3', ['Coca-Cola 1.5 Litre']),
      g('4', ['Fresh Lime']),
    ]);
    expect(items.map((e) => e.name), ['Coca-Cola', 'Pepsi', 'Fresh Lime']);
    expect(items.first.variants.map((v) => v.sizeLabel), ['Regular', '500ml', '1.5 Litre']);
    expect(items.last.hasSizes, isFalse);
  });
}

