package com.rustyferry.mob

import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import org.json.JSONObject

class FerryModule(private val context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
  companion object {
    const val NAME = "Ferry"
    private const val LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"
    private val library by lazy { System.loadLibrary("ferry_mobile") }

    @JvmStatic external fun dispatch(input: String): String

    internal fun callRust(input: String): String {
      library
      return dispatch(input)
    }
  }

  private val worker = Executors.newSingleThreadExecutor()
  private val folderWorker = Executors.newSingleThreadExecutor()
  private val saved = SavedFiles(context)
  private val documents = FerryDocuments(context)
  private val folder by lazy { ReceiveFolder(context, documents.inbox, saved) }
  private val preferences by lazy { context.getSharedPreferences("ferry", Context.MODE_PRIVATE) }
  private var multicast: WifiManager.MulticastLock? = null
  private val pending = ConcurrentHashMap.newKeySet<CompletableFuture<*>>()
  @Volatile private var closed = false

  override fun getName() = NAME

  @ReactMethod
  fun request(input: String, promise: Promise) {
    try {
      val request = JSONObject(input)
      val queue = when (request.optString("op")) {
        "folder", "chooseFolder", "resetFolder", "downloadsFolder", "copyReceived" -> folderWorker
        else -> worker
      }
      queue.execute {
        try {
          check(!closed) { "Ferry is closed" }
          promise.resolve(route(input, request))
        } catch (error: Exception) {
          promise.reject("E_FERRY", error)
        } catch (error: LinkageError) {
          promise.reject("E_FERRY_NATIVE", error)
        }
      }
    } catch (error: Exception) {
      promise.reject("E_FERRY", error)
    }
  }

  private fun route(input: String, request: JSONObject): String {
    return when (request.optString("op")) {
      "folder" -> folder.current()
      "chooseFolder" -> folder.choose(prompt(folder.pickerStart()) { it.chooseFolder })
      "resetFolder" -> folder.reset(inboxOnly = true)
      "downloadsFolder" -> folder.reset(inboxOnly = false)
      "copyReceived" -> folder.copyReceived(request.getJSONArray("paths"))
      "preferences" -> JSONObject()
        .put("enabled", preferences.getBoolean("enabled", true))
        .put("name", preferences.getString("name", ""))
        .put("autoAccept", preferences.getBoolean("autoAccept", false)).toString()
      "savePreferences" -> {
        require(request.opt("enabled") is Boolean && request.opt("name") is String &&
            request.opt("autoAccept") is Boolean) { "Expected enabled, name and autoAccept preferences" }
        check(preferences.edit()
          .putBoolean("enabled", request.getBoolean("enabled"))
          .putString("name", request.getString("name"))
          .putBoolean("autoAccept", request.getBoolean("autoAccept"))
          .commit()) { "Cannot save Ferry preferences" }
        "{}"
      }
      "start" -> start(request)
      "stop" -> stop(input)
      "send", "retry", "answer", "poll" -> callRust(input).also { response ->
        if (request.getString("op") != "poll" || !TransferService.running) {
          val reply = JSONObject(response)
          val active = when (request.getString("op")) {
            "poll" -> reply.optJSONObject("activity")?.optJSONObject("transfers")?.let { transfers ->
              transfers.keys().asSequence().any { transfers.getJSONObject(it).isNull("result") }
            } == true
            "answer" -> request.optBoolean("yes") && !reply.has("error")
            else -> reply.opt("id") is Number && !reply.has("error")
          }
          if (active) TransferService.start(context.applicationContext)
        }
      }
      "sharedFiles" -> {
        val streams = (context.applicationContext as MainApplication).sharedFiles.poll()
          ?: return "{\"files\":[]}"
        require(streams.isNotEmpty()) { "Share a file, not a text selection or link." }
        require(streams.all { uri ->
          uri.scheme == "content" && !uri.authority.isNullOrBlank() &&
            uri.authority?.substringAfterLast('@') != "${context.packageName}.ferry.files"
        }) { "Only external content files can be shared." }
        documents.stage(streams.distinct())
      }
      "pick" -> documents.stage(prompt(arrayOf("*/*")) { it.pick })
      "clear" -> documents.clear(request.getJSONArray("paths"))
      "inspect" -> documents.inspect(request.getJSONArray("paths"))
      "open" -> documents.openFile(request.getString("path"))
      "saved" -> saved.lookup(request.getJSONArray("paths"))
      "share" -> documents.share(request.getString("path"))
      "export" -> {
        val source = documents.receivedFile(request.getString("path"))
        val destination = prompt(source.name) { it.export }
        if (destination != null) {
          documents.export(source, destination)
          saved.record(listOf(source))
        }
        JSONObject().put("saved", destination != null).toString()
      }
      else -> callRust(input)
    }
  }

  private fun start(request: JSONObject): String {
    val enabled = request.optBoolean("enabled", true)
    if (!enabled) releaseMulticast()
    if (enabled && Build.VERSION.SDK_INT >= 37 && context.checkSelfPermission(LOCAL_NETWORK) != PackageManager.PERMISSION_GRANTED) {
      check(prompt(LOCAL_NETWORK) { it.permission }) { "Local network permission denied" }
    }
    request.put("state", context.noBackupFilesDir.absolutePath)
        .put("inbox", documents.inbox.absolutePath)
        .put("name", deviceName())
    if (enabled && multicast == null) {
      val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
      multicast = wifi?.createMulticastLock("RustyFerry")?.apply {
        setReferenceCounted(false)
        acquire()
      }
    }
    var started = false
    try {
      val response = callRust(request.toString())
      started = !JSONObject(response).has("error")
      if (started && enabled && Build.VERSION.SDK_INT >= 33 &&
          context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
          !preferences.getBoolean("notificationsAsked", false)) {
        try {
          prompt(android.Manifest.permission.POST_NOTIFICATIONS) { it.permission }
          preferences.edit().putBoolean("notificationsAsked", true).apply()
        } catch (error: Exception) {
          android.util.Log.w(NAME, "Notification prompt unavailable", error)
        }
      }
      return response
    } finally {
      if (!started) releaseMulticast()
    }
  }

  private fun deviceName(): String {
    val suffix = preferences.getString("suffix", null) ?: UUID.randomUUID().toString().take(8).also {
      preferences.edit().putString("suffix", it).apply()
    }
    return "${Build.MODEL}-$suffix"
  }

  private fun stop(input: String): String = try {
    callRust(input)
  } finally {
    releaseMulticast()
  }

  private fun releaseMulticast() {
    multicast?.release()
    multicast = null
  }

  // Wait only on the worker so subsequent requests cannot overtake a permission or SAF result.
  private fun <I, O> prompt(input: I, dialog: (MainActivity) -> MainActivity.Dialog<I, O>): O {
    val result = CompletableFuture<O>()
    pending.add(result)
    try {
      check(!closed) { "Ferry is closed" }
      context.runOnUiQueueThread {
        if (!result.isDone) {
          try {
            val activity = context.currentActivity as? MainActivity ?: error("Activity unavailable")
            dialog(activity).launch(input, result)
          } catch (error: Exception) {
            result.completeExceptionally(error)
          }
        }
      }
      return result.get()
    } finally {
      pending.remove(result)
    }
  }

  override fun invalidate() {
    closed = true
    pending.forEach { it.cancel(false) }
    folderWorker.shutdown()
    worker.execute { releaseMulticast() }
    worker.shutdown()
    super.invalidate()
  }
}
