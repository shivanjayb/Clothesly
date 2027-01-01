package io.github.shivanjayb.clothesly

import android.graphics.Bitmap
import android.graphics.PointF
import android.util.Log
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceContour
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.pose.Pose
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseLandmark
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.SegmentationMask
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Finds the points of a face, or the outline of a body, with ML Kit's bundled
 * models. Everything runs on the phone. Dart turns the points into shapes.
 */
class PhotoAnalysis : MethodChannel.MethodCallHandler {
    private val worker = Executors.newCachedThreadPool() // its thread ends after a minute without work

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        if (rgba == null || width <= 0 || height <= 0 || rgba.size < width * height * 4) {
            return result.error("photo", "No photo", null)
        }
        try {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba, 0, width * height * 4))
            val image = InputImage.fromBitmap(bitmap, 0)
            val work = when (call.method) {
                "face" -> face(image)
                "body" -> body(image, width, height)
                else -> return result.notImplemented()
            }
            work.addOnSuccessListener { result.success(it) }
                .addOnFailureListener { failed(it, result) }
                .addOnCompleteListener { bitmap.recycle() }
        } catch (e: Throwable) { // too little memory is an Error, and must not close the app
            failed(e, result)
        }
    }

    /** The phone's log says why, because the page only says that it didn't work. Nothing of the photo is in it. */
    private fun failed(e: Throwable, result: MethodChannel.Result) {
        Log.w("Clothesly", "Couldn't read a face or body photo", e)
        result.error("photo", "${e.javaClass.simpleName}: ${e.message}", null)
    }

    private fun face(image: InputImage): Task<Map<String, Any>> {
        // With contours on, ML Kit reports one face only, so count them separately.
        val counter = FaceDetection.getClient()
        val reader = FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                .setContourMode(FaceDetectorOptions.CONTOUR_MODE_ALL)
                .build(),
        )
        // One after the other: run together, they sometimes return a face without its outline.
        val read = reader.process(image)
        val counted = read.continueWithTask { counter.process(image) }
        return Tasks.whenAll(read, counted).continueWith { done ->
            counter.close()
            reader.close()
            done.exception?.let { throw it }
            val face = read.result.maxWithOrNull(
                compareBy({ it.getContour(FaceContour.FACE) != null }, { it.boundingBox.width() }),
            ) ?: return@continueWith mapOf<String, Any>("count" to 0)
            // People far behind don't count.
            val others = counted.result.count { it.boundingBox.width() * 2 > face.boundingBox.width() }
            mapOf(
                "count" to maxOf(1, others),
                "contour" to face.points(FaceContour.FACE),
                "leftBrow" to face.points(FaceContour.LEFT_EYEBROW_TOP, FaceContour.LEFT_EYEBROW_BOTTOM),
                "rightBrow" to face.points(FaceContour.RIGHT_EYEBROW_TOP, FaceContour.RIGHT_EYEBROW_BOTTOM),
                "lips" to face.points(FaceContour.UPPER_LIP_TOP, FaceContour.LOWER_LIP_BOTTOM),
                "leftEye" to face.points(FaceContour.LEFT_EYE),
                "rightEye" to face.points(FaceContour.RIGHT_EYE),
            )
        }
    }

    private fun Face.points(vararg types: Int): List<Double> =
        types.flatMap { getContour(it)?.points.orEmpty() }.flatMap { listOf(it.x.toDouble(), it.y.toDouble()) }

    private fun body(image: InputImage, width: Int, height: Int): Task<Map<String, Any>> {
        val joints = PoseDetection.getClient(
            PoseDetectorOptions.Builder().setDetectorMode(PoseDetectorOptions.SINGLE_IMAGE_MODE).build(),
        )
        val cutter = Segmentation.getClient(
            SelfieSegmenterOptions.Builder().setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE).build(),
        )
        val posed = joints.process(image)
        val cut = cutter.process(image)
        // Off the screen's thread: the outline has a number for each of the photo's million points.
        return Tasks.whenAll(posed, cut).continueWith(worker) { done ->
            joints.close()
            cutter.close()
            done.exception?.let { throw it }
            outline(posed.result, cut.result, width, height)
        }
    }

    private fun outline(pose: Pose, mask: SegmentationMask, width: Int, height: Int): Map<String, Any> {
        fun joint(type: Int): List<Double> {
            val mark = pose.getPoseLandmark(type)
            if (mark == null || mark.inFrameLikelihood < 0.5f) return emptyList()
            val at: PointF = mark.position
            return listOf(at.x.toDouble() / width, at.y.toDouble() / height)
        }

        val sure = mask.buffer
        sure.rewind()
        val bytes = ByteArray(mask.width * mask.height) { (sure.float * 255).toInt().toByte() }
        return mapOf(
            "leftShoulder" to joint(PoseLandmark.LEFT_SHOULDER),
            "rightShoulder" to joint(PoseLandmark.RIGHT_SHOULDER),
            "leftHip" to joint(PoseLandmark.LEFT_HIP),
            "rightHip" to joint(PoseLandmark.RIGHT_HIP),
            "arms" to joint(PoseLandmark.LEFT_ELBOW) + joint(PoseLandmark.RIGHT_ELBOW) +
                joint(PoseLandmark.LEFT_WRIST) + joint(PoseLandmark.RIGHT_WRIST),
            "mask" to bytes,
            "maskWidth" to mask.width,
            "maskHeight" to mask.height,
        )
    }

    companion object {
        const val CHANNEL = "clothesly/photo_analysis"
    }
}
