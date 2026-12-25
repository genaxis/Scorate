import 'package:material_ui/material_ui.dart';

const controlRadius = BorderRadius.all(Radius.circular(5));
const controlShape = RoundedRectangleBorder(borderRadius: controlRadius);

Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

WidgetStateProperty<Color?> enabledColour(Color colour) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled) ? null : colour,
    );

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
