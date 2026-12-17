package com.example.mobile_iii_3d

import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val shareChannelName = "br.com.bruejeff3d/share_media"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "shareFile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                try {
                    val bytes = call.argument<ByteArray>("bytes")
                    val rawFileName = call.argument<String>("fileName") ?: "orcamento.bin"
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    val title = call.argument<String>("title")
                    val text = call.argument<String>("text")

                    if (bytes == null || bytes.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }

                    val shareDir = File(cacheDir, "shared_media")
                    if (!shareDir.exists()) {
                        shareDir.mkdirs()
                    }
                    // Limpa arquivos temporários antigos (> 1h) para não acumular cache
                    val cutoff = System.currentTimeMillis() - 3_600_000L
                    shareDir.listFiles()?.forEach { existing ->
                        if (existing.lastModified() < cutoff) {
                            existing.delete()
                        }
                    }

                    val safeName = File(rawFileName).name
                        .replace(Regex("[^a-zA-Z0-9._-]"), "_")
                        .ifBlank { "orcamento.bin" }
                    val targetFile = File(shareDir, safeName)
                    targetFile.writeBytes(bytes)

                    val authority = "$packageName.media_share_provider"
                    val contentUri = FileProvider.getUriForFile(this, authority, targetFile)

                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = mimeType
                        putExtra(Intent.EXTRA_STREAM, contentUri)
                        if (!text.isNullOrBlank()) {
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        if (!title.isNullOrBlank()) {
                            putExtra(Intent.EXTRA_SUBJECT, title)
                        }
                        clipData = ClipData.newUri(contentResolver, safeName, contentUri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }

                    val chooser = Intent.createChooser(
                        sendIntent,
                        if (!title.isNullOrBlank()) title else "Enviar orçamento",
                    )
                    chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(chooser)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_ERROR", e.message, null)
                }
            }
    }
}
