# StickerLab

An interactive holographic sticker playground built in Swift, SwiftUI and Metal. It explores how a physical foil sticker should feel on glass, from subtle tilt reflections to peeling from any corner and sticking it back down.

<table>
  <tr>
    <td align="center"><img src="Previews/Tilt.png" alt="Tilt view" width="220"><br><sub>Tilt</sub></td>
    <td align="center"><img src="Previews/Peel.png" alt="Peel view" width="220"><br><sub>Peel</sub></td>
    <td align="center"><img src="Previews/Detached.png" alt="Detached view" width="220"><br><sub>Detached</sub></td>
    <td align="center"><img src="Previews/Butterfly.png" alt="Butterfly sticker" width="220"><br><sub>Emoji artwork</sub></td>
  </tr>
</table>

## The experience

**Tilt**
Drag across the sticker or tilt your device to shift the holographic sheen and sparkle. On motion-capable devices, the neutral pose resets after two quiet seconds so reflections stay centred in your hand. In Simulator, use the Motion tab for manual pitch and roll. Reduce Motion turns sensor tracking off.

**Peel and stick**
Switch to Peel and pull from any corner towards the opposite corner. On smaller screens the controls move out of the way. Let go halfway and the corner springs back flat. Faint dots trace only the edge you are lifting. Pull it all the way loose to see the full dotted outline, then drag it anywhere and drop it down, or tap Stick here.

**Finish and cut**
Tune the foil sheen, sparkle, gloss, grain and gradient angle in Foil. Adjust the white die-cut margin and drop shadow in Cut. Use the ellipsis menu to reset everything or copy a Swift snapshot of the current finish.

**Custom artwork**
Pick one of the built-in genre icons or the butterfly emoji at the top left. Tap `+` to enter your own text or emoji, or import a transparent PNG or standalone SVG from Files. Everything stays session-only.

## Built in Swift

StickerLab is a standalone Swift 6 app with no third-party dependencies.

- **SwiftUI** drives the layout, gestures, spring physics and live Xcode Previews.
- **Metal** (`App/Laminate.metal`) handles the die-cut edge, spectral gradient, white sparkle pass and curled paper back in a single stitchable shader.
- **CoreMotion** (`App/Motion.swift`) tracks tilt, drops to 8 Hz at rest and stops when inactive. No perpetual redraw timer runs.
- **Texture atlas** (`App/Artwork.swift`) prepares a 1024 px atlas from any transparent `CGImage` paired with `App/Foil.png`. The white cut follows alpha, including internal holes.

## Running it

1. Open `StickerLab.xcodeproj` in Xcode.
2. Select the `StickerLab` scheme and run on an iPhone or iPad simulator (iOS 26 or later).
3. You can also try it directly in Xcode Canvas. Open `App/Lab.swift` or `App/Sticker.swift`, choose **Editor > Canvas**, and switch to Live mode.

XcodeGen (`project.yml`) is only needed if you want to regenerate the project file.
