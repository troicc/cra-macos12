import Foundation
import os

// Swift's Duration, ContinuousClock and os's OSAllocatedUnfairLock came with macOS 13. The macOS 12 build has its own
// under the same names, so upstream's code compiles as it is written (docs/macos12.md). Names in this package hide
// the standard library's; the app says which it means in Support/Monterey/MontereyNames.swift.

public struct Duration: Sendable, Hashable, Codable {
    /// Whole nanoseconds: finer than anything Cra times, and exact when added up.
    var nanoseconds: Int64

    init(nanoseconds: Int64) { self.nanoseconds = nanoseconds }

    private static func of(_ value: Double, _ unit: Double) -> Duration {
        let n = (value * unit).rounded()
        guard n.isFinite else { return Duration(nanoseconds: value < 0 ? .min : .max) }
        return Duration(nanoseconds: n >= 9.2e18 ? .max : n <= -9.2e18 ? .min : Int64(n))
    }

    public static func seconds(_ s: Double) -> Duration { of(s, 1e9) }
    public static func seconds<T: BinaryInteger>(_ s: T) -> Duration { of(Double(s), 1e9) }
    public static func milliseconds(_ ms: Double) -> Duration { of(ms, 1e6) }
    public static func milliseconds<T: BinaryInteger>(_ ms: T) -> Duration { of(Double(ms), 1e6) }
    public static func microseconds(_ us: Double) -> Duration { of(us, 1e3) }
    public static func microseconds<T: BinaryInteger>(_ us: T) -> Duration { of(Double(us), 1e3) }
    public static func nanoseconds<T: BinaryInteger>(_ ns: T) -> Duration { Duration(nanoseconds: Int64(clamping: ns)) }

    public var components: (seconds: Int64, attoseconds: Int64) {
        (nanoseconds / 1_000_000_000, (nanoseconds % 1_000_000_000) * 1_000_000_000)
    }

    /// In seconds, for the clocks that take a TimeInterval.
    public var timeInterval: TimeInterval { Double(nanoseconds) / 1e9 }

    public static func / (a: Duration, b: Double) -> Duration { .seconds(a.timeInterval / b) }
    public static func / <T: BinaryInteger>(a: Duration, b: T) -> Duration { Duration(nanoseconds: a.nanoseconds / Int64(b)) }
    public static func / (a: Duration, b: Duration) -> Double { Double(a.nanoseconds) / Double(b.nanoseconds) }
    public static func * (a: Duration, b: Double) -> Duration { .seconds(a.timeInterval * b) }
    public static func * <T: BinaryInteger>(a: Duration, b: T) -> Duration { Duration(nanoseconds: a.nanoseconds.multipliedReportingOverflow(by: Int64(b)).partialValue) }
}

extension Duration: Comparable, AdditiveArithmetic {
    public static let zero = Duration(nanoseconds: 0)
    public static func < (a: Duration, b: Duration) -> Bool { a.nanoseconds < b.nanoseconds }
    public static func + (a: Duration, b: Duration) -> Duration { Duration(nanoseconds: a.nanoseconds &+ b.nanoseconds) }
    public static func - (a: Duration, b: Duration) -> Duration { Duration(nanoseconds: a.nanoseconds &- b.nanoseconds) }
}

/// Runs on while the Mac sleeps, as Swift's does.
public struct ContinuousClock: Sendable {
    public struct Instant: Sendable, Hashable, Comparable {
        var nanoseconds: Int64

        public static var now: Instant { Instant(nanoseconds: Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))) }
        public func advanced(by d: Duration) -> Instant { Instant(nanoseconds: nanoseconds &+ d.nanoseconds) }
        public func duration(to other: Instant) -> Duration { Duration(nanoseconds: other.nanoseconds &- nanoseconds) }
        public static func < (a: Instant, b: Instant) -> Bool { a.nanoseconds < b.nanoseconds }
        public static func + (a: Instant, d: Duration) -> Instant { a.advanced(by: d) }
        public static func - (a: Instant, d: Duration) -> Instant { Instant(nanoseconds: a.nanoseconds &- d.nanoseconds) }
        public static func - (a: Instant, b: Instant) -> Duration { b.duration(to: a) }
    }

    public init() {}
    public static var continuous: ContinuousClock { ContinuousClock() }
    public static var now: Instant { .now }
    public var now: Instant { .now }

    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        try await Task<Never, Never>.sleep(for: Instant.now.duration(to: deadline))
    }

    public func measure(_ work: () throws -> Void) rethrows -> Duration {
        let start = Instant.now
        try work()
        return start.duration(to: .now)
    }

    public func measure(_ work: () async throws -> Void) async rethrows -> Duration {
        let start = Instant.now
        try await work()
        return start.duration(to: .now)
    }
}

public extension Task where Success == Never, Failure == Never {
    static func sleep(for duration: Duration) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, duration.nanoseconds)))
    }

    static func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration? = nil, clock: ContinuousClock) async throws {
        try await clock.sleep(until: deadline, tolerance: tolerance)
    }

    /// The names the first macOS 12 port gave these (scripts/macos12/codemod.py).
    static func compatSleep(seconds: Double) async throws { try await sleep(for: .seconds(seconds)) }
    static func compatSleep(milliseconds: Double) async throws { try await sleep(for: .milliseconds(milliseconds)) }
}

/// os's lock that owns its state, on os_unfair_lock itself (macOS 10.12).
public final class OSAllocatedUnfairLock<State>: @unchecked Sendable {
    private let lockPointer: UnsafeMutablePointer<os_unfair_lock>
    private var state: State

    public init(initialState: State) {
        state = initialState
        lockPointer = .allocate(capacity: 1)
        lockPointer.initialize(to: os_unfair_lock())
    }

    public init(uncheckedState: State) {
        state = uncheckedState
        lockPointer = .allocate(capacity: 1)
        lockPointer.initialize(to: os_unfair_lock())
    }

    deinit {
        lockPointer.deinitialize(count: 1)
        lockPointer.deallocate()
    }

    public func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        os_unfair_lock_lock(lockPointer)
        defer { os_unfair_lock_unlock(lockPointer) }
        return try body(&state)
    }

    public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R { try withLock(body) }
}

public extension OSAllocatedUnfairLock where State == Void {
    convenience init() { self.init(initialState: ()) }
    func withLock<R>(_ body: () throws -> R) rethrows -> R { try withLock { (_: inout Void) in try body() } }
}
