package dev.ouo.ouo11y_flutter

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import kotlin.concurrent.thread

/**
 * The native half of `ouo11y_flutter`. The Dart side asks it, over the `ouo11y_flutter` channel,
 * for what Dart cannot reach on its own.
 */
class Ouo11yFlutterPlugin :
    FlutterPlugin,
    MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var context: Context? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "ouo11y_flutter")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: Result
    ) {
        when (call.method) {
            "storageDirectory" -> {
                val ctx = context ?: return result.success(null)
                // Disk work off the main thread (spec ERR-4); Flutter takes the answer on the main thread.
                thread(name = "ouo-storage") {
                    val path = runCatching { storageDirectory(ctx.noBackupFilesDir) }.getOrNull()
                    Handler(Looper.getMainLooper()).post { result.success(path) }
                }
            }
            "deviceInfo" ->
                result.success(
                    deviceInfo(
                        model = Build.MODEL,
                        manufacturer = Build.MANUFACTURER,
                        release = Build.VERSION.RELEASE,
                        fingerprint = Build.FINGERPRINT,
                        hardware = Build.HARDWARE,
                        product = Build.PRODUCT,
                    ),
                )
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        context = null
    }

    companion object {
        /**
         * What Dart cannot read about the device, for the resource (docs/specs/mobile-sdk.md
         * rule 3): `Build.MODEL` and `Build.MANUFACTURER`, as `@ouo11y/react-native` reads them on
         * Android, and the OS release (`14`); Dart's own OS version is the Linux kernel's. Missing
         * values are left out; `simulator` only on an emulator.
         */
        internal fun deviceInfo(
            model: String?,
            manufacturer: String?,
            release: String?,
            fingerprint: String?,
            hardware: String?,
            product: String?,
        ): Map<String, Any> =
            buildMap {
                put("osName", "Android")
                release?.takeIf { it.isNotEmpty() }?.let { put("osVersion", it) }
                model?.takeIf { it.isNotEmpty() }?.let { put("model", it) }
                manufacturer?.takeIf { it.isNotEmpty() }?.let { put("manufacturer", it) }
                if (isEmulator(fingerprint, hardware, product, model)) put("simulator", true)
            }

        /** The usual signs of the Android emulator in `Build`. */
        internal fun isEmulator(
            fingerprint: String?,
            hardware: String?,
            product: String?,
            model: String?,
        ): Boolean {
            val f = fingerprint.orEmpty()
            val h = hardware.orEmpty()
            val p = product.orEmpty()
            val m = model.orEmpty()
            return f.startsWith("generic") ||
                f.contains("emulator") ||
                h == "goldfish" ||
                h == "ranchu" ||
                p.startsWith("sdk") ||
                p.contains("_sdk_") ||
                m.contains("Emulator") ||
                m.contains("Android SDK built for")
        }

        /**
         * `<noBackupFilesDir>/ouo/flutter`, created: the app's no-backup files directory is never
         * in a backup, so a restored backup does not carry this device's queued requests or
         * session to another device. Null when it cannot be created.
         */
        internal fun storageDirectory(noBackupFilesDir: File): String? =
            try {
                File(noBackupFilesDir, "ouo/flutter")
                    .apply { mkdirs() }
                    .takeIf { it.isDirectory }
                    ?.path
            } catch (e: Exception) {
                null
            }
    }
}
