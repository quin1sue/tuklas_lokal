import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tuklas_lokal/main.dart';

void main() {
  testWidgets('app opens Discover inside the four-destination shell', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(const TuklasLokalApp());
    await tester.pumpAndSettle();

    expect(find.text('Tuklas Lokal'), findsOneWidget);
    expect(find.byKey(const Key('category-all')), findsOneWidget);

    final NavigationBar nav = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(nav.selectedIndex, 0);
    expect(nav.destinations.length, 4);
  });
}
