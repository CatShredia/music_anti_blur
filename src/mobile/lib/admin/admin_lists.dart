import 'package:flutter/material.dart';

import '../theme.dart';
import 'admin_common.dart';
import 'admin_data.dart';

/// Ширина окна, с которой списки показываются таблицей (F3).
const adminTableMinWidth = 1024.0;

/// Поиск с debounce 300 мс (без Enter), фильтр-чипы и сортировка (F2).
class AdminListBar extends StatefulWidget {
  const AdminListBar({
    super.key,
    required this.query,
    required this.onChanged,
    this.hint = 'Поиск',
    this.filters = const [],
    this.sorts = const [],
    this.debounce = const Duration(milliseconds: 300),
  });

  final AdminListQuery query;
  final ValueChanged<AdminListQuery> onChanged;
  final String hint;

  /// (значение фильтра, подпись). Значение `null` в начало добавляется автоматически как «Все».
  final List<(String, String)> filters;

  /// (значение sort, подпись).
  final List<(String, String)> sorts;
  final Duration debounce;

  @override
  State<AdminListBar> createState() => _AdminListBarState();
}

class _AdminListBarState extends State<AdminListBar> {
  late final TextEditingController _c = TextEditingController(text: widget.query.q);
  late final Debouncer _debouncer = Debouncer(widget.debounce);

  @override
  void dispose() {
    _debouncer.dispose();
    _c.dispose();
    super.dispose();
  }

  void _onText(String text) => _debouncer.run(() {
        if (mounted) widget.onChanged(widget.query.copyWith(q: text.trim()));
      });

  @override
  Widget build(BuildContext context) {
    final q = widget.query;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _c,
            decoration: InputDecoration(hintText: widget.hint, prefixIcon: const Icon(Icons.search)),
            onChanged: _onText,
          ),
          if (widget.filters.isNotEmpty || widget.sorts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.filters.isNotEmpty)
                  ChoiceChip(label: const Text('Все'), selected: q.filter == null, onSelected: (_) => widget.onChanged(q.copyWith(filter: null))),
                for (final f in widget.filters)
                  ChoiceChip(
                    label: Text(f.$2),
                    selected: q.filter == f.$1,
                    onSelected: (_) => widget.onChanged(q.copyWith(filter: q.filter == f.$1 ? null : f.$1)),
                  ),
                if (widget.sorts.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: q.sort,
                    hint: const Text('Сортировка'),
                    underline: const SizedBox.shrink(),
                    items: [for (final s in widget.sorts) DropdownMenuItem(value: s.$1, child: Text('Сортировка: ${s.$2}'))],
                    onChanged: (v) => widget.onChanged(q.copyWith(sort: v, dir: null)),
                  ),
                  IconButton(
                    tooltip: 'Направление',
                    icon: Icon(q.dir == 'desc' ? Icons.arrow_downward : Icons.arrow_upward),
                    onPressed: () => widget.onChanged(q.copyWith(dir: q.dir == 'desc' ? 'asc' : 'desc', sort: q.sort ?? widget.sorts.first.$1)),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class AdminColumn<T> {
  const AdminColumn({required this.label, required this.cell, this.sortKey, this.numeric = false});

  final String label;
  final Widget Function(T item) cell;

  /// Значение параметра `sort` при клике по заголовку.
  final String? sortKey;
  final bool numeric;
}

/// Список: при ширине окна от 1024 px — `DataTable` с сортировкой по клику, иначе — плитки.
class AdminDataList<T> extends StatelessWidget {
  const AdminDataList({
    super.key,
    required this.items,
    required this.columns,
    required this.tileBuilder,
    required this.onOpen,
    this.query = const AdminListQuery(),
    this.onQueryChanged,
    this.rowActions,
    this.selected,
    this.onSelect,
    this.idOf,
    this.footer,
  });

  final List<T> items;
  final List<AdminColumn<T>> columns;
  final Widget Function(T item, Widget? leading) tileBuilder;
  final void Function(T item) onOpen;
  final AdminListQuery query;
  final ValueChanged<AdminListQuery>? onQueryChanged;
  final Widget Function(T item)? rowActions;

  /// Мультивыбор: id выбранных и обработчик (нужен [idOf]).
  final Set<String>? selected;
  final void Function(T item, bool value)? onSelect;
  final String Function(T item)? idOf;
  final Widget? footer;

  bool get _selectable => selected != null && onSelect != null && idOf != null;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminTableMinWidth;
    if (!wide) {
      return ListView(
        children: [
          for (final item in items)
            tileBuilder(
              item,
              _selectable
                  ? Checkbox(value: selected!.contains(idOf!(item)), onChanged: (v) => onSelect!(item, v ?? false))
                  : null,
            ),
          ?footer,
        ],
      );
    }
    final sortIndex = columns.indexWhere((c) => c.sortKey != null && c.sortKey == query.sort);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 320),
              child: DataTable(
                showCheckboxColumn: _selectable,
                sortColumnIndex: sortIndex < 0 ? null : sortIndex,
                sortAscending: query.dir != 'desc',
                dataRowMinHeight: 56,
                dataRowMaxHeight: 56,
                headingTextStyle: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.vize.textSecondary),
                columns: [
                  for (final c in columns)
                    DataColumn(
                      label: Text(c.label),
                      numeric: c.numeric,
                      onSort: c.sortKey == null || onQueryChanged == null
                          ? null
                          : (_, asc) => onQueryChanged!(query.copyWith(sort: c.sortKey, dir: asc ? 'asc' : 'desc')),
                    ),
                  if (rowActions != null) const DataColumn(label: Text('')),
                ],
                rows: [
                  for (final item in items)
                    DataRow(
                      selected: _selectable && selected!.contains(idOf!(item)),
                      onSelectChanged: _selectable ? (v) => onSelect!(item, v ?? false) : null,
                      cells: [
                        for (var i = 0; i < columns.length; i++)
                          DataCell(columns[i].cell(item), onTap: i <= 1 ? () => onOpen(item) : null),
                        if (rowActions != null) DataCell(rowActions!(item)),
                      ],
                    ),
                ],
              ),
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}
