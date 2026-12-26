import EmbeddedSwiftUtilities
import XCTest

final class Wave38StrictJSONTests: XCTestCase {

  // MARK: - Finding #31: Reject Unescaped Double Quotes in Strict JSON String-Body Decoder

  func testDecodeStrictJSONEscapesRejectsUnescapedQuotes() {
    // Reproducer #31: raw bytes [0x61, 0x22, 0x62] ("a\"b" with unescaped quote).
    let reproducer = String(decoding: [0x61, 0x22, 0x62], as: UTF8.self)
    XCTAssertEqual(reproducer, #"a"b"#)
    XCTAssertNil(decodeStrictJSONEscapes(reproducer))

    // Lone, leading, and trailing unescaped quotes.
    XCTAssertNil(decodeStrictJSONEscapes("\""))
    XCTAssertNil(decodeStrictJSONEscapes("\"abc"))
    XCTAssertNil(decodeStrictJSONEscapes("abc\""))

    // Mixed escaped and unescaped quotes.
    XCTAssertNil(decodeStrictJSONEscapes(#"foo\"bar"baz"#))
    XCTAssertNil(decodeStrictJSONEscapes(#"foo"bar\"baz"#))
    XCTAssertNil(decodeStrictJSONEscapes(#"foo\"bar"\"baz"#))
    XCTAssertNil(decodeStrictJSONEscapes("\"foo\\\"bar\\\"baz\""))

    // Public JSONExtractionError.unescapedQuote case is distinct and Equatable.
    let err: JSONExtractionError = .unescapedQuote
    XCTAssertEqual(err, .unescapedQuote)
    XCTAssertNotEqual(err, .unescapedControlCharacter)
    XCTAssertNotEqual(err, .invalidStringEscape)
  }

  func testDecodeStrictJSONEscapesEscapedQuotesAndBackslashSequences() {
    // Valid escaped quotes continue to decode.
    XCTAssertEqual(decodeStrictJSONEscapes(#"a\"b"#), #"a"b"#)
    XCTAssertEqual(decodeStrictJSONEscapes(#"\"hello \"world\"\""#), "\"hello \"world\"\"")

    // Even number of backslashes before a quote leaves the quote unescaped -> rejected.
    XCTAssertEqual(Array(#"a\\""#.utf8), [0x61, 0x5C, 0x5C, 0x22])
    XCTAssertNil(decodeStrictJSONEscapes(#"a\\""#))
    XCTAssertNil(decodeStrictJSONEscapes(#"a\\\\""#))

    // Odd number of backslashes before a quote escapes the quote -> accepted.
    XCTAssertEqual(Array(#"a\\\""#.utf8), [0x61, 0x5C, 0x5C, 0x5C, 0x22])
    XCTAssertEqual(decodeStrictJSONEscapes(#"a\\\""#), #"a\""#)
    XCTAssertEqual(decodeStrictJSONEscapes(#"\\\""#), "\\\"")

    // Empty body, valid escaped backslashes, and trailing bare backslash.
    XCTAssertEqual(decodeStrictJSONEscapes(""), "")
    XCTAssertEqual(decodeStrictJSONEscapes("\\\\"), "\\")
    XCTAssertNil(decodeStrictJSONEscapes("\\"))
  }

  func testDecodeStrictJSONEscapesUnicodeStandardEscapesAndStringLiteralParity() {
    // Valid \u0022, surrogate pairs, and all standard RFC 8259 escapes succeed.
    XCTAssertEqual(decodeStrictJSONEscapes(#"a\u0022b"#), #"a"b"#)
    XCTAssertEqual(decodeStrictJSONEscapes(#"\u0022"#), "\"")
    XCTAssertEqual(decodeStrictJSONEscapes(#"\uD83D\uDE00"#), "😀")
    XCTAssertEqual(decodeStrictJSONEscapes(#"prefix \uD834\uDD1E suffix"#), "prefix \u{1D11E} suffix")
    XCTAssertEqual(
      decodeStrictJSONEscapes(#"a\"b\\c\/d\b\f\n\r\t\u0041"#),
      "a\"b\\c/d\u{0008}\u{000C}\n\r\tA"
    )
    XCTAssertEqual(decodeStrictJSONEscapes("a b"), "a b")
    XCTAssertEqual(decodeStrictJSONEscapes("a\u{007F}b"), "a\u{007F}b")

    // Unpaired surrogates and unescaped control characters remain rejected.
    XCTAssertNil(decodeStrictJSONEscapes(#"\uD83D"#))
    XCTAssertNil(decodeStrictJSONEscapes(#"\uDE00"#))
    XCTAssertNil(decodeStrictJSONEscapes("a\u{0000}b"))
    XCTAssertNil(decodeStrictJSONEscapes("a\nb"))
    XCTAssertNil(decodeStrictJSONEscapes("a\tb"))
    XCTAssertNil(decodeStrictJSONEscapes("a\u{001F}b"))

    // parseJSONStringLiteral rejects unescaped control characters and stray quotes.
    XCTAssertEqual(parseJSONStringLiteral("\"a\nb\""), .failure(.unescapedControlCharacter))
    XCTAssertEqual(parseJSONStringLiteral("\"a\u{0000}b\""), .failure(.unescapedControlCharacter))
    XCTAssertEqual(parseJSONStringLiteral("\"a\tb\""), .failure(.unescapedControlCharacter))
    XCTAssertEqual(parseJSONStringLiteral("\"a\"b\""), .failure(.trailingData))
    XCTAssertEqual(parseJSONStringLiteral("\"\"\""), .failure(.trailingData))
    XCTAssertNil(jsonStringLiteral("\"a\"b\""))

    // parseJSONStringLiteral continues to decode valid escaped quotes and Unicode escapes.
    XCTAssertEqual(parseJSONStringLiteral(#""a\"b""#), .success(#"a"b"#))
    XCTAssertEqual(parseJSONStringLiteral(#""a\u0022b""#), .success(#"a"b"#))
    XCTAssertEqual(parseJSONStringLiteral(#""\uD83D\uDE00""#), .success("😀"))
    XCTAssertEqual(parseJSONStringLiteral("\"a\\\\\\\"\""), .success(#"a\""#))
  }
}
