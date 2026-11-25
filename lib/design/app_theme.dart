library;

/// Application theme that integrates the design system with Material 3.
/// This becomes the single source of truth for the app's visual language
/// while preserving the existing ThemeProvider-based light/dark switching.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'tokens/colors.dart';
import 'tokens/typography.dart';
import 'tokens/spacing.dart';
import 'tokens/radii.dart';
import 'tokens/blur.dart';

class AppTheme {
  AppTheme._();

  /// Build the light theme using design tokens.
  static ThemeData light() {
    const colors = AppColors.light;
    return _buildTheme(
      brightness: Brightness.light,
      colors: colors,
      scaffoldBackground: colors.background,
      cardColor: colors.surfaceBase,
      dividerColor: colors.border,
      textPrimary: colors.textPrimary,
      textSecondary: colors.textSecondary,
      textTertiary: colors.textTertiary,
    );
  }

  /// Build the dark theme using design tokens.
  static ThemeData dark() {
    const colors = AppColors.dark;
    return _buildTheme(
      brightness: Brightness.dark,
      colors: colors,
      scaffoldBackground: colors.background,
      cardColor: colors.surfaceBase,
      dividerColor: colors.border,
      textPrimary: colors.textPrimary,
      textSecondary: colors.textSecondary,
      textTertiary: colors.textTertiary,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required AppColorsData colors,
    required Color scaffoldBackground,
    required Color cardColor,
    required Color dividerColor,
    required Color textPrimary,
    required Color textSecondary,
    required Color textTertiary,
  }) {
    final isDark = brightness == Brightness.dark;

    // ColorScheme from seed (brand) for Material 3 compatibility
    // We still use it for system components but override with our tokens where needed.
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: colors.brand,
          brightness: brightness,
        ).copyWith(
          primary: colors.brand,
          onPrimary: colors.textOnBrand,
          primaryContainer: colors.brandSoft,
          onPrimaryContainer: colors.brand,
          surface: colors.surfaceBase,
          onSurface: colors.textPrimary,
          onSurfaceVariant: colors.textSecondary,
          error: colors.error,
          onError: isDark ? colors.background : Colors.white,
          outline: colors.textTertiary,
          outlineVariant: colors.borderStrong,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,

      // Scaffold
      scaffoldBackgroundColor: scaffoldBackground,

      // AppBar - transparent, uses our typography
      appBarTheme: AppBarTheme(
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.headlineMedium.copyWith(
          color: textPrimary,
          fontWeight: FontWeight.w700,
        ),
        iconTheme: IconThemeData(color: textPrimary, size: AppSpacing.iconLg),
        actionsIconTheme: IconThemeData(
          color: textPrimary,
          size: AppSpacing.iconLg,
        ),
        surfaceTintColor: Colors.transparent,
      ),

      // Card theme - uses our surface, radius, border
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.cardBR,
          side: BorderSide(color: dividerColor, width: 1),
        ),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        surfaceTintColor: Colors.transparent,
      ),

      // Buttons - use our tokens
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: colors.textOnBrand,
          disabledBackgroundColor: colors.brand.withValues(alpha: 0.3),
          disabledForegroundColor: colors.textOnBrand.withValues(alpha: 0.5),
          elevation: 0,
          shadowColor: colors.brand.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
          padding: AppSpacing.button,
          textStyle: AppTypography.labelLarge,
          minimumSize: const Size(0, 48), // Accessible touch target
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: colors.textOnBrand,
          disabledBackgroundColor: colors.brand.withValues(alpha: 0.3),
          disabledForegroundColor: colors.textOnBrand.withValues(alpha: 0.5),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
          padding: AppSpacing.button,
          textStyle: AppTypography.labelLarge,
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          disabledForegroundColor: textTertiary,
          side: BorderSide(color: dividerColor, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
          padding: AppSpacing.button,
          textStyle: AppTypography.labelLarge,
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.brand,
          disabledForegroundColor: textTertiary,
          shape: RoundedRectangleBorder(borderRadius: AppRadii.buttonCompactBR),
          padding: AppSpacing.buttonCompact,
          textStyle: AppTypography.labelMedium,
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),

      // Input fields
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? colors.surfaceHover : colors.surfaceHover,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: dividerColor, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: colors.brand, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: colors.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: colors.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: dividerColor, width: 1),
        ),
        labelStyle: AppTypography.bodyMedium.copyWith(color: textSecondary),
        hintStyle: AppTypography.bodyMedium.copyWith(color: textTertiary),
        errorStyle: AppTypography.bodySmall.copyWith(color: colors.error),
        floatingLabelStyle: AppTypography.bodySmall.copyWith(
          color: colors.brand,
        ),
        alignLabelWithHint: true,
      ),

      // Text theme - our typography as the base
      textTheme: TextTheme(
        displayLarge: AppTypography.displayLarge.copyWith(color: textPrimary),
        displayMedium: AppTypography.displayMedium.copyWith(color: textPrimary),
        displaySmall: AppTypography.displaySmall.copyWith(color: textPrimary),
        headlineLarge: AppTypography.headlineLarge.copyWith(color: textPrimary),
        headlineMedium: AppTypography.headlineMedium.copyWith(
          color: textPrimary,
        ),
        headlineSmall: AppTypography.headlineSmall.copyWith(color: textPrimary),
        titleLarge: AppTypography.headlineSmall.copyWith(color: textPrimary),
        titleMedium: AppTypography.labelLarge.copyWith(color: textPrimary),
        titleSmall: AppTypography.labelMedium.copyWith(color: textPrimary),
        bodyLarge: AppTypography.bodyLarge.copyWith(color: textPrimary),
        bodyMedium: AppTypography.bodyMedium.copyWith(color: textPrimary),
        bodySmall: AppTypography.bodySmall.copyWith(color: textSecondary),
        labelLarge: AppTypography.labelLarge.copyWith(color: textPrimary),
        labelMedium: AppTypography.labelMedium.copyWith(color: textPrimary),
        labelSmall: AppTypography.labelSmall.copyWith(color: textTertiary),
      ).apply(bodyColor: textPrimary, displayColor: textPrimary),

      // Icon theme
      iconTheme: IconThemeData(color: textPrimary, size: AppSpacing.iconMd),

      // Divider theme
      dividerTheme: DividerThemeData(
        color: dividerColor,
        thickness: 1,
        space: 1,
        indent: AppSpacing.md,
        endIndent: AppSpacing.md,
      ),

      // List tile theme
      listTileTheme: ListTileThemeData(
        contentPadding: AppSpacing.listItem,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.mdBR),
        tileColor: Colors.transparent,
        selectedTileColor: colors.brandSoft,
        selectedColor: colors.brand,
        iconColor: textSecondary,
        textColor: textPrimary,
        titleTextStyle: AppTypography.bodyLarge.copyWith(color: textPrimary),
        subtitleTextStyle: AppTypography.bodySmall.copyWith(
          color: textSecondary,
        ),
        leadingAndTrailingTextStyle: AppTypography.bodySmall.copyWith(
          color: textTertiary,
        ),
        minLeadingWidth: 40,
        horizontalTitleGap: AppSpacing.md,
        minVerticalPadding: AppSpacing.sm,
      ),

      // Chip theme
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? colors.surfaceHover : colors.surfaceHover,
        disabledColor: dividerColor,
        selectedColor: colors.brandSoft,
        secondarySelectedColor: colors.brandSoft,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        labelStyle: AppTypography.labelSmall.copyWith(color: textPrimary),
        secondaryLabelStyle: AppTypography.labelSmall.copyWith(
          color: colors.textOnBrand,
        ),
        brightness: brightness,
        elevation: 0,
        pressElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.chipBR),
        side: BorderSide(color: dividerColor, width: 1),
        showCheckmark: false,
      ),

      // Dialog theme
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceOverlay,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.dialogBR,
          side: BorderSide(color: dividerColor, width: 1),
        ),
        surfaceTintColor: Colors.transparent,
        titleTextStyle: AppTypography.headlineSmall.copyWith(
          color: textPrimary,
        ),
        contentTextStyle: AppTypography.bodyMedium.copyWith(color: textPrimary),
        alignment: Alignment.center,
      ),

      // Bottom sheet theme
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceOverlay,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.sheetBR,
          side: BorderSide(color: dividerColor, width: 1),
        ),
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: colors.surfaceOverlay,
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(minWidth: double.infinity),
      ),

      // Navigation bar theme (for Material 3 NavigationBar)
      navigationBarTheme: NavigationBarThemeData(
        height: AppSpacing.navBarHeight,
        backgroundColor: AppBlur.regularWeight.surfaceAlpha > 0
            ? (isDark
                  ? Colors.white.withValues(
                      alpha: AppBlur.regularWeight.surfaceAlpha,
                    )
                  : Colors.black.withValues(
                      alpha: AppBlur.regularWeight.surfaceAlpha,
                    ))
            : colorScheme.surfaceContainer,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AppTypography.labelSmall.copyWith(
            color: selected ? colors.brand : textTertiary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? colors.brand : textTertiary,
            size: selected ? AppSpacing.iconLg : AppSpacing.iconMd,
          );
        }),
      ),

      // Tab bar theme
      tabBarTheme: TabBarThemeData(
        labelColor: textPrimary,
        unselectedLabelColor: textTertiary,
        indicatorColor: colors.brand,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: AppTypography.labelMedium,
        unselectedLabelStyle: AppTypography.labelMedium,
        dividerColor: Colors.transparent,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return colors.brand.withValues(alpha: 0.1);
          }
          return Colors.transparent;
        }),
      ),

      // Progress indicator theme
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.brand,
        linearTrackColor: dividerColor,
        circularTrackColor: dividerColor,
      ),

      // Slider theme
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.brand,
        inactiveTrackColor: dividerColor,
        thumbColor: colors.brand,
        overlayColor: colors.brand.withValues(alpha: 0.15),
        valueIndicatorColor: colors.brand,
        valueIndicatorTextStyle: AppTypography.labelSmall.copyWith(
          color: colors.textOnBrand,
        ),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
      ),

      // Switch theme
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.brand;
          return isDark ? Colors.grey[400] : Colors.grey[300];
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.brand.withValues(alpha: 0.5);
          }
          return dividerColor;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),

      // Checkbox theme
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.brand;
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(colors.textOnBrand),
        side: BorderSide(color: dividerColor, width: 2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.xs),
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),

      // Radio theme
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.brand;
          return textTertiary;
        }),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),

      // Floating action button theme
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.brand,
        foregroundColor: colors.textOnBrand,
        elevation: 4,
        focusElevation: 6,
        hoverElevation: 6,
        highlightElevation: 8,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
        extendedTextStyle: AppTypography.labelLarge,
        extendedIconLabelSpacing: AppSpacing.sm,
      ),

      // Snack bar theme
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? colors.surfaceElevated
            : colors.surfaceElevated,
        contentTextStyle: AppTypography.bodyMedium.copyWith(color: textPrimary),
        actionTextColor: colors.brand,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.cardBR),
        elevation: 6,
      ),

      // Tooltip theme
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? colors.textPrimary : colors.textPrimary,
          borderRadius: AppRadii.smBR,
        ),
        textStyle: AppTypography.labelSmall.copyWith(
          color: isDark ? colors.background : colors.background,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        verticalOffset: 24,
        preferBelow: false,
        excludeFromSemantics: false,
      ),

      // Material tap target size - ensure accessibility
      materialTapTargetSize: MaterialTapTargetSize.padded,

      // Visual density - comfortable spacing
      visualDensity: VisualDensity.standard,
    );
  }
}
