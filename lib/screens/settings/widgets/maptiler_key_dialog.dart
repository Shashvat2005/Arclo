import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:flutter/material.dart';

/// Asks for a MapTiler key and stores it.
///
/// Shared by Settings and the first-launch offer so there is one field that
/// handles a secret, rather than two that each have to remember to obscure it.
/// Returns true when a key was saved, false when it was cleared, and null when
/// the user backed out.
Future<bool?> showMapTilerKeyDialog(
  BuildContext context,
  MapSettingsService settings,
) async {
  final entered = await showDialog<String>(
    context: context,
    builder: (_) => MapTilerKeyDialog(
      hasExistingValue: settings.hasStoredMapTilerKey,
      hasBuildTimeKey: settings.hasBuildTimeKey,
    ),
  );

  if (entered == null) return null;

  await settings.setMapTilerKey(entered);
  return entered.trim().isNotEmpty;
}

/// Collects a secret without showing it back.
///
/// Starts empty even when a key is already stored: reading a stored key back
/// into a field would put it on screen and in the widget tree for no benefit,
/// when the only two useful actions are replacing it and clearing it. Nothing
/// here ever prints the value.
class MapTilerKeyDialog extends StatefulWidget {
  const MapTilerKeyDialog({
    super.key,
    required this.hasExistingValue,
    required this.hasBuildTimeKey,
  });

  final bool hasExistingValue;
  final bool hasBuildTimeKey;

  @override
  State<MapTilerKeyDialog> createState() => _MapTilerKeyDialogState();
}

class _MapTilerKeyDialogState extends State<MapTilerKeyDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _obscured = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _message {
    if (widget.hasBuildTimeKey) {
      return 'This build already carries a key. A key entered here replaces '
          'it on this device.';
    }

    return 'Paste the key from your MapTiler account. Restrict it to this '
        'app’s bundle identifier in the MapTiler dashboard — a key shipped '
        'in a mobile app is readable by anyone who has the app.';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      title: Text('MapTiler API Key', style: AppTypography.headlineSmall),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _message,
            style: AppTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _controller,
            obscureText: _obscured,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: widget.hasExistingValue ? 'New key' : 'API key',
              border: const OutlineInputBorder(borderRadius: AppRadii.inputBR),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: AppSpacing.iconSm,
                ),
                tooltip: _obscured ? 'Show key' : 'Hide key',
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (widget.hasExistingValue)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(
              'Clear',
              style: AppTypography.labelLarge.copyWith(color: colors.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: AppTypography.labelLarge),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.buttonBR,
            ),
          ),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text('Save', style: AppTypography.labelLarge),
        ),
      ],
    );
  }
}
