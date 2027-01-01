import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'entry_indicators.dart';
import 'preferences.dart';
import 'appearance.dart';

class LibraryCard extends StatefulWidget {
  const LibraryCard({
    super.key,
    required this.item,
    required this.image,
    required this.coverPixels,
    required this.prefs,
    required this.row,
    required this.onOpen,
    required this.onEdit,
    required this.onToggleFavorite,
    this.onRate,
    this.selected = false,
    this.onSelected,
  });

  static double captionHeight(BuildContext context, Preferences prefs) {
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return (112 * scale + (prefs.density == InterfaceDensity.spacious ? 12 : 0))
        .clamp(94.0, double.infinity);
  }

  final Entry item;
  final Uint8List? image;
  final int coverPixels;
  final Preferences prefs;
  final bool row;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final VoidCallback onOpen, onEdit, onToggleFavorite;
  final ValueChanged<double?>? onRate;

  @override
  State<LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<LibraryCard> {
  static const controlSize = 34.0;
  static const coverControl = Color(0xe0212325);
  bool hovering = false;
  bool ratingOpen = false, invalidRating = false;
  TextEditingController? _ratingInput;

  @override
  void didUpdateWidget(LibraryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onRate == null) ratingOpen = false;
  }

  @override
  void dispose() {
    _ratingInput?.dispose();
    super.dispose();
  }

  void beginRating() {
    final controller = _ratingInput ??= TextEditingController();
    final text = item.score?.toStringAsFixed(1) ?? '';
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() {
      invalidRating = false;
      ratingOpen = true;
    });
  }

  void cancelRating() {
    if (ratingOpen) setState(() => ratingOpen = false);
  }

  void submitRating(String input) {
    final text = input.trim();
    final value = double.tryParse(text.replaceAll(',', '.'));
    if (text.isNotEmpty &&
        (value == null || !value.isFinite || value < 0 || value > 10)) {
      setState(() => invalidRating = true);
      return;
    }
    cancelRating();
    widget.onRate?.call(value);
  }

  Entry get item => widget.item;
  Preferences get prefs => widget.prefs;

  Widget editButton({required bool onCover}) => IconButton(
    tooltip: context.tr('Редактировать запись', 'Edit entry'),
    icon: const Icon(Icons.edit_outlined),
    onPressed: widget.onEdit,
    style: cardControl(
      onCover ? Colors.white : context.muted,
      onCover: onCover,
    ),
  );

  Widget selectionBox() => Tooltip(
    message: widget.selected
        ? context.tr('Снять выделение', 'Deselect entry')
        : context.tr('Выделить запись', 'Select entry'),
    child: Material(
      color: coverControl,
      borderRadius: controlRadius,
      child: SizedBox.square(
        dimension: controlSize,
        child: Checkbox(
          value: widget.selected,
          onChanged: (value) => widget.onSelected?.call(value == true),
          side: const BorderSide(color: Colors.white, width: 1.5),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
      ),
    ),
  );

  Widget heart({required bool onCover}) {
    final selected = item.favorite;
    final t = context.tr;
    return IconButton(
      onPressed: widget.onToggleFavorite,
      tooltip: selected
          ? t('Убрать из избранного', 'Remove from favourites')
          : t('Добавить в избранное', 'Add to favourites'),
      isSelected: selected,
      icon: const Icon(Icons.favorite_border),
      selectedIcon: const Icon(Icons.favorite),
      style: cardControl(
        selected
            ? const Color(0xffef454d)
            : onCover
            ? Colors.white
            : context.muted,
        onCover: onCover,
      ),
    );
  }

  ButtonStyle cardControl(Color color, {required bool onCover}) => ButtonStyle(
    backgroundColor: onCover
        ? const WidgetStatePropertyAll(coverControl)
        : null,
    foregroundColor: enabledColour(color),
    fixedSize: const WidgetStatePropertyAll(Size.square(controlSize)),
    minimumSize: const WidgetStatePropertyAll(Size.square(controlSize)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    overlayColor: onCover ? controlOverlay(Colors.white, Colors.white) : null,
  );

  Widget rating({required bool onCover}) {
    final score = item.score;
    final color = score == null
        ? (onCover ? Colors.white70 : context.muted)
        : prefs.score(context, score, onCover: onCover);
    final scheme = Theme.of(context).colorScheme;
    final content = FittedBox(
      fit: BoxFit.scaleDown,
      child: PersonalRating(
        score,
        prefs,
        onCover: onCover,
        style: const TextStyle(fontSize: 13),
      ),
    );
    if (ratingOpen) {
      final border = OutlineInputBorder(
        borderRadius: controlRadius,
        borderSide: BorderSide(
          color: invalidRating ? scheme.error : scheme.primary,
        ),
      );
      return SizedBox(
        width: 62,
        height: 36,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): cancelRating,
          },
          child: Focus(
            onFocusChange: (focused) {
              if (!focused) cancelRating();
            },
            child: TextField(
              controller: _ratingInput,
              autofocus: true,
              onTapOutside: (_) => cancelRating(),
              onEditingComplete: () {},
              onSubmitted: submitRating,
              onChanged: (_) {
                if (invalidRating) setState(() => invalidRating = false);
              },
              textAlign: TextAlign.center,
              textAlignVertical: TextAlignVertical.center,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                isDense: true,
                fillColor: scheme.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                border: border,
                enabledBorder: border,
                focusedBorder: border,
                hintText: '0–10',
              ),
            ),
          ),
        ),
      );
    }
    if (widget.onRate == null) {
      return SizedBox.square(
        key: const ValueKey('cover-rating'),
        dimension: controlSize,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: onCover ? coverControl : null,
            borderRadius: controlRadius,
          ),
          child: Center(child: content),
        ),
      );
    }
    return Tooltip(
      message: context.tr(
        'Оценка 0–10 · Enter сохраняет',
        'Rating 0–10 · Enter saves',
      ),
      child: TextButton(
        key: const ValueKey('cover-rating'),
        onPressed: beginRating,
        style: cardControl(color, onCover: onCover),
        child: content,
      ),
    );
  }

  Widget cover(ColorScheme scheme) {
    final image = widget.image;
    final tint = [
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
    ][item.category % 3];
    final symbol = Icon(
      categoryIcon(item.category),
      size: widget.row ? 24 : 42,
      color: tint,
    );
    final placeholder = widget.row
        ? Center(child: symbol)
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    tint.withValues(alpha: .17),
                    scheme.surfaceContainerLow,
                  ),
                  scheme.surfaceContainerLow,
                ],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 46),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: CircleAvatar(
                        radius: 38,
                        backgroundColor: tint.withValues(alpha: .09),
                        child: symbol,
                      ),
                    ),
                  ),
                  Text(
                    context.types[item.category].toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: context.muted,
                      letterSpacing: 1.1,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
    final art = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: image == null
          ? placeholder
          : Image.memory(
              image,
              fit: prefs.coverFit,
              cacheWidth: widget.coverPixels,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
    if (widget.row) {
      return Stack(
        fit: StackFit.expand,
        children: [
          art,
          if (widget.onSelected != null)
            Positioned(bottom: 2, left: 2, child: selectionBox()),
        ],
      );
    }

    final animate =
        prefs.animateCards && !MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedScale(
            scale: animate && hovering && image != null ? 1.035 : 1,
            duration: animate
                ? const Duration(milliseconds: 170)
                : Duration.zero,
            curve: Curves.easeOut,
            child: art,
          ),
          Positioned(
            top: 8,
            left: prefs.ratingOnRight ? null : 8,
            right: prefs.ratingOnRight ? 8 : null,
            child: rating(onCover: true),
          ),
          Positioned(
            top: 8,
            left: prefs.ratingOnRight ? 8 : null,
            right: prefs.ratingOnRight ? null : 8,
            child: heart(onCover: true),
          ),
          if (widget.onSelected != null)
            Positioned(bottom: 8, left: 8, child: selectionBox()),
          if (widget.onSelected != null)
            Positioned(bottom: 8, right: 8, child: editButton(onCover: true)),
          if (item.total > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: EntryProgressBar(item, onCover: true),
            ),
        ],
      ),
    );
  }

  Widget details(ThemeData theme) {
    final scheme = theme.colorScheme;
    final calculated = item.calculated;
    final progress = entryProgress(context, item);
    final tags = item.tags.isNotEmpty ? item.tags : item.genres;
    final metadata = [
      if (prefs.showYear && item.year.isNotEmpty) item.year,
      if (tags.isNotEmpty) tags,
    ].join(' · ');
    final secondary = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    return Column(
      mainAxisAlignment: widget.row
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Tooltip(
          message: item.title,
          child: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: widget.row ? 16 : 17,
              height: 1.12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (progress != null)
          Tooltip(
            message: progress,
            child: Text(
              progress,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            ),
          ),
        if (prefs.showStatus || calculated != null)
          Row(
            spacing: 6,
            children: [
              if (prefs.showStatus)
                Expanded(child: EntryStatus(item.status, style: secondary)),
              if (calculated != null)
                Tooltip(
                  message: context.tr('По критериям', 'Weighted rating'),
                  child: Text(
                    'Σ ${calculated.toStringAsFixed(1)}',
                    style: secondary.copyWith(
                      color: prefs.score(context, calculated),
                    ),
                  ),
                ),
            ],
          ),
        if (metadata.isNotEmpty)
          Text(
            metadata,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: secondary,
          ),
        if (widget.row && item.total > 0) EntryProgressBar(item),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = widget.row;
    final caption = SizedBox(
      height: LibraryCard.captionHeight(context, prefs),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          row ? 10 : 12,
          row ? 0 : 6,
          row ? 10 : 12,
          0,
        ),
        child: Row(
          spacing: 5,
          children: [
            if (row)
              ClipRRect(
                borderRadius: controlRadius,
                child: SizedBox(width: 48, height: 70, child: cover(scheme)),
              ),
            Expanded(child: details(theme)),
            if (row && prefs.ratingOnRight) heart(onCover: false),
            if (row) rating(onCover: false),
            if (row && !prefs.ratingOnRight) heart(onCover: false),
            if (row && widget.onSelected != null) editButton(onCover: false),
          ],
        ),
      ),
    );
    return Material(
      color: widget.selected
          ? Color.alphaBlend(
              scheme.primary.withValues(alpha: .09),
              scheme.surfaceContainerLow,
            )
          : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: prefs.cardStyle == LibraryCardStyle.square
            ? BorderRadius.zero
            : panelRadius,
        side: BorderSide(
          color: widget.selected
              ? scheme.primary
              : hovering
              ? Color.alphaBlend(
                  scheme.primary.withValues(alpha: .48),
                  scheme.outlineVariant,
                )
              : prefs.cardStyle == LibraryCardStyle.flat
              ? Colors.transparent
              : scheme.outlineVariant,
          width: widget.selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onSelected == null
            ? widget.onOpen
            : () => widget.onSelected!(!widget.selected),
        onHover: (value) => setState(() => hovering = value),
        child: row
            ? caption
            : Column(
                children: [
                  Expanded(child: SizedBox.expand(child: cover(scheme))),
                  caption,
                ],
              ),
      ),
    );
  }
}
