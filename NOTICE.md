# Marka, dźwięk i licencje zewnętrzne

## Czego licencja MIT nie obejmuje

Licencja MIT z pliku `LICENSE` dotyczy kodu źródłowego. Nie obejmuje:

- **marki:** nazwy „iTVT”, logo, ikon i banerów (`icon/`, `itvt_logo.png`, `tv_banner.png`, ikony `mipmap-*` i `Assets.xcassets`),
- **dźwięku intro:** `assets/intro_apptv.mp3` i `android/app/src/main/res/raw/intro_apptv.mp3` to jest dźwięk autorski.

Wszystkie prawa są do nich zastrzeżone.

## Składniki zewnętrzne

- **libmpv i FFmpeg** (przez pakiet `media_kit_libs_android_video`, trafiają do APK): LGPL v3 lub nowsza, budowane bez części GPL.
  Źródła i skrypty budowania: https://github.com/media-kit/libmpv-android-video-build
- **`assets/certs/cacert.pem`** (certyfikaty Mozilli, z https://curl.se/docs/caextract.html): MPL 2.0.
- Pakiety Dart/Flutter z `pubspec.yaml` mają własne licencje (głównie BSD, MIT i Apache 2.0).
