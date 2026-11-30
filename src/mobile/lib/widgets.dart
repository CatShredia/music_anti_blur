import 'errors/error_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'api/api_client.dart';
import 'player/mini_player.dart';
import 'theme.dart';
import 'validation/auth_rules.dart';

class FormFeedback {
  const FormFeedback({this.fields = const {}, this.banner});

  final Map<String, String> fields;
  final String? banner;

  static const empty = FormFeedback();

  String? operator [](String field) => fields[field];

  String? of(List<String> keys) {
    for (final key in keys) {
      final value = fields[key];
      if (value != null) {
        return value;
      }
    }
    return null;
  }

  factory FormFeedback.client(Map<String, String> codes) =>
      FormFeedback(fields: AuthMessages.localizeFields(codes));

  factory FormFeedback.fromError(Object error) {
    if (error is ApiException) {
      return FormFeedback(
        fields: error.localizedFields,
        banner: error.useBanner ? error.localizedMessage : null,
      );
    }
    return FormFeedback(banner: errorText(error));
  }
}

void showVizeError(BuildContext context, Object error) {
  final text = errorText(error);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

void showVizeMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class VizeFormBanner extends StatelessWidget {
  const VizeFormBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.vize.dangerBg,
        borderRadius: BorderRadius.circular(VizeRadii.field),
        border: Border.all(
          color: Theme.of(context).colorScheme.error.withValues(alpha: 0.4),
        ),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 14,
          height: 1.35,
        ),
      ),
    );
  }
}

class VizeTextField extends StatelessWidget {
  const VizeTextField({
    super.key,
    required this.controller,
    required this.label,
    this.errorText,
    this.maxLength,
    this.keyboardType,
    this.inputFormatters,
    this.textInputAction,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final int? maxLength;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLength: maxLength,
      inputFormatters: inputFormatters,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        counterText: '',
      ),
    );
  }
}

void popOrGo(BuildContext context, String location) {
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(location);
  }
}

class VizeLogo extends StatelessWidget {
  const VizeLogo({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      'Vize',
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.primary,
        letterSpacing: -0.4,
        height: 1,
      ),
    );
  }
}

class VizeHeader extends StatelessWidget {
  const VizeHeader({
    super.key,
    this.title,
    this.showLogo = false,
    this.showBack,
    this.onBack,
    this.trailing,
  });

  final String? title;
  final bool showLogo;
  final bool? showBack;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final canPop = GoRouter.of(context).canPop();
    final backVisible = showBack ?? (canPop && !showLogo);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (backVisible)
                IconButton(
                  tooltip: 'Назад',
                  onPressed: onBack ?? () => popOrGo(context, '/home'),
                  icon: Icon(
                    Icons.chevron_left,
                    size: 28,
                    color: context.vize.accentMuted,
                  ),
                )
              else if (showLogo)
                const Padding(
                  padding: EdgeInsets.only(left: 12, top: 8, bottom: 8),
                  child: VizeLogo(),
                )
              else
                const SizedBox(width: 12),
              const Spacer(),
              ?trailing,
            ],
          ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Text(
                title!,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
            ),
        ],
      ),
    );
  }
}

/// Маркер: экран отрисован внутри оболочки (таб-бар и мини-плеер даёт [AppChrome]).
class ShellMarker extends InheritedWidget {
  const ShellMarker({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellMarker>() != null;

  @override
  bool updateShouldNotify(ShellMarker oldWidget) => false;
}

class VizeScaffold extends StatelessWidget {
  const VizeScaffold({
    super.key,
    required this.body,
    this.header,
    this.tabIndex,
    this.showMiniPlayer = true,
  });

  final Widget body;
  final Widget? header;
  final int? tabIndex;
  final bool showMiniPlayer;

  @override
  Widget build(BuildContext context) {
    final inShell = ShellMarker.of(context);
    final bottom = !inShell && (showMiniPlayer || tabIndex != null)
        ? SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showMiniPlayer) const MiniPlayerBar(),
                if (tabIndex != null) VizeTabBar(index: tabIndex!),
              ],
            ),
          )
        : null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: VizeTheme.overlayFor(Theme.of(context).brightness),
      child: Scaffold(
        body: SafeArea(
          bottom: bottom == null && !inShell,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?header,
              Expanded(child: body),
            ],
          ),
        ),
        bottomNavigationBar: bottom,
      ),
    );
  }
}

/// Нижняя навигация: Главная, Поиск, Медиатека.
class VizeTabBar extends StatelessWidget {
  const VizeTabBar({super.key, required this.index, this.onSelect});

  final int index;

  /// Если null, переход делается через `context.go` по [tabRoutes].
  final ValueChanged<int>? onSelect;

  static const tabRoutes = ['/home', '/search', '/library'];
  static const _items = [
    (Icons.home_outlined, Icons.home, 'Главная'),
    (Icons.search, Icons.search, 'Поиск'),
    (Icons.library_music_outlined, Icons.library_music, 'Медиатека'),
  ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.vize.bgElevated,
        border: Border(top: BorderSide(color: context.vize.stroke)),
      ),
      child: SizedBox(
        height: 64,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: _TabItem(
                  icon: index == i ? _items[i].$2 : _items[i].$1,
                  label: _items[i].$3,
                  selected: index == i,
                  onTap: () => onSelect != null
                      ? onSelect!(i)
                      : context.go(tabRoutes[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.icon,
    required this.label,
    required this.selected,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconColor = selected ? scheme.primary : context.vize.textSecondary;
    final textColor = selected ? scheme.onSurface : context.vize.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: iconColor),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VizeChip extends StatelessWidget {
  const VizeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primary
          : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : context.vize.textSecondary,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : context.vize.accentMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class IdentifierTypeField extends StatelessWidget {
  const IdentifierTypeField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        VizeChip(
          label: 'Email',
          selected: value == 'email',
          onTap: () => onChanged('email'),
        ),
        const SizedBox(width: 8),
        VizeChip(
          label: 'Логин',
          selected: value == 'login',
          onTap: () => onChanged('login'),
        ),
      ],
    );
  }
}

class VizePasswordField extends StatefulWidget {
  const VizePasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.errorText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  State<VizePasswordField> createState() => _VizePasswordFieldState();
}

class _VizePasswordFieldState extends State<VizePasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscure,
      maxLength: AuthRules.passwordMax,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        counterText: '',
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Показать пароль' : 'Скрыть пароль',
          onPressed: () => setState(() => _obscure = !_obscure),
          icon: Icon(
            _obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
        ),
      ),
    );
  }
}

class VizeCodeField extends StatelessWidget {
  const VizeCodeField({
    super.key,
    required this.controller,
    this.errorText,
    this.onChanged,
    this.label = 'Код из письма',
  });

  final TextEditingController controller;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      maxLength: AuthRules.codeLength,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        counterText: '',
      ),
    );
  }
}

class VizePrimaryButton extends StatelessWidget {
  const VizePrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        maximumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.onPrimary,
              ),
            )
          : Text(label),
    );
  }
}

/// Вторичная кнопка: outlined pill высотой 52.
class VizeSecondaryButton extends StatelessWidget {
  const VizeSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        maximumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        side: BorderSide(color: context.vize.textSecondary),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

/// Разделитель «или» между primary и secondary.
class VizeOrDivider extends StatelessWidget {
  const VizeOrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final line = Expanded(
      child: Divider(height: 1, thickness: 1, color: context.vize.stroke),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'или',
              style: TextStyle(fontSize: 12, color: context.vize.textSecondary),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// Текстовая ссылка 14/600, подчёркивание при наведении и фокусе, тап-зона от 40.
class VizeLinkButton extends StatelessWidget {
  const VizeLinkButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        tapTargetSize: MaterialTapTargetSize.padded,
        foregroundColor: WidgetStatePropertyAll(color),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        textStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            decoration:
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused)
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      ),
      child: Text(label),
    );
  }
}

class VizeCard extends StatelessWidget {
  const VizeCard({super.key, required this.child, this.onTap, this.padding});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: padding ?? const EdgeInsets.all(16),
      child: child,
    );
    return Material(
      color: context.vize.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VizeRadii.card),
        side: BorderSide(color: context.vize.stroke),
      ),
      child: onTap == null
          ? body
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(VizeRadii.card),
              child: body,
            ),
    );
  }
}

class VizeSettingRow extends StatelessWidget {
  const VizeSettingRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return VizeCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: context.vize.accentMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (value != null)
            Text(
              value!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ?trailing,
          if (onTap != null && trailing == null)
            Icon(Icons.chevron_right, color: context.vize.accentMuted),
        ],
      ),
    );
  }
}
