import 'package:flutter/material.dart';

/// Разбирает hex `#RRGGBB` с сервера; `null`, если строка не цвет.
Color? parseAvatarColor(String? hex) {
  if (hex == null) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// Буква аватара: первая буква никнейма в верхнем регистре, `?` для пустого имени.
String avatarLetter(String? name) {
  final text = name?.trim() ?? '';
  if (text.isEmpty) return '?';
  return String.fromCharCode(text.runes.first).toUpperCase();
}

/// Аватар пользователя: картинка в круге либо первая буква ника на фоне [color] (hex с сервера).
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.name, this.avatarUrl, this.color, this.size = 34});

  final String? name;
  final String? avatarUrl;
  final String? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = parseAvatarColor(color);
    final letter = Container(
      key: const ValueKey('user-avatar-letter'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg ?? scheme.primary, shape: BoxShape.circle),
      child: Text(
        avatarLetter(name),
        style: TextStyle(color: bg == null ? scheme.onPrimary : Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.42, height: 1),
      ),
    );
    final url = avatarUrl;
    if (url == null || url.isEmpty) return letter;
    // Буква лежит под картинкой: пока фото грузится или не загрузилось, видна она.
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          letter,
          ClipOval(
            child: Image.network(
              url,
              key: const ValueKey('user-avatar-image'),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}
