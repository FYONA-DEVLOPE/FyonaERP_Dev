package com.fyona.partners

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * In-app update (owner 17-12): the new APK, already downloaded and checked
 * (size + SHA-256) by the app, is installed through Android's package
 * installer from inside the app — no browser, no external link. Android
 * shows its own «Update?» confirmation; once replaced, the app reopens by
 * itself on the new version ([RelaunchReceiver]).
 */
object ApkInstaller {
    const val CHANNEL = "fyona/apk_installer"
    private const val ACTION_STATUS = "com.fyona.partners.INSTALL_STATUS"
    var events: MethodChannel? = null

    fun handle(activity: Activity, method: String, args: Any?, result: MethodChannel.Result) {
        when (method) {
            "canInstall" -> result.success(
                Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls())
            "openSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + activity.packageName)))
                }
                result.success(true)
            }
            "install" -> {
                val path = (args as? Map<*, *>)?.get("path") as? String
                if (path == null || !File(path).isFile) {
                    result.error("no_file", "file missing", null); return
                }
                try {
                    install(activity, File(path))
                    result.success(true)
                } catch (e: Exception) {
                    result.error("install_failed", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun install(ctx: Context, apk: File) {
        val installer = ctx.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(ctx.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { s ->
            s.openWrite("update.apk", 0, apk.length()).use { out ->
                FileInputStream(apk).use { it.copyTo(out, 1 shl 16) }
                s.fsync(out)
            }
            val i = Intent(ctx, StatusReceiver::class.java).setAction(ACTION_STATUS)
            var flags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) flags = flags or PendingIntent.FLAG_MUTABLE
            s.commit(PendingIntent.getBroadcast(ctx, id, i, flags).intentSender)
        }
    }

    class StatusReceiver : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            when (status) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    val confirm = if (Build.VERSION.SDK_INT >= 33)
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    else intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                    confirm?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (confirm != null) ctx.startActivity(confirm)
                    events?.invokeMethod("status", mapOf("status" to "confirm"))
                }
                PackageInstaller.STATUS_SUCCESS -> events?.invokeMethod("status", mapOf("status" to "done"))
                else -> events?.invokeMethod("status", mapOf(
                    "status" to if (status == PackageInstaller.STATUS_FAILURE_ABORTED) "cancelled" else "failed",
                    "message" to (intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "")))
            }
        }
    }

    /** After the update replaced the app, open it again on the new version. */
    class RelaunchReceiver : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
            val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            try { ctx.startActivity(launch) } catch (_: Exception) {}
        }
    }
}
