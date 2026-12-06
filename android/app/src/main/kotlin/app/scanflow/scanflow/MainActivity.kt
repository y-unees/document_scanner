package app.scanflow.scanflow

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    private data class PendingExport(val source: File, val result: MethodChannel.Result)
    private val io = Executors.newSingleThreadExecutor()
    private var subjectSegmentation: SubjectSegmentation? = null
    private var ocrTools: OcrTools? = null
    private val qrTools = QrTools(this)
    private var pendingExport: PendingExport? = null
    private val exportLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { outcome -> finishExport(outcome.resultCode, outcome.data) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        qrTools.attach(flutterEngine.dartExecutor.binaryMessenger)
        ocrTools = OcrTools(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        subjectSegmentation = SubjectSegmentation(
            applicationContext, flutterEngine.dartExecutor.binaryMessenger
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.scanflow/files")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                when {
                    path == null -> result.error("invalid", "Missing source file", null)
                    call.method == "saveCopy" -> saveCopy(
                        File(path),
                        call.argument<String>("name") ?: "ScanFlow",
                        call.argument<String>("mime") ?: "application/octet-stream",
                        result
                    )
                    call.method == "pdfAccess" -> runIo(result) { pdfAccess(File(path)) }
                    call.method == "renderPdf" -> runIo(result) {
                        val maxEdge = (call.argument<Int>("maxEdge") ?: 1400).coerceIn(64, 1600)
                        renderPdf(File(path), call.argument<Int>("page") ?: 0, maxEdge)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun saveCopy(file: File, name: String, mime: String, result: MethodChannel.Result) {
        if (pendingExport != null) {
            result.error("busy", "A Save As dialog is already open", null)
            return
        }
        try {
            pendingExport = PendingExport(file, result)
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mime
                putExtra(Intent.EXTRA_TITLE, name)
            }
            exportLauncher.launch(intent)
        } catch (error: Exception) {
            pendingExport = null
            result.error("save", error.localizedMessage, null)
        }
    }

    private fun finishExport(resultCode: Int, data: Intent?) {
        val export = pendingExport ?: return
        pendingExport = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            export.result.success(false)
            return
        }
        runIo(export.result) {
            try {
                val output = contentResolver.openOutputStream(uri, "w")
                    ?: error("The selected location could not be opened")
                output.use { stream -> export.source.inputStream().use { it.copyTo(stream) } }
                true
            } catch (error: Exception) {
                runCatching { DocumentsContract.deleteDocument(contentResolver, uri) }
                throw error
            }
        }
    }

    // Opens the PDF without a password, using the same renderer as the preview.
    private fun pdfAccess(file: File): String {
        val descriptor = try {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } catch (_: Exception) {
            return "unknown"
        }
        // The renderer owns the descriptor once it opens. Close it here only on failure.
        val renderer = try {
            PdfRenderer(descriptor)
        } catch (error: Exception) {
            runCatching { descriptor.close() }
            // SecurityException: a password is required, or the security scheme is unsupported.
            return if (error is SecurityException) "protected" else "unknown"
        }
        return renderer.use { if (it.pageCount > 0) "readable" else "unknown" }
    }

    private fun renderPdf(file: File, index: Int, maxEdge: Int): ByteArray =
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                renderer.openPage(index).use { page ->
                    val scale = maxEdge.toFloat() / max(page.width, page.height)
                    val width = max(1, (page.width * scale).roundToInt())
                    val height = max(1, (page.height * scale).roundToInt())
                    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                    try {
                        bitmap.eraseColor(Color.WHITE)
                        val matrix = Matrix().apply { setScale(scale, scale) }
                        page.render(bitmap, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        ByteArrayOutputStream().use { output ->
                            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
                            output.toByteArray()
                        }
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }

    private fun runIo(result: MethodChannel.Result, work: () -> Any) {
        io.execute {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread { result.error("file", error.localizedMessage, null) }
            }
        }
    }

    override fun onDestroy() {
        ocrTools?.close()
        qrTools.close()
        subjectSegmentation?.close()
        io.shutdown()
        super.onDestroy()
    }
}
