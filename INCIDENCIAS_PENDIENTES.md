[AUTO-DETECCION AL ENCENDER LA PC - NOVAMUSIC]
Se han detectado 1 reporte(s) / sugerencia(s) pendientes para NovaMusic (c:\Users\ajgm1\.gemini\antigravity\scratch\NovaMusic).

=== SUGERENCIAS / REPORTES DESDE LA APP (Supabase -> app_suggestions) ===
--------------------------------------------------------
- ID Supabase: c39c4a54-454e-48e0-bc7f-aba9a8be0dc2
- Usuario: Guevara | Tipo: bug | Dispositivo: Android | Version: 1.0.0+45
- Mensaje: [NovaMusic] no se cargan las letras de las canciones, y quisiera ver si también hay opciones para tomar canciones de spotify, ya que hay algunos artistas que no suben su contenido a YouTube pero si a Spotify u otras plataformas

--------------------------------------------------------
=== INSTRUCCIONES AUTOMATICAS PARA RESOLVER Y PUBLICAR EL PARCHE REMOTO ===
1. Analiza cada incidencia/sugerencia listada arriba e implementa la solucion o mejora en el codigo de c:\Users\ajgm1\.gemini\antigravity\scratch\NovaMusic.
2. Incrementa el numero de version (+N) tanto en pubspec.yaml como en lib/services/updater_service.dart (currentVersion).
3. Compila la version Web/PC con C:\src\flutter\bin\flutter.bat build web --release --no-tree-shake-icons, actualiza Instaladores\PC\NovaMusic-PC y recompila NovaMusic.exe con python -m PyInstaller NovaMusic.spec --noconfirm.
4. Compila el APK de Android con C:\src\flutter\bin\flutter.bat build apk --release --no-tree-shake-icons --android-skip-build-dependency-validation, haz git add -A, git commit, git push origin main y publica el Release remoto con gh release create v1.0.0+XX build\app\outputs\flutter-apk\app-release.apk Instaladores\PC\NovaMusic-PC-Escritorio-v1.0.0+XX.zip --repo AngelGuevara04/NovaMusic para que todos los dispositivos se actualicen de forma remota (OTA).
5. Marca las sugerencias de Supabase como resueltas (status = completed mediante PATCH a https://pqvlwcqfjqrukgvwfhnh.supabase.co/rest/v1/app_suggestions?id=eq.<ID>) y cierra las Issues de GitHub con gh issue close <num> --repo AngelGuevara04/NovaMusic --comment "Resuelto automaticamente en la nueva version."
