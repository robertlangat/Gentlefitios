# Catalog format: `gentlefit-catalog/1`

The online gallery is a **static** set of JSON files plus images. It needs no backend code. You can host it on any HTTPS static host, such as a CDN bucket, Cloudflare R2/Pages, Netlify, S3 + CloudFront or GitHub Pages. It scales to 30,000+ puzzles because the app only ever fetches small pages.

A complete working example ships in `GentleFit/Resources/SampleCatalog/`. That's what the app uses when no catalog URL is configured.

## Files

```
catalog/
  index.json                 # entry point (always fetched first)
  daily.json                 # date -> puzzle id schedule
  pages/flowers-1.json       # one file per category page
  pages/flowers-2.json
  ...
  images/…                   # pictures (can live on another host)
```

### index.json

```json
{
  "format": "gentlefit-catalog/1",
  "catalogVersion": "2026-12-01",
  "generatedAt": "2026-12-01T00:00:00Z",
  "totalCount": 30240,
  "pageSize": 48,
  "daily": "daily.json",
  "categories": [
    { "id": "flowers", "name": "Flowers", "count": 4320, "pageCount": 90,
      "pagePath": "pages/flowers-{page}.json" }
  ],
  "collections": [
    { "id": "autumn-gardens", "title": "Autumn Gardens", "cost": 150 }
  ]
}
```

| Field | Meaning |
|---|---|
| `format` | Must start with `gentlefit-catalog/1`. |
| `catalogVersion` | Any string. When it changes, the app drops its page bookmarks and re-reads pages, so edits and reorderings show up. |
| `totalCount` | The number shown to players as the online catalog size. Make it the real number of items. |
| `categories[].name` | One of `Flowers`, `Nature`, `Animals`, `Art`, `Landmarks`, `Colors`, `Challenging Images`. |
| `categories[].pagePath` | Relative to `index.json`. `{page}` is 1-based. |
| `collections` | Optional. These are coin-unlockable collections. Items join one through `collectionId`. |

### Page file

```json
{
  "category": "flowers", "page": 1, "pageCount": 90,
  "items": [
    {
      "id": "fl-000123",
      "title": "Morning Tulips",
      "category": "Flowers",
      "imageUrl": "images/fl-000123.jpg",
      "thumbnailUrl": "thumbs/fl-000123.jpg",
      "width": 2400, "height": 2400,
      "author": "Jane Example",
      "license": "CC0-1.0",
      "licenseUrl": "https://creativecommons.org/publicdomain/zero/1.0/",
      "sourceUrl": "https://example.org/original/123",
      "mysteryEligible": false,
      "collectionId": null
    }
  ]
}
```

- `id` must be **globally unique and permanent**. Saved games, favourites, downloads and coin rewards are all keyed by it. Never reuse an id for a different picture.
- `imageUrl` / `thumbnailUrl` can be relative (resolved against the catalog base URL) or absolute `https://` URLs. Thumbnails should be about 400 px. Puzzle images should be 1600–2400 px, ideally square. Non-square images are centre-cropped.
- `mysteryEligible: true` takes the picture out of the normal gallery and lists it under **Mystery puzzles**, where its thumbnail is never shown.
- `collectionId` puts the item behind a coin unlock. Leave it null for free gallery puzzles. The starter set, standard gallery and daily puzzle must stay free.
- `author`, `license`, `licenseUrl` and `sourceUrl` are shown on the puzzle page. They are your attribution record (see `IMAGE_ATTRIBUTION.md`).
- The sample catalog uses `gen://style/seed` image URLs. The app draws these pictures on the device, which lets it demonstrate paging and downloads without a server. Real catalogs use `https://`.

### daily.json

```json
{
  "days": { "2026-12-01": "fl-000123", "2026-12-02": "na-000456" },
  "items": [ { "id": "fl-000123", "title": "Morning Tulips", "...": "same fields as a page item" } ]
}
```

`items` repeats the full record of each scheduled puzzle. That way today's puzzle opens even if the player hasn't scrolled to its gallery page yet.

Keys are calendar dates. The app looks up the player's **local** date, so a player in Nairobi and one in Los Angeles each get their own "today". Schedule at least a few weeks ahead. If a date is missing or unreachable, the app shows a clearly labelled offline pick from the built-in set.

## Publishing workflow

1. Prepare images and record the licence details for each one (see `IMAGE_ATTRIBUTION.md`).
2. Generate the page files (any script or spreadsheet export will do). Keep `pageSize` at 24–60.
3. Validate the folder: `python3 tools/validate_catalog.py path/to/catalog`
4. Upload the folder to your host. Serve the JSON with `Content-Type: application/json` and cache it for a short time (5–15 minutes). Images can be cached for a long time.
5. Bump `catalogVersion` in `index.json` **last**, after all pages and images are uploaded.
6. Build the app against the host with `set GFCatalogBaseURL in project.yml (Info.plist) to https://your-host/catalog/`.

The app refreshes the catalog at launch and every 12 hours on a network connection. If a refresh fails, it keeps the last good copy (index, cached pages and daily schedule) and tells the player the gallery may be out of date.
