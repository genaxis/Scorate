import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'library_filters.dart';
import 'preferences.dart';
import 'entry_indicators.dart';

enum _Column {
  title(220, LibrarySort.titleUp, LibrarySort.titleDown),
  score(108, LibrarySort.scoreUp, LibrarySort.scoreDown),
  status(160, LibrarySort.statusUp, LibrarySort.statusDown),
  progress(240, LibrarySort.progressUp, LibrarySort.progressDown),
  year(86, LibrarySort.yearUp, LibrarySort.yearDown),
  activity(216, LibrarySort.oldest, LibrarySort.recent);

  const _Column(this.width, this.up, this.down);
  final double width;
  final LibrarySort up, down;

  String get widthKey => 'tableWidth_$name';
  double get minimum => this == title ? 128 : 76;
  double? savedWidth(Preferences prefs) {
    final value = double.tryParse(prefs.values[widthKey] ?? '');
    return value != null && value.isFinite ? value.clamp(minimum, 800.0) : null;
  }

  String label(BuildContext context) => switch (this) {
    title => context.tr('Название', 'Title'),
    score => context.tr('Оценка', 'Rating'),
    status => context.tr('Статус', 'Status'),
    progress => context.tr('Прогресс', 'Progress'),
    year => context.tr('Год', 'Year'),
    activity => context.tr('Последняя активность', 'Last activity'),
  };

  bool visible(Preferences prefs) =>
      this == title || prefs.values['table_$name'] != 'false';

  LibrarySort next(LibrarySort current) {
    if (current == up) return down;
    if (current == down) return up;
    return this == title || this == status ? up : down;
  }
}

class TableColumnsButton extends StatelessWidget {
  const TableColumnsButton(this.prefs, {super.key});
  final Preferences prefs;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final column in _Column.values.skip(1))
        MenuItemButton(
          closeOnActivate: false,
          style: ButtonStyle(
            backgroundColor: column.visible(prefs)
                ? WidgetStatePropertyAll(context.accent.withValues(alpha: .12))
                : null,
            minimumSize: const WidgetStatePropertyAll(Size(184, 36)),
          ),
          onPressed: () =>
              prefs.set('table_${column.name}', '${!column.visible(prefs)}'),
          child: Semantics(
            selected: column.visible(prefs),
            child: Text(
              column.label(context),
              style: TextStyle(
                color: column.visible(prefs) ? context.accent : context.muted,
              ),
            ),
          ),
        ),
      const Divider(),
      MenuItemButton(
        onPressed: () => prefs.saveAll({
          for (final column in _Column.values) column.widthKey: '',
        }),
        child: Text(context.tr('Сбросить ширину', 'Reset widths')),
      ),
    ],
    builder: (_, controller, _) => IconButton(
      tooltip: context.tr('Настроить колонки', 'Choose columns'),
      icon: const Icon(Icons.view_column_outlined),
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
    ),
  );
}

class _TableRating extends StatefulWidget {
  const _TableRating(this.item, this.prefs, this.save, {required super.key});
  final Entry item;
  final Preferences prefs;
  final void Function(Entry, double?) save;
  @override
  State<_TableRating> createState() => _TableRatingState();
}

class _TableRatingState extends State<_TableRating> {
  final input = TextEditingController();
  bool editing = false, invalid = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void cancel() {
    if (mounted && editing) setState(() => editing = false);
  }

  void submit(String raw) {
    final text = raw.trim().replaceAll(',', '.');
    final score = double.tryParse(text);
    if (text.isNotEmpty &&
        (score == null || !score.isFinite || score < 0 || score > 10)) {
      setState(() => invalid = true);
      return;
    }
    cancel();
    widget.save(widget.item, score);
  }

  @override
  Widget build(BuildContext context) {
    if (!editing) {
      return Tooltip(
        message: context.tr(
          'Оценка 0–10 · Enter сохранит',
          'Rating 0–10 · Enter saves',
        ),
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 36),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: () {
            input.text = widget.item.score?.toStringAsFixed(1) ?? '';
            input.selection = TextSelection(
              baseOffset: 0,
              extentOffset: input.text.length,
            );
            setState(() {
              editing = true;
              invalid = false;
            });
          },
          child: PersonalRating(widget.item.score, widget.prefs),
        ),
      );
    }
    return SizedBox(
      width: 68,
      height: 36,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): cancel},
        child: Focus(
          onFocusChange: (focused) {
            if (!focused) cancel();
          },
          child: TextField(
            controller: input,
            autofocus: true,
            textAlign: TextAlign.center,
            onSubmitted: submit,
            onEditingComplete: () {},
            onTapOutside: (_) => cancel(),
            onChanged: (_) {
              if (invalid) setState(() => invalid = false);
            },
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              isDense: true,
              hintText: '0–10',
              contentPadding: const EdgeInsets.symmetric(
                vertical: 9,
                horizontal: 3,
              ),
              focusedBorder: invalid
                  ? OutlineInputBorder(
                      borderRadius: controlRadius,
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class LibraryTable extends StatefulWidget {
  static double rowHeight(BuildContext context, Preferences prefs) {
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final base = switch (prefs.density) {
      InterfaceDensity.compact => 48.0,
      InterfaceDensity.normal => 56.0,
      InterfaceDensity.spacious => 64.0,
    };
    return math.max(44.0, base * scale);
  }

  const LibraryTable({
    super.key,
    required this.items,
    required this.prefs,
    required this.scroll,
    required this.sort,
    required this.onSort,
    required this.selection,
    this.activeId,
    required this.onTap,
    this.onRate,
    required this.wrapRow,
  });

  final List<Entry> items;
  final void Function(Entry, double?)? onRate;
  final Preferences prefs;
  final ScrollController scroll;
  final LibrarySort sort;
  final ValueChanged<int> onSort;
  final Set<String>? selection;
  final String? activeId;
  final ValueChanged<Entry> onTap;
  final Widget Function(Entry, Widget) wrapRow;

  @override
  State<LibraryTable> createState() => _LibraryTableState();
}

class _LibraryTableState extends State<LibraryTable> {
  final horizontal = ScrollController(keepScrollOffset: false);
  final keyboard = FocusNode(debugLabel: 'library rows');
  String? cursor;
  _Column? resizing;
  double dragWidth = 0;

  @override
  void initState() {
    super.initState();
    final focus = FocusManager.instance.primaryFocus?.context;
    if (widget.selection == null &&
        focus?.findAncestorWidgetOfExactType<EditableText>() == null) {
      keyboard.requestFocus();
    }
  }

  @override
  void dispose() {
    horizontal.dispose();
    keyboard.dispose();
    super.dispose();
  }

  void activateRow(Entry item) {
    cursor = item.id;
    widget.onTap(item);
    if (widget.selection == null) keyboard.requestFocus();
  }

  KeyEventResult handleKey(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus ||
        event is KeyUpEvent ||
        widget.selection != null ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final open =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    final down = key == LogicalKeyboardKey.arrowDown;
    if (!open && !down && key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final items = widget.items;
    final scroll = widget.scroll;
    if (items.isEmpty || !scroll.hasClients) return KeyEventResult.ignored;
    final height = LibraryTable.rowHeight(context, widget.prefs);
    var index = items.indexWhere((e) => e.id == (cursor ?? widget.activeId));
    if (index < 0) {
      index = (scroll.offset / height).ceil().clamp(0, items.length - 1);
    } else if (!open) {
      index = (index + (down ? 1 : -1)).clamp(0, items.length - 1);
    }
    final top = height * index;
    final bottom = top + height + 44 - scroll.position.viewportDimension;
    final target = scroll.offset.clamp(math.min(top, bottom), top);
    if (target != scroll.offset) {
      scroll.jumpTo(
        target.clamp(0.0, scroll.position.maxScrollExtent).toDouble(),
      );
    }
    setState(() => cursor = items[index].id);
    if (open && event is KeyDownEvent) activateRow(items[index]);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: panelRadius,
    child: LayoutBuilder(
      builder: (context, bounds) {
        final viewport = math.max(
          0.0,
          bounds.maxWidth - ScorateScrollBehavior.gutter,
        );
        final columns = _Column.values
            .where((c) => c.visible(widget.prefs))
            .toList();
        final widths = {
          for (final c in columns)
            c: resizing == c
                ? dragWidth
                : c.savedWidth(widget.prefs) ?? c.width,
        };
        final rest = columns
            .skip(1)
            .fold<double>(0, (sum, c) => sum + widths[c]!);
        const title = _Column.title;
        final limit = columns.length == 1
            ? viewport
            : math.max(title.minimum, viewport * .55);
        if (resizing != title && title.savedWidth(widget.prefs) == null) {
          // Resizing another column must not move its left edge.
          final defaults = columns
              .skip(1)
              .fold<double>(0, (sum, c) => sum + c.width);
          widths[title] = math.max(title.width, viewport - defaults);
        }
        widths[title] = math.min(viewport, math.min(widths[title]!, limit));
        final extent = math.max(0.0, rest + widths[title]! - viewport);
        return ScrollConfiguration(
          behavior: const ScorateScrollBehavior(showHorizontalThumb: true),
          child: SingleChildScrollView(
            controller: horizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: bounds.maxWidth + extent,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: bounds.maxWidth,
                    child: shift(
                      1,
                      extent,
                      buildRows(context, widths, rest, limit, extent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  // Keep the vertical viewport fixed and move only the cells after Title.
  Widget shift(double direction, double extent, Widget child) =>
      AnimatedBuilder(
        animation: horizontal,
        child: child,
        builder: (_, content) => Transform.translate(
          offset: Offset(
            // Flutter can correct scroll dimensions silently during a resize.
            horizontal.hasClients
                ? direction * horizontal.offset.clamp(0.0, extent)
                : 0,
            0,
          ),
          child: content,
        ),
      );

  Widget buildRows(
    BuildContext context,
    Map<_Column, double> widths,
    double rest,
    double titleLimit,
    double extent,
  ) {
    final prefs = widget.prefs;
    final sort = widget.sort;
    final selection = widget.selection;
    final items = widget.items;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final local = MaterialLocalizations.of(context);
    final columns = widths.keys;
    final types = context.types;

    Widget cell(_Column column, Widget child) {
      final padded = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
      return SizedBox(width: widths[column], child: padded);
    }

    Widget line(Widget Function(_Column) buildCell) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: scheme.outlineVariant)),
          ),
          child: buildCell(_Column.title),
        ),
        if (rest > 0)
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: rest,
                maxWidth: rest,
                child: shift(
                  -1,
                  extent,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final c in columns.skip(1)) buildCell(c)],
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    Widget header(_Column column) {
      final active = sort == column.up || sort == column.down;
      return Stack(
        children: [
          cell(
            column,
            InkWell(
              key: ValueKey('sort-${column.name}'),
              onTap: () => widget.onSort(column.next(sort).index),
              child: Row(
                spacing: 4,
                children: [
                  Flexible(
                    child: Text(
                      column.label(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: active
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (active)
                    Icon(
                      sort == column.up
                          ? Icons.arrow_upward
                          : Icons.arrow_downward,
                      color: scheme.primary,
                      size: 16,
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 12,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                key: ValueKey('resize-${column.name}'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) {
                  resizing = column;
                  dragWidth = widths[column]!;
                },
                onHorizontalDragUpdate: (details) => setState(() {
                  final max = column == _Column.title
                      ? math.min(800.0, titleLimit)
                      : 800.0;
                  dragWidth = (dragWidth + details.delta.dx).clamp(
                    column.minimum,
                    math.max(max, column.minimum),
                  );
                }),
                onHorizontalDragCancel: () => setState(() => resizing = null),
                onHorizontalDragEnd: (_) {
                  setState(() => resizing = null);
                  prefs.set(column.widthKey, dragWidth.toStringAsFixed(1));
                },
                child: Center(
                  child: Container(
                    width: 2,
                    height: 18,
                    color: resizing == column
                        ? scheme.primary
                        : scheme.outlineVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget value(Entry item, _Column column) {
      Widget label(String text, {TextStyle? style}) => Tooltip(
        message: text,
        child: Text(
          text,
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
      switch (column) {
        case _Column.score:
          return cell(
            column,
            widget.onRate == null
                ? PersonalRating(item.score, prefs)
                : _TableRating(
                    item,
                    prefs,
                    widget.onRate!,
                    key: ValueKey('table-rating-${item.id}'),
                  ),
          );
        case _Column.status:
          return cell(
            column,
            Tooltip(
              message: context.states[item.status],
              child: EntryStatus(item.status),
            ),
          );
        case _Column.progress:
          return cell(
            column,
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                label(entryProgress(context, item) ?? '—'),
                if (item.total > 0) EntryProgressBar(item),
              ],
            ),
          );
        case _Column.year:
          return cell(column, label(item.year.isEmpty ? '—' : item.year));
        case _Column.activity:
          return cell(
            column,
            label(
              local.formatShortDate(
                DateTime.fromMicrosecondsSinceEpoch(item.updated),
              ),
            ),
          );
        case _Column.title:
          break;
      }
      return cell(
        column,
        Row(
          children: [
            if (selection != null)
              Checkbox(
                value: selection.contains(item.id),
                onChanged: (_) => widget.onTap(item),
              ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(item.title, style: theme.textTheme.titleSmall),
                  Text(
                    types[item.category],
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.muted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Focus(
      focusNode: keyboard,
      onKeyEvent: handleKey,
      onFocusChange: (_) => setState(() {}),
      child: CustomScrollView(
        controller: widget.scroll,
        slivers: [
          PinnedHeaderSliver(
            child: Material(
              color: Color.alphaBlend(
                scheme.primary.withValues(alpha: .07),
                scheme.surfaceContainerHigh,
              ),
              child: SizedBox(height: 44, child: line(header)),
            ),
          ),
          SliverFixedExtentList.builder(
            itemCount: items.length,
            itemExtent: LibraryTable.rowHeight(context, prefs),
            itemBuilder: (_, i) {
              final item = items[i];
              final focused =
                  selection == null &&
                  keyboard.hasPrimaryFocus &&
                  item.id == cursor;
              return widget.wrapRow(
                item,
                Material(
                  color:
                      selection?.contains(item.id) == true ||
                          item.id == widget.activeId ||
                          focused
                      ? scheme.primary.withValues(alpha: .14)
                      : i.isEven
                      ? Colors.transparent
                      : scheme.surfaceContainerLow,
                  child: InkWell(
                    canRequestFocus: selection != null,
                    onTap: () => activateRow(item),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: focused
                            ? Border.all(color: scheme.primary)
                            : null,
                      ),
                      child: line((c) => value(item, c)),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
