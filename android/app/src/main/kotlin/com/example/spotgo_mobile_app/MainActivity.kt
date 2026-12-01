package com.example.spotgo_mobile_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.os.ext.SdkExtensions
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pendingPlanPicker: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerCatalogCache(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spotgo/admin-navigation")
            .setMethodCallHandler { call, result ->
                if (call.method == "background") {
                    moveTaskToBack(true)
                    result.success(null)
                } else result.notImplemented()
            }
        val settings = getSharedPreferences("spotgo_admin_preferences", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spotgo/admin-preferences")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getLanguage" -> result.success(settings.getString("language", null))
                    "setLanguage" -> {
                        val locale = call.arguments as? String
                        if (locale == "en-US" || locale == "es-419") {
                            settings.edit().putString("language", locale).apply()
                            result.success(null)
                        } else result.error("INVALID_LANGUAGE", "Unsupported language", null)
                    }
                    else -> result.notImplemented()
                }
            }
        val floorPlanPreferences = getSharedPreferences("spotgo_floor_plan", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spotgo/floor-plan")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasConsent" -> result.success(floorPlanPreferences.getBoolean("picker_consent", false))
                    "saveConsent" -> {
                        floorPlanPreferences.edit().putBoolean("picker_consent", true).apply()
                        result.success(null)
                    }
                    "chooseImage" -> {
                        when {
                            pendingPlanPicker != null -> result.error("BUSY", "The file picker is already open.", null)
                            !floorPlanPreferences.getBoolean("picker_consent", false) -> result.error("CONSENT_REQUIRED", "Confirm file picker access first.", null)
                            else -> {
                                pendingPlanPicker = result
                                launchPlanPicker(call.argument<String>("source") == "photos")
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchPlanPicker(photos: Boolean) {
        try {
            openPlanPicker(photos)
        } catch (_: ActivityNotFoundException) {
            val result = pendingPlanPicker
            pendingPlanPicker = null
            result?.error("PICK_FAILED", "No file picker is available on this device.", null)
        } catch (_: SecurityException) {
            val result = pendingPlanPicker
            pendingPlanPicker = null
            result?.error("PICK_FAILED", "Android could not open the picker.", null)
        }
    }

    private fun openPlanPicker(photos: Boolean) {
        if (photos) {
            val hasPhotoPicker = Build.VERSION.SDK_INT >= 33 ||
                (Build.VERSION.SDK_INT >= 30 && SdkExtensions.getExtensionVersion(Build.VERSION_CODES.R) >= 2)
            val photoIntent = if (hasPhotoPicker) {
                Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*")
            } else {
                Intent(Intent.ACTION_GET_CONTENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/png", "image/jpeg"))
                }
            }
            try {
                startActivityForResult(photoIntent, PICK_PLAN)
                return
            } catch (_: ActivityNotFoundException) {
                // The file picker is available on devices without a photo picker.
            }
        }
        val fileIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/png", "image/jpeg"))
        }
        startActivityForResult(fileIntent, PICK_PLAN)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_PLAN) return
        val result = pendingPlanPicker ?: return
        pendingPlanPicker = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val buffer = ByteArray(8192)
                    val output = ByteArrayOutputStream()
                    var count = input.read(buffer)
                    while (count != -1) {
                        if (output.size() + count > MAX_BYTES) {
                            throw IllegalArgumentException("Choose an image up to 10 MB.")
                        }
                        output.write(buffer, 0, count)
                        count = input.read(buffer)
                    }
                    output.toByteArray()
                } ?: error("Could not read the file.")
                runOnUiThread { result.success(bytes) }
            } catch (error: Exception) {
                val message = if (error is IllegalArgumentException) error.message else "Could not read the floor plan."
                runOnUiThread { result.error("READ_FAILED", message, null) }
            }
        }.start()
    }

    private companion object {
        const val PICK_PLAN = 431
        const val MAX_BYTES = 10 * 1024 * 1024
    }
}
