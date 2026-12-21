import ImageIO
import SwiftUI

protocol ArtworkSource: Sendable {
  var label: String { get }
  func makeImage() async -> CGImage?
}

extension ArtworkSource {
  func prepare(foil: CGImage) async -> Artwork? {
    guard let image = await makeImage() else { return nil }
    return await Task.detached(priority: .userInitiated) {
      Artwork.prepare(image, foil: foil)
    }.value
  }
}

protocol ViewArtworkSource: ArtworkSource {
  associatedtype Content: View
  @MainActor @ViewBuilder var content: Content { get }
}

extension ViewArtworkSource {
  @MainActor func render() -> CGImage? {
    let side = CGFloat(Artwork.size)
    let view = content
      .frame(width: 748, height: 748)
      .frame(width: side, height: side)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    return renderer.cgImage
  }

  func makeImage() async -> CGImage? {
    await render()
  }
}

protocol FileArtworkSource: ArtworkSource {
  var url: URL { get }
}

extension FileArtworkSource {
  var label: String { url.deletingPathExtension().lastPathComponent }

  func withSecurityScopedData<T>(_ body: (Data) async -> T?) async -> T? {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
    return await body(data)
  }
}

struct GenreArtwork: ViewArtworkSource {
  let name: String
  var label: String { name }

  @MainActor var content: some View {
    Image("Genres/" + name)
      .resizable()
      .scaledToFit()
      .foregroundStyle(
        LinearGradient(
          colors: [.cyan, .blue, .indigo],
          startPoint: .topLeading, endPoint: .bottomTrailing))
  }
}

struct TextArtwork: ViewArtworkSource {
  let text: String
  let label: String

  init(_ text: String, label: String? = nil) {
    self.text = text
    self.label = label ?? text
  }

  @MainActor var content: some View {
    Text(text)
      .font(.system(size: 520, weight: .black, design: .rounded))
      .foregroundStyle(.indigo.gradient)
      .lineLimit(1)
      .minimumScaleFactor(0.02)
  }
}

struct ImageFileArtwork: FileArtworkSource {
  let url: URL

  func makeImage() async -> CGImage? {
    let image: UIImage? = await Task.detached(priority: .userInitiated) {
      await withSecurityScopedData { data in
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: Artwork.size,
            ] as CFDictionary)
        {
          return UIImage(cgImage: cg)
        }
        return UIImage(data: data)
      }
    }.value
    guard let image else { return nil }
    return await Artwork.raster(image)
  }
}

struct Artwork: Sendable, Identifiable {
  let atlas: CGImage
  let projections: [Double]
  let bounds: CGRect
  let distances: [UInt8]
  let defaultOutline: Path
  static let size = 1024

  var id: ObjectIdentifier { ObjectIdentifier(atlas) }

  func projection(for corner: Corner) -> Double {
    projections[corner.rawValue]
  }

  static func fileSource(for url: URL) -> any FileArtworkSource {
    if url.pathExtension.lowercased() == "svg" {
      return SVGArtwork(url: url)
    }
    return ImageFileArtwork(url: url)
  }

  @MainActor static func raster(_ source: UIImage) -> CGImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let side = CGFloat(size)
    let ratio = side * 0.73 / max(1, source.size.width, source.size.height)
    let w = source.size.width * ratio
    let h = source.size.height * ratio
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image {
      _ in
      source.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
    }.cgImage
  }

  // Exact Euclidean distance via the lower envelope of squared-distance parabolas.
  // Compute once per source. The GPU can then change the cut width without re-rasterising.
  static func prepare(_ image: CGImage, foil: CGImage) -> Artwork? {
    let n = size
    var alpha = [UInt8](repeating: 0, count: n * n)
    let rect = CGRect(x: 0, y: 0, width: n, height: n)
    alpha.withUnsafeMutableBytes { buffer in
      let ctx = CGContext(
        data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
        bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
      ctx?.draw(image, in: rect)
    }
    // Project opaque pixels onto the fold axis so even a small emoji peels immediately.
    var maxima = [Int](repeating: -2 * n, count: 4)
    var left = n
    var top = n
    var right = 0
    var bottom = 0
    for i in alpha.indices where alpha[i] > 32 {
      let x = i % n
      let y = i / n
      left = min(left, x)
      right = max(right, x)
      top = min(top, y)
      bottom = max(bottom, y)
      maxima[0] = max(maxima[0], x + y + 1 - n)
      maxima[1] = max(maxima[1], y - x)
      maxima[2] = max(maxima[2], x - y)
      maxima[3] = max(maxima[3], n - x - y - 1)
    }
    guard left <= right else { return nil }
    let bounds = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    let projections = maxima.map { Double($0) / Double(n) }
    var grid = alpha.map { $0 > 32 ? Float(0) : 1e7 }
    var v = [Int](repeating: 0, count: n)
    var z = [Float](repeating: 0, count: n + 1)
    var row = [Float](repeating: 0, count: n)
    for step in [1, n] {
      for line in 0..<n {
        let base = step == 1 ? line * n : line
        for i in 0..<n { row[i] = grid[base + i * step] }
        var k = 0
        v[0] = 0
        z[0] = -.infinity
        z[1] = .infinity
        for i in 1..<n {
          var crossing: Float
          repeat {
            let j = v[k]
            crossing = (row[i] - row[j] + Float(i * i - j * j)) / Float(2 * (i - j))
            if crossing > z[k] { break }
            k -= 1
          } while true
          k += 1
          v[k] = i
          z[k] = crossing
          z[k + 1] = .infinity
        }
        k = 0
        for i in 0..<n {
          while z[k + 1] < Float(i) { k += 1 }
          let d = i - v[k]
          grid[base + i * step] = Float(d * d) + row[v[k]]
        }
      }
    }
    let bytes = grid.map { UInt8(max(0, 255 - 2 * $0.squareRoot())) }
    guard
      let ctx = CGContext(
        data: nil, width: n * 2, height: n * 2, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let provider = CGDataProvider(data: Data(bytes) as CFData),
      let field = CGImage(
        maskWidth: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n,
        provider: provider, decode: [1, 0], shouldInterpolate: true)
    else { return nil }
    ctx.draw(image, in: rect.offsetBy(dx: 0, dy: CGFloat(n)))
    ctx.draw(foil, in: rect)
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.draw(field, in: rect.offsetBy(dx: CGFloat(n), dy: CGFloat(n)))
    guard let atlas = ctx.makeImage() else { return nil }
    return Artwork(
      atlas: atlas, projections: projections, bounds: bounds, distances: bytes,
      defaultOutline: trace(bytes, border: Finish().border))
  }
}

// Trace the distance field once per cut width. Join neighbouring crossings
// before stroking so the spacing follows arc length around each contour.
extension Artwork {
  func outline(border: Double) -> Path {
    border == Finish().border ? defaultOutline : Self.trace(distances, border: border)
  }

  private static func trace(_ distances: [UInt8], border: Double) -> Path {
    let stride = 4
    let n = Self.size
    let threshold = 255 - border * 2 - 0.5
    var next = [Int: Int]()
    var points = [Int: CGPoint]()
    for y in Swift.stride(from: 0, to: n - stride, by: stride) {
      for x in Swift.stride(from: 0, to: n - stride, by: stride) {
        let a = y * n + x
        let b = a + stride
        let d = a + n * stride
        let c = d + stride
        let inside = Double(distances[a]) > threshold
        if (Double(distances[b]) > threshold) == inside
          && (Double(distances[c]) > threshold) == inside
          && (Double(distances[d]) > threshold) == inside
        {
          continue
        }
        let corners = [a, b, c, d, a]
        var entries = [Int]()
        var exits = [Int]()
        for k in 0..<4 {
          let i = corners[k]
          let j = corners[k + 1]
          let f = Double(distances[i])
          let g = Double(distances[j])
          guard (f > threshold) != (g > threshold) else { continue }
          let key = 2 * min(i, j) + (abs(i - j) == stride ? 0 : 1)
          let t = (threshold - f) / (g - f)
          points[key] = CGPoint(
            x: Double(i % n) + t * Double(j % n - i % n) + 0.5,
            y: Double(i / n) + t * Double(j / n - i / n) + 0.5)
          if f > threshold { entries.append(key) } else { exits.append(key) }
        }
        for (entry, exit) in zip(entries, exits) { next[entry] = exit }
      }
    }
    var path = Path()
    while let start = next.keys.first, let point = points[start] {
      var key = start
      path.move(to: point)
      while let end = next.removeValue(forKey: key), let p = points[end] {
        path.addLine(to: p)
        key = end
      }
      path.closeSubpath()
    }
    return path
  }
}
