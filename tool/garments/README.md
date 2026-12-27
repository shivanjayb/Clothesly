# The models that find clothes in a photo

`build.py` makes them, `SOURCES.md` says where they come from and how good they
are. Run `build.py` again after changing the words in
`lib/services/garment_kinds.dart`.

To see what the app makes of a folder of photos, without a phone:

    pip install ai-edge-litert==1.4.0 numpy   # Python 3.12 or older; the app has 1.4.2
    python tool/garments/serve.py &
    PHOTOS=folder OUT=folder flutter test tool/garments/read_test.dart

`OUT` then holds every cut-out and `found.json`. Look at the cut-outs: a right
name says nothing about a sleeve that is missing.
