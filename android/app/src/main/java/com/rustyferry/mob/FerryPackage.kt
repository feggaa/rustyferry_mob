package com.rustyferry.mob

import com.facebook.react.BaseReactPackage
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.module.model.ReactModuleInfo
import com.facebook.react.module.model.ReactModuleInfoProvider

internal class FerryPackage : BaseReactPackage() {
  override fun getModule(name: String, reactContext: ReactApplicationContext) =
      if (name == FerryModule.NAME) FerryModule(reactContext) else null

  override fun getReactModuleInfoProvider() = ReactModuleInfoProvider {
    mapOf(FerryModule.NAME to ReactModuleInfo(
        name = FerryModule.NAME,
        className = FerryModule::class.java.name,
        canOverrideExistingModule = false,
        needsEagerInit = false,
        isCxxModule = false,
        isTurboModule = false,
    ))
  }
}
