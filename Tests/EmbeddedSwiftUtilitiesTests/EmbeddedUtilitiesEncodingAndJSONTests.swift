import EmbeddedSwiftUtilities
import Foundation
import XCTest

final class EmbeddedUtilitiesEncodingAndJSONTests: XCTestCase {

  // MARK: - Exact IEEE 754 Double Formatting & Parsing

  func testFiniteDoubleExactBitPatternRoundTrips() throws {
    // Regression cases that previously lost precision, underflowed, clamped, or overflowed.
    XCTAssertEqual(doubleToString(1.00000000004), "1.00000000004")
    XCTAssertEqual(doubleToString(0.00000100004), "0.00000100004")
    XCTAssertEqual(doubleToString(1e-12), "1e-12")
    XCTAssertEqual(doubleToString(1e20), "1e+20")
    XCTAssertEqual(doubleToString(1e15), "1000000000000000")
    XCTAssertEqual(doubleToString(42.0), "42")
    XCTAssertEqual(doubleToString(-0.5), "-0.5")
    XCTAssertEqual(doubleToString(0.0), "0")
    XCTAssertEqual(doubleToString(-0.0), "-0")
    XCTAssertEqual(doubleToString(Double.greatestFiniteMagnitude), "1.7976931348623157e+308")
    XCTAssertEqual(doubleToString(Double.leastNonzeroMagnitude), "5e-324")

    XCTAssertEqual(jsonDoubleToString(1.00000000004), "1.00000000004")
    XCTAssertEqual(jsonDoubleToString(0.00000100004), "0.00000100004")
    XCTAssertEqual(jsonDoubleToString(1e-9), "1e-9")
    XCTAssertEqual(jsonDoubleToString(1e-12), "1e-12")
    XCTAssertEqual(jsonDoubleToString(1e20), "1e+20")
    XCTAssertEqual(jsonDoubleToString(Double.greatestFiniteMagnitude), "1.7976931348623157e+308")
    XCTAssertEqual(jsonDoubleToString(Double.leastNonzeroMagnitude), "5e-324")

    let samples: [Double] = [
      0.0,
      -0.0,
      1.0,
      -1.0,
      10.0,
      42.0,
      -0.5,
      0.1,
      0.2,
      0.3,
      0.1 + 0.2,
      1.00000000004,
      -1.00000000004,
      0.00000100004,
      -0.00000100004,
      1.0.nextUp,
      1.0.nextDown,
      10.0.nextUp,
      10.0.nextDown,
      Double.pi,
      -Double.pi,
      2.718281828459045,
      1e-5,
      1e-6,
      1e-7,
      1e-9,
      1e-12,
      1e-20,
      1e-100,
      1e-308,
      1e-323,
      1e15,
      1e16,
      1e20,
      1e100,
      1e308,
      9_007_199_254_740_991.0,
      9_007_199_254_740_992.0,
      9_007_199_254_740_994.0,
      0x1p-53,
      0x1p53,
      0x1p-1022,
      0x1p1023,
      0x1.0000000000001p0,
      0x1.fffffffffffffp-1,
      Double.leastNonzeroMagnitude,
      -Double.leastNonzeroMagnitude,
      Double.leastNonzeroMagnitude * 2.0,
      Double.leastNormalMagnitude,
      Double.leastNormalMagnitude.nextDown,
      Double.greatestFiniteMagnitude,
      -Double.greatestFiniteMagnitude,
      Double.greatestFiniteMagnitude.nextDown,
    ]

    for value in samples {
      let text = doubleToString(value)
      let jsonText = jsonDoubleToString(value)
      XCTAssertEqual(text, jsonText, "Finite doubleToString and jsonDoubleToString must agree for \(value)")

      // Must round-trip bit-identically through both native Double(_:) and Embedded parseDouble(_:).
      let stdlibParsed = try XCTUnwrap(Double(text), "Swift Double(\(text)) failed for \(value)")
      XCTAssertEqual(
        stdlibParsed.bitPattern, value.bitPattern,
        "Swift Double bitPattern mismatch for \(value): formatted as \(text)"
      )

      let customParsed = try XCTUnwrap(parseDouble(text), "parseDouble(\(text)) failed for \(value)")
      XCTAssertEqual(
        customParsed.bitPattern, value.bitPattern,
        "parseDouble bitPattern mismatch for \(value): formatted as \(text)"
      )

      // Output must be a valid RFC 8259 JSON number.
      let decoded = try JSONSerialization.jsonObject(with: Data("[\(jsonText)]".utf8)) as? [Any]
      XCTAssertEqual(decoded?.count, 1, "Invalid RFC 8259 JSON number: \(jsonText)")
    }
  }

  func testDoubleNonFiniteFormattingAndStringInterpolation() {
    XCTAssertEqual(doubleToString(.nan), "NaN")
    XCTAssertEqual(doubleToString(.infinity), "Infinity")
    XCTAssertEqual(doubleToString(-.infinity), "-Infinity")

    XCTAssertEqual(jsonDoubleToString(.nan), "null")
    XCTAssertEqual(jsonDoubleToString(.infinity), "null")
    XCTAssertEqual(jsonDoubleToString(-.infinity), "null")

    // String interpolation and String.append(_: Double) use doubleToString.
    XCTAssertEqual("\(Double.nan)", "NaN")
    XCTAssertEqual("\(Double.infinity)", "Infinity")
    XCTAssertEqual("\(-Double.infinity)", "-Infinity")
    XCTAssertEqual("\(1.00000000004)", "1.00000000004")
    XCTAssertEqual("\(1e-12)", "1e-12")
    XCTAssertEqual("\(1e20)", "1e+20")

    var appended = ""
    appended.append(Double.greatestFiniteMagnitude)
    XCTAssertEqual(appended, "1.7976931348623157e+308")
  }

  func testFloatFormattingInterpolationAndAppend() {
    let samples: [Float] = [
      0.0,
      -0.0,
      1.0,
      -1.0,
      42.0,
      -0.5,
      1.5,
      0.1,
      Float.greatestFiniteMagnitude,
      Float.leastNonzeroMagnitude,
      .nan,
      .infinity,
      -.infinity,
    ]

    for sample in samples {
      let expected = doubleToString(Double(sample))
      XCTAssertEqual("\(sample)", expected)

      var buffer = ""
      buffer.append(sample)
      XCTAssertEqual(buffer, expected)
    }

    XCTAssertEqual("\(Float(42.0))", "42")
    XCTAssertEqual("\(Float(-0.5))", "-0.5")
    XCTAssertEqual("\(Float.nan)", "NaN")
    XCTAssertEqual("\(Float.infinity)", "Infinity")
    XCTAssertEqual("\(-Float.infinity)", "-Infinity")
  }

  func testParseDoubleTracksSignificantDigitsAndExponentSeparately() throws {
    // 1 followed by 309 zeros with e-309 equals 1.0 (must not overflow intermediate mantissa).
    let hugeMantissaOne = "1" + String(repeating: "0", count: 309) + "e-309"
    let parsedOne = try XCTUnwrap(parseDouble(hugeMantissaOne))
    XCTAssertEqual(parsedOne.bitPattern, (1.0).bitPattern)

    // Even beyond the 770 significant digit buffer: 1 + 1000 zeros + e-1000 == 1.0.
    let ultraMantissaOne = "1" + String(repeating: "0", count: 1000) + "e-1000"
    XCTAssertEqual(parseDouble(ultraMantissaOne)?.bitPattern, (1.0).bitPattern)

    // Tiny fractional leading zeros cancelled by positive exponent: 0.(400 zeros)1e401 == 1.0.
    let tinyFracOne = "0." + String(repeating: "0", count: 400) + "1e401"
    XCTAssertEqual(parseDouble(tinyFracOne)?.bitPattern, (1.0).bitPattern)

    // Double.greatestFiniteMagnitude round-trip & overflow boundary.
    XCTAssertEqual(
      parseDouble("1.7976931348623157e+308")?.bitPattern,
      Double.greatestFiniteMagnitude.bitPattern
    )
    XCTAssertEqual(
      parseDouble("-1.7976931348623157e308")?.bitPattern,
      (-Double.greatestFiniteMagnitude).bitPattern
    )
    XCTAssertNil(parseDouble("1.7976931348623159e+308"))
    XCTAssertNil(parseDouble("1e400"))
    XCTAssertNil(parseDouble("-1e400"))

    // Underflow preserves sign of zero.
    XCTAssertEqual(parseDouble("1e-400")?.bitPattern, (0.0).bitPattern)
    XCTAssertEqual(parseDouble("-1e-400")?.bitPattern, (-0.0).bitPattern)
    XCTAssertEqual(parseDouble("-0")?.bitPattern, (-0.0).bitPattern)
    XCTAssertEqual(parseDouble("0e999999")?.bitPattern, (0.0).bitPattern)

    // Subnormal half-ULP rounding boundary around 2^-1075 ≈ 2.4703282292062327e-324.
    XCTAssertEqual(parseDouble("2.4703282292062327e-324")?.bitPattern, (0.0).bitPattern)
    XCTAssertEqual(
      parseDouble("2.4703282292062328e-324")?.bitPattern,
      Double.leastNonzeroMagnitude.bitPattern
    )

    // Invalid inputs return nil.
    for bad in ["", "-", "+", ".", "-.", "e5", "1e", "1e+", "1e-", "1.2.3", "abc", " 1.0", "1.0 ", "NaN", "Infinity"] {
      XCTAssertNil(parseDouble(bad), "Expected nil for malformed input: \(bad)")
    }
  }

  // MARK: - Strict RFC 8259 JSON Extraction

  private func assertObjectFailure(
    _ json: String,
    expected: JSONExtractionError,
    maxDepth: Int = JSONExtractionLimits.defaultMaxDepth,
    maxBytes: Int = JSONExtractionLimits.defaultMaxBytes,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    switch parseJSONObjectMembers(json, maxDepth: maxDepth, maxBytes: maxBytes) {
    case .success(let members):
      XCTFail("Expected .failure(\(expected)) for \(json), got .success(\(members))", file: file, line: line)
    case .failure(let actual):
      XCTAssertEqual(actual, expected, "Unexpected error for \(json)", file: file, line: line)
    }
  }

  func testStrictJSONRejectsMalformedInputs() {
    // Leading zeros on integers forbidden by RFC 8259 §6.
    XCTAssertNil(extractJSONInt(#"{"n":01}"#, key: "n"))
    XCTAssertNil(extractJSONInt(#"{"n":-01}"#, key: "n"))
    XCTAssertNil(extractJSONInt(#"{"n":00}"#, key: "n"))
    assertObjectFailure(#"{"n":01}"#, expected: .invalidNumber)

    // Valid zero and negative zero integers still work.
    XCTAssertEqual(extractJSONInt(#"{"n":0}"#, key: "n"), 0)
    XCTAssertEqual(extractJSONInt(#"{"n":-0}"#, key: "n"), 0)

    // Truncated objects / arrays must not return partial members.
    XCTAssertNil(extractJSONInt(#"{"n":4"#, key: "n"))
    XCTAssertTrue(jsonObjectMembers(#"{"n":4"#).isEmpty)
    assertObjectFailure(#"{"n":4"#, expected: .unexpectedEndOfInput)
    XCTAssertTrue(jsonArrayElements("[1, 2").isEmpty)
    XCTAssertEqual(parseJSONArrayElements("[1, 2"), .failure(.unexpectedEndOfInput))

    // Unknown escape sequences must be rejected rather than silently stripping the backslash.
    XCTAssertNil(extractJSONString(#"{"x":"a\qb"}"#, key: "x"))
    XCTAssertNil(jsonStringLiteral(#""a\qb""#))
    XCTAssertNil(decodeStrictJSONEscapes(#"a\qb"#))
    assertObjectFailure(#"{"x":"a\qb"}"#, expected: .invalidStringEscape)
    // Unescaped control characters inside strings are illegal.
    assertObjectFailure("{\"x\":\"a\nb\"}", expected: .unescapedControlCharacter)

    // Mismatched closing delimiters & trailing garbage & trailing commas.
    assertObjectFailure(#"{"a":[1,2}}"#, expected: .mismatchedClosingDelimiter)
    assertObjectFailure(#"{"a":1]"#, expected: .mismatchedClosingDelimiter)
    XCTAssertEqual(parseJSONArrayElements(#"[1,2}"#), .failure(.mismatchedClosingDelimiter))
    assertObjectFailure(#"{"a":1} trailing"#, expected: .trailingData)
    assertObjectFailure(#"{"a":1}}"#, expected: .trailingData)
    XCTAssertEqual(parseJSONArrayElements(#"[1,2]]"#), .failure(.trailingData))
    assertObjectFailure(#"{"a":1,}"#, expected: .invalidLiteral)
    XCTAssertEqual(parseJSONArrayElements(#"[1,2,]"#), .failure(.invalidLiteral))
    assertObjectFailure(#"{"a":1,, "b":2}"#, expected: .invalidLiteral)
    XCTAssertEqual(parseJSONArrayElements(#"[1,,2]"#), .failure(.invalidLiteral))

    // Trailing decimal point, leading '+', invalid literals.
    assertObjectFailure(#"{"a":1.}"#, expected: .invalidNumber)
    assertObjectFailure(#"{"a":+1}"#, expected: .invalidLiteral)
    assertObjectFailure(#"{"a":undefined}"#, expected: .invalidLiteral)

    // Empty object/array succeeds distinctly from malformed input.
    if case .success(let emptyObj) = parseJSONObjectMembers("{}") {
      XCTAssertTrue(emptyObj.isEmpty)
    } else {
      XCTFail("Empty object {} must succeed")
    }
    if case .success(let emptyArr) = parseJSONArrayElements("[]") {
      XCTAssertTrue(emptyArr.isEmpty)
    } else {
      XCTFail("Empty array [] must succeed")
    }
  }

  func testStrictJSONSurrogatePairsAndNestingDepthLimit() {
    // Valid surrogate pair decodes to U+1F600 (😀), plus all RFC 8259 escapes.
    let valid = #"{"emoji":"\uD83D\uDE00","esc":"a\"b\\c\/d\b\f\n\r\t\u0041","min":\#(Int.min),"max":\#(Int.max)}"#
    XCTAssertEqual(extractJSONString(valid, key: "emoji"), "😀")
    XCTAssertEqual(extractJSONString(valid, key: "esc"), "a\"b\\c/d\u{0008}\u{000C}\n\r\tA")
    XCTAssertEqual(extractJSONInt(valid, key: "min"), Int.min)
    XCTAssertEqual(extractJSONInt(valid, key: "max"), Int.max)

    // Lone high or low surrogates must be rejected.
    XCTAssertNil(extractJSONString(#"{"bad":"\uD83D"}"#, key: "bad"))
    XCTAssertNil(extractJSONString(#"{"bad":"\uDE00"}"#, key: "bad"))
    XCTAssertNil(extractJSONString(#"{"bad":"\uD83D\u0041"}"#, key: "bad"))

    // Deep nesting: depth 128 accepted, depth 129 rejected with .nestingTooDeep.
    let arr128 = String(repeating: "[", count: 128) + "1" + String(repeating: "]", count: 128)
    let arr129 = String(repeating: "[", count: 129) + "1" + String(repeating: "]", count: 129)
    if case .success(let elems) = parseJSONArrayElements(arr128) {
      XCTAssertEqual(elems.count, 1)
    } else {
      XCTFail("Nesting depth 128 should succeed")
    }
    XCTAssertEqual(parseJSONArrayElements(arr129), .failure(.nestingTooDeep))
    XCTAssertTrue(jsonArrayElements(arr129).isEmpty)

    let obj128 = String(repeating: #"{"a":"#, count: 128) + "1" + String(repeating: "}", count: 128)
    let obj129 = String(repeating: #"{"a":"#, count: 129) + "1" + String(repeating: "}", count: 129)
    if case .success(let members) = parseJSONObjectMembers(obj128) {
      XCTAssertEqual(members.count, 1)
    } else {
      XCTFail("Object nesting depth 128 should succeed")
    }
    assertObjectFailure(obj129, expected: .nestingTooDeep)

    // Input byte limit enforcement.
    assertObjectFailure(#"{"a":1}"#, expected: .inputTooLarge, maxBytes: 4)
    XCTAssertEqual(parseJSONArrayElements("[1,2,3]", maxBytes: 4), .failure(.inputTooLarge))
  }

  func testFastPathMemberExtractionEscapedKeysAndLargePayload() {
    // Escaped key matching, duplicate key (first match wins), non-matching nested key ignored.
    let nested = #"{"outer":{"target":"nested"},"t\u0061rget":"decoded","target":"second","count":42}"#
    XCTAssertEqual(extractJSONString(nested, key: "target"), "decoded")
    XCTAssertEqual(extractJSONInt(nested, key: "count"), 42)
    // Malformed trailing member after an earlier matching key must still fail strict validation.
    XCTAssertNil(extractJSONString(#"{"target":"ok","bad":01}"#, key: "target"))
    XCTAssertNil(extractJSONInt(#"{"count":7,"bad":undefined}"#, key: "count"))

    // Large ~200 KB JSON object (typical SSE raw-markdown payload) must extract swiftly and accurately.
    let blob = String(repeating: "abcdefghij", count: 20_000)
    let largePayload = #"{"id":"01A2","raw":"\#(blob)","instance":3,"tail":"done"}"#
    XCTAssertEqual(extractJSONString(largePayload, key: "id"), "01A2")
    XCTAssertEqual(extractJSONInt(largePayload, key: "instance"), 3)
    XCTAssertEqual(extractJSONString(largePayload, key: "tail"), "done")
    XCTAssertEqual(extractJSONString(largePayload, key: "raw")?.count, 200_000)
  }

  // MARK: - UTF-8 Scalar-Boundary Safe stringSubstring

  func testStringSubstringNeverSplitsMultiByteUTF8Scalars() {
    // "é" is 2 UTF-8 bytes: [0xC3, 0xA9]. Offset 1 is an interior continuation byte.
    let eAcute = "é"
    let fromMid = stringSubstring(eAcute, from: 1)
    XCTAssertFalse(fromMid.contains("\u{FFFD}"), "Must never produce U+FFFD: \(Array(fromMid.utf8))")
    XCTAssertEqual(fromMid, "é")

    XCTAssertEqual(stringSubstring(eAcute, from: 0, to: 1), "")
    XCTAssertEqual(stringSubstring(eAcute, from: 0, to: 2), "é")
    XCTAssertEqual(stringSubstring(eAcute, from: 1, to: 2), "é")
    XCTAssertEqual(stringSubstring(eAcute, from: 1, to: 1), "")

    // 3-byte Devanagari scalars ("लंगर": 4 scalars × 3 bytes = 12 bytes).
    let devanagari = "लंगर"
    for offset in 0..<devanagari.utf8.count {
      let tail = stringSubstring(devanagari, from: offset)
      XCTAssertFalse(tail.contains("\u{FFFD}"), "from:\(offset) split UTF-8 scalar")
    }
    for start in 0...devanagari.utf8.count {
      for end in start...devanagari.utf8.count {
        let slice = stringSubstring(devanagari, from: start, to: end)
        XCTAssertFalse(slice.contains("\u{FFFD}"), "from:\(start) to:\(end) split UTF-8 scalar")
      }
    }
    XCTAssertEqual(stringSubstring("aé", from: 0, to: 2), "a")
    XCTAssertEqual(stringSubstring("😀a", from: 2), "😀a")

    // Strict failable boundary-checked overloads reject interior offsets and accept valid boundaries.
    XCTAssertNil(stringSubstringExact(eAcute, from: 1))
    XCTAssertEqual(stringSubstringExact(eAcute, from: 0), "é")
    XCTAssertEqual(stringSubstringExact(eAcute, from: 2), "")
    XCTAssertNil(stringSubstringExact(eAcute, from: 3))
    XCTAssertNil(stringSubstringExact(eAcute, from: -1))

    XCTAssertNil(stringSubstringExact(eAcute, from: 0, to: 1))
    XCTAssertNil(stringSubstringExact(eAcute, from: 1, to: 2))
    XCTAssertEqual(stringSubstringExact(eAcute, from: 0, to: 2), "é")
    XCTAssertEqual(stringSubstringExact("aé", from: 0, to: 1), "a")
    XCTAssertEqual(stringSubstringExact("aé", from: 1, to: 3), "é")

    // Verify large contiguous UTF-8 strings, bridged non-contiguous NSStrings (on Darwin),
    // and reused byte buffers all match boundary-adjusting and exact-boundary semantics identically.
    let largeMultiByte = "prefix-é-लंगर-😀-suffix-0123456789abcdef"
    #if canImport(ObjectiveC)
      let bridgedLarge = NSString(string: largeMultiByte) as String
    #endif
    let sharedBytes = Array(largeMultiByte.utf8)

    sharedBytes.withUnsafeBufferPointer { buffer in
      for offset in -1...(sharedBytes.count + 1) {
        let fromString = stringSubstring(largeMultiByte, from: offset)
        #if canImport(ObjectiveC)
          XCTAssertEqual(stringSubstring(bridgedLarge, from: offset), fromString)
        #endif
        XCTAssertEqual(stringSubstring(sharedBytes, from: offset), fromString)
        XCTAssertEqual(stringSubstring(buffer, from: offset), fromString)
        XCTAssertFalse(fromString.contains("\u{FFFD}"))

        let exactString = stringSubstringExact(largeMultiByte, from: offset)
        #if canImport(ObjectiveC)
          XCTAssertEqual(stringSubstringExact(bridgedLarge, from: offset), exactString)
        #endif
        XCTAssertEqual(stringSubstringExact(sharedBytes, from: offset), exactString)
        XCTAssertEqual(stringSubstringExact(buffer, from: offset), exactString)

        let prefixString = stringPrefix(largeMultiByte, offset)
        #if canImport(ObjectiveC)
          XCTAssertEqual(stringPrefix(bridgedLarge, offset), prefixString)
        #endif
        XCTAssertFalse(prefixString.contains("\u{FFFD}"))
      }

      let probeOffsets = [0, 6, 7, 8, 9, 10, 11, 12, 21, 22, 23, 24, 25, 26, sharedBytes.count]
      for start in probeOffsets {
        for end in probeOffsets {
          let expected = stringSubstring(largeMultiByte, from: start, to: end)
          #if canImport(ObjectiveC)
            XCTAssertEqual(stringSubstring(bridgedLarge, from: start, to: end), expected)
          #endif
          XCTAssertEqual(stringSubstring(sharedBytes, from: start, to: end), expected)
          XCTAssertEqual(stringSubstring(buffer, from: start, to: end), expected)
          XCTAssertFalse(expected.contains("\u{FFFD}"))

          let expectedExact = stringSubstringExact(largeMultiByte, from: start, to: end)
          #if canImport(ObjectiveC)
            XCTAssertEqual(stringSubstringExact(bridgedLarge, from: start, to: end), expectedExact)
          #endif
          XCTAssertEqual(stringSubstringExact(sharedBytes, from: start, to: end), expectedExact)
          XCTAssertEqual(stringSubstringExact(buffer, from: start, to: end), expectedExact)
        }
      }
    }
  }

  func testShortSubstringsFromLargeStringAvoidFullSourceCopying() {
    let chunk = "0123456789abcdef"  // 16 bytes
    let oneMiB = String(repeating: chunk, count: 65_536)  // 1,048,576 bytes
    let reusedBytes = Array(oneMiB.utf8)
    let tailOffset = oneMiB.utf8.count - 16
    let clock = ContinuousClock()

    let elapsed = clock.measure {
      reusedBytes.withUnsafeBufferPointer { buffer in
        for step in 0..<1_000 {
          let offset = (step * 1_024) % tailOffset
          XCTAssertEqual(stringSubstring(oneMiB, from: offset, to: offset + 16), chunk)
          XCTAssertEqual(stringSubstringExact(oneMiB, from: offset, to: offset + 16), chunk)
          XCTAssertEqual(stringSubstring(oneMiB, from: tailOffset), chunk)
          XCTAssertEqual(stringSubstringExact(oneMiB, from: tailOffset), chunk)
          XCTAssertEqual(stringPrefix(oneMiB, 16), chunk)
          XCTAssertEqual(stringSubstring(reusedBytes, from: offset, to: offset + 16), chunk)
          XCTAssertEqual(stringSubstringExact(reusedBytes, from: offset, to: offset + 16), chunk)
          XCTAssertEqual(stringSubstring(buffer, from: offset, to: offset + 16), chunk)
          XCTAssertEqual(stringSubstringExact(buffer, from: offset, to: offset + 16), chunk)
        }
      }
    }
    XCTAssertLessThan(elapsed, .milliseconds(500))
  }

  // MARK: - Unicode Classification (ASCII + Plane 3 CJK Extensions)

  func testUnicodeClassificationCoversASCIIAndSupplementaryIdeographs() {
    // ASCII letters
    XCTAssertTrue(unicodeScalarIsLetter(65))   // 'A'
    XCTAssertTrue(unicodeScalarIsLetter(90))   // 'Z'
    XCTAssertTrue(unicodeScalarIsLetter(97))   // 'a'
    XCTAssertTrue(unicodeScalarIsLetter(122))  // 'z'
    XCTAssertFalse(unicodeScalarIsLetter(64))  // '@'
    XCTAssertFalse(unicodeScalarIsLetter(91))  // '['
    XCTAssertFalse(unicodeScalarIsLetter(48))  // '0'
    XCTAssertFalse(unicodeScalarIsLetter(32))  // ' '

    // ASCII digits
    XCTAssertTrue(unicodeScalarIsDigit(48))    // '0'
    XCTAssertTrue(unicodeScalarIsDigit(57))    // '9'
    XCTAssertFalse(unicodeScalarIsDigit(47))   // '/'
    XCTAssertFalse(unicodeScalarIsDigit(58))   // ':'
    XCTAssertFalse(unicodeScalarIsDigit(65))   // 'A'

    // ASCII math symbols
    XCTAssertTrue(unicodeScalarIsVisualSymbolOrNumber(0x2B))  // '+'
    XCTAssertTrue(unicodeScalarIsVisualSymbolOrNumber(0x3D))  // '='
    XCTAssertTrue(unicodeScalarIsVisualSymbolOrNumber(0x7E))  // '~'
    XCTAssertFalse(unicodeScalarIsVisualSymbolOrNumber(0x21)) // '!'
    XCTAssertFalse(unicodeScalarIsVisualSymbolOrNumber(0x20)) // ' '

    // Supplementary CJK Unified Ideographs: Ext G, Ext H, Ext I, Ext J
    XCTAssertTrue(unicodeScalarIsLetter(0x30000))  // CJK Ext G start
    XCTAssertTrue(unicodeScalarIsLetter(0x3134A))  // CJK Ext G end
    XCTAssertFalse(unicodeScalarIsLetter(0x3134B)) // Unassigned gap between Ext G & Ext H
    XCTAssertTrue(unicodeScalarIsLetter(0x31350))  // CJK Ext H start
    XCTAssertTrue(unicodeScalarIsLetter(0x323AF))  // CJK Ext H end
    XCTAssertTrue(unicodeScalarIsLetter(0x2EBF0))  // CJK Ext I start
    XCTAssertTrue(unicodeScalarIsLetter(0x2EE5D))  // CJK Ext I end
    XCTAssertTrue(unicodeScalarIsLetter(0x323B0))  // CJK Ext J start
    XCTAssertTrue(unicodeScalarIsLetter(0x33479))  // CJK Ext J end
    XCTAssertFalse(unicodeScalarIsLetter(0x3347A)) // Unassigned

    // Surrogates and emoji remain excluded appropriately.
    XCTAssertFalse(unicodeScalarIsLetter(0xD800))
    XCTAssertFalse(unicodeScalarIsGridChar(0x1F600))
    XCTAssertTrue(unicodeScalarIsGridChar(65))
    XCTAssertTrue(unicodeScalarIsGridChar(48))
    XCTAssertTrue(unicodeScalarIsGridChar(0x30000))
    XCTAssertFalse(unicodeScalarIsGridChar(0x21))
  }

  // MARK: - Strict Canonical Base64 Decoding

  func testBase64StrictDecodingRejectsMalformedAndNonCanonicalInputs() {
    // Valid canonical Base64 round trips.
    XCTAssertEqual(base64DecodeBytes(""), [])
    XCTAssertEqual(base64Decode(""), "")
    XCTAssertEqual(base64Encode("M"), "TQ==")
    XCTAssertEqual(base64DecodeBytes("TQ=="), Array("M".utf8))
    XCTAssertEqual(base64Decode("TQ=="), "M")
    XCTAssertEqual(base64Encode("Ma"), "TWE=")
    XCTAssertEqual(base64DecodeBytes("TWE="), Array("Ma".utf8))
    XCTAssertEqual(base64Decode("TWE="), "Ma")
    XCTAssertEqual(base64Encode("Man"), "TWFu")
    XCTAssertEqual(base64DecodeBytes("TWFu"), Array("Man".utf8))
    XCTAssertEqual(base64Decode("TWFu"), "Man")

    // Raw binary payload: bytes decode strictly, UTF-8 string decoding rejects invalid UTF-8.
    let binary: [UInt8] = [0x00, 0xFF, 0x80, 0xFE]
    let encodedBinary = base64EncodeBytes(binary)
    XCTAssertEqual(base64DecodeBytes(encodedBinary), binary)
    XCTAssertNil(base64Decode(encodedBinary))
    XCTAssertEqual(base64DecodeBytes("/w=="), [0xFF])
    XCTAssertNil(base64Decode("/w=="))

    // Malformed & non-canonical Base64 must return nil (never silently repair "T!Q==" into "M").
    let malformed = [
      "T!Q==",      // Illegal character inside input
      "T!==",       // Illegal character in valid-length quantum
      "TQ=!",       // Illegal trailing character
      "TQ",         // Missing padding / non-multiple of 4
      "TQ=",        // Incomplete padding
      "====",       // Padding in leading positions
      "A===",       // Invalid triple padding
      "TQ=A",       // Data after padding
      "TQ==TQ==",   // Padding before final quantum
      "TR==",       // Non-canonical trailing bits (v1 = 17, low 4 bits non-zero)
      "TWF=",       // Non-canonical trailing bits (v2 = 5, low 2 bits non-zero)
      "TQ==\n",     // Whitespace rejected in strict decoder
      " TQ==",      // Leading space rejected
      "T_Q=",       // URL-safe alphabet rejected in standard Base64 decoder
    ]
    for input in malformed {
      XCTAssertNil(base64DecodeBytes(input), "base64DecodeBytes must reject: \(input)")
      XCTAssertNil(base64Decode(input), "base64Decode must reject: \(input)")
    }
  }
}
