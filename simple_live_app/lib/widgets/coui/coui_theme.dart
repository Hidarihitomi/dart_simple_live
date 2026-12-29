import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Neutral COUI surfaces keep the system or user accent out of the page background.
abstract final class CouiTheme {
  static const defaultBlue = 0xFF0080FF;

  static ThemeData build({
    required Brightness brightness,
    String? fontFamily,
    Color seed = const Color(defaultBlue),
    ColorScheme? dynamicColors,
  }) {
    final dark = brightness == Brightness.dark;
    final base = dynamicColors ?? ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final preset = dynamicColors == null && seed == const Color(defaultBlue);
    final background = dark ? Colors.black : const Color(0xFFF0F1F2);
    final surface = dark ? const Color(0xFF1E1E1E) : Colors.white;
    final ink = dark ? const Color(0xFFEDEDED) : const Color(0xFF191919);
    final secondary = dark ? const Color(0xFFA8A8A8) : const Color(0xFF67686C);
    final accent = preset ? Color(dark ? 0xFF5C9DFF : 0xFF006BDB) : base.primary;
    final control = preset ? Color(dark ? 0xFF1A8CFF : defaultBlue) : base.primary;
    final colors = base.copyWith(
      primary: accent,
      onPrimary: preset ? (dark ? Colors.black : Colors.white) : base.onPrimary,
      primaryContainer: Color.alphaBlend(accent.withAlpha(dark ? 56 : 26), surface),
      onPrimaryContainer: accent,
      surface: surface,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: Color(dark ? 0xFF282828 : 0xFFF5F6F7),
      surfaceContainerHigh: Color(dark ? 0xFF333333 : 0xFFE6E8EB),
      surfaceContainerHighest: Color(dark ? 0xFF404040 : 0xFFDDDFE2),
      onSurface: ink,
      onSurfaceVariant: secondary,
      outlineVariant: Color(dark ? 0x33FFFFFF : 0x1F000000),
      surfaceTint: Colors.transparent,
    );
    const sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)));
    const field = OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(16)), borderSide: BorderSide.none);
    final button = ButtonStyle(
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      elevation: const WidgetStatePropertyAll(0),
      textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: fontFamily, fontSize: 15, fontWeight: FontWeight.w600)),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: fontFamily,
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      cardColor: surface,
      splashFactory: NoSplash.splashFactory,
      highlightColor: ink.withAlpha(18),
      appBarTheme: AppBarThemeData(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: background,
        foregroundColor: ink,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 22, fontWeight: FontWeight.w600, color: ink),
        systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
      ),
      dividerTheme: DividerThemeData(color: colors.outlineVariant, thickness: 0.5, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: secondary,
        titleTextStyle: TextStyle(fontFamily: fontFamily, color: ink, fontSize: 16, height: 1.35),
        subtitleTextStyle: TextStyle(fontFamily: fontFamily, color: secondary, fontSize: 13, height: 1.4),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackColor: WidgetStateProperty.resolveWith((states) {
          final track = states.contains(WidgetState.selected) ? control : Color(dark ? 0xFF555558 : 0xFFC8C9CC);
          return states.contains(WidgetState.disabled) ? track.withAlpha(100) : track;
        }),
      ),
      sliderTheme: SliderThemeData(activeTrackColor: control, thumbColor: control, trackHeight: 6),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: button.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled) ? null : colors.primaryContainer),
      )),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button),
      textButtonTheme: TextButtonThemeData(style: button),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surfaceContainerHigh,
        hintStyle: TextStyle(color: secondary, fontSize: 15, fontFamily: fontFamily),
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(borderSide: BorderSide(color: accent, width: 1.5)),
        errorBorder: field.copyWith(borderSide: BorderSide(color: colors.error)),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accent,
        unselectedLabelColor: secondary,
        dividerHeight: 0,
        labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, fontFamily: fontFamily),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceContainerHigh,
        selectedColor: colors.primaryContainer,
        shape: const StadiumBorder(),
        side: BorderSide.none,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        elevation: 5,
        shadowColor: Colors.black26,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        elevation: 0,
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
        titleTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 19, fontFamily: fontFamily),
        contentTextStyle: TextStyle(color: secondary, fontSize: 15, height: 1.5, fontFamily: fontFamily),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        shape: sheetShape,
        clipBehavior: Clip.antiAlias,
        dragHandleColor: ink.withAlpha(50),
        dragHandleSize: const Size(36, 4),
      ),
    );
  }
}
