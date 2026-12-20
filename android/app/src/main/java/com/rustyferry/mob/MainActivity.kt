package com.rustyferry.mob

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.IntentCompat
import com.facebook.react.ReactActivity
import com.facebook.react.ReactActivityDelegate
import com.facebook.react.defaults.DefaultReactActivityDelegate
import java.util.concurrent.CompletableFuture

class MainActivity : ReactActivity() {
  internal val pick = Dialog(ActivityResultContracts.OpenMultipleDocuments())
  internal val export = Dialog(ActivityResultContracts.CreateDocument("application/octet-stream"))
  internal val permission = Dialog(ActivityResultContracts.RequestPermission())
  internal val chooseFolder = Dialog(ActivityResultContracts.OpenDocumentTree())

  internal inner class Dialog<I, O>(contract: ActivityResultContract<I, O>) {
    private var pending: CompletableFuture<O>? = null
    private val launcher = registerForActivityResult(contract) { result ->
      pending?.complete(result)
      pending = null
    }

    fun launch(input: I, future: CompletableFuture<O>) {
      check(!isFinishing && !isDestroyed && pending == null) { "Activity unavailable" }
      pending = future
      try {
        launcher.launch(input)
      } catch (error: Exception) {
        pending = null
        throw error
      }
    }

    fun cancel() {
      pending?.cancel(false)
      pending = null
    }
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
      receiveShare(intent)
    }
    super.onCreate(savedInstanceState)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    receiveShare(intent)
  }

  private fun receiveShare(intent: Intent) {
    val streams = when (intent.action) {
      Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
      Intent.ACTION_SEND_MULTIPLE -> IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
      else -> return
    }
    val uris = streams.ifEmpty {
      val clip = intent.clipData ?: return@ifEmpty emptyList()
      (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
    }
    val app = application as MainApplication
    app.sharedFiles.add(uris)
    app.reactHost.currentReactContext?.emitDeviceEvent("FerrySharedFiles")
  }

  override fun onDestroy() {
    pick.cancel()
    export.cancel()
    permission.cancel()
    chooseFolder.cancel()
    super.onDestroy()
  }

  /**
   * Returns the name of the main component registered from JavaScript. This is used to schedule
   * rendering of the component.
   */
  override fun getMainComponentName(): String = "rustyferry_mob"

  /**
   * Returns the instance of the [ReactActivityDelegate].
   */
  override fun createReactActivityDelegate(): ReactActivityDelegate =
      DefaultReactActivityDelegate(this, mainComponentName)
}
