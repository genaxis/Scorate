import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'duels.dart';
import 'library.dart';
import 'preferences.dart';
import 'rankings_store.dart';
import 'tier_lists.dart';

class RankingsPage extends StatefulWidget {
  const RankingsPage(
    this.store,
    this.items,
    this.cover,
    this.prefs,
    this.onOpen, {
    super.key,
  });
  final RankingsStore store;
  final List<Entry> items;
  final Uint8List? Function(String) cover;
  final Preferences prefs;
  final ValueChanged<Entry> onOpen;

  @override
  State<RankingsPage> createState() => _RankingsPageState();
}

class _RankingsPageState extends State<RankingsPage> {
  bool duels = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: false,
              label: Text(context.tr('Тир-листы', 'Tier lists')),
            ),
            ButtonSegment(
              value: true,
              label: Text(context.tr('Дуэли', 'Duels')),
            ),
          ],
          selected: {duels},
          onSelectionChanged: (value) => setState(() => duels = value.single),
        ),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: duels
            ? Duels(widget.store, widget.items, widget.cover, widget.prefs)
            : TierLists(
                widget.store,
                widget.items,
                widget.cover,
                widget.onOpen,
              ),
      ),
    ],
  );
}
