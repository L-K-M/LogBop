import XCTest
@testable import LogViewerUI

final class LogFollowBridgeTests: XCTestCase {
    func testConfigurationChangesWhenProvisionalTailMessageGrows() {
        let capture = UUID()
        func configuration(messageByteCount: Int) -> LogListFollowBridge.Configuration {
            LogListFollowBridge.Configuration(diagnostics: nil, enabled: true, count: 1, tailID: 0,
                                              tailLayout: .init(wrap: true, expanded: false, detailsCount: 0,
                                                                messageByteCount: messageByteCount),
                                              captureID: capture)
        }
        XCTAssertNotEqual(configuration(messageByteCount: 7), configuration(messageByteCount: 12))
        XCTAssertTrue(configuration(messageByteCount: 12).needsFollow)
    }
}
