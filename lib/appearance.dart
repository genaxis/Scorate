import 'package:material_ui/material_ui.dart';

const controlRadius = BorderRadius.all(Radius.circular(8));
const controlShape = RoundedRectangleBorder(borderRadius: controlRadius);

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
        return neutral.withValues(alpha: .09);
      }
      return null;
    });

enum VisualPalette {
  classic,
  slate,
  forest;

  Color accent(bool dark) => switch (this) {
    classic => Color(dark ? 0xffff946f : 0xffa93619),
    slate => Color(dark ? 0xffa9c7ff : 0xff315f9f),
    forest => Color(dark ? 0xff98d1ac : 0xff34684b),
  };

  String label(bool ru) => switch (this) {
    classic => ru ? 'Классическая' : 'Classic',
    slate => ru ? 'Сланец' : 'Slate',
    forest => ru ? 'Лес' : 'Forest',
  };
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
  });

  final String tooltip;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;
  final T? selected;
  final String? label;
  final IconData? icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 5),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(6),
        shape: const WidgetStatePropertyAll(controlShape),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
        maximumSize: const WidgetStatePropertyAll(Size(320, 365)),
      ),
      menuChildren: [
        for (final (value, text) in options)
          MenuItemButton(
            style: theme.textButtonTheme.style?.copyWith(
              minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
              backgroundColor: value == selected
                  ? WidgetStatePropertyAll(
                      scheme.primary.withValues(alpha: .12),
                    )
                  : null,
            ),
            leadingIcon: selected == null
                ? null
                : Icon(value == selected ? Icons.check : null, size: 16),
            onPressed: () => onSelected(value),
            child: Text(text),
          ),
      ],
      builder: (context, controller, _) {
        void toggle() =>
            controller.isOpen ? controller.close() : controller.open();
        final highlighted = active || controller.isOpen;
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
            onPressed: toggle,
            style: style,
            icon: Icon(icon ?? Icons.more_horiz),
          );
        }
        return TextButton(
          onPressed: toggle,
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
              Text(label!),
              Icon(
                controller.isOpen ? Icons.expand_less : Icons.expand_more,
                size: 17,
              ),
            ],
          ),
        );
      },
    );
  }
}

class ScorateScrollBehavior extends MaterialScrollBehavior {
  const ScorateScrollBehavior();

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
      scrollbarOrientation: vertical
          ? rtl
                ? ScrollbarOrientation.left
                : ScrollbarOrientation.right
          : ScrollbarOrientation.bottom,
      thickness: 5,
      crossAxisMargin: 3,
      mainAxisMargin: 2,
      radius: const Radius.circular(2),
      thumbColor: Theme.of(
        context,
      ).colorScheme.onSurfaceVariant.withValues(alpha: .55),
      child: Padding(
        padding: vertical
            ? EdgeInsetsDirectional.only(end: 12)
            : const EdgeInsets.only(bottom: 12),
        child: child,
      ),
    );
  }
}
