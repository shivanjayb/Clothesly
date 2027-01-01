# The outfit collection

What "Ideas" and "Looks to try" suggest. Everything here was written for this
app: no shop's catalog, no scraped data, no brands. Dress traditions are described
from general knowledge; corrections from people who wear them are welcome.

| File | What it is |
|---|---|
| `garments.txt` | Everyday clothes, one to a line. The header explains the letters |
| `traditions.txt` | Traditional pieces, and whole looks for each place, best known first |
| `build.py` | What goes with what. Puts the looks together and writes everything below |
| `schema.sql` | The three read-only tables |
| `../../assets/catalog.json` | The bundled copy (written, don't edit) |
| `../../supabase/migrations/*_outfit_catalog.sql` | Tables and rows (written, don't edit) |

## Changing it

1. Edit `garments.txt` or `traditions.txt`. A new place also needs a line in
   `lib/services/traditions.dart`, so the app knows which country it is in.
2. Raise `VERSION` in `build.py`, or phones keep the copy they have.
3. `python3 tool/catalog/build.py --report` (about three minutes) and read the looks it prints.
4. `flutter test test/catalog_test.dart` holds every look against the app's own rules.
   `flutter test test/taste_test.dart` then checks what people would be shown.

Once the first migration is applied, leave that file alone and send later data as a new one:

    python3 tool/catalog/build.py --data-only --sql supabase/migrations/<date>_outfit_catalog_2.sql

Phones look at `catalog_version` once a day at most, fetch the rest only when it is
newer than their own, check it, and use it from the next start. Without the tables,
or without a connection, they use the bundled copy.
