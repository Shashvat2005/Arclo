import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Picks a file, describes it, and imports it only if the user agrees.
///
/// Two steps on purpose. Copying two gigabytes and *then* discovering the
/// archive holds vector tiles is a minute of the user's time and a wasted
/// gigabyte; inspecting first costs a header read.
Future<OfflineMap?> showImportMapSheet(
  BuildContext context, {
  OfflineMapService? service,
  Future<String?> Function()? pickFile,
}) async {
  final maps = service ?? OfflineMapService.instance;
  final path = await (pickFile ?? _pickWithPlatformPicker)();

  if (path == null || !context.mounted) return null;

  return showModalBottomSheet<OfflineMap>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => ImportMapSheet(service: maps, path: path),
  );
}

/// The system document picker.
///
/// Deliberately unfiltered by type: `FileType.custom` on iOS maps extensions
/// to UTIs, and neither `.mbtiles` nor `.pmtiles` has a registered one, so
/// filtering would grey out exactly the files this exists to open. The file's
/// contents are inspected anyway, which is a better gate than the picker's.
Future<String?> _pickWithPlatformPicker() async {
  try {
    // No bytes are requested: these files are gigabytes, and the importer
    // streams from the path rather than holding the archive in memory.
    final file = await FilePicker.pickFile(dialogTitle: 'Choose a map file');
    return file?.path;
  } catch (e) {
    debugPrint('File picker failed: $e');
    return null;
  }
}

/// Shows what a chosen file turned out to be.
class ImportMapSheet extends StatefulWidget {
  const ImportMapSheet({
    super.key,
    required this.service,
    required this.path,
    this.candidate,
  });

  final OfflineMapService service;
  final String path;

  /// A pre-computed inspection.
  ///
  /// Production leaves this null and the sheet inspects the file itself.
  /// Tests supply it, because inspection is real file I/O and a widget test's
  /// clock never advances it.
  final ImportCandidate? candidate;

  @override
  State<ImportMapSheet> createState() => _ImportMapSheetState();
}

class _ImportMapSheetState extends State<ImportMapSheet> {
  ImportCandidate? _candidate;
  Object? _failure;
  bool _importing = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();

    final given = widget.candidate;
    if (given != null) {
      _candidate = given;
      return;
    }

    _analyse();
  }

  Future<void> _analyse() async {
    try {
      final candidate = await widget.service.inspect(widget.path);
      if (!mounted) return;
      setState(() => _candidate = candidate);
    } catch (e) {
      if (!mounted) return;
      setState(() => _failure = e);
    }
  }

  Future<void> _add() async {
    final candidate = _candidate;
    if (candidate == null || !candidate.canImport) return;

    setState(() => _importing = true);

    try {
      final map = await widget.service.import(
        candidate,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
      );

      if (!mounted) return;
      Navigator.pop(context, map);
    } on OfflineMapException catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _failure = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _failure = e;
      });
    }
  }

  /// "Copying… 1.2 GB of 1.8 GB", once there is something to count.
  ///
  /// A multi-gigabyte copy takes long enough that a bare spinner reads as a
  /// hang. Derived from bytes actually written, never from a timer.
  String _copyProgress(int total) {
    if (_progress <= 0 || total <= 0) return 'Copying to this device…';

    final copied = (total * _progress).round();
    return 'Copying to this device… '
        '${OfflineMap.formatBytes(copied)} of ${OfflineMap.formatBytes(total)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    // Android's back button and back gesture pop a modal route regardless of
    // `isDismissible` and `enableDrag`, both of which only govern the barrier
    // and the drag handle. Without this, back during a multi-gigabyte copy
    // takes the sheet away while the copy keeps running, leaving the user no
    // progress, no cancel, and a partial file being written to a path they
    // can no longer see. iOS has no equivalent gesture on a modal sheet,
    // which is why the sheet needed no such guard before.
    return PopScope(
      canPop: !_importing,
      child: TranslucentSurface(
        material: TranslucentMaterial.thick,
        borderRadius: AppRadii.sheetBR,
        child: Container(
          color: colors.surfaceOverlay.withValues(alpha: 0.92),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.buttonCardGap,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.borderStrong,
                        borderRadius: BorderRadius.circular(
                          AppRadii.sheetHandle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  ..._body(colors),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body(AppColorsData colors) {
    if (_failure != null) return _failed(colors);
    final candidate = _candidate;
    if (candidate == null) return _analysing(colors);

    return _report(colors, candidate);
  }

  List<Widget> _analysing(AppColorsData colors) => [
    Semantics(
      header: true,
      child: Text(
        'Analysing map…',
        style: AppTypography.headlineMedium.copyWith(color: colors.textPrimary),
      ),
    ),
    const SizedBox(height: AppSpacing.tight),
    Text(
      'Reading the file to work out what it is. Nothing has been copied yet.',
      style: AppTypography.bodySmall.copyWith(color: colors.textTertiary),
    ),
    const SizedBox(height: AppSpacing.md),
    const LinearProgressIndicator(),
    const SizedBox(height: AppSpacing.md),
  ];

  List<Widget> _failed(AppColorsData colors) {
    final failure = _failure;
    final message = failure is OfflineMapException
        ? failure.problem.message
        : 'That file could not be imported.';

    return [
      Semantics(
        header: true,
        child: Text(
          'Import failed',
          style: AppTypography.headlineMedium.copyWith(
            color: colors.textPrimary,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.tight),
      Text(
        message,
        style: AppTypography.bodyMedium.copyWith(color: colors.textSecondary),
      ),
      const SizedBox(height: AppSpacing.lg),
      SpringButton(
        onPressed: () => Navigator.pop(context),
        label: 'Close',
        variant: SpringButtonVariant.secondary,
        fullWidth: true,
      ),
    ];
  }

  List<Widget> _report(AppColorsData colors, ImportCandidate candidate) {
    final report = candidate.report;

    return [
      Semantics(
        header: true,
        child: Text(
          candidate.suggestedName,
          style: AppTypography.headlineMedium.copyWith(
            color: colors.textPrimary,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),

      _Row(label: 'Format', value: report.format.label),
      _Row(label: 'Tiles', value: report.content.label),
      if (report.isVector) _Row(label: 'Schema', value: report.schema.label),
      _Row(label: 'Size', value: OfflineMap.formatBytes(report.sizeBytes)),
      _Row(label: 'Type', value: report.kind.label),
      if (report.hasCoverage)
        _Row(label: 'Coverage', value: report.bounds!.describe()),
      if (report.minZoom != null && report.maxZoom != null)
        _Row(label: 'Zoom', value: '${report.minZoom}–${report.maxZoom}'),
      if (report.tileFormat != null)
        _Row(label: 'Encoding', value: report.tileFormat!.toUpperCase()),

      const SizedBox(height: AppSpacing.buttonCardGap),
      _Status(report: report),

      if (_importing) ...[
        const SizedBox(height: AppSpacing.md),
        // Indeterminate until the first chunk lands, rather than a confident
        // 0% that has not measured anything yet.
        LinearProgressIndicator(value: _progress == 0 ? null : _progress),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _copyProgress(report.sizeBytes),
          style: AppTypography.bodySmall.copyWith(color: colors.textTertiary),
        ),
      ],

      const SizedBox(height: AppSpacing.lg),

      if (candidate.canImport && !_importing)
        SpringButton(
          onPressed: _add,
          label: 'Add Map',
          fullWidth: true,
          hapticType: HapticType.mediumImpact,
        ),
      if (!_importing) ...[
        const SizedBox(height: AppSpacing.tight),
        SpringButton(
          onPressed: () => Navigator.pop(context),
          label: candidate.canImport ? 'Cancel' : 'Close',
          variant: SpringButtonVariant.secondary,
          fullWidth: true,
        ),
      ],
    ];
  }
}

/// Whether the file will draw, in the plainest terms available.
class _Status extends StatelessWidget {
  const _Status({required this.report});

  final MapFileReport report;

  /// A vector archive nothing bundled can draw yet.
  ///
  /// Importable — the user may well have a style for it — but promising a
  /// map would be wrong, so it gets its own note rather than a plain tick.
  bool get _needsStyle =>
      report.canImport &&
      report.isVector &&
      BundledStyles.defaultFor(report.schema) == null;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final supported = report.canImport && !_needsStyle;

    final tint = supported ? colors.success : colors.warning;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: AppRadii.mdBR,
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            supported
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline_rounded,
            size: AppSpacing.iconSm,
            color: tint,
          ),
          const SizedBox(width: AppSpacing.tight),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  supported
                      ? 'Supported'
                      : (_needsStyle ? 'Needs a style' : 'Not supported'),
                  style: AppTypography.labelMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (!supported) ...[
                  const SizedBox(height: 2),
                  Text(
                    _needsStyle
                        ? 'This archive uses layer names no bundled style '
                              'knows. Import it, then add a matching '
                              'style.json in Offline Maps.'
                        : report.problem?.message ??
                              'This map format isn’t currently supported.',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  if (report.detail != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      report.detail!,
                      style: AppTypography.bodySmall.copyWith(
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textTertiary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
