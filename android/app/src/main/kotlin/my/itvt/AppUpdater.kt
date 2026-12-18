package my.itvt

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Own subclass, so it does not collide with the FileProvider of some plugin. */
class UpdateFileProvider : FileProvider()

/** The native half of "check for updates": checksum, Download folder, installer. */
class AppUpdater(private val activity: Activity, messenger: BinaryMessenger) {
    private val permissionRequest = 7310
    private var waitingForPermission: (() -> Unit)? = null

    init {
        MethodChannel(messenger, "itvt/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> save(File(call.argument<String>("path")!!), call.argument<String>("sha256"), result)
                "install" -> result.success(install(File(call.argument<String>("path")!!)))
                "openDownloads" -> result.success(start(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)))
                else -> result.notImplemented()
            }
        }
    }

    private fun save(file: File, sha256: String?, result: MethodChannel.Result) {
        // Android 6-9 need the permission to write to the public folder
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            waitingForPermission = {
                val granted = activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                    PackageManager.PERMISSION_GRANTED
                copy(file, sha256, granted, result)
            }
            activity.requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), permissionRequest)
        } else {
            copy(file, sha256, true, result)
        }
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != permissionRequest) return
        waitingForPermission?.invoke()
        waitingForPermission = null
    }

    private fun copy(file: File, sha256: String?, allowed: Boolean, result: MethodChannel.Result) {
        thread {
            val main = Handler(Looper.getMainLooper())
            try {
                if (sha256 != null && !digest(file).equals(sha256, ignoreCase = true)) {
                    file.delete()
                    throw SecurityException("SHA-256 mismatch")
                }
                var saved = false
                if (allowed) {
                    try {
                        copyToDownloads(file)
                        saved = true
                    } catch (e: Exception) {
                        e.printStackTrace() // the installer can still use the cached file
                    }
                }
                main.post { result.success(saved) }
            } catch (e: Exception) {
                main.post { result.error("update", e.message, null) }
            }
        }
    }

    private fun digest(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                md.update(buffer, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun copyToDownloads(file: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, file.name)
                put(MediaStore.Downloads.MIME_TYPE, APK)
            }
            val resolver = activity.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
        } else {
            val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            dir.mkdirs()
            file.copyTo(File(dir, file.name), overwrite = true)
        }
    }

    private fun install(file: File): Boolean {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.update", file)
        return start(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, APK)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
    }

    private fun start(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }

    private companion object {
        const val APK = "application/vnd.android.package-archive"
    }
}
