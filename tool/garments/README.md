# The models that find clothes in a photo

`build.py` makes them, `SOURCES.md` says where they come from and how good they
are. Run `build.py` again after changing the words of a kind or a color in
`lib/services/garment_kinds.dart`.

To see what the app makes of a folder of photos, without a phone:

    pip install ai-edge-litert==1.4.0 numpy   # Python 3.12 or older; the app has 1.4.2
    python tool/garments/serve.py &
    PHOTOS=folder OUT=folder flutter test tool/garments/read_test.dart

`OUT` then holds every cut-out and `found.json`. Look at the cut-outs: a right
name says nothing about a sleeve that is missing.

## Measuring the colors

`colors.json` says for 521 photos which names a person would give the color of
the piece: the best one first, then others that are fair. They were written down
by looking at the cut-outs. No photo is in it, only the file name each has in the
[clothing dataset](https://github.com/alexeygrigorev/clothing-dataset-small), or
the id in its Unsplash link (`photo-...`) for those of `assets/photos.json`.
Put the photos in one folder under these names, run `read_test.dart`, then:

    python tool/garments/colors.py score OUT          # the part to tune on
    python tool/garments/colors.py score OUT held     # only when you are done

Looking at `held` and then changing something makes its number worthless.

The numbers in `garmentColours` are what

    python tool/garments/colors.py fit OUT            # needs numpy and pillow

prints for the part to tune on, to within one: the middle color of the cloth in
those photos, and how often each color occurs. The model's opinion counts 1.2
times, and under 0.6 sureness the app asks. Both were chosen on that part too.
