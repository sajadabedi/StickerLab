import SwiftUI

protocol SnapshotExportFormat: Sendable {
  var title: String { get }
  func format(_ snapshot: Snapshot) -> String
}

extension SnapshotExportFormat {
  func encodeJSON(_ snapshot: Snapshot) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(snapshot) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
}

struct JSONSnapshotFormat: SnapshotExportFormat {
  let title = "JSON"

  func format(_ snapshot: Snapshot) -> String {
    encodeJSON(snapshot)
  }
}

struct SwiftDefaultsSnapshotFormat: SnapshotExportFormat {
  let title = "Swift defaults"

  func format(_ snapshot: Snapshot) -> String {
    let json = encodeJSON(snapshot)
    guard !json.isEmpty else { return "" }
    return
      "import Foundation\nlet stickerDefaults: Finish = try JSONDecoder().decode(Snapshot.self, from: Data(#\"\"\"\n"
      + json + "\n\"\"\"#.utf8)).finish"
  }
}

struct Snapshot: Codable, Sendable {
  var version = 1
  var component = "Sticker"
  var platform = "iOS"
  let finish: Finish
  let previewOnlyRollPitch: [Double]

  static let defaultFormats: [any SnapshotExportFormat] = [
    SwiftDefaultsSnapshotFormat(),
    JSONSnapshotFormat(),
  ]

  func export(using format: some SnapshotExportFormat) -> String {
    format.format(self)
  }
}

enum ControlTab: String, CaseIterable, Identifiable, Hashable, Sendable {
  case foil = "Foil"
  case cut = "Cut"
  case motion = "Motion"

  var id: Self { self }
}

struct Controls: View {
  @Binding var f: Finish
  @Binding var manual: SIMD2<Double>
  @Binding var tab: ControlTab
  let available: Bool
  var onResetBoard: (() -> Void)? = nil
  var exportFormats: [any SnapshotExportFormat] = Snapshot.defaultFormats
  @State private var export = ""
  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 8) {
        Picker("Controls", selection: $tab) {
          ForEach(ControlTab.allCases) { tab in
            Text(tab.rawValue).tag(tab)
          }
        }.pickerStyle(.segmented)
        Menu {
          Button("Reset controls", systemImage: "arrow.counterclockwise") {
            f = Finish()
            manual = .zero
          }
          if let onResetBoard {
            Button("Reset stickers", systemImage: "sparkles.rectangle.stack") {
              onResetBoard()
            }
          }
          Divider()
          ForEach(exportFormats, id: \.title) { format in
            Button("Copy " + format.title) {
              export = Snapshot(finish: f, previewOnlyRollPitch: [manual.x, manual.y]).export(
                using: format)
              UIPasteboard.general.string = export
            }
          }
        } label: {
          Image(systemName: "ellipsis.circle").font(.title3).frame(width: 34, height: 34)
        }
        .accessibilityLabel("Reset or export")
      }
      ScrollView {
        VStack(spacing: 10) {
          switch tab {
          case .foil:
            slider("Hologram", $f.holo)
            slider("White sparkle", $f.sparkle)
            slider("Reflection", $f.gloss)
            slider("Grain", $f.grain)
            slider("Gradient angle", $f.angle, 0...360, "°")
          case .cut:
            slider("White border", $f.border, 5...105, " px")
            slider("Shadow", $f.shadow)
          case .motion:
            Toggle("Device tilt", isOn: $f.motion).disabled(!available)
            if !available {
              Text("Use the sliders to simulate tilt.").font(.footnote).foregroundStyle(.secondary)
            }
            slider("Roll", $manual.x, -1...1)
            slider("Pitch", $manual.y, -1...1)
            slider("Sensitivity", $f.sensitivity, 0...3, "×")
          }
        }.padding(.horizontal, 2)
      }.id(tab).clipped()
    }
    .sheet(isPresented: Binding(get: { !export.isEmpty }, set: { if !$0 { export = "" } })) {
      ScrollView { Text(export).font(.caption.monospaced()).textSelection(.enabled).padding() }
        .presentationDragIndicator(.visible)
    }
  }
  func slider(
    _ title: String, _ value: Binding<Double>, _ bounds: ClosedRange<Double> = 0...1,
    _ unit: String = "%"
  ) -> some View {
    VStack(spacing: 1) {
      HStack {
        Text(title)
        Spacer()
        Text(
          (value.wrappedValue * (unit == "%" ? 100 : 1)).formatted(
            .number.precision(.fractionLength(unit == "×" ? 2 : 0))) + unit
        ).monospacedDigit().foregroundStyle(.secondary)
      }
      .font(.subheadline.weight(.medium))
      Slider(value: value, in: bounds).accessibilityLabel(title)
    }
  }
}
