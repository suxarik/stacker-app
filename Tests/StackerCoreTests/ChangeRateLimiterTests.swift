import XCTest
@testable import StackerCore

final class ChangeRateLimiterTests: XCTestCase {
    private let key = ItemKey(owner: "a.b", title: "")
    private let t0 = Date(timeIntervalSince1970: 1_000)

    func testAllowsUpToLimitThenSuppresses() {
        var l = ChangeRateLimiter(limit: 3, window: 60)
        XCTAssertTrue(l.allow(key, at: t0))
        XCTAssertTrue(l.allow(key, at: t0 + 5))
        XCTAssertTrue(l.allow(key, at: t0 + 10))
        XCTAssertFalse(l.allow(key, at: t0 + 15))
        XCTAssertFalse(l.allow(key, at: t0 + 20))
    }

    func testRecoversAfterAQuietWindow() {
        var l = ChangeRateLimiter(limit: 2, window: 60)
        _ = l.allow(key, at: t0); _ = l.allow(key, at: t0 + 1)
        XCTAssertFalse(l.allow(key, at: t0 + 2))
        XCTAssertTrue(l.allow(key, at: t0 + 200))
    }

    func testKeepsSuppressingWhileItStaysNoisy() {
        var l = ChangeRateLimiter(limit: 2, window: 60)
        var t = t0
        for _ in 0..<3 { _ = l.allow(key, at: t); t += 1 }
        for _ in 0..<20 { XCTAssertFalse(l.allow(key, at: t)); t += 10 }
    }

    func testZeroLimitDisablesIt() {
        var l = ChangeRateLimiter(limit: 0)
        for i in 0..<50 { XCTAssertTrue(l.allow(key, at: t0 + Double(i))) }
    }

    func testKeysAreIndependent() {
        var l = ChangeRateLimiter(limit: 1, window: 60)
        let other = ItemKey(owner: "c.d", title: "")
        XCTAssertTrue(l.allow(key, at: t0))
        XCTAssertFalse(l.allow(key, at: t0 + 1))
        XCTAssertTrue(l.allow(other, at: t0 + 1))
    }
}
