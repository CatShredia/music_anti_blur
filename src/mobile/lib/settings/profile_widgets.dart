import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../account/avatar_editor.dart';
import '../api/api_client.dart';
import '../theme.dart';
import '../widgets/user_avatar.dart';

String initialsOf(String? name, String? email) {
  final src = (name != null && name.trim().isNotEmpty) ? name.trim() : (email ?? '').trim();
  if (src.isEmpty) {
    return '?';
  }
  final parts = src.split(RegExp(r'[\s._@-]+')).where((e) => e.isNotEmpty).toList();
  if (parts.length >= 2) {
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
  return src.substring(0, src.length >= 2 ? 2 : 1).toUpperCase();
}

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.initials, this.size = 34});
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
      child: Text(
        initials,
        style: TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.w700, fontSize: size * 0.4),
      ),
    );
  }
}

/// Кнопка-аватар в шапке Главной: открывает профиль поверх вкладок.
class ProfileAvatarButton extends StatefulWidget {
  const ProfileAvatarButton({super.key, required this.api});
  final ApiClient api;

  @override
  State<ProfileAvatarButton> createState() => _ProfileAvatarButtonState();
}

class _ProfileAvatarButtonState extends State<ProfileAvatarButton> {
  @override
  void initState() {
    super.initState();
    Future<UserDto>.sync(widget.api.ensureMe).then((_) {}).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Профиль',
      child: Tooltip(
        message: 'Профиль',
        child: InkResponse(
          onTap: () => context.push('/profile'),
          radius: 24,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: CurrentUserAvatar(api: widget.api, size: 34),
          ),
        ),
      ),
    );
  }
}

class ProfileHeader extends StatelessWidget {
  const ProfileHeader({super.key, this.name, this.email, this.avatarUrl, this.avatarColor, this.onAvatarTap});
  final String? name;
  final String? email;
  final String? avatarUrl;
  final String? avatarColor;

  /// Тап по аватару (меню загрузки/удаления фото).
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Semantics(
          button: onAvatarTap != null,
          label: 'Фото профиля',
          child: InkResponse(
            key: const ValueKey('profile-avatar'),
            onTap: onAvatarTap,
            radius: 40,
            child: UserAvatar(name: name ?? email, avatarUrl: avatarUrl, color: avatarColor, size: 64),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name ?? '…', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.headlineMedium),
              if (email != null)
                Text(email!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.vize.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Раздел профиля: заголовок и сгруппированные строки (или произвольный [child]).
class ProfileGroup extends StatelessWidget {
  const ProfileGroup({super.key, required this.title, this.rows = const [], this.child});
  final String title;
  final List<Widget> rows;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          ?child,
          ...rows,
        ],
      ),
    );
  }
}

/// Строка профиля высотой 56: иконка, подпись, значение, chevron.
class ProfileRow extends StatelessWidget {
  const ProfileRow({super.key, required this.icon, required this.label, this.value, this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = danger ? scheme.error : scheme.onSurface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(VizeRadii.card),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Icon(icon, color: danger ? scheme.error : context.vize.accentMuted),
            const SizedBox(width: 16),
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color)),
            ),
            if (value != null)
              Flexible(
                child: Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.vize.textSecondary)),
              ),
            if (!danger) Icon(Icons.chevron_right, color: context.vize.textSecondary),
          ],
        ),
      ),
    );
  }
}
