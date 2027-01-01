# Google Play: what to type where

Copy each answer as it is. The names in bold are the ones in Play Console.

## Store presence > Main store listing

| Field | What goes in |
|---|---|
| **App name** (30) | `title.txt` |
| **Short description** (80) | `short-description.txt` |
| **Full description** (4000) | `full-description.txt` |
| **App icon** | `icon-512.png` |
| **Feature graphic** | `feature-graphic.png` |
| **Phone screenshots** | everything in `phone/`, in order |
| **Tablet screenshots** | none. Play may show a note that they are missing; it does not stop a release |

`whats-new.txt` goes into **Release notes** when you make a release.

The pictures come from the real app on sample data. Before a release, run `node tool/store/pictures.mjs` to make them again and look at each one: a screenshot has to show the app as it is. Google Play takes eight at most, and that is how many there are. The scan shows what the Android app really found in five library photos (`tool/store/scan/found.json`): read them again if the scan changes. The descriptions for people who can't see them:

| Picture | Alt text |
|---|---|
| Feature graphic | Clothesly: three models dressed for a mild, a rainy and a hot day |
| 1-today | Today: the weather and an outfit for it on a 3D model |
| 2-rain | Today on a rainy morning, with a rain jacket over a sweater |
| 3-looks | Looks to try: whole outfits on the model, right for the day |
| 4-scan | Clothes found in photos, each cut out and named, ready to check and add |
| 5-wardrobe | The wardrobe: your clothes hanging on rails, by type |
| 6-model | Your model: choose the figure, body shape, skin and hair |
| 7-forecast | The forecast by the hour and for the next days |
| 8-offline | Today without internet, with the last saved forecast |

## Store presence > Store settings

- **App or game**: App. **Category**: Lifestyle. **Tags**: pick the ones about fashion, outfits and weather that Play offers.
- **Email address**: one you read. Everybody can see it. **Website**: https://shivanjayb.github.io/Clothesly/
- **Free or paid**: Free. A free app can never become a paid one.

## Policy > App content

**Privacy policy**: https://shivanjayb.github.io/Clothesly/privacy.html

**App access**: choose *All or some functionality is restricted*, then add one set of instructions:

> Name: Test account. Username and password: a test account you made in the app for this, with a few clothes in it.
> Any other instructions: "The app opens on a sign-in page. 'Browse as a guest' opens it without an account: everything works, and clothes and looks are kept on the phone. The test account shows a wardrobe and looks that are saved online. Location is optional: refuse it and type a city in Profile. To scan clothes: Wardrobe, +, Scan with photos."

**Ads**: No, my app does not contain ads.

**Content ratings**: category *All other app types*. Your own email address, then:

| Question | Answer |
|---|---|
| Violence, blood, fear, horror | No |
| Sexuality or nudity | No |
| Bad language | No |
| Drugs, alcohol or tobacco | No |
| Gambling, simulated or real | No |
| Can people talk to each other or share what they make inside the app? | No: only its owner can see a wardrobe |
| Does the app share someone's current location with other users? | No |
| Can people buy digital goods? | No |
| Is it a web browser, a search engine, a news or an education app? | No |

It should come out as Everyone, PEGI 3 or the same in other countries.

**Target audience and content**: tick 13-15, 16-17 and 18 and over. Leave every younger group empty: the privacy policy says the app is not for children under 13, and ticking one brings in the Families rules. *Could your store listing appeal to children by accident?* No.

**Data safety**: `data-safety.md`.

**Health apps**: *My app does not have any health features*. Height, weight and body shape only change cuts, layers and the 3D model, and the app gives no health advice.

**News**, **Financial features**, **Government apps**: No to each.

**Advertising ID**: No, the app does not use it.

**Permissions**: nothing to declare. The app asks for the approximate location only, while it is open; it has no exact alarm, no background location, and reads photos through the phone's own picker.
