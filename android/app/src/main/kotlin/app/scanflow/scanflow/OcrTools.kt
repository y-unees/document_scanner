package app.scanflow.scanflow

import android.content.Context
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.googlecode.tesseract.android.TessBaseAPI
import com.googlecode.tesseract.android.TessBaseAPI.PageIteratorLevel.RIL_BLOCK
import com.googlecode.tesseract.android.TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE
import com.googlecode.tesseract.android.TessBaseAPI.PageIteratorLevel.RIL_WORD
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

internal class OcrTools(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.scanflow/ocr")
    private val worker = Executors.newSingleThreadExecutor()
    private val ui = Handler(Looper.getMainLooper())
    private val requests = ConcurrentHashMap<Int, Request>()

    private class Request {
        @Volatile var cancelled = false
            private set
        private var active: TessBaseAPI? = null

        @Synchronized fun begin(engine: TessBaseAPI): Boolean {
            if (cancelled) return false
            active = engine
            return true
        }

        @Synchronized fun cancel() {
            cancelled = true
            active?.stop()
        }

        @Synchronized fun finish() {
            active = null
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Int>("id")
            when (call.method) {
                "cancel" -> {
                    id?.let { requests[it]?.cancel() }
                    result.success(null)
                }
                "recognize" -> {
                    val path = call.argument<String>("path")
                    val language = call.argument<String>("language")
                    if (id == null || path == null || language !in setOf("eng", "nep", "nep+eng")) {
                        result.error("input", "Choose a supported image and recognition language.", null)
                    } else {
                        recognize(id, path, language!!, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun recognize(id: Int, path: String, language: String, result: MethodChannel.Result) {
        val request = Request()
        if (requests.putIfAbsent(id, request) != null) {
            result.error("busy", "This text request is already running.", null)
            return
        }
        worker.execute {
            try {
                val value = if (request.cancelled) null else read(path, language, request)
                ui.post { result.success(if (request.cancelled) null else value) }
            } catch (_: Exception) {
                ui.post {
                    if (request.cancelled) result.success(null)
                    else result.error("recognition", "Could not recognize text in this image.", null)
                }
            } catch (_: LinkageError) {
                ui.post { result.error("runtime", "The offline text engine is unavailable.", null) }
            } finally {
                requests.remove(id, request)
            }
        }
    }

    private fun modelDirectory(language: String): File {
        val root = File(context.filesDir, "ocr-4.1.0")
        val directory = File(root, "tessdata").apply { mkdirs() }
        for (code in language.split('+')) {
            val name = "$code.traineddata"
            val model = File(directory, name)
            if (model.isFile && model.length() > 0) continue
            val staging = File(directory, "$name.tmp")
            context.assets.open("ocr/tessdata/$name").use { input ->
                FileOutputStream(staging).use { output ->
                    input.copyTo(output)
                    output.fd.sync()
                }
            }
            check(staging.renameTo(model))
        }
        return root
    }

    private fun read(path: String, language: String, request: Request): Map<String, Any>? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0 &&
            bounds.outWidth.toLong() * bounds.outHeight <= 6_250_000)
        val bitmap = requireNotNull(BitmapFactory.decodeFile(path))
        try {
            val engine = TessBaseAPI()
            try {
                check(engine.init(modelDirectory(language).absolutePath, language, TessBaseAPI.OEM_LSTM_ONLY))
                engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
                engine.setImage(bitmap)
                if (!request.begin(engine)) return null
                val text = engine.getUTF8Text().orEmpty()
                val words = mutableListOf<Map<String, Any>>()
                val iterator = if (text.isBlank() || request.cancelled) null else engine.resultIterator
                var block = -1
                var line = -1
                if (iterator != null) {
                    try {
                        iterator.begin()
                        do {
                            if (block < 0 || iterator.isAtBeginningOf(RIL_BLOCK)) block++
                            if (line < 0 || iterator.isAtBeginningOf(RIL_TEXTLINE)) line++
                            val word = iterator.getUTF8Text(RIL_WORD)?.trim().orEmpty()
                            val box = iterator.getBoundingBox(RIL_WORD)
                            if (word.isNotEmpty() && box != null && box.size == 4) {
                                words.add(mapOf(
                                    "text" to word, "box" to box.toList(),
                                    "block" to block, "line" to line,
                                    "confidence" to iterator.confidence(RIL_WORD).toDouble(),
                                ))
                            }
                        } while (!request.cancelled && iterator.next(RIL_WORD))
                    } finally {
                        iterator.delete()
                    }
                }
                return mapOf("text" to text, "width" to bitmap.width, "height" to bitmap.height, "words" to words)
            } finally {
                request.finish()
                engine.recycle()
            }
        } finally {
            bitmap.recycle()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        requests.values.forEach(Request::cancel)
        worker.shutdown()
    }
}
