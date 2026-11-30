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
    fun unknownMethod_isNotImplemented() {
        val result: MethodChannel.Result = Mockito.mock(MethodChannel.Result::class.java)

        Ouo11yFlutterPlugin().onMethodCall(MethodCall("nope", null), result)

        Mockito.verify(result).notImplemented()
    }
}
