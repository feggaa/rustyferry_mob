package com.rustyferry.mob

import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.webkit.MimeTypeMap
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

internal class ReceiveFolder(context: Context, private val inbox: File, private val saved: SavedFiles) {
  private val resolver = context.contentResolver
  private val preferences = context.getSharedPreferences("ferry", Context.MODE_PRIVATE)
  private val access = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
  private val tree get() = preferences.getString("receiveTree", null)?.let(Uri::parse)

  private fun root(uri: Uri): Uri =
    DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))

  private fun describe(uri: Uri?): String {
    val name = if (uri == null) "" else {
      val columns = arrayOf(Document.COLUMN_DISPLAY_NAME, Document.COLUMN_FLAGS)
      checkNotNull(resolver.query(root(uri), columns, null, null, null)).use { cursor ->
        check(cursor.moveToFirst()) { "Receive folder is unavailable" }
        check(cursor.getInt(1) and Document.FLAG_DIR_SUPPORTS_CREATE != 0) { "Receive folder is read-only" }
        checkNotNull(cursor.getString(0)) { "Cannot read receive folder name" }
      }
    }
    return JSONObject().put("folder", name).toString()
  }

  private val downloadsPath = "${Environment.DIRECTORY_DOWNLOADS}/RustyFerry"
  private val useDownloads get() = Build.VERSION.SDK_INT >= 29 && !preferences.getBoolean("inboxOnly", false)

  fun current(): String {
    val uri = tree
    if (uri == null) {
      return JSONObject().put("folder", if (useDownloads) downloadsPath else "")
        .put("downloads", useDownloads).toString()
    }
    check(resolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission && it.isWritePermission }) {
      "Folder access expired. Choose the folder again in Settings."
    }
    return describe(uri)
  }

  fun pickerStart(): Uri? {
    if (Build.VERSION.SDK_INT < 26) return null
    // The storage root cannot be granted on modern Android.
    return DocumentsContract.buildDocumentUri(
      "com.android.externalstorage.documents", "primary:${Environment.DIRECTORY_DOCUMENTS}"
    )
  }

  fun choose(uri: Uri?): String {
    if (uri == null) return current()
    require(uri.scheme == ContentResolver.SCHEME_CONTENT && DocumentsContract.isTreeUri(uri)) { "Invalid folder URI" }
    val previous = tree
    val result = describe(uri)
    resolver.takePersistableUriPermission(uri, access)
    if (!preferences.edit().putString("receiveTree", uri.toString()).remove("inboxOnly").commit()) {
      if (previous != uri) release(uri)
      error("Cannot save receive folder")
    }
    if (previous != null && previous != uri) release(previous)
    return result
  }

  private fun release(uri: Uri) {
    try {
      resolver.releasePersistableUriPermission(uri, access)
    } catch (error: SecurityException) {
      // A revoked grant must not prevent resetting or replacing the folder.
      if (resolver.persistedUriPermissions.any { it.uri == uri }) throw error
    }
  }

  fun reset(inboxOnly: Boolean): String {
    check(inboxOnly || Build.VERSION.SDK_INT >= 29) { "Downloads requires Android 10 or newer" }
    val previous = tree
    check(preferences.edit().remove("receiveTree").putBoolean("inboxOnly", inboxOnly).commit()) {
      "Cannot reset receive folder"
    }
    previous?.let(::release)
    return current()
  }

  fun copyReceived(paths: JSONArray): String {
    val uri = tree
    if (uri == null && !useDownloads) return "{}"
    val sources = (0 until paths.length()).map { index ->
      val source = File(paths.getString(index))
      require(source.isAbsolute && source.parentFile == inbox && source.canonicalFile == source) {
        "Not a top-level inbox item"
      }
      source
    }
    if (uri == null) {
      check(Build.VERSION.SDK_INT >= 29)
      copyToDownloads(sources)
      return "{}"
    }
    val destination = root(uri)
    val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
    val names = mutableSetOf<String>()
    val ids = mutableSetOf<String>()
    val columns = arrayOf(Document.COLUMN_DISPLAY_NAME, Document.COLUMN_DOCUMENT_ID)
    checkNotNull(resolver.query(children, columns, null, null, null)).use { cursor ->
      while (cursor.moveToNext()) {
        names.add(cursor.getString(0).lowercase())
        ids.add(cursor.getString(1))
      }
    }
    for (source in sources) {
      val name = availableName(source, names)
      val created = create(source, destination, name)
      check(ids.add(DocumentsContract.getDocumentId(created))) { "Receive destination already exists" }
      saved.record(copyContents(source, created))
    }
    return "{}"
  }

  @android.annotation.TargetApi(29)
  private fun copyToDownloads(sources: List<File>) {
    val pending = ArrayDeque(sources)
    while (pending.isNotEmpty()) {
      val source = pending.removeLast()
      require(source.canonicalFile == source && source.startsWith(inbox)) { "Invalid inbox path" }
      if (source.isDirectory) {
        pending.addAll(checkNotNull(source.listFiles()) { "Cannot read inbox directory" }.asList())
      } else {
        check(source.isFile) { "Inbox item unavailable" }
        publishDownload(source)
        saved.record(listOf(source))
      }
    }
  }

  @android.annotation.TargetApi(29)
  private fun publishDownload(source: File) {
    val parent = source.relativeTo(inbox).parent
    val values = ContentValues().apply {
      put(MediaStore.MediaColumns.RELATIVE_PATH, if (parent == null) downloadsPath else "$downloadsPath/$parent")
      put(MediaStore.MediaColumns.DISPLAY_NAME, source.name)
      put(MediaStore.MediaColumns.MIME_TYPE, fileMime(source))
      put(MediaStore.MediaColumns.IS_PENDING, 1)
    }
    val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)) {
      "Cannot create download"
    }
    try {
      source.inputStream().use { input ->
        checkNotNull(resolver.openOutputStream(uri, "w")).use { output -> input.copyTo(output) }
      }
      val publish = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
      check(resolver.update(uri, publish, null, null) == 1) { "Cannot publish download" }
    } catch (error: Exception) {
      try {
        resolver.delete(uri, null, null)
      } catch (cleanup: Exception) {
        error.addSuppressed(cleanup)
      }
      throw error
    }
  }

  private fun fileMime(source: File): String =
    MimeTypeMap.getSingleton().getMimeTypeFromExtension(source.extension.lowercase())
      ?: "application/octet-stream"

  private fun availableName(source: File, names: MutableSet<String>): String {
    val extension = if (source.isFile && source.name.lastIndexOf('.') > 0) ".${source.extension}" else ""
    val stem = source.name.removeSuffix(extension)
    var name = source.name
    var number = 1
    while (!names.add(name.lowercase())) name = "$stem (${number++})$extension"
    return name
  }

  private fun create(source: File, parent: Uri, name: String): Uri {
    require(source.canonicalFile == source && source.startsWith(inbox)) { "Invalid inbox path" }
    val mime = when {
      source.isDirectory -> Document.MIME_TYPE_DIR
      source.isFile -> fileMime(source)
      else -> error("Inbox item unavailable")
    }
    return checkNotNull(DocumentsContract.createDocument(resolver, parent, mime, name)) {
      "Cannot create receive destination"
    }
  }

  private fun copyContents(source: File, target: Uri): List<File> {
    val copied = mutableListOf<File>()
    try {
      val pending = ArrayDeque<Pair<File, Uri>>()
      pending.add(source to target)
      while (pending.isNotEmpty()) {
        val (file, uri) = pending.removeLast()
        require(file.canonicalFile == file && file.startsWith(inbox)) { "Invalid inbox path" }
        if (file.isDirectory) {
          val children = checkNotNull(file.listFiles()) { "Cannot read inbox directory" }
          val names = mutableSetOf<String>()
          val ids = mutableSetOf<String>()
          for (child in children) {
            val created = create(child, uri, availableName(child, names))
            check(ids.add(DocumentsContract.getDocumentId(created))) { "Duplicate receive destination" }
            pending.add(child to created)
          }
        } else {
          file.inputStream().use { input ->
            checkNotNull(resolver.openOutputStream(uri, "w")).use { output -> input.copyTo(output) }
          }
          copied.add(file)
        }
      }
      return copied
    } catch (error: Exception) {
      try {
        DocumentsContract.deleteDocument(resolver, target)
      } catch (cleanup: Exception) {
        error.addSuppressed(cleanup)
      }
      throw error
    }
  }
}
