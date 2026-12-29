import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../book/book_sheet.dart';
import '../common/status_text.dart';
import '../auth/sign_in_form.dart';
import 'account_sheets.dart';
import '../shell/add_sheet.dart';
import '../shell/app_shell.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final sync = ref.watch(syncProvider);
    final services = ref.watch(servicesProvider);
    final items = ref.watch(libraryProvider).value ?? const [];
    final settings = ref.watch(settingsProvider);
    ref.watch(localHashesProvider);
    final local = items.where((i) => i.isLocal).length;
    final l = context.l10n;
    final reason = sync.signOutReason;
    final transfer = sync.transfer;

    final (IconData icon, String status) = switch (sync.phase) {
      SyncPhase.signedOut => (
        reason == null ? LucideIcons.cloudOff : LucideIcons.triangleAlert,
        reason == null ? l.profileLocalOnly : signOutReasonText(l, reason),
      ),
      SyncPhase.syncing => (LucideIcons.refreshCw, transfer == null ? l.profileSyncing : transferText(l, transfer)),
      SyncPhase.offline => (LucideIcons.wifiOff, l.profileOffline),
      SyncPhase.error => (LucideIcons.triangleAlert, syncErrorText(l, sync.error)),
      SyncPhase.idle => (
        LucideIcons.cloudCheck,
        sync.lastSync == null ? l.profileReady : l.profileSynced(Fmt.relative(sync.lastSync!)),
      ),
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(bottom: navReserve(context)),
        children: [
          PageHeader(
            title: l.profileTitle,
            actions: [
              IconBtn(icon: LucideIcons.settings, label: l.commonSettings, onTap: () => context.push('/settings')),
            ],
          ),
          SizedBox(height: t.space.lg),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: t.space.gutter),
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsGroup(
                      title: l.profileSyncGroup,
                      footer: sync.signedIn ? l.profileSyncFooter : l.profileSyncFooterSignedOut,
                      children: [
                        SettingsTile(
                          icon: icon,
                          title: sync.signedIn ? sync.account!.username : l.profileNotConnected,
                          subtitle: sync.signedIn ? '${sync.account!.server}\n$status' : status,
                          trailing: sync.signedIn
                              ? IconBtn(
                                  icon: LucideIcons.refreshCw,
                                  label: l.profileSyncNow,
                                  color: c.onSurfaceMuted,
                                  onTap: sync.phase == SyncPhase.syncing
                                      ? null
                                      : () => ref.read(syncProvider.notifier).syncNow(),
                                )
                              : null,
                        ),
                        if (!sync.signedIn)
                          SettingsTile(
                            icon: LucideIcons.logIn,
                            title: l.profileConnect,
                            trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                            onTap: () => showReadrSheet<void>(context, (_) => const SignInSheet()),
                          )
                        else ...[
                          SettingsTile(
                            icon: LucideIcons.monitorSmartphone,
                            title: l.profileDevices,
                            subtitle: l.profileDevicesSubtitle,
                            trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                            onTap: () => showReadrSheet<void>(context, (_) => const DevicesSheet()),
                          ),
                          SettingsTile(
                            icon: LucideIcons.link,
                            title: l.profileSaveWebPage,
                            subtitle: l.profileSaveWebPageSubtitle,
                            onTap: () => addLink(context, ref),
                          ),
                          SettingsTile(
                            icon: LucideIcons.keyRound,
                            title: l.profileChangePassword,
                            trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                            onTap: () => showReadrSheet<void>(context, (_) => const ChangePasswordSheet()),
                          ),
                          if (sync.account!.isAdmin)
                            SettingsTile(
                              icon: LucideIcons.usersRound,
                              title: l.profileManageUsers,
                              subtitle: l.profileManageUsersSubtitle,
                              trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                              onTap: () => showReadrSheet<void>(context, (_) => const AdminUsersSheet()),
                            ),
                          SettingsTile(
                            icon: LucideIcons.logOut,
                            title: l.profileSignOut,
                            danger: true,
                            onTap: () async {
                              final ok = await confirm(
                                context,
                                title: l.profileSignOutTitle,
                                message: l.profileSignOutMessage,
                                action: l.profileSignOut,
                              );
                              if (ok) await ref.read(syncProvider.notifier).signOut();
                            },
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: t.space.xl),
                    SettingsGroup(
                      title: l.profileStorage,
                      children: [
                        SettingsTile(
                          icon: LucideIcons.hardDrive,
                          title: Fmt.bytes(services.blobs.indexedBytes),
                          subtitle: l.profileStorageLocal(items.length, local),
                        ),
                        if (sync.signedIn && !kIsWeb)
                          SwitchTile(
                            icon: LucideIcons.download,
                            title: l.profileDownloadAll,
                            subtitle: l.profileDownloadAllSubtitle,
                            value: settings.downloadAll,
                            onChanged: (v) =>
                                ref.read(settingsProvider.notifier).update((s) => s.copyWith(downloadAll: v)),
                          ),
                      ],
                    ),
                    SizedBox(height: t.space.xl),
                    SettingsGroup(
                      title: l.profileThisDevice,
                      children: [
                        SettingsTile(
                          icon: LucideIcons.smartphone,
                          title: services.deviceName,
                          subtitle: l.profileDeviceId(services.device),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SignInSheet extends StatelessWidget {
  const SignInSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: SignInForm(onDone: () => Navigator.pop(context)),
    );
  }
}

class DevicesSheet extends ConsumerStatefulWidget {
  const DevicesSheet({super.key});

  @override
  ConsumerState<DevicesSheet> createState() => _DevicesSheetState();
}

class _DevicesSheetState extends ConsumerState<DevicesSheet> {
  late Future<List<Map<String, Object?>>> _sessions = ref.read(syncProvider.notifier).sessions();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.xl),
      child: FutureBuilder(
        future: _sessions,
        builder: (context, snap) {
          final list = snap.data;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.profileDevices, style: t.text.headline.copyWith(color: c.onSurface)),
              SizedBox(height: t.space.lg),
              if (snap.hasError)
                Text(l.devicesUnavailable, style: t.text.body.copyWith(color: c.onSurfaceMuted))
              else if (list == null)
                const Skeleton(height: 120)
              else
                SettingsGroup(
                  children: [
                    for (final s in list)
                      SettingsTile(
                        icon: LucideIcons.monitorSmartphone,
                        title: s['current'] == true
                            ? l.devicesCurrent(s['deviceName'] as String? ?? l.devicesUnknown)
                            : s['deviceName'] as String? ?? l.devicesUnknown,
                        subtitle: s['lastSeenAt'] is num
                            ? l.devicesLastActive(Fmt.relative((s['lastSeenAt']! as num).toInt()))
                            : null,
                        trailing: s['current'] == true
                            ? null
                            : IconBtn(
                                icon: LucideIcons.x,
                                label: l.devicesSignOut,
                                color: c.danger,
                                onTap: () async {
                                  await ref.read(syncProvider.notifier).revoke(s['id']! as String);
                                  setState(() => _sessions = ref.read(syncProvider.notifier).sessions());
                                },
                              ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
