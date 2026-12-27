package io.github.shivanjayb.clothesly

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var reminder: ReminderChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, PhotoAnalysis.CHANNEL).setMethodCallHandler(PhotoAnalysis())
        GarmentModels.listen(messenger, assets)
        reminder = ReminderChannel(this, MethodChannel(messenger, ReminderChannel.CHANNEL))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        reminder?.onIntent(intent)
    }

    override fun onRequestPermissionsResult(request: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(request, permissions, results)
        reminder?.onAnswer(request)
    }
}
