package com.example.gingaf

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gingaf/launch")
            .setMethodCallHandler { call, result ->
                if (call.method == "getInitialLaunch") {
                    val payload = HashMap<String, String>()
                    intent?.getStringExtra("GINGA_CONFIG")?.let {
                        if (it.isNotEmpty()) payload["GINGA_CONFIG"] = it
                    }
                    intent?.getStringExtra("GINGA_APP")?.let {
                        if (it.isNotEmpty()) payload["GINGA_APP"] = it
                    }
                    intent?.dataString?.let {
                        if (it.isNotEmpty()) payload["uri"] = it
                    }
                    result.success(payload)
                } else {
                    result.notImplemented()
                }
            }
    }
}
