import 'package:flutter/material.dart';

import '../player/mini_player.dart';
import '../widgets.dart';

/// Общая рамка вкладок и детальных экранов: плавающий мини-плеер над таб-баром.
class AppChrome extends StatelessWidget {
  const AppChrome({super.key, required this.index, required this.onSelect, required this.child});

  final int index;
  final ValueChanged<int> onSelect;
  final Widget child;

  /// Последняя активная вкладка: детальные экраны подсвечивают её.
  static int lastTab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ShellMarker(child: child),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayerBar(),
            VizeTabBar(index: index, onSelect: onSelect),
          ],
        ),
      ),
    );
  }
}
