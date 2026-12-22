# Erdogan's Kuran Project

A Quran reader web app: Arabic text, translations, transliteration, recitation audio,
search, bookmarks, optional Google sign-in (bookmarks and settings on every device, sharing chosen bookmarks with groups), auto-scroll, and offline reading of pages
already opened. Installable on phones as an app.

Live site: https://kurani-kerim.netlify.app

## Files
- `index.html` - the whole app (HTML, styles and script in one file)
- `manifest.webmanifest`, `icon-*.png`, `apple-touch-icon.png` - app name and icons for installing
- `sw.js` - background script for installing and offline reading
- `netlify.toml` - tells Netlify to publish these files as they are (no build step)
- `supabase-accounts.sql` - database setup for accounts, groups and bookmarks (already applied)
- `supabase-setup.sql` - setup for the old code-based shared lists (no longer used by the app)
- `tevhidname-ar.json` - Arabic text of the Tevhîdnâme (122 parts), from Online Keyfiyet
- `UthmanicHafs1Ver18.ttf` - KFGQPC HAFS Uthmanic Script by the King Fahd Glorious Quran Printing Complex, unmodified; its licence (in the font file) allows free use and distribution but no changes or sale
- `privacy.html` - privacy page, linked from the Google sign-in screen

## Data sources
Text and translations: https://alquran.cloud · Recitations: https://islamic.network

## Publishing
Every change pushed to the `main` branch is published automatically by Netlify,
usually within a minute. Earlier versions stay listed under Deploys in Netlify and can be restored there.
