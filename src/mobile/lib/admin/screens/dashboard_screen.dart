import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../theme.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../async_view.dart';

/// Ссылки на внешние панели из конфигурации сборки: `--dart-define=GRAFANA_URL=...`.
const grafanaUrl = String.fromEnvironment('GRAFANA_URL', defaultValue: 'http://localhost:3000');
const hangfireUrl = String.fromEnvironment('HANGFIRE_URL', defaultValue: 'http://localhost:5080/hangfire');

enum _Tone { error, warning, neutral }

class _Card {
  const _Card(this.title, this.value, this.tone, [this.route]);

  final String title;
  final int value;
  final _Tone tone;
  final String? route;
}

/// Маршрут каталога с фильтром (F2) для карточек «Требует внимания».
String catalogFilterRoute(String filter) => '/admin/catalog?tab=albums&filter=$filter';

/// Дашборд `/admin`: «Требует внимания» и итоги по `GET /admin/stats` (F1).
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  AdminStats? _stats;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _stats = await widget.api.adminStats();
      _error = null;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() {});
  }

  List<_Card> _attention(AdminStats s) {
    int a(String k) => s.attention[k] ?? 0;
    return [
      _Card('Треки без файла', a('tracksWithoutSource'), _Tone.error, catalogFilterRoute('no_source')),
      _Card('Треки с ошибкой', a('tracksFailed'), _Tone.error, catalogFilterRoute('failed')),
      _Card('Рендиции failed / зависли > 30 мин', a('renditionsFailed') + a('renditionsStuck'), _Tone.error, catalogFilterRoute('failed')),
      _Card('Альбомы без обложки', a('albumsWithoutCover'), _Tone.warning, catalogFilterRoute('no_cover')),
      _Card('Альбомы без жанра', a('albumsWithoutGenre'), _Tone.warning, catalogFilterRoute('no_genre')),
      _Card('В корзине, очистка в ближайшие 7 дней', a('trashPurgeSoon'), _Tone.warning, '/admin/trash'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Требует внимания',
      child: AsyncView<AdminStats>(
        data: _stats,
        error: _error,
        onRetry: _load,
        builder: (s) {
          int t(String k) => s.totals[k] ?? 0;
          int u(String k) => s.users[k] ?? 0;
          return ListView(
            children: [
              _grid([for (final c in _attention(s)) _StatCard(card: c)]),
              const SizedBox(height: 24),
              Text('Каталог', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              _grid([
                _StatCard(card: _Card('Исполнителей', t('artists'), _Tone.neutral, '/admin/catalog')),
                _StatCard(card: _Card('Альбомов', t('albums'), _Tone.neutral, '/admin/catalog?tab=albums')),
                _StatCard(card: _Card('Треков', t('tracks'), _Tone.neutral)),
                _StatCard(card: _Card('В корзине', t('trash'), _Tone.neutral, '/admin/trash')),
              ]),
              const SizedBox(height: 24),
              Text('Пользователи', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              _grid([
                _StatCard(card: _Card('Всего', u('total'), _Tone.neutral, '/admin/users')),
                _StatCard(card: _Card('Активных за 30 дней', u('active30d'), _Tone.neutral)),
                _StatCard(card: _Card('С приватными загрузками', u('withPrivateUploads'), _Tone.neutral)),
                _StatCard(card: _Card('Квота ≥ 90%', u('nearQuota'), _Tone.warning, '/admin/users')),
              ]),
              const SizedBox(height: 24),
              Text('Панели', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              SelectableText('Grafana: $grafanaUrl'),
              SelectableText('Hangfire: $hangfireUrl'),
            ],
          );
        },
      ),
    );
  }

  Widget _grid(List<Widget> cards) => Wrap(spacing: 12, runSpacing: 12, children: cards);
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.card});

  final _Card card;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = switch (card.tone) {
      _Tone.error => scheme.error,
      _Tone.warning => context.vize.warning,
      _Tone.neutral => context.vize.stroke,
    };
    final active = card.value > 0 && card.tone != _Tone.neutral;
    return Container(
      width: 240,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.vize.surface,
        borderRadius: BorderRadius.circular(VizeRadii.card),
        border: Border(left: BorderSide(color: active ? accent : context.vize.stroke, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(card.title, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary)),
          const SizedBox(height: 8),
          Text('${card.value}', key: ValueKey('stat-${card.title}'), style: Theme.of(context).textTheme.displaySmall),
          if (card.route != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => context.go(card.route!), child: const Text('Показать →')),
            ),
        ],
      ),
    );
  }
}
