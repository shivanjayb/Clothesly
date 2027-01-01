package io.github.shivanjayb.clothesly

import android.content.res.AssetManager
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import org.tensorflow.lite.Interpreter
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/**
 * Runs the models in assets/garments, which find clothes in a photo: numbers
 * in, numbers out. What the numbers mean is decided in garment_reader_find.dart.
 */
class GarmentModels(private val assets: AssetManager) : MethodChannel.MethodCallHandler {
    private val loaded = LinkedHashMap<String, Interpreter>(4, 0.75f, true) // the one used last stands last
    private var closed = false

    // One call at a time, on a thread of Flutter's own and never the screen's.
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "run" -> result.success(run(call.argument("model")!!, call.argument("input")!!))
                "rest" -> {
                    rest()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Throwable) { // too little memory is an Error, and must not close the app
            Log.w("Clothesly", "Couldn't run a model", e)
            result.error("garments", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    @Synchronized
    private fun rest() {
        loaded.values.forEach { it.close() }
        loaded.clear()
    }

    /** The screen is gone, and with it whoever would have called "rest". */
    fun close() {
        // Waits for a model that is still running, so not on the screen's thread.
        Thread {
            synchronized(this) {
                closed = true
                rest()
            }
        }.start()
    }

    @Synchronized
    private fun run(name: String, input: FloatArray): FloatArray {
        check(!closed) { "closed" }
        // All four take about 190 MB and two at most 130. Loading one again is quick.
        if (name !in loaded && loaded.size > 1) loaded.remove(loaded.keys.first())?.close()
        val model = loaded.getOrPut(name) { load(name) }
        val into = floats(input.size)
        into.asFloatBuffer().put(input)
        // The pose model also gives an outline and a second set of points.
        val wanted = (0 until model.outputTensorCount)
            .filter { name != "pose" || model.getOutputTensor(it).name() in setOf("Identity", "Identity_1") }
            .sortedBy { model.getOutputTensor(it).name() }
        val out = wanted.associateWith { floats(model.getOutputTensor(it).numElements()) }
        model.runForMultipleInputsOutputs(arrayOf<Any>(into), out)
        val all = FloatArray(out.values.sumOf { it.capacity() / 4 })
        var at = 0
        for (i in wanted) {
            val part = out.getValue(i).apply { rewind() }.asFloatBuffer()
            val n = part.remaining()
            part.get(all, at, n)
            at += n
        }
        return all
    }

    /** Read straight from the app's file, so it takes no extra memory. */
    private fun load(name: String): Interpreter {
        val file = assets.openFd("garments/$name.tflite").use { fd ->
            FileInputStream(fd.fileDescriptor).channel.use {
                it.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
            }
        }
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
        return Interpreter(file, Interpreter.Options().setNumThreads(threads))
    }

    private fun floats(n: Int) = ByteBuffer.allocateDirect(n * 4).order(ByteOrder.nativeOrder())

    companion object {
        private const val CHANNEL = "clothesly/garments"

        fun listen(messenger: BinaryMessenger, assets: AssetManager) = GarmentModels(assets).also {
            MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
                .setMethodCallHandler(it)
        }
    }
}
