import Testing
import UIKit

@testable import StickerLab

@MainActor private final class MockMotionSensor: MotionSensor {
  var isAvailable = true
  var updateInterval: TimeInterval = 0
  private var continuation: AsyncStream<MotionSample>.Continuation?

  func samples() -> AsyncStream<MotionSample> {
    AsyncStream { continuation in
      self.continuation = continuation
    }
  }

  func send(_ sample: MotionSample) {
    continuation?.yield(sample)
  }

  func stop() {
    continuation?.finish()
    continuation = nil
  }
}

@Test func reset() {
  var filter = TiltFilter()
  _ = filter.update(.zero, time: 0, speed: 0)
  _ = filter.update([0.3, 0.2], time: 1, speed: 1)
  #expect(filter.update([0.3, 0.2], time: 2.99, speed: 0) != .zero)
  #expect(filter.update([0.3, 0.2], time: 3, speed: 0) == .zero)
  #expect(filter.update([0.4, 0.2], time: 4, speed: 1).x > 0)
}

@Test @MainActor func motionTracksSensorAndThrottlesAtRest() async throws {
  let sensor = MockMotionSensor()
  let motion = Motion(sensor: sensor)
  #expect(motion.available)

  motion.start(true)
  let activeInterval = sensor.updateInterval
  #expect(activeInterval > 0)

  sensor.send(MotionSample(attitude: .zero, timestamp: 0, speed: 0))
  sensor.send(MotionSample(attitude: [0.3, 0.2], timestamp: 1, speed: 1))
  for _ in 0..<20 where motion.tilt == .zero {
    try await Task.sleep(for: .milliseconds(5))
  }
  #expect(motion.tilt != .zero)

  sensor.send(MotionSample(attitude: [0.3, 0.2], timestamp: 3.1, speed: 0))
  for _ in 0..<20 where sensor.updateInterval != 0.125 {
    try await Task.sleep(for: .milliseconds(5))
  }
  #expect(sensor.updateInterval == 0.125)
  #expect(motion.tilt == .zero)

  motion.start(false)
}

@Test @MainActor func samples() async throws {
  for name in Bench.genres { #expect(GenreArtwork(name: name).render() != nil) }
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample.svg")
  try
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'><circle cx='50' cy='50' r='45'/></svg>"
    .write(to: url, atomically: true, encoding: .utf8)
  let source = Artwork.fileSource(for: url)
  #expect(source is SVGArtwork)
  #expect(source.label == "sample")
  let cg = try #require(await source.makeImage())
  var bytes = [UInt8](repeating: 0, count: 10000)
  bytes.withUnsafeMutableBytes { p in
    let ctx = CGContext(
      data: p.baseAddress, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 100,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
    ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: 100, height: 100))
  }
  #expect(bytes[0] == 0)
  #expect(bytes[5050] == 255)
}

@Test func fileSourceRouting() {
  let png = Artwork.fileSource(for: URL(fileURLWithPath: "/tmp/HeroSticker.png"))
  #expect(png is ImageFileArtwork)
  #expect(png.label == "HeroSticker")

  let svg = Artwork.fileSource(for: URL(fileURLWithPath: "/tmp/Badge.SVG"))
  #expect(svg is SVGArtwork)
  #expect(svg.label == "Badge")
}

@Test func exports() throws {
  var finish = Finish()
  finish.gloss = 0.23
  finish.motion = false
  let settings = Snapshot(finish: finish, previewOnlyRollPitch: [0.1, -0.2])
  let json = settings.export(using: JSONSnapshotFormat())
  #expect(try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)).finish == finish)
  #expect(settings.export(using: SwiftDefaultsSnapshotFormat()).contains(json))
}

@Test @MainActor func artwork() async throws {
  let foil = try #require(UIImage(named: "Foil")?.cgImage)
  for text in ["🪩", "Sci-Fi"] {
    #expect(await TextArtwork(text).prepare(foil: foil) != nil)
  }
}

@Test func allCornersPeelAndReattach() {
  for corner in Corner.allCases {
    var state = Placement()
    let direction = corner.direction
    state.selectCorner(at: CGPoint(x: direction.x, y: direction.y), centre: .zero)
    #expect(state.corner == corner)
    let room = CGSize(width: 30, height: 70)
    let pull = CGSize(width: -30 * direction.x, height: -30 * direction.y)
    let partial = state.dragged(by: pull, side: 100, travel: room)
    #expect(partial.progress > 0 && partial.progress < 1)
    #expect(
      partial.dragged(
        by: CGSize(width: 30 * direction.x, height: 30 * direction.y), side: 100, travel: room
      ).progress == 0)
    let lifted = partial.dragged(by: pull, side: 100, travel: room)
    #expect(lifted.detached)
    var moved = lifted.dragged(
      by: CGSize(width: 22 * direction.x, height: 50 * direction.y), side: 100, travel: room)
    #expect(moved.position != lifted.position)
    #expect(moved.origin == .zero)
    moved.attach()
    #expect(moved.origin == moved.position)
    #expect(moved.progress == 0)
    #expect(moved.origin != .zero)
  }
}

@Test @MainActor func outlineFollowsCut() throws {
  let art = try #require(Bench.emojiArtwork)
  let small = art.outline(border: 10).boundingRect
  let large = art.outline(border: 50).boundingRect
  #expect(!small.isEmpty)
  #expect(large.contains(small))
  #expect(abs(large.width - small.width - 80) < 6)
}

@Test func peelRevealsOnlyStartingEdgeAndSpringsHome() {
  let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
  for corner in Corner.allCases {
    let home = CGSize(width: 0.2, height: -0.3)
    var state = Placement(progress: 0.35, corner: corner, origin: home, position: .zero)
    let d = state.direction
    let start = CGPoint(x: 50 + 30 * d.x, y: 50 + 30 * d.y)
    let opposite = CGPoint(x: 50 - 30 * d.x, y: 50 - 30 * d.y)
    var mask = PeelReveal(direction: d, extent: 0.7, progress: state.progress)
    #expect(mask.path(in: rect).contains(start))
    #expect(!mask.path(in: rect).contains(opposite))
    mask.progress = 0.95
    #expect(!mask.path(in: rect).contains(opposite))
    state.release(moving: false)
    #expect(state.position == home)
    #expect(state.progress == 0)
    mask.progress = state.progress
    #expect(mask.path(in: rect).isEmpty)
    state.progress = 1
    state.position = .zero
    state.release(moving: false)
    #expect(state.detached)
    state.release(moving: true)
    #expect(state.origin == .zero)
    #expect(!state.detached)
  }
}
