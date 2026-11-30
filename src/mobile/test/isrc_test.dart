import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/admin/admin_common.dart';
import 'package:music_anti_blur/validation/catalog_rules.dart';

void main() {
  test('isrc validator', () {
    expect(CatalogRules.isrcCode(''), isNull);
    expect(CatalogRules.isrcCode('RUA1D2400001'), isNull);
    expect(CatalogRules.isrcCode('RU-A1D-24-00001'), isNull);
    expect(CatalogRules.isrcCode('ruA1D2400001'), CatalogRules.isrcFormat);
    expect(CatalogRules.isrcCode('RUA1D240000'), CatalogRules.isrcFormat);
    expect(CatalogRules.isrcCode('1UA1D2400001'), CatalogRules.isrcFormat);
    expect(CatalogRules.normalizeIsrc('RU-A1D-24-00001'), 'RUA1D2400001');
  });

  testWidgets('form shows isrc hint, blocks invalid value and normalizes valid one', (t) async {
    Map<String, String>? result;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await adminForm(context, title: 'T', fields: {'Название': 'x', 'ISRC': ''}),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(find.byTooltip(CatalogRules.isrcHint), findsOneWidget);

    await t.enterText(find.byType(TextFormField).last, 'bad');
    await t.tap(find.text('Сохранить'));
    await t.pumpAndSettle();
    expect(find.textContaining('Формат:'), findsOneWidget);
    expect(result, isNull);

    await t.enterText(find.byType(TextFormField).last, 'RU-A1D-24-00001');
    await t.tap(find.text('Сохранить'));
    await t.pumpAndSettle();
    expect(result, {'Название': 'x', 'ISRC': 'RUA1D2400001'});
  });
}
