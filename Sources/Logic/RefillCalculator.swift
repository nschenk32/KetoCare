import Foundation

/// Works out when a supply runs out and when to call for a refill. Pure logic, no Core Data.
struct RefillCalculator {
    struct Input: Equatable {
        var lastFillDate: Date?
        var quantity: Double?          // amount received at the last fill, in the dose unit
        var dailyUse: Double?          // amount used per day under the current regimen
        var daysSupplyOverride: Double? // set when units don't line up or the pharmacy states days
        var leadTimeDays: Int
        var isAsNeeded: Bool
    }

    struct Status: Equatable {
        var daysSupply: Double?
        var runOutDate: Date?
        var callByDate: Date?
        var daysLeft: Double?
        var fractionRemaining: Double?

        var isKnown: Bool { runOutDate != nil }
        static let unknown = Status()
    }

    static func status(_ input: Input, now: Date = Date(), calendar: Calendar = .current) -> Status {
        guard !input.isAsNeeded, let fill = input.lastFillDate else { return .unknown }
        let daysSupply: Double?
        if let override = input.daysSupplyOverride, override > 0 {
            daysSupply = override
        } else if let q = input.quantity, let use = input.dailyUse, q > 0, use > 0 {
            daysSupply = q / use
        } else {
            daysSupply = nil
        }
        guard let supply = daysSupply else { return .unknown }

        let runOut = fill.addingTimeInterval(supply * 86_400)
        let callBy = calendar.date(byAdding: .day, value: -max(0, input.leadTimeDays), to: runOut)
        let left = max(0, runOut.timeIntervalSince(now) / 86_400)
        return Status(
            daysSupply: supply,
            runOutDate: runOut,
            callByDate: callBy,
            daysLeft: left,
            fractionRemaining: min(1, max(0, left / supply))
        )
    }

    /// Daily use from a dose amount and how many times a day it is given.
    static func dailyUse(doseAmount: Double?, dosesPerDay: Double?) -> Double? {
        guard let dose = doseAmount, let times = dosesPerDay, dose > 0, times > 0 else { return nil }
        return dose * times
    }
}
