import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/utils/responsive.dart';

void main() {
  group('Phase 1B: Responsive Layout & Breakpoint Tests', () {
    testWidgets('Validates breakpoints and page padding across device size matrix',
        (tester) async {
      // Matrix of sizes: 320x568, 360x640, 390x844, 412x915, 768x1024, 1280x800, 1920x1080
      final testSizes = [
        const Size(320, 568),  // Small phone (iPhone SE 1st gen)
        const Size(360, 640),  // Small phone threshold
        const Size(390, 844),  // Standard phone (iPhone 14)
        const Size(412, 915),  // Large phone (Pixel 7)
        const Size(768, 1024), // Tablet (iPad)
        const Size(1280, 800), // Laptop / Web
        const Size(1920, 1080),// Desktop HD / Web
      ];

      for (final size in testSizes) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size),
              child: Builder(
                builder: (context) {
                  if (size.width <= 360) {
                    expect(R.isSmallPhone(context), isTrue);
                    expect(R.isDesktop(context), isFalse);
                    expect(R.pagePadding(context), equals(14.0));
                  } else if (size.width < 600) {
                    expect(R.isPhone(context), isTrue);
                    expect(R.isDesktop(context), isFalse);
                    expect(R.pagePadding(context), equals(20.0));
                  } else if (size.width < 900) {
                    expect(R.isTablet(context), isTrue);
                    expect(R.isDesktop(context), isFalse);
                    expect(R.pagePadding(context), equals(32.0));
                  } else {
                    expect(R.isDesktop(context), isTrue);
                    expect(R.pagePadding(context), equals(48.0));
                    expect(R.gridColumns(context), greaterThanOrEqualTo(3));
                  }
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
      }
    });

    testWidgets('Font scaling allows accessible scale up to 1.3 without negative values',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Builder(
              builder: (context) {
                final scaled = R.sp(context, 16.0);
                expect(scaled, greaterThan(16.0));
                expect(scaled, lessThanOrEqualTo(16.0 * 1.35));
                return const SizedBox();
              },
            ),
          ),
        ),
      );
    });
  });
}
