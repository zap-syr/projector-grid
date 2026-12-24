import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../core/services/build_commit.dart';
import '../../../../core/services/device_setup_credentials.dart';
import '../../../../core/services/external_links.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/device_setup_account_provider.dart';
import 'common/app_icon.dart';
import 'common/dialog_parts.dart';
import 'common/ring_focus.dart';
import 'dialog_title_bar.dart';
import 'update_dialog.dart';

class AppAboutDialog extends ConsumerStatefulWidget {
  const AppAboutDialog({super.key});

  static const repoUrl = 'https://github.com/zap-syr/projector-grid';
  static const newIssueUrl = '$repoUrl/issues/new';
  static const supportUrl = 'https://projectorhub.gumroad.com/l/projectorgrid';
  static const docsUrl = 'https://projectorgrid.com/docs/';
  static String releaseNotesUrl(String version) =>
      '$repoUrl/releases/tag/v$version';

  @override
  ConsumerState<AppAboutDialog> createState() => _AppAboutDialogState();
}

class _AppAboutDialogState extends ConsumerState<AppAboutDialog> {
  static const _appName = 'Projector Grid';
  static const _author = 'Aleksei Vlasov';

  PackageInfo? _info;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _info = info);
    });
  }

  void _openLicenses() {
    final navigator = Navigator.of(context);
    navigator.pop();
    showLicensePage(
      context: navigator.context,
      applicationName: _appName,
      applicationVersion: _info?.version ?? '',
    );
  }

  /// Closes About first, so the update dialog does not open over it.
  void _checkForUpdates() {
    final navigator = Navigator.of(context);
    navigator.pop();
    checkForUpdatesAndShow(navigator.context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final info = _info;
    final setupNote = deviceSetupBuildNote(
      ref.watch(deviceSetupAccountProvider),
    );

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        // Tall enough for the header, the seven link rows and the footer at
        // the default text scale; smaller windows scroll the body.
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 685),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DialogTitleBar(icon: Icons.info_outline, title: 'About'),
            Flexible(
              // The shared scrolling body: a thumb on exactly its viewport
              // while the rows overflow (small windows), and the edge fades.
              child: DialogScrollBody(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  children: [
                    const AppIcon(),
                    const SizedBox(height: 12),
                    Text(_appName, style: t.hero),
                    const SizedBox(height: 8),
                    // Height held while PackageInfo loads, so the rows
                    // below don't jump when the pill appears.
                    SizedBox(
                      height: 24,
                      child: info == null
                          ? null
                          : _VersionPill(
                              aboutVersionLine(
                                info.version,
                                info.buildNumber,
                                kBuildCommit,
                              ),
                            ),
                    ),
                    const SizedBox(height: 14),
                    Text.rich(
                      const TextSpan(
                        text: 'Made by ',
                        children: [
                          TextSpan(
                            text: _author,
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      style: t.cardTitle.copyWith(
                        fontWeight: FontWeight.w400,
                        color: t.secondary,
                      ),
                    ),
                    // Only a build without the device setup account says so.
                    if (setupNote != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        setupNote,
                        key: const ValueKey('about-device-setup-note'),
                        textAlign: TextAlign.center,
                        style: t.description,
                      ),
                    ],
                    const SizedBox(height: 18),
                    _LinksCard(
                      children: [
                        _LinkRow(
                          icon: Icons.system_update_alt,
                          label: 'Check for Updates',
                          inApp: true,
                          onTap: _checkForUpdates,
                        ),
                        _LinkRow(
                          icon: Icons.new_releases_outlined,
                          label: info == null
                              ? "What's new"
                              : "What's new in ${info.version}",
                          hint: 'Release notes',
                          onTap: info == null
                              ? null
                              : () => openInBrowser(
                                  AppAboutDialog.releaseNotesUrl(info.version),
                                ),
                        ),
                        _LinkRow(
                          icon: Icons.menu_book_outlined,
                          label: 'Documentation',
                          hint: 'projectorgrid.com',
                          onTap: () => openInBrowser(AppAboutDialog.docsUrl),
                        ),
                        _LinkRow(
                          icon: Icons.public,
                          label: 'Project page',
                          hint: 'github.com/zap-syr',
                          onTap: () => openInBrowser(AppAboutDialog.repoUrl),
                        ),
                        _LinkRow(
                          icon: Icons.bug_report_outlined,
                          label: 'Report a bug',
                          hint: 'GitHub issues',
                          onTap: () =>
                              openInBrowser(AppAboutDialog.newIssueUrl),
                        ),
                        _LinkRow(
                          icon: Icons.description_outlined,
                          label: 'Third-party licenses',
                          inApp: true,
                          onTap: _openLicenses,
                        ),
                        _LinkRow(
                          icon: Icons.favorite,
                          label: 'Support the project',
                          hint: 'gumroad.com',
                          heart: true,
                          onTap: () => openInBrowser(AppAboutDialog.supportUrl),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: DialogSurfaces.of(context).card,
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  '© 2025–2026 $_author',
                  textAlign: TextAlign.center,
                  style: t.description,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // The Column hands the pill a loose width, and Container with an
    // alignment would fill it; widthFactor keeps it to the text. In the app's
    // accent (owner, 2026-10-16): the one exception to "blue fills mean
    // state", as part of the app's identity in the About header.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          style: AppText.of(context).caption.copyWith(
            fontWeight: FontWeight.w600,
            color: cs.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class _LinksCard extends StatelessWidget {
  const _LinksCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DialogCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Column(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 10,
                endIndent: 10,
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            child,
          ],
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.inApp = false,
    this.heart = false,
  });

  /// The corner radius of the link, also its focus ring's.
  static const double linkRadius = 8;

  final IconData icon;
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  /// Opens inside the app: a chevron instead of the external-link icon.
  final bool inApp;

  /// The support row's pink tile.
  final bool heart;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final dark = cs.brightness == Brightness.dark;
    return SizedBox(
      height: 44,
      child: Padding(
        // The link's own 6px padding brings the trailing icon back to 10px
        // from the edge, level with the tile on the left.
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(
          children: [
            if (heart)
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: Colors.pink.withValues(alpha: dark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: dark ? Colors.pink.shade100 : Colors.pink.shade600,
                ),
              )
            else
              DialogIconTile(icon, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body,
              ),
            ),
            const SizedBox(width: 6),
            // Only the hint and its icon are the link, not the whole row.
            RingFocus(
              radius: linkRadius,
              child: InkWell(
                onTap: onTap,
                mouseCursor: onTap == null
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
                borderRadius: BorderRadius.circular(linkRadius),
                // The ring is the focus look.
                focusColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hint != null) ...[
                        Text(hint!, style: t.monoSmall),
                        const SizedBox(width: 12),
                      ],
                      Icon(
                        inApp ? Icons.chevron_right : Icons.open_in_new,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
