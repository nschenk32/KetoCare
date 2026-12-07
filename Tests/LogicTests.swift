import XCTest
@testable import CareLog

final class FormulaTests: XCTestCase {
    func testBasicArithmetic() {
        XCTAssertEqual(FormulaEvaluator.evaluate("1 + 2 * 3", values: [:]), 7)
        XCTAssertEqual(FormulaEvaluator.evaluate("(1 + 2) * 3", values: [:]), 9)
        XCTAssertEqual(FormulaEvaluator.evaluate("-4 + 10", values: [:]), 6)
    }

    func testVariablesAndRatio() {
        let v = FormulaEvaluator.evaluate("acylcarnitine / free_carnitine", values: ["acylcarnitine": 41, "free_carnitine": 13])
        XCTAssertEqual(v!, 41.0 / 13.0, accuracy: 1e-9)
        XCTAssertEqual(FormulaEvaluator.variables(in: "a / (b + c2)"), ["a", "b", "c2"])
    }

    func testMissingAndDivideByZero() {
        XCTAssertNil(FormulaEvaluator.evaluate("a / b", values: ["a": 1]))
        XCTAssertNil(FormulaEvaluator.evaluate("a / b", values: ["a": 1, "b": 0]))
        XCTAssertNil(FormulaEvaluator.evaluate("1 +", values: [:]))
    }

    func testValidate() {
        XCTAssertNil(FormulaEvaluator.validate("a / b"))
        XCTAssertNotNil(FormulaEvaluator.validate("a / "))
        XCTAssertNotNil(FormulaEvaluator.validate("a $ b"))
    }
}

final class RefillTests: XCTestCase {
    let day: TimeInterval = 86_400

    func testRunOutFromQuantityAndDose() {
        let fill = Date(timeIntervalSince1970: 1_000_000)
        let input = RefillCalculator.Input(lastFillDate: fill, quantity: 300, dailyUse: 10, daysSupplyOverride: nil,
                                           leadTimeDays: 4, isAsNeeded: false)
        let s = RefillCalculator.status(input, now: fill.addingTimeInterval(25 * day), calendar: Calendar(identifier: .gregorian))
        XCTAssertEqual(s.daysSupply, 30)
        XCTAssertEqual(s.runOutDate, fill.addingTimeInterval(30 * day))
        XCTAssertEqual(s.daysLeft!, 5, accuracy: 0.001)
        XCTAssertEqual(s.callByDate, fill.addingTimeInterval(26 * day))
    }

    func testOverrideAndAsNeeded() {
        let fill = Date()
        var input = RefillCalculator.Input(lastFillDate: fill, quantity: nil, dailyUse: nil, daysSupplyOverride: 28, leadTimeDays: 3, isAsNeeded: false)
        XCTAssertEqual(RefillCalculator.status(input, now: fill).daysSupply, 28)
        input.isAsNeeded = true
        XCTAssertFalse(RefillCalculator.status(input, now: fill).isKnown)
    }

    func testDailyUse() {
        XCTAssertEqual(RefillCalculator.dailyUse(doseAmount: 5, dosesPerDay: 2), 10)
        XCTAssertNil(RefillCalculator.dailyUse(doseAmount: nil, dosesPerDay: 2))
    }
}

final class RecurrenceTests: XCTestCase {
    func testRawRoundTrip() {
        XCTAssertEqual(Recurrence(raw: "week:2"), Recurrence(unit: .week, interval: 2))
        XCTAssertEqual(Recurrence(raw: nil), .none)
        XCTAssertEqual(Recurrence(unit: .day, interval: 3).raw, "day:3")
    }

    func testDailyOccurrences() {
        let cal = Calendar(identifier: .gregorian)
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9))!
        let from = cal.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let to = cal.date(from: DateComponents(year: 2026, month: 3, day: 4))!
        let occ = Recurrence(unit: .day, interval: 1).occurrences(start: start, from: from, to: to, calendar: cal)
        XCTAssertEqual(occ.count, 3)
        XCTAssertEqual(cal.component(.hour, from: occ[0]), 9)
    }

    func testOneOff() {
        let d = Date()
        XCTAssertEqual(Recurrence.none.occurrences(start: d, from: d.addingTimeInterval(-10), to: d.addingTimeInterval(10)), [d])
        XCTAssertEqual(Recurrence.none.occurrences(start: d, from: d.addingTimeInterval(10), to: d.addingTimeInterval(20)), [])
    }
}

final class SettingsAndTabsTests: XCTestCase {
    func testSettingsDecodeIsTolerant() throws {
        let json = #"{"itemSingular":"Med","futureField":123}"#
        let s = try JSONDecoder().decode(ProfileSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.itemSingular, "Med")
        XCTAssertEqual(s.itemPlural, "Items")
        XCTAssertEqual(s.defaultLeadTimeDays, 4)
    }

    func testQuietHoursWrapMidnight() {
        var s = ProfileSettings()
        s.quietHoursStart = 22; s.quietHoursEnd = 7
        let cal = Calendar.current
        XCTAssertTrue(s.isQuiet(cal.date(bySettingHour: 23, minute: 0, second: 0, of: Date())!))
        XCTAssertTrue(s.isQuiet(cal.date(bySettingHour: 3, minute: 0, second: 0, of: Date())!))
        XCTAssertFalse(s.isQuiet(cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!))
    }

    func testSettingsTabAlwaysPresent() {
        let tabs = TabPage.ensureSettings([TabPage(kind: .home)])
        XCTAssertTrue(tabs.contains { $0.kind == .settings })
    }

    func testKeyMaker() {
        XCTAssertEqual(KeyMaker.key(from: "Free carnitine (µmol/L)"), "free_carnitine_mol_l")
        XCTAssertEqual(KeyMaker.unique("a", existing: ["a", "a_2"]), "a_3")
        XCTAssertEqual(KeyMaker.key(from: "2nd reading"), "m_2nd_reading")
    }

    func testNumberParsing() {
        XCTAssertEqual(ValueFormat.parse("3,4"), 3.4)
        XCTAssertEqual(ValueFormat.parse(" 12 "), 12)
        XCTAssertEqual(ValueFormat.plain(1200), "1200")
        XCTAssertEqual(ValueFormat.parseList("60, 120;240"), [60, 120, 240])
    }
}

final class ExportFormatTests: XCTestCase {
    func testColumnNames() {
        XCTAssertEqual(XLSXWriter.columnName(0), "A")
        XCTAssertEqual(XLSXWriter.columnName(25), "Z")
        XCTAssertEqual(XLSXWriter.columnName(26), "AA")
        XCTAssertEqual(XLSXWriter.columnName(701), "ZZ")
    }

    func testCRC32KnownValue() {
        XCTAssertEqual(ZipStore.crc32(Data("123456789".utf8)), 0xCBF43926)
    }

    func testWorkbookIsZip() {
        let data = XLSXWriter.data(sheets: [.init(name: "A/B", rows: [[.text("x & y")], [.number(1)]])])
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertEqual(XLSXWriter.uniqueSheetNames(["Meds", "meds"]), ["Meds", "meds 2"])
    }
}

final class TemplateTests: XCTestCase {
    func testBundledTemplatesDecode() {
        let packs = TemplateLibrary.bundled()
        XCTAssertGreaterThanOrEqual(packs.count, 2)
        for p in packs {
            let keys = Set(p.metrics.map(\.key))
            XCTAssertEqual(keys.count, p.metrics.count, "duplicate metric keys in \(p.id)")
            for m in p.metrics { XCTAssertNotNil(ValueKind(rawValue: m.kind), "\(p.id).\(m.key) kind") }
            for m in p.metrics where m.formula != nil {
                XCTAssertTrue(FormulaEvaluator.variables(in: m.formula!).isSubset(of: keys), "\(m.key) formula refers to unknown keys")
            }
            for mode in p.modes ?? [] { for r in mode.rules ?? [] { XCTAssertTrue(keys.contains(r.metricKey), "\(mode.name) rule \(r.metricKey)") } }
        }
    }
}

@MainActor
final class DataTests: XCTestCase {
    func testDerivedFormulaFromPanel() throws {
        let p = PersistenceController(inMemory: true)
        let ctx = p.viewContext
        let profile = DataService.makeProfile(name: "T", in: ctx, persistence: p)
        let pack = try XCTUnwrap(TemplateLibrary.bundled().first { $0.id == "keto-epilepsy" })
        TemplateLibrary.apply(pack, to: profile, in: ctx, persistence: p)
        let free = try XCTUnwrap(profile.metric(forKey: "free_carnitine"))
        let acyl = try XCTUnwrap(profile.metric(forKey: "acylcarnitine"))
        DataService.logPanel([(free, 13), (acyl, 41)], at: Date(), note: nil, in: ctx)
        let ratio = try XCTUnwrap(profile.metric(forKey: "acyl_free_ratio"))
        XCTAssertEqual(ratio.latestEntry?.value?.doubleValue ?? 0, 41.0 / 13.0, accuracy: 1e-6)
        XCTAssertTrue(ratio.latestEntry?.isDerived ?? false)
    }

    func testRegimenChangeKeepsHistory() {
        let p = PersistenceController(inMemory: true)
        let ctx = p.viewContext
        let profile = DataService.makeProfile(name: "T", in: ctx, persistence: p)
        let item = DataService.makeItem(name: "Med A", for: profile, in: ctx)
        DataService.changeRegimen(of: item, doseAmount: 4, doseUnit: "mL", timesText: "08:00,20:00", dosesPerDay: nil,
                                  instructions: nil, reason: nil, starting: Date().addingTimeInterval(-86_400 * 30), in: ctx)
        DataService.changeRegimen(of: item, doseAmount: 5, doseUnit: "mL", timesText: "08:00,20:00", dosesPerDay: nil,
                                  instructions: nil, reason: "increase", starting: Date().addingTimeInterval(-60), in: ctx)
        XCTAssertEqual(item.allRegimens.count, 2)
        XCTAssertEqual(item.currentRegimen?.doseAmount?.doubleValue, 5)
        XCTAssertNotNil(item.allRegimens.last?.endDate)
        XCTAssertEqual(item.currentRegimen?.effectiveDosesPerDay, 2)
    }
}

final class SetupAndDoseTests: XCTestCase {
    func testTemplatesCarryValidQuestions() {
        for p in TemplateLibrary.bundled() {
            let keys = Set(p.metrics.map(\.key))
            let modes = Set((p.modes ?? []).map(\.name))
            for q in p.questions ?? [] {
                if let k = q.metricKey { XCTAssertTrue(keys.contains(k), "\(p.id) question \(q.id) metric \(k)") }
                if let m = q.modeName { XCTAssertTrue(modes.contains(m), "\(p.id) question \(q.id) mode \(m)") }
            }
        }
    }

    @MainActor
    func testDoseTimesAndRecording() {
        let p = PersistenceController(inMemory: true)
        let ctx = p.viewContext
        let profile = DataService.makeProfile(name: "T", in: ctx, persistence: p)
        let item = DataService.makeItem(name: "Med A", for: profile, in: ctx, persistence: p)
        item.trackDoses = true
        DataService.changeRegimen(of: item, doseAmount: 5, doseUnit: "mL", timesText: "08:00,20:00", dosesPerDay: nil,
                                  instructions: nil, reason: nil, starting: Date().addingTimeInterval(-86_400 * 3), in: ctx)
        let times = item.doseTimes(on: Date())
        XCTAssertEqual(times.count, 2)
        DataService.recordDose(of: item, scheduledAt: times[0], given: true, in: ctx)
        XCTAssertNotNil(item.doseLog(scheduledAt: times[0]))
        XCTAssertNil(item.doseLog(scheduledAt: times[1]))
        // Recording again for the same time replaces rather than duplicates.
        DataService.recordDose(of: item, scheduledAt: times[0], given: false, in: ctx)
        XCTAssertEqual(item.allDoseLogs.count, 1)
        XCTAssertTrue(item.allDoseLogs[0].skipped)
    }

    @MainActor
    func testEditStampOnlyForOwnFieldChanges() throws {
        let p = PersistenceController(inMemory: true)
        let ctx = p.viewContext
        let profile = DataService.makeProfile(name: "T", in: ctx, persistence: p)
        let metric = DataService.makeMetric(name: "Ketones", kind: .number, for: profile, in: ctx, persistence: p)
        try ctx.save()
        let stamped = metric.editedAt
        DataService.log(metric, value: 3.4, in: ctx)     // adds to metric.entries only
        PersistenceController.stampEdits(in: ctx)
        XCTAssertEqual(metric.editedAt, stamped)
        metric.unit = "mmol/L"
        PersistenceController.stampEdits(in: ctx)
        XCTAssertNotEqual(metric.editedAt, stamped)
    }
}
