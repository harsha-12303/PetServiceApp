import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/home/views/module_record_screen.dart';

Future<Completer<void>> _saveForm(WidgetTester tester, String title) async {
  final reply = Completer<void>();
  await tester.pumpWidget(MaterialApp(
    home: ModuleRecordScreen(
      title: title,
      sectionName: 'Products',
      load: () async =>
          const ModuleRecordForm(fields: [], createApi: '/products/csv'),
      submit: (_, __) => reply.future,
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save'));
  await tester.pump();
  return reply;
}

void main() {
  testWidgets('Generate CSV shows the line loader while saving',
      (tester) async {
    final reply = await _saveForm(tester, 'Generate CSV');
    expect(find.text('Generating CSV file…'), findsOneWidget);
    // It keeps animating while the server works.
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.hasRunningAnimations, isTrue);

    reply.complete();
    await tester.pumpAndSettle();
    expect(find.text('Generating CSV file…'), findsNothing);
  });

  testWidgets('other forms do not show it', (tester) async {
    final reply = await _saveForm(tester, 'Create Brand');
    expect(find.text('Generating CSV file…'), findsNothing);
    reply.complete();
    await tester.pumpAndSettle();
  });
}
