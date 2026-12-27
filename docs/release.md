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
`android/key.properties` (never committed) points at the upload key:

```
storeFile=/path/to/clothesly-upload.jks
storePassword=…
keyAlias=upload
keyPassword=…
```

Raise the build number every time: `flutter build appbundle --release --build-number=N`. Without `key.properties` the bundle is signed with the test key, and Google Play refuses it.

Data safety form:

| Data | Collected | Why |
|---|---|---|
| Name, email address, user ID | Yes, linked to the account | Account |
| Race and ethnicity | Yes, optional, linked to the account | Outfit ideas |
| Other info (birth year, gender, job, height, weight, style words, city, comfort settings) | Yes, optional, linked to the account | Outfit ideas |
| Photos (clothes) | Yes, optional | Wardrobe |
| Photos (face, body) | No: read on the phone, never sent | |
| Other user-generated content (clothes, saved looks) | Yes, optional, linked to the account | Outfit ideas |
| Approximate location | Sent to weather services, not stored | Weather |
| Diagnostics, device info | Yes, by Google ML Kit | Analytics |

Everything is encrypted on the way, nothing is sold, and people can delete it in the app or on the deletion page.

## App Store
Apple's [guideline 4.8](https://developer.apple.com/app-store/review/guidelines/#login-services) asks apps that offer Google sign-in to also offer a sign-in that can hide the email address, such as **Sign in with Apple**. The app doesn't have one yet: add it, or leave Google out on iPhone, before the App Store release.

Open `ios/Runner.xcworkspace` in Xcode, choose the team under **Signing & Capabilities**, then `flutter build ipa` and upload it. The build runs on iPad too, so the listing needs iPad screenshots.

App privacy answers match `ios/Runner/PrivacyInfo.xcprivacy`. Ethnicity counts as sensitive info there, height and weight as health data, and birth year, gender, job and style words as other data. In the review notes, say that face and body photos are read on the device with Apple's Vision framework, are optional, and are never stored or sent, and give the reviewer a test account.
