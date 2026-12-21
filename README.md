# RustyFerry Mobile

React Native for Android and iOS, using the MIT-licensed [RustyFiles Ferry engine](https://github.com/gelenmedya/rustyfiles/tree/5710b42d7aa87fea2130ea7f342352ca220b9ccb/crates/rf-nearby) for local discovery, pairing and encrypted transfers. This is an independent client. The native bridges pass commands and status as JSON; file bytes stay outside JavaScript.

The mobile UI uses the dark [Deep Tide](https://github.com/gelenmedya/rustyfiles/blob/main/themes/deep-tide/theme.toml) palette from RustyFiles. Its [local colors](./src/styles/colors.ts) work offline.

## Share from another app

Select one or more files in Files, Photos or another app and choose **Share → RustyFerry**. Android opens Nearby directly. On iOS wait for the extension to finish, tap **Done**, then open RustyFerry manually. If the extension is hidden, check **More** in the share sheet.

Pair if needed, tap **Review** beside the destination, check the recipient and files, then tap **Send**. Nothing is sent automatically. Discarding the selection leaves the originals untouched.

Both platforms require a native rebuild. For iOS, use the same signing team for the app, **FerryShare** and **FerryActivity**. Register explicit IDs for `$(FERRY_BUNDLE_ID)`, `$(FERRY_BUNDLE_ID).FerryShare` and `$(FERRY_BUNDLE_ID).FerryActivity`. Enable the same App Group on the app and share extension provisioning profiles. The project defaults to `org.reactjs.native.example.rustyferry-mob` and `group.org.reactjs.native.example.rustyferry-mob`. Set `FERRY_BUNDLE_ID` and `FERRY_APP_GROUP` at project level for both configurations if your team uses other IDs. A wildcard profile without App Groups cannot sign this build.

## React Native layout

[App.tsx](./App.tsx) sets up the providers. [Home](./src/Home.tsx) owns navigation and the shared [Ferry session](./src/ferry.ts). Each tab lives in [screens](./src/screens/) and each UI component in [components](./src/components/). Animation hooks, styles and formatting helpers live in [hooks](./src/hooks/), [styles](./src/styles/) and [utils](./src/utils/).

Inbox actions use the statically bundled Feather font from React Native Vector Icons. Rebuild Android or reinstall iOS pods and rebuild after adding the font; Metro reloads alone cannot install it.

## Native prerequisites

Use Node 22.11+, `npm ci`, a current stable Rust toolchain, Git and the React Native platform prerequisites below. The native build steps compile the library in [rust](./rust); the first build needs network access for Cargo dependencies. Metro alone cannot load the native module.

- **Android:** The application ID is `com.rustyferry.mob`. Android installs it separately from the previous package, so existing pairings and Inbox files stay with the old installation. Install SDK 37 and NDK 28.2.13676358. Run `cargo install cargo-ndk` and `rustup target add armv7-linux-androideabi aarch64-linux-android i686-linux-android x86_64-linux-android`. Ensure Cargo is on Gradle's PATH. Allow local network access when prompted.
- **Android release APK:** Set `RUSTYFERRY_RELEASE_STORE_FILE`, `RUSTYFERRY_RELEASE_STORE_PASSWORD`, `RUSTYFERRY_RELEASE_KEY_ALIAS` and `RUSTYFERRY_RELEASE_KEY_PASSWORD` in the build environment, then run `cd android && ./gradlew assembleRelease`. Keep the keystore and passwords outside source control. The APK is written to `android/app/build/outputs/apk/release/app-release.apk`.
- **Rust checkout:** Keep a sibling `../rustyfiles` checkout with the `rf-nearby` Bonjour adapter. Cargo resolves this path on all platforms; Android still builds the pinned upstream engine.
- **iOS:** Run `rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios`. Install pods as described below and configure device signing. Allow **Local Network** when prompted. iOS advertises and browses `_rustyfiles._udp` through Apple Bonjour, without the raw multicast entitlement. Rust still handles peer visibility, pairing and encrypted transfers. If permission was denied, enable it in **Settings → Privacy & Security → Local Network** and reconnect.

## Share files

1. Keep both devices on the same Wi-Fi and the app in the foreground. **Nearby** discovers devices continuously and retries every 10 seconds while the list is empty. The receiver can tap **Make visible for 10 min**, open desktop Ferry settings, or run `ferry receive` on the CLI. Visibility defaults back to paired devices only. Allow multicast and direct UDP between devices.
2. Choose **Pair** on the sender. Confirm only if the six-digit codes match on both screens. The app keeps its own identity and pairings.
3. Tap **Send files** on a paired device. The system picker stages copies in the app cache, so leave space for the selected files. Review image/video thumbnails, file names and sizes before sending. Check incoming offer names and total size, then approve each manually. Monitor or cancel from **Transfers**. Background transfers are not guaranteed.
4. In **Inbox** or the send review, tap a file to open it. Android uses the default viewer or offers compatible apps with temporary read access. iOS uses the system preview or **Open In**. Rows show size and filename extension (for example, `2.4 MB · PDF`), or just size for files without an extension.
5. **Inbox** refreshes automatically when opened, when files arrive, when the app returns to the foreground, and every 10 seconds while visible. Tap the down arrow to **Save** a copy or the three connected dots to **Share** the file through the system share sheet. Save disappears after a successful manual export or automatic copy. This history survives restarts but does not track later deletions outside the app or copies made before tracking was added. Sharing or cancelling does not mark a file as saved.

## Background transfers and recovery

- **Android:** Active transfers use a foreground service and a partial wake lock. Allow notifications to see progress, speed and cancellation controls. Android can limit service starts from the background and impose time limits. Force-stopping the app ends execution.
- **iOS:** A background task requests limited time to finish. A Live Activity on supported devices displays progress; it cannot keep the process running. Keep Ferry open for long transfers. Suspension or force-quit can interrupt them.
- **Recovery:** Confirming Send retains a private copy until completion, cancellation, refusal or discard. If a connection drops or the process exits, reopen Ferry on both devices. With Ferry enabled, the sender retries eligible sends up to three times with the same nearby paired device (3, 6 and 12 second minimum delays). The receiver may need to accept again. Compatible partial files can resume; delivery is not exactly-once if the final confirmation was lost.
- **Transfers:** Use **Retry** for a manual attempt or **Discard** to remove the queued copy without touching the original. When no automatic attempts remain, the job waits for you. An interrupted receive must be retried by its sender.

## Settings

- **Ferry** turns local discovery, sending and receiving on or off. Inbox files stay accessible when sharing is off. Change the advertised **Device name** or clear it to restore the default.
- **Visible to everyone** allows new devices to find this phone for up to ten minutes. Visibility resets to paired devices only when Ferry restarts. **Paired devices** includes offline devices; **Forget** removes local trust.
- **Auto-accept paired devices** is off by default. When enabled, only paired devices can send without confirmation. Changes to the name, auto-accept or Ferry switch restart the session; finish transfers first.
- **Automatic copy** keeps originals in Inbox. Android 10+ defaults to shared `Download/RustyFerry` via MediaStore without broad storage access. The folder appears after the first file is copied. Existing custom destinations take priority. Older Android versions and iOS default to Inbox only.
- For a custom location, Android 8+ is asked to open **Documents**. If the picker opens at the storage root instead, tap **Documents**. Create or open a dedicated subfolder such as **RustyFerry**, then tap **Use this folder → Allow**. This is the permission request; there is no separate startup prompt. Android may block the storage or Download root. The grant persists across launches. If access is revoked, select the folder again when prompted. Failed copies remain in Inbox; export them manually with **Save**.
- Keep the app open until copying finishes. Cloud-backed folders may upload copies. **Use Inbox only** stops future copies without deleting existing ones; **Use Download/RustyFerry** restores the Android 10+ default.

# Getting Started

> **Note**: Make sure you have completed the [Set Up Your Environment](https://reactnative.dev/docs/set-up-your-environment) guide before proceeding.

## Step 1: Start Metro

First, you will need to run **Metro**, the JavaScript build tool for React Native.

To start the Metro dev server, run the following command from the root of your React Native project:

```sh
# Using npm
npm start

# OR using Yarn
yarn start
```

## Step 2: Build and run your app

With Metro running, open a new terminal window/pane from the root of your React Native project, and use one of the following commands to build and run your Android or iOS app:

### Android

```sh
# Using npm
npm run android

# OR using Yarn
yarn android
```

### iOS

New apps use Swift Package Manager (SPM) for iOS dependencies. `init` sets this up for you, so you do not need CocoaPods or `pod install`.

```sh
# Using npm
npm run ios

# OR using Yarn
yarn ios
```

When you add or remove a native library, the next iOS build picks up the change. To refresh the Swift Package Manager setup by hand, run:

```sh
npx react-native spm update
```

If `init` printed a warning that the Swift Package Manager setup failed, run this command in the project folder, then try again:

```sh
npx react-native spm add --deintegrate
```

#### Using CocoaPods instead

To create a new app with CocoaPods, add `--skip-spm` to the `init` command:

```sh
npx @react-native-community/cli@latest init MyApp --skip-spm
```

To switch an existing app from Swift Package Manager to CocoaPods, run:

```sh
npx react-native spm deinit
bundle install
cd ios && bundle exec pod install
```

With CocoaPods, run `bundle exec pod install` again each time you update your native dependencies. For more information, see the [CocoaPods Getting Started guide](https://guides.cocoapods.org/using/getting-started.html).

If everything is set up correctly, you should see your new app running in the Android Emulator, iOS Simulator, or your connected device.

This is one way to run your app — you can also build it directly from Android Studio or Xcode.

## Step 3: Modify your app

Now that you have successfully run the app, let's make changes!

Open `App.tsx` in your text editor of choice and make some changes. When you save, your app will automatically update and reflect these changes — this is powered by [Fast Refresh](https://reactnative.dev/docs/fast-refresh).

When you want to forcefully reload, for example to reset the state of your app, you can perform a full reload:

- **Android**: Press the <kbd>R</kbd> key twice or select **"Reload"** from the **Dev Menu**, accessed via <kbd>Ctrl</kbd> + <kbd>M</kbd> (Windows/Linux) or <kbd>Cmd ⌘</kbd> + <kbd>M</kbd> (macOS).
- **iOS**: Press <kbd>R</kbd> in iOS Simulator.

## Congratulations! :tada:

You've successfully run and modified your React Native App. :partying_face:

### Now what?

- If you want to add this new React Native code to an existing application, check out the [Integration guide](https://reactnative.dev/docs/integration-with-existing-apps).
- If you're curious to learn more about React Native, check out the [docs](https://reactnative.dev/docs/getting-started).

# Troubleshooting

If you're having issues getting the above steps to work, see the [Troubleshooting](https://reactnative.dev/docs/troubleshooting) page.

# Learn More

To learn more about React Native, take a look at the following resources:

- [React Native Website](https://reactnative.dev) - learn more about React Native.
- [Getting Started](https://reactnative.dev/docs/environment-setup) - an **overview** of React Native and how setup your environment.
- [Learn the Basics](https://reactnative.dev/docs/getting-started) - a **guided tour** of the React Native **basics**.
- [Blog](https://reactnative.dev/blog) - read the latest official React Native **Blog** posts.
- [`@facebook/react-native`](https://github.com/facebook/react-native) - the Open Source; GitHub **repository** for React Native.
