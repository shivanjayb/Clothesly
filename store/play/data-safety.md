# Data safety form

**Policy > App content > Data safety.** Filled in from what the code does. Change it in the same change as the code when the app starts collecting something or calls a new service.

"Collected" means it leaves the phone. "Shared" means somebody other than us or our own suppliers gets it. Without an account, clothes, looks and answers stay on the phone. The form asks about everybody, so answer for somebody who has one.

## First page

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes. The Android app refuses anything but https |
| Which ways can people create an account? | *Username and password* and *OAuth* (Continue with Google) |
| Delete account URL | https://shivanjayb.github.io/Clothesly/delete-account.html |
| Can people have some of their data deleted without deleting the account? | Yes, in the app: a piece, a look, their style, or any answer |

## What is collected

Answer *No* each time the form asks whether the data is processed ephemerally.

| Data type | Shared | Required? | Purpose | What it is |
|---|---|---|---|---|
| Personal info > **Name** | No | People can choose | Account management, App functionality | From sign-up. An account is optional |
| Personal info > **Email address** | No | People can choose | Account management | From sign-up |
| Personal info > **User IDs** | No | People can choose | Account management, App functionality | The account's number |
| Personal info > **Race and ethnicity** | No | People can choose | Personalization | Which traditional dress to suggest |
| Personal info > **Other info** | No | People can choose | App functionality, Personalization | Birth year, gender, job, height, weight, face and body shape, coloring, thermal comfort, temperature unit. The 3D model: figure, build, hair, skin color, and how wide shoulders, waist and hips are next to the plain model. With Google sign-in, also the link to their profile picture, which the app does not use |
| Location > **Approximate location** | **Yes**: wttr.in, OpenStreetMap Nominatim, Open-Meteo | People can choose | App functionality | Where the weather is. The typed city is also saved in the account |
| Photos and videos > **Photos** | No | People can choose | App functionality | The picture of each piece they add: a cut-out, or the whole photo when added by hand. Shrunk, and without place or camera details |
| App activity > **Other user-generated content** | No | People can choose | App functionality, Personalization | Names of clothes, favorites, saved looks |
| App info and performance > **Diagnostics** | No | Required | Analytics | Google ML Kit: how the photo reader did, error codes |
| Device or other IDs | No | Required | Analytics | Google ML Kit: a number for this installation, the phone's model |

## What is not collected, in case a reviewer asks

- **Photos of a face or a body**: read on the phone by ML Kit, held in memory, never sent, saved or logged. Only words, such as "warm" or "oval", a skin color and three proportions are kept. That is not biometric identification: nothing in the app can tell who somebody is.
- **Photos taken to scan clothes**: read on the phone by models that come with the app. Only the pictures of pieces people add are collected.
- **Precise location**: the app has Android's approximate location permission only, and rounds what it gets again.
- **The morning reminder**: the time stays on the phone. So does the list of looks shown lately.
- **The request for new looks**: the app asks our server for a version number, and sends nothing about the person.
- **Contacts, messages, calendar, web history, installed apps, purchases, health and fitness records**: never read. Height, weight and body shape are typed in or estimated to choose clothes, so they are under *Other info*.

## Where each answer comes from

| Answer | Code |
|---|---|
| Account, answers, 3D model, clothes, looks | `lib/services/auth_service.dart`, `database_service.dart`, `sync.dart`, `supabase/migrations` |
| Scanning clothes | `lib/services/garment_reader_phone.dart`, `garment_reader_queue.dart` |
| New looks | `lib/services/outfit_catalog.dart` |
| Photos of clothes | `lib/services/own_photos.dart` |
| Place and weather | `lib/services/location_service.dart`, `weather_service.dart` |
| Face and body photos | `lib/services/photo_analysis.dart`, `PhotoAnalysis.kt` |
| What ML Kit sends | https://developers.google.com/ml-kit/android-data-disclosure |
| https only, no backup | `android/app/src/main/res/xml` |
