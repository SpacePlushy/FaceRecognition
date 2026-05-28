import XCTest
@testable import FaceRecognition

/// Unit tests for `FaceStore`, the JSON-backed enrollment store and the
/// place every Stage-2 recognition decision goes through.
///
/// We exercise three things in isolation:
///   1. `euclideanDistance` — the metric used for matching. Pure, deterministic.
///   2. `enroll` / `match` semantics — including case-insensitive deduplication
///      and per-person minimum across multiple stored embeddings.
///   3. JSON persistence — that a new `FaceStore` pointed at the same directory
///      sees what the previous instance wrote.
///
/// Each test that touches disk runs inside a fresh temp directory created in
/// `makeTempDir()` and torn down via `addTeardownBlock`, so suites are hermetic.
final class FaceStoreTests: XCTestCase {

    // MARK: - euclideanDistance (pure)

    func testEuclideanDistance_equalVectors_isZero() {
        XCTAssertEqual(FaceStore.euclideanDistance([1, 2, 3], [1, 2, 3]), 0)
    }

    func testEuclideanDistance_threeFourFive_isFive() {
        // 3-4-5 triangle: a known answer that catches sign-of-difference bugs
        // and missing-sqrt bugs in one shot.
        XCTAssertEqual(FaceStore.euclideanDistance([0, 0], [3, 4]), 5, accuracy: 1e-6)
    }

    func testEuclideanDistance_unitStep_isOne() {
        XCTAssertEqual(FaceStore.euclideanDistance([0], [1]), 1, accuracy: 1e-6)
    }

    func testEuclideanDistance_symmetric() {
        // d(a, b) == d(b, a)
        let a: [Float] = [0.1, 0.2, 0.3, 0.4]
        let b: [Float] = [0.5, 0.6, 0.7, 0.8]
        XCTAssertEqual(
            FaceStore.euclideanDistance(a, b),
            FaceStore.euclideanDistance(b, a),
            accuracy: 1e-6
        )
    }

    func testEuclideanDistance_lengthMismatch_isInfinite() {
        // Different-length vectors shouldn't crash and shouldn't match anything;
        // returning .greatestFiniteMagnitude keeps callers' threshold check safe.
        XCTAssertEqual(
            FaceStore.euclideanDistance([1, 2], [1, 2, 3]),
            .greatestFiniteMagnitude
        )
    }

    func testEuclideanDistance_emptyVectors_isInfinite() {
        XCTAssertEqual(
            FaceStore.euclideanDistance([], []),
            .greatestFiniteMagnitude
        )
    }

    // MARK: - enroll + match round-trip

    func testEnrollAndMatch_belowThreshold_returnsName() throws {
        let store = try makeStore()
        try store.enroll(name: "Alice", embeddings: [[1, 1, 1]])
        let match = store.match(embedding: [1, 1, 1], threshold: 0.5)
        XCTAssertEqual(match?.name, "Alice")
        XCTAssertEqual(match?.distance ?? -1, 0, accuracy: 1e-6)
    }

    func testMatch_aboveThreshold_returnsNil() throws {
        let store = try makeStore()
        try store.enroll(name: "Bob", embeddings: [[0, 0, 0]])
        // probe is far away (d = sqrt(300) ≈ 17.32) > threshold 0.5
        XCTAssertNil(store.match(embedding: [10, 10, 10], threshold: 0.5))
    }

    func testMatch_picksClosestAcrossMultipleEmbeddings() throws {
        // Carol has two enrolled embeddings. The probe is much closer to the
        // second one — match() should reflect that, since the docs promise
        // "minimum distance across all stored embeddings per person".
        let store = try makeStore()
        try store.enroll(name: "Carol", embeddings: [[0, 0, 0], [1, 0, 0]])
        let match = store.match(embedding: [0.9, 0, 0], threshold: 0.5)
        XCTAssertEqual(match?.name, "Carol")
        XCTAssertEqual(match?.distance ?? -1, 0.1, accuracy: 1e-4)
    }

    func testMatch_picksClosestAcrossDifferentPeople() throws {
        let store = try makeStore()
        try store.enroll(name: "Alice", embeddings: [[0, 0]])
        try store.enroll(name: "Bob", embeddings: [[10, 10]])
        // probe is right next to Bob's embedding
        let match = store.match(embedding: [10, 10.1], threshold: 1.0)
        XCTAssertEqual(match?.name, "Bob")
    }

    func testMatch_emptyStore_returnsNil() throws {
        let store = try makeStore()
        XCTAssertNil(store.match(embedding: [1, 1, 1], threshold: 1.0))
    }

    func testMatch_atExactlyThreshold_isAccepted() throws {
        // The contract is "distance <= threshold" — boundary must be inclusive.
        let store = try makeStore()
        try store.enroll(name: "Edge", embeddings: [[0, 0]])
        let match = store.match(embedding: [3, 4], threshold: 5)
        XCTAssertEqual(match?.name, "Edge")
    }

    // MARK: - case-insensitive name handling

    func testEnroll_caseInsensitiveDuplicate_appendsToExisting() throws {
        let store = try makeStore()
        try store.enroll(name: "Alice", embeddings: [[0, 0]])
        try store.enroll(name: "alice", embeddings: [[1, 1]])
        let people = store.all()
        XCTAssertEqual(people.count, 1, "Same name with different case must dedupe")
        XCTAssertEqual(people.first?.embeddings.count, 2)
    }

    func testEnroll_whitespaceOnlyName_isIgnored() throws {
        // Defensive: enrolling "   " shouldn't create a phantom record.
        let store = try makeStore()
        try store.enroll(name: "   ", embeddings: [[0, 0]])
        XCTAssertEqual(store.all().count, 0)
    }

    func testEnroll_trimsWhitespace() throws {
        let store = try makeStore()
        try store.enroll(name: "  Alice  ", embeddings: [[0, 0]])
        XCTAssertEqual(store.all().first?.name, "Alice")
    }

    // MARK: - persistence round-trip

    func testPersistence_acrossInstances() throws {
        let dir = try makeTempDir()
        do {
            let writer = try FaceStore(directory: dir)
            try writer.enroll(name: "Dave", embeddings: [[1, 2, 3]])
        }
        // The writer falls out of scope; a fresh instance reads from disk.
        let reader = try FaceStore(directory: dir)
        let people = reader.all()
        XCTAssertEqual(people.count, 1)
        XCTAssertEqual(people.first?.name, "Dave")
        XCTAssertEqual(people.first?.embeddings, [[1, 2, 3]])
    }

    func testPersistence_emptyStore_isFreshOnLoad() throws {
        let dir = try makeTempDir()
        let store = try FaceStore(directory: dir)
        XCTAssertEqual(store.all().count, 0)
    }

    // MARK: - removal

    func testRemove_byID_removesOnlyThatPerson() throws {
        let store = try makeStore()
        try store.enroll(name: "Eve", embeddings: [[0]])
        try store.enroll(name: "Frank", embeddings: [[1]])
        let eveID = try XCTUnwrap(store.all().first { $0.name == "Eve" }?.id)
        try store.remove(id: eveID)
        XCTAssertEqual(store.all().map(\.name), ["Frank"])
    }

    func testRemoveAll_emptiesTheStore() throws {
        let store = try makeStore()
        try store.enroll(name: "X", embeddings: [[0]])
        try store.enroll(name: "Y", embeddings: [[1]])
        try store.removeAll()
        XCTAssertEqual(store.all().count, 0)
    }

    func testRemoveAll_persists() throws {
        let dir = try makeTempDir()
        let writer = try FaceStore(directory: dir)
        try writer.enroll(name: "Temp", embeddings: [[0]])
        try writer.removeAll()
        // Re-open: store should still be empty.
        let reader = try FaceStore(directory: dir)
        XCTAssertEqual(reader.all().count, 0)
    }

    // MARK: - helpers

    /// Returns a FaceStore pointed at a fresh temp directory.
    private func makeStore() throws -> FaceStore {
        return try FaceStore(directory: try makeTempDir())
    }

    /// Returns a fresh temp directory that will be cleaned up at test teardown.
    private func makeTempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FaceRecognitionTests-\(UUID().uuidString)",
                                    isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }
}
