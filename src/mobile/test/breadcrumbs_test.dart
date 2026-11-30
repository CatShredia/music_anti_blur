import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:music_anti_blur/widgets/breadcrumbs.dart';

Widget _wrap(Widget child, {double width = 400}) => MaterialApp(
      theme: VizeTheme.dark(),
      home: Scaffold(body: Center(child: SizedBox(width: width, child: child))),
    );

void main() {
  testWidgets('tapping a link calls navigate with its route; last item is not clickable', (t) async {
    final routes = <String>[];
    await t.pumpWidget(_wrap(Breadcrumbs(
      items: const [
        BreadcrumbItem('Band', '/artist/1'),
        BreadcrumbItem('Record', '/album/2'),
        BreadcrumbItem('Song'),
      ],
      onNavigate: (_, route) => routes.add(route),
    )));
    expect(find.text('›'), findsNWidgets(2));
    await t.tap(find.text('Band'));
    await t.tap(find.text('Record'));
    await t.tap(find.text('Song'));
    expect(routes, ['/artist/1', '/album/2']);
  });

  testWidgets('long labels are ellipsized on narrow width without overflow', (t) async {
    await t.pumpWidget(_wrap(
      Breadcrumbs(items: [
        BreadcrumbItem('A' * 80, '/artist/1'),
        BreadcrumbItem('B' * 80, '/album/2'),
      ]),
      width: 160,
    ));
    expect(t.takeException(), isNull);
  });
}
