part of 'catalog.dart';

class _CatalogCard extends StatefulWidget {
  const _CatalogCard({
    super.key,
    required this.hit,
    required this.cache,
    required this.localOnly,
    required this.existing,
    required this.cover,
    required this.onOpen,
    required this.onEdit,
    required this.onPlan,
    required this.onSaveCover,
  });
  final Uint8List? cover;
  final Hit hit;
  final CatalogCache cache;
  final bool localOnly;
  final Entry? existing;
  final VoidCallback onOpen, onEdit;
  final Future<void> Function() onPlan;
  final Future<void> Function(Entry, Hit) onSaveCover;
  @override
  State<_CatalogCard> createState() => _CatalogCardState();
}

class _CatalogCardState extends State<_CatalogCard> {
  bool saving = false, expanded = false, loading = false;
  bool detailFailed = false;
  bool highlighted = false;
  late Hit? details = widget.cache.detailsFor(widget.hit);

  Future<void> toggle() async {
    setState(() => expanded = !expanded);
    if (!expanded || loading || details != null) return;
    await loadDetails();
  }

  Future<void> loadDetails() async {
    final h = widget.hit;
    if (h.description.isNotEmpty || widget.existing != null) return;
    setState(() {
      loading = true;
      detailFailed = false;
    });
    try {
      final data = await enrich(
        h,
        Localizations.localeOf(context).languageCode,
        strict: true,
      );
      widget.cache.rememberDetails(h, data);
      if (mounted) details = data;
    } catch (_) {
      if (mounted) setState(() => detailFailed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save(Future<void> Function() action) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final theme = Theme.of(context);
    final entry = widget.existing;
    final h = widget.hit;
    final data = details ?? h;
    final year = data.year.isNotEmpty ? data.year : entry?.year ?? '';
    final genres = [
      data.genres,
      h.genres,
      entry?.genres ?? '',
      widget.cache._extraGenres[h] ?? '',
    ].where((s) => s.isNotEmpty).firstOrNull;
    Widget genreLine(String text) => Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(color: context.accent),
    );
    final info = Row(
      spacing: 14,
      children: [
        ClipRRect(
          borderRadius: controlRadius,
          child: SizedBox(
            width: 80,
            height: h.category == 15 ? 80 : 116,
            child: _Poster(
              h.poster.isEmpty ? data : h,
              onRecovered: entry != null && widget.cover == null
                  ? () => setState(() {})
                  : null,
              cache: widget.cache,
              localOnly: widget.localOnly,
              local: widget.cover,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Tooltip(
                message: h.title,
                child: Text(
                  h.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 18,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                [
                  if (year.isNotEmpty) year,
                  context.types[h.category],
                ].join(' · '),
                style: TextStyle(color: context.muted),
              ),
              if (genres != null)
                genreLine(genres)
              else if (!widget.localOnly &&
                  h.id.isNotEmpty &&
                  (h.source == 'Cinemeta' || h.source == 'Deezer'))
                FutureBuilder<String>(
                  future: widget.cache.previewGenres(
                    h,
                    Localizations.localeOf(context).languageCode,
                  ),
                  builder: (_, snapshot) => snapshot.data?.isNotEmpty == true
                      ? genreLine(snapshot.data!)
                      : const SizedBox.shrink(),
                ),
              if (entry != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      t('В библиотеке', 'In library'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.muted,
                      ),
                    ),
                    StatusBadge(entry.status),
                  ],
                )
              else if (h.detail.isNotEmpty)
                Text(
                  h.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final controls = Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (entry != null)
          FilledButton.tonalIcon(
            onPressed: widget.onOpen,
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(t('Открыть', 'Open')),
          )
        else
          FilledButton.icon(
            onPressed: saving ? null : () => save(widget.onPlan),
            icon: saving
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add, size: 18),
            label: Text(
              saving ? t('Добавляю…', 'Adding…') : t('В планы', 'Plan'),
            ),
          ),
        if (entry != null &&
            widget.cover == null &&
            (h.poster.isNotEmpty ||
                data.poster.isNotEmpty ||
                widget.cache._replacement[h] != null))
          IconButton(
            tooltip: t(
              'Сохранить обложку в библиотеке',
              'Save cover to library',
            ),
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
            onPressed: saving
                ? null
                : () => save(() => widget.onSaveCover(entry, data)),
          ),
        IconButton(
          tooltip: entry == null
              ? t('Открыть редактор', 'Open editor')
              : t('Редактировать запись', 'Edit entry'),
          icon: const Icon(Icons.edit_outlined, size: 20),
          onPressed: saving ? null : widget.onEdit,
        ),
        IconButton(
          tooltip: expanded
              ? t('Скрыть подробности', 'Hide details')
              : t('Подробности', 'Details'),
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          onPressed: toggle,
        ),
      ],
    );
    final description = entry?.description ?? data.description;
    final extra = join([
      entry?.genres ?? data.genres,
      entry?.credits ?? data.detail,
    ]);
    return RowCard(
      highlight: highlighted,
      child: InkWell(
        borderRadius: panelRadius,
        onHover: (value) => setState(() => highlighted = value),
        onTap: saving ? null : widget.onOpen,
        hoverColor: context.accent.withValues(alpha: .035),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              LayoutBuilder(
                builder: (_, size) {
                  if (size.maxWidth < 620) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [info, controls],
                    );
                  }
                  return Row(
                    spacing: 12,
                    children: [
                      Expanded(child: info),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: size.maxWidth * .48,
                        ),
                        child: controls,
                      ),
                    ],
                  );
                },
              ),
              if (expanded) ...[
                const Divider(height: 1),
                if (loading)
                  const LinearProgressIndicator()
                else if (detailFailed && entry == null)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        t(
                          'Не удалось загрузить подробности.',
                          'Could not load details.',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: loadDetails,
                        icon: const Icon(Icons.refresh),
                        label: Text(t('Повторить', 'Retry')),
                      ),
                    ],
                  )
                else ...[
                  if (extra.isNotEmpty)
                    Text(extra, style: TextStyle(color: context.muted)),
                  if (description.isNotEmpty) Text(description),
                  if (extra.isEmpty && description.isEmpty)
                    Text(
                      t(
                        'Нет дополнительных сведений',
                        'No more details available',
                      ),
                    ),
                  if (data.storedSource.isNotEmpty)
                    Text(
                      data.storedSource,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.muted,
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
