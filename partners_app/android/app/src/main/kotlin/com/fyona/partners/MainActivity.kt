package com.fyona.partners

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ApkInstaller.CHANNEL)
        ApkInstaller.events = ch
        ch.setMethodCallHandler { call, result -> ApkInstaller.handle(this, call.method, call.arguments, result) }
    }
}
