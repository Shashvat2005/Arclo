import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

typedef VehicleMarkerColorChoice = ({Color? color});

class VehicleMarkerColorDialog extends StatefulWidget {
  const VehicleMarkerColorDialog({super.key, required this.initialColor});

  final Color? initialColor;

  @override
  State<VehicleMarkerColorDialog> createState() =>
      _VehicleMarkerColorDialogState();
}

class _VehicleMarkerColorDialogState extends State<VehicleMarkerColorDialog> {
  static const _swatches = {
    'Blue': Color(0xFF2563EB),
    'Sky': Color(0xFF38BDF8),
    'Mint': Color(0xFF34D399),
    'Amber': Color(0xFFFBBF24),
    'Coral': Color(0xFFF87171),
    'White': Colors.white,
  };

  final _formKey = GlobalKey<FormState>();
  late final _hex = TextEditingController(
    text: widget.initialColor == null ? '' : _format(widget.initialColor!),
  );

  String _format(Color color) => (color.toARGB32() & 0xffffff)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  Color? get _color {
    final value = _hex.text;
    if (value.length != 6) return null;
    final rgb = int.tryParse(value, radix: 16);
    return rgb == null ? null : Color(0xff000000 | rgb);
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final selected = _color;

    Widget swatch(Color color) => DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: colors.borderStrong),
      ),
      child: const SizedBox.square(dimension: 18),
    );

    return AlertDialog(
      title: const Text('Vehicle Marker Color'),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final entry in _swatches.entries)
                  ChoiceChip(
                    avatar: swatch(entry.value),
                    label: Text(entry.key),
                    selected: selected == entry.value,
                    onSelected: (_) =>
                        setState(() => _hex.text = _format(entry.value)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _hex,
              decoration: InputDecoration(
                labelText: 'Hex color',
                prefixText: '#',
                hintText: '2563EB',
                suffixIcon: selected == null
                    ? null
                    : Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: swatch(selected),
                      ),
              ),
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Fa-f]')),
                LengthLimitingTextInputFormatter(6),
              ],
              onChanged: (_) => setState(() {}),
              validator: (_) => _color == null ? 'Enter six hex digits.' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop<VehicleMarkerColorChoice>(context, (color: null)),
          child: const Text('Automatic'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop<VehicleMarkerColorChoice>(context, (color: _color));
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
