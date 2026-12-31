import 'package:flutter/material.dart';

import '../models/music_theory.dart';
import '../models/tuning.dart';
import '../theme/app_theme.dart';

class TuningCard extends StatelessWidget {
  const TuningCard({
    super.key,
    required this.tuning,
    required this.notation,
    required this.isActive,
    required this.onTap,
    required this.onToggleFavorite,
    this.onDelete,
  });

  final Tuning tuning;
  final Notation notation;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(
          color: isActive ? AppColors.textPrimary : AppColors.surfaceBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  selected: isActive,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          if (isActive)
                            const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: AppColors.textPrimary,
                            ),
                          Text(
                            tuning.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (tuning.isCustom)
                            const Text(
                              'MINHA',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        children: [
                          for (final midi in tuning.stringMidis)
                            Text(
                              MusicTheory.nameForMidi(midi, notation),
                              style: AppTypography.mono(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: tuning.isFavorite
                    ? 'Remover dos favoritos'
                    : 'Adicionar aos favoritos',
                icon: Icon(
                  tuning.isFavorite ? Icons.star : Icons.star_border,
                  color: tuning.isFavorite
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
                iconSize: 21,
                onPressed: onToggleFavorite,
              ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Apagar afinação',
                  icon: const Icon(Icons.delete_outline),
                  iconSize: 21,
                  onPressed: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
