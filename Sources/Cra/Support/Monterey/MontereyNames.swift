import CraCore

// Both the SDK and CraCore have these on macOS 13 and later; the macOS 12 build uses CraCore's (Monterey/MontereyTime.swift).
typealias Duration = CraCore.Duration
typealias ContinuousClock = CraCore.ContinuousClock
typealias OSAllocatedUnfairLock = CraCore.OSAllocatedUnfairLock
