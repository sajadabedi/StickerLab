import SwiftUI
import UniformTypeIdentifiers

@main struct Lab: App {
  var body: some Scene { WindowGroup { Bench() } }
}

enum PreviewMode: String, CaseIterable, Identifiable, Hashable, Sendable {
  case tilt = "Tilt"
  case peel = "Peel"

  var id: Self { self }
}

struct Bench: View {
  static let genres = [
    "Sci-Fi", "Fantasy", "Action", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Horror",
    "Mystery", "Romance", "Thriller",
  ]
  @State private var name = "Sci-Fi"
  @State private var art: Artwork?

  init(initialArtwork: Artwork? = nil, label: String = "Sci-Fi", lift: Double = 0) {
    _name = State(initialValue: label)
    _mode = State(initialValue: lift > 0 ? .peel : .tilt)
    _placement = State(
      initialValue: Placement(progress: lift, position: CGSize(width: lift == 1 ? -1 : 0, height: lift == 1 ? -1 : 0)))
    _art = State(initialValue: initialArtwork)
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
  @State private var mode: PreviewMode
  @State private var placement: Placement
  @State private var tab: ControlTab = .foil
  @State private var finish = Finish()
  @State private var manual = SIMD2<Double>.zero
  @State private var motion = Motion()
  @State private var importing = false
  @State private var entering = false
  @State private var title = "🪩"
  @State private var failed = false
  @State private var work: Task<Void, Never>?
  @Environment(\.scenePhase) var phase
  @Environment(\.accessibilityReduceMotion) var reduced

  func load(_ source: some ArtworkSource) {
    work?.cancel()
    guard let foil = UIImage(named: "Foil")?.cgImage else {
      failed = true
      return
    }
    work = Task {
      let result = await source.prepare(foil: foil)
      guard !Task.isCancelled else { return }
      guard let result else {
        failed = true
        return
      }
      placement = Placement()
      name = source.label
      art = result
    }
  }

  var body: some View {
    let active = phase == .active && !reduced && finish.motion
    GeometryReader { geo in
      let wide = geo.size.width >= 900 || geo.size.width > 700 && geo.size.width > geo.size.height
      let panelHeight = min(320, geo.size.height * 0.41)
      let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
      layout {
        if wide { panel.frame(width: 350) }
        VStack(spacing: 8) {
          HStack {
            Menu {
              Button("🦋 Butterfly") { load(TextArtwork("🦋", label: "Butterfly")) }
              Divider()
              ForEach(Self.genres, id: \.self) { genre in
                Button {
                  load(GenreArtwork(name: genre))
                } label: {
                  Label(genre, image: "Genres/" + genre)
                }
              }
            } label: {
              HStack {
                Text(name).font(.title2.bold()).lineLimit(1)
                Image(systemName: "chevron.down.circle.fill")
              }
            }
            Spacer()
            Menu {
              Button("Text or emoji", systemImage: "textformat") { entering = true }
              Button("Image or SVG", systemImage: "folder") { importing = true }
            } label: {
              Image(systemName: "plus").frame(width: 28, height: 32)
            }
            .buttonStyle(.glass).accessibilityLabel("Add artwork")
          }.padding(.horizontal, 20)
          if let art {
            Sticker(
              art: art, finish: finish, motion: motion, manual: manual,
              peelMode: mode == .peel, extraHeight: !wide && mode == .peel ? panelHeight : 0,
              placement: $placement
            )
            .id(art.id)
            .accessibilityLabel(name + " sticker")
          } else {
            Spacer()
            ProgressView()
            Spacer()
          }
          HStack {
            Text(hint).foregroundStyle(.secondary)
            if placement.progress > 0 {
              Button(placement.detached ? "Stick here" : "Reattach") {
                withAnimation(reduced ? nil : .easeInOut(duration: 0.25)) {
                  placement.release(moving: true)
                }
              }
            }
          }.font(.footnote).padding(.horizontal).frame(minHeight: 32)
          Picker("Preview", selection: $mode) {
            ForEach(PreviewMode.allCases) { mode in
              Text(mode.rawValue).tag(mode)
            }
          }.pickerStyle(.segmented).padding(.horizontal, 22).padding(.bottom, 10)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        if !wide && mode == .tilt { panel.frame(height: panelHeight) }
      }
    }
    .background(
      RadialGradient(
        colors: [Color.white, Color(red: 0.85, green: 0.86, blue: 0.93)], center: .center,
        startRadius: 0, endRadius: 480
      ).ignoresSafeArea()
    )
    .preferredColorScheme(.light).tint(.indigo)
    .onAppear { if art == nil { load(GenreArtwork(name: name)) } }
    .onChange(of: active, initial: true) { _, on in motion.start(on) }
    .onDisappear { motion.start(false) }
    .alert("Text or emoji", isPresented: $entering) {
      TextField("Sticker", text: $title)
      Button("Cancel", role: .cancel) {}
      Button("Use") { load(TextArtwork(title)) }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .svg]) { result in
      guard case .success(let url) = result else { return }
      load(Artwork.fileSource(for: url))
    }
    .alert("Couldn’t read the artwork", isPresented: $failed) {
      Button("OK") {}
    } message: {
      Text("Choose an image with visible content or try a simpler SVG.")
    }
  }
  var hint: String {
    if mode == .tilt { return "Drag to move the light" }
    if placement.detached { return "Drag and release to stick it down" }
    if placement.progress > 0 { return "Release to spring back" }
    return "Drag any corner towards the opposite corner"
  }

  var panel: some View {
    Controls(f: $finish, manual: $manual, tab: $tab, available: motion.available && !reduced)
  }
}

#if DEBUG
  #Preview("Sticker playground") {
    Bench(initialArtwork: Bench.previewArtwork)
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
