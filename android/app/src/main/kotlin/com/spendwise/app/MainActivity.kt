package com.spendwise.app

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import android.graphics.drawable.Drawable
import android.provider.DocumentsContract
import android.provider.Settings
import android.view.WindowManager
import android.service.notification.NotificationListenerService
import androidx.activity.result.contract.ActivityResultContracts
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import kotlin.concurrent.thread
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

// FlutterFragmentActivity, not FlutterActivity: BiometricPrompt is shown
// through the AndroidX fragment manager, which a plain FlutterActivity does
// not have. Everything else about the embedding is unchanged.
class MainActivity : FlutterFragmentActivity() {
    private var notificationTaskQueue: BinaryMessenger.TaskQueue? = null
    private var incoming: MethodChannel? = null

    /// Whoever asked to be allowed to notify, until Android has an answer.
    private var asking: MethodChannel.Result? = null

    private var pendingSave: Pair<File, MethodChannel.Result>? = null
    private val chooseDocument = registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri -> finishSave(uri) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // This channel does SQLite and PackageManager/icon work that must not run on the
        // main thread: a prior version blocked here (e.g. a synchronous manual-scan wait),
        // freezing the UI and producing ANRs. A background TaskQueue keeps every call off
        // the main thread while preserving the normal async result contract on the Dart side.
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val taskQueue = messenger.makeBackgroundTaskQueue()
        notificationTaskQueue = taskQueue
        MethodChannel(
            messenger,
            NOTIFICATION_CHANNEL,
            StandardMethodCodec.INSTANCE,
            taskQueue,
        ).setMethodCallHandler(::handleNotificationMethod)

        // No background queue here: a publish is a SharedPreferences write
        // plus drawing a small bitmap, nowhere near the SQLite and
        // PackageManager work above that justified moving off the main
        // thread.
        MethodChannel(messenger, WIDGET_CHANNEL).setMethodCallHandler(::handleWidgetMethod)
        MethodChannel(messenger, DOCUMENT_CHANNEL).setMethodCallHandler(::handleDocumentMethod)

        MethodChannel(messenger, REMINDER_CHANNEL).setMethodCallHandler(::handleReminderMethod)

        incoming = MethodChannel(messenger, INCOMING_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") result.success(Incoming.take())
                else result.notImplemented()
            }
        }
    }

    private fun handleReminderMethod(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "publish" -> {
                    Reminders.publish(applicationContext, call.arguments as? String ?: "[]")
                    result.success(true)
                }
                "allowed" -> result.success(Reminders.allowed(applicationContext))
                "ask" -> askToNotify(result)
                "openSettings" -> {
                    startActivity(notificationSettingsIntent())
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("reminder_error", error.message, null)
        }
    }

    /// Android asks once or twice and after that answers no by itself, which
    /// comes back here the same way.
    private fun askToNotify(result: MethodChannel.Result) {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(Reminders.allowed(applicationContext))
            return
        }
        asking?.success(false)
        asking = result
        requestPermissions(arrayOf(permission), ASK_TO_NOTIFY)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK_TO_NOTIFY) return
        asking?.success(Reminders.allowed(applicationContext))
        asking = null
    }

    private fun notificationSettingsIntent(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            )
        }

    /// What was asked for while the app was already open. A cold start asks
    /// for itself once it can show something, and whoever takes it first is
    /// the only one that gets it.
    override fun onResume() {
        super.onResume()
        if (Incoming.waiting) incoming?.invokeMethod("arrived", null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATION_CHANNEL,
        ).setMethodCallHandler(null)
        notificationTaskQueue = null
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REMINDER_CHANNEL)
            .setMethodCallHandler(null)
        asking = null
        incoming?.setMethodCallHandler(null)
        incoming = null
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOCUMENT_CHANNEL)
            .setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /// Puts one file where the owner says, which is Android's own picker and
    /// needs no storage permission.
    private fun handleDocumentMethod(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        when {
            call.method == "send" -> sendText(call.argument<String>("text"), result)
            call.method != "save" -> result.notImplemented()
            path == null || pendingSave != null ->
                result.error("document_error", "A file is already being saved.", null)
            else -> {
                pendingSave = File(path) to result
                try {
                    chooseDocument.launch(call.argument<String>("name") ?: "spendwise.backup")
                } catch (error: Exception) {
                    pendingSave = null
                    result.error("document_error", "This phone has no file picker.", null)
                }
            }
        }
    }

    /// Android's own sheet of apps, without this one: text sent to SpendWise
    /// is read as something to add.
    private fun sendText(text: String?, result: MethodChannel.Result) {
        if (text.isNullOrBlank()) {
            return result.error("document_error", "There is nothing to send.", null)
        }
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        val chooser = Intent.createChooser(send, null).putExtra(
            Intent.EXTRA_EXCLUDE_COMPONENTS,
            arrayOf(ComponentName(this, IncomingActivity::class.java)),
        )
        try {
            startActivity(chooser)
            result.success(null)
        } catch (error: Exception) {
            result.error("document_error", "No app here can take it.", null)
        }
    }

    /// Writes the file, then reads it back from where it was put. A backup
    /// that was cut short is found out here and not on the next phone.
    private fun finishSave(uri: Uri?) {
        val (file, result) = pendingSave ?: return
        pendingSave = null
        if (uri == null) return result.success(false)
        thread {
            val saved = runCatching {
                val output = contentResolver.openOutputStream(uri, "wt")
                    ?: throw IOException("Nothing to write to")
                output.use { file.inputStream().use { input -> input.copyTo(it) } }
                val written = contentResolver.openInputStream(uri)
                    ?: throw IOException("Nothing to read back")
                fingerprint(written).contentEquals(fingerprint(file.inputStream()))
            }.getOrDefault(false)
            if (!saved) runCatching { DocumentsContract.deleteDocument(contentResolver, uri) }
            runOnUiThread {
                if (saved) {
                    result.success(true)
                } else {
                    result.error("document_error", "The file could not be written there.", null)
                }
            }
        }
    }

    private fun fingerprint(stream: InputStream): ByteArray = stream.use { input ->
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            digest.update(buffer, 0, read)
        }
        digest.digest()
    }

    /// The only thing this channel is for: handing the Home-screen widget
    /// its next picture. See `SpendWiseHomeWidgetProvider` for what is done
    /// with the fields below and why nothing else is ever asked for.
    private fun handleWidgetMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "publish" -> {
                SpendWiseHomeWidgetProvider.publish(
                    applicationContext,
                    hasData = call.argument<Boolean>("hasData") ?: false,
                    keptFraction = (call.argument<Number>("keptFraction") ?: 0).toFloat(),
                    hasSavedBranch = call.argument<Boolean>("hasSavedBranch") ?: false,
                    savedFraction = (call.argument<Number>("savedFraction") ?: 0).toFloat(),
                    keepColor = (call.argument<Number>("keepColor") ?: 0).toInt(),
                    spendColor = (call.argument<Number>("spendColor") ?: 0).toInt(),
                    mineColor = (call.argument<Number>("mineColor") ?: 0).toInt(),
                )
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleNotificationMethod(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "openNotificationAccessSettings" -> {
                    startActivity(notificationAccessIntent())
                    result.success(true)
                }
                "isNotificationAccessGranted" -> result.success(isNotificationAccessGranted())
                "listDeclaredPermissions" -> result.success(declaredPermissions())
                "setScreenPrivacy" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    // FLAG_SECURE must be set on the UI thread, and this channel
                    // deliberately runs on a background queue, so hop across.
                    runOnUiThread {
                        if (enabled) {
                            window.setFlags(
                                WindowManager.LayoutParams.FLAG_SECURE,
                                WindowManager.LayoutParams.FLAG_SECURE,
                            )
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(true)
                }
                "peekQueuedEvents" -> {
                    val requestedLimit = call.argument<Number>("limit")?.toInt() ?: 500
                    val limit = requestedLimit.coerceIn(1, 2_000)
                    NotificationEventStore(applicationContext).use {
                        result.success(it.peek(limit))
                    }
                }
                "ackQueuedEvents" -> {
                    val ids = call.argument<List<Number>>("ids").orEmpty().map { it.toLong() }
                    NotificationEventStore(applicationContext).use {
                        result.success(it.acknowledge(ids))
                    }
                }
                "listNotificationSources" -> result.success(listNotificationSources())
                "getNotificationIngestionHealth" -> result.success(notificationIngestionHealth())
                "scanCurrentNotificationTray" -> result.success(scanCurrentNotificationTray())
                "setNotificationSources" -> {
                    val packages = call.argument<List<String>>("packageNames").orEmpty()
                    NotificationSourceStore(applicationContext).replaceConfiguredPackages(packages)
                    SpendWiseNotificationListenerService.requestConfiguredSourcesSync()
                    result.success(true)
                }
                "setNotificationSourceEnabled" -> {
                    val packageName = call.argument<String>("packageName").orEmpty()
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val packages = NotificationSourceStore(applicationContext)
                        .setConfigured(packageName, enabled)
                    SpendWiseNotificationListenerService.requestConfiguredSourcesSync()
                    result.success(packages.sorted())
                }
                "clearNotificationData" -> {
                    NotificationEventStore(applicationContext).use { it.clear() }
                    NotificationSourceStore(applicationContext).clear()
                    Reminders.clear(applicationContext)
                    NotificationFieldCipher.deleteKey()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("notification_bridge_error", error.message, null)
        }
    }

    /// Every permission this build declares, read back out of the installed
    /// package rather than from a list typed into the UI. The app's central
    /// claim is that it cannot reach the network; a claim the app can check
    /// against itself and show you is worth more than a sentence.
    private fun declaredPermissions(): List<String> = runCatching {
        packageManager
            .getPackageInfo(packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions
            ?.toList()
            .orEmpty()
    }.getOrDefault(emptyList())

    /// Straight to this app's own toggle where Android supports it, instead
    /// of a list of two hundred apps the user then has to find us in. The
    /// detail screen is API 30+, and some OEM builds ship without it, so the
    /// list remains the fallback.
    private fun notificationAccessIntent(): Intent {
        val component = ComponentName(this, SpendWiseNotificationListenerService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val direct = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                .putExtra(
                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                    component.flattenToString(),
                )
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (direct.resolveActivity(packageManager) != null) return direct
        }
        return Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    private fun isNotificationAccessGranted(): Boolean {
        val component = ComponentName(this, SpendWiseNotificationListenerService::class.java)
        return Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            ?.split(':')
            ?.mapNotNull { ComponentName.unflattenFromString(it) }
            ?.any { it == component } == true
    }

    @Suppress("DEPRECATION")
    private fun listNotificationSources(): List<Map<String, Any?>> {
        val sourceStore = NotificationSourceStore(applicationContext)
        val configured = sourceStore.configuredPackages()
        val observed = NotificationEventStore(applicationContext).use { it.observedSources() }
        val accessGranted = isNotificationAccessGranted()
        val listenerHealth = sourceStore.health()
        val launcherIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val apps = packageManager.queryIntentActivities(launcherIntent, 0)
            .asSequence()
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != packageName }
            .map { applicationInfo ->
                val observation = observed[applicationInfo.packageName]
                mapOf<String, Any?>(
                    "packageName" to applicationInfo.packageName,
                    "label" to packageManager.getApplicationLabel(applicationInfo).toString(),
                    "configured" to configured.contains(applicationInfo.packageName),
                    "lastObservedAt" to observation?.lastSeenAt,
                    "observationCount" to observation?.observationCount,
                    "iconPng" to renderIconPng(applicationInfo.loadIcon(packageManager)),
                    "iconCacheKey" to iconCacheKey(applicationInfo.packageName),
                    "health" to mapOf(
                        "installed" to true,
                        "enabled" to applicationInfo.enabled,
                        "notificationAccessGranted" to accessGranted,
                        "listenerConnected" to listenerHealth.connected,
                        "lastListenerHeartbeatAt" to listenerHealth.lastHeartbeatAt,
                    ),
                )
            }
            .sortedBy { it["label"].toString().lowercase() }
            .toMutableList()

        // Preserve an observed/configured package even if it no longer exposes a launcher activity.
        val listed = apps.mapTo(mutableSetOf()) { it["packageName"] as String }
        (configured + observed.keys).filterNot(listed::contains).forEach { packageName ->
            val applicationInfo = runCatching { packageManager.getApplicationInfo(packageName, 0) }.getOrNull()
            val label = applicationInfo?.let { packageManager.getApplicationLabel(it).toString() } ?: packageName
            val observation = observed[packageName]
            apps += mapOf(
                "packageName" to packageName,
                "label" to label,
                "configured" to configured.contains(packageName),
                "lastObservedAt" to observation?.lastSeenAt,
                "observationCount" to observation?.observationCount,
                "iconPng" to applicationInfo?.loadIcon(packageManager)?.let(::renderIconPng),
                "iconCacheKey" to applicationInfo?.let { iconCacheKey(packageName) },
                "health" to mapOf(
                    "installed" to (applicationInfo != null),
                    "enabled" to (applicationInfo?.enabled == true),
                    "notificationAccessGranted" to accessGranted,
                    "listenerConnected" to listenerHealth.connected,
                    "lastListenerHeartbeatAt" to listenerHealth.lastHeartbeatAt,
                ),
            )
        }
        return apps
    }

    private fun notificationIngestionHealth(): Map<String, Any?> {
        val listener = NotificationSourceStore(applicationContext).health()
        val queue = NotificationEventStore(applicationContext).use { it.queueHealth() }
        val granted = isNotificationAccessGranted()
        val connected = SpendWiseNotificationListenerService.isConnected
        if (granted && !connected) requestNotificationListenerRebind()
        return mapOf(
            "notificationAccessGranted" to granted,
            "listenerConnected" to connected,
            "lastConnectedAt" to listener.lastConnectedAt,
            "lastDisconnectedAt" to listener.lastDisconnectedAt,
            "lastActiveSyncAt" to listener.lastActiveSyncAt,
            "lastCaptureAt" to listener.lastCaptureAt,
            "lastHeartbeatAt" to listener.lastHeartbeatAt,
            "pendingCount" to queue.pendingCount,
            "oldestPendingCapturedAt" to queue.oldestCapturedAt,
            "newestPendingCapturedAt" to queue.newestCapturedAt,
            "queueCapacity" to queue.capacity,
            "evictedEvidenceCount" to queue.evictedCount,
            "payloadSchemaVersion" to NotificationEventStore.PAYLOAD_SCHEMA_VERSION,
        )
    }

    private fun scanCurrentNotificationTray(): Map<String, Any?> {
        if (!isNotificationAccessGranted()) {
            return mapOf("status" to "accessRequired")
        }
        val scan = SpendWiseNotificationListenerService.requestManualRecoveryScan()
        if (scan == null) {
            requestNotificationListenerRebind()
            return mapOf("status" to "listenerUnavailable")
        }
        return mapOf(
            "status" to "completed",
            "activeCount" to scan.activeCount,
            "eligibleCount" to scan.eligibleCount,
            "queuedCount" to scan.queuedCount,
            "duplicateCount" to scan.duplicateCount,
            "failedCount" to scan.failedCount,
        )
    }

    private fun requestNotificationListenerRebind() {
        NotificationListenerService.requestRebind(
            ComponentName(this, SpendWiseNotificationListenerService::class.java),
        )
    }

    private fun iconCacheKey(packageName: String): String = runCatching {
        val packageInfo = packageManager.getPackageInfo(packageName, 0)
        "$packageName:${packageInfo.lastUpdateTime}:$ICON_SIZE_PX"
    }.getOrDefault(packageName)

    private fun renderIconPng(drawable: Drawable): ByteArray? = runCatching {
        val size = ICON_SIZE_PX
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val oldBounds = Rect(drawable.bounds)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        drawable.bounds = oldBounds
        ByteArrayOutputStream().use { output ->
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
            bitmap.recycle()
            output.toByteArray()
        }
    }.getOrNull()

    companion object {
        const val NOTIFICATION_CHANNEL = "com.spendwise.app/notifications"
        const val WIDGET_CHANNEL = "com.spendwise.app/home_widget"
        const val INCOMING_CHANNEL = "com.spendwise.app/incoming"
        const val REMINDER_CHANNEL = "com.spendwise.app/reminders"
        private const val ASK_TO_NOTIFY = 21
        const val DOCUMENT_CHANNEL = "com.spendwise.app/documents"
        private const val ICON_SIZE_PX = 128
    }
}
