import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The button (any Material button or icon button) labelled [label], by
/// its text or tooltip.
Finder buttonLabelled(String label) {
  bool isButton(Widget w) => w is ButtonStyleButton || w is IconButton;
  final byText = find.ancestor(
      of: find.text(label), matching: find.byWidgetPredicate(isButton));
  final byTooltip = find.ancestor(
      of: find.byTooltip(label), matching: find.byWidgetPredicate(isButton));
  return find.descendant(
    of: find.byType(MaterialApp),
    matching: find.byWidgetPredicate((w) =>
        isButton(w) &&
        (byText.evaluate().any((e) => e.widget == w) ||
            byTooltip.evaluate().any((e) => e.widget == w))),
  );
}

/// Whether the button labelled [label] can be pressed.
bool buttonEnabled(WidgetTester tester, String label) {
  final widget = tester.widget(buttonLabelled(label).first);
  return switch (widget) {
    ButtonStyleButton(:final onPressed) => onPressed != null,
    IconButton(:final onPressed) => onPressed != null,
    _ => false,
  };
}
