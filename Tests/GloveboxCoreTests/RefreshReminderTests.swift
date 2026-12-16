import XCTest
@testable import GloveboxCore

private var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

final class RefreshExpiryTests: XCTestCase {
    func testInstallDateGivesSevenDays() {
        let e = RefreshReminder.expiry(profileExpiry: nil, manualRefreshedAt: nil, installedAt: at(10, 9), now: at(12, 9))
        XCTAssertEqual(e, RefreshExpiry(date: at(17, 9), source: .installDate))
    }

    func testProfileBeatsAnOlderEstimate() {
        let e = RefreshReminder.expiry(profileExpiry: at(18, 4), manualRefreshedAt: at(10, 9), installedAt: at(10, 9), now: at(12, 9))
        XCTAssertEqual(e, RefreshExpiry(date: at(18, 4), source: .profile))
    }

    func testManualDateAfterTheOthersWins() {
        let e = RefreshReminder.expiry(profileExpiry: nil, manualRefreshedAt: at(14, 8), installedAt: at(10, 9), now: at(15, 9))
        XCTAssertEqual(e, RefreshExpiry(date: at(21, 8), source: .manual))
    }

    func testManualDateInTheFutureIsClampedToNow() {
        let e = RefreshReminder.expiry(profileExpiry: nil, manualRefreshedAt: at(30, 8), installedAt: nil, now: at(15, 9))
        XCTAssertEqual(e?.date, at(22, 9))
    }

    func testPaidAccountProfileMeansNoReminders() {
        let year = at(12, 9).addingTimeInterval(300 * 86_400)
        XCTAssertNil(RefreshReminder.expiry(profileExpiry: year, manualRefreshedAt: at(10, 9), installedAt: at(10, 9), now: at(12, 9)))
    }

    func testNothingKnown() {
        XCTAssertNil(RefreshReminder.expiry(profileExpiry: nil, manualRefreshedAt: nil, installedAt: nil, now: at(12, 9)))
    }

    func testDaysLeft() {
        XCTAssertEqual(RefreshReminder.daysLeft(until: at(17, 9), now: at(12, 9)), 5)
        XCTAssertEqual(RefreshReminder.daysLeft(until: at(17, 9), now: at(16, 12)), 0)
        XCTAssertEqual(RefreshReminder.daysLeft(until: at(17, 9), now: at(18, 9)), -1)
    }
}

final class ReminderSlotTests: XCTestCase {
    func testThreeSlotsInTheDaytime() {
        let s = RefreshReminder.slots(expiry: at(17, 15), now: at(12, 9), calendar: cal)
        XCTAssertEqual(s.map(\.kind), [.dayBefore, .hoursBefore, .expired])
        XCTAssertEqual(s[0].fire, at(16, 15))
        XCTAssertEqual(s[1].fire, at(17, 12))
        XCTAssertEqual(s[2].fire, at(17, 16))
    }

    func testNightTimesMoveOutOfQuietHours() {
        // Runs out at 02:00 on the 17th: a day before = 02:00 on the 16th -> 21:30 on the 15th;
        // 3 h before = 23:00 on the 16th -> 21:30 the same evening; "ran out" 03:00 -> 08:00.
        let s = RefreshReminder.slots(expiry: at(17, 2), now: at(12, 9), calendar: cal)
        XCTAssertEqual(s.map(\.fire), [at(15, 21, 30), at(16, 21, 30), at(17, 8)])
        for slot in s { XCTAssertTrue(slot.fire < at(17, 2) || slot.kind == .expired) }
    }

    func testPastTimesAreDropped() {
        let s = RefreshReminder.slots(expiry: at(17, 15), now: at(17, 1), calendar: cal)
        XCTAssertEqual(s.map(\.kind), [.hoursBefore, .expired])
        XCTAssertTrue(RefreshReminder.slots(expiry: at(17, 15), now: at(18, 9), calendar: cal).isEmpty)
    }

    func testIdsAreStable() {
        XCTAssertEqual(ReminderSlot(kind: .dayBefore, fire: at(1, 9)).id, "refresh.dayBefore")
    }
}

final class ProvisioningProfileTests: XCTestCase {
    func testExpirationIsCutOutOfTheSignedWrapper() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Name</key><string>x</string>
        <key>ExpirationDate</key><date>2026-12-18T04:00:00Z</date></dict></plist>
        """
        var file = Data([0x30, 0x82, 0x01, 0xFF, 0x00])
        file.append(Data(plist.utf8))
        file.append(Data([0xDE, 0xAD, 0xBE, 0xEF]))
        XCTAssertEqual(ProvisioningProfile.expirationDate(from: file), at(18, 4))
        XCTAssertNil(ProvisioningProfile.expirationDate(from: Data([1, 2, 3])))
    }
}
