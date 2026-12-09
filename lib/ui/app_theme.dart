import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 全 App 仅黑白灰；列表无卡片圆角阴影（对话气泡另行自绘）。
///
/// 中文排版对齐微信 / 闲鱼常见观感：
/// - 正文约 17、辅文 14–15、导航标题 17 中等字重
/// - 列表主文用 regular，少用 bold（避免「只见加粗不见变大」）
/// - 行高约 1.35–1.5，列表左右 16、上下更疏一点
/// 字体：未内嵌自定义字体时，Android 走系统无衬线（Noto/思源一类），
/// iOS 为苹方；不是 Windows 的微软雅黑。微信 App 也是系统/定制无衬线，非雅黑。
ThemeData buildAppTheme() {
  const bg = Color(0xFFFFFFFF);
  const surface = Color(0xFFF7F7F7);
  const ink = Color(0xFF111111);
  const muted = Color(0xFF888888);
  const line = Color(0xFFE5E5E5);

  final base = ColorScheme.light(
    primary: ink,
    onPrimary: bg,
    secondary: ink,
    onSecondary: bg,
    surface: bg,
    onSurface: ink,
    background: bg,
    onBackground: ink,
    error: const Color(0xFFB00020),
    onError: bg,
  );

  const textTheme = TextTheme(
    displayLarge: TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w500,
      height: 1.3,
      letterSpacing: 0,
      color: ink,
    ),
    displayMedium: TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: ink,
    ),
    displaySmall: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: ink,
    ),
    headlineLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: ink,
    ),
    headlineMedium: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: ink,
    ),
    headlineSmall: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w500,
      height: 1.4,
      color: ink,
    ),
    titleLarge: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: ink,
    ),
    // 列表主标题（微信会话名 / 设置项）：17 regular
    titleMedium: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w400,
      height: 1.4,
      color: ink,
    ),
    titleSmall: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.4,
      color: ink,
    ),
    // 正文阅读（微信聊天气泡量级）
    bodyLarge: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w400,
      height: 1.55,
      color: ink,
    ),
    bodyMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.5,
      color: ink,
    ),
    bodySmall: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: muted,
    ),
    labelLarge: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: ink,
    ),
    labelMedium: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 1.35,
      color: ink,
    ),
    labelSmall: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      height: 1.35,
      color: muted,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: base.copyWith(
      surfaceVariant: surface,
      onSurfaceVariant: muted,
      outline: line,
      outlineVariant: line,
    ),
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    dividerColor: line,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    dividerTheme: const DividerThemeData(
      color: line,
      thickness: 0.5,
      space: 0.5,
    ),
    appBarTheme: const AppBarTheme(
      elevation: 0,
      backgroundColor: bg,
      foregroundColor: ink,
      centerTitle: true,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 17,
        fontWeight: FontWeight.w500,
        height: 1.3,
      ),
      toolbarTextStyle: TextStyle(
        color: ink,
        fontSize: 16,
        fontWeight: FontWeight.w400,
      ),
    ),
    cardTheme: const CardTheme(
      elevation: 0,
      shadowColor: Colors.transparent,
      margin: EdgeInsets.zero,
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      dense: false,
      minVerticalPadding: 14,
      horizontalTitleGap: 12,
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: ink,
      ),
      subtitleTextStyle: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: muted,
      ),
      leadingAndTrailingTextStyle: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: muted,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: bg,
      indicatorColor: Colors.transparent,
      height: 64,
      labelTextStyle: MaterialStateProperty.resolveWith((s) {
        final selected = s.contains(MaterialState.selected);
        return TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
          height: 1.2,
          color: selected ? ink : muted,
        );
      }),
      iconTheme: MaterialStateProperty.resolveWith((s) {
        final selected = s.contains(MaterialState.selected);
        return IconThemeData(color: selected ? ink : muted, size: 24);
      }),
    ),
    tabBarTheme: const TabBarTheme(
      labelColor: ink,
      unselectedLabelColor: muted,
      indicatorColor: ink,
      indicatorSize: TabBarIndicatorSize.label,
      labelStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.25,
      ),
      unselectedLabelStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.25,
      ),
      labelPadding: EdgeInsets.symmetric(horizontal: 16),
      overlayColor: MaterialStatePropertyAll(Colors.transparent),
      dividerColor: Colors.transparent,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      backgroundColor: ink,
      foregroundColor: bg,
      shape: CircleBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: bg,
        elevation: 0,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ink),
      ),
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(fontSize: 16, color: muted),
      labelStyle: const TextStyle(fontSize: 15, color: muted),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ink,
      contentTextStyle: const TextStyle(color: bg, fontSize: 15, height: 1.4),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    dialogTheme: DialogTheme(
      elevation: 0,
      backgroundColor: bg,
      titleTextStyle: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w500,
        color: ink,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: ink,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink),
    switchTheme: SwitchThemeData(
      thumbColor: MaterialStateProperty.resolveWith(
        (s) => s.contains(MaterialState.selected) ? ink : muted,
      ),
      trackColor: MaterialStateProperty.resolveWith(
        (s) => s.contains(MaterialState.selected)
            ? ink.withOpacity(0.35)
            : line,
      ),
    ),
  );
}
