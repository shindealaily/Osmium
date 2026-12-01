# Osmium for iPadOS

The target is a physical arm64 iPad on iPadOS 27.2.1. The Runner deployment target is iOS/iPadOS 16.0, with iPad and iPhone device families. The project supports one resizable iPad window in portrait or landscape. [Apple OS release information](https://support.apple.com/en-us/100100)

## GitHub Actions

Push this commit to a GitHub repository where you can run Actions. Changes to the iOS build inputs trigger **Build iPadOS IPA** on `macos-latest`. Set the `OSMIUM_IOS_RUNNER` repository variable to `macos-26-intel` if arm64 runners are unavailable. The package still targets an arm64 iPad. When the workflow is present on the default branch, **Actions → Build iPadOS IPA → Run workflow** can rerun it for a selected branch. Enable `xcode_27` in the manual run to use GitHub's Xcode 27 image. [GitHub workflow controls](https://docs.github.com/en/actions/how-tos/manage-workflow-runs) · [Hosted runner images](https://github.com/actions/runner-images#available-images)

Download the successful run's **Osmium-iPadOS-arm64-unsigned-…** artifact and extract the `.ipa` and `SHA256SUMS.txt`. The IPA contains `Payload/Runner.app`. The workflow checks the deployment target, iPad device family, arm64 iPhoneOS Mach-O binaries, and exports used by Dart FFI before uploading. [Downloading workflow artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)

## Build on a Mac

Use Xcode with an iPhoneOS SDK, Flutter 3.47.9, and CocoaPods. Run these commands from the checkout root.

```sh
git submodule update --init --recursive
brew install cmake ninja meson pkgconf cocoapods
bash scripts/package-ios-ipa.sh
```

The script writes the unsigned IPA and SHA-256 checksum to `artifacts/ios/`. Pass a directory as the first argument to select a different destination. The script prepares the Flutter and CocoaPods project, then runs `xcodebuild` with signing disabled. The Xcode build phase invokes `scripts/build-ios-engine.sh` automatically.

## Install on an iPad

The IPA requires signing for your device. On Windows, open the IPA in Sideloadly, connect and select the iPad, and use Apple Account sideloading. Follow the device prompts to trust the developer app and enable **Settings → Privacy & Security → Developer Mode**. Sideloadly lists iOS 27 support. [Sideloadly](https://sideloadly.io/) · [Apple Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

An existing AltStore Classic or SideStore setup can also import the IPA in **My Apps**. TrollStore's published firmware range ends at 17.0 and excludes iPadOS 27.2.1. [AltStore Classic help](https://faq.altstore.io/altstore-classic) · [SideStore installation](https://docs.sidestore.io/docs/installation/install) · [TrollStore compatibility](https://github.com/opa334/TrollStore#installing-trollstore)

For developer signing directly on a Mac, open `mobile/ios/Runner.xcworkspace` after `flutter pub get` and `pod install`. Select your Team under Runner's **Signing & Capabilities** and use a bundle identifier that your team owns. Select the paired iPad as the destination and run the Runner scheme.

## Platform behavior

- H.264 and HEVC prefer VideoToolbox. AV1 uses VideoToolbox when the iPad exposes hardware support and FFmpeg/dav1d otherwise. FFmpeg also handles format configurations for which a VideoToolbox session could not be created. Hardware decoding supplies IOSurface-backed pixel buffers to Flutter's Metal texture path. Software decoding converts to BGRA before display.
- The texture is 8-bit SDR. The client requests SDR on iOS. The 4:4:4 option remains available, with the negotiated codec converted to RGB for display. Software decode performance depends on the model, stream resolution, and frame rate.
- Playback uses the Apple Audio Queue backend and AVAudioSession. Microphone passthrough uses the existing Opus protocol and switches to play-and-record routing after permission. Background audio follows iPadOS session behavior. The system controls whether video, networking, or input continues while the window is inactive.
- The client handles touch, trackpad, pointer, focused hardware keyboard, and extended GameController profiles. The pointer can remain visible in a resizable window. Relative pointer lock requires a full-screen foreground scene that iPadOS allows to lock. System-reserved key combinations remain with iPadOS.
- LAN unicast direct connections need Local Network permission. The existing P2P protocol exchanges candidates through signaling and uses no Bonjour service. UDP broadcast Wake-on-LAN requires an Apple multicast entitlement and a compatible signing profile. The default sideloadable Runner has an empty entitlements file. [Apple local network privacy guidance](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- The cross-compiler targets physical arm64 devices. Simulator and Catalyst builds require separate SDK and library slices.

Before relying on the port, verify on iPadOS 27.2.1 that a signed build launches, signs in by QR and OAuth, streams directly and via relay, decodes AV1 on an older iPad, and works after resizing, changing audio routes, enabling the mic, and detaching a controller.

## Changed components

| Path | Purpose |
| --- | --- |
| `mobile/ios/Runner`, `mobile/ios/Flutter`, `mobile/ios/Runner.xcodeproj`, `mobile/ios/Runner.xcworkspace`, `mobile/ios/Podfile` | Xcode project, signing configuration, app resources, Flutter plugins, texture and platform channels |
| `mobile/ios/engine`, `scripts/build-ios-engine.sh` | arm64 client engine and static dependencies, including the FFmpeg software fallback |
| `mac/macos/engine/AppleVideoDecoder.*`, `mobile/android/app/src/main/cpp/` | Shared client engine, Apple decoder, FFI exports, and audio device reset |
| `mobile/lib/services`, `mobile/lib/ui`, `mobile/lib/core/input`, `mobile/.metadata`, `mobile/pubspec.yaml` | Flutter iOS platform wiring and session input |
| `.github/workflows/ios-ipa.yml`, `scripts/package-ios-ipa.sh` | Unsigned build, binary checks, and IPA upload |

The FFmpeg build uses upstream n8.1.3 without GPL or nonfree components. It links against dav1d 1.5.3. For public distribution of a statically linked package, review FFmpeg's license and relinking requirements. [FFmpeg license guidance](https://ffmpeg.org/legal.html)
