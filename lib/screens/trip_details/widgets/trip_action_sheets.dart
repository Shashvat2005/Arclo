import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/repository/collection_repository.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:flutter/material.dart';

/// Actions offered from the Trip Details overflow menu.
enum TripAction { share, rename, collections, notes, delete }

/// Shared chrome for the sheets in this file: drag pill, title, and a
/// translucent surface matching the Trip History filter sheet.
class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: AppSpacing.buttonCardGap),
                decoration: BoxDecoration(
                  color: colors.borderStrong,
                  borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.tight,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: AppTypography.headlineMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (trailing != null) trailing!,
                  ],
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row in the overflow menu.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tint = isDestructive ? colors.error : colors.brand;

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Container(
                    width: AppSpacing.avatarMd,
                    height: AppSpacing.avatarMd,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      borderRadius: AppRadii.mdBR,
                    ),
                    child: Icon(icon, size: AppSpacing.iconSm, color: tint),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: AppTypography.labelLarge.copyWith(
                            color: isDestructive
                                ? colors.error
                                : colors.textPrimary,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Overflow menu for a trip. Returns the chosen action, or null if dismissed.
Future<TripAction?> showTripActionSheet(
  BuildContext context, {
  required bool hasNotes,
  required int collectionCount,
}) {
  return showModalBottomSheet<TripAction>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (sheetContext) => _SheetShell(
      title: 'Trip',
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ActionRow(
              icon: Icons.ios_share_rounded,
              label: 'Share or Save',
              subtitle: 'Send this trip to another app, or save it',
              onTap: () => Navigator.pop(sheetContext, TripAction.share),
            ),
            _ActionRow(
              icon: Icons.drive_file_rename_outline_rounded,
              label: 'Rename',
              onTap: () => Navigator.pop(sheetContext, TripAction.rename),
            ),
            _ActionRow(
              icon: Icons.folder_outlined,
              label: 'Add to Collection',
              subtitle: collectionCount == 0
                  ? 'Not in any collection'
                  : 'In $collectionCount '
                        '${collectionCount == 1 ? 'collection' : 'collections'}',
              onTap: () => Navigator.pop(sheetContext, TripAction.collections),
            ),
            _ActionRow(
              icon: Icons.sticky_note_2_outlined,
              label: hasNotes ? 'Edit Note' : 'Add Note',
              onTap: () => Navigator.pop(sheetContext, TripAction.notes),
            ),
            _ActionRow(
              icon: Icons.delete_outline_rounded,
              label: 'Delete Trip',
              isDestructive: true,
              onTap: () => Navigator.pop(sheetContext, TripAction.delete),
            ),
            const SizedBox(height: AppSpacing.tight),
          ],
        ),
      ),
    ),
  );
}

/// Compact rename prompt. Returns the new name, or null if cancelled.
Future<String?> showRenameTripDialog(
  BuildContext context, {
  required String currentName,
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _NameDialog(
      title: 'Rename Trip',
      label: 'Trip name',
      hint: 'e.g., Morning commute',
      initialValue: currentName,
    ),
  );
}

/// Prompt used for both creating and renaming a collection.
Future<String?> showCollectionNameDialog(
  BuildContext context, {
  String? currentName,
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _NameDialog(
      title: currentName == null ? 'New Collection' : 'Rename Collection',
      label: 'Collection name',
      hint: 'e.g., Weekend Drives',
      initialValue: currentName ?? '',
    ),
  );
}

/// Single-field prompt that refuses blank input.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.hint,
    required this.initialValue,
  });

  final String title;
  final String label;
  final String hint;
  final String initialValue;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      backgroundColor: colors.surfaceElevated,
      title: Text(
        widget.title,
        style: AppTypography.headlineSmall.copyWith(color: colors.textPrimary),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: AppTypography.bodySmall.copyWith(
            color: colors.textSecondary,
          ),
          hintText: widget.hint,
          hintStyle: AppTypography.bodyMedium.copyWith(
            color: colors.textTertiary,
          ),
          filled: true,
          fillColor: colors.surfaceHover,
          border: const OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide(color: colors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide(color: colors.brand, width: 1.5),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
          ),
        ),
        // Disabled while blank, so an empty name can never be submitted.
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            final enabled = value.text.trim().isNotEmpty;
            return FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.brand,
                foregroundColor: colors.textOnBrand,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadii.buttonBR,
                ),
              ),
              onPressed: enabled ? _submit : null,
              child: Text('Save', style: AppTypography.labelLarge),
            );
          },
        ),
      ],
    );
  }
}

/// Result of the notes editor.
class NotesEditorResult {
  const NotesEditorResult(this.notes);

  /// Null clears the note.
  final String? notes;
}

/// Multiline note editor. Returns null if cancelled.
Future<NotesEditorResult?> showNotesEditor(
  BuildContext context, {
  required String? initialNotes,
}) {
  return showModalBottomSheet<NotesEditorResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (sheetContext) => _NotesEditor(initialNotes: initialNotes),
  );
}

class _NotesEditor extends StatefulWidget {
  const _NotesEditor({required this.initialNotes});

  final String? initialNotes;

  @override
  State<_NotesEditor> createState() => _NotesEditorState();
}

class _NotesEditorState extends State<_NotesEditor> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNotes ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      // Lifts the sheet above the keyboard.
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: _SheetShell(
        title: 'Note',
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _controller,
                  autofocus: true,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: TripManagementService.maxNotesLength,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'What made this drive worth remembering?',
                    hintStyle: AppTypography.bodyMedium.copyWith(
                      color: colors.textTertiary,
                    ),
                    filled: true,
                    fillColor: colors.surfaceHover,
                    border: const OutlineInputBorder(
                      borderRadius: AppRadii.inputBR,
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: AppRadii.inputBR,
                      borderSide: BorderSide(color: colors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: AppRadii.inputBR,
                      borderSide: BorderSide(color: colors.brand, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.tight),
                Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        onPressed: () => Navigator.pop(context),
                        label: 'Cancel',
                        variant: SpringButtonVariant.secondary,
                        fullWidth: true,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.buttonCardGap),
                    Expanded(
                      child: SpringButton(
                        onPressed: () => Navigator.pop(
                          context,
                          NotesEditorResult(_controller.text),
                        ),
                        label: 'Save',
                        fullWidth: true,
                        hapticType: HapticType.lightImpact,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Multi-select collection picker. Returns the chosen ids, or null if
/// dismissed without applying.
Future<Set<int>?> showCollectionPicker(
  BuildContext context, {
  required List<Collection> collections,
  required Set<int> selectedIds,
}) {
  return showModalBottomSheet<Set<int>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (sheetContext) => _CollectionPicker(
      initialCollections: collections,
      initialSelection: selectedIds,
    ),
  );
}

class _CollectionPicker extends StatefulWidget {
  const _CollectionPicker({
    required this.initialCollections,
    required this.initialSelection,
  });

  final List<Collection> initialCollections;
  final Set<int> initialSelection;

  @override
  State<_CollectionPicker> createState() => _CollectionPickerState();
}

class _CollectionPickerState extends State<_CollectionPicker> {
  late List<Collection> _collections;
  late Set<int> _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _collections = List.of(widget.initialCollections);
    _selected = Set.of(widget.initialSelection);
  }

  Future<void> _createCollection() async {
    final name = await showCollectionNameDialog(context);
    if (name == null || !mounted) return;

    setState(() => _busy = true);

    final service = TripManagementService.instance;
    final id = await service.createCollection(name);
    final refreshed = await service.getCollections();

    if (!mounted) return;

    setState(() {
      _collections = refreshed;
      // A collection created from here is selected immediately, which is the
      // reason the user made it.
      if (id != null) _selected.add(id);
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) => _SheetShell(
        title: 'Collections',
        trailing: SpringIconButton(
          icon: const Icon(Icons.add_rounded),
          tooltip: 'New collection',
          semanticLabel: 'Create a new collection',
          hapticType: HapticType.lightImpact,
          onPressed: _busy ? null : _createCollection,
        ),
        child: Column(
          children: [
            Expanded(
              child: _collections.isEmpty
                  ? _EmptyCollections(onCreate: _createCollection)
                  : ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      itemCount: _collections.length,
                      itemBuilder: (context, index) {
                        final collection = _collections[index];
                        final id = collection.id;
                        final checked = id != null && _selected.contains(id);

                        return _CollectionRow(
                          collection: collection,
                          isSelected: checked,
                          onTap: id == null
                              ? null
                              : () {
                                  triggerHaptic(HapticType.selectionClick);
                                  setState(() {
                                    if (checked) {
                                      _selected.remove(id);
                                    } else {
                                      _selected.add(id);
                                    }
                                  });
                                },
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.tight,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      onPressed: () => Navigator.pop(context),
                      label: 'Cancel',
                      variant: SpringButtonVariant.secondary,
                      fullWidth: true,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: SpringButton(
                      onPressed: () => Navigator.pop(context, _selected),
                      label: 'Done',
                      fullWidth: true,
                      hapticType: HapticType.lightImpact,
                    ),
                  ),
                ],
              ),
            ),
            if (_busy)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: colors.surfaceHover,
              ),
          ],
        ),
      ),
    );
  }
}

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    required this.collection,
    required this.isSelected,
    required this.onTap,
  });

  final Collection collection;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final count = collection.tripCount;

    return Semantics(
      button: true,
      checked: isSelected,
      label: collection.name,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: isSelected ? colors.brand : colors.textTertiary,
                    size: AppSpacing.iconMd,
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          collection.name,
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          count == 1 ? '1 trip' : '$count trips',
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyCollections extends StatelessWidget {
  const _EmptyCollections({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_outlined,
              size: AppSpacing.iconXxl,
              color: colors.textTertiary,
            ),
            const SizedBox(height: AppSpacing.buttonCardGap),
            Text(
              'No collections yet',
              style: AppTypography.headlineSmall.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              'Group related drives, like a road trip or a set of '
              'weekend routes.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SpringButton(
              onPressed: onCreate,
              label: 'New Collection',
              leadingIcon: const Icon(Icons.add_rounded),
              hapticType: HapticType.lightImpact,
            ),
          ],
        ),
      ),
    );
  }
}

/// Destructive confirmation shared by trip and collection deletion.
Future<bool> showDeleteConfirmation(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final colors = AppColors.of(context);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      backgroundColor: colors.surfaceElevated,
      title: Text(
        title,
        style: AppTypography.headlineSmall.copyWith(color: colors.textPrimary),
      ),
      content: Text(
        message,
        style: AppTypography.bodyMedium.copyWith(color: colors.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(
            'Cancel',
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.textOnBrand,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.buttonBR,
            ),
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel, style: AppTypography.labelLarge),
        ),
      ],
    ),
  );

  return confirmed ?? false;
}

/// Exposed so callers can reuse the same name rules the repository applies.
String? normalizeCollectionName(String raw) =>
    CollectionRepository.normalizeName(raw);
