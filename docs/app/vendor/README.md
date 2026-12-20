# Libraries served from our own site

These files are copies of open-source libraries at pinned versions, kept here so that no page waits on an outside service. Nothing in this folder is edited by hand. Each file's version is in its name, so a new version is a new file and needs no version tag.

| File | Package | Version | sha256 |
| --- | --- | --- | --- |
| `supabase-js-2.49.4.js` | `@supabase/supabase-js` | 2.49.4 | `f7b416a083892f2883688e11f81e1fb828785a8b559bc4ee2523cc5515a31bbf` |
| `qrcode-1.5.4.js` | `qrcode` | 1.5.4 | `31516ff86fa9ad97e984b9a9f4f600a10cadf1847c45480919ab2c6c52fd7621` |
| `leaflet-1.9.4/leaflet.js` | `leaflet` | 1.9.4 | `db49d009c841f5ca34a888c96511ae936fd9f5533e90d8b2c4d57596f4e5641a` |
| `leaflet-1.9.4/leaflet.css` | `leaflet` | 1.9.4 | `a7837102824184820dfa198d1ebcd109ff6d0ff9a2672a074b9a1b4d147d04c6` |

## How they were made (20 Dec 2026)

In an empty folder, from the npm registry, with install scripts off:

    npm install --ignore-scripts --save-exact @supabase/supabase-js@2.49.4 qrcode@1.5.4 leaflet@1.9.4 esbuild@0.28.2
    esbuild node_modules/@supabase/supabase-js/dist/module/index.js --bundle --platform=browser --format=esm --minify --legal-comments=none --target=es2020 --outfile=supabase-js-2.49.4.js
    esbuild node_modules/qrcode/lib/browser.js --bundle --platform=browser --format=esm --minify --legal-comments=none --target=es2020 --outfile=qrcode-1.5.4.js

The database library's file holds these packages: `@supabase/supabase-js` 2.49.4, `@supabase/auth-js` 2.69.1, `@supabase/functions-js` 2.4.4, `@supabase/node-fetch` 2.6.15, `@supabase/postgrest-js` 1.19.4, `@supabase/realtime-js` 2.11.2, `@supabase/storage-js` 2.7.1 and `ws` 8.23.4 (its browser stub). The QR library's file holds `qrcode` 1.5.4 and `dijkstrajs` 1.0.3. The Leaflet files are `dist/leaflet.js`, `dist/leaflet.css` and `dist/images/` from the package, unchanged.

The fonts (`docs/fonts.css` and `docs/assets/fonts/`) are the woff2 files of `@fontsource/ibm-plex-mono` 5.3.2 (weights 400, 500, 700) and `@fontsource/rubik` 5.3.1 (weights 700, 900), with their licences beside them.

## Licences

Every package above is under the MIT licence, except Leaflet (BSD 2-Clause) and the fonts (SIL Open Font Licence). The licence texts are in `licences/`.
