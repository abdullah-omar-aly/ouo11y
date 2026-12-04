package dev.ouo.ouo11y_flutter

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.mockito.Mockito
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/*
 * Unit tests of the Kotlin half. Run them from `example/android/` with
 * `./gradlew :ouo11y_flutter:testDebugUnitTest` once the example app has been built.
 */
internal class Ouo11yFlutterPluginTest {
    @Test
    fun storageDirectory_isCreatedUnderTheNoBackupDirectory() {
        val noBackup = Files.createTempDirectory("ouo").toFile()

        val path = Ouo11yFlutterPlugin.storageDirectory(noBackup)

        assertEquals(File(noBackup, "ouo/flutter").path, path)
        assertTrue(File(path!!).isDirectory)
    }

    @Test
    fun storageDirectory_isNullWhenItCannotBeCreated() {
        val notADirectory = Files.createTempFile("ouo", ".txt").toFile()

        assertNull(Ouo11yFlutterPlugin.storageDirectory(notADirectory))
    }

    @Test
    fun deviceInfo_onAPhone() {
        val info =
            Ouo11yFlutterPlugin.deviceInfo(
                model = "Pixel 8",
                manufacturer = "Google",
                release = "15",
                fingerprint = "google/shiba/shiba:15/AP3A/1:user/release-keys",
                hardware = "shiba",
                product = "shiba",
            )

        assertEquals(
            mapOf<String, Any>("osName" to "Android", "osVersion" to "15", "model" to "Pixel 8", "manufacturer" to "Google"),
            info,
        )
    }

    @Test
    fun deviceInfo_onTheEmulator() {
        val info =
            Ouo11yFlutterPlugin.deviceInfo(
                model = "sdk_gphone64_arm64",
                manufacturer = "Google",
                release = "16",
                fingerprint = "google/sdk_gphone64_arm64/emu64a:16/BP22/1:userdebug/dev-keys",
                hardware = "ranchu",
                product = "sdk_gphone64_arm64",
            )

        assertEquals(true, info["simulator"])
    }

    @Test
    fun deviceInfo_leavesOutWhatIsMissing() {
        val info = Ouo11yFlutterPlugin.deviceInfo(null, "", null, null, null, null)

        assertEquals(mapOf<String, Any>("osName" to "Android"), info)
    }

    @Test
    fun unknownMethod_isNotImplemented() {
        val result: MethodChannel.Result = Mockito.mock(MethodChannel.Result::class.java)

        Ouo11yFlutterPlugin().onMethodCall(MethodCall("nope", null), result)

        Mockito.verify(result).notImplemented()
    }
}
