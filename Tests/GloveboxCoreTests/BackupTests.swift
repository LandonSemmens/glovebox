import XCTest
@testable import GloveboxCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func drive(_ start: Double, miles: Double = 5, vehicle: String? = "Truck", expenses: [BackupExpense] = []) -> BackupDrive {
    BackupDrive(startDate: t0.addingTimeInterval(start), endDate: t0.addingTimeInterval(start + 600),
                startName: "Home", endName: "Office", miles: miles, classification: "business", notes: "", parking: 0,
                tolls: 0, isManual: false, isSample: false, deletedAt: nil, roundTrip: false,
                suggestedClassification: "", suggestedPurposeName: "", suggestedClientName: "", suggestionReason: "",
                suggestionConfidence: 0, autoSorted: false, purpose: "Business", vehicle: vehicle, client: nil,
                startPlace: nil, endPlace: nil,
                route: BackupRoute(coordinates: [40, -111, 40.01, -111], times: [t0.timeIntervalSince1970, t0.timeIntervalSince1970 + 60]),
                expenses: expenses)
}

private func sample() -> BackupData {
    var d = BackupData()
    d.vehicles = [BackupVehicle(name: "Truck", isDefault: true, startOdometer: 0,
                                readings: [BackupReading(date: t0, reading: 45_210, photoFile: "odo.jpg")])]
    d.purposes = [BackupPurpose(name: "Business", classification: "business", sortOrder: 0, isBuiltIn: true)]
    d.places = [BackupPlace(name: "Office", address: "1 Main", latitude: 40, longitude: -111, radius: 150,
                            classification: "business", purposeName: "", clientName: "")]
    d.clients = ["Smith"]
    d.drives = [drive(0, expenses: [BackupExpense(kind: "gas", amount: 40, date: t0, note: "", receiptFile: "r1.jpg")]), drive(10_000)]
    d.settings = ["sort.auto": .bool(true), "sort.work.start": .int(540), "x": .double(1.5), "name": .string("a")]
    return d
}

final class ZipTests: XCTestCase {
    func testCRCKnownValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926)
    }

    func testRoundTripStoredAndDeflated() throws {
        let big = Data(String(repeating: "glovebox ", count: 500).utf8)
        let small = Data("hi".utf8)
        let empty = Data()
        let zip = try ZipWriter.write([ZipEntry(name: "a/big.txt", data: big), ZipEntry(name: "small.txt", data: small),
                                       ZipEntry(name: "empty", data: empty)], date: t0)
        XCTAssertLessThan(zip.count, big.count, "repetitive data is deflated")
        let back = try ZipReader.read(zip)
        XCTAssertEqual(back.map(\.name), ["a/big.txt", "small.txt", "empty"])
        XCTAssertEqual(back[0].data, big)
        XCTAssertEqual(back[1].data, small)
        XCTAssertEqual(back[2].data, empty)
    }

    func testDamageIsCaught() throws {
        var zip = try ZipWriter.write([ZipEntry(name: "s.txt", data: Data("hello world".utf8))])
        zip[35] ^= 0xFF // first byte of the stored text (30-byte header + 5-byte name)
        XCTAssertThrowsError(try ZipReader.read(zip))
        XCTAssertThrowsError(try ZipReader.read(Data("not a zip at all, just text".utf8)))
    }
}

final class BackupCodecTests: XCTestCase {
    func testRoundTrip() throws {
        let data = sample()
        let photos = ["r1.jpg": Data([1, 2, 3]), "odo.jpg": Data([4, 5])]
        let file = try BackupCodec.pack(data: data, photos: photos, createdAt: t0, app: "0.1")
        let pkg = try BackupCodec.unpack(file)
        XCTAssertEqual(pkg.data, data)
        XCTAssertEqual(pkg.photos, photos)
        XCTAssertEqual(pkg.manifest.version, BackupFormat.version)
        XCTAssertEqual(pkg.manifest.counts.drives, 2)
        XCTAssertEqual(pkg.manifest.counts.photos, 2)
        XCTAssertTrue(pkg.missingPhotos.isEmpty)
    }

    func testMissingPhotoIsReported() throws {
        let file = try BackupCodec.pack(data: sample(), photos: ["r1.jpg": Data([1])])
        XCTAssertEqual(try BackupCodec.unpack(file).missingPhotos, ["odo.jpg"])
    }

    func testNotABackup() throws {
        XCTAssertThrowsError(try BackupCodec.unpack(Data("hello".utf8))) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        let other = try ZipWriter.write([ZipEntry(name: "readme.txt", data: Data("x".utf8))])
        XCTAssertThrowsError(try BackupCodec.unpack(other)) { XCTAssertEqual($0 as? BackupError, .notABackup) }
    }

    func testNewerVersionRefused() throws {
        let m = BackupManifest(format: BackupFormat.id, version: BackupFormat.version + 1, createdAt: t0, app: "",
                               counts: BackupCounts(BackupData()), photos: [])
        let file = try ZipWriter.write([ZipEntry(name: "manifest.json", data: try JSONEncoder().encode(m)),
                                        ZipEntry(name: "data.json", data: try JSONEncoder().encode(BackupData()))])
        XCTAssertThrowsError(try BackupCodec.unpack(file)) {
            XCTAssertEqual($0 as? BackupError, .newerVersion(BackupFormat.version + 1))
        }
    }

    func testUnsafePhotoNamesAreDropped() throws {
        XCTAssertTrue(BackupCodec.isSafePhotoName("ABC-123.jpg"))
        for bad in ["../x.jpg", "a/b.jpg", ".hidden", "", "a b.jpg", "é.jpg"] {
            XCTAssertFalse(BackupCodec.isSafePhotoName(bad), bad)
        }
        let file = try BackupCodec.pack(data: BackupData(), photos: ["../evil.jpg": Data([1]), "ok.jpg": Data([2])])
        XCTAssertEqual(Set(try BackupCodec.unpack(file).photos.keys), ["ok.jpg"])
    }

    func testSummaryText() {
        XCTAssertEqual(BackupCounts(sample()).summary, "2 drives, 1 vehicle, 1 expense, 1 place, 1 client, 2 photos")
    }
}

final class BackupMergeTests: XCTestCase {
    func testSameDriveIsNotAddedTwice() {
        let phone = sample()
        var incoming = sample()
        incoming.drives.append(drive(50_000))
        let new = BackupMerge.newItems(incoming: incoming, existing: phone)
        XCTAssertEqual(new.drives.count, 1)
        XCTAssertEqual(new.drives[0].startDate, t0.addingTimeInterval(50_000))
        XCTAssertTrue(new.vehicles.isEmpty && new.purposes.isEmpty && new.places.isEmpty && new.clients.isEmpty)
        XCTAssertTrue(new.settings.isEmpty, "merging never changes settings")
    }

    func testEmptyPhoneTakesEverythingButNotSettings() {
        let new = BackupMerge.newItems(incoming: sample(), existing: BackupData())
        XCTAssertEqual(new.drives.count, 2)
        XCTAssertEqual(new.vehicles.count, 1)
        XCTAssertTrue(new.settings.isEmpty)
    }

    func testKnownVehicleOnlyGetsNewReadings() {
        let phone = sample()
        var incoming = sample()
        incoming.vehicles[0].name = "truck "
        incoming.vehicles[0].readings.append(BackupReading(date: t0.addingTimeInterval(86_400 * 30), reading: 46_000, photoFile: ""))
        let new = BackupMerge.newItems(incoming: incoming, existing: phone)
        XCTAssertEqual(new.vehicles.count, 1)
        XCTAssertEqual(new.vehicles[0].readings.map(\.reading), [46_000])
    }

    func testNewVehicleIsNotMadeDefault() {
        var incoming = sample()
        incoming.vehicles = [BackupVehicle(name: "Van", isDefault: true, startOdometer: 0, readings: [])]
        let new = BackupMerge.newItems(incoming: incoming, existing: sample())
        XCTAssertEqual(new.vehicles.map(\.name), ["Van"])
        XCTAssertFalse(new.vehicles[0].isDefault)
    }

    func testDuplicatesInsideTheBackupAreDropped() {
        var incoming = BackupData()
        incoming.drives = [drive(0), drive(0)]
        incoming.clients = ["A", "a"]
        let new = BackupMerge.newItems(incoming: incoming, existing: BackupData())
        XCTAssertEqual(new.drives.count, 1)
        XCTAssertEqual(new.clients, ["A"])
    }
}

final class BackupNamingTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func testFileName() {
        XCTAssertEqual(BackupNaming.fileName(for: Date(timeIntervalSince1970: 1_797_379_200), calendar: cal),
                       "Glovebox backup 2026-12-16.zip")
    }

    func testOnlyOwnNamesArePruned() {
        let names = ["Glovebox backup 2026-12-01.zip", "Glovebox backup 2026-12-08.zip", "Glovebox backup 2026-12-15.zip",
                     "Glovebox backup 2026-11-24.zip", "Glovebox backup notes.zip", "Glovebox mileage 2026-12.pdf",
                     "Glovebox backup 2026-12-1.zip", "tax.zip"]
        XCTAssertEqual(BackupNaming.namesToPrune(existing: names, keep: 2),
                       ["Glovebox backup 2026-12-01.zip", "Glovebox backup 2026-11-24.zip"])
        XCTAssertEqual(BackupNaming.namesToPrune(existing: names, keep: 0).count, 3, "always keeps at least one")
    }
}

final class BackupFrequencyTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func day(_ d: Int, month: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: 12))!
    }

    func testOffNeverDue() { XCTAssertFalse(BackupFrequency.off.isDue(last: nil, now: day(1), calendar: cal)) }

    func testNeverBackedUpIsDue() {
        XCTAssertTrue(BackupFrequency.weekly.isDue(last: nil, now: day(1), calendar: cal))
        XCTAssertTrue(BackupFrequency.monthly.isDue(last: nil, now: day(1), calendar: cal))
    }

    func testWeekly() {
        XCTAssertFalse(BackupFrequency.weekly.isDue(last: day(1), now: day(7), calendar: cal))
        XCTAssertTrue(BackupFrequency.weekly.isDue(last: day(1), now: day(8), calendar: cal))
        XCTAssertFalse(BackupFrequency.weekly.isDue(last: day(10), now: day(1), calendar: cal), "clock set back")
    }

    func testMonthly() {
        XCTAssertFalse(BackupFrequency.monthly.isDue(last: day(1), now: day(30), calendar: cal))
        XCTAssertTrue(BackupFrequency.monthly.isDue(last: day(30, month: 11), now: day(1), calendar: cal))
    }
}
