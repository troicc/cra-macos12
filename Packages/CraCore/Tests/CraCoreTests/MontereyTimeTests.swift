import Foundation
import Testing
@testable import CraCore

/// The macOS 12 build's own Duration, ContinuousClock and lock (Monterey/MontereyTime.swift) count as Swift's do.
@Suite struct MontereyTimeTests {
    @Test func durationsAddUpExactly() {
        #expect(CraCore.Duration.seconds(1) == .milliseconds(1000))
        #expect(CraCore.Duration.milliseconds(1.5) == .microseconds(1500))
        #expect(CraCore.Duration.seconds(0.1) + .seconds(0.2) == .milliseconds(300))
        #expect(CraCore.Duration.seconds(3) / .seconds(2) == 1.5)
        #expect(CraCore.Duration.seconds(3) / 2 == .milliseconds(1500))
        #expect(CraCore.Duration.milliseconds(20) * 3 == .milliseconds(60))
        #expect(CraCore.Duration.milliseconds(5) < .milliseconds(6))
        #expect(CraCore.Duration.seconds(2) - .seconds(3) == .seconds(-1))
    }

    @Test func componentsAreSecondsAndAttoseconds() {
        let c = CraCore.Duration.milliseconds(1250).components
        #expect(c.seconds == 1)
        #expect(c.attoseconds == 250_000_000_000_000_000)
    }

    @Test func hugeDurationsStopAtTheLongestOne() {
        #expect(CraCore.Duration.seconds(Double.infinity) > .seconds(1e9))
        #expect(CraCore.Duration.seconds(1e30) > .seconds(1e9))
        #expect(CraCore.Duration.seconds(-1e30) < .zero)
    }

    @Test func theClockGoesForwards() async throws {
        let start = CraCore.ContinuousClock.now
        try await Task<Never, Never>.sleep(for: CraCore.Duration.milliseconds(30))
        let slept = start.duration(to: .now)
        #expect(slept >= .milliseconds(29))
        // Hundreds of tests share the machine: only a wait of another order is wrong.
        #expect(slept < .seconds(300))
        let deadline = CraCore.ContinuousClock.now + .milliseconds(20)
        try await Task<Never, Never>.sleep(until: deadline, clock: .continuous)
        #expect(CraCore.ContinuousClock.now >= deadline - .milliseconds(1))
    }

    @Test func aDeadlineInThePastDoesNotWait() async throws {
        let start = CraCore.ContinuousClock.now
        try await Task<Never, Never>.sleep(until: start - .seconds(3000), clock: .continuous)
        #expect(start.duration(to: .now) < .seconds(300))
    }

    @Test func theLockKeepsItsStateWhole() async {
        let count = CraCore.OSAllocatedUnfairLock(initialState: 0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { for _ in 0..<1000 { count.withLock { $0 += 1 } } } }
        }
        #expect(count.withLock { $0 } == 8000)
    }
}
