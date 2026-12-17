# Baymo ECG

Native iOS app for recording ECG, symptoms and a daily journal. Data stays on the phone between launches. Connect the separate Vest Simulator app on another iPhone, or import an ECG from Profile → Recording source.

Recordings from the simulator are labelled as test data. The built-in Demo vest has been removed; old on-phone preferences now use Bluetooth. Scripted recordings and results remain available only as automated test fixtures.

## Requirements

- macOS with **Xcode 27.0 or newer** and the **iOS 27 SDK**. Tested with Xcode 27.2.
- An **iOS 27 or newer** simulator or physical device.
- **XcodeGen 2.46.0 or newer**; project generation was verified with 2.46.0.
- [Homebrew](https://brew.sh) for the installation command below, or install XcodeGen using its [official instructions](https://github.com/yonaskolb/XcodeGen#installing).
- An Apple account and development signing team **only when running on a physical device**.

There are no external Swift package dependencies to install. XcodeGen generates the project; it does not install Xcode, an iOS runtime, certificates or provisioning profiles.

## 1. Clone and generate

```sh
git clone https://github.com/danilmvv/ECG.git
cd ECG
brew install xcodegen
xcodegen --version
xcodebuild -version
./scripts/generate-project.sh
open ECG.xcodeproj
```

If you already have the repository, pull the latest `main` and run `./scripts/generate-project.sh` from its root. If an older XcodeGen is installed, run `brew upgrade xcodegen`.

The generated `ECG.xcodeproj` and shared schemes are also committed, so the project can be opened without installing XcodeGen. Regeneration is required after changes to `project.yml` or adding/removing source files.

## 2. Run on the simulator

1. In Xcode, choose the **ECG** scheme.
2. Choose an iPhone simulator running iOS 27 or newer. Install the runtime in Xcode Settings → Components if it is missing.
3. Press **Run / Cmd+R**.
4. In onboarding, enter **123456** on **Enter Doctor Code**. It creates the **Ish** demo profile; it does not connect to a clinic.
5. On Xcode Simulator, choose **Not Now** at the vest step; Bluetooth requires physical iPhones. To record on Xcode Simulator, connect another running Vest Simulator using **Profile → Recording source → Wi-Fi simulator**. On a physical iPhone, allow Bluetooth and confirm the nearby simulator in **Vest Found → Connect**.
6. On Today, open **Start ECG check**. This opens vest preparation directly. **Start Recording** becomes available after the connected simulator reports ready sensors.

A normal first launch opens onboarding. The profile, journal entries, ECG recordings and baselines are saved locally.

Use Vest Simulator on the second phone to change the signal, movement, electrodes and connection state.

To log your own activity, open **Journal → Add Activity → Add new activity**. An end time is optional. Saved custom names remain in the activity catalog after relaunch.

To check compilation from Terminal without an Apple Team or a booted simulator:

```sh
xcodebuild build \
  -project ECG.xcodeproj \
  -scheme ECG \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/baymo-build \
  CODE_SIGNING_ALLOWED=NO
```

## 3. Run on your own iPhone

1. Add your Apple account in **Xcode Settings → Accounts**.
2. Create your local signing configuration:

   ```sh
   cp Configuration/Local.example.xcconfig Configuration/Local.xcconfig
   ```

3. Edit `Configuration/Local.xcconfig`. Set your actual Team ID; choose a unique bundle-ID prefix if your team cannot register the default identifiers:

   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   ECG_BUNDLE_ID_PREFIX = com.yourname.baymo
   ```

   Replace both example values. You can find your Team ID in your Apple Developer account's membership details. If you use the repository owner's team and existing app IDs, omit the prefix line.

4. Connect and trust your iPhone. Enable Developer Mode if Xcode requests it.
5. Open `ECG.xcodeproj`, choose **ECG**, choose your iPhone and press **Cmd+R**. Xcode uses automatic signing.

`Configuration/Signing.xcconfig` optionally includes `Local.xcconfig`. Both apps and their test targets inherit the settings. Local settings take effect without regeneration, survive regeneration and are **ignored by Git**. Never commit your personal signing configuration. Changing the bundle-ID prefix installs a separate app with separate local data.

## 4. Run Vest Simulator

Choose the **VestSimulator** scheme and run it on a second iPhone. Start Bluetooth there, then use Baymo’s vest connection flow. The discovered vest is presented automatically for confirmation. Wi-Fi remains available in **Profile → Recording source → Wi-Fi simulator**.

See [two-iPhone setup and transport details](docs/vest-simulator.md) for pairing and connection requirements.

## 5. Run tests

In Xcode, choose **ECG → Product → Test / Cmd+U**. The shared scheme includes both `ECGTests` and `ECGUITests`.

For Terminal, first list available destinations:

```sh
xcodebuild -showdestinations -project ECG.xcodeproj -scheme ECG
```

Then substitute a listed simulator ID in this command:

```sh
xcodebuild test \
  -project ECG.xcodeproj \
  -scheme ECG \
  -destination 'platform=iOS Simulator,id=YOUR_SIMULATOR_ID' \
  -parallel-testing-enabled NO
```

Keep signing enabled for tests: some checks exercise Keychain behavior. UI relaunch/reset tests use a separate test database. The two-app integration tests are opt-in and require a separately running Vest Simulator; see the [simulator guide](docs/vest-simulator.md).

## Start over without reinstalling

Open **Today → profile → App & data → Start over** and confirm **Delete data & start over**. This clears the local profile, recordings, symptoms, journal, baselines, analysis history and settings, then opens onboarding. Cancel keeps the data. Copies already exported outside the app remain unchanged. iOS permission choices remain managed by Settings.

## Changing project configuration

- **`project.yml`** is the source of truth for targets, source membership, shared build settings and schemes.
- **`Configuration/Signing.xcconfig`** contains shared bundle-ID defaults.
- **`Configuration/Local.xcconfig`** contains optional personal signing overrides and is never committed.
- **`Configuration/*-Info.plist`** contains the apps' permissions and service declarations.
- **`Configuration/ECG.entitlements`** is Baymo's current entitlement file, without HealthKit.

Edit the spec, run `./scripts/generate-project.sh`, then commit the spec and generated `.xcodeproj` changes together. Avoid editing shared target settings only in Xcode: regeneration will overwrite those changes. The generator does not touch application data.

## Troubleshooting

| Problem | What to check |
|---|---|
| `xcodegen: command not found` | Run `brew install xcodegen` and make sure Homebrew is on your `PATH`. |
| XcodeGen is too old | Run `brew upgrade xcodegen`; minimum supported version is 2.46.0. |
| `xcodebuild` uses Command Line Tools or the wrong Xcode | Open the intended Xcode and select it under Settings → Locations → Command Line Tools. Check `xcodebuild -version` again. |
| No matching simulator destination | Install the iOS 27+ simulator runtime and select an available iPhone. Use `-showdestinations` to get its actual ID. |
| Signing team or provisioning error | Set your real `DEVELOPMENT_TEAM` (and a unique `ECG_BUNDLE_ID_PREFIX` if needed) in `Local.xcconfig`, not in Xcode target settings. Check your Apple account in Xcode. If the project still forces another team, run `./scripts/generate-project.sh` to clear hand-edited `project.pbxproj` overrides. |
| Missing HealthKit entitlement | Regenerate the project. Baymo should use `Configuration/ECG.entitlements`; the old root-level `ECG.entitlements` belongs to the paused Apple Watch integration. |
| New source file is missing from the build | Run `./scripts/generate-project.sh` again. |
| Need a clean demo | Use **Profile → Delete All Data** and confirm **Delete data & start over**; there is no need to uninstall the app. |

## More documentation

- [Local app, persistence and development modes](docs/offline-app.md)
- [Two-iPhone setup, simulator controls and transport contract](docs/vest-simulator.md)
- [Patient baseline versions and saved-ECG analysis lifecycle](docs/ecg-analysis.md)
- [XcodeGen project specification](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md)
