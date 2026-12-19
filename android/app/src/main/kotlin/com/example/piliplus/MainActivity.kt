package com.example.piliplus

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import com.example.piliplus.yubagu.YubaguLocalOnnx
import com.example.piliplus.yubagu.YubaguOrtLoader
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val yubaguAiExecutor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "YubaguAiChannel").apply { isDaemon = true }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        YubaguLocalOnnx.appContext = applicationContext
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            YUBAGU_AI_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "markAiUser" -> yubaguAiExecutor.execute {
                    val mid = (call.argument<Number>("mid") ?: 0).toLong()
                    val name = call.argument<String>("authorName").orEmpty()
                    val sample = call.argument<String>("sampleMessage").orEmpty()
                    val bundle = AndroidHelper.yubaguAiMark(mid, name, sample)
                    val map = hashMapOf<String, Any?>(
                        "ready" to (bundle?.getBoolean("ready", false) == true),
                        "blocked_uids" to (bundle?.getLongArray("blocked_uids")?.toList() ?: emptyList<Long>()),
                    )
                    runOnUiThread { result.success(map) }
                }
                "unmarkAiUser" -> yubaguAiExecutor.execute {
                    val mid = (call.argument<Number>("mid") ?: 0).toLong()
                    val bundle = AndroidHelper.yubaguAiUnmark(mid)
                    val map = hashMapOf<String, Any?>(
                        "ready" to (bundle?.getBoolean("ready", false) == true),
                        "blocked_uids" to (bundle?.getLongArray("blocked_uids")?.toList() ?: emptyList<Long>()),
                    )
                    runOnUiThread { result.success(map) }
                }
                "optOutSharedUser" -> yubaguAiExecutor.execute {
                    val mid = (call.argument<Number>("mid") ?: 0).toLong()
                    val bundle = AndroidHelper.yubaguAiOptOut(mid)
                    val map = hashMapOf<String, Any?>(
                        "ready" to (bundle?.getBoolean("ready", false) == true),
                        "blocked_uids" to (bundle?.getLongArray("blocked_uids")?.toList() ?: emptyList<Long>()),
                    )
                    runOnUiThread { result.success(map) }
                }
                "getSettings" -> yubaguAiExecutor.execute {
                    val bundle = AndroidHelper.yubaguAiSettings()
                    val map = if (bundle == null) {
                        null
                    } else {
                        hashMapOf<String, Any?>(
                            "ready" to bundle.getBoolean("ready", false),
                            "enabled" to bundle.getBoolean("enabled", true),
                            "detection_mode" to bundle.getString("detection_mode"),
                            "sub_reply_mode" to bundle.getString("sub_reply_mode"),
                            "protect_pinned" to bundle.getBoolean("protect_pinned", true),
                            "heuristic_threshold" to bundle.getFloat("heuristic_threshold", 3.0f).toDouble(),
                            "high_like_protect" to bundle.getInt("high_like_protect", 200),
                            "ai_threshold" to bundle.getFloat("ai_threshold", 0.75f).toDouble(),
                            "ai_gray_min_score" to bundle.getFloat("ai_gray_min_score", -1.8f).toDouble(),
                            "ai_min_length" to bundle.getInt("ai_min_length", 6),
                            "account_risk_enabled" to bundle.getBoolean("account_risk_enabled", true),
                            "blocked_uids" to (bundle.getLongArray("blocked_uids")?.toList() ?: emptyList<Long>()),
                        )
                    }
                    runOnUiThread { result.success(map) }
                }
                "status" -> yubaguAiExecutor.execute {
                    val ready = AndroidHelper.yubaguAiStatus()
                    runOnUiThread { result.success(ready) }
                }
                "scoreBatch" -> {
                    val inputs = call.argument<List<String>>("inputs").orEmpty()
                    yubaguAiExecutor.execute {
                        val probs = AndroidHelper.yubaguAiScoreBatch(inputs)
                        runOnUiThread {
                            result.success(probs?.map { it.toDouble() })
                        }
                    }
                }
                "deviceAbi" -> result.success(YubaguOrtLoader.preferredAbi())
                "localStatus" -> {
                    val modelDir = call.argument<String>("modelDir")
                    yubaguAiExecutor.execute {
                        val ready = YubaguLocalOnnx.isReady(modelDir)
                        runOnUiThread { result.success(ready) }
                    }
                }
                "localScoreBatch" -> {
                    val inputs = call.argument<List<String>>("inputs").orEmpty()
                    val modelDir = call.argument<String>("modelDir")
                    yubaguAiExecutor.execute {
                        val probs = YubaguLocalOnnx.predictBatch(modelDir, inputs)
                        runOnUiThread {
                            result.success(probs?.map { it.toDouble() })
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
    }

    companion object {
        const val YUBAGU_AI_CHANNEL = "com.example.piliplus/yubagu_ai"
    }
}
