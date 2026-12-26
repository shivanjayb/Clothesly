# Releasing Clothesly

App ID on both stores: `io.github.shivanjayb.clothesly`. It can't change after the first release.

## Before the first release
1. In the repository's **Settings > Pages**, publish the `main` branch's `/docs` folder. That puts these online:
   - Privacy policy: https://shivanjayb.github.io/Clothesly/privacy.html
   - Account deletion: https://shivanjayb.github.io/Clothesly/delete-account.html
2. Apply `supabase/migrations`, or **Delete account** fails.
3. Open-Meteo's free air quality is for non-commercial use. Before charging or showing ads, buy its plan or change the source.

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
| Photos (clothes) | Yes, optional | Wardrobe |
| Photos (face, body) | No: read on the phone, never sent | |
| Other info (style words, clothes, city, comfort settings) | Yes | Outfit ideas |
| Approximate location | Sent to weather services, not stored | Weather |
| Diagnostics, device info | Yes, by Google ML Kit | Analytics |

Everything is encrypted on the way, nothing is sold, and people can delete it in the app or on the deletion page.

## App Store
Open `ios/Runner.xcworkspace` in Xcode, choose the team under **Signing & Capabilities**, then `flutter build ipa` and upload it. The build runs on iPad too, so the listing needs iPad screenshots.

App privacy answers match `ios/Runner/PrivacyInfo.xcprivacy`. In the review notes, say that face and body photos are read on the device with Apple's Vision framework, are optional, and are never stored or sent, and give the reviewer a test account.
