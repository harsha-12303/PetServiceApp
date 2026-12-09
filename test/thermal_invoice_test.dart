import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/records/record_list_screen.dart';
import 'package:petcare_services/presentation/home/views/thermal_invoice_screen.dart';
import 'package:petcare_services/presentation/home/views/thermal_printer.dart';

import 'support/finders.dart';

void main() {
  test('raster data packs black dots high-bit first, then cuts', () {
    final pixels = Uint8List.fromList([
      0, 0, 0, 255, // black
      255, 255, 255, 255, // white
      0, 0, 0, 0, // transparent is paper white
      0, 0, 0, 255, // black
    ]);
    expect(encodeThermalReceipt((rgba: pixels, width: 4, height: 1)), [
      0x1b,
      0x40,
      0x1d,
      0x76,
      0x30,
      0,
      1,
      0,
      1,
      0,
      0x90,
      0x1d, 0x56, 65, 0, // feed to the cutter and cut
    ]);
  });

  for (final paper in ReceiptPaper.values) {
    test('${paper.label} raster trims only outer blank rows', () {
      final width = paper.dots;
      const height = 68;
      final rgba = Uint8List(width * height * 4)..fillRange(0, width * 4, 255);
      // First mark is near the top. The last mark crosses a stripe boundary
      // and sits at the far right edge of the paper.
      rgba[2 * width * 4 + 3] = 255;
      rgba[(66 * width + width - 1) * 4 + 3] = 255;
      final rowBytes = width ~/ 8;
      final raster =
          encodeThermalReceipt((rgba: rgba, width: width, height: height));
      expect(raster, [
        0x1b,
        0x40,
        0x1d,
        0x76,
        0x30,
        0,
        rowBytes,
        0,
        64,
        0,
        0x80,
        ...List.filled(rowBytes * 64 - 1, 0),
        0x1d,
        0x76,
        0x30,
        0,
        rowBytes,
        0,
        1,
        0,
        ...List.filled(rowBytes - 1, 0),
        0x01,
        0x1d, 0x56, 65, 0, // feed to the cutter and cut
      ]);
    });
  }

  testWidgets(
      'receipt displays the order amounts and paid method in the invoice layout',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ThermalInvoiceScreen(
      printer: const _PreviewPrinter(),
      order: {
        'orderNo': 'POS-TEST-000018',
        'placedAt': '2026-12-02T08:41:00Z',
        'customerName': 'Receipt customer',
        'customerPhone': '0000000001',
        'grandTotal': 7,
        'items': [
          {
            'variantName': 'Dog Food 5.6 kg',
            'quantity': 2,
            'mrp': 5,
            'lineTotal': 7
          }
        ],
        'payments': [
          {'paymentMethod': 'CARD', 'status': 'FAILED'},
          {
            'paymentMethod': 'UPI',
            'paymentMode': 'ONLINE',
            'status': 'SUCCESS'
          },
        ],
      },
    )));
    await tester.pumpAndSettle();
    expect(find.text('INVOICE'), findsOneWidget);
    expect(find.text('POS-TEST-000018'), findsOneWidget);
    expect(find.text('Date: 2 Dec 2026, 2:11 pm'), findsOneWidget);
    expect(find.text('Receipt customer'), findsOneWidget);
    expect(find.text('Dog Food 5.6 kg'), findsOneWidget);
    expect(find.text('Total items (2 units)'), findsOneWidget);
    expect(find.text('₹10'), findsOneWidget);
    expect(find.text('₹7/-'), findsOneWidget);
    expect(
        find.text('Mode of payment: UPI', findRichText: true), findsOneWidget);
    expect(find.textContaining('CARD'), findsNothing);
  });

  testWidgets('Print Bill opens the tapped order using the configured view URL',
      (tester) async {
    const item = MenuItem(code: 'walkInOrders', name: 'Walk-in Orders');
    const config = AdminModuleConfiguration(item: item, blueprint: {
      'defaultDisplayMode': 'table',
      'rowLevelActions': [
        {'action': 'view', 'display': false, 'dataApi': '/orders/{recordId}'},
        {
          'action': 'print',
          'displayName': 'Print Bill',
          'dataApi': '/orders/{recordId}/print'
        },
      ],
    }, actions: []);
    final requested = <String?>[];
    await tester.pumpWidget(MaterialApp(
        home: RecordListScreen(
      item: item,
      load: () async => const AdminModuleData(
        configuration: config,
        columns: [AdminModuleColumn('orderNo', 'Bill number')],
        records: [
          {'id': 12, 'orderNo': 'POS-12'},
          {'id': 18, 'orderNo': 'POS-18'},
        ],
      ),
      loadRecordDetails: (configuration, row, action) async {
        // Resolved as the repository does, so a pre-filled id shows up
        // twice (/orders/18/18).
        requested.add(configuration.recordEndpoint(action.endpoint!, row,
            actionMappings: action.definition['mappings'], appendId: true));
        return AdminModuleData(columns: const [], records: [
          {
            ...row,
            'grandTotal': 7,
            'items': [
              {
                'variantName': 'Item for ${row['orderNo']}',
                'quantity': 1,
                'mrp': 7,
                'lineTotal': 7
              },
            ]
          },
        ]);
      },
    )));
    await tester.pumpAndSettle();
    final actions = buttonLabelled('Print Bill');
    expect(actions, findsNWidgets(2));
    await tester.tap(actions.last);
    await tester.pumpAndSettle();
    expect(requested, ['/orders/18']);
    expect(find.text('INVOICE'), findsOneWidget);
    expect(find.text('POS-18'), findsOneWidget);
    expect(find.text('Item for POS-18'), findsOneWidget);
    expect(find.text('POS-12'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}

class _PreviewPrinter extends ThermalPrinter {
  const _PreviewPrinter();

  @override
  bool get available => false;
}
