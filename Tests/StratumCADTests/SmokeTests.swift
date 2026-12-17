import XCTest
import StratumCAD

final class SmokeTests: XCTestCase {
    func testUmbrellaExposesAllModules() {
        XCTAssertEqual(CAD.Tolerances.standard.join, 0.001)      // CADGeometry
        var ids = IDAllocator()                                    // CADModel
        XCTAssertEqual(ids.allocate(), 1)
        XCTAssertEqual(CAD.currentSchemaVersion, 1)                // CADJSON
    }
}
