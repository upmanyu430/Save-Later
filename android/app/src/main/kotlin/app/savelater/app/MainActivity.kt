package app.savelater.app

import android.app.UiModeManager
import android.content.Context
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "app.savelater/app_control"

    private fun readSavedDarkMode(): Boolean {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getBoolean("flutter.darkMode", false)
    }

    private fun syncApplicationNightMode(isDarkMode: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val uiModeManager = getSystemService(UiModeManager::class.java)
            val targetMode = if (isDarkMode) {
                UiModeManager.MODE_NIGHT_YES
            } else {
                UiModeManager.MODE_NIGHT_NO
            }
            uiModeManager?.setApplicationNightMode(targetMode)
        }
    }

    private fun applyWindowAppearance(isDarkMode: Boolean) {
        val bgColor = if (isDarkMode) 0xFF161513.toInt() else 0xFFF4F0EB.toInt()
        window.setBackgroundDrawable(ColorDrawable(bgColor))
        val insetsController = WindowInsetsControllerCompat(window, window.decorView)
        insetsController.isAppearanceLightStatusBars = !isDarkMode
        insetsController.isAppearanceLightNavigationBars = !isDarkMode
    }

    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        } ?: return

        val activeMode = currentDisplay.mode
        val bestMode = currentDisplay.supportedModes
            .filter {
                it.physicalWidth == activeMode.physicalWidth &&
                    it.physicalHeight == activeMode.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return

        if (window.attributes.preferredDisplayModeId != bestMode.modeId) {
            val params = window.attributes
            params.preferredDisplayModeId = bestMode.modeId
            window.attributes = params
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val isDarkMode = readSavedDarkMode()
        syncApplicationNightMode(isDarkMode)
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        applyWindowAppearance(isDarkMode)
        enableHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighRefreshRate()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "returnToPreviousApp" -> {
                    val moved = moveTaskToBack(true)
                    if (!moved) {
                        finish()
                    }
                    result.success(true)
                }
                "setAppNightMode" -> {
                    val isDarkMode = call.argument<Boolean>("darkMode") ?: false
                    syncApplicationNightMode(isDarkMode)
                    applyWindowAppearance(isDarkMode)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
