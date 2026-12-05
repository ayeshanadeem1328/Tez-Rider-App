import 'package:flutter/material.dart';
import 'package:flutter_application_1/theme/app_theme.dart';
import 'package:flutter_application_1/widgets/auth/auth_ui.dart';
import 'package:flutter_application_1/widgets/tab_entrance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('auth screens use only the Tez Rider brand greens', () {
    expect(authBrandPalette, [AppColors.primarySurface, AppColors.primaryLight, AppColors.primary]);
  });

  testWidgets('auth building blocks render and the pill button fires', (tester) async {
    var taps = 0;
    final ctrl = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AuthBackground(
          child: Column(children: [
            const AuthBrandMark(color: AppColors.primary),
            const AuthHeading(greeting: 'Welcome back!', title: 'Login', color: AppColors.primary),
            AuthInput(controller: ctrl, hint: 'Email address', icon: Icons.person, accent: AppColors.primary),
            AuthPillButton(label: 'Sign in as Rider', color: AppColors.primary, onPressed: () => taps++),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Welcome back!'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    await tester.tap(find.text('Sign in as Rider'));
    expect(taps, 1);
  });

  testWidgets('pill button shows a spinner and ignores taps while loading', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AuthPillButton(label: 'Create Account', color: AppColors.primary, loading: true, onPressed: () => taps++),
      ),
    ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(ElevatedButton));
    expect(taps, 0);
  });

  testWidgets('TabEntrance replays on tab switch and keeps tab state', (tester) async {
    Widget stack(int tab) => MaterialApp(
          home: IndexedStack(
            index: tab,
            children: TabEntrance.wrapAll(tab, const [Text('Home tab'), Text('Orders tab')]),
          ),
        );
    await tester.pumpWidget(stack(0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ShaderMask), findsOneWidget); // animating
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsNothing); // finished: child returned untouched

    final stateBefore = tester.state(find.byType(TabEntrance, skipOffstage: false).at(1));
    await tester.pumpWidget(stack(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ShaderMask), findsOneWidget); // replayed for the new tab
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(TabEntrance, skipOffstage: false).at(1)), same(stateBefore)); // not rebuilt from scratch
  });
}
