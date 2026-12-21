import SwiftUI
import simd

struct Finish: Codable, Hashable, Sendable {
  var holo = 0.37
  var sparkle = 0.68
  var gloss = 0.42
  var grain = 0.055
  var angle = 32.0
  var border = 44.0
  var shadow = 0.12
  var sensitivity = 1.35
  var motion = true
}

enum Corner: Int, CaseIterable, Hashable, Sendable {
  case bottomRight = 0
  case bottomLeft = 1
  case topRight = 2
  case topLeft = 3

  var direction: SIMD2<Double> {
    SIMD2(rawValue & 1 == 0 ? 1 : -1, rawValue & 2 == 0 ? 1 : -1)
  }

  init(nearest point: CGPoint, to centre: CGPoint) {
    let raw = (point.x < centre.x ? 1 : 0) + (point.y < centre.y ? 2 : 0)
    self = Corner(rawValue: raw) ?? .bottomRight
  }
}

struct Placement: Equatable, Sendable {
  var progress = 0.0
  var corner: Corner = .bottomRight
  var origin = CGSize.zero
  var position = CGSize.zero
  var detached: Bool { progress >= 1 }
  var direction: SIMD2<Double> { corner.direction }

  mutating func selectCorner(at point: CGPoint, centre: CGPoint) {
    guard progress == 0 else { return }
    corner = Corner(nearest: point, to: centre)
  }

  // Positions are fractions of the available travel, independent of orientation.
  func dragged(by delta: CGSize, side: CGFloat, travel: CGSize) -> Placement {
    guard side > 0 else { return self }
    var result = self
    if !detached {
      let distance = -(direction.x * delta.width + direction.y * delta.height)
      result.progress = min(1, max(0, progress + distance / (side * 0.96)))
    }
    func offset(_ value: Double, _ change: Double, _ room: Double) -> Double {
      guard room > 0 else { return 0 }
      return min(1, max(-1, value + change / room))
    }
    if detached {
      result.position = CGSize(
        width: offset(position.width, delta.width, travel.width),
        height: offset(position.height, delta.height, travel.height))
    } else {
      // Keep the adhered section anchored until the curl starts to open.
      let lift = smoothstep(max(0, (result.progress - 0.4) / 0.6)) * side * 0.42
      result.position = CGSize(
        width: offset(origin.width, -direction.x * lift, travel.width),
        height: offset(origin.height, -direction.y * lift, travel.height))
    }
    return result
  }

  private func smoothstep(_ p: Double) -> Double {
    p * p * (3 - 2 * p)
  }

  mutating func attach() {
    origin = position
    progress = 0
  }

  mutating func release(moving: Bool) {
    if detached {
      if moving { attach() }
      return
    }
    position = origin
    progress = 0
  }
}

// The visible edge sweeps inward from the touched corner in sticker coordinates.
struct PeelReveal: Shape {
  let direction: SIMD2<Double>
  let extent: Double
  var progress: Double

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    if progress >= 1 { return Path(rect) }
    guard progress > 0 else { return Path() }
    let reach = 1 - extent * max(0, 1 - 2 * progress)
    let corner = CGPoint(
      x: direction.x > 0 ? rect.maxX : rect.minX,
      y: direction.y > 0 ? rect.maxY : rect.minY)
    var mask = Path()
    mask.move(to: corner)
    mask.addLine(to: CGPoint(x: corner.x - direction.x * rect.width * reach, y: corner.y))
    mask.addLine(to: CGPoint(x: corner.x, y: corner.y - direction.y * rect.height * reach))
    mask.closeSubpath()
    return mask
  }
}

struct Sticker<Tilt: TiltProviding>: View {
  let art: Artwork
  let finish: Finish
  let motion: Tilt
  let manual: SIMD2<Double>
  let peelMode: Bool
  let boardSize: CGSize
  let side: CGFloat
  var rotation: Double = -9
  var coordinateSpace: CoordinateSpace = .named("board")
  var onFocus: () -> Void = {}
  @Binding var placement: Placement
  @State private var drag = SIMD2<Double>.zero
  @State private var start: Placement?
  @State private var outline: Path?
  @State private var releasePoint: CGPoint?
  @State private var moving = false
  @Environment(\.accessibilityReduceMotion) var reduced

  var body: some View {
    let t = simd_clamp(
      motion.tilt * finish.sensitivity + drag + manual, SIMD2(repeating: -1), SIMD2(repeating: 1))
    let room = travel(boardSize, side)
    let centre = CGPoint(x: boardSize.width / 2, y: boardSize.height / 2)
    let home = point(placement.origin, centre, room)
    let current = point(placement.position, centre, room)
    ZStack {
      if peelMode || placement.progress > 0 {
        (outline ?? art.defaultOutline).applying(
          CGAffineTransform(scaleX: side / 1024, y: side / 1024)
        )
        .stroke(
          Color.black.opacity(0.22),
          style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [0.01, 7])
        )
        .frame(width: side, height: side)
        .clipShape(
          PeelReveal(
            direction: placement.direction,
            extent: art.projection(for: placement.corner) + (finish.border + 3) * sqrt(2) / 1024,
            progress: placement.progress)
        )
        .rotationEffect(.degrees(rotation))
        .position(home)
        .allowsHitTesting(false)
      }
      Surface(
        side: side, atlas: Image(decorative: art.atlas, scale: 1), finish: finish,
        extent: art.projection(for: placement.corner), direction: placement.direction,
        x: t.x, y: t.y, peel: placement.progress
      )
      .shadow(
        color: .black.opacity(finish.shadow), radius: side * (placement.detached ? 0.03 : 0.014),
        y: side * (placement.detached ? 0.025 : 0.01)
      )
      .rotationEffect(.degrees(rotation))
      .rotation3DEffect(.degrees(reduced ? 0 : -10 * t.y), axis: (1, 0, 0), perspective: 0.28)
      .rotation3DEffect(.degrees(reduced ? 0 : 10 * t.x), axis: (0, 1, 0), perspective: 0.28)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 1, coordinateSpace: coordinateSpace).onChanged { g in
          if start == nil && drag == .zero { onFocus() }
          if peelMode {
            if start == nil {
              placement.selectCorner(at: g.startLocation, centre: home)
              start = placement
            }
            if let start {
              var delta = g.translation
              if let releasePoint {
                delta = CGSize(
                  width: g.location.x - releasePoint.x, height: g.location.y - releasePoint.y)
                if hypot(delta.width, delta.height) > 12 { moving = true }
              } else if start.detached {
                moving = true
              }
              placement = start.dragged(by: delta, side: side, travel: room)
              if !start.detached && placement.detached {
                self.start = placement
                releasePoint = g.location
              }
            }
          } else if side > 0 {
            drag =
              SIMD2(Double(g.translation.width / side), Double(g.translation.height / side)) * 2
          }
        }.onEnded { _ in
          if start != nil {
            let spring = Animation.spring(duration: 0.46, bounce: 0.32)
            withAnimation(reduced || placement.detached ? nil : spring) {
              placement.release(moving: moving)
            }
          }
          moving = false
          releasePoint = nil
          start = nil
          withAnimation(reduced ? nil : .spring(duration: 0.48, bounce: 0.14)) { drag = .zero }
        })
      .position(current)
    }
    .frame(width: boardSize.width, height: boardSize.height)
    .task(id: finish.border) {
      let width = finish.border
      guard width != Finish().border else {
        outline = nil
        return
      }
      let art = art
      let result = await Task.detached { art.outline(border: width) }.value
      if !Task.isCancelled { outline = result }
    }
  }

  func point(_ unit: CGSize, _ centre: CGPoint, _ room: CGSize) -> CGPoint {
    CGPoint(x: centre.x + unit.width * room.width, y: centre.y + unit.height * room.height)
  }

  func travel(_ size: CGSize, _ side: CGFloat) -> CGSize {
    let rect = art.bounds.offsetBy(dx: -512, dy: -512).applying(
      CGAffineTransform(rotationAngle: rotation * .pi / 180))
    let pad = finish.border + 6
    let w = max(abs(rect.minX), abs(rect.maxX)) + pad
    let h = max(abs(rect.minY), abs(rect.maxY)) + pad
    return CGSize(
      width: max(0, size.width / 2 - side * w / 1024),
      height: max(0, size.height / 2 - side * h / 1024))
  }
}

private struct Surface: View, Animatable {
  let side: CGFloat
  let atlas: Image
  let finish: Finish
  let extent: Double
  let direction: SIMD2<Double>
  var x: Double
  var y: Double
  var peel: Double
  nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
    get { .init(.init(x, y), peel) }
    set {
      x = newValue.first.first
      y = newValue.first.second
      peel = newValue.second
    }
  }
  var body: some View {
    // The flap folds over, then opens face-up as the adhesive releases.
    // The texture always occupies the same number of screen points.
    let bend = max(0, 1 - abs(2 * abs(peel) - 1))
    let line = (extent + (finish.border + 3) * sqrt(2) / 1024) * (1 - bend)
    Rectangle()
      .colorEffect(
        ShaderLibrary.laminate(
          .float(side), .image(atlas), .float2(x, y),
          .float4(finish.holo, finish.sparkle, finish.gloss, finish.grain),
          .float4(finish.border, bend, finish.angle * .pi / 180, line),
          .float4(direction.x, direction.y, 0, finish.shadow))
      )
      .frame(width: side, height: side)
  }
}

#if DEBUG
  #Preview("Sticker") {
    Bench(initialArtwork: Bench.previewArtwork)
  }
#endif
