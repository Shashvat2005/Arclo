import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:flutter/material.dart';
import 'theme_option.dart';

/// Segmented Light / System / Dark picker.
///
/// Always lays out as three equal columns so the segments stay balanced and
/// keep their touch targets as text scales.
class ThemeSelector extends StatelessWidget {
  const ThemeSelector({
    super.key,
    required this.currentMode,
    required this.onChanged,
    this.compact = false,
  });

  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onChanged;

  /// Tightens padding and radii for use in a constrained slot.
  final bool compact;

  static const _options = <(ThemeMode, String, IconData)>[
    (ThemeMode.light, 'Light', Icons.light_mode_rounded),
    (ThemeMode.system, 'System', Icons.settings_brightness_rounded),
    (ThemeMode.dark, 'Dark', Icons.dark_mode_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gap = compact ? AppSpacing.xs : AppSpacing.tight;

    return Semantics(
      label: 'Theme',
      container: true,
      child: Row(
        children: [
          for (var i = 0; i < _options.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(
              child: ThemeOption(
                mode: _options[i].$1,
                label: _options[i].$2,
                icon: _options[i].$3,
                isSelected: currentMode == _options[i].$1,
                isDark: isDark,
                onTap: () => onChanged(_options[i].$1),
                compact: compact,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
