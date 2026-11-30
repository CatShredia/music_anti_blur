import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme.dart';
import '../widgets.dart';

/// Максимальная ширина формы на широком экране.
const double kAuthMaxWidth = 420;

/// Каркас экранов авторизации: логотип или кнопка «Назад», крупный заголовок,
/// форма шириной до 420 по центру, боковые поля 16.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.children,
    this.showLogo = false,
    this.showBack,
  });

  final String title;
  final List<Widget> children;
  final bool showLogo;
  final bool? showBack;

  @override
  Widget build(BuildContext context) {
    final back = showBack ?? (!showLogo && GoRouter.of(context).canPop());
    return VizeScaffold(
      showMiniPlayer: false,
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - kAuthMaxWidth) / 2).clamp(16.0, double.infinity);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 8, side, 24),
            children: [
              if (showLogo)
                const Padding(padding: EdgeInsets.only(top: 16, bottom: 24), child: VizeLogo(size: 28))
              else if (back)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Transform.translate(
                    offset: const Offset(-12, 0),
                    child: IconButton(
                      tooltip: 'Назад',
                      onPressed: () => popOrGo(context, '/login'),
                      icon: Icon(Icons.chevron_left, size: 28, color: context.vize.accentMuted),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Text(title, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: 28)),
              ),
              ...children,
            ],
          );
        },
      ),
    );
  }
}
