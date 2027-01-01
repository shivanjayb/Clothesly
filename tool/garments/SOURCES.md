# Where the clothes models come from

The four files in `android/app/src/main/assets/garments` are made by `build.py`
from these downloads, whose checksums it verifies. `assets/licences/garments.txt`
is the notice that ships in the app.

| File | From | Licence | Changed |
|---|---|---|---|
| `touch.tflite` (6.2 MB): the outline of the thing at a point | Google, [MagicTouch](https://storage.googleapis.com/mediapipe-models/interactive_segmenter/magic_touch/float32/1/magic_touch.tflite), [model card](https://storage.googleapis.com/mediapipe-assets/Model%20Card%20MagicTouch.pdf) | Apache-2.0 | no |
| `wear.tflite` (4.4 MB): hair, skin, clothes, other things worn | Google, [selfie multiclass](https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_multiclass_256x256/float32/1/selfie_multiclass_256x256.tflite), [model card](https://storage.googleapis.com/mediapipe-assets/Model%20Card%20Multiclass%20Segmentation.pdf) | Apache-2.0 | weights in 8 bits |
| `pose.tflite` (2.8 MB): the joints of a body | Google, [pose landmarker lite](https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task), [model card](https://storage.googleapis.com/mediapipe-assets/Model%20Card%20BlazePose%20GHUM%203D.pdf) | Apache-2.0 | taken out of the `.task` file |
| `kind.tflite` (22.8 MB): what a piece is called | Microsoft, [TinyCLIP](https://github.com/wkcn/TinyCLIP-model-zoo) `TinyCLIP-auto-ViT-22M-32-Text-10M-LAION400M` | MIT | picture half only, our words built in, weights in 8 bits |

What they were trained on, where it is stated:

- MagicTouch and the pose model: Google's own photos, including photos of people
  who agreed to it. The multiclass card doesn't name its training photos.
- TinyCLIP: LAION-400M, a public list of links to pictures on the web with their
  captions. The list is CC-BY-4.0; the pictures belong to their owners and were
  not licensed one by one. No picture is in the model or in the app. Anyone who
  wants a model without web pictures has to replace `kind.tflite`: 224 x 224 RGB
  from 0 to 255 in, one mark for each line of both lists in
  `garment_kinds.dart` out.

The program that runs them is Google’s LiteRT 1.4.2, Apache-2.0. Its parts that ask
for their own notice (Caffe, XNNPACK, cpuinfo, pthreadpool) are in that file too.

## How good it is

`read_test.dart` runs the app's own Dart code with these same files, here with
LiteRT 1.4.0 for Python, the closest there is to the app's 1.4.2. Measured on
2026-12-27, counting a photo as right when a piece of the right type was found.

People's own photos of one piece, on a floor, a bed or a hanger: 128 photos from
the test part of the [clothing dataset](https://github.com/alexeygrigorev/clothing-dataset-small)
(free to use for any purpose; not in this repository). Nothing was adjusted on
these 128; other photos of the same set were used for that.

| | Right | | Right |
|---|---|---|---|
| Dress | 11 of 13 | Shoes | 13 of 13 |
| Hat | 12 of 12 | Shorts | 12 of 13 |
| Long sleeves | 12 of 13 | Skirt | 12 of 12 |
| Outerwear | 11 of 13 | T-shirt | 9 of 13 |
| Pants | 13 of 13 | **All** | **118 of 128 (92%)** |
| Shirt | 13 of 13 | Exactly one piece found | 122 of 128 |

Of the pieces it was at least 80% sure of, 109 of 115 were right; between 50 and
80%, 7 of 16; under 50%, 2 of 3. So the app asks people to check under 80%.

The app's 250 library photos, mostly people wearing whole outfits, which the
rules *were* adjusted on:

| | Right | | Right |
|---|---|---|---|
| T-shirt | 8 of 12 | Outerwear | 29 of 33 |
| Top | 51 of 63 | Shoes | 12 of 13 |
| Hoodie | 5 of 7 | Accessory | 8 of 10 |
| Pants | 33 of 45 | Traditional | 33 of 41 |
| Dress | 21 of 26 | **All** | **200 of 250 (80%)** |

### Colors

Until 2026-12-31 this said that the color had exactly the library's name about
40% of the time (71 of 171 photos). That yardstick was unfair: it knew one name
for each photo, and Navy or Black is often a matter of taste. By the same
yardstick it is now 107 of 171 (63%).

The new one is `colors.json`: the best name and other fair ones, written down by
looking at each cut-out. The rules and numbers were set on 269 of the photos, and
these 252 others were measured once, at the end:

| | Best of 32 names, before | now | A fair name, before | now |
|---|---|---|---|---|
| People's own photos, 128 | 53 (41%) | 86 (67%) | 84 (66%) | 109 (85%) |
| Library photos, 124 | 60 (48%) | 89 (72%) | 86 (69%) | 112 (90%) |
| **All, 252** | **113 (45%)** | **175 (69%)** | **170 (67%)** | **221 (88%)** |

A photo without any find counts as wrong. The app now asks about the color of 32
of the 252, and a fair name was among the choices for 31 of them. Where it
doesn't ask, 198 of 220 are fair. On the photos for setting the rules, stripes and
patterns, pale clothes in dim light, and a piece of the floor cut out along with the
clothes went wrong most.

The kinds, their sureness and the number of model runs are the same for all 538
photos measured before and after.

What goes wrong most: two pieces of one color worn together become one, silk and
satin shirts look like jackets, long blouses and short dresses are mixed up, and
bright patterned rugs can bring a scrap along.
