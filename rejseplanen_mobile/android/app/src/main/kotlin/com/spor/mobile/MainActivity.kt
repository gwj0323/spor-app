package com.spor.mobile

import android.Manifest
import android.content.ContentUris
import android.content.pm.PackageManager
import android.provider.CalendarContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Also lets the Dart side (DeviceCalendar) read upcoming calendar events. */
class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.spor.mobile/calendar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(canReadCalendar())
                    "requestPermission" -> askForCalendar(result)
                    "events" -> {
                        val from = call.argument<Number>("from")?.toLong()
                        val to = call.argument<Number>("to")?.toLong()
                        if (from == null || to == null || !canReadCalendar()) {
                            result.success(emptyList<Map<String, Any?>>())
                        } else {
                            readEvents(from, to, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun canReadCalendar() =
        checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    private fun askForCalendar(result: MethodChannel.Result) {
        if (canReadCalendar()) {
            result.success(true)
        } else if (pendingPermission != null) {
            result.success(false)
        } else {
            pendingPermission = result
            requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), CALENDAR_REQUEST)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CALENDAR_REQUEST) {
            pendingPermission?.success(canReadCalendar())
            pendingPermission = null
        }
    }

    private fun readEvents(from: Long, to: Long, result: MethodChannel.Result) {
        thread {
            val rows = mutableListOf<Map<String, Any?>>()
            try {
                val uri = CalendarContract.Instances.CONTENT_URI.buildUpon()
                    .also { ContentUris.appendId(it, from) }
                    .also { ContentUris.appendId(it, to) }
                    .build()
                contentResolver.query(
                    uri,
                    arrayOf(
                        CalendarContract.Instances.TITLE,
                        CalendarContract.Instances.EVENT_LOCATION,
                        CalendarContract.Instances.BEGIN,
                    ),
                    "${CalendarContract.Instances.ALL_DAY} = 0 AND ${CalendarContract.Instances.VISIBLE} = 1" +
                        " AND ${CalendarContract.Instances.SELF_ATTENDEE_STATUS} != " +
                        CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED,
                    null,
                    "${CalendarContract.Instances.BEGIN} ASC",
                )?.use { c ->
                    while (c.moveToNext() && rows.size < 50) {
                        rows.add(mapOf("title" to c.getString(0), "place" to c.getString(1), "start" to c.getLong(2)))
                    }
                }
                runOnUiThread { result.success(rows) }
            } catch (e: RuntimeException) {
                runOnUiThread { result.error("read_failed", e.javaClass.simpleName, null) }
            }
        }
    }

    private companion object {
        const val CALENDAR_REQUEST = 4711
    }
}
