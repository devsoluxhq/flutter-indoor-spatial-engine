import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine_example/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('refuses to start without a verified model setup', (
    tester,
  ) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Localization: initializing'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pump();

    expect(find.textContaining('Add a verified .ort artifact'), findsOneWidget);
    final stop = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Stop'),
    );
    expect(stop.onPressed, isNull);
  });
}
