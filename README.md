# 🪩 StickerLab

An interactive holographic sticker playground built in Swift, SwiftUI and Metal. Drop in, peel a sticker from any corner, tilt it in the light, and stick it somewhere new.

<table>
  <tr>
    <td align="center"><img src="Previews/Tilt.png" alt="Tilt view" width="220"><br><sub>Tilt</sub></td>
    <td align="center"><img src="Previews/Peel.png" alt="Peel view" width="220"><br><sub>Peel</sub></td>
    <td align="center"><img src="Previews/Detached.png" alt="Detached view" width="220"><br><sub>Detached</sub></td>
    <td align="center"><img src="Previews/Butterfly.png" alt="Butterfly sticker" width="220"><br><sub>Emoji artwork</sub></td>
  </tr>
</table>

## ✨ The experience

- **Play straight away** with a few stickers already laid out on a clean light grey canvas.
- **Peel and stick** from any corner. Let go halfway to spring back, or pull it loose to move it somewhere new, leaving a faint patch of glue and torn backing behind.
- **Tilt for sheen** by dragging or moving your device to catch the holographic foil and sparkle.
- **Add your own** from the toolbar `+` button using text, emoji, PNG or SVG.
- **Peeking bottom sheet** stays tucked at the bottom like Maps. Drag it up to tune the foil, cut or motion, and pull it back down to get it out of the way.

## 🛠️ Built in Swift

Standalone Swift 6 app with zero third-party dependencies.

- **SwiftUI** for layout, gestures, spring physics and live Xcode Previews.
- **Metal** (`App/Laminate.metal`) for the die-cut edge, spectral foil, sparkle pass and curled back.
- **CoreMotion** (`App/Motion.swift`) for live tilt, throttling at rest and stopping when inactive.

## 🚀 Running it

1. Open `StickerLab.xcodeproj` in Xcode.
2. Pick the `StickerLab` scheme and run on an iPhone or iPad simulator (iOS 26+).
3. Or open `App/Lab.swift` in **Editor > Canvas** and switch to Live mode.
