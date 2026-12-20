package com.rustyferry.mob

import android.content.Context
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

internal class SavedFiles(context: Context) {
  private val records = context.getSharedPreferences("ferry-saved", Context.MODE_PRIVATE)

  private fun version(file: File) = "${file.length()}:${file.lastModified()}"

  fun record(files: List<File>) {
    val editor = records.edit()
    for (file in files) editor.putString(file.path, version(file))
    editor.apply()
  }

  fun lookup(paths: JSONArray): String {
    val saved = JSONArray()
    for (index in 0 until paths.length()) {
      val path = paths.getString(index)
      val stored = records.getString(path, null) ?: continue
      if (stored == version(File(path))) saved.put(path)
    }
    return JSONObject().put("paths", saved).toString()
  }
}
