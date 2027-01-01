package com.ajgm1.music.personal_music_app

import android.app.Activity
import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileInputStream
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    private val CHANNEL = "com.ajgm1.music/equalizer"
    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var pendingDeviceAuthResult: MethodChannel.Result? = null

    companion object {
        private const val REQUEST_DEVICE_AUTH = 9104
        private const val KEYSTORE_ALIAS = "novamusic_device_vault_v1"
        private const val VAULT_PREFS = "novamusic_secure_vault"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        try {
            createNotificationChannel()
        } catch (_: Exception) {}

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initEqualizer" -> {
                    val sessionId = call.argument<Int>("sessionId") ?: 0
                    try {
                        equalizer?.release()
                        bassBoost?.release()

                        equalizer = Equalizer(0, sessionId).apply { enabled = true }
                        bassBoost = BassBoost(0, sessionId).apply { enabled = true }

                        val bands = equalizer?.numberOfBands?.toInt() ?: 0
                        val minLevel = equalizer?.bandLevelRange?.get(0)?.toInt() ?: -1500
                        val maxLevel = equalizer?.bandLevelRange?.get(1)?.toInt() ?: 1500
                        
                        val centerFreqs = mutableListOf<Int>()
                        for (i in 0 until bands) {
                            centerFreqs.add(equalizer?.getCenterFreq(i.toShort()) ?: 0)
                        }

                        val data = mapOf(
                            "bands" to bands,
                            "minLevel" to minLevel,
                            "maxLevel" to maxLevel,
                            "centerFreqs" to centerFreqs,
                            "bassBoostSupported" to (bassBoost?.strengthSupported ?: false)
                        )
                        result.success(data)
                    } catch (e: Exception) {
                        result.error("INIT_ERROR", e.localizedMessage, null)
                    }
                }
                "setBandLevel" -> {
                    val band = call.argument<Int>("band")?.toShort() ?: 0
                    val level = call.argument<Int>("level")?.toShort() ?: 0
                    try {
                        equalizer?.setBandLevel(band, level)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SET_BAND_ERROR", e.localizedMessage, null)
                    }
                }
                "setBassBoost" -> {
                    val strength = call.argument<Int>("strength")?.toShort() ?: 0
                    try {
                        bassBoost?.setStrength(strength)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SET_BASS_ERROR", e.localizedMessage, null)
                    }
                }
                "release" -> {
                    try {
                        equalizer?.release()
                        bassBoost?.release()
                        equalizer = null
                        bassBoost = null
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("RELEASE_ERROR", e.localizedMessage, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ajgm1.music/updater").setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstallPackages" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(packageManager.canRequestPackageInstalls())
                    } else {
                        result.success(true)
                    }
                }
                "openInstallPermissionSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath != null) {
                        try {
                            val file = File(filePath)
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "File does not exist: $filePath", null)
                                return@setMethodCallHandler
                            }

                            // En Android 8+ verificar si ya tiene el permiso de fuente confiable
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                                val permIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                }
                                startActivity(permIntent)
                            }

                            // Intentar primero instalación silenciosa / directa por sesión de PackageInstaller (Android 12+ USER_ACTION_NOT_REQUIRED)
                            val sessionInstalled = tryInstallWithPackageInstallerSession(file)
                            if (!sessionInstalled) {
                                // Respaldo directo con FileProvider
                                launchStandardApkInstaller(file)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.localizedMessage, null)
                        }
                    } else {
                        result.error("INVALID_ARG", "filePath is required", null)
                    }
                }
                "shareText" -> {
                    val text = call.argument<String>("text")
                    val subject = call.argument<String>("subject") ?: "NovaMusic"
                    val chooserTitle = call.argument<String>("chooserTitle") ?: "Compartir NovaMusic"
                    if (text != null && text.isNotEmpty()) {
                        try {
                            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            val chooser = Intent.createChooser(sendIntent, chooserTitle)
                            startActivity(chooser)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.localizedMessage, null)
                        }
                    } else {
                        result.error("INVALID_ARG", "text is required", null)
                    }
                }
                "shareInstalledApk" -> {
                    val versionLabel = call.argument<String>("version") ?: ""
                    Thread {
                        try {
                            val sourceApk = File(applicationInfo.sourceDir)
                            if (!sourceApk.exists()) {
                                runOnUiThread {
                                    result.error("APK_NOT_FOUND", "Installed APK not found", null)
                                }
                                return@Thread
                            }
                            val safeVer = versionLabel.replace(Regex("[^a-zA-Z0-9._+-]"), "")
                            val fileName = if (safeVer.isNotEmpty()) "NovaMusic-v$safeVer.apk" else "NovaMusic.apk"
                            val outFile = File(cacheDir, fileName)
                            if (!outFile.exists() || outFile.length() != sourceApk.length()) {
                                sourceApk.inputStream().use { input ->
                                    outFile.outputStream().use { output ->
                                        input.copyTo(output, bufferSize = 65536)
                                    }
                                }
                            }
                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                outFile
                            )
                            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                                type = "application/vnd.android.package-archive"
                                putExtra(Intent.EXTRA_STREAM, apkUri)
                                putExtra(Intent.EXTRA_SUBJECT, "NovaMusic APK")
                                clipData = ClipData.newRawUri("NovaMusic APK", apkUri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(sendIntent, "Enviar NovaMusic por...").apply {
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            runOnUiThread {
                                startActivity(chooser)
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("SHARE_APK_ERROR", e.localizedMessage, null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ajgm1.music/audio_output").setMethodCallHandler { call, result ->
            when (call.method) {
                "getConnectedOutputs" -> {
                    try {
                        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                        val seen = HashSet<String>()
                        val list = ArrayList<Map<String, Any>>()
                        for (dev in outputs) {
                            val type = dev.type
                            val isBt = type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                                type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                                type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                                type == AudioDeviceInfo.TYPE_BLE_BROADCAST ||
                                type == AudioDeviceInfo.TYPE_HEARING_AID
                            val isWiredOrSpeaker = type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER ||
                                type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                                type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                                type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                                type == AudioDeviceInfo.TYPE_USB_DEVICE
                            if (!isBt && !isWiredOrSpeaker) continue

                            val label = when {
                                isBt -> "Bluetooth"
                                type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Altavoz del teléfono"
                                else -> "Cable / USB"
                            }
                            val rawName = dev.productName?.toString()?.trim() ?: ""
                            val displayName = if (rawName.isNotEmpty() && rawName != Build.MODEL) rawName else label
                            val key = "$displayName|$isBt"
                            if (seen.add(key)) {
                                list.add(
                                    mapOf(
                                        "id" to dev.id,
                                        "name" to displayName,
                                        "typeLabel" to label,
                                        "isBluetooth" to isBt
                                    )
                                )
                            }
                        }
                        result.success(list)
                    } catch (e: Exception) {
                        result.success(emptyList<Map<String, Any>>())
                    }
                }
                "openSystemOutputSwitcher" -> {
                    var opened = false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        try {
                            val intent = Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG").apply {
                                putExtra("package_name", packageName)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            opened = true
                        } catch (_: Exception) {}
                    }
                    if (!opened) {
                        try {
                            val btIntent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(btIntent)
                            opened = true
                        } catch (_: Exception) {}
                    }
                    result.success(opened)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ajgm1.music/security").setMethodCallHandler { call, result ->
            when (call.method) {
                "isDeviceSecure" -> {
                    try {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                        result.success(km.isDeviceSecure)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "authenticateDeviceOwner" -> {
                    val title = call.argument<String>("title") ?: "Verificar identidad"
                    val subtitle = call.argument<String>("subtitle") ?: "Confirma que eres el dueño de este dispositivo"
                    try {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                        if (!km.isDeviceSecure) {
                            result.success("no_device_lock")
                            return@setMethodCallHandler
                        }
                        @Suppress("DEPRECATION")
                        val intent = km.createConfirmDeviceCredentialIntent(title, subtitle)
                        if (intent == null) {
                            result.success("no_device_lock")
                            return@setMethodCallHandler
                        }
                        pendingDeviceAuthResult?.success("cancelled")
                        pendingDeviceAuthResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQUEST_DEVICE_AUTH)
                    } catch (e: Exception) {
                        result.error("AUTH_ERROR", e.localizedMessage, null)
                    }
                }
                "saveSecret" -> {
                    val key = call.argument<String>("key")
                    val value = call.argument<String>("value")
                    if (key.isNullOrEmpty() || value == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val encrypted = encryptForVault(value)
                        val prefs = getSharedPreferences(VAULT_PREFS, Context.MODE_PRIVATE)
                        prefs.edit().putString(key, encrypted).apply()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("VAULT_SAVE_ERROR", e.localizedMessage, null)
                    }
                }
                "readSecret" -> {
                    val key = call.argument<String>("key")
                    if (key.isNullOrEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    try {
                        val prefs = getSharedPreferences(VAULT_PREFS, Context.MODE_PRIVATE)
                        val encrypted = prefs.getString(key, null)
                        if (encrypted == null) {
                            result.success(null)
                        } else {
                            result.success(decryptFromVault(encrypted))
                        }
                    } catch (_: Exception) {
                        result.success(null)
                    }
                }
                "deleteSecret" -> {
                    val key = call.argument<String>("key")
                    if (!key.isNullOrEmpty()) {
                        val prefs = getSharedPreferences(VAULT_PREFS, Context.MODE_PRIVATE)
                        prefs.edit().remove(key).apply()
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ajgm1.music/device_perf").setMethodCallHandler { call, result ->
            when (call.method) {
                "getDeviceHardwareInfo" -> {
                    try {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        val memInfo = ActivityManager.MemoryInfo()
                        am.getMemoryInfo(memInfo)
                        val totalRamMb = (memInfo.totalMem / (1024L * 1024L)).toInt()
                        val availRamMb = (memInfo.availMem / (1024L * 1024L)).toInt()
                        val info = mapOf(
                            "totalRamMb" to totalRamMb,
                            "availRamMb" to availRamMb,
                            "isLowRamDevice" to am.isLowRamDevice,
                            "memoryClassMb" to am.memoryClass,
                            "cpuCores" to Runtime.getRuntime().availableProcessors(),
                            "sdkInt" to Build.VERSION.SDK_INT
                        )
                        result.success(info)
                    } catch (e: Exception) {
                        result.success(mapOf(
                            "totalRamMb" to 0,
                            "availRamMb" to 0,
                            "isLowRamDevice" to false,
                            "memoryClassMb" to 256,
                            "cpuCores" to 4,
                            "sdkInt" to Build.VERSION.SDK_INT
                        ))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_DEVICE_AUTH) {
            val cb = pendingDeviceAuthResult
            pendingDeviceAuthResult = null
            if (resultCode == Activity.RESULT_OK) {
                cb?.success("authenticated")
            } else {
                cb?.success("cancelled")
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun getOrCreateVaultKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val existing = keyStore.getEntry(KEYSTORE_ALIAS, null) as? KeyStore.SecretKeyEntry
        if (existing != null) {
            return existing.secretKey
        }
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            KEYSTORE_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun encryptForVault(plainText: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateVaultKey())
        val iv = cipher.iv
        val cipherBytes = cipher.doFinal(plainText.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + cipherBytes.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(cipherBytes, 0, combined, iv.size, cipherBytes.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptFromVault(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        if (combined.size <= 12) return ""
        val iv = combined.copyOfRange(0, 12)
        val cipherBytes = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateVaultKey(), GCMParameterSpec(128, iv))
        val plainBytes = cipher.doFinal(cipherBytes)
        return String(plainBytes, Charsets.UTF_8)
    }

    private fun tryInstallWithPackageInstallerSession(apkFile: File): Boolean {
        return try {
            val packageInstaller = applicationContext.packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            params.setAppPackageName(applicationContext.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Permite actualizar automáticamente sin pedir confirmación cuando esta app es la instaladora
                params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }

            val sessionId = packageInstaller.createSession(params)
            val session = packageInstaller.openSession(sessionId)

            FileInputStream(apkFile).use { input ->
                session.openWrite("NovaMusic_Update", 0, apkFile.length()).use { output ->
                    val buffer = ByteArray(65536)
                    var bytesRead: Int
                    while (input.read(buffer).also { bytesRead = it } != -1) {
                        output.write(buffer, 0, bytesRead)
                    }
                    session.fsync(output)
                }
            }

            val callbackIntent = Intent(applicationContext, UpdateInstallReceiver::class.java)
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pendingIntent = PendingIntent.getBroadcast(
                applicationContext,
                sessionId,
                callbackIntent,
                flags
            )
            session.commit(pendingIntent.intentSender)
            session.close()
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun launchStandardApkInstaller(file: File) {
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION
        }
        startActivity(intent)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelId = "com.ajgm1.music.channel.audio.v6"
            val channelName = "Reproductor Nova Music"
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            try {
                notificationManager.deleteNotificationChannel("com.ajgm1.music.channel.audio")
                notificationManager.deleteNotificationChannel("com.ajgm1.music.channel.audio.v2")
                notificationManager.deleteNotificationChannel("com.ajgm1.music.channel.audio.v3")
                notificationManager.deleteNotificationChannel("com.ajgm1.music.channel.audio.v4")
                notificationManager.deleteNotificationChannel("com.ajgm1.music.channel.audio.v5")
            } catch (e: Exception) {
                // Ignore
            }

            val channel = NotificationChannel(
                channelId,
                channelName,
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Controles de reproducción multimedia"
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            }
            notificationManager.createNotificationChannel(channel)
        }
    }
}
