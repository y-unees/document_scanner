package app.scanflow.scanflow

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

internal class PdfTools(private val activity: MainActivity) {
    private data class Selection(val target: File, val result: MethodChannel.Result)
    private val worker = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null
    private var pending: Selection? = null
    private val picker = activity.registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        val job = pending
        pending = null
        if (job != null) {
            if (uri == null) job.result.success(null)
            else run(job.result) { copySelected(uri, job.target) }
        }
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "app.scanflow/protection").also {
            it.setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                when {
                    path == null -> result.error("input", "Missing PDF path.", null)
                    call.method == "choose" -> {
                        if (pending != null) {
                            result.error("busy", "A file picker is already open.", null)
                        } else {
                            pending = Selection(File(path), result)
                            try {
                                picker.launch(arrayOf("application/pdf"))
                            } catch (_: RuntimeException) {
                                pending = null
                                result.error("picker", "Could not open the PDF picker.", null)
                            }
                        }
                    }
                    call.method == "transform" -> {
                        val destination = call.argument<String>("destination")
                        val current = call.argument<ByteArray>("current")
                        val desired = call.argument<ByteArray>("desired")
                        val remove = call.argument<Boolean>("remove") == true
                        val signed = call.argument<Boolean>("signed") == true
                        run(result) {
                            try {
                                require(destination != null && path != destination)
                                check(libraryAvailable)
                                val code = transform(path, destination, current, desired, remove, signed)
                                if (code != 0) File(destination).delete()
                                code
                            } finally {
                                current?.fill(0)
                                desired?.fill(0)
                            }
                        }
                    }
                    call.method == "inspect" -> {
                        val current = call.argument<ByteArray>("current")
                        run(result) {
                            try {
                                check(libraryAvailable)
                                readPageCount(path, current)
                            } finally {
                                current?.fill(0)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun copySelected(uri: Uri, target: File): String {
        val resolver = activity.contentResolver
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: "Document.pdf"
        try {
            requireNotNull(resolver.openInputStream(uri)).use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
            return name
        } catch (error: Exception) {
            target.delete()
            throw error
        }
    }

    private fun run(result: MethodChannel.Result, work: () -> Any) {
        worker.execute {
            try {
                val value = work()
                activity.runOnUiThread { result.success(value) }
            } catch (_: Exception) {
                activity.runOnUiThread {
                    result.error("pdf", "Could not complete the PDF operation.", null)
                }
            } catch (_: LinkageError) {
                activity.runOnUiThread {
                    result.error("engine", "The PDF protection engine is unavailable.", null)
                }
            }
        }
    }

    private external fun transform(
        source: String, destination: String, current: ByteArray?,
        desired: ByteArray?, remove: Boolean, signed: Boolean,
    ): Int
    private external fun readPageCount(source: String, current: ByteArray?): Int

    fun close() {
        channel?.setMethodCallHandler(null)
        pending?.result?.success(null)
        pending = null
        worker.shutdown()
    }

    companion object {
        private val libraryAvailable: Boolean by lazy {
            try {
                System.loadLibrary("scanflow_pdf")
                true
            } catch (_: LinkageError) {
                false
            }
        }
    }
}
