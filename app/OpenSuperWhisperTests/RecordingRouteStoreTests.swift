import XCTest
import GRDB
@testable import OpenSuperWhisper

final class RecordingRouteStoreTests: XCTestCase {
    private func migratedQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try RecordingStore.makeMigrator().migrate(queue)
        return queue
    }

    private func recording(_ offset: TimeInterval, status: RecordingStatus, modelName: String? = nil, language: String? = nil) -> Recording {
        Recording(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_800_000_000 + offset), fileName: "\(Int(offset)).wav",
                  transcription: "text \(Int(offset))", duration: 1, status: status, progress: 1, sourceFileURL: nil,
                  modelName: modelName, language: language)
    }

    func testMigrationAddsRouteColumns() throws {
        let queue = try migratedQueue()
        let names = try queue.read { db in try db.columns(in: Recording.databaseTableName).map(\.name) }
        XCTAssertTrue(names.contains("modelName"))
        XCTAssertTrue(names.contains("language"))
    }

    func testRowFromBeforeTheForkDecodesWithoutRoute() throws {
        let queue = try DatabaseQueue()
        let migrator = RecordingStore.makeMigrator()
        try migrator.migrate(queue, upTo: "v2_add_status")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO recordings (id, timestamp, fileName, transcription, duration, status, progress) VALUES (?, ?, ?, ?, ?, ?, ?)",
                           arguments: [UUID().uuidString, Date(), "old.wav", "שלום", 1.0, "completed", 1.0])
        }
        try migrator.migrate(queue)
        let rows = try queue.read { db in try Recording.fetchAll(db) }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.transcription, "שלום")
        XCTAssertNil(rows.first?.modelName)
        XCTAssertNil(rows.first?.routeLabel)
    }

    func testRouteRoundTrips() throws {
        let queue = try migratedQueue()
        let saved = recording(0, status: .completed, modelName: "large-v3-turbo-q8_0", language: "en")
        try queue.write { db in try saved.insert(db) }
        let loaded = try queue.read { db in try Recording.fetchAll(db) }.first
        XCTAssertEqual(loaded?.modelName, "large-v3-turbo-q8_0")
        XCTAssertEqual(loaded?.language, "en")
        XCTAssertEqual(loaded?.routeLabel, "English · large-v3-turbo-q8_0")
    }

    func testLatestCompletedRecordingSkipsPendingAndFailed() throws {
        let queue = try migratedQueue()
        let older = recording(0, status: .completed)
        let newest = recording(20, status: .completed)
        let pending = recording(30, status: .pending)
        let failed = recording(40, status: .failed)
        try queue.write { db in
            for item in [older, newest, pending, failed] {
                try item.insert(db)
            }
        }
        let latest = try queue.read { db in try RecordingStore.latestCompletedRecording(in: db) }
        XCTAssertEqual(latest?.id, newest.id)
    }

    func testLatestCompletedRecordingIsNilWhenEmpty() throws {
        let queue = try migratedQueue()
        XCTAssertNil(try queue.read { db in try RecordingStore.latestCompletedRecording(in: db) })
    }
}
