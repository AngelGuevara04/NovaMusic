import 'package:flutter/material.dart';
import 'downloader_screen.dart';

/// Mantiene compatibilidad redirigiendo directamente al nuevo menú unificado de Descargas en modo Video.
class VideoDownloaderScreen extends StatelessWidget {
  const VideoDownloaderScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return const DownloaderScreen(initialVideoMode: true);
  }
}
