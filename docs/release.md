# Releasing Clothesly

App ID on both stores: `io.github.shivanjayb.clothesly`. It can't change after the first release.

## Before the first release
1. In the repository's **Settings > Pages**, publish the `main` branch's `/docs` folder. That puts these online:
   - Privacy policy: https://shivanjayb.github.io/Clothesly/privacy.html
   - Account deletion: https://shivanjayb.github.io/Clothesly/delete-account.html
2. Apply `supabase/migrations`, or saving looks, favorites and the answers about yourself fails, and so does **Delete account**.
3. Turn on **Continue with Google**. Until then the button says it isn't available yet.
   1. In [Google Cloud](https://console.cloud.google.com/auth/clients), create an OAuth client of type **Web application**, with the redirect URI `https://cmfllxmnkyepzgvzwuub.supabase.co/auth/v1/callback`. On the consent screen, add the privacy policy and publish the app: in testing, only listed testers can sign in.
   2. In Supabase, **Authentication > Sign In / Providers > Google**, paste the client ID and secret, and enable it. The secret stays there: never commit it.
   3. In **Authentication > URL Configuration**, add the redirect URL `io.github.shivanjayb.clothesly://signed-in`.
4. Open-Meteo's free air quality is for non-commercial use. Before charging or showing ads, buy its plan or change the source.

## Google Play
New to Play? Do these in order. The rules below were checked on December 27, 2026; Google changes them, so follow Play Console when it says something else.

### 1. Open the account (a few days)
1. Sign up at [play.google.com/console](https://play.google.com/console/signup). It costs $25 once. A **personal** account needs only you; an **organization** account needs a D-U-N-S number and skips the test in step 5.
2. Verify your identity, and on a new personal account also [a real Android phone](https://support.google.com/googleplay/android-developer/answer/14316361): Android 10 or newer, not rooted, with the Play Console app on it. **Home** in Play Console shows a code to scan.

### 2. Make the upload key (once)
```
keytool -genkeypair -v -keystore clothesly-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```
Keep the file and its password somewhere safe, outside the project. Then make `android/key.properties`, which is never committed:

```
storeFile=/path/to/clothesly-upload.jks
storePassword=…
keyAlias=upload
keyPassword=…
```
Google keeps the key that signs the app people install (**Play App Signing**), so a lost upload key can be replaced.

### 3. Build
```
flutter build appbundle --release --build-number=1
flutter build apk --release
ANDROID_HOME=~/Android/Sdk python3 .github/scripts/check_android.py build/app/outputs/bundle/release/app-release.aab build/app/outputs/flutter-apk/app-release.apk
```
The last line checks what Google Play checks: 16 KB memory pages, Android 16 (API 36) and the permissions. Raise the build number every time. Without `key.properties` the test key signs the bundle, and Google Play refuses it.

### 4. Fill in Play Console
1. **Create app**: `Clothesly: weather outfits`, English (United States), App, Free.
2. Work through **Dashboard > Set up your app** with [`store/play/listing.md`](../store/play/listing.md) and [`store/play/data-safety.md`](../store/play/data-safety.md). They have every text, picture and answer.
3. Make the test account for the reviewers in the app first, and add a few clothes to it.
4. **Test and release > Testing > Internal testing**: upload the bundle, add your own address, and install it from the link on your phone. Sign in, take a photo of a piece, turn the morning reminder on, delete an account.
5. If people sign in with Google, nothing more is needed: that runs through Supabase, not through the signing key.

### 5. The closed test (at least 14 days)
A personal account made after November 13, 2023 can't publish before [a closed test](https://support.google.com/googleplay/android-developer/answer/14151465) with **at least 12 testers who stay opted in for 14 days in a row**. The clock is about people: if one leaves and you drop to 11, it starts again, so ask 15 to 20.

1. **Testing > Closed testing > Create track**. Add the testers' Google addresses as a list, choose countries, upload the bundle and send it for review. The first review can take a few days.
2. Send the testers the opt-in link. Each has to open it, tap **Become a tester**, and install the app from Play.
3. Ask them to use it on several days, and write down what they say and what you changed: Google asks. Send an update or two through the same track.

### 6. Production
1. After 14 days, **Dashboard > Apply for production**. It asks about the test, the app and why it is ready. The answer usually comes within 7 days, by email.
2. **Production > Create new release**: **Add from library** takes the tested bundle, and `store/play/whats-new.txt` is the release note. Choose countries.
3. Start with a **staged rollout** of 20% on later updates, watch **Quality > Android vitals** for crashes, then raise it.

### Later updates
- The Android version Google Play asks for goes up most summers, usually on August 31. Since August 31, 2026 it is [API 36](https://support.google.com/googleplay/android-developer/answer/11926878); Flutter's own number (`flutter.targetSdkVersion`) follows when Flutter is upgraded.
- From February 1, 2027, updates must work with [16 KB memory pages](https://developer.android.com/guide/practices/page-sizes). The check in step 3 covers it, and so does every pull request.
- A new permission, service or kind of data: change `store/play/data-safety.md` and Play Console's form before the release.

## App Store
Apple's [guideline 4.8](https://developer.apple.com/app-store/review/guidelines/#login-services) asks apps that offer Google sign-in to also offer a sign-in that can hide the email address, such as **Sign in with Apple**. The app doesn't have one yet: add it, or leave Google out on iPhone, before the App Store release.

Open `ios/Runner.xcworkspace` in Xcode, choose the team under **Signing & Capabilities**, then `flutter build ipa` and upload it. The build runs on iPad too, so the listing needs iPad screenshots.

App privacy answers match `ios/Runner/PrivacyInfo.xcprivacy`. Ethnicity counts as sensitive info there, height and weight as health data, and birth year, gender, job and style words as other data. In the review notes, say that face and body photos are read on the device with Apple's Vision framework, are optional, and are never stored or sent, and give the reviewer a test account.
