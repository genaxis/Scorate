import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'preferences.dart';
import 'appearance.dart';

class LibraryCard extends StatefulWidget {
  const LibraryCard({
    super.key,
    required this.item,
    required this.image,
    required this.prefs,
    required this.row,
    required this.onOpen,
    required this.onEdit,
    required this.onToggleFavorite,
    this.selected = false,
    this.onSelected,
    this.onProgress,
  });

  static const captionHeight = 104.0;
  final Entry item;
  final Uint8List? image;
  final Preferences prefs;
  final bool row;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final VoidCallback onOpen, onEdit, onToggleFavorite;
  final VoidCallback? onProgress;

  @override
  State<LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<LibraryCard> {
  bool hovering = false;
  bool focused = false;
  bool get canQuickEdit =>
      widget.onSelected != null &&
      (hovering ||
          (focused &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional));

  Entry get item => widget.item;
  Preferences get prefs => widget.prefs;

  Widget editButton({required bool onCover}) => IconButton(
    tooltip: context.tr('Редактировать запись', 'Edit entry'),
    icon: const Icon(Icons.edit_outlined),
    onPressed: widget.onEdit,
    style: ButtonStyle(
      backgroundColor: onCover
          ? const WidgetStatePropertyAll(Color(0xe0212325))
          : null,
      foregroundColor: enabledColour(onCover ? Colors.white : context.muted),
      minimumSize: const WidgetStatePropertyAll(Size.square(34)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );

  Widget selectionBox() => Tooltip(
    message: widget.selected
        ? context.tr('Снять выделение', 'Deselect entry')
        : context.tr('Выделить запись', 'Select entry'),
    child: Material(
      color: const Color(0xe0212325),
      borderRadius: controlRadius,
      child: SizedBox.square(
        dimension: 32,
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

  Widget progressButton({required bool onCover}) => IconButton(
    tooltip: context.tr('Обновить прогресс', 'Update progress'),
    icon: const Icon(Icons.timelapse_outlined),
    onPressed: widget.onProgress,
    style: ButtonStyle(
      backgroundColor: onCover
          ? const WidgetStatePropertyAll(Color(0xe0212325))
          : null,
      foregroundColor: enabledColour(onCover ? Colors.white : context.muted),
      minimumSize: const WidgetStatePropertyAll(Size.square(34)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
      style: ButtonStyle(
        backgroundColor: onCover
            ? const WidgetStatePropertyAll(Color(0xe0212325))
            : null,
        foregroundColor: enabledColour(
          selected
              ? const Color(0xffef454d)
              : onCover
              ? Colors.white
              : context.muted,
        ),
        minimumSize: const WidgetStatePropertyAll(Size.square(34)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Widget rating(double score, {required bool onCover}) {
    final color = prefs.score(context, score, onCover: onCover);
    final darkBadge = color.computeLuminance() > .17;
    return Tooltip(
      message: context.tr('Личная оценка', 'Personal rating'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: onCover
              ? darkBadge
                    ? const Color(0xf2212325)
                    : const Color(0xfff8f6f0)
              : color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(
            score.toStringAsFixed(1),
            style: TextStyle(
              color: color,
              fontSize: 15,
              height: 1.15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget cover(ColorScheme scheme) {
    final image = widget.image;
    final score = item.score;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          switch (item.category) {
            1 || 3 || 6 => Icons.tv_outlined,
            7 => Icons.sports_esports_outlined,
            8 => Icons.apps,
            9 || 10 || 11 || 12 || 13 => Icons.auto_stories_outlined,
            15 => Icons.album_outlined,
            _ => Icons.movie_outlined,
          },
          size: widget.row ? 24 : 48,
          color: scheme.onSurfaceVariant,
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
              cacheWidth: widget.row ? 180 : 700,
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
          if (score != null)
            Positioned(
              top: 8,
              left: prefs.ratingOnRight ? null : 8,
              right: prefs.ratingOnRight ? 8 : null,
              child: rating(score, onCover: true),
            ),
          Positioned(
            top: 8,
            left: prefs.ratingOnRight ? 8 : null,
            right: prefs.ratingOnRight ? null : 8,
            child: heart(onCover: true),
          ),
          if (widget.onSelected != null)
            Positioned(bottom: 8, left: 8, child: selectionBox()),
          if (canQuickEdit)
            Positioned(bottom: 8, right: 8, child: editButton(onCover: true)),
          if (widget.onProgress != null)
            Positioned(
              bottom: 8,
              right: 8,
              child: progressButton(onCover: true),
            ),
          if (item.total > 0)
            Positioned(left: 0, right: 0, bottom: 0, child: progressBar()),
        ],
      ),
    );
  }

  Widget progressBar() => LinearProgressIndicator(
    value: (item.progress / item.total).clamp(0, 1),
    color: context.accent,
    backgroundColor: const Color(0x9e191b1d),
    minHeight: 3,
  );

  Color statusColor(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return switch (item.status) {
      1 || 5 => scheme.primary,
      2 => Color(dark ? 0xff79d6a5 : 0xff236749),
      3 => Color(dark ? 0xffe6bd77 : 0xff805719),
      4 => scheme.error,
      _ => scheme.onSurfaceVariant,
    };
  }

  Widget details(ThemeData theme) {
    final scheme = theme.colorScheme;
    final calculated = item.calculated;
    final metadata = [
      if (prefs.showYear && item.year.isNotEmpty) item.year,
      if (item.season > 0) '${context.tr('Сезон', 'Season')} ${item.season}',
      if (item.total > 0 || item.progress > 0)
        item.total > 0 ? '${item.progress}/${item.total}' : '${item.progress}',
    ];
    final tags = item.tags.isNotEmpty ? item.tags : item.genres;
    final secondary = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: widget.row ? 16 : 17,
            height: 1.12,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (metadata.isNotEmpty)
          Text(
            metadata.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: secondary,
          ),
        if (prefs.showStatus || calculated != null)
          Row(
            spacing: 6,
            children: [
              if (prefs.showStatus)
                Expanded(
                  child: Text(
                    context.states[item.status],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: secondary.copyWith(color: statusColor(scheme)),
                  ),
                ),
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
        if (tags.isNotEmpty)
          Text(
            tags,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: secondary,
          ),
        if (widget.row && item.total > 0) progressBar(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = widget.row;
    final score = item.score;
    final caption = SizedBox(
      height: LibraryCard.captionHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          spacing: 5,
          children: [
            if (row)
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(width: 48, height: 70, child: cover(scheme)),
              ),
            Expanded(child: details(theme)),
            if (row && widget.onProgress != null)
              progressButton(onCover: false),
            if (row && prefs.ratingOnRight) heart(onCover: false),
            if (row && score != null) rating(score, onCover: false),
            if (row && !prefs.ratingOnRight) heart(onCover: false),
            if (row && widget.onSelected != null)
              SizedBox(
                width: 34,
                child: canQuickEdit ? editButton(onCover: false) : null,
              ),
          ],
        ),
      ),
    );
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(
          color: widget.selected
              ? scheme.primary
              : hovering
              ? Color.alphaBlend(
                  scheme.onSurface.withValues(alpha: .1),
                  scheme.outlineVariant,
                )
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
        onFocusChange: (value) => setState(() => focused = value),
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
