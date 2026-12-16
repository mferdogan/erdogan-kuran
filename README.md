# Erdogan's Kuran Project

A Quran reader web app: Arabic text, translations, transliteration, recitation audio,
search, bookmarks (with optional live sharing), auto-scroll, and offline reading of pages
already opened. Installable on phones as an app.

Live site: https://erdogan-kuran.netlify.app

## Files
- `index.html` - the whole app (HTML, styles and script in one file)
- `manifest.webmanifest`, `icon-*.png`, `apple-touch-icon.png` - app name and icons for installing
- `sw.js` - background script for installing and offline reading
- `netlify.toml` - tells Netlify to publish these files as they are (no build step)
- `supabase-setup.sql` - one-time database setup for shared bookmarks (already applied)

## Data sources
Text and translations: https://alquran.cloud · Recitations: https://islamic.network

## Publishing
Every change pushed to the `main` branch is published automatically by Netlify,
usually within a minute. Earlier versions stay listed under Deploys in Netlify and can be restored there.
