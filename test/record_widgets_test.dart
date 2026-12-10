import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/core/errors/app_exception.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/records/action_menu.dart';
import 'package:petcare_services/presentation/records/cart_stepper.dart';
import 'package:petcare_services/presentation/records/quick_search_bar.dart';
import 'package:petcare_services/presentation/records/record_card.dart';
import 'package:petcare_services/presentation/records/record_cells.dart';
import 'package:petcare_services/presentation/records/record_list_logic.dart';
import 'package:petcare_services/presentation/records/record_list_screen.dart';
import 'package:petcare_services/presentation/records/record_table.dart';
import 'package:petcare_services/presentation/records/row_actions.dart';
import 'package:petcare_services/presentation/records/table_pager.dart';

import 'support/finders.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void _size(WidgetTester tester, double width, [double height = 900]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
}

const _columns = [
  AdminModuleColumn('sku', 'SKU'),
  AdminModuleColumn('name', 'Name'),
  AdminModuleColumn('petType', 'Pet Type'),
  AdminModuleColumn('active', 'Active'),
  AdminModuleColumn('notes', 'Notes'),
];

void main() {
  setUp(RecordListScreen.resetSession);

  group('RecordTable', () {
    testWidgets('draws each column kind and the header', (tester) async {
      _size(tester, 1000);
      Map<String, dynamic>? opened;
      await tester.pumpWidget(_app(RecordTable(
        columns: _columns,
        records: const [
          {'sku': 'SKU-1', 'name': 'Kibble', 'petType': 'Dog', 'active': true},
          {'sku': 'SKU-2', 'name': 'Treats', 'petType': 'dog', 'active': false},
        ],
        onOpen: (r) => opened = r,
      )));
      await tester.pumpAndSettle();

      expect(find.text('PET TYPE'), findsOneWidget);
      expect(find.widgetWithText(CodeChip, 'SKU-1'), findsOneWidget);
      // Same tag text (any case) → same colour on every row.
      final dog = tester.widget<TagPill>(find.widgetWithText(TagPill, 'Dog'));
      final lower = tester.widget<TagPill>(find.widgetWithText(TagPill, 'dog'));
      expect(tagColorOf(dog.text), tagColorOf(lower.text));
      expect(find.byType(BoolPill), findsNWidgets(2));
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('No'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));

      await tester.tap(find.text('Treats'));
      expect(opened?['sku'], 'SKU-2');
    });

    testWidgets('scrolls sideways rather than squeezing columns',
        (tester) async {
      _size(tester, 360);
      await tester.pumpWidget(_app(const RecordTable(
        columns: _columns,
        records: [
          {'sku': 'A', 'name': 'Kibble'},
        ],
      )));
      await tester.pumpAndSettle();
      final frame = find
          .ancestor(of: find.text('SKU'), matching: find.byType(Container))
          .last;
      // At least 600, and wide enough for every column's minimum.
      expect(tester.getSize(frame).width,
          greaterThanOrEqualTo(RecordTable.minWidth));
      expect(find.text('Kibble'), findsOneWidget);
      expect(
          tester.getSize(find.text('Kibble')).height, lessThan(24)); // one line
      expect(
          find.byWidgetPredicate((w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal),
          findsOneWidget);
    });

    testWidgets('multi-select: header selects all, shows indeterminate',
        (tester) async {
      _size(tester, 1000);
      var selected = <int>{};
      await tester.pumpWidget(StatefulBuilder(
        builder: (context, setState) => _app(RecordTable(
          columns: const [AdminModuleColumn('name', 'Name')],
          records: const [
            {'name': 'A'},
            {'name': 'B'},
          ],
          multiSelect: true,
          selected: selected,
          onSelectionChanged: (s) => setState(() => selected = s),
        )),
      ));
      await tester.pumpAndSettle();
      final boxes = find.byType(Checkbox);
      expect(boxes, findsNWidgets(3));
      await tester.tap(boxes.at(1));
      await tester.pumpAndSettle();
      expect(selected, {0});
      expect(tester.widget<Checkbox>(boxes.first).value, isNull);
      await tester.tap(boxes.first);
      await tester.pumpAndSettle();
      expect(selected, {0, 1});
      expect(tester.widget<Checkbox>(boxes.first).value, isTrue);
      await tester.tap(boxes.first);
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
    });
  });

  group('RowActions', () {
    testWidgets(
        'icons for known names, pills otherwise; disabled ones are '
        'inert and never open the row', (tester) async {
      _size(tester, 1000);
      final ran = <String>[];
      var opened = 0;
      const actions = [
        AdminRowAction({'action': 'edit', 'iconName': 'fa-edit'}),
        AdminRowAction({'action': 'dispatch', 'displayName': 'Dispatch'}),
      ];
      await tester.pumpWidget(_app(RecordTable(
        columns: const [AdminModuleColumn('name', 'Name')],
        records: const [
          {'name': 'T1', 'status': 'DISPATCHED'},
        ],
        onOpen: (_) => opened++,
        actionsWidth: RowActions.widthOf(actions),
        actions: (record) => RowActions(
          actions: actions,
          isEnabled: (a) => isActionEnabled(a.definition, record),
          onRun: (a) => ran.add(a.name),
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Edit'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Dispatch'), findsOneWidget);
      expect(buttonEnabled(tester, 'Dispatch'), isFalse);

      await tester.tap(find.text('Dispatch'));
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      expect(ran, ['edit']);
      expect(opened, 0);
    });
  });

  group('RecordCard', () {
    final records = [
      {
        'brandName': 'Pedigree',
        'productName': 'Adult Chicken and Vegetables Dry Dog Food',
        'variants': [
          {
            'isDefault': true,
            'unitSize': '3',
            'unitType': 'kg',
            'mrpPrice': 1000,
            'sellingPrice': 750,
          },
        ],
        'onHand': 4,
      },
      {'productName': 'Ball', 'mrp': 99, 'sellingPrice': 80, 'onHand': 1},
    ];
    const columns = [
      AdminModuleColumn('productName', 'Product'),
      AdminModuleColumn('onHand', 'In stock'),
    ];

    testWidgets('offer row shows the MRP only; equal heights; actions',
        (tester) async {
      _size(tester, 1000);
      var opened = 0;
      var ran = 0;
      final layout = CardLayout.of(columns, records, hasActions: true);
      await tester.pumpWidget(_app(RecordCardGrid(
        records: records,
        layout: layout,
        cardBuilder: (context, i) => RecordCard(
          record: records[i],
          layout: layout,
          onTap: () => opened++,
          actions: RowActions(
            actions: const [
              AdminRowAction({'action': 'delete', 'iconName': 'fa-trash'}),
            ],
            isEnabled: (_) => true,
            onRun: (_) => ran++,
          ),
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('OFF'), findsNothing);
      expect(find.text('3 kg'), findsOneWidget);
      expect(find.text('₹1,000'), findsOneWidget);
      expect(find.text('₹99'), findsOneWidget);
      // Selling prices are not shown.
      expect(find.text('₹750'), findsNothing);
      expect(find.text('₹80'), findsNothing);
      expect(find.text('In stock '), findsNWidgets(2));
      final cards = find.byType(RecordCard);
      expect(tester.getSize(cards.first).height,
          tester.getSize(cards.last).height);

      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      expect(ran, 1);
      expect(opened, 0);
      await tester.tap(find.text('Ball'));
      expect(opened, 1);
    });

    test('grid columns: 2 on phones, ≥168 px each, at most 6', () {
      expect(RecordCardGrid.columnsFor(300, phone: true), 2);
      expect(RecordCardGrid.columnsFor(700, phone: false), 3);
      expect(RecordCardGrid.columnsFor(900, phone: false), 4);
      expect(RecordCardGrid.columnsFor(3000, phone: false), 6);
    });
  });

  group('TablePager', () {
    testWidgets('range text and button states', (tester) async {
      var next = 0;
      Future<void> pump(int page, int rows, bool hasNext, bool loading) =>
          tester.pumpWidget(_app(TablePager(
            page: page,
            rowCount: rows,
            hasNext: hasNext,
            loading: loading,
            onPrevious: () {},
            onNext: () => next++,
          )));
      await pump(1, 24, true, false);
      expect(find.text('Showing 25–48'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(buttonEnabled(tester, 'Previous page'), isTrue);
      await tester.tap(find.byTooltip('Next page'));
      expect(next, 1);

      await pump(0, 0, false, false);
      expect(find.text('No rows on this page'), findsOneWidget);
      expect(buttonEnabled(tester, 'Previous page'), isFalse);
      expect(buttonEnabled(tester, 'Next page'), isFalse);

      await pump(2, 24, true, true);
      expect(buttonEnabled(tester, 'Previous page'), isFalse);
      expect(buttonEnabled(tester, 'Next page'), isFalse);
    });
  });

  group('CartStepper', () {
    testWidgets('add button, stepper, spinner, error and details style',
        (tester) async {
      var added = 0;
      Future<void> pump(int qty,
              {bool busy = false,
              String? error,
              CartStepperStyle style = CartStepperStyle.card}) =>
          tester.pumpWidget(_app(Center(
            child: CartStepper(
              label: 'Add to Cart',
              quantity: qty,
              isUpdating: busy,
              error: error,
              style: style,
              onIncrease: () => added++,
              onDecrease: () {},
            ),
          )));
      await pump(0);
      await tester.tap(find.text('Add to Cart'));
      expect(added, 1);

      await pump(2);
      expect(find.text('2'), findsOneWidget);
      expect(find.byTooltip('Decrease quantity'), findsOneWidget);

      await pump(2, busy: true, error: 'Out of stock');
      expect(find.text('2'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(buttonEnabled(tester, 'Increase quantity'), isFalse);
      expect(find.text('Out of stock'), findsOneWidget);

      await pump(1, style: CartStepperStyle.details);
      expect(find.text('in cart'), findsOneWidget);
      expect(find.byTooltip('Remove from cart'), findsOneWidget);
    });
  });

  group('QuickSearchBar', () {
    const fields = [
      SearchFilterField(field: 'q', label: 'Name'),
      SearchFilterField(
          field: 'petType', label: 'Pet', options: {'DOG': 'Dog'}),
      SearchFilterField(field: 'brand', label: 'Brand', quickSearch: false),
    ];

    testWidgets(
        'quick fields in a row; text waits 300 ms; dropdowns apply '
        'at once', (tester) async {
      _size(tester, 1000);
      final changes = <Map<String, String>>[];
      await tester.pumpWidget(_app(QuickSearchBar(
        load: () async => fields,
        values: const {},
        onChanged: changes.add,
        status: '24+ results',
      )));
      await tester.pumpAndSettle();
      final name = find.byKey(const ValueKey('search-q'));
      final pet = find.byKey(const ValueKey('dropdown-petType'));
      expect(tester.getCenter(name).dy, tester.getCenter(pet).dy);
      expect(find.byTooltip('Filters'), findsOneWidget);

      await tester.enterText(
          find.descendant(of: name, matching: find.byType(TextField)), 'kib');
      await tester.pump(const Duration(milliseconds: 200));
      expect(changes, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
      expect(changes.last, {'q': 'kib'});

      await tester.tap(pet);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dog'));
      await tester.pump();
      expect(changes.last, {'q': 'kib', 'petType': 'DOG'});
      await tester.pumpAndSettle();
      expect(find.text('24+ results'), findsOneWidget);
    });

    testWidgets('phones show only the first quick field inline',
        (tester) async {
      _size(tester, 360);
      await tester.pumpWidget(_app(QuickSearchBar(
        load: () async => fields,
        values: const {'brand': 'X'},
        onChanged: (_) {},
        compact: true,
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-q')), findsOneWidget);
      expect(find.byKey(const ValueKey('dropdown-petType')), findsNothing);
      // A sheet filter is set: the button shows a dot.
      final badge = tester.widget<Badge>(find.ancestor(
          of: find.byTooltip('Filters'), matching: find.byType(Badge)));
      expect(badge.isLabelVisible, isTrue);
    });
  });

  group('RecordListScreen', () {
    const item = MenuItem(code: 'things', name: 'Things');
    AdminModuleConfiguration config([Map<String, dynamic> extra = const {}]) =>
        AdminModuleConfiguration(
            item: item, blueprint: extra, actions: const []);
    AdminModuleData page(int n,
            {int rows = 24,
            bool more = true,
            Map<String, dynamic> blueprint = const {}}) =>
        AdminModuleData(
          columns: const [AdminModuleColumn('name', 'Name')],
          records: [
            for (var i = 0; i < rows; i++) {'name': 'Item ${n * 24 + i + 1}'},
          ],
          configuration: config(blueprint),
          page: n,
          hasMore: more,
        );

    testWidgets('pages with the pager, dimming the old page while loading',
        (tester) async {
      _size(tester, 1200);
      final next = Completer<AdminModuleData>();
      await tester.pumpWidget(MaterialApp(
        home: RecordListScreen(
          item: item,
          load: () async => page(0),
          loadMore: (filters, configuration, n) => next.future,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Showing 1–24'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      // The old page stays, at half opacity.
      expect(find.text('Item 1'), findsOneWidget);
      final fade = tester.widget<AnimatedOpacity>(find
          .ancestor(
              of: find.text('Item 1'), matching: find.byType(AnimatedOpacity))
          .first);
      expect(fade.opacity, 0.5);
      expect(buttonEnabled(tester, 'Next page'), isFalse);

      next.complete(page(1, rows: 3, more: false));
      await tester.pumpAndSettle();
      expect(find.text('Item 25'), findsOneWidget);
      expect(find.text('Showing 25–27'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(buttonEnabled(tester, 'Next page'), isFalse);
      expect(buttonEnabled(tester, 'Previous page'), isTrue);
    });

    testWidgets('error with Retry, then empty and empty-search texts',
        (tester) async {
      _size(tester, 1200);
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        home: RecordListScreen(
          item: item,
          load: () async {
            if (calls++ == 0) throw const AppException('Server is down');
            return page(0, rows: 0, more: false);
          },
          loadFiltered: (_) async => page(0, rows: 0, more: false),
          loadSearchFields: () async =>
              const [SearchFilterField(field: 'q', label: 'Name')],
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet.'), findsOneWidget);

      await tester.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('search-q')),
              matching: find.byType(TextField)),
          'zzz');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('No results match your search.'), findsOneWidget);
      expect(find.text('0 results'), findsOneWidget);
    });

    testWidgets('display mode and filters are remembered for the session',
        (tester) async {
      _size(tester, 1200);
      final queries = <Map<String, String>>[];
      Widget screen() => MaterialApp(
            home: RecordListScreen(
              key: UniqueKey(),
              item: item,
              load: () async => page(0, blueprint: const {
                'enableMultipleDisplayModes': true,
                'availableDisplayModes': [
                  {'label': 'Table', 'value': 'table'},
                  {'label': 'Cards', 'value': 'cards'},
                ],
              }),
              loadFiltered: (filters) async {
                queries.add(filters);
                return page(0, blueprint: const {
                  'enableMultipleDisplayModes': true,
                  'availableDisplayModes': [
                    {'label': 'Table', 'value': 'table'},
                    {'label': 'Cards', 'value': 'cards'},
                  ],
                });
              },
              loadSearchFields: () async =>
                  const [SearchFilterField(field: 'q', label: 'Name')],
            ),
          );
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.byType(RecordTable), findsOneWidget);
      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordCard), findsWidgets);
      await tester.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('search-q')),
              matching: find.byType(TextField)),
          'kib');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      // A fresh screen for the same list keeps both.
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.byType(RecordCard), findsWidgets);
      expect(queries.last, {'q': 'kib'});
      expect(find.text('kib'), findsOneWidget);
    });

    testWidgets('no mode switch with fewer than two available modes',
        (tester) async {
      _size(tester, 1200);
      await tester.pumpWidget(MaterialApp(
        home: RecordListScreen(
          item: item,
          load: () async => page(0, blueprint: const {
            'enableMultipleDisplayModes': true,
            'availableDisplayModes': [
              {'label': 'Cards', 'value': 'cards'},
            ],
          }),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('display-mode')), findsNothing);
      // Without defaultDisplayMode the list is a table.
      expect(find.byType(RecordTable), findsOneWidget);
    });
  });

  testWidgets('ActionMenu opens, explains disabled items, runs enabled ones',
      (tester) async {
    final ran = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(actions: [
          ActionMenu(entries: [
            ActionMenuEntry(
                label: 'Upload File',
                icon: Icons.upload_rounded,
                onTap: () => ran.add('upload')),
            ActionMenuEntry(
                label: 'Approve',
                icon: Icons.check_rounded,
                enabled: false,
                hint: 'Select rows first',
                onTap: () => ran.add('approve')),
          ]),
        ]),
      ),
    ));
    expect(find.text('Upload File'), findsNothing);
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Select rows first'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(ran, isEmpty);
    await tester.tap(find.text('Upload File'));
    await tester.pumpAndSettle();
    expect(ran, ['upload']);
    expect(find.text('Upload File'), findsNothing); // closed
  });
}
