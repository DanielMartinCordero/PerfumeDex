# Perfuvia brand identity

Source files for the logo and the app icon. This folder is **not** bundled into the app or deployed to Hosting: it holds the originals and the input images for the icon and splash generators.

Colours: petrol `#0E5361` (brand) and purple `#673AB7` (emotion). Dark mode: `#F2F4F4` / light petrol `#62B6C4` and lilac `#B39DDB`. Dark background `#0B0E0F`.

## Contents

| File | Use |
| --- | --- |
| `logo/perfuvia-logo(-dark).svg` | Primary logo, outlined (no font needed). Use it to export the logo at any size (web, social media, shops). |
| `logo/perfuvia-logo-horizontal(-dark).svg` | Monogram + PERFUVIA on one line, for app bars and headers. |
| `icon/perfuvia-icon-1024.png` | App icon. Input for `flutter_launcher_icons` and for store listings. |
| `icon/perfuvia-icon-adaptive-foreground(-dark)-1024.png` | Foreground layer of the Android adaptive icon and image of the Android 12+ splash. |

The PNGs the app actually draws live in `assets/logo/` (used by `PerfuviaLogo`).

## Regenerating icons and splash

Only needed when the logo changes:

- App icon: `dart run flutter_launcher_icons`
- Native splash (Android, iOS and web): `dart run flutter_native_splash:create`

Both are configured at the end of `pubspec.yaml`. Commit the files they generate (Android `res/`, iOS `Assets.xcassets`, `web/splash/`, `web/index.html`).
