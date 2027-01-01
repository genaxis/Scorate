import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'appearance.dart';
import 'library.dart';

class SearchDestination {
  SearchDestination(
    this.title,
    this.detail,
    this.icon,
    this.open, {
    String alternateTitles = '',
  }) : name = searchKey(title),
       aliases = alternateTitles.isEmpty
           ? const []
           : alternateTitles.split('\n').map(searchKey).toList();

  final String title, detail, name;
  final IconData icon;
  final VoidCallback open;

  final List<String> aliases;
  late final compact = [titleKey(name), ...aliases.map(titleKey)];
}

class QuickSearch extends StatefulWidget {
  const QuickSearch(this.destinations, {super.key});
  final List<SearchDestination> destinations;

  @override
  State<QuickSearch> createState() => _QuickSearchState();
}

class _QuickSearchState extends State<QuickSearch> {
  double get height => 60.0 * MediaQuery.textScalerOf(context).scale(14) / 14;
  final scroll = ScrollController();
  late List<SearchDestination> results = widget.destinations;
  int selected = 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void filter(String text) {
    final query = searchKey(text);
    final key = titleKey(text);
    final loose = key.length >= 3;
    final exact = <SearchDestination>[];
    final prefixes = <SearchDestination>[];
    final others = <SearchDestination>[];
    for (final item in widget.destinations) {
      if (item.name == query ||
          item.aliases.contains(query) ||
          (loose && item.compact.contains(key))) {
        exact.add(item);
      } else if (item.name.startsWith(query) ||
          item.aliases.any((name) => name.startsWith(query)) ||
          (loose && item.compact.any((name) => name.startsWith(key)))) {
        prefixes.add(item);
      } else if (item.name.contains(query) ||
          item.aliases.any((name) => name.contains(query)) ||
          (loose && item.compact.any((name) => name.contains(key)))) {
        others.add(item);
      }
    }
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      selected = 0;
      results = [...exact, ...prefixes, ...others];
    });
  }

  void openSelected() {
    if (results.isNotEmpty) {
      Navigator.pop(context, results[selected]);
    }
  }

  void move(int delta) {
    if (results.isEmpty) return;
    setState(() => selected = (selected + delta) % results.length);
    if (!scroll.hasClients) return;
    final position = scroll.position;
    final top = selected * height;
    final bottom = top + height + 14 - position.viewportDimension;
    if (top < position.pixels) {
      scroll.jumpTo(top);
    } else if (bottom > position.pixels) {
      scroll.jumpTo(bottom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 590,
        height: height * 6 + 128,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.enter): openSelected,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter):
                      openSelected,
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      move(-1),
                },
                child: TextField(
                  autofocus: true,
                  onChanged: filter,
                  onSubmitted: (_) => openSelected(),
                  onEditingComplete: () {},
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: t(
                      'Название, жанр, коллекция или раздел',
                      'Title, genre, collection or section',
                    ),
                    suffixIcon: IconButton(
                      tooltip: t('Закрыть', 'Close'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: results.isEmpty
                  ? Center(child: Text(t('Ничего не найдено', 'No results')))
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      controller: scroll,
                      itemCount: results.length,
                      itemExtent: height,
                      itemBuilder: (_, i) {
                        final item = results[i];
                        final active = selected == i;
                        final color = active
                            ? scheme.primary
                            : scheme.onSurfaceVariant;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Material(
                            color: active
                                ? scheme.primary.withValues(alpha: .105)
                                : Colors.transparent,
                            borderRadius: controlRadius,
                            child: InkWell(
                              borderRadius: controlRadius,
                              onFocusChange: (focused) {
                                if (focused && selected != i) {
                                  setState(() => selected = i);
                                }
                              },
                              onTap: () => Navigator.pop(context, item),
                              child: Semantics(
                                selected: active,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    spacing: 12,
                                    children: [
                                      Icon(item.icon, color: color, size: 21),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Tooltip(
                                              message: item.title,
                                              excludeFromSemantics: true,
                                              child: Text(
                                                item.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: active
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (item.detail !=
                                                t('Раздел', 'Section'))
                                              Text(
                                                item.detail,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (active)
                                        Icon(
                                          Icons.keyboard_return_rounded,
                                          color: color,
                                          size: 18,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (MediaQuery.sizeOf(context).height > 400)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: Text(
                        t(
                          'Найдено: ${results.length}',
                          'Results: ${results.length}',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: context.muted),
                      ),
                    ),
                    if (MediaQuery.sizeOf(context).width >= 540)
                      Flexible(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            t(
                              '↑ ↓  Выбор      Enter  Открыть      Esc  Закрыть',
                              '↑ ↓  Select      Enter  Open      Esc  Close',
                            ),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: context.muted),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
