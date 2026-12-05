package app.scanflow.scanflow

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.FloatBuffer
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import kotlin.math.roundToInt

internal class SubjectSegmentation(
    private val context: Context,
    messenger: BinaryMessenger
) {
    private val channel = MethodChannel(messenger, "app.scanflow/segmentation")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var current: Job? = null // Main-thread state.
    private var session: OrtSession? = null // Worker-thread state.
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Number>("id")?.toLong()
            if (id == null) {
                result.error("invalid", "Missing processing request.", null)
            } else when (call.method) {
                "infer" -> infer(id, call.argument<ByteArray>("rgb"), result)
                "cancel" -> {
                    current?.takeIf { it.id == id }?.cancel()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun infer(id: Long, rgb: ByteArray?, result: MethodChannel.Result) {
        if (rgb == null || rgb.size != PIXELS * 3) {
            result.error("invalid", "The model requires a 320 × 320 RGB image.", null)
            return
        }
        if (current != null || closed) {
            result.error("busy", "Background removal is already in progress.", null)
            return
        }
        val job = Job(id)
        current = job
        worker.execute {
            try {
                val mask = predict(job, rgb)
                finish(job, result) { result.success(mask) }
            } catch (error: Exception) {
                finish(job, result) {
                    if (error is NoSubject) {
                        result.error("no_subject", "No distinct foreground was found. Try a clearer subject.", null)
                    } else {
                        Log.w(TAG, "Inference failed: ${error.javaClass.simpleName}")
                        result.error("inference", "Background removal failed. Try another image.", null)
                    }
                }
            } catch (_: LinkageError) {
                finish(job, result) {
                    result.error("runtime", "The offline model runtime is unavailable on this device.", null)
                }
            } catch (_: OutOfMemoryError) {
                finish(job, result) {
                    result.error("memory", "There is too little memory to remove the background.", null)
                }
            }
        }
    }

    private fun finish(job: Job, result: MethodChannel.Result, reply: () -> Unit) {
        main.post {
            if (current === job) current = null
            if (!closed) {
                if (job.cancelled) result.error("cancelled", "Background removal cancelled.", null)
                else reply()
            }
        }
    }

    private fun predict(job: Job, rgb: ByteArray): ByteArray {
        job.checkActive()
        val loadStarted = SystemClock.elapsedRealtime()
        val env = OrtEnvironment.getEnvironment()
        val cold = session == null
        val model = session ?: OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(2)
            options.setInterOpNumThreads(1)
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            val weights = context.assets.open("segmentation/u2netp.onnx").use { it.readBytes() }
            env.createSession(weights, options).also { session = it }
        }
        val modelLoadMs = if (cold) SystemClock.elapsedRealtime() - loadStarted else 0
        val input = model.inputNames.single()
        val output = model.outputNames.first() // The fused saliency head in the pinned graph.
        val values = FloatArray(rgb.size)
        val maxChannel = rgb.maxOf { it.toInt() and 255 }.coerceAtLeast(1).toFloat()
        for (pixel in 0 until PIXELS) {
            for (component in 0..2) {
                val value = (rgb[pixel * 3 + component].toInt() and 255) / maxChannel
                values[component * PIXELS + pixel] = (value - MEAN[component]) / STD[component]
            }
        }
        job.checkActive()
        val shape = longArrayOf(1, 3, EDGE.toLong(), EDGE.toLong())
        val tensorStart = SystemClock.elapsedRealtime()
        val probabilities = OnnxTensor.createTensor(env, FloatBuffer.wrap(values), shape).use { tensor ->
            OrtSession.RunOptions().use { options ->
                job.arm(options)
                try {
                    model.run(mapOf(input to tensor), setOf(output), options).use { result ->
                        val buffer = (result[0] as OnnxTensor).floatBuffer
                        check(buffer.remaining() == PIXELS)
                        FloatArray(PIXELS).also { buffer.get(it) }
                    }
                } finally {
                    job.disarm()
                }
            }
        }
        val inferenceMs = SystemClock.elapsedRealtime() - tensorStart
        job.checkActive()
        val lo = probabilities.min()
        val hi = probabilities.max()
        if (!lo.isFinite() || !hi.isFinite() || hi < 0.55f || hi - lo < 0.12f) {
            throw NoSubject()
        }
        val alpha = ByteArray(PIXELS)
        for (i in alpha.indices) {
            // Clamp uncertain tails while retaining soft alpha at subject boundaries.
            val normalized = (probabilities[i] - lo) / (hi - lo)
            alpha[i] = (((normalized - 0.04f) / 0.92f).coerceIn(0f, 1f) * 255).roundToInt().toByte()
        }
        val foreground = alpha.count { (it.toInt() and 255) >= 128 }
        if (foreground < PIXELS / 1000 || foreground > PIXELS * 0.998) throw NoSubject()
        Log.i(TAG, "cold=$cold modelLoadMs=$modelLoadMs inferenceMs=$inferenceMs")
        return alpha
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        current?.cancel()
        worker.execute { session?.close() }
        worker.shutdown()
    }

    private class Job(val id: Long) {
        @Volatile var cancelled = false
            private set
        private var options: OrtSession.RunOptions? = null

        fun checkActive() {
            if (cancelled) throw CancellationException()
        }

        @Synchronized fun arm(value: OrtSession.RunOptions) {
            checkActive()
            options = value
        }

        @Synchronized fun disarm() {
            options = null
        }

        @Synchronized fun cancel() {
            cancelled = true
            Log.i(TAG, "cancelled engineActive=${options != null}")
            runCatching { options?.setTerminate(true) }
        }
    }

    private class NoSubject : Exception()

    private companion object {
        const val TAG = "ScanFlowSegmentation"
        const val EDGE = 320
        const val PIXELS = EDGE * EDGE
        val MEAN = floatArrayOf(0.485f, 0.456f, 0.406f)
        val STD = floatArrayOf(0.229f, 0.224f, 0.225f)
    }
}
