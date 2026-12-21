import CoreMotion
import SwiftUI
import simd

struct MotionSample: Sendable, Equatable {
  let attitude: SIMD2<Double>
  let timestamp: Double
  let speed: Double
}

@MainActor protocol MotionSensor: AnyObject {
  var isAvailable: Bool { get }
  var updateInterval: TimeInterval { get set }
  func samples() -> AsyncStream<MotionSample>
  func stop()
}

@MainActor protocol TiltProviding: AnyObject {
  var tilt: SIMD2<Double> { get }
  var available: Bool { get }
}

@MainActor final class CoreMotionSensor: MotionSensor {
  private let manager = CMMotionManager()
  private var continuation: AsyncStream<MotionSample>.Continuation?
  private var activeID: UUID?

  var isAvailable: Bool { manager.isDeviceMotionAvailable }

  var updateInterval: TimeInterval {
    get { manager.deviceMotionUpdateInterval }
    set { manager.deviceMotionUpdateInterval = newValue }
  }

  func samples() -> AsyncStream<MotionSample> {
    stop()
    let id = UUID()
    activeID = id
    return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      self.continuation = continuation
      continuation.onTermination = { [weak self] _ in
        Task { @MainActor in
          guard let self, self.activeID == id else { return }
          self.stop()
        }
      }
      manager.startDeviceMotionUpdates(to: .main) { motion, _ in
        guard let motion else { return }
        let r = motion.rotationRate
        let sample = MotionSample(
          attitude: SIMD2(motion.attitude.roll, motion.attitude.pitch),
          timestamp: motion.timestamp,
          speed: max(abs(r.x), abs(r.y), abs(r.z)))
        continuation.yield(sample)
      }
    }
  }

  func stop() {
    activeID = nil
    manager.stopDeviceMotionUpdates()
    continuation?.finish()
    continuation = nil
  }
}

struct TiltFilter: Equatable, Sendable {
  var origin: SIMD2<Double>?
  var previous: SIMD2<Double>?
  var value = SIMD2<Double>.zero
  var lastMove = 0.0
  var resting = false

  mutating func update(_ sample: SIMD2<Double>, time: Double, speed: Double) -> SIMD2<Double> {
    let delta = sample - (previous ?? sample)
    previous = sample
    if origin == nil || speed > 0.065 || simd_length(delta) > 0.006 {
      lastMove = time
      origin = origin ?? sample
      resting = false
    }
    if time - lastMove >= 2 {
      origin = sample
      resting = true
      value = .zero
    } else {
      let offset = sample - (origin ?? sample)
      let target = SIMD2(atan2(sin(offset.x), cos(offset.x)), offset.y)
      value += (target - value) * 0.23
    }
    return value
  }
}

@MainActor @Observable final class Motion: TiltProviding {
  private let sensor: any MotionSensor
  private var filter = TiltFilter()
  private var updates: Task<Void, Never>?
  var tilt = SIMD2<Double>.zero
  var available: Bool { sensor.isAvailable }

  init(sensor: any MotionSensor = CoreMotionSensor()) {
    self.sensor = sensor
  }

  func start(_ enabled: Bool) {
    updates?.cancel()
    updates = nil
    sensor.stop()
    filter = TiltFilter()
    tilt = .zero
    guard enabled, available else { return }
    let rate = ProcessInfo.processInfo.isLowPowerModeEnabled ? 20.0 : 50.0
    let activeInterval = 1 / rate
    sensor.updateInterval = activeInterval
    let stream = sensor.samples()
    updates = Task { [weak self] in
      for await sample in stream {
        guard let self, !Task.isCancelled else { break }
        self.process(sample, activeInterval: activeInterval)
      }
    }
  }

  private func process(_ sample: MotionSample, activeInterval: TimeInterval) {
    let wasResting = filter.resting
    let next = filter.update(sample.attitude, time: sample.timestamp, speed: sample.speed)
    if filter.resting != wasResting {
      sensor.updateInterval = filter.resting ? 0.125 : activeInterval
    }
    if filter.resting {
      if tilt != .zero { withAnimation(.easeOut(duration: 0.32)) { tilt = .zero } }
    } else if simd_length(next - tilt) > 0.002 {
      tilt = next
    }
  }
}
