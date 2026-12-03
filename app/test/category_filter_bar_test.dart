import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';
import 'package:tuklas_lokal/widgets/category_filter_bar.dart';

Widget _app({
  AppCategory? initial,
  ValueChanged<AppCategory?>? onSelected,
  bool enabled = true,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: _CategoryHost(
        initial: initial,
        onSelected: onSelected,
        enabled: enabled,
      ),
    ),
  );
}

class _CategoryHost extends StatefulWidget {
  const _CategoryHost({
    required this.initial,
    required this.enabled,
    this.onSelected,
  });

  final AppCategory? initial;
  final bool enabled;
  final ValueChanged<AppCategory?>? onSelected;

  @override
  State<_CategoryHost> createState() => _CategoryHostState();
}

class _CategoryHostState extends State<_CategoryHost> {
  AppCategory? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    return CategoryFilterBar(
      selectedCategory: _selected,
      enabled: widget.enabled,
      onSelected: (category) {
        widget.onSelected?.call(category);
        if (widget.enabled) {
          setState(() {
            _selected = category;
          });
        }
      },
    );
  }
}

void main() {
  testWidgets(
    'All is selected by default and every supported category exists',
    (tester) async {
      await tester.pumpWidget(_app());

      expect(
        find.byType(ChoiceChip),
        findsNWidgets(AppCategory.values.length + 1),
      );
      expect(find.text('All'), findsOneWidget);
      for (final AppCategory category in AppCategory.values) {
        expect(find.text(category.label), findsOneWidget);
      }

      final ChoiceChip all = tester.widget<ChoiceChip>(
        find.byKey(const Key('category-all')),
      );
      expect(all.selected, isTrue);
    },
  );

  testWidgets('selecting a category reports it and updates selected styling', (
    tester,
  ) async {
    AppCategory? selected;

    await tester.pumpWidget(
      _app(onSelected: (category) => selected = category),
    );
    await tester.tap(find.byKey(const Key('category-cafes')));
    await tester.pump();

    expect(selected, AppCategory.cafes);
    final ChoiceChip chip = tester.widget<ChoiceChip>(
      find.byKey(const Key('category-cafes')),
    );
    expect(chip.selected, isTrue);
    expect(chip.selectedColor, AppColors.primarySoft);
    expect(chip.side?.color, AppColors.primary);

    await tester.tap(find.byKey(const Key('category-all')));
    await tester.pump();
    expect(selected, isNull);
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('category-all'))).selected,
      isTrue,
    );
  });

  testWidgets('scrolls horizontally without overflow on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppCategory? selected;

    await tester.pumpWidget(
      _app(onSelected: (category) => selected = category),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final SingleChildScrollView scroll = tester.widget<SingleChildScrollView>(
      find.byKey(const Key('category-filter-scroll')),
    );
    expect(scroll.scrollDirection, Axis.horizontal);

    final Finder scrollable = find.descendant(
      of: find.byKey(const Key('category-filter-scroll')),
      matching: find.byType(Scrollable),
    );
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('category-hangout')));
    await tester.pump();

    expect(selected, AppCategory.hangout);
  });

  testWidgets('disabled filters ignore taps', (tester) async {
    AppCategory? selected;

    await tester.pumpWidget(
      _app(enabled: false, onSelected: (category) => selected = category),
    );
    await tester.tap(find.byKey(const Key('category-food')));
    await tester.pump();

    expect(selected, isNull);
  });
}
