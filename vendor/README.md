# vendor

`supabase-2.120.0.js` is `dist/umd/supabase.js` uit het npm-pakket `@supabase/supabase-js` versie 2.120.0, ongewijzigd (MIT, zie `LICENSE-supabase-js`).

De site laadt dit bestand zelf in plaats van van een CDN. Zo kan een gewijzigde of kapotte release niet ongemerkt in de browser komen, en staat de Content-Security-Policy in `index.html` alleen scripts van de eigen site toe.

SHA-384: `e76aabaf8836a2d23a0cedc663d69592b32fa5c210999b14157ccc1774aa57fc7b7160f17dd5e634168d8f5962a35315`

Bijwerken:

```
npm pack @supabase/supabase-js@<versie>
tar xzf supabase-supabase-js-<versie>.tgz
cp package/dist/umd/supabase.js vendor/supabase-<versie>.js
sha384sum vendor/supabase-<versie>.js
```

Pas daarna de bestandsnaam in `index.html` aan, draai `test/voorkant.py` en verwijder de oude versie.

## jsPDF

`jspdf-4.2.1.umd.min.js` is `dist/jspdf.umd.min.js` uit het npm-pakket `jspdf` versie 4.2.1, ongewijzigd (MIT, zie `LICENSE-jspdf`). Gebruikt voor de knop "PDF mailen" op het tabblad Dossiers (sinds 7-12-2026). Het script wordt pas geladen als iemand op de knop drukt (`laadJsPDF()` in `app.js`), niet bij het openen van de site.

SHA-384: `aa8bc9c1205b4433cfe5c1230a9f12d143faeb0aef9e369aeb45cc386cd335a9eb4e172b19f5df9d992f818f0dd4a4f7`

Bijwerken: `npm pack jspdf@<versie>`, `tar xzf jspdf-<versie>.tgz`, `cp package/dist/jspdf.umd.min.js vendor/jspdf-<versie>.umd.min.js`, pas de naam aan in `app.js` (`JSPDF_SRC`), draai `test/voorkant.py` en verwijder de oude versie.
