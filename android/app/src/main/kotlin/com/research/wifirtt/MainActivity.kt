package com.research.wifirtt

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var rttBridge: RttBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        rttBridge = RttBridge(applicationContext).also { bridge ->
            bridge.attach(flutterEngine.dartExecutor.binaryMessenger)
        }
    }

    override fun onDestroy() {
        rttBridge?.dispose()
        rttBridge = null
        super.onDestroy()
    }
}
