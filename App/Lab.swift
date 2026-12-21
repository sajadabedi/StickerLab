import SwiftUI
import UniformTypeIdentifiers

@main struct Lab: App {
  var body: some Scene { WindowGroup { Bench() } }
}

enum PreviewMode: String, CaseIterable, Identifiable, Hashable, Sendable {
  case peel = "Peel"
  case tilt = "Tilt"

  var id: Self { self }
}

struct StickerItem: Identifiable, Sendable {
  let id = UUID()
  var label: String
  var art: Artwork
  var placement: Placement
  var rotation: Double
}

struct Bench: View {
  static let genres = [
    "Sci-Fi", "Fantasy", "Action", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Horror",
    "Mystery", "Romance", "Thriller",
  ]

  @State private var stickers: [StickerItem]
  @State private var mode: PreviewMode
  @State private var tab: ControlTab = .foil
  @State private var finish = Finish()
  @State private var manual = SIMD2<Double>.zero
  @State private var motion = Motion()
  @State private var controlsOpen = false
  @State private var importing = false
  @State private var entering = false
  @State private var title = "🪩"
  @State private var failed = false
  @State private var work: Task<Void, Never>?
  @Namespace private var fabNamespace
  @Environment(\.scenePhase) var phase
  @Environment(\.accessibilityReduceMotion) var reduced

  init(initialArtwork: Artwork? = nil, label: String = "Sci-Fi", lift: Double = 0) {
    _mode = State(initialValue: .peel)
    if let initialArtwork {
      let placement = Placement(
        progress: lift,
        position: CGSize(width: lift == 1 ? -1 : 0, height: lift == 1 ? -1 : 0))
      _stickers = State(initialValue: [
        StickerItem(label: label, art: initialArtwork, placement: placement, rotation: -9)
      ])
    } else {
      _stickers = State(initialValue: [])
    }
  }

  #if DEBUG
    // Populate the first canvas frame even when asynchronous tasks are paused.
    static let previewArtwork: Artwork? = {
      guard let icon = GenreArtwork(name: "Sci-Fi").render(), let foil = UIImage(named: "Foil")?.cgImage else {
        return nil
      }
      return Artwork.prepare(icon, foil: foil)
    }()
    static let emojiArtwork: Artwork? = {
      guard let icon = TextArtwork("🦋", label: "Butterfly").render(), let foil = UIImage(named: "Foil")?.cgImage
      else { return nil }
      return Artwork.prepare(icon, foil: foil)
    }()
  #endif

  private func loadDefaults() {
    work?.cancel()
    guard let foil = UIImage(named: "Foil")?.cgImage else {
      failed = true
      return
    }
    let starters: [(any ArtworkSource, CGSize, Double)] = [
      (GenreArtwork(name: "Sci-Fi"), CGSize(width: -0.45, height: -0.46), -8),
      (TextArtwork("🦋", label: "Butterfly"), CGSize(width: 0.46, height: -0.02), 7),
      (GenreArtwork(name: "Action"), CGSize(width: -0.32, height: 0.48), -5),
    ]
    work = Task {
      var loaded: [StickerItem] = []
      for (source, origin, rotation) in starters {
        guard !Task.isCancelled else { return }
        if let art = await source.prepare(foil: foil) {
          let placement = Placement(origin: origin, position: origin)
          loaded.append(
            StickerItem(label: source.label, art: art, placement: placement, rotation: rotation))
        }
      }
      guard !Task.isCancelled else { return }
      stickers = loaded
    }
  }

  private func addSticker(_ source: some ArtworkSource) {
    guard let foil = UIImage(named: "Foil")?.cgImage else {
      failed = true
      return
    }
    Task {
      guard let art = await source.prepare(foil: foil) else {
        failed = true
        return
      }
      let offset = CGSize(
        width: Double.random(in: -0.25...0.25),
        height: Double.random(in: -0.25...0.25))
      let rotation = Double.random(in: -10...10)
      let item = StickerItem(
        label: source.label,
        art: art,
        placement: Placement(origin: offset, position: offset),
        rotation: rotation)
      withAnimation(reduced ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
        stickers.append(item)
      }
    }
  }

  private func bringToFront(_ id: UUID) {
    guard let index = stickers.firstIndex(where: { $0.id == id }),
      index != stickers.indices.last
    else { return }
    let item = stickers.remove(at: index)
    stickers.append(item)
  }

  var body: some View {
    let active = phase == .active && !reduced && finish.motion
    GeometryReader { geo in
      let side = min(230, max(165, min(geo.size.width, geo.size.height) * 0.46))
      ZStack {
        Color(white: 0.96).ignoresSafeArea()

        if stickers.isEmpty {
          ProgressView()
        } else {
          ZStack {
            ForEach($stickers) { $item in
              Sticker(
                art: item.art, finish: finish, motion: motion, manual: manual,
                peelMode: mode == .peel, boardSize: geo.size, side: side,
                rotation: item.rotation, coordinateSpace: .named("board"),
                onFocus: { bringToFront(item.id) },
                placement: $item.placement
              )
              .accessibilityLabel(item.label + " sticker")
            }
          }
          .frame(width: geo.size.width, height: geo.size.height)
          .coordinateSpace(name: "board")
        }

        if let detachedIndex = stickers.lastIndex(where: { $0.placement.detached }), !controlsOpen {
          Button("Stick here") {
            withAnimation(reduced ? nil : .easeInOut(duration: 0.25)) {
              stickers[detachedIndex].placement.release(moving: true)
            }
          }
          .font(.subheadline.weight(.medium))
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(.regularMaterial, in: Capsule())
          .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
          .padding(.bottom, 26)
        }

        fabOverlay(in: geo.size)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          .padding(20)
      }
    }
    .preferredColorScheme(.light)
    .tint(.primary)
    .onAppear { if stickers.isEmpty { loadDefaults() } }
    .onChange(of: active, initial: true) { _, on in motion.start(on) }
    .onDisappear { motion.start(false) }
    .alert("Text or emoji", isPresented: $entering) {
      TextField("Sticker", text: $title)
      Button("Cancel", role: .cancel) {}
      Button("Add") { addSticker(TextArtwork(title)) }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .svg]) { result in
      guard case .success(let url) = result else { return }
      addSticker(Artwork.fileSource(for: url))
    }
    .alert("Couldn’t read the artwork", isPresented: $failed) {
      Button("OK") {}
    } message: {
      Text("Choose an image with visible content or try a simpler SVG.")
    }
  }

  @ViewBuilder
  private func fabOverlay(in size: CGSize) -> some View {
    let toggleAnimation: Animation? =
      reduced ? nil : .spring(response: 0.36, dampingFraction: 0.84)

    if controlsOpen {
      VStack(spacing: 12) {
        HStack(spacing: 10) {
          Picker("Mode", selection: $mode) {
            ForEach(PreviewMode.allCases) { mode in
              Text(mode.rawValue).tag(mode)
            }
          }
          .pickerStyle(.segmented)

          Menu {
            Button("Text or emoji", systemImage: "textformat") { entering = true }
            Button("Image or SVG", systemImage: "folder") { importing = true }
            Divider()
            Button("🦋 Butterfly") { addSticker(TextArtwork("🦋", label: "Butterfly")) }
            ForEach(Self.genres, id: \.self) { genre in
              Button {
                addSticker(GenreArtwork(name: genre))
              } label: {
                Label(genre, image: "Genres/" + genre)
              }
            }
          } label: {
            Image(systemName: "plus")
              .font(.body.weight(.semibold))
              .frame(width: 34, height: 34)
              .background(Color.black.opacity(0.06), in: Circle())
          }
          .accessibilityLabel("Add sticker")

          Button {
            withAnimation(toggleAnimation) { controlsOpen = false }
          } label: {
            Image(systemName: "xmark")
              .font(.body.weight(.semibold))
              .frame(width: 34, height: 34)
              .background(Color.black.opacity(0.06), in: Circle())
          }
          .accessibilityLabel("Close controls")
        }

        Divider()

        Controls(
          f: $finish,
          manual: $manual,
          tab: $tab,
          available: motion.available && !reduced,
          onResetBoard: { loadDefaults() }
        )
      }
      .padding(16)
      .frame(width: min(size.width - 32, 360), height: min(size.height * 0.56, 420))
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 28, style: .continuous)
          .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
      )
      .shadow(color: .black.opacity(0.14), radius: 22, y: 10)
      .matchedGeometryEffect(id: "fabContainer", in: fabNamespace)
    } else {
      Button {
        withAnimation(toggleAnimation) { controlsOpen = true }
      } label: {
        Image(systemName: "slider.horizontal.3")
          .font(.title3.weight(.semibold))
          .frame(width: 56, height: 56)
          .background(.regularMaterial, in: Circle())
          .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
          .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
      }
      .accessibilityLabel("Open sticker controls")
      .matchedGeometryEffect(id: "fabContainer", in: fabNamespace)
    }
  }
}

#if DEBUG
  #Preview("Sticker playground") {
    Bench()
  }

  #Preview("Butterfly") {
    Bench(initialArtwork: Bench.emojiArtwork, label: "Butterfly")
  }

  #Preview("Half peeled") {
    Bench(initialArtwork: Bench.emojiArtwork, label: "Butterfly", lift: 0.54)
  }

  #Preview("Fully peeled") {
    Bench(initialArtwork: Bench.previewArtwork, lift: 1)
  }
#endif
