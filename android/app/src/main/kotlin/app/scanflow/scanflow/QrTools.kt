package app.scanflow.scanflow

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.PersistableBundle
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class QrTools(private val activity: MainActivity) {
    private val worker = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null
    private var pendingWifi: MethodChannel.Result? = null
    private var pendingCamera: MethodChannel.Result? = null
    private val requestCamera = activity.registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        pendingCamera?.success(granted)
        pendingCamera = null
    }
    private val addNetwork = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { outcome ->
        val status = if (outcome.resultCode != Activity.RESULT_OK) {
            "cancelled"
        } else {
            when (outcome.data?.getIntegerArrayListExtra(Settings.EXTRA_WIFI_NETWORK_RESULT_LIST)?.firstOrNull()) {
                Settings.ADD_WIFI_RESULT_SUCCESS -> "saved"
                Settings.ADD_WIFI_RESULT_ALREADY_EXISTS -> "exists"
                else -> "failed"
            }
        }
        pendingWifi?.success(status)
        pendingWifi = null
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "app.scanflow/qr").also {
            it.setMethodCallHandler(::handle)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "cameraPermission" -> cameraPermission(result)
            "frame", "image" -> worker.execute {
                try {
                    val decoded = if (call.method == "frame") readFrame(call) else readImage(call)
                    activity.runOnUiThread { result.success(decoded) }
                } catch (_: Exception) {
                    activity.runOnUiThread { result.error("decode", "Could not read the image.", null) }
                }
            }
            "wifi" -> saveWifi(call, result)
            "wifiSettings" -> result.success(open(Intent(Settings.ACTION_WIFI_SETTINGS)))
            "copy" -> {
                val value = call.argument<String>("value").orEmpty()
                val clip = ClipData.newPlainText("QR content", value)
                if (call.argument<Boolean>("sensitive") == true) {
                    clip.description.extras = PersistableBundle().apply {
                        putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                    }
                }
                activity.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                result.success(null)
            }
            "open" -> result.success(openAction(call))
            else -> result.notImplemented()
        }
    }

    private fun cameraPermission(result: MethodChannel.Result) {
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
        } else if (pendingCamera != null) {
            result.success(false)
        } else {
            pendingCamera = result
            try {
                requestCamera.launch(Manifest.permission.CAMERA)
            } catch (_: IllegalStateException) {
                pendingCamera = null
                result.success(false)
            }
        }
    }

    private fun readFrame(call: MethodCall): String? {
        val bytes = call.argument<ByteArray>("bytes") ?: return null
        val width = call.argument<Int>("width") ?: return null
        val height = call.argument<Int>("height") ?: return null
        val stride = call.argument<Int>("stride") ?: return null
        if (width <= 0 || height <= 0 || stride < width || bytes.size < (height - 1) * stride + width) return null
        return decode(PlanarYUVLuminanceSource(bytes, stride, height, 0, 0, width, height, false))
    }

    private fun readImage(call: MethodCall): String? {
        val path = call.argument<String>("path") ?: return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0)
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2400) sample *= 2
        val bitmap = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply {
            inSampleSize = sample
        }) ?: throw IllegalArgumentException()
        val source = try {
            val pixels = IntArray(bitmap.width * bitmap.height)
            bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            RGBLuminanceSource(bitmap.width, bitmap.height, pixels)
        } finally {
            bitmap.recycle()
        }
        return decode(source) ?: decode(source.invert())
    }

    private fun decode(source: LuminanceSource): String? = try {
        QRCodeReader().decode(
            BinaryBitmap(HybridBinarizer(source)), mapOf(DecodeHintType.TRY_HARDER to true)
        ).text
    } catch (_: ReaderException) {
        null
    }

    private fun saveWifi(call: MethodCall, result: MethodChannel.Result) {
        if (pendingWifi != null) {
            result.success("busy")
            return
        }
        val security = call.argument<String>("security")
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
            security !in setOf("NOPASS", "WPA", "WPA2", "WPA3", "SAE")) {
            result.success("unsupported")
            return
        }
        try {
            val builder = WifiNetworkSuggestion.Builder()
                .setSsid(call.argument<String>("ssid").orEmpty())
                .setIsHiddenSsid(call.argument<Boolean>("hidden") == true)
            val password = call.argument<String>("password").orEmpty()
            when (security) {
                "WPA", "WPA2" -> builder.setWpa2Passphrase(password)
                "WPA3", "SAE" -> builder.setWpa3Passphrase(password)
            }
            val intent = Intent(Settings.ACTION_WIFI_ADD_NETWORKS).putParcelableArrayListExtra(
                Settings.EXTRA_WIFI_NETWORK_LIST, arrayListOf(builder.build())
            )
            pendingWifi = result
            addNetwork.launch(intent)
        } catch (_: RuntimeException) {
            pendingWifi = null
            result.success("unsupported")
        }
    }

    private fun openAction(call: MethodCall): Boolean {
        val value = call.argument<String>("value") ?: return false
        val uri = Uri.parse(value)
        val intent = when (call.argument<String>("kind")) {
            "website" -> {
                if (uri.scheme?.lowercase() !in setOf("http", "https") ||
                    uri.host.isNullOrEmpty() || uri.userInfo != null) return false
                Intent(Intent.ACTION_VIEW, uri)
            }
            "phone" -> Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", value, null))
            "email" -> Intent(Intent.ACTION_SENDTO, Uri.fromParts("mailto", value, null))
            "sms" -> Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", value, null))
                .putExtra("sms_body", call.argument<String>("body"))
            "location" -> Intent(Intent.ACTION_VIEW, Uri.parse("geo:$value"))
            else -> return false
        }
        return open(intent)
    }

    private fun open(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (_: RuntimeException) {
        false
    }

    fun close() {
        channel?.setMethodCallHandler(null)
        pendingCamera?.success(false)
        pendingCamera = null
        pendingWifi?.success("cancelled")
        pendingWifi = null
        worker.shutdownNow()
    }
}
