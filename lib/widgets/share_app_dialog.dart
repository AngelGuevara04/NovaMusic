import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/updater_service.dart';

void showShareAppDialog(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1E1E1E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _ShareAppSheet(),
  );
}

class _ShareAppSheet extends StatefulWidget {
  const _ShareAppSheet();

  @override
  State<_ShareAppSheet> createState() => _ShareAppSheetState();
}

class _ShareAppSheetState extends State<_ShareAppSheet> {
  bool _useDirectApkLink = true;
  bool _isPreparingApk = false;

  String get _selectedUrl => _useDirectApkLink
      ? UpdaterService.latestApkDownloadUrl
      : UpdaterService.latestReleaseUrl;

  String get _shareMessage =>
      '🎵 ¡Descarga NovaMusic (v${UpdaterService.currentVersion}) para Android!\n\n'
      '📥 Descarga directa del APK:\n${UpdaterService.latestApkDownloadUrl}\n\n'
      '🌐 Página oficial de versiones:\n${UpdaterService.latestReleaseUrl}';

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _selectedUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF2E7D32),
        content: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.white, size: 18),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                '¡Enlace de descarga copiado al portapapeles!',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareLinkViaApp() async {
    final ok = await UpdaterService.shareAppText(
      _shareMessage,
      subject: 'Descarga NovaMusic para Android',
      chooserTitle: 'Compartir NovaMusic por...',
    );
    if (!ok && mounted) {
      await _copyLink();
    }
  }

  Future<void> _shareApkFile() async {
    if (_isPreparingApk) return;
    setState(() => _isPreparingApk = true);
    final ok = await UpdaterService.shareInstalledApk();
    if (!mounted) return;
    setState(() => _isPreparingApk = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text('No se pudo preparar el archivo APK. Usa "Compartir enlace".'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.cyanAccent.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.share_rounded, color: Colors.cyanAccent, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Compartir NovaMusic',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Envía el enlace de descarga o la app (v${UpdaterService.currentVersion})',
                        style: const TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    selected: _useDirectApkLink,
                    label: const Center(child: Text('Descarga directa APK')),
                    selectedColor: Colors.cyanAccent,
                    backgroundColor: const Color(0xFF2A2A2A),
                    labelStyle: TextStyle(
                      color: _useDirectApkLink ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => _useDirectApkLink = true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    selected: !_useDirectApkLink,
                    label: const Center(child: Text('Página de descargas')),
                    selectedColor: Colors.cyanAccent,
                    backgroundColor: const Color(0xFF2A2A2A),
                    labelStyle: TextStyle(
                      color: !_useDirectApkLink ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => _useDirectApkLink = false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF141414),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.link_rounded, color: Colors.cyanAccent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      _selectedUrl,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copiar enlace',
                    icon: const Icon(Icons.copy_rounded, color: Colors.white, size: 19),
                    onPressed: _copyLink,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _shareLinkViaApp,
                icon: const Icon(Icons.send_rounded, size: 19),
                label: const Text(
                  'Compartir enlace por otra app',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _copyLink,
                    icon: const Icon(Icons.copy_all_rounded, size: 18),
                    label: const Text('Copiar link', style: TextStyle(fontSize: 13)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.cyanAccent,
                      side: const BorderSide(color: Colors.cyanAccent),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isPreparingApk ? null : _shareApkFile,
                    icon: _isPreparingApk
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.cyanAccent),
                          )
                        : const Icon(Icons.android_rounded, size: 18),
                    label: Text(
                      _isPreparingApk ? 'Preparando...' : 'Enviar APK',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
