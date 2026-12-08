# Wi-Fi RTT (802.11mc) Indoor Positioning App

Android-only Flutter research app that ranges against ESP32-S3 FTM responder anchors using Android's native `android.net.wifi.rtt.WifiRttManager`, logs raw measurements and 2D position estimates to CSV, and solves 2D position via weighted Gauss-Newton trilateration.

## Building via GitHub Actions (No Local Flutter Required)

1. Initialize a Git repository in this folder and push to GitHub:
   ```powershell
   cd D:\IRP\22ENG050\wifi_rtt_positioning
   git init
   git add .
   git commit -m "Initial Wi-Fi RTT positioning app"
   git branch -M main
   git remote add origin https://github.com/<your-user>/<your-repo>.git
   git push -u origin main
   ```
2. Open your repository on GitHub → **Actions** tab → **Build Android APK**.
3. Wait for `flutter analyze`, `flutter test`, and `flutter build apk --release` to complete.
4. Download **`wifi-rtt-positioning-apk`** from the workflow run's **Artifacts** section and install `app-release.apk` on your Android phone.

## Building Locally (If Flutter SDK Is Installed)

```bash
flutter create --platforms=android --org com.research.wifirtt --project-name wifi_rtt_positioning .
flutter pub get
flutter test
flutter build apk --release
# Or run directly on a USB-connected phone:
flutter run
```
