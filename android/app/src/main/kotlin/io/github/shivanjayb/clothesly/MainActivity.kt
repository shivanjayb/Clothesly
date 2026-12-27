package io.github.shivanjayb.clothesly

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PhotoAnalysis.CHANNEL)
            .setMethodCallHandler(PhotoAnalysis())
        GarmentModels.listen(flutterEngine.dartExecutor.binaryMessenger, assets)
    }
}
