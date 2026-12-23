# ColorBoardReborn 🎨
### Adaptive keyboard colors matching the active app's icon!

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="ColorBoardRebornIconDark.png">
    <img src="ColorBoardRebornIconLight.png" width="280" alt="ColorBoardReborn icon" style="border-radius: 18px;">
  </picture>
</p>

---

## Compatibility

Supports **rootless jailbreaks** on iOS 15.0 and later (`arm64` / `arm64e`). Tested on **iOS 17.0 with Dopamine**.

Download from **[Releases](https://github.com/shalamand3r/ColorBoardReborn/releases)** or **[Add my Sileo Repo](https://shalamand3r.github.io)**

---

## How it works

Extracts the active app icon's dominant color using saturation-weighted HSV bucketing, forces the dark frosted keyboard appearance so keys stay translucent glass, and tints the keyboard backdrop seamlessly across the keys, predictive bar, and dock bar.

---

## Build

```sh
./build.sh
```

Produces `ColorBoardReborn.dylib` (`arm64` + `arm64e`, ad-hoc signed with `ldid`). Copy `ColorBoardReborn.dylib` and `ColorBoardReborn.plist` to `/var/jb/Library/MobileSubstrate/DynamicLibraries/`.

---

## Credits

- Original **ColorBoard** concept by Guillermo Moran.

<p align="center">
  <a href="https://github.com/shalamand3r/ColorBoardReborn/releases"><img src="https://img.shields.io/github/downloads/shalamand3r/ColorBoardReborn/total?style=plastic&logo=github&label=Downloads&color=f95bfb"></a>
  <a href="https://ko-fi.com/shalamand3r"><img src="https://img.shields.io/badge/Support%20me-ff5e5b?style=plastic&logo=kofi&labelColor=555" alt="Support me on Ko-fi"></a>
</p>
