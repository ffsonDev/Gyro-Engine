<p align="center">
  <img src="roundedicon.png" width="96" alt="Gyro Engine">
</p>

# Gyro Engine

Gyro Engine is a visual game engine for Android and desktop. Games are created with event-driven block scripts and a node-based scene editor; the engine itself is built on Godot 4. Projects, assets and builds are managed entirely on the device, including signing and exporting Android APKs without an external toolchain.

## Features

- **Block-based logic.** Events, actions, conditions, custom blocks and packs, user-defined expression functions.
- **Scene editor.** Node tree, screen anchors, grid, gizmos for invisible nodes, per-scene camera state.
- **Runtime subsystems.** Physics, tweens, particles, camera and parallax, audio and video, UI widgets, tables and variables, timers.
- **Expression language.** `$var` / `$payload` / `$param` references with inline autocomplete.
- **On-device export.** Template APK repackaging, binary manifest and `resources.arsc` patching, APK Signature Scheme v2 signing.
- **Project format.** A single versioned JSON document plus an external asset directory; automatic migrations and scheduled backups.
- **Localization.** Russian and English interface; built-in documentation.

## Documentation

User documentation ships inside the engine (Docs screen) and is stored as JSON sources in `res://docs/`.

## Building from source

- Open `project.godot` in the Godot 4.x editor.
- Android export uses the bundled debug keystore by default; release builds require a user keystore configured in project settings.
- Java dependency: `com.android.apksig`, vendored in `android/build/`.

## License

Gyro Engine is released under the [MIT License](LICENSE).

## Acknowledgments

- [Godot Engine](https://godotengine.org) — the amazing open-source game engine
- [Godot File Picker](https://github.com/pattlebass/Godot-File-Picker) — file picker addon for Godot
- [apksig](https://android.googlesource.com/platform/tools/apksig/) — Android SDK build tools

Made with ❤️ by [ffsonDev](https://github.com/ffsonDev)

[Russian documentation / Документация на русском](README.ru.md)
