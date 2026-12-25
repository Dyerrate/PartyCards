import Foundation

/// Where the game reads the time from. Only differences between readings matter.
public protocol GameClock {
    var now: TimeInterval { get }
}

public struct SystemClock: GameClock {
    public init() {}
    public var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

/// Keeps counting while the phone sleeps, so a phone can tell how long it was away.
public struct AlwaysOnClock: GameClock {
    private let start = ContinuousClock.now
    public init() {}
    public var now: TimeInterval { (ContinuousClock.now - start) / .seconds(1) }
}

/// A clock that only moves when told to.
public final class ManualClock: GameClock {
    public private(set) var now: TimeInterval
    public init(now: TimeInterval = 0) { self.now = now }
    public func advance(by seconds: TimeInterval) { now += seconds }
}

/// A repeatable random source (SplitMix64): the same seed gives the same game.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Lets the engine hold any random source.
public struct RandomSource: RandomNumberGenerator {
    private var base: any RandomNumberGenerator
    public init(_ base: any RandomNumberGenerator) { self.base = base }
    public mutating func next() -> UInt64 { base.next() }
}

public struct Countdown: Codable, Equatable, Sendable {
    public let remaining: TimeInterval
    public let total: TimeInterval

    public init(remaining: TimeInterval, total: TimeInterval) {
        self.remaining = remaining
        self.total = total
    }
}
