<p align="center"><img src="docs/icon.png" width="96" alt="Melodica icon"></p>

<h1 align="center">Melodica</h1>

Local-first atmospheric music player for Android. Plays music from `Music/Melodica/` on the device, with direct-URL downloads, playlists, and Bluetooth/Android Auto support. No backend, no accounts. See [product.md](product.md) for the full spec.

## Run

```sh
flutter pub get
flutter run
```

## Build APK

```sh
./build_apk.sh
```

Builds a release APK and saves it as `releases/melodica-<version>.apk`. Set the version in `pubspec.yaml`. For release signing, copy `android/key.properties.example` to `android/key.properties` and fill it in.
