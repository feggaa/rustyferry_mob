package com.rustyferry.mob

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import androidx.core.content.FileProvider
import android.content.Context
import android.graphics.Bitmap
import android.media.ThumbnailUtils
import android.util.Size
import android.webkit.MimeTypeMap
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

internal class FerryDocuments(private val context: Context) {
  private val resolver get() = context.contentResolver
  private val staging by lazy { File(context.cacheDir, "ferry-outgoing").canonicalFile }
  private val previews by lazy { File(context.cacheDir, "ferry-previews").canonicalFile }
  private val stagedPreviews = mutableMapOf<String, File>()
  val inbox by lazy {
    File(context.filesDir, "ferry-inbox").canonicalFile.apply {
      check(mkdirs() || isDirectory) { "Cannot create inbox" }
    }
  }

  fun stage(uris: List<Uri>): String {
    val files = mutableListOf<File>()
    try {
      for (uri in uris) {
        require(uri.scheme == ContentResolver.SCHEME_CONTENT) { "Invalid document URI" }
        val name = displayName(uri)
        // A separate directory preserves duplicate names without overwriting earlier selections.
        val directory = File(staging, UUID.randomUUID().toString())
        check(directory.mkdirs()) { "Cannot create staging directory" }
        val target = File(directory, name)
        files.add(target)
        checkNotNull(resolver.openInputStream(uri)).use { input ->
          target.outputStream().use { output -> input.copyTo(output) }
        }
      }
      val details = files.map(::describe)
      details.forEachIndexed { index, item ->
        item.optString("previewPath").takeIf(String::isNotEmpty)?.let { path ->
          stagedPreviews[files[index].absolutePath] = File(path)
        }
      }
      return JSONObject().put("files", JSONArray(details)).toString()
    } catch (error: Exception) {
      files.forEach { file -> file.delete(); file.parentFile?.delete() }
      throw error
    }
  }

  fun inspect(paths: JSONArray): String =
    JSONObject().put("files", JSONArray((0 until paths.length()).mapNotNull { index ->
      val file = File(paths.getString(index)).canonicalFile
      if (!file.isFile || !file.path.startsWith(inbox.path + File.separator)) null else describe(file)
    })).toString()

  private fun describe(file: File): JSONObject {
    val extension = file.extension.lowercase()
    val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension).orEmpty()
    val mediaType = when {
      mime.startsWith("image/") -> "image"
      mime.startsWith("video/") -> "video"
      else -> "file"
    }
    val thumbnail = if (mediaType == "file") null else createPreview(file, mediaType)
    return JSONObject().put("path", file.absolutePath)
      .put("name", file.name)
      .put("size", file.length())
      .put("mime", mime)
      .put("mediaType", mediaType)
      .put("previewPath", thumbnail?.absolutePath)
  }

  private fun createPreview(file: File, mediaType: String): File? {
    val bitmap = runCatching {
      if (mediaType == "video") {
        ThumbnailUtils.createVideoThumbnail(file, Size(480, 360), null)
      } else {
        ThumbnailUtils.createImageThumbnail(file, Size(480, 360), null)
      }
    }.getOrNull() ?: return null
    return try {
      check(previews.mkdirs() || previews.isDirectory) { "Cannot create preview directory" }
      File(previews, "${UUID.randomUUID()}.jpg").also { thumbnail ->
        FileOutputStream(thumbnail).use { output ->
          check(bitmap.compress(Bitmap.CompressFormat.JPEG, 82, output)) { "Cannot save preview" }
        }
      }
    } finally {
      bitmap.recycle()
    }
  }

  private fun displayName(uri: Uri): String {
    val column = OpenableColumns.DISPLAY_NAME
    val name = resolver.query(uri, arrayOf(column), null, null, null)?.use { cursor ->
      if (cursor.moveToFirst()) cursor.getString(cursor.getColumnIndexOrThrow(column)) else null
    }
    return name?.takeIf {
      it.isNotBlank() && it != "." && it != ".." && it.none { c -> c == '/' || c == '\\' || c.isISOControl() } &&
          it.toByteArray().size <= 255
    } ?: "document"
  }

  fun clear(paths: JSONArray): String {
    for (index in 0 until paths.length()) {
      val file = File(paths.getString(index))
      val directory = file.parentFile ?: continue
      if (directory.parentFile != staging || file.canonicalFile != file || !file.isFile) continue
      check(file.delete()) { "Cannot remove staged file" }
      stagedPreviews.remove(file.absolutePath)?.let { preview ->
        check(!preview.exists() || preview.delete()) { "Cannot remove staged preview" }
      }
      directory.delete()
    }
    return "{}"
  }

  fun openFile(path: String): String {
    val file = File(path).canonicalFile
    require(file.isFile && (file.startsWith(inbox) || file.parentFile?.parentFile == staging)) {
      "This file is no longer available."
    }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.ferry.files", file)
    val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
    val intent = Intent(Intent.ACTION_VIEW).apply {
      setDataAndType(uri, mime ?: "*/*")
      addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    try {
      context.startActivity(intent)
    } catch (error: ActivityNotFoundException) {
      throw IllegalStateException("No installed app can open this file.", error)
    }
    return "{}"
  }

  fun receivedFile(path: String): File {
    val source = File(path).canonicalFile
    require(source.startsWith(inbox) && source.isFile) { "Not an inbox file" }
    return source
  }

  fun share(path: String): String {
    val file = receivedFile(path)
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.ferry.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
      type = resolver.getType(uri) ?: "application/octet-stream"
      putExtra(Intent.EXTRA_STREAM, uri)
      clipData = android.content.ClipData.newRawUri(file.name, uri)
      addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    return "{}"
  }

  fun export(source: File, destination: Uri) {
    require(destination.scheme == ContentResolver.SCHEME_CONTENT) { "Invalid document URI" }
    receivedFile(source.path).inputStream().use { input ->
      checkNotNull(resolver.openOutputStream(destination, "wt")).use { output -> input.copyTo(output) }
    }
  }
}
