import XCTest
@testable import InkRecognition

final class NeuralClassifierTests: XCTestCase {
    func testBundledNetworkLoads() throws {
        let url = Bundle.module.url(forResource: "symbol-net", withExtension: "bin")
        XCTAssertNotNil(url, "resource missing")
        let data = try Data(contentsOf: try XCTUnwrap(url))
        XCTAssertNotNil(NeuralSymbolNet(data: data), "resource did not parse")
        XCTAssertNotNil(NeuralSymbolNet.bundled)
    }
}
