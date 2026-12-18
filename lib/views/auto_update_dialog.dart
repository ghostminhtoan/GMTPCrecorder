import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/localization/localization_service.dart';
import '../core/theme/gmtpc_theme.dart';
import '../viewmodels/main_view_model.dart';

class AutoUpdateDialog extends StatelessWidget {
  const AutoUpdateDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    final loc = LocalizationService.instance;

    return Dialog(
      backgroundColor: const Color(0xFF0C1424),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: GmtpcTheme.cyanNeon, width: 1.5),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.system_update_alt, color: GmtpcTheme.cyanNeon),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      loc.getText('AutoUpdateTitle'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: GmtpcTheme.cyanNeon,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: GmtpcTheme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _infoTile('Platform', vm.platformBadge),
                  _infoTile('Current Version', 'v1.0.0 (Flutter MultiOS)'),
                  _infoTile('GitHub Tag', vm.remoteReleaseTag),
                  _infoTile('Release Date', vm.remoteReleaseDate),
                  _infoTile('File Size', vm.remoteFileSize),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: GmtpcTheme.subpanelBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: GmtpcTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vm.updateStatusMessage,
                      style: TextStyle(
                        color: vm.isUpdateAvailable
                            ? GmtpcTheme.emeraldGreen
                            : GmtpcTheme.cyanNeon,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (vm.isDownloadingUpdate) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: (vm.updateProgressPercent / 100.0).clamp(0.0, 1.0),
                        color: GmtpcTheme.emeraldGreen,
                        backgroundColor: GmtpcTheme.border,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        vm.updateProgressText,
                        style: const TextStyle(
                          fontFamily: GmtpcTheme.monoFont,
                          fontSize: 11,
                          color: GmtpcTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: vm.openReleaseWebPage,
                    child: Text(loc.getText('OpenBrowserDownload')),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: GmtpcTheme.cardCyanBg,
                      foregroundColor: GmtpcTheme.cyanNeon,
                      side: const BorderSide(color: GmtpcTheme.cyanNeon),
                    ),
                    onPressed: vm.isCheckingForUpdate ? null : vm.checkForUpdates,
                    child: Text(loc.getText('CheckUpdate')),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: GmtpcTheme.amberGold,
                      foregroundColor: GmtpcTheme.viewportBg,
                    ),
                    onPressed: (vm.isCheckingForUpdate || vm.isDownloadingUpdate)
                        ? null
                        : vm.updateBetaNow,
                    child: Text(loc.tr('Cập nhật Beta', 'Update Beta')),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: GmtpcTheme.emeraldGreen,
                      foregroundColor: GmtpcTheme.viewportBg,
                    ),
                    onPressed: vm.isDownloadingUpdate ? null : vm.startAutoUpdate,
                    child: Text(loc.getText('DownloadAndInstall')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoTile(String label, String value) {
    return Container(
      width: 185,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: GmtpcTheme.cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GmtpcTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: GmtpcTheme.textMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: GmtpcTheme.monoFont,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: GmtpcTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
