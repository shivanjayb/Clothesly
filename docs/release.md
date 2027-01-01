# Releasing Clothesly

App ID on both stores: `io.github.shivanjayb.clothesly`. It can't change after the first release.

## Before the first release
1. In the repository's **Settings > Pages**, publish the `main` branch's `/docs` folder. That puts these online:
   - Privacy policy: https://shivanjayb.github.io/Clothesly/privacy.html
   - Account deletion: https://shivanjayb.github.io/Clothesly/delete-account.html
2. Apply every file in `supabase/migrations` that the database doesn't have yet, oldest first, **before** the app goes out: see [below](#the-database).
3. Turn on **Continue with Google**. Until then the button says it isn't available yet.
   1. In [Google Cloud](https://console.cloud.google.com/auth/clients), create an OAuth client of type **Web application**, with the redirect URI `https://cmfllxmnkyepzgvzwuub.supabase.co/auth/v1/callback`. On the consent screen, add the privacy policy and publish the app: in testing, only listed testers can sign in.
   2. In Supabase, **Authentication > Sign In / Providers > Google**, paste the client ID and secret, and enable it. The secret stays there: never commit it.
   3. In **Authentication > URL Configuration**, add the redirect URL `io.github.shivanjayb.clothesly://signed-in`.
4. Open-Meteo's free air quality is for non-commercial use. Before charging or showing ads, buy its plan or change the source.

### Only the owner can do these
Nothing in the code can stand in for them:
- Apply the migrations, publish the pages and set up Google sign-in (steps 1 to 3 above).
- **Set up your own mail sender** in Supabase, **Authentication > Emails > SMTP settings**. The built-in one only writes to members of your Supabase team, a few times an hour, so other people never get the link that confirms their account. Then create an account with an address outside the team.
- Choose a plan in Supabase. Projects on the free plan are paused after about a week without use, and then nobody can sign in or sync.
- Choose an email address for questions. Google shows it to everybody. Put it in the last section of `docs/privacy.html` too: until then the only way to ask is a public page.
- Decide about `kind.tflite`, the model that names clothes: its license allows this use, but it learned from pictures on the web that were not licensed one by one. [`tool/garments/SOURCES.md`](../tool/garments/SOURCES.md) says more.
- Ask people who wear them about the traditional looks in `tool/catalog/traditions.txt`. They were written from general knowledge.
- Open the Play account, keep the upload key, find the testers, and try the app on a real phone (below).

### The database
These three are new. Apply them in this order, which is also the order of their names:

| File | What it does | Without it |
|---|---|---|
| `20261227090000_edited_at.sql` | Notes when each field changed | When two phones changed the same thing, the change that arrives last wins, not the later one |
| `20261227160000_outfit_catalog.sql` | The outfit collection, 0.4 MB | Phones only have the looks that came with the app |
| `20261227180000_body_model.sql` | A column for the 3D model | The model stays on the phone it was made on |

The app keeps working without them. Without the older files, saving looks, favorites and answers fails, and so does **Delete account**.

From the project folder, with the [Supabase CLI](https://supabase.com/docs/guides/cli), `supabase db push --dry-run` lists what is missing and `supabase db push` applies it, after `supabase login` and `supabase link --project-ref cmfllxmnkyepzgvzwuub`. Or paste one file after the other into the **SQL Editor**. All three can safely run twice. The first and the third give up after three seconds when a table is busy; nothing is changed then, so run them again. Once the collection is applied, never edit that file: [`tool/catalog/README.md`](../tool/catalog/README.md) says how to send new looks.

Then check in the app: change your model, close the app and open it on a second phone with the same account.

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
The last line checks what Google Play checks: 16 KB memory pages, Android 16 (API 36), the permissions and less than 10 MB of code. It also checks that shrinking left everything the app finds by name, so run it right after the two builds, in the same folder. Raise the build number every time. Without `key.properties` the test key signs the bundle, and Google Play refuses it.

The mapping file, which turns a crash report back into our own names, is inside the bundle, so Google Play gets it with the upload. Nothing is renamed today, so crash reports can be read without it.

Expect a download of 80 to 84 MB from Google Play, depending on the phone, about twice what it was before the app could find clothes in photos (31 MB) and dress three models (18 MB). Google Play allows 200 MB; **App size** in Play Console has the exact number. Warn testers who pay for mobile data. The APK holds all three kinds of phone and is about 196 MB, so share the Play link rather than the APK.

### 4. Fill in Play Console
1. **Create app**: `Clothesly: weather outfits`, English (United States), App, Free.
2. Work through **Dashboard > Set up your app** with [`store/play/listing.md`](../store/play/listing.md) and [`store/play/data-safety.md`](../store/play/data-safety.md). They have every text, picture and answer.
3. Make the test account for the reviewers in the app first, and add a few clothes to it.
4. **Test and release > Testing > Internal testing**: upload the bundle, add your own address, and install it from the link on your phone. On a real phone, not only an emulator:
   - Scan clothes: a few pieces on the floor, one after another, and an outfit on you. If the camera closes the app, the photo should be there when it opens again. The store page promises this, so change the page if it doesn't work well.
   - Turn on flight mode: add and change a piece, close the app and open it again. Go back online and see it in the account.
   - Use it as a guest, then sign in: the clothes move into the account.
   - Turn the model, change your model, turn the morning reminder on, and delete an account.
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
- From February 15, 2027, [Google Play](https://developer.android.com/google/play/vitals/code-optimization) may show an app less often when it has 10 MB or more of code and is not shrunk, optimized and renamed by at least 25% each. We stay below 10 MB, so a code optimization tip in Play Console is only advice. If `check_android.py` says the code has reached 10 MB, first look at what the new library brought in. If it has to stay, remove `-dontoptimize` and `-dontobfuscate` from `android/app/proguard-rules.pro`, keep fewer packages whole, and try everything on a real phone again.
- From April 2027, Google Play asks apps with sign-in to sign people in again by themselves on a new phone, with Android's Restore Credentials. Not built yet.

## GitHub download
Until the app is on Google Play, people install the APK from [GitHub releases](https://github.com/shivanjayb/Clothesly/releases/latest). The README and other sites link to `releases/latest/download/clothesly.apk`.

1. Build the APK as in step 3 above, with `key.properties` in place and a higher build number. Every download must be signed with the same upload key: Android refuses an update signed with another one.
2. Name the file `clothesly.apk`, attach it to a new release, and mark that release as latest. Another name breaks the links.
3. The Google Play version will be signed with Google's own key, so someone with the GitHub version has to uninstall it before installing from Google Play. Say so when that day comes.

## App Store
Apple's [guideline 4.8](https://developer.apple.com/app-store/review/guidelines/#login-services) asks apps that offer Google sign-in to also offer a sign-in that can hide the email address, such as **Sign in with Apple**. The app doesn't have one yet: add it, or leave Google out on iPhone, before the App Store release.

Open `ios/Runner.xcworkspace` in Xcode, choose the team under **Signing & Capabilities**, then `flutter build ipa` and upload it. The build runs on iPad too, so the listing needs iPad screenshots.

App privacy answers match `ios/Runner/PrivacyInfo.xcprivacy`. Ethnicity and skin color count as sensitive info there; height, weight and body proportions as health data; birth year, gender, job and style words as other data; clothes, looks and the 3D model's settings as other user content. The rough location counts as linked, because a chosen city is saved in the account. In the review notes, say that face and body photos are read on the device with Apple's Vision framework, are optional, and are never stored or sent (only words, a skin color and three proportions are kept), and give the reviewer a test account.
