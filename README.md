<p align="center"><img src="docs/icon.png" width="96" alt="Melodica icon"></p>

<h1 align="center">Melodica</h1>

<p align="center">Local-first atmospheric music player for Android. No backend, no accounts.</p>

<p align="center"><a href="https://melodica.habibhadi.com/">melodica.habibhadi.com</a></p>

<p align="center">
  <img src="web/screenshots/framed/now-playing-lemongrass.png" width="280" alt="Melodica Now Playing screen">
</p>

Plays audio directly from `Music/Melodica/` on the device, with direct-URL downloads, playlists, and Bluetooth/Android Auto support. See [product.md](product.md) for the full spec.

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

## Website

Static site files live in `web/` and can be deployed manually via the **Deploy Static Site** workflow in GitHub Actions.
