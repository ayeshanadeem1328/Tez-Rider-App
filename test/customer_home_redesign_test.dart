import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/controllers/cart_controller.dart';
import 'package:flutter_application_1/controllers/notification_controller.dart';
import 'package:flutter_application_1/controllers/vendor_info_controller.dart';
import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/widgets/customer/customer_categories_bar.dart';
import 'package:flutter_application_1/widgets/customer/customer_home_sections.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const green = Color(0xFF1B5E20);

void main() {
  test('greeting follows the time of day', () {
    expect(CustomerHomeHeader.greetingFor(DateTime(2026, 1, 1, 8)), 'Good morning');
    expect(CustomerHomeHeader.greetingFor(DateTime(2026, 1, 1, 14)), 'Good afternoon');
    expect(CustomerHomeHeader.greetingFor(DateTime(2026, 1, 1, 20)), 'Good evening');
  });

  test('category tiles get line icons; unknown categories keep their emoji', () {
    expect(CustomerCategoriesBar.iconFor('Food'), Icons.restaurant_rounded);
    expect(CustomerCategoriesBar.iconFor('Electronics'), Icons.laptop_rounded);
    expect(CustomerCategoriesBar.iconFor('Something New'), isNull);
  });

  group('widgets', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      // Supabase's PKCE storage reads shared_preferences; answer it in-memory.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'),
        (call) async => call.method == 'getAll' ? <String, Object>{} : true,
      );
      // Controllers read Supabase.instance; a local, never-contacted client
      // with no storage is enough for rendering tests.
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
          authFlowType: AuthFlowType.implicit,
          detectSessionInUri: false,
        ),
      );
    });

    late CartController cart;
    late NotificationController notif;
    late VendorInfoController vendors;

    setUp(() {
      Get.testMode = true;
      cart = CartController();
      notif = _FakeNotif();
      vendors = _FakeVendors();
    });

    Widget wrap(Widget child) => GetMaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

    testWidgets('header shows greeting, welcome line and live badges', (tester) async {
      notif.unreadCount.value = 3;
      await tester.pumpWidget(wrap(CustomerHomeHeader(
        userName: 'Ali Khan',
        profileImageUrl: '',
        notifCtrl: notif,
        cart: cart,
        green: green,
        textColor: Colors.black,
        textSubColor: Colors.grey,
        cardColor: Colors.white,
      )));
      expect(find.textContaining('Ali'), findsOneWidget);
      expect(find.text('Welcome to Tez Rider'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.byTooltip('Cart'), findsOneWidget);
      // Small mic sits right before the notifications bell.
      final mic = find.byTooltip('Voice assistant');
      expect(mic, findsOneWidget);
      final bell = find.byTooltip('Notifications');
      expect(tester.getCenter(mic).dx, lessThan(tester.getCenter(bell).dx));
      expect(tester.getSize(find.descendant(of: mic, matching: find.byType(AnimatedContainer))).width, 36);
    });

    testWidgets('headline highlights "tez"', (tester) async {
      await tester.pumpWidget(wrap(const CustomerHomeHeadline(textColor: Colors.black, green: green)));
      expect(find.textContaining('One fleet.', findRichText: true), findsOneWidget);
    });

    testWidgets('product carousel shows real price and adds to cart', (tester) async {
      final p = ProductModel(
        id: '7',
        vendorId: '3',
        category: 'Food',
        name: 'Zinger Burger',
        description: '',
        price: 650,
        imageUrl: '',
      );
      await tester.pumpWidget(wrap(CustomerProductCarousel(
        products: [p],
        cart: cart,
        vendorInfoCtrl: vendors,
        green: green,
        cardColor: Colors.white,
        textColor: Colors.black,
        textSubColor: Colors.grey,
      )));
      expect(find.text('Zinger Burger'), findsOneWidget);
      expect(find.text('PKR 650'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Add Zinger Burger to cart'));
      await tester.pump(const Duration(seconds: 3));
      expect(cart.totalItems, 1);
    });

    testWidgets('shared product card: fixed height, favourite and own add action', (tester) async {
      var added = 0, faved = 0;
      final p = ProductModel(
        id: '9', vendorId: '3', category: 'Food', name: 'zinger', description: '', price: 650, imageUrl: '');
      Widget tile({String? subtitle}) => CustomerProductTile(
            product: p,
            subtitle: subtitle,
            onAdd: () => added++,
            onOpen: () {},
            isFavourite: false,
            onToggleFavourite: () => faved++,
            green: green,
            cardColor: Colors.white,
            textColor: Colors.black,
            textSubColor: Colors.grey,
          );
      await tester.pumpWidget(wrap(Row(children: [
        SizedBox(width: 160, child: tile()),
        SizedBox(width: 160, child: tile(subtitle: 'Crispy chicken burger')),
      ])));
      final sizes = tester.widgetList<Container>(find.byType(Container)).where((c) => c.constraints?.maxHeight == productTileHeightFor(160));
      expect(sizes.length, 2); // every card has the same fixed height
      expect(find.text('Zinger'), findsNWidgets(2)); // display capitalised
      expect(find.text('Crispy chicken burger'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Add zinger to cart').first);
      await tester.tap(find.bySemanticsLabel('Add to favourites').first);
      expect(added, 1);
      expect(faved, 1);
    });

    testWidgets('offer card shows the real offer title and code', (tester) async {
      await tester.pumpWidget(wrap(const CustomerOfferCard(
        offer: {'title': 'Free Delivery on Orders PKR 600+', 'code': 'FREEDEL'},
        green: green,
      )));
      expect(find.text('Free Delivery on Orders PKR 600+'), findsOneWidget);
      expect(find.text('Special for you · FREEDEL'), findsOneWidget);
    });

    for (final width in [320.0, 360.0, 412.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('restyled home sections fit at $width px, text x$scale', (tester) async {
          tester.view.physicalSize = Size(width, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final p = ProductModel(
              id: '7', vendorId: '3', category: 'Food', name: 'Zinger Burger', description: '', price: 650, imageUrl: '');
          await tester.pumpWidget(GetMaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 2400), textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(children: [
                    CustomerHomeHeader(
                      userName: 'Muhammad Abdullah Khan',
                      profileImageUrl: '',
                      notifCtrl: notif,
                      cart: cart,
                      green: green,
                      textColor: Colors.black,
                      textSubColor: Colors.grey,
                      cardColor: Colors.white,
                    ),
                    const CustomerHomeHeadline(textColor: Colors.black, green: green),
                    CustomerDeliverToBar(
                      point: null,
                      needsAddress: true,
                      showAllStores: true,
                      onToggleAll: () {},
                      onChangeAddress: () {},
                      green: green,
                      cardColor: Colors.white,
                      textColor: Colors.black,
                      textSubColor: Colors.grey,
                    ),
                    CustomerCategoriesBar(
                      categories: const [
                        {'name': 'All', 'image_url': null},
                        {'name': 'Food', 'image_url': null},
                        {'name': 'Electronics', 'image_url': null},
                      ],
                      selectedIndex: 1,
                      onSelectIndex: (_) {},
                      purple: green,
                      cardSubColor: Colors.white,
                      textColor: Colors.black,
                      textSubColor: Colors.grey,
                    ),
                    CustomerProductCarousel(
                      products: [p, p],
                      cart: cart,
                      vendorInfoCtrl: vendors,
                      green: green,
                      cardColor: Colors.white,
                      textColor: Colors.black,
                      textSubColor: Colors.grey,
                    ),
                    const CustomerOfferCard(
                      offer: {'title': 'Free Delivery on Orders PKR 600 and above', 'code': 'FREEDEL'},
                      green: green,
                    ),
                    CustomerAssistantCard(
                      green: green,
                      cardColor: Colors.white,
                      textColor: Colors.black,
                      textSubColor: Colors.grey,
                      onTap: () {},
                    ),
                  ]),
                ),
              ),
            ),
          ));
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('Zinger Burger'), findsNWidgets(2));
          expect(find.text('Ask Tez AI'), findsOneWidget);
        });
      }
    }
  });
}

class _FakeNotif extends NotificationController {
  @override
  // ignore: must_call_super
  void onInit() {} // skip the network load in tests
}

class _FakeVendors extends VendorInfoController {
  @override
  // ignore: must_call_super
  void onInit() {} // skip the network load in tests
}
