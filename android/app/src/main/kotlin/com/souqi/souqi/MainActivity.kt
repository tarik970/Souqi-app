package com.souqi.souqi

import android.Manifest
import android.annotation.SuppressLint
import android.app.DownloadManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.util.Collections
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Hosts the Flutter UI and the "souqi/native" method channel — the Android
 * half of lib/core/platform/native_bridge.dart:
 *
 *  - Bluetooth receipt printing (paired devices, connect, chunked write),
 *  - the direct "send to this WhatsApp chat" intent,
 *  - saving a file to Downloads/Souqi,
 *  - picking a .txt / .csv file of card codes and reading it as text,
 *  - the beep that confirms a scanned card,
 *  - shortcuts into the system Bluetooth and app settings,
 *  - the system print dialog on an A4 document (a PDF the Dart side made),
 *  - the daily debt report's screens: the folder picker, a file manager on
 *    the report folder, the battery-optimization exemption and the
 *    notification permission (its files, schedule and notification are on
 *    the "souqi/report" channel, [ReportChannel], which the background
 *    worker uses too), and the taps on its notification,
 *  - handing a text (the activation request code) to WhatsApp or the share
 *    sheet.
 *
 * Licensing's own questions — who this device is, who signed this APK — are
 * on the "souqi/license" channel ([LicenseChannel]), registered here and in
 * the background worker.
 *
 * Nothing here uses the network. What the shop's other devices need from
 * Android (app 1.4) — the Wi-Fi's addresses, the Hub's name on it, the Hub's
 * foreground service — is on the "souqi/sync" channel ([SyncChannel]), which
 * opens no socket either: the sockets are Dart's, and only to private
 * addresses on the shop's own Wi-Fi.
 */
class MainActivity : FlutterActivity() {
    private val printer = PrinterConnection()

    /** One thread for all blocking work, so print jobs never interleave. */
    private val io: ExecutorService = Executors.newSingleThreadExecutor()

    /**
     * Print jobs the seller cancelled while they waited for a busy printer
     * ("btCancel", answered on the main thread at once): a job in this set
     * that is still connecting does not print.
     */
    private val cancelledJobs: MutableSet<Int> = Collections.synchronizedSet(HashSet())
    private val main = Handler(Looper.getMainLooper())

    /** Completion of the runtime-permission request in flight, if any. */
    private var pendingPermission: ((Boolean) -> Unit)? = null

    /** The "pick a text file" call waiting for the system picker to return. */
    private var pendingPick: MethodChannel.Result? = null

    /** The "pick a folder" call waiting for the folder picker to return. */
    private var pendingFolder: MethodChannel.Result? = null

    /** The "pick any file" call (a backup to restore) waiting likewise. */
    private var pendingAnyFile: MethodChannel.Result? = null

    private var reportChannel: ReportChannel? = null
    private var licenseChannel: LicenseChannel? = null
    private var syncChannel: SyncChannel? = null

    /** Created on the first beep and kept: creating one per beep is slow. */
    private var tone: ToneGenerator? = null

    private val adapter: BluetoothAdapter?
        get() = (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(::onMethodCall)
        reportChannel?.dispose()
        reportChannel = ReportChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
            .also { ReportChannel.appChannel = it }
        licenseChannel?.dispose()
        licenseChannel = LicenseChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // Several devices in one shop (app 1.4): this engine only — the
        // background worker never syncs.
        syncChannel?.dispose()
        syncChannel = SyncChannel(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
            ::askPermissions,
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (ReportChannel.appChannel === reportChannel) ReportChannel.appChannel = null
        reportChannel?.dispose()
        reportChannel = null
        licenseChannel?.dispose()
        licenseChannel = null
        // Stops the Hub's foreground service too: its sockets go with the
        // engine.
        syncChannel?.dispose()
        syncChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // A crash on the Android side is written to the local error log
        // before the process dies (Settings → About → Share error log).
        CrashLog.install(this)
        super.onCreate(savedInstanceState)
        // Opened from the report notification: the Dart side takes it after
        // its first frame.
        ReportLaunch.offer(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Already running: tell the Dart side now.
        if (ReportLaunch.offer(intent)) ReportChannel.pushToApp("launchAction")
    }

    override fun onStop() {
        // Leaving the app lets go of the printer, whatever the settings say:
        // another phone may need it, and the next job reconnects.
        try {
            io.execute { printer.close() }
        } catch (_: RejectedExecutionException) {
        }
        super.onStop()
    }

    override fun onDestroy() {
        io.execute { printer.close() }
        io.shutdown()
        tone?.release()
        tone = null
        super.onDestroy()
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "btStatus" -> result.success(
                mapOf(
                    "supported" to (adapter != null),
                    "enabled" to bluetoothEnabled(),
                    "permission" to hasBluetoothPermission(),
                ),
            )
            "btRequestPermission" -> requestBluetoothPermission(result)
            "btPairedDevices" -> pairedDevices(result)
            "btPrint" -> print(call, result)
            "btQuery" -> query(call, result)
            "btDisconnect" -> io.execute {
                printer.close()
                main.post { result.success(null) }
            }
            "btCancel" -> {
                call.argument<Int>("job")?.let { cancelledJobs.add(it) }
                result.success(null)
            }
            "openBluetoothSettings" -> {
                open(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                result.success(null)
            }
            "openAppSettings" -> {
                open(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    ),
                )
                result.success(null)
            }
            "whatsAppPackages" -> result.success(WHATSAPP_PACKAGES.filter(::isInstalled))
            "sendToWhatsApp" -> sendToWhatsApp(call, result)
            "openWhatsAppChat" -> openWhatsAppChat(call, result)
            "dial" -> dial(call, result)
            "shareText" -> result.success(
                shareText(call.argument<String>("text"), call.argument<String>("package")),
            )
            "saveToDownloads" -> saveToDownloads(call, result)
            "printPdf" -> printPdf(call, result)
            "pickTextFile" -> pickTextFile(result)
            "pickFile" -> pickFile(result)
            "beep" -> {
                beep()
                result.success(null)
            }
            "keepScreenOn" -> {
                // The price checker of a counter device (1.2.0): the screen
                // stays on while that page is open. A window flag: no
                // permission, and it ends with the activity.
                if (call.argument<Boolean>("on") == true) {
                    window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            }
            "pickFolder" -> pickFolder(result)
            "openFolder" -> result.success(openFolder(call.argument<String>("uri")))
            "requestBatteryExemption" -> result.success(requestBatteryExemption())
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "requestLegacyStoragePermission" -> requestLegacyStoragePermission(result)
            // How much storage is free on the volume of a directory (asked
            // before the database file is rewritten once after schema 14,
            // storage_space.dart). No permission; null = could not be read.
            "freeBytes" -> result.success(
                try {
                    File(call.argument<String>("path") ?: filesDir.path)
                        .usableSpace.takeIf { it > 0 }
                } catch (e: SecurityException) {
                    null
                },
            )
            // Milliseconds since the phone started, sleep included — the
            // clock a PIN lock-out is counted by (app 1.4.5, boot_clock.dart):
            // nobody can set it, and it starts again at zero with every
            // restart of the phone. No permission.
            "elapsedRealtime" -> result.success(android.os.SystemClock.elapsedRealtime())
            else -> result.notImplemented()
        }
    }

    // ---- Runtime permissions ------------------------------------------

    /**
     * Android 12+ guards Bluetooth behind the "Nearby devices" runtime
     * permissions. Older versions grant BLUETOOTH / BLUETOOTH_ADMIN at
     * install time, so there is nothing to ask.
     */
    private fun hasBluetoothPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return BLUETOOTH_PERMISSIONS.all {
            checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestBluetoothPermission(result: MethodChannel.Result) {
        if (hasBluetoothPermission()) {
            result.success(true)
            return
        }
        askPermissions(BLUETOOTH_PERMISSIONS) { granted -> result.success(granted) }
    }

    private fun askPermissions(permissions: Array<String>, done: (Boolean) -> Unit) {
        // A second request while one is open: answer the first as denied.
        pendingPermission?.invoke(false)
        pendingPermission = done
        requestPermissions(permissions, REQUEST_PERMISSIONS)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_PERMISSIONS) return
        val done = pendingPermission ?: return
        pendingPermission = null
        done(
            grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED },
        )
    }

    // ---- Bluetooth printer --------------------------------------------

    private fun bluetoothEnabled(): Boolean = try {
        adapter?.isEnabled == true
    } catch (_: SecurityException) {
        false
    }

    /** Replies with an error and returns null unless Bluetooth is usable. */
    private fun usableAdapter(result: MethodChannel.Result): BluetoothAdapter? {
        val adapter = adapter
        when {
            adapter == null -> result.error(BT_UNSUPPORTED, null, null)
            !hasBluetoothPermission() -> result.error(BT_PERMISSION, null, null)
            !bluetoothEnabled() -> result.error(BT_OFF, null, null)
            else -> return adapter
        }
        return null
    }

    /**
     * Devices already paired in the system settings. The app never scans —
     * pairing stays where the user expects it, and no location permission
     * is needed on any Android version.
     */
    @SuppressLint("MissingPermission")
    private fun pairedDevices(result: MethodChannel.Result) {
        val adapter = usableAdapter(result) ?: return
        try {
            val devices = adapter.bondedDevices.orEmpty().map { device ->
                mapOf(
                    "name" to (device.name ?: ""),
                    "address" to device.address,
                    "imaging" to (device.bluetoothClass?.majorDeviceClass ==
                        BluetoothClass.Device.Major.IMAGING),
                )
            }
            result.success(devices)
        } catch (e: SecurityException) {
            result.error(BT_PERMISSION, e.message, null)
        }
    }

    private fun print(call: MethodCall, result: MethodChannel.Result) {
        val address = call.argument<String>("address")
        val bytes = call.argument<ByteArray>("bytes")
        if (address.isNullOrEmpty() || bytes == null) {
            result.error(PrinterConnection.UNREACHABLE, "missing address or data", null)
            return
        }
        val chunkSize = call.argument<Int>("chunkSize") ?: 1024
        val chunkDelayMs = (call.argument<Int>("chunkDelayMs") ?: 0).toLong()
        // Connect, print, let go — unless the shop keeps the printer
        // connected (one phone only).
        val keepOpen = call.argument<Boolean>("keepOpen") ?: false
        val job = call.argument<Int>("job")
        val adapter = usableAdapter(result) ?: return
        io.execute {
            var printed = false
            try {
                printer.write(adapter, address, bytes, chunkSize, chunkDelayMs) {
                    job != null && cancelledJobs.contains(job)
                }
                printed = true
                // Answered before the socket is closed: the seller does not
                // wait for the last bytes to drain.
                main.post { result.success(null) }
            } catch (e: PrinterException) {
                main.post { result.error(e.code, e.message, null) }
            } catch (e: SecurityException) {
                main.post { result.error(BT_PERMISSION, e.message, null) }
            } catch (e: Exception) {
                main.post { result.error(PrinterConnection.WRITE, e.message, null) }
            } finally {
                job?.let { cancelledJobs.remove(it) }
                if (!keepOpen) {
                    if (printed) printer.releaseAfterJob(bytes.size) else printer.close()
                }
            }
        }
    }

    /**
     * Asks the printer a status question and replies with the bytes it
     * answered (empty for a printer that says nothing). Same checks and
     * errors as [print].
     */
    private fun query(call: MethodCall, result: MethodChannel.Result) {
        val address = call.argument<String>("address")
        val bytes = call.argument<ByteArray>("bytes")
        if (address.isNullOrEmpty() || bytes == null) {
            result.error(PrinterConnection.UNREACHABLE, "missing address or data", null)
            return
        }
        val timeoutMs = (call.argument<Int>("timeoutMs") ?: 400).coerceIn(50, 3000).toLong()
        val job = call.argument<Int>("job")
        val adapter = usableAdapter(result) ?: return
        io.execute {
            try {
                val reply = printer.query(adapter, address, bytes, timeoutMs) {
                    job != null && cancelledJobs.contains(job)
                }
                main.post { result.success(reply) }
            } catch (e: PrinterException) {
                main.post { result.error(e.code, e.message, null) }
            } catch (e: SecurityException) {
                main.post { result.error(BT_PERMISSION, e.message, null) }
            } catch (e: Exception) {
                main.post { result.error(PrinterConnection.WRITE, e.message, null) }
            } finally {
                job?.let { cancelledJobs.remove(it) }
            }
        }
    }

    // ---- System screens -----------------------------------------------

    private fun open(intent: Intent) {
        try {
            startActivity(intent)
        } catch (_: ActivityNotFoundException) {
        }
    }

    // ---- WhatsApp ------------------------------------------------------

    private fun isInstalled(packageName: String): Boolean = try {
        packageManager.getPackageInfo(packageName, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /**
     * Opens WhatsApp (or WhatsApp Business) directly on one chat with the
     * file attached: ACTION_SEND restricted to the app's package, plus the
     * "jid" extra naming the chat (international number, digits only).
     *
     * The "jid" extra is not a documented API. It has worked for years, but
     * a WhatsApp build may ignore it and show its contact picker instead —
     * the file is still attached. If the intent cannot be started at all,
     * this replies false and the Dart side falls back to the share sheet.
     */
    private fun sendToWhatsApp(call: MethodCall, result: MethodChannel.Result) {
        val target = call.argument<String>("package")
        val phone = call.argument<String>("phone")
        val path = call.argument<String>("path")
        val text = call.argument<String>("text")
        if (target !in WHATSAPP_PACKAGES || phone.isNullOrEmpty() || path.isNullOrEmpty()) {
            result.success(false)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.souqi.files", File(path))
            val intent = Intent(Intent.ACTION_SEND).apply {
                setPackage(target)
                type = call.argument<String>("mimeType") ?: "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (!text.isNullOrEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                putExtra("jid", "$phone@s.whatsapp.net")
                // Carries the read grant on every Android version.
                clipData = ClipData.newRawUri(null, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        } catch (_: IllegalArgumentException) {
            // The file is outside the folder SouqiFileProvider exposes.
            result.success(false)
        } catch (_: SecurityException) {
            result.success(false)
        }
    }

    /**
     * Opens WhatsApp (or WhatsApp Business) on one chat with a message
     * already typed into the box, ready to edit and send: WhatsApp's own
     * "send" link, handed straight to the installed app by package name.
     * Souqi sends nothing itself and opens no browser.
     *
     * The app-scheme link is tried first and the https form second — which
     * of the two a given WhatsApp build accepts has changed over the years.
     * Replies false when neither can be started.
     */
    private fun openWhatsAppChat(call: MethodCall, result: MethodChannel.Result) {
        val target = call.argument<String>("package")
        val phone = call.argument<String>("phone")
        val text = call.argument<String>("text").orEmpty()
        if (target !in WHATSAPP_PACKAGES || phone.isNullOrEmpty()) {
            result.success(false)
            return
        }
        val links = listOf(
            Uri.Builder().scheme("whatsapp").authority("send"),
            Uri.Builder().scheme("https").authority("api.whatsapp.com").path("send"),
        ).map { builder ->
            builder.appendQueryParameter("phone", phone)
            if (text.isNotEmpty()) builder.appendQueryParameter("text", text)
            builder.build()
        }
        for (link in links) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, link).setPackage(target))
                result.success(true)
                return
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        result.success(false)
    }

    /**
     * Hands a plain text to another app: to WhatsApp (or WhatsApp Business)
     * when [target] names it — WhatsApp then asks which chat — or to the
     * system share sheet when it is null. Souqi sends nothing itself.
     * False when nothing could be opened.
     */
    private fun shareText(text: String?, target: String?): Boolean {
        if (text.isNullOrEmpty()) return false
        if (target != null && target !in WHATSAPP_PACKAGES) return false
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            if (target != null) setPackage(target)
        }
        return try {
            startActivity(if (target != null) send else Intent.createChooser(send, null))
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    // ---- Phone ---------------------------------------------------------

    /**
     * Opens the dialer with the number filled in. ACTION_DIAL, not
     * ACTION_CALL: the seller presses the call button, so the app needs no
     * CALL_PHONE permission.
     */
    private fun dial(call: MethodCall, result: MethodChannel.Result) {
        val phone = call.argument<String>("phone")
        if (phone.isNullOrBlank()) {
            result.success(false)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", phone, null)))
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        }
    }

    // ---- The system print dialog (A4 documents) ------------------------

    /**
     * Opens Android's print dialog on a PDF the Dart side has written to the
     * app's cache. The system does the rest — the printer list (WiFi, USB,
     * print-service apps, "Save as PDF"), the preview, the job — and reads
     * the file through [PdfFileAdapter] when the seller presses Print. No
     * permission is needed and nothing here uses the network.
     *
     * Replies true once the dialog was asked for, false when this phone has
     * no print service; PRINT_FAILED when the file is not there.
     */
    private fun printPdf(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val jobName = call.argument<String>("jobName")?.takeIf { it.isNotBlank() } ?: FOLDER
        val pages = call.argument<Int>("pages")
        val file = path?.takeIf { it.isNotEmpty() }?.let(::File)
        if (file == null || !file.isFile || !file.canRead()) {
            result.error(PRINT_FAILED, "the document is missing", null)
            return
        }
        // The dialog belongs to the activity: an application context cannot
        // show it.
        val manager = getSystemService(Context.PRINT_SERVICE) as? PrintManager
        if (manager == null) {
            result.success(false)
            return
        }
        try {
            manager.print(
                jobName,
                PdfFileAdapter(file, jobName, pages),
                PrintAttributes.Builder()
                    .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                    .build(),
            )
            result.success(true)
        } catch (_: RuntimeException) {
            // A phone whose print spooler is disabled or missing.
            result.success(false)
        }
    }

    /**
     * Hands a finished PDF file to the print framework as it is: the layout
     * was done on the Dart side, so whatever paper the seller picks, the
     * system scales the A4 pages onto it.
     */
    private class PdfFileAdapter(
        private val file: File,
        private val name: String,
        private val pages: Int?,
    ) : PrintDocumentAdapter() {
        override fun onLayout(
            oldAttributes: PrintAttributes?,
            newAttributes: PrintAttributes?,
            cancellationSignal: CancellationSignal?,
            callback: LayoutResultCallback,
            extras: Bundle?,
        ) {
            if (cancellationSignal?.isCanceled == true) {
                callback.onLayoutCancelled()
                return
            }
            val info = PrintDocumentInfo.Builder(if (name.endsWith(".pdf")) name else "$name.pdf")
                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                .setPageCount(pages?.takeIf { it > 0 } ?: PrintDocumentInfo.PAGE_COUNT_UNKNOWN)
                .build()
            // The file never changes with the attributes: only the first
            // layout is a new document.
            callback.onLayoutFinished(info, oldAttributes == null)
        }

        override fun onWrite(
            pageRanges: Array<out PageRange>?,
            destination: ParcelFileDescriptor,
            cancellationSignal: CancellationSignal?,
            callback: WriteResultCallback,
        ) {
            // Off the main thread: a long statement is a few hundred KB.
            Thread {
                try {
                    FileInputStream(file).use { input ->
                        FileOutputStream(destination.fileDescriptor).use { output ->
                            input.copyTo(output)
                        }
                    }
                    if (cancellationSignal?.isCanceled == true) {
                        callback.onWriteCancelled()
                    } else {
                        callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                    }
                } catch (e: IOException) {
                    callback.onWriteFailed(e.message)
                } catch (e: RuntimeException) {
                    callback.onWriteFailed(e.message)
                }
            }.start()
        }
    }

    // ---- Save to phone -------------------------------------------------

    private fun saveToDownloads(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val name = call.argument<String>("fileName")
        val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
        // "Souqi/Backups" for a backup; only our own folders under Downloads.
        val subfolder = call.argument<String>("subfolder")
            ?.takeIf { it == FOLDER || it.startsWith("$FOLDER/") && !it.contains("..") }
            ?: FOLDER
        if (path.isNullOrEmpty() || name.isNullOrEmpty()) {
            result.error(SAVE_FAILED, "missing path or file name", null)
            return
        }
        val save = {
            io.execute {
                try {
                    val shown = copyToDownloads(File(path), name, mime, subfolder)
                    main.post { result.success(shown) }
                } catch (e: Exception) {
                    main.post { result.error(SAVE_FAILED, e.message, null) }
                }
            }
        }
        // Android 10+ needs no permission to add a file to Downloads through
        // MediaStore. Android 9 and older write the file directly and need
        // the (legacy) storage permission.
        val needsPermission = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        if (!needsPermission) {
            save()
            return
        }
        askPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE)) { granted ->
            if (granted) save() else result.error(STORAGE_PERMISSION, null, null)
        }
    }

    /** Copies [source] into Downloads/[folderName]; returns the path to show. */
    private fun copyToDownloads(source: File, name: String, mime: String, folderName: String = FOLDER): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/$folderName",
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection =
                MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = contentResolver.insert(collection, values)
                ?: throw IOException("could not create the file")
            try {
                val out = contentResolver.openOutputStream(uri)
                    ?: throw IOException("could not open the file")
                out.use { stream -> source.inputStream().use { it.copyTo(stream) } }
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } catch (e: Exception) {
                contentResolver.delete(uri, null, null)
                throw e
            }
            // MediaStore renames duplicates ("invoice-12 (1).png").
            val shown = contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
            return "${Environment.DIRECTORY_DOWNLOADS}/$folderName/${shown ?: name}"
        }

        @Suppress("DEPRECATION")
        val downloads =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val folder = File(downloads, folderName)
        if (!folder.exists() && !folder.mkdirs()) {
            throw IOException("could not create ${folder.path}")
        }
        val base = name.substringBeforeLast('.')
        val extension = name.substringAfterLast('.', "")
        var target = File(folder, name)
        var copy = 1
        while (target.exists()) {
            val suffix = if (extension.isEmpty()) "" else ".$extension"
            target = File(folder, "$base ($copy)$suffix")
            copy++
        }
        source.copyTo(target)
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mime), null)
        return "${Environment.DIRECTORY_DOWNLOADS}/$folderName/${target.name}"
    }

    // ---- Card codes: file import and the scan beep ----------------------

    /**
     * Opens the system file picker (Storage Access Framework — no storage
     * permission on any Android version) and replies with the chosen file
     * as text: {"name": …, "content": …}, or null when the user backs out.
     *
     * Any file can be chosen: phones disagree on the MIME type of a .csv, so
     * filtering by type would grey out real card lists. What is read is
     * checked instead — at most [MAX_TEXT_BYTES], and it must be text.
     */
    private fun pickTextFile(result: MethodChannel.Result) {
        // A second pick while one is open: answer the first as cancelled.
        pendingPick?.success(null)
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK_TEXT)
        } catch (e: ActivityNotFoundException) {
            pendingPick = null
            result.error(PICK_FAILED, e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICK_FOLDER) {
            onFolderPicked(resultCode, data)
            return
        }
        if (requestCode == REQUEST_PICK_FILE) {
            onFilePicked(resultCode, data)
            return
        }
        if (requestCode != REQUEST_PICK_TEXT) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        io.execute {
            try {
                val picked = mapOf("name" to displayName(uri), "content" to readText(uri))
                main.post { result.success(picked) }
            } catch (e: Exception) {
                main.post { result.error(PICK_FAILED, e.message, null) }
            }
        }
    }

    /**
     * Any file (a backup to restore): the system picker, then a copy into
     * cache/picked/ — the picker's read permission ends with this activity,
     * the restore takes longer. Replies {"name", "path"} or null.
     */
    private fun pickFile(result: MethodChannel.Result) {
        pendingAnyFile?.success(null)
        pendingAnyFile = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // A .souqi file has no MIME type a phone knows: offer everything.
            type = "*/*"
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK_FILE)
        } catch (e: ActivityNotFoundException) {
            pendingAnyFile = null
            result.error(PICK_FAILED, e.message, null)
        }
    }

    private fun onFilePicked(resultCode: Int, data: Intent?) {
        val result = pendingAnyFile ?: return
        pendingAnyFile = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        io.execute {
            try {
                val name = displayName(uri)
                val folder = File(cacheDir, "picked")
                folder.deleteRecursively()
                if (!folder.mkdirs()) throw IOException("could not create ${folder.path}")
                // Never a path from the provider: a fixed name in our folder.
                val target = File(folder, "picked-file")
                val input = contentResolver.openInputStream(uri)
                    ?: throw IOException("could not open the file")
                input.use { stream -> target.outputStream().use { stream.copyTo(it) } }
                val picked = mapOf("name" to name, "path" to target.absolutePath)
                main.post { result.success(picked) }
            } catch (e: Exception) {
                main.post { result.error(PICK_FAILED, e.message, null) }
            }
        }
    }

    private fun displayName(uri: Uri): String {
        val name = contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        return name ?: uri.lastPathSegment ?: ""
    }

    /** Reads [uri] as text: UTF-8, or UTF-16 when it starts with that BOM. */
    private fun readText(uri: Uri): String {
        val bytes = contentResolver.openInputStream(uri)?.use { stream ->
            val buffer = ByteArray(MAX_TEXT_BYTES + 1)
            var total = 0
            while (total < buffer.size) {
                val read = stream.read(buffer, total, buffer.size - total)
                if (read < 0) break
                total += read
            }
            if (total > MAX_TEXT_BYTES) throw IOException("the file is too large")
            buffer.copyOf(total)
        } ?: throw IOException("could not open the file")
        val utf16le = bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()
        val utf16be = bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()
        val text = when {
            utf16le -> String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
            utf16be -> String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
            else -> String(bytes, Charsets.UTF_8)
        }
        // A picture or a spreadsheet file picked by mistake: text has no NUL.
        if (text.indexOf(Char(0)) >= 0) throw IOException("not a text file")
        return text
    }

    /** A short beep, at the phone's notification volume. */
    private fun beep() {
        try {
            val generator = tone
                ?: ToneGenerator(AudioManager.STREAM_NOTIFICATION, 80).also { tone = it }
            generator.startTone(ToneGenerator.TONE_PROP_BEEP, 120)
        } catch (_: RuntimeException) {
            // No tone generator on this device: the vibration still confirms.
        }
    }

    // ---- The daily debt report -------------------------------------------

    /**
     * The system folder picker (Storage Access Framework): internal storage,
     * an SD card, a USB drive, or any cloud app that offers folders. The
     * write permission is made persistent, so the background job can still
     * use it after a reboot. Replies {"uri", "name", "kind"} or null.
     */
    private fun pickFolder(result: MethodChannel.Result) {
        pendingFolder?.success(null)
        pendingFolder = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
        )
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK_FOLDER)
        } catch (e: ActivityNotFoundException) {
            pendingFolder = null
            result.error(PICK_FAILED, e.message, null)
        }
    }

    private fun onFolderPicked(resultCode: Int, data: Intent?) {
        val result = pendingFolder ?: return
        pendingFolder = null
        val tree = data?.data
        if (resultCode != RESULT_OK || tree == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(
                tree,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (e: SecurityException) {
            // A provider that does not let its folders be kept.
            result.error(PICK_FAILED, e.message, null)
            return
        }
        io.execute {
            val picked = mapOf(
                "uri" to tree.toString(),
                "name" to ReportFiles.folderName(this, tree),
                "kind" to ReportFiles.folderKind(tree),
            )
            main.post { result.success(picked) }
        }
    }

    /**
     * Shows the report folder in a file manager: the chosen folder, or
     * Download/Souqi/Reports. False when nothing on the phone can.
     */
    private fun openFolder(uri: String?): Boolean {
        val folder = try {
            ReportFiles.folderDocument(uri)
        } catch (_: Exception) {
            null
        }
        val attempts = mutableListOf<Intent>()
        if (folder != null) {
            attempts.add(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(folder, DocumentsContract.Document.MIME_TYPE_DIR)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
            attempts.add(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(folder, "resource/folder")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
        }
        if (uri == null) attempts.add(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS))
        for (intent in attempts) {
            try {
                startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    /**
     * Android's own "let this app run in the background?" dialog, or the
     * battery-optimization list where a phone does not offer the dialog.
     */
    @SuppressLint("BatteryLife")
    private fun requestBatteryExemption(): Boolean {
        val attempts = listOf(
            Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.fromParts("package", packageName, null),
            ),
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
        )
        for (intent in attempts) {
            try {
                startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    private fun notificationsEnabled() =
        NotificationManagerCompat.from(this).areNotificationsEnabled()

    /** Android 13+ asks; older versions answer whether they are on. */
    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(notificationsEnabled())
            return
        }
        askPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS)) { granted ->
            result.success(granted && notificationsEnabled())
        }
    }

    /** Android 9 and older: writing to Downloads needs the storage permission. */
    private fun requestLegacyStoragePermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        askPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE)) { granted ->
            result.success(granted)
        }
    }

    companion object {
        private const val CHANNEL = "souqi/native"
        private const val FOLDER = "Souqi"
        private const val REQUEST_PERMISSIONS = 48731
        private const val REQUEST_PICK_TEXT = 48732
        private const val REQUEST_PICK_FOLDER = 48733
        private const val REQUEST_PICK_FILE = 48734

        /** Far more than any card list: 100,000 codes are about 2 MB. */
        private const val MAX_TEXT_BYTES = 4 * 1024 * 1024
        private const val PICK_FAILED = "PICK_FAILED"

        private const val BT_UNSUPPORTED = "BT_UNSUPPORTED"
        private const val BT_OFF = "BT_OFF"
        private const val BT_PERMISSION = "BT_PERMISSION"
        private const val STORAGE_PERMISSION = "STORAGE_PERMISSION"
        private const val SAVE_FAILED = "SAVE_FAILED"
        private const val PRINT_FAILED = "PRINT_FAILED"

        private val BLUETOOTH_PERMISSIONS = arrayOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN,
        )
        private val WHATSAPP_PACKAGES = listOf("com.whatsapp", "com.whatsapp.w4b")
    }
}
