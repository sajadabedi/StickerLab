# StickerLab

Open StickerLab.xcodeproj, choose the StickerLab scheme and run on an iPhone or iPad simulator with iOS 26 or later. The project is standalone. XcodeGen is only needed to regenerate it after editing project.yml.

Choose a genre or the butterfly emoji at the top left. Use + to enter text or emoji, or choose an image from Files. Transparent PNGs and standalone SVGs work best. A solid photo will have a rectangular edge. SVGs are loaded as local images with scripts and network resources disabled. Convert linked assets and unusual fonts to embedded images or paths. Very fine details can be lost at the 1024-pixel working resolution.

- Tilt moves the reflections when you drag. Motion offers manual pitch and roll offsets for Simulator. On motion-capable devices the neutral pose resets after two quiet seconds. Reduce Motion disables sensor tracking.
- Peel from any corner towards the opposite corner. On compact screens the controls move out of the way. Release a partial peel to spring back. Faint dots appear only along the edge you lift. Once loose, drag and drop to stick the sticker down, or tap Stick here. The full dotted outline appears once detached and disappears on placement. Return to Tilt to adjust the finish.
- Scroll Foil for the gradient angle. Cut adjusts the white margin in texture pixels and the shadow. The ellipsis menu resets the controls or copies a snapshot. The Swift snippet uses the project's Snapshot and Finish types. Settings and imports are session-only.

## Reuse

Artwork.prepare builds a texture atlas from a square 1024 px transparent CGImage and Foil.png. Use Artwork.raster for a UIImage. Sticker renders the atlas with Laminate.metal. The stroke follows alpha, including large internal holes. The fold uses a reflected surface with a shaded crease. The GPU applies a linear spectral gradient and a separate white sparkle pass. No perpetual redraw timer runs. Motion sampling drops to 8 Hz at rest and stops when inactive.

App/Foil.png supplies the grain, sparkle and reflection channels. No Blender installation is needed.

## Xcode canvas

Open App/Lab.swift or App/Sticker.swift and choose Editor > Canvas. Select an iOS simulator and use Live mode to drag the sticker, change genres and adjust the controls.
