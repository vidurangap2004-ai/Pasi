package com.viduranga.mylifeos

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CallLog
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viduranga.mylifeos/calls")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCallLog" -> {
                        if (ContextCompat.checkSelfPermission(
                                this, Manifest.permission.READ_CALL_LOG
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.READ_CALL_LOG,
                                    Manifest.permission.READ_CONTACTS
                                ),
                                4101
                            )
                        } else {
                            result.success(readCallLog())
                        }
                    }
                    "dial" -> {
                        val number = call.argument<String>("number") ?: ""
                        startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
                        result.success(true)
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        result.success(true)
                    }
                    "openSettings" -> {
                        val action = call.argument<String>("action") ?: ""
                        try {
                            startActivity(Intent(action))
                            result.success(true)
                        } catch (e: Exception) {
                            startActivity(Intent(android.provider.Settings.ACTION_SETTINGS))
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4101) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) pendingResult?.success(readCallLog())
            else pendingResult?.error("PERMISSION_DENIED", "Call log permission denied", null)
            pendingResult = null
        }
    }

    private fun readCallLog(): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val projection = arrayOf(
            CallLog.Calls.CACHED_NAME, CallLog.Calls.NUMBER, CallLog.Calls.TYPE,
            CallLog.Calls.DATE, CallLog.Calls.DURATION, CallLog.Calls.GEOCODED_LOCATION
        )
        contentResolver.query(
            CallLog.Calls.CONTENT_URI, projection, null, null,
            CallLog.Calls.DATE + " DESC"
        )?.use { cursor ->
            var count = 0
            while (cursor.moveToNext() && count < 300) {
                out.add(mapOf(
                    "name" to cursor.getString(0),
                    "number" to cursor.getString(1),
                    "type" to cursor.getInt(2),
                    "date" to cursor.getLong(3),
                    "duration" to cursor.getLong(4),
                    "location" to cursor.getString(5)
                ))
                count++
            }
        }
        return out
    }
}
