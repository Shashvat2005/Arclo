import 'package:flutter/material.dart';
import 'theme_option.dart';

class ThemeSelector extends StatelessWidget {
  const ThemeSelector({
    super.key,
    required this.currentMode,
    required this.onChanged,
    this.compact = false,
  });

  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (compact) {
      return SizedBox(
        width: 200,
        child: Row(
          children: [
            _buildOption(
              ThemeMode.light,
              'Light',
              Icons.light_mode_rounded,
              isDark,
            ),
            const SizedBox(width: 4),
            _buildOption(
              ThemeMode.system,
              'System',
              Icons.settings_brightness_rounded,
              isDark,
            ),
            const SizedBox(width: 4),
            _buildOption(
              ThemeMode.dark,
              'Dark',
              Icons.dark_mode_rounded,
              isDark,
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: _buildOption(
            ThemeMode.light,
            'Light',
            Icons.light_mode_rounded,
            isDark,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildOption(
            ThemeMode.system,
            'System',
            Icons.settings_brightness_rounded,
            isDark,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildOption(
            ThemeMode.dark,
            'Dark',
            Icons.dark_mode_rounded,
            isDark,
          ),
        ),
      ],
    );
  }

  Widget _buildOption(
    ThemeMode mode,
    String label,
    IconData icon,
    bool isDark,
  ) {
    return ThemeOption(
      mode: mode,
      label: label,
      icon: icon,
      isSelected: currentMode == mode,
      isDark: isDark,
      onTap: () => onChanged(mode),
      compact: compact,
    );
  }
}
