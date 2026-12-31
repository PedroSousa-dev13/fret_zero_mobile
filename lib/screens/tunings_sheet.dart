import 'package:flutter/material.dart';

import '../models/tuning.dart';
import '../state/tuner_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sheet_controls.dart';
import '../widgets/tuning_card.dart';
import 'tuning_editor_screen.dart';

Future<void> showTuningsSheet(
  BuildContext context,
  TunerController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TuningsSheet(controller: controller),
  );
}

class TuningsSheet extends StatefulWidget {
  const TuningsSheet({super.key, required this.controller});
  final TunerController controller;

  @override
  State<TuningsSheet> createState() => _TuningsSheetState();
}

class _TuningsSheetState extends State<TuningsSheet> {
  static const _filters = ['Todas', '6', '7', '8', '9', 'Baixo', 'Minhas'];
  String _filter = 'Todas';

  TunerController get _controller => widget.controller;

  bool _matches(Tuning tuning) => switch (_filter) {
    'Todas' => true,
    'Baixo' => tuning.isBass,
    'Minhas' => tuning.isCustom,
    _ => !tuning.isBass && tuning.stringCount == int.tryParse(_filter),
  };

  List<Tuning> _visibleTunings() {
    // Preserve catalogue order within both groups when favourites change.
    final matching = _controller.tunings.where(_matches);
    return [
      ...matching.where((t) => t.isFavorite),
      ...matching.where((t) => !t.isFavorite),
    ];
  }

  Future<void> _create() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TuningEditorScreen(controller: _controller),
      ),
    );
    if (saved == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(Tuning tuning) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.panel,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.surfaceBorder),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        scrollable: true,
        title: const Text(
          'Apagar afinação?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        content: Text(
          'A afinação «${tuning.name}» será apagada deste dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) _controller.deleteTuning(tuning.id);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.6,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) => Column(
        children: [
          const SheetHeader('Afinações'),
          Expanded(
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                final visible = _visibleTunings();
                return CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: Wrap(
                          spacing: 5,
                          runSpacing: 6,
                          children: [
                            for (final label in _filters)
                              _FilterTab(
                                label: label,
                                selected: _filter == label,
                                onTap: () => setState(() => _filter = label),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (visible.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Ainda não criaste nenhuma afinação.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        sliver: SliverList.separated(
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final tuning = visible[index];
                            return TuningCard(
                              key: ValueKey(tuning.id),
                              tuning: tuning,
                              notation: _controller.settings.notation,
                              isActive:
                                  tuning.id == _controller.activeTuning.id,
                              onTap: () {
                                _controller.selectTuning(tuning.id);
                                Navigator.pop(context);
                              },
                              onToggleFavorite: () =>
                                  _controller.toggleFavorite(tuning.id),
                              onDelete: tuning.isCustom
                                  ? () => _delete(tuning)
                                  : null,
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const Divider(),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.add, size: 19),
                label: const Text('Criar afinação'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final numeric = int.tryParse(label) != null;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.active : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: selected ? AppColors.active : AppColors.surfaceBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 36),
            padding: EdgeInsets.symmetric(
              horizontal: numeric ? 7 : 10,
              vertical: 8,
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              semanticsLabel: numeric ? 'Guitarra de $label cordas' : label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? AppColors.onActive : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
