# iTVT – aplikacja na Androida i Android TV

Aplikacja Flutter: oglądaj TV na żywo, program TV, VOD i parowanie telefonu z telewizorem.

## Zakres publikowanego kodu

W tym repozytorium publikowane są wyłącznie elementy, które nie naruszają bezpieczeństwa architektury iTVT.
Pozostałe części, w tym mechanizmy kontroli dostępu do materiałów i klucze, nie są publikowane,
dlatego niektóre funkcje oficjalnej aplikacji mogą być tu niedostępne

## Budowanie

Zależności: Flutter 3.41.9, Android SDK i JDK 17 lub nowsze.

```sh
flutter pub get
# telefon
flutter build apk --release --flavor mobile --split-per-abi
# Android TV
flutter build apk --release --flavor tv --target lib/main_tv.dart --split-per-abi
```

## Licencja

Kod źródłowy jest dostępny na licencji [MIT](LICENSE).
Nazwa, logo i dźwięk intro nie są nią objęte – szczegóły w [NOTICE.md](NOTICE.md).
