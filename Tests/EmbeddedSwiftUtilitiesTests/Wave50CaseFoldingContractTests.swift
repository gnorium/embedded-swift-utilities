import EmbeddedSwiftUtilities
import XCTest

/// Wave 50 (`WP-50F`, Finding `F36`):
/// Verifies that `EmbeddedSwiftUtilities`'s byte-level case helpers retain their
/// strictly ASCII-only contract for protocol identifiers (leaving non-ASCII UTF-8
/// scalars and normalization forms untouched), while human-language controls use
/// Unicode-aware NFC case-folding (`WebAPIs.stringCaseFold` / server pre-folded keys).
final class Wave50CaseFoldingContractTests: XCTestCase {

  func testStringLowercasedRetainsStrictASCIIContract() {
    // ASCII letters fold across the entire A-Z range without touching neighbors ('@'=64, '['=91).
    XCTAssertEqual(stringLowercased("@ABCDEFGHIJKLMNOPQRSTUVWXYZ["), "@abcdefghijklmnopqrstuvwxyz[")
    XCTAssertEqual(stringLowercased("Content-Type: TEXT/HTML; CHARSET=UTF-8"), "content-type: text/html; charset=utf-8")

    // Non-ASCII UTF-8 bytes remain untouched byte-for-byte.
    XCTAssertEqual(Array(stringLowercased("CafÉ").utf8), Array("cafÉ".utf8))
    XCTAssertEqual(Array(stringLowercased("Москва").utf8), Array("Москва".utf8))
    XCTAssertEqual(Array(stringLowercased("Ελλάδα").utf8), Array("Ελλάδα".utf8))
    XCTAssertEqual(Array(stringLowercased("ÜBER").utf8), Array("Über".utf8))

    // NFD combining marks are not normalized to NFC.
    let nfd = "Cafe\u{0301}"
    XCTAssertEqual(Array(stringLowercased(nfd).utf8), Array("cafe\u{0301}".utf8))
    XCTAssertNotEqual(Array(stringLowercased(nfd).utf8), Array("café".utf8))
  }

  func testStringUppercasedRetainsStrictASCIIContract() {
    // ASCII letters fold across the entire a-z range without touching neighbors ('`'=96, '{'=123).
    XCTAssertEqual(stringUppercased("`abcdefghijklmnopqrstuvwxyz{"), "`ABCDEFGHIJKLMNOPQRSTUVWXYZ{")
    XCTAssertEqual(stringUppercased("x-request-id"), "X-REQUEST-ID")

    // Non-ASCII UTF-8 bytes remain untouched byte-for-byte.
    XCTAssertEqual(Array(stringUppercased("café").utf8), Array("CAFé".utf8))
    XCTAssertEqual(Array(stringUppercased("москва").utf8), Array("москва".utf8))
    XCTAssertEqual(Array(stringUppercased("ελλάδα").utf8), Array("ελλάδα".utf8))
    XCTAssertEqual(Array(stringUppercased("über").utf8), Array("üBER".utf8))
  }

  func testStringContainsCaseInsensitiveRetainsStrictASCIIProtocolContract() {
    // Protocol identifiers match ASCII case-insensitively.
    XCTAssertTrue(stringContainsCaseInsensitive("Content-Type: application/xhtml+xml", "APPLICATION/XHTML+XML"))
    XCTAssertTrue(stringContainsCaseInsensitive("data-display-fold", "DATA-DISPLAY-FOLD"))
    XCTAssertTrue(stringContainsCaseInsensitive("UTF-8", "utf-8"))

    // Non-ASCII letters are intentionally NOT folded by the ASCII protocol helper.
    XCTAssertTrue(stringContainsCaseInsensitive("CafÉ", "cafÉ"))
    XCTAssertFalse(stringContainsCaseInsensitive("CafÉ", "café"))
    XCTAssertFalse(stringContainsCaseInsensitive("Москва", "москва"))
    XCTAssertFalse(stringContainsCaseInsensitive("Ελλάδα", "ελλάδα"))
    XCTAssertFalse(stringContainsCaseInsensitive("Café", "Cafe\u{0301}"))
  }
}
