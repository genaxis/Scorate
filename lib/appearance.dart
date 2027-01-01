import 'package:material_ui/material_ui.dart';

const controlRadius = BorderRadius.all(Radius.circular(8));
const controlShape = RoundedRectangleBorder(borderRadius: controlRadius);
const panelRadius = BorderRadius.all(Radius.circular(14));

Color statusColor(ColorScheme scheme, int status) {
  final dark = scheme.brightness == Brightness.dark;
  return switch (status) {
    1 || 5 => scheme.primary,
    2 => Color(dark ? 0xff79d6a5 : 0xff236749),
    3 => Color(dark ? 0xffe6bd77 : 0xff805719),
    4 => scheme.error,
    _ => scheme.onSurfaceVariant,
  };
}

class RowCard extends StatelessWidget {
  const RowCard({super.key, required this.child, this.highlight = false});
  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: panelRadius,
        side: BorderSide(
          color: highlight
              ? scheme.primary.withValues(alpha: .55)
              : scheme.outlineVariant,
        ),
      ),
      child: child,
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.highlight = false,
    this.title,
    this.icon,
  });
  final Widget child;
  final bool highlight;
  final String? title;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        gradient: highlight
            ? LinearGradient(
                colors: [
                  Color.alphaBlend(
                    scheme.primary.withValues(alpha: .09),
                    scheme.surfaceContainerLow,
                  ),
                  scheme.surfaceContainerLow,
                ],
              )
            : null,
        borderRadius: panelRadius,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: title == null
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Row(
                    spacing: 9,
                    children: [
                      if (icon != null)
                        Icon(icon, size: 22, color: scheme.primary),
                      Expanded(
                        child: Text(
                          title!,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  child,
                ],
              ),
      ),
    );
  }
}

IconData categoryIcon(int category) => switch (category) {
  1 || 3 || 6 => Icons.tv_outlined,
  7 => Icons.sports_esports_outlined,
  8 => Icons.apps,
  9 || 10 || 11 || 12 || 13 => Icons.auto_stories_outlined,
  15 => Icons.album_outlined,
  _ => Icons.movie_outlined,
};

Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

WidgetStateProperty<Color?> enabledColour(Color colour) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled) ? null : colour,
    );

WidgetStateProperty<Color?> controlOverlay(Color accent, Color neutral) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return null;
      if (states.contains(WidgetState.pressed)) {
        return accent.withValues(alpha: .19);
      }
      if (states.contains(WidgetState.focused)) {
        return accent.withValues(alpha: .15);
      }
      if (states.contains(WidgetState.hovered)) {
        return neutral.withValues(alpha: .065);
      }
      return null;
    });

enum VisualPalette {
  classic,
  slate,
  forest,
  lavender,
  amber,
  lagoon;

  Color accent(bool dark) => switch (this) {
    classic => Color(dark ? 0xffff946f : 0xffa93619),
    slate => Color(dark ? 0xffa9c7ff : 0xff315f9f),
    forest => Color(dark ? 0xff98d1ac : 0xff34684b),
    lavender => Color(dark ? 0xffcbb1ff : 0xff674199),
    amber => Color(dark ? 0xffffc569 : 0xff804b03),
    lagoon => Color(dark ? 0xff72dbda : 0xff006565),
  };

  String label(bool ru) => switch (this) {
    classic => ru ? 'Классическая' : 'Classic',
    slate => ru ? 'Сланец' : 'Slate',
    forest => ru ? 'Лес' : 'Forest',
    lavender => ru ? 'Лаванда' : 'Lavender',
    amber => ru ? 'Янтарь' : 'Amber',
    lagoon => ru ? 'Лагуна' : 'Lagoon',
  };
}

enum InterfaceDensity {
  compact,
  normal,
  spacious;

  VisualDensity? get visual => switch (this) {
    compact => const VisualDensity(horizontal: -3, vertical: -3),
    normal => null,
    spacious => VisualDensity.standard,
  };
}

enum LibraryCardStyle { rounded, square, flat }

class AppTextScaler extends TextScaler {
  const AppTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(14) / 14;
  @override
  bool operator ==(Object other) =>
      other is AppTextScaler &&
      other.system == system &&
      other.factor == factor;
  @override
  int get hashCode => Object.hash(system, factor);
}

class ScoratePageTransitions extends PageTransitionsBuilder {
  const ScoratePageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 190);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curve = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: curve.drive(
          Tween(begin: const Offset(.015, 0), end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}

class ControlMenu<T> extends StatelessWidget {
  const ControlMenu({
    super.key,
    required this.tooltip,
    required this.options,
    required this.onSelected,
    this.selected,
    this.label,
    this.icon,
    this.active = false,
    this.fieldWidth,
    this.enabled = true,
    this.menuWidth,
    this.showCaption = true,
  });

  final String tooltip;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;
  final T? selected;
  final String? label;
  final IconData? icon;
  final bool active;
  final double? fieldWidth;
  final bool enabled;
  final double? menuWidth;
  final bool showCaption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 5),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(2),
        shadowColor: WidgetStatePropertyAll(
          Colors.black.withValues(alpha: .20),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: panelRadius),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        maximumSize: const WidgetStatePropertyAll(Size(340, 365)),
      ),
      menuChildren: [
        for (final (value, text) in options)
          MenuItemButton(
            trailingIcon: value == selected
                ? Icon(Icons.check_rounded, size: 16, color: scheme.primary)
                : null,
            style: theme.textButtonTheme.style?.copyWith(
              minimumSize: WidgetStatePropertyAll(
                Size(
                  menuWidth ??
                      (fieldWidth == null
                          ? 172
                          : (fieldWidth! - 12).clamp(0, 308)),
                  36,
                ),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: value == selected
                  ? WidgetStatePropertyAll(
                      scheme.primary.withValues(alpha: .12),
                    )
                  : null,
            ),
            onPressed: () => onSelected(value),
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: value == selected ? scheme.primary : scheme.onSurface,
                fontWeight: value == selected
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ),
      ],
      builder: (context, controller, _) {
        void toggle() =>
            controller.isOpen ? controller.close() : controller.open();
        final highlighted = active || controller.isOpen;
        if (fieldWidth != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              if (showCaption)
                Text(
                  tooltip,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              OutlinedButton(
                onPressed: enabled ? toggle : null,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: scheme.surfaceContainer,
                  foregroundColor: highlighted
                      ? scheme.primary
                      : scheme.onSurface,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: showCaption ? 0 : 6,
                        ),
                        child: Text(
                          label ??
                              options
                                  .where((e) => e.$1 == selected)
                                  .firstOrNull
                                  ?.$2 ??
                              '…',
                          maxLines: showCaption ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      controller.isOpen ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        final style = ButtonStyle(
          backgroundColor: highlighted
              ? WidgetStatePropertyAll(scheme.primary.withValues(alpha: .12))
              : null,
          foregroundColor: enabledColour(
            highlighted ? scheme.primary : scheme.onSurfaceVariant,
          ),
        );
        if (label == null) {
          return IconButton(
            tooltip: tooltip,
            onPressed: enabled ? toggle : null,
            style: style,
            icon: Icon(icon ?? Icons.more_horiz),
          );
        }
        return Tooltip(
          message: tooltip,
          child: TextButton(
            onPressed: enabled ? toggle : null,
            style: style.copyWith(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10),
              ),
              minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                if (icon != null) Icon(icon, size: 17),
                Flexible(
                  child: Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  controller.isOpen ? Icons.expand_less : Icons.expand_more,
                  size: 17,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScrollEdges extends StatefulWidget {
  const _ScrollEdges(this.child);
  final Widget child;
  @override
  State<_ScrollEdges> createState() => _ScrollEdgesState();
}

class _ScrollEdgesState extends State<_ScrollEdges> {
  bool top = false, bottom = false;
  bool update(int depth, ScrollMetrics metrics) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final reversed = metrics.axisDirection == AxisDirection.up;
    final before = metrics.extentBefore > 1;
    final after = metrics.extentAfter > 1;
    final nextTop = reversed ? after : before,
        nextBottom = reversed ? before : after;
    if (top != nextTop || bottom != nextBottom) {
      setState(() {
        top = nextTop;
        bottom = nextBottom;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => update(n.depth, n.metrics),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) => update(n.depth, n.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) {
              final edge = (18 / rect.height).clamp(0.0, .15);
              return LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  top ? Colors.transparent : Colors.white,
                  Colors.white,
                  Colors.white,
                  bottom ? Colors.transparent : Colors.white,
                ],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(rect);
            },
            child: widget.child,
          ),
        ),
      );
}

class ScorateScrollBehavior extends MaterialScrollBehavior {
  const ScorateScrollBehavior({this.showHorizontalThumb = false});
  final bool showHorizontalThumb;
  static const gutter = 12.0;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final platform = getPlatform(context);
    if (platform != TargetPlatform.windows &&
        platform != TargetPlatform.linux &&
        platform != TargetPlatform.macOS) {
      return child;
    }

    final vertical = axisDirectionToAxis(details.direction) == Axis.vertical;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return RawScrollbar(
      controller: details.controller,
      thumbVisibility: !vertical && showHorizontalThumb,
      scrollbarOrientation: vertical
          ? rtl
                ? ScrollbarOrientation.left
                : ScrollbarOrientation.right
          : ScrollbarOrientation.bottom,
      thickness: 5,
      crossAxisMargin: 3,
      mainAxisMargin: 6,
      radius: const Radius.circular(5),
      thumbColor: Theme.of(
        context,
      ).colorScheme.onSurfaceVariant.withValues(alpha: .55),
      child: Padding(
        padding: vertical
            ? EdgeInsetsDirectional.only(end: gutter)
            : const EdgeInsets.only(bottom: gutter),
        child: ClipRRect(
          borderRadius: controlRadius,
          child: vertical ? _ScrollEdges(child) : child,
        ),
      ),
    );
  }
}
