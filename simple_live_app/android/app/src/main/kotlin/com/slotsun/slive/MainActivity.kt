package com.slotsun.slive

import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var playbackChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "slive/login", LoginViewFactory(messenger)
        )
        val channel = MethodChannel(messenger, "slive/playback")
        playbackChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method != "setActive") {
                result.notImplemented()
            } else {
                result.success(when (call.arguments) {
                    true -> PlaybackService.start(this, channel)
                    false -> PlaybackService.stop(this, channel)
                    else -> false
                })
            }
        }
    }

    internal val isVisibleForPlayback: Boolean
        get() = !isFinishing && !isDestroyed && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        playbackChannel?.let { channel ->
            channel.setMethodCallHandler(null)
            PlaybackService.stop(this, channel)
        }
        playbackChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
