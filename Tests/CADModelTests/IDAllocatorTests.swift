import XCTest
@testable import CADModel

final class IDAllocatorTests: XCTestCase {
    func testStartsAtOneAndIncrements() {
        var a = IDAllocator()
        XCTAssertEqual(a.allocate(), 1)
        XCTAssertEqual(a.allocate(), 2)
        XCTAssertEqual(a.nextID, 3)
    }

    func testNeverReusesIDs() {
        var a = IDAllocator()
        let ids = (0..<1000).map { _ in a.allocate() }
        XCTAssertEqual(Set(ids).count, 1000)
        XCTAssertEqual(ids, ids.sorted())
    }

    func testZeroIsNeverIssued() {
        var a = IDAllocator()
        XCTAssertFalse(a.hasIssued(0))
        XCTAssertNotEqual(a.allocate(), 0)
        XCTAssertNil(IDAllocator(nextID: 0))
    }

    func testCopyKeepsCounterAndCopiesAreIndependent() {
        var original = IDAllocator()
        _ = original.allocate()
        _ = original.allocate()
        var copy = original
        XCTAssertEqual(copy.nextID, 3)
        XCTAssertEqual(copy.allocate(), 3)
        XCTAssertEqual(original.nextID, 3)         // copy did not move the original
        XCTAssertEqual(original.allocate(), 3)
    }

    func testReserveMovesCounterPastExternalIDs() {
        var a = IDAllocator()
        a.reserve(10)
        XCTAssertEqual(a.allocate(), 11)
        a.reserve(5)                                // lower IDs never move the counter back
        XCTAssertEqual(a.nextID, 12)
        a.reserve(0)                                // ignored
        XCTAssertEqual(a.nextID, 12)
    }

    func testHasIssued() {
        var a = IDAllocator()
        let id = a.allocate()
        XCTAssertTrue(a.hasIssued(id))
        XCTAssertFalse(a.hasIssued(id + 1))
    }

    func testRestoreFromSavedCounter() throws {
        var a = try XCTUnwrap(IDAllocator(nextID: 10))
        XCTAssertEqual(a.allocate(), 10)
    }

    func testCodableRoundTrip() throws {
        var a = IDAllocator()
        for _ in 0..<41 {
            _ = a.allocate()
        }
        let data = try JSONEncoder().encode(a)
        var b = try JSONDecoder().decode(IDAllocator.self, from: data)
        XCTAssertEqual(a, b)
        XCTAssertEqual(b.allocate(), 42)
    }

    func testLargeCounterRoundTripsExactly() throws {
        let a = try XCTUnwrap(IDAllocator(nextID: UInt64.max - 1))
        let data = try JSONEncoder().encode(a)
        XCTAssertEqual(try JSONDecoder().decode(IDAllocator.self, from: data).nextID, UInt64.max - 1)
    }

    func testDecodingZeroIsRejected() {
        let json = Data(#"{"nextID":0}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(IDAllocator.self, from: json))
    }
}
