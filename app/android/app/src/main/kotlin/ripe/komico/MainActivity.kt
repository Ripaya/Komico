package ripe.komico

import android.content.Intent
import android.net.Uri
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import ripe.komico.mihon.MihonBridgePlugin
import ripe.komico.passkey.PasskeyManagerPlugin

class MainActivity : FlutterFragmentActivity() {
    private var mihonBridgePlugin: MihonBridgePlugin? = null
    private var passkeyManagerPlugin: PasskeyManagerPlugin? = null

    private var volumeKeyEventSink: EventChannel.EventSink? = null
    private var interceptVolumeKeys: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        mihonBridgePlugin = MihonBridgePlugin(applicationContext, this).also {
            it.register(messenger)
        }

        passkeyManagerPlugin = PasskeyManagerPlugin(this).also {
            it.register(messenger)
        }

        // Volume key control channel for the full-screen Reader.
        EventChannel(messenger, "ripe.komico/volume_keys").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    volumeKeyEventSink = events
                    interceptVolumeKeys = true
                }

                override fun onCancel(arguments: Any?) {
                    volumeKeyEventSink = null
                    interceptVolumeKeys = false
                }
            },
        )

        MethodChannel(messenger, "ripe.komico/device_controls").setMethodCallHandler { call, result ->
            when (call.method) {
                "setVolumeKeyIntercept" -> {
                    interceptVolumeKeys = call.argument<Boolean>("enabled") ?: false
                    result.success(true)
                }
                "openUrl" -> {
                    val url = call.argument<String>("url")?.trim()
                    val parsed = url?.let { runCatching { Uri.parse(it) }.getOrNull() }
                    val scheme = parsed?.scheme?.lowercase()
                    if (url.isNullOrBlank() || parsed == null || (scheme != "http" && scheme != "https")) {
                        result.error("INVALID_URL", "A valid http/https url is required", null)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, parsed).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Throwable) {
                            result.error("OPEN_URL_ERROR", e.message ?: "No application available to open URL", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (interceptVolumeKeys && volumeKeyEventSink != null) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    volumeKeyEventSink?.success("up")
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    volumeKeyEventSink?.success("down")
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onDestroy() {
        mihonBridgePlugin?.dispose()
        passkeyManagerPlugin?.dispose()
        super.onDestroy()
    }
}
