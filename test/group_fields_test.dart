import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/data/repositories/form_payload.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/home/views/module_record_group.dart';

void main() {
  testWidgets('group rows apply visibility rules and dependent dropdowns',
      (tester) async {
    final optionCalls = <String?>[];
    final group = ModuleFormGroup(
      input: const SearchFilterField(field: 'items', label: 'Items'),
      addLabel: 'Add item',
      initialRows: const [],
      minItems: 1,
      fields: [
        const ModuleFormField(
          input: SearchFilterField(
            field: 'type',
            label: 'Type',
            options: {'food': 'Food', 'toy': 'Toy'},
          ),
        ),
        const ModuleFormField(
          input: SearchFilterField(
            field: 'flavour',
            label: 'Flavour',
            visibilityCriteria: "field.type == 'food'",
          ),
          isRequired: true,
        ),
        ModuleFormField(
          input: SearchFilterField(
            field: 'brand',
            label: 'Brand',
            dependencies: const ['type'],
            loadOptions: (values) async {
              optionCalls.add(values['type']);
              return values['type'] == 'food'
                  ? {'acme': 'Acme Foods'}
                  : {'toyco': 'ToyCo'};
            },
          ),
        ),
      ],
    );
    final formKey = GlobalKey<FormState>();
    List<Map<String, Object?>>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: ModuleRecordGroup(
              group: group,
              enabled: true,
              onSaved: (rows) => saved = rows,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // A new form starts with minItems rows; dependent fields wait.
    expect(find.text('Type'), findsOneWidget);
    expect(find.textContaining('Flavour'), findsNothing);
    expect(find.text('Brand'), findsNothing);
    // Hidden fields are not validated.
    expect(formKey.currentState!.validate(), isTrue);

    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Flavour'), findsOneWidget);
    expect(find.text('Brand'), findsOneWidget);
    expect(optionCalls, ['food']);
    expect(formKey.currentState!.validate(), isFalse,
        reason: 'Flavour is now shown and required');
    await tester.pump();
    expect(find.text('Flavour is required'), findsOneWidget);

    // Changing the parent resets and reloads the dependent dropdown.
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toy').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Flavour'), findsNothing);
    expect(optionCalls, ['food', 'toy']);
    expect(formKey.currentState!.validate(), isTrue);
    formKey.currentState!.save();
    expect(saved!.single['type'], 'toy');
    expect(saved!.single.containsKey('brand'), isFalse);
  });

  test('read-only fields are sent with their loaded value', () {
    final form = ModuleRecordForm(fields: [
      const ModuleFormField(
        input: SearchFilterField(field: 'history', label: 'History'),
        readOnly: true,
        initialRaw: [
          {'state': 'CREATED'}
        ],
        initialValue: 'CREATED',
      ),
      const ModuleFormField(
        input: SearchFilterField(field: 'notes', label: 'Notes'),
      ),
    ]);
    // The on-screen text of a read-only field is never sent.
    final body =
        buildJsonPayload(form, {'history': 'CREATED', 'notes': ' hi '});
    expect(body, {
      'history': [
        {'state': 'CREATED'}
      ],
      'notes': 'hi',
    });
  });
}
