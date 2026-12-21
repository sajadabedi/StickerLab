import SwiftUI
import UniformTypeIdentifiers
import simd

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
  var zIndex: Double
}

struct Bench: View {
  private static let peekingDetent: PresentationDetent = .height(80)

  @State private var stickers: [StickerItem]
  @State private var residues: [ResidueMark] = []
  @State private var topZIndex: Double = 3
  @State private var mode: PreviewMode
  @State private var tab: ControlTab = .foil
  @State private var finish = Finish()
  @State private var manual = SIMD2<Double>.zero
  @State private var motion = Motion()
  @State private var sheetDetent: PresentationDetent = Bench.peekingDetent
  @State private var importing = false
  @State private var entering = false
  @State private var title = "✨"
  @State private var failed = false
  @State private var export = ""
  @State private var work: Task<Void, Never>?
  @Environment(\.scenePhase) var phase
  @Environment(\.accessibilityReduceMotion) var reduced

  init(initialArtwork: Artwork? = nil, label: String = "Disco", lift: Double = 0) {
    _mode = State(initialValue: .peel)
    if let initialArtwork {
      let placement = Placement(
        progress: lift,
        position: CGSize(width: lift == 1 ? -1 : 0, height: lift == 1 ? -1 : 0))
      _stickers = State(initialValue: [
        StickerItem(label: label, art: initialArtwork, placement: placement, rotation: -9, zIndex: 1)
      ])
    } else {
      _stickers = State(initialValue: [])
    }
  }

  #if DEBUG
    // Populate the first canvas frame even when asynchronous tasks are paused.
    static let previewArtwork: Artwork? = {
      guard let icon = TextArtwork("🪩", label: "Disco").render(), let foil = UIImage(named: "Foil")?.cgImage
      else { return nil }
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
      (TextArtwork("🪩", label: "Disco"), CGSize(width: -0.45, height: -0.46), -8),
      (TextArtwork("🦋", label: "Butterfly"), CGSize(width: 0.46, height: -0.02), 7),
      (TextArtwork("⚡️", label: "Bolt"), CGSize(width: -0.32, height: 0.48), -5),
    ]
    work = Task {
      var loaded: [StickerItem] = []
      for (index, (source, origin, rotation)) in starters.enumerated() {
        guard !Task.isCancelled else { return }
        if let art = await source.prepare(foil: foil) {
          let placement = Placement(origin: origin, position: origin)
          loaded.append(
            StickerItem(
              label: source.label, art: art, placement: placement, rotation: rotation,
              zIndex: Double(index + 1)))
        }
      }
      guard !Task.isCancelled else { return }
      topZIndex = Double(loaded.count)
      residues = []
      stickers = loaded
    }
  }

  private func recordResidue(_ mark: ResidueMark) {
    residues.append(mark)
    if residues.count > 12 {
      residues.removeFirst(residues.count - 12)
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
      topZIndex += 1
      let item = StickerItem(
        label: source.label,
        art: art,
        placement: Placement(origin: offset, position: offset),
        rotation: rotation,
        zIndex: topZIndex)
      withAnimation(reduced ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
        stickers.append(item)
      }
    }
  }

  private func bringToFront(_ id: UUID) {
    guard let index = stickers.firstIndex(where: { $0.id == id }) else { return }
    guard stickers[index].zIndex < topZIndex else { return }
    topZIndex += 1
    stickers[index].zIndex = topZIndex
  }

  var body: some View {
    let active = phase == .active && !reduced && finish.motion
    NavigationStack {
      GeometryReader { geo in
        let side = min(230, max(165, min(geo.size.width, geo.size.height) * 0.46))
        ZStack {
          Color(white: 0.96).ignoresSafeArea()

          if stickers.isEmpty {
            ProgressView()
          } else {
            let boardTilt = simd_clamp(
              motion.tilt * finish.sensitivity + manual, SIMD2(repeating: -1), SIMD2(repeating: 1))
            ZStack {
              ForEach(residues) { mark in
                let room = Sticker<Motion>.travel(
                  art: mark.art, border: mark.border, rotation: mark.rotation, size: geo.size,
                  side: side)
                let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let pos = CGPoint(
                  x: centre.x + mark.origin.width * room.width,
                  y: centre.y + mark.origin.height * room.height)
                ResidueSurface(
                  side: side,
                  atlas: Image(decorative: mark.art.atlas, scale: 1),
                  border: mark.border,
                  direction: mark.direction,
                  seed: mark.seed,
                  tilt: boardTilt
                )
                .rotationEffect(.degrees(mark.rotation))
                .position(pos)
                .allowsHitTesting(false)
              }

              ForEach($stickers) { $item in
                Sticker(
                  art: item.art, finish: finish, motion: motion, manual: manual,
                  peelMode: mode == .peel, boardSize: geo.size, side: side,
                  rotation: item.rotation, coordinateSpace: .named("board"),
                  onFocus: { bringToFront(item.id) },
                  onLeaveResidue: { recordResidue($0) },
                  placement: $item.placement
                )
                .zIndex(item.zIndex)
                .accessibilityLabel(item.label + " sticker")
              }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .coordinateSpace(name: "board")
          }

          if let detachedIndex = stickers.lastIndex(where: { $0.placement.detached }),
            sheetDetent == Self.peekingDetent
          {
            Button("Stick here") {
              let item = stickers[detachedIndex]
              let oldOrigin = item.placement.origin
              let oldDirection = item.placement.direction
              withAnimation(reduced ? nil : .easeInOut(duration: 0.25)) {
                stickers[detachedIndex].placement.release(moving: true)
              }
              recordResidue(
                ResidueMark(
                  art: item.art, origin: oldOrigin, rotation: item.rotation,
                  direction: oldDirection, border: finish.border,
                  seed: Double.random(in: 1...99)))
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 96)
          }
        }
      }
      .navigationTitle("StickerLab")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            Button("Text or emoji", systemImage: "textformat") { entering = true }
            Button("Image or SVG", systemImage: "folder") { importing = true }
          } label: {
            Image(systemName: "plus")
          }
          .buttonStyle(.glassProminent)
          .tint(.blue)
          .accessibilityLabel("Add sticker")
        }
      }
    }
    .preferredColorScheme(.light)
    .onAppear { if stickers.isEmpty { loadDefaults() } }
    .onChange(of: active, initial: true) { _, on in motion.start(on) }
    .onDisappear { motion.start(false) }
    .sheet(isPresented: .constant(true)) {
      controlsSheet
        .presentationDetents([Self.peekingDetent, .medium], selection: $sheetDetent)
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled()
    }
  }

  private var controlsSheet: some View {
    GeometryReader { sheetGeo in
      let reveal = min(1, max(0, (sheetGeo.size.height - 110) / 50))
      VStack(spacing: 14) {
        HStack(spacing: 10) {
          Picker("Mode", selection: $mode) {
            ForEach(PreviewMode.allCases) { mode in
              Text(mode.rawValue).tag(mode)
            }
          }
          .pickerStyle(.segmented)

          Menu {
            Button("Reset controls", systemImage: "arrow.counterclockwise") {
              finish = Finish()
              manual = .zero
            }
            Button("Reset stickers", systemImage: "sparkles.rectangle.stack") {
              loadDefaults()
            }
            Divider()
            ForEach(Snapshot.defaultFormats, id: \.title) { format in
              Button("Copy " + format.title) {
                export = Snapshot(finish: finish, previewOnlyRollPitch: [manual.x, manual.y]).export(
                  using: format)
                UIPasteboard.general.string = export
              }
            }
          } label: {
            Image(systemName: "ellipsis.circle")
              .font(.title3)
              .frame(width: 36, height: 36)
          }
          .accessibilityLabel("Reset or export")
        }
        .padding(.top, 24)

        if sheetGeo.size.height > 110 {
          Controls(
            f: $finish,
            manual: $manual,
            tab: $tab,
            available: motion.available && !reduced
          )
          .opacity(reveal)
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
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
    .sheet(isPresented: Binding(get: { !export.isEmpty }, set: { if !$0 { export = "" } })) {
      ScrollView { Text(export).font(.caption.monospaced()).textSelection(.enabled).padding() }
        .presentationDragIndicator(.visible)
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
