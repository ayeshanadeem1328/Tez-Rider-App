import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../theme/theme_colors.dart';

class PaymentScreen extends StatefulWidget {
  final double amount;
  final VoidCallback onPaymentSuccess;

  const PaymentScreen({super.key, required this.amount, required this.onPaymentSuccess});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  final TextEditingController _cardNumCtrl = TextEditingController();
  final TextEditingController _expiryCtrl = TextEditingController();
  final TextEditingController _cvvCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();

  bool _isProcessing = false;

  void _processPayment() {
    if (_cardNumCtrl.text.length < 16 || _expiryCtrl.text.isEmpty || _cvvCtrl.text.isEmpty || _nameCtrl.text.isEmpty) {
      Get.snackbar('Error'.tr, 'Please fill all card details correctly.'.tr);
      return;
    }

    setState(() => _isProcessing = true);

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _isProcessing = false);
        Get.back();
        widget.onPaymentSuccess();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ThemeColors.bg,
      appBar: AppBar(
        title: Text('Secure Checkout'.tr, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeColors.text)),
        backgroundColor: ThemeColors.card,
        elevation: 0,
        iconTheme: IconThemeData(color: ThemeColors.text),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF1B5E20), Color(0xFF2E7D32)]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: const Color(0xFF1B5E20).withValues(alpha: 0.3), blurRadius: 15, offset: const Offset(0, 8))],
              ),
              child: Column(
                children: [
                  Text('Total Amount to Pay'.tr, style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 8),
                  Text('PKR ${widget.amount.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 32),

            Text('Payment Details'.tr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ThemeColors.text)),
            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: ThemeColors.card,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10)],
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(labelText: 'Cardholder Name'.tr, prefixIcon: Icon(Icons.person_outline)),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _cardNumCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 16,
                    decoration: InputDecoration(labelText: 'Card Number'.tr, prefixIcon: Icon(Icons.credit_card), counterText: ''),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _expiryCtrl,
                          keyboardType: TextInputType.datetime,
                          decoration: InputDecoration(labelText: 'Expiry (MM/YY)'.tr, prefixIcon: Icon(Icons.calendar_today_outlined)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextField(
                          controller: _cvvCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 3,
                          obscureText: true,
                          decoration: InputDecoration(labelText: 'CVV'.tr, prefixIcon: Icon(Icons.security), counterText: ''),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton.icon(
                onPressed: _isProcessing ? null : _processPayment,
                icon: _isProcessing ? const SizedBox() : const Icon(Icons.lock_outline, size: 18),
                label: _isProcessing 
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Text('Pay Securely'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B5E20),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text('Your payment information is encrypted and secure.'.tr, style: TextStyle(color: Colors.grey, fontSize: 12)),
            )
          ],
        ),
      ),
    );
  }
}