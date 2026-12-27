package io.github.shivanjayb.clothesly

import android.app.Application
import android.graphics.Bitmap
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements

/** What the app hears when a phone can't read a photo. Reading itself needs a device (integration_test). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 36], application = Application::class)
class PhotosTest {
    private class Reply : MethodChannel.Result {
        var said = ""
        override fun success(result: Any?) { said += "success" }
        override fun error(code: String, message: String?, details: Any?) { said += code }
        override fun notImplemented() { said += "not implemented" }
    }

    /** A phone with no memory left for the photo. */
    @Implements(Bitmap::class)
    class FullPhone {
        companion object {
            @JvmStatic
            @Implementation
            @Suppress("UNUSED_PARAMETER")
            fun createBitmap(width: Int, height: Int, config: Bitmap.Config): Bitmap = throw OutOfMemoryError()
        }
    }

    @Test
    @Config(shadows = [FullPhone::class])
    fun `too little memory for a photo is an answer, not a crash`() {
        val reply = Reply()
        PhotoAnalysis().onMethodCall(MethodCall("face", mapOf("rgba" to ByteArray(16), "width" to 2, "height" to 2)), reply)
        assertEquals("photo", reply.said)
    }

    @Test
    fun `a phone that can't run the models says so each time`() {
        val models = GarmentModels(RuntimeEnvironment.getApplication().assets) // this computer has no Android library
        for (name in listOf("wear", "pose", "touch", "kind")) {
            val reply = Reply()
            models.onMethodCall(MethodCall("run", mapOf("model" to name, "input" to FloatArray(4))), reply)
            assertEquals("garments", reply.said)
        }
        val rested = Reply()
        models.onMethodCall(MethodCall("rest", null), rested)
        assertEquals("success", rested.said)
    }
}
