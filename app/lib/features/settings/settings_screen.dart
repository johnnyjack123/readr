import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/settings.dart';
import '../../app/sync.dart';
import '../../app/version.dart';
import '../../core/design/themes/registry.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../import/online_covers.dart';
import '../../l10n/l10n.dart';
import 'theme_preview.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final s = ref.watch(settingsProvider);
    void set(AppSettings Function(AppSettings) f) => ref.read(settingsProvider.notifier).update(f);
    final darkThemes = readrThemes.where((x) => x.tokens.brightness == Brightness.dark).toList();
    final l = context.l10n;
    final signedIn = ref.watch(syncProvider.select((x) => x.signedIn));
    final server = ref.watch(serverInfoProvider);

    return Scaffold(
      backgroundColor: c.canvasBottom,
      body: CanvasBackground(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(t.space.sm, t.space.sm, t.space.gutter, t.space.lg),
                  child: Row(
                    children: [
                      IconBtn(
                        icon: LucideIcons.chevronLeft,
                        label: l.commonBack,
                        onTap: () => context.canPop() ? context.pop() : context.go('/'),
                      ),
                      SizedBox(width: t.space.xs),
                      Text(l.commonSettings, style: t.text.headline.copyWith(color: c.onCanvas)),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: t.space.gutter),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SettingsGroup(
                            title: l.settingsTheme,
                            children: [
                              SizedBox(
                                height: 258,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  padding: EdgeInsets.all(t.space.lg),
                                  itemCount: readrThemes.length,
                                  separatorBuilder: (_, _) => SizedBox(width: t.space.lg),
                                  itemBuilder: (context, i) {
                                    final spec = readrThemes[i];
                                    return ThemePreview(
                                      spec: spec,
                                      selected: spec.id == s.themeId,
                                      onTap: () => set((x) => x.copyWith(themeId: spec.id)),
                                    );
                                  },
                                ),
                              ),
                              SwitchTile(
                                icon: LucideIcons.sunMoon,
                                title: l.settingsAutoDark,
                                subtitle: l.settingsAutoDarkHint,
                                value: s.autoDark,
                                onChanged: (v) => set((x) => x.copyWith(autoDark: v)),
                              ),
                              if (s.autoDark && darkThemes.length > 1)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.lg),
                                  child: ChoicePills<String>(
                                    options: [for (final d in darkThemes) d.id],
                                    value: s.darkThemeId,
                                    label: (id) => themeById(id).name,
                                    onChanged: (v) => set((x) => x.copyWith(darkThemeId: v)),
                                  ),
                                ),
                              SettingsTile(
                                icon: LucideIcons.palette,
                                title: l.settingsCardColor,
                                wideTrailing: true,
                                trailing: ChoicePills<CardColorMode>(
                                  options: CardColorMode.values,
                                  value: s.cardColor,
                                  label: (m) =>
                                      m == CardColorMode.theme ? l.settingsCardColorTheme : l.settingsCardColorCover,
                                  onChanged: (v) => set((x) => x.copyWith(cardColor: v)),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: t.space.xl),
                          SettingsGroup(
                            title: l.settingsReading,
                            footer: l.settingsReadingFooter,
                            children: [
                              SwitchTile(
                                icon: LucideIcons.columns2,
                                title: l.settingsPdfReflow,
                                subtitle: l.settingsPdfReflowHint,
                                value: s.pdfAutoReflow,
                                onChanged: (v) => set((x) => x.copyWith(pdfAutoReflow: v)),
                              ),
                              SettingsTile(
                                icon: LucideIcons.bookOpen,
                                title: l.settingsReaderMode,
                                wideTrailing: true,
                                trailing: ChoicePills<ReaderMode>(
                                  options: ReaderMode.values,
                                  value: s.readerMode,
                                  label: (m) =>
                                      m == ReaderMode.paged ? l.settingsReaderModePaged : l.settingsReaderModeScroll,
                                  onChanged: (v) => set((x) => x.copyWith(readerMode: v)),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: t.space.xl),
                          SettingsGroup(
                            title: l.settingsGoals,
                            children: [
                              SliderTile(
                                icon: LucideIcons.timer,
                                title: l.settingsDailyGoal,
                                value: s.dailyGoalMinutes.toDouble(),
                                min: 5,
                                max: 120,
                                divisions: 23,
                                format: (v) => l.fmtMinutes(v.round()),
                                onChanged: (v) => set((x) => x.copyWith(dailyGoalMinutes: v.round())),
                              ),
                              SliderTile(
                                icon: LucideIcons.trophy,
                                title: l.settingsYearlyGoal,
                                value: s.yearlyGoalBooks.toDouble(),
                                min: 1,
                                max: 100,
                                divisions: 99,
                                format: (v) => '${v.round()}',
                                onChanged: (v) => set((x) => x.copyWith(yearlyGoalBooks: v.round())),
                              ),
                            ],
                          ),
                          SizedBox(height: t.space.xl),
                          SettingsGroup(
                            title: l.settingsGeneral,
                            children: [
                              SettingsTile(
                                icon: LucideIcons.languages,
                                title: l.settingsLanguage,
                                wideTrailing: true,
                                trailing: ChoicePills<String>(
                                  options: const [AppSettings.system, ...L10n.languages],
                                  value: s.language,
                                  label: (code) => L10n.languageNames[code] ?? l.settingsLanguageSystem,
                                  onChanged: (v) => set((x) => x.copyWith(language: v)),
                                ),
                              ),
                              SwitchTile(
                                icon: LucideIcons.imageDown,
                                title: l.settingsOnlineCovers,
                                subtitle: l.settingsOnlineCoversHint,
                                value: s.onlineCovers,
                                onChanged: (v) {
                                  set((x) => x.copyWith(onlineCovers: v));
                                  final books = ref.read(booksProvider).value;
                                  if (v && books != null) unawaited(ref.read(coverFillerProvider).fillMissing(books));
                                },
                              ),
                              SwitchTile(
                                icon: LucideIcons.vibrate,
                                title: l.settingsHaptics,
                                value: s.haptics,
                                onChanged: (v) => set((x) => x.copyWith(haptics: v)),
                              ),
                              SettingsTile(
                                icon: LucideIcons.swatchBook,
                                title: l.settingsGallery,
                                subtitle: l.settingsGalleryHint,
                                trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                                onTap: () => context.push('/settings/gallery'),
                              ),
                            ],
                          ),
                          SizedBox(height: t.space.xl),
                          SettingsGroup(
                            title: l.settingsAbout,
                            children: [
                              SettingsTile(
                                icon: LucideIcons.info,
                                title: l.settingsVersion,
                                subtitle: appVersion.isEmpty ? l.settingsVersionDev : appVersion,
                              ),
                              if (signedIn)
                                SettingsTile(
                                  icon: LucideIcons.server,
                                  title: l.settingsServerVersion,
                                  subtitle: switch (server) {
                                    AsyncData(value: final info?) =>
                                      (info['release'] as String?) ?? l.settingsVersionDev,
                                    AsyncLoading() => '…',
                                    _ => l.errorServerUnreachable,
                                  },
                                ),
                              SettingsTile(
                                icon: LucideIcons.scrollText,
                                title: l.settingsLicenses,
                                trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                                onTap: () => showLicensePage(
                                  context: context,
                                  applicationName: 'readr',
                                  applicationVersion: appVersion.isEmpty ? null : appVersion,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: t.space.xxxl),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
