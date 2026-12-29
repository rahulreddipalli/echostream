import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nightshift/library_search.dart';
import 'package:nightshift/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_fixture.dart';

void main() {
  test('search ranks exact, prefix, acronym, word, substring and fuzzy matches',
      () {
    final search = LibrarySearch('Red');
    final scores = [
      'RED™',
      'Red Dead Redemption 2',
      'Dead Red',
      'A Bred Tale',
      'Bed',
    ].map(search.score).cast<int>().toList();
    expect(scores, orderedEquals(scores.toList()..sort()));
    expect(LibrarySearch('r').score('Red Dead Redemption 2'),
        lessThan(LibrarySearch('r').score('Counter-Strike 2')!));
    expect(LibrarySearch('cs2').score('Counter—Strike 2'), 2);
    expect(LibrarySearch('BG3').score('Baldur’s Gate 3'), 2);
    expect(LibrarySearch('GTA5').score('Grand Theft Auto V'), 2);
    expect(LibrarySearch('GTA V').score('Grand Theft Auto 5'), 2);
    expect(LibrarySearch('RDR2').score('Red Dead Redemption II'), 2);
    expect(LibrarySearch('   ').isEmpty, isTrue);
    expect(LibrarySearch('red redemp').score('Red Dead Redemption 2'), 3);
    expect(LibrarySearch('dead redemtpion').score('Red Dead Redemption 2'),
        greaterThan(4));
    expect(LibrarySearch('rt').score('Red Dead Redemption 2'), isNull);
    expect(LibrarySearch('zzzzzz').score('Red Dead Redemption 2'), isNull);
  });

  testWidgets(
      'touch search drops focus when the keyboard closes and keeps its query',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final search = find.byType(TextField);
    await tester.tap(search);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.enterText(search, 'bg3');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(search);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.decoration!.focusedBorder,
        Theme.of(tester.element(search)).inputDecorationTheme.enabledBorder);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);
    expect(field.controller!.text, 'bg3');
    expect(find.byKey(const ValueKey('steam-1086940')), findsOneWidget);
  });

  testWidgets('compact search keeps focus and shares results, clear and Back',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 374);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    final compact = find.byKey(const ValueKey('compact-library-search'));
    final results = find.byKey(const ValueKey('compact-search-results'));
    await tester.tap(search);
    final focus = tester.widget<TextField>(search).focusNode;
    final controller = tester.widget<TextField>(search).controller;
    tester.view.viewInsets = const FakeViewPadding(bottom: 146);
    await tester.pumpAndSettle();
    expect(compact, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.byTooltip('Sort games'), findsNothing);
    expect(find.text('Favourites'), findsNothing);
    expect(find.byKey(const ValueKey('origin-bubble')), findsNothing);
    expect(tester.widget<TextField>(search).focusNode, same(focus));
    expect(tester.widget<TextField>(search).controller, same(controller));
    expect(focus!.hasFocus, isTrue);
    final grid = tester.widget<GridView>(results).gridDelegate
        as SliverGridDelegateWithFixedCrossAxisCount;
    expect(grid.crossAxisCount, 2);
    expect(tester.getRect(results).bottom, lessThanOrEqualTo(228));

    await tester.enterText(search, 'r');
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('compact-result-steam-1174180'));
    expect(tester.getRect(first).topLeft,
        tester.getRect(results).topLeft + const Offset(12, 2));
    final clear = find.byTooltip('Clear search query');
    final outer = tester.getRect(search);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(compact, findsOneWidget);
    expect(focus.hasFocus, isTrue);
    expect(controller!.text, isEmpty);
    expect(tester.getRect(search), outer);
    expect(clear, findsNothing);

    await tester.enterText(search, 'bg3');
    tester.view.physicalSize = const Size(412, 900);
    await tester.pumpAndSettle();
    expect(compact, findsNothing);
    expect(focus.hasFocus, isTrue);
    expect(find.byKey(const ValueKey('steam-1086940')), findsOneWidget);
    tester.view.physicalSize = const Size(820, 374);
    await tester.pumpAndSettle();
    expect(compact, findsOneWidget);
    expect(controller.text, 'bg3');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(controller.text, 'bg3');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(compact, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(find.byTooltip('Settings'), findsOneWidget);

    await tester.tap(search);
    tester.view.viewInsets = const FakeViewPadding(bottom: 146);
    await tester.enterText(search, 'rdr2');
    await tester.pumpAndSettle();
    await tester.tap(first);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('game-detail-title')), findsOneWidget);
    expect(tester.widget(find.byKey(const ValueKey('game-player'))),
        isA<ClipRect>());
    expect(find.byKey(const ValueKey('travelling-game-cover')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(controller.text, 'rdr2');
    expect(find.byKey(const ValueKey('steam-1174180')), findsOneWidget);
  });
  testWidgets(
      'both sorts preserve relevance, favourites and the library offset',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 860);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.widget<CustomScrollView>(library).controller!;
    final search = find.byType(TextField);
    final reverse = find.byKey(const ValueKey('steam-1174180'));
    final counter = find.byKey(const ValueKey('steam-730'));
    final sort = find.byTooltip('Sort games');

    void expectRanked() {
      final a = tester.getRect(reverse);
      final b = tester.getRect(counter);
      expect(a.top < b.top || (a.top == b.top && a.left < b.left), isTrue);
    }

    scroll.jumpTo(180);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'r');
    await tester.pumpAndSettle();
    expectRanked();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'r');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(scroll.offset, 180);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'A–Z'), findsOneWidget);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Recent'), findsOneWidget);
    for (final (query, game) in [('rdr2', reverse), ('cs2', counter)]) {
      await tester.enterText(search, query);
      await tester.pumpAndSettle();
      await tester.tap(game);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add favourite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to Library'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilterChip, 'Favourites'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'r');
    await tester.pumpAndSettle();
    expectRanked();
    expect(find.byType(GameCard), findsNWidgets(2));
    await tester.tap(find.byTooltip('Clear search query'));
    await tester.pumpAndSettle();
    expect(find.byType(GameCard), findsNWidgets(2));
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'A–Z'), findsOneWidget);
    expect(
        tester.getRect(counter).left, lessThan(tester.getRect(reverse).left));
  });
}
