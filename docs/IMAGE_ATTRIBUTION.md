# Image sourcing & attribution

GentleFit Jigsaw only uses **original, public-domain or appropriately licensed** pictures. Every picture has a source and licence record that ships with it.

## Built-in pictures (this repository)

All 32 bundled pictures (21 starter, 4 mystery and 7 bonus) were drawn procedurally for this project by `tools/generate_assets.py` in the Android repository (robertlangat/Gentlefitjigsaw). They are dedicated to the public domain under **CC0 1.0**. The record for each picture lives in `GentleFit/Resources/Puzzles/manifest.json`:

```json
{ "id": "nature-lake", "title": "Still Lake", "category": "Nature",
  "asset": "puzzles/nature-lake.jpg", "kind": "starter",
  "author": "GentleFit Jigsaw project (procedurally generated)",
  "license": "CC0-1.0", "licenseUrl": "https://creativecommons.org/publicdomain/zero/1.0/",
  "source": "tools/generate_assets.py", "sourceDetail": "nature_lake(seed=22)" }
```

The two sounds (`snap.wav` and `complete.wav`) are synthesised by the same script and are also CC0. No fonts are bundled; the app uses the system fonts.

The "Landmarks" starter pictures show imaginary places (a lighthouse, a windmill and a stone bridge), not real buildings. Photographs of real landmarks should come through the online catalog with proper licences.

## Online catalog pictures

The catalog records the attribution for each item: `author`, `license`, `licenseUrl` and `sourceUrl`. The app shows these on each puzzle page. Before you add a picture:

1. **Check the licence permits this use.** The safest licences are CC0 and Public Domain Mark. CC BY works too, because the app displays attribution. **Avoid** NC (non-commercial) licences if you might ever monetise, avoid ND (no derivatives), because cutting a picture into a puzzle is arguably a derivative, and avoid "editorial use only" images.
2. **Keep evidence.** Save the source page URL, the licence text or version, the date you downloaded the image and the file hash in your content spreadsheet. If a source later changes its terms, that record is what you rely on.
3. **Watch for embedded rights.** Recognisable people need a model release. Logos, artworks inside photos and some buildings, such as the Eiffel Tower at night, can carry separate rights.
4. **Takedowns:** if someone challenges a picture, remove it from the page file and bump `catalogVersion`. The app stops listing it on the next refresh.

Good sources of free, clearly licensed images include public-domain museum collections that publish open-access images (check each museum's terms), Wikimedia Commons files tagged CC0 or PD (verify each file's own licence), and photographers you commission under a written licence.

## Reaching 30,000+ puzzles

The catalog format and the app's paging handle 30,000+ items. **The content itself still has to be sourced.** Today the app ships 32 built-in pictures and a 252-item sample catalog, and it reports those real numbers in the gallery. Treat 30,000+ as the content goal for the hosted catalog. See `LAUNCH_CHECKLIST.md`.
