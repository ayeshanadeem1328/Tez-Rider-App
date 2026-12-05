import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../widgets/app_network_image.dart';
import '../../controllers/cart_controller.dart';
import '../../controllers/product_controller.dart';
import '../../screens/customer/enhanced_checkout_screen.dart';
import '../../theme/theme_colors.dart';
import '../../core/dynamic_translator.dart';
import '../../utils/product_variants.dart';
import '../../widgets/item_addons_section.dart';
import '../../widgets/customer/cart_complementary_section.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final CartController cart = Get.find<CartController>();
  final ProductController productController = Get.find<ProductController>();
  final _supabase = Supabase.instance.client;


  bool _isGift = false;

  final TextEditingController _recNameCtrl = TextEditingController();
  final TextEditingController _recPhoneCtrl = TextEditingController();
  final TextEditingController _recEmailCtrl = TextEditingController();
  final TextEditingController _giftMsgCtrl = TextEditingController();

  static final RegExp _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static const _purple = Color(0xFF1B5E20);

  @override
  void initState() {
    super.initState();
  }


  void _showCheckoutSheet() {
    Map<String, dynamic>? gift;
    if (_isGift) {
      final name = _recNameCtrl.text.trim();
      final phone = _recPhoneCtrl.text.trim();
      final email = _recEmailCtrl.text.trim().toLowerCase();
      if (name.isEmpty || phone.isEmpty || !_emailRe.hasMatch(email)) {
        Get.snackbar('Gift details required'.tr,
            "Please enter the recipient's name, phone and a valid email.".tr,
            backgroundColor: Colors.orange, colorText: Colors.white);
        return;
      }
      final msg = _giftMsgCtrl.text.trim();
      gift = {
        'is_gift': true,
        'recipient_name': name,
        'recipient_phone': phone,
        'recipient_email': email,
        if (msg.isNotEmpty) 'gift_message': msg,
      };
    }
    Get.to(() => EnhancedCheckoutScreen(
      cart: cart,
      customerId: _supabase.auth.currentUser?.id ?? 'unknown',
      gift: gift,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ThemeColors.bg,
      appBar: AppBar(
        title: Text('cart'.tr, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeColors.text)),
        backgroundColor: ThemeColors.card,
        elevation: 0,
        iconTheme: IconThemeData(color: ThemeColors.text),
        centerTitle: true,
      ),
      body: Obx(() {
        if (cart.cartItems.isEmpty) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    height: 260,
                    child: Lottie.asset(
                      'assets/lottie/home_delivery.json',
                      fit: BoxFit.contain,
                      repeat: true,
                      errorBuilder: (_, __, ___) => Icon(Icons.shopping_cart_outlined,
                          size: 80, color: ThemeColors.dark ? Colors.grey.shade700 : Colors.grey.shade300),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The road is clear!'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.2,
                      color: ThemeColors.dark ? const Color(0xFF6FCF97) : _purple,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2994A),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "Add items and we'll be on our way.".tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ThemeColors.textSub),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  ...List.generate(
                    cart.cartItems.length,
                    (i) {
                      final item = cart.cartItems[i];
                      final addons = cart.getItemAddons(i);
                      final addonsUnitTotal = cart.getItemAddonsUnitTotal(item);
                      final basePrice = item['price'] is num
                          ? (item['price'] as num).toDouble()
                          : double.tryParse(item['price']?.toString() ?? '0') ?? 0.0;
                      final itemSubtotal = cart.getItemSubtotal(item);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ThemeColors.card,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.03),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: item['image_url'] != null
                                      ? AppNetworkImage(
                                          imageUrl: item['image_url'],
                                          width: 60,
                                          height: 60,
                                          fit: BoxFit.cover,
                                          placeholder: (context, url) => Container(
                                            width: 60,
                                            height: 60,
                                            color: Colors.grey.shade200,
                                            child: const Icon(Icons.image, color: Colors.grey),
                                          ),
                                          errorWidget: (context, url, error) => Container(
                                            width: 60,
                                            height: 60,
                                            color: Colors.grey.shade200,
                                            child: const Icon(Icons.fastfood, color: Colors.grey),
                                          ),
                                        )
                                      : Container(
                                          width: 60,
                                          height: 60,
                                          color: Colors.grey.shade200,
                                          child: const Icon(Icons.fastfood, color: Colors.grey),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item['name'].toString().trd,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      if (ProductVariants.describe(
                                        size: item['selected_size']?.toString(),
                                        color: item['selected_color']?.toString(),
                                      ).isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            ProductVariants.describe(
                                              size: item['selected_size']?.toString(),
                                              color: item['selected_color']?.toString(),
                                            ),
                                            style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Text(
                                            "PKR ${itemSubtotal.toStringAsFixed(0)}",
                                            style: const TextStyle(
                                              color: _purple,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (addonsUnitTotal > 0) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              "(Base: PKR ${basePrice.toStringAsFixed(0)})",
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, color: Colors.grey),
                                      onPressed: () {
                                        cart.decrementQty(item);
                                        setState(() {});
                                      },
                                    ),
                                    Text(
                                      '${item['qty'] ?? 1}',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline, color: _purple),
                                      onPressed: () {
                                        cart.incrementQty(item);
                                        setState(() {});
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),

                            if (addons.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: addons.map((addon) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEDF7EE),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFFC8E6C9)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '+ ${addon.name.trd} x${addon.qty} (PKR ${(addon.price * addon.qty).toStringAsFixed(0)})',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF1B5E20),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        GestureDetector(
                                          onTap: () {
                                            cart.removeAddonFromItem(i, addon.optionId);
                                            setState(() {});
                                          },
                                          child: const Icon(Icons.close, size: 12, color: Color(0xFF1B5E20)),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],

                            // Vendor's add-on options for this item (extras,
                            // toppings, accessories...). Hidden if none exist.
                            ItemAddonsSection(
                              key: ValueKey('addons_${item['product_id']}_${item['selected_size']}_${item['selected_color']}'),
                              itemIndex: i,
                              item: item,
                              showSuggestions: false,
                              onAddonChanged: () => setState(() {}),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  CartComplementarySection(
                    green: _purple,
                    cardColor: ThemeColors.card,
                    textColor: ThemeColors.text,
                    textSubColor: ThemeColors.textSub,
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    decoration: BoxDecoration(
                      color: ThemeColors.card,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('send_as_gift'.tr, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Perfect for overseas users surprising loved ones.'.tr, style: TextStyle(fontSize: 12, color: Colors.grey)),
                        value: _isGift,
                        activeThumbColor: _purple,
                        onChanged: (val) => setState(() => _isGift = val),
                      ),
                  
                      if (_isGift) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _recNameCtrl,
                          decoration: InputDecoration(
                            labelText: 'recipient_name'.tr,
                            prefixIcon: const Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _recPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: 'recipient_phone'.tr,
                            prefixIcon: const Icon(Icons.phone_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _recEmailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'recipient_email'.tr,
                            prefixIcon: const Icon(Icons.email_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _giftMsgCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'gift_message'.tr,
                            prefixIcon: const Icon(Icons.card_giftcard),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'The delivery OTP will be emailed to the recipient when the rider arrives.'.tr,
                          style: TextStyle(fontSize: 12, color: ThemeColors.textSub),
                        ),
                        const SizedBox(height: 12),
                      ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: ThemeColors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Subtotal'.tr, style: TextStyle(fontSize: 13, color: ThemeColors.textSub)),
                      Text('PKR ${cart.totalPrice.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Delivery Fee'.tr, style: TextStyle(fontSize: 13, color: ThemeColors.textSub)),
                      Text(
                        cart.effectiveDeliveryFee > 0
                            ? 'PKR ${cart.effectiveDeliveryFee.toStringAsFixed(0)}'
                            : 'FREE',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Taxes & Fees (5% GST)'.tr, style: TextStyle(fontSize: 13, color: ThemeColors.textSub)),
                      Text('PKR ${cart.taxAmount.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Divider(),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('total'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ThemeColors.text)),
                      Text('PKR ${cart.grandTotal.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _purple)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: () => _showCheckoutSheet(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _purple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: Text('Proceed to Checkout'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  @override
  void dispose() {
    _recNameCtrl.dispose();
    _recPhoneCtrl.dispose();
    _recEmailCtrl.dispose();
    _giftMsgCtrl.dispose();
    super.dispose();
  }
}