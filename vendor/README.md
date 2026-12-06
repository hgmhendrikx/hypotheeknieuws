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
