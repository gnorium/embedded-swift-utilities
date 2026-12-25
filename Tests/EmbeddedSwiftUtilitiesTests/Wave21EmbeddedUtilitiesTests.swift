import EmbeddedSwiftUtilities
import Foundation
import XCTest

final class Wave21EmbeddedUtilitiesTests: XCTestCase {

  // MARK: - Finding #35: Pre-Allocation JSON Size Limits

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
      XCTFail(
        "Expected .failure(\(expected)) for maxBytes=\(maxBytes), got .success(\(members.count) members)",
        file: file,
        line: line
      )
    case .failure(let actual):
      XCTAssertEqual(actual, expected, file: file, line: line)
    }
  }

  func testJSONPreAllocationMaxBytesBounds() {
    // Negative maxBytes always rejects with .inputTooLarge (even for empty input).
    for neg in [-1, -100, Int.min] {
      assertObjectFailure("", expected: .inputTooLarge, maxBytes: neg)
      assertObjectFailure("{}", expected: .inputTooLarge, maxBytes: neg)
      XCTAssertEqual(parseJSONArrayElements("", maxBytes: neg), .failure(.inputTooLarge))
      XCTAssertEqual(parseJSONArrayElements("[]", maxBytes: neg), .failure(.inputTooLarge))
      XCTAssertEqual(parseJSONStringLiteral("", maxBytes: neg), .failure(.inputTooLarge))
      XCTAssertEqual(parseJSONStringLiteral("\"\"", maxBytes: neg), .failure(.inputTooLarge))
    }

    // Zero maxBytes rejects any non-empty payload with .inputTooLarge, while empty input passes
    // the size guard and fails syntax validation.
    assertObjectFailure("{}", expected: .inputTooLarge, maxBytes: 0)
    XCTAssertEqual(parseJSONArrayElements("[]", maxBytes: 0), .failure(.inputTooLarge))
    XCTAssertEqual(parseJSONStringLiteral("\"\"", maxBytes: 0), .failure(.inputTooLarge))
    assertObjectFailure("", expected: .unexpectedEndOfInput, maxBytes: 0)
    XCTAssertEqual(parseJSONArrayElements("", maxBytes: 0), .failure(.unexpectedEndOfInput))
    XCTAssertEqual(parseJSONStringLiteral("", maxBytes: 0), .failure(.invalidLiteral))

    // Small maxBytes (1 and 10) reject payloads exceeding the limit.
    assertObjectFailure("{}", expected: .inputTooLarge, maxBytes: 1)
    XCTAssertEqual(parseJSONArrayElements("[]", maxBytes: 1), .failure(.inputTooLarge))
    XCTAssertEqual(parseJSONStringLiteral("\"\"", maxBytes: 1), .failure(.inputTooLarge))
    assertObjectFailure(#"{"key":"value"}"#, expected: .inputTooLarge, maxBytes: 10)
    XCTAssertEqual(parseJSONArrayElements("[1,2,3,4,5,6]", maxBytes: 10), .failure(.inputTooLarge))
    XCTAssertEqual(parseJSONStringLiteral(#""0123456789""#, maxBytes: 10), .failure(.inputTooLarge))

    // Exact UTF-8 byte boundary (multi-byte scalar verifies byte count, not character count).
    let obj = #"{"k":"é"}"#  // 9 characters, 10 UTF-8 bytes
    XCTAssertEqual(obj.utf8.count, 10)
    assertObjectFailure(obj, expected: .inputTooLarge, maxBytes: 9)
    switch parseJSONObjectMembers(obj, maxBytes: 10) {
    case .success(let members):
      XCTAssertEqual(members.count, 1)
      XCTAssertEqual(members[0].0, "k")
      XCTAssertEqual(members[0].1, #""é""#)
    case .failure(let error):
      XCTFail("Expected exact maxBytes object parse to succeed, got \(error)")
    }

    let arr = #"["é",1]"#  // 7 characters, 8 UTF-8 bytes
    XCTAssertEqual(arr.utf8.count, 8)
    XCTAssertEqual(parseJSONArrayElements(arr, maxBytes: 7), .failure(.inputTooLarge))
    XCTAssertEqual(parseJSONArrayElements(arr, maxBytes: 8), .success([#""é""#, "1"]))

    let lit = #""é""#  // 3 characters, 4 UTF-8 bytes
    XCTAssertEqual(lit.utf8.count, 4)
    XCTAssertEqual(parseJSONStringLiteral(lit, maxBytes: 3), .failure(.inputTooLarge))
    XCTAssertEqual(parseJSONStringLiteral(lit, maxBytes: 4), .success("é"))

    // Size limit takes precedence over depth limit and rejects huge malformed payloads in O(1).
    let hugeMalformed = String(repeating: "{", count: 2_000_000)
    let clock = ContinuousClock()
    let elapsed = clock.measure {
      for limit in [-1, 0, 1, 10] {
        assertObjectFailure(hugeMalformed, expected: .inputTooLarge, maxDepth: 0, maxBytes: limit)
        XCTAssertEqual(
          parseJSONArrayElements(hugeMalformed, maxDepth: 0, maxBytes: limit),
          .failure(.inputTooLarge)
        )
        XCTAssertEqual(
          parseJSONStringLiteral(hugeMalformed, maxBytes: limit),
          .failure(.inputTooLarge)
        )
      }
    }
    XCTAssertLessThan(elapsed, .milliseconds(200))
  }

  func testJSONDefaultMaxBytesPreAllocationGuardOnConvenienceEntryPoints() {
    // Exceeding defaultMaxBytes by 1 byte must be rejected before Array(input.utf8) across
    // extractJSONString, extractJSONInt, and decodeStrictJSONEscapes.
    let oversized = String(repeating: "x", count: JSONExtractionLimits.defaultMaxBytes + 1)
    let clock = ContinuousClock()
    let elapsed = clock.measure {
      XCTAssertNil(extractJSONString(oversized, key: "k"))
      XCTAssertNil(extractJSONInt(oversized, key: "k"))
      XCTAssertNil(decodeStrictJSONEscapes(oversized))
    }
    XCTAssertLessThan(elapsed, .milliseconds(200))

    // Normal valid inputs continue to succeed.
    XCTAssertEqual(extractJSONString(#"{"k":"ok"}"#, key: "k"), "ok")
    XCTAssertEqual(extractJSONInt(#"{"k":42}"#, key: "k"), 42)
    XCTAssertEqual(decodeStrictJSONEscapes(#"hello\nworld"#), "hello\nworld")
  }

  // MARK: - Finding #36: Linear-Time KMP Byte Search Correctness

  func testKMPIndexOfAndContainsCorrectness() {
    // Empty needle semantics.
    XCTAssertEqual(stringIndexOf("", ""), 0)
    XCTAssertEqual(stringIndexOf("abc", ""), 0)
    XCTAssertTrue(stringContains("", ""))
    XCTAssertTrue(stringContains("abc", ""))

    // Empty haystack and needle longer than haystack.
    XCTAssertNil(stringIndexOf("", "a"))
    XCTAssertNil(stringIndexOf("ab", "abc"))
    XCTAssertFalse(stringContains("", "a"))
    XCTAssertFalse(stringContains("ab", "abc"))

    // Single-byte fast path.
    XCTAssertEqual(stringIndexOf("a", "a"), 0)
    XCTAssertEqual(stringIndexOf("abcabc", "a"), 0)
    XCTAssertEqual(stringIndexOf("abcabc", "b"), 1)
    XCTAssertEqual(stringIndexOf("abcabc", "c"), 2)
    XCTAssertNil(stringIndexOf("abc", "z"))

    // Overlapping prefix/suffix patterns exercising KMP LPS fallbacks.
    XCTAssertEqual(stringIndexOf("aaaaab", "aab"), 3)
    XCTAssertEqual(stringIndexOf("ababcababac", "ababac"), 5)
    XCTAssertEqual(stringIndexOf("aabaaabaaac", "aabaaac"), 4)
    XCTAssertEqual(stringIndexOf("abaaba", "aba"), 0)
    XCTAssertEqual(stringIndexOf("ababa", "baba"), 1)
    XCTAssertEqual(stringIndexOf("mississippi", "issip"), 4)
    XCTAssertEqual(stringIndexOf("mississippi", "issis"), 1)
    XCTAssertEqual(stringIndexOf("abcdef", "abcdef"), 0)
    XCTAssertNil(stringIndexOf("aaaaaaa", "aaaab"))

    // Multi-byte UTF-8 needles return UTF-8 byte offsets.
    XCTAssertEqual(stringIndexOf("aébc", "é"), 1)
    XCTAssertEqual(stringIndexOf("aébc", "b"), 3)
    XCTAssertEqual(stringIndexOf("लंगर—लंगर", "—"), 12)
    XCTAssertEqual(stringIndexOf("😀😁😂", "😁"), 4)
    XCTAssertEqual(stringIndexOf("😀😁😂", "😂"), 8)
    XCTAssertNil(stringIndexOf("café", "e"))
  }

  func testKMPCaseInsensitiveCorrectness() {
    // Empty and oversized needles.
    XCTAssertTrue(stringContainsCaseInsensitive("", ""))
    XCTAssertTrue(stringContainsCaseInsensitive("abc", ""))
    XCTAssertFalse(stringContainsCaseInsensitive("", "a"))
    XCTAssertFalse(stringContainsCaseInsensitive("ab", "ABC"))

    // Single-byte fast path and ASCII letter boundaries ('@'=64, '['=91, '`'=96, '{'=123).
    XCTAssertTrue(stringContainsCaseInsensitive("xyz", "Y"))
    XCTAssertTrue(stringContainsCaseInsensitive("XYZ", "y"))
    XCTAssertTrue(stringContainsCaseInsensitive("a", "A"))
    XCTAssertTrue(stringContainsCaseInsensitive("Z", "z"))
    XCTAssertFalse(stringContainsCaseInsensitive("xyz", "A"))
    XCTAssertFalse(stringContainsCaseInsensitive("@", "`"))
    XCTAssertFalse(stringContainsCaseInsensitive("[", "{"))

    // Overlapping mixed-case patterns exercising LPS fallback.
    XCTAssertTrue(stringContainsCaseInsensitive("aAaAb", "AAAB"))
    XCTAssertFalse(stringContainsCaseInsensitive("aAaAa", "AAAB"))
    XCTAssertTrue(stringContainsCaseInsensitive("AbAbCaBaBaC", "aBaBaC"))
    XCTAssertTrue(stringContainsCaseInsensitive("aAbAaAbAaAc", "AABAAAC"))

    // Non-ASCII bytes remain untouched (ASCII-only folding).
    XCTAssertTrue(stringContainsCaseInsensitive("CafÉ", "cafÉ"))
    XCTAssertFalse(stringContainsCaseInsensitive("CafÉ", "café"))
    XCTAssertFalse(stringContainsCaseInsensitive("café", "CAFÉ"))
    XCTAssertTrue(stringContainsCaseInsensitive("HELLO लंगर WORLD", "hello लंगर world"))
  }

  func testKMPSplitCorrectness() {
    // Empty separator and empty string.
    XCTAssertEqual(stringSplit("", separator: ""), [""])
    XCTAssertEqual(stringSplit("abc", separator: ""), ["abc"])
    XCTAssertEqual(stringSplit("", separator: ","), [""])
    XCTAssertEqual(stringSplit("", separator: "::"), [""])

    // Single-byte separator preserving leading, consecutive, and trailing empty segments.
    XCTAssertEqual(stringSplit("a,b,c", separator: ","), ["a", "b", "c"])
    XCTAssertEqual(stringSplit(",a,b,", separator: ","), ["", "a", "b", ""])
    XCTAssertEqual(stringSplit(",", separator: ","), ["", ""])
    XCTAssertEqual(stringSplit(",,", separator: ","), ["", "", ""])
    XCTAssertEqual(stringSplit("abc", separator: ","), ["abc"])

    // Overlapping multi-byte patterns consume left-to-right non-overlapping matches.
    XCTAssertEqual(stringSplit("aaaa", separator: "aa"), ["", "", ""])
    XCTAssertEqual(stringSplit("aaa", separator: "aa"), ["", "a"])
    XCTAssertEqual(stringSplit("aaaaa", separator: "aa"), ["", "", "a"])
    XCTAssertEqual(stringSplit("abaaba", separator: "aba"), ["", "", ""])
    XCTAssertEqual(stringSplit("ababa", separator: "aba"), ["", "ba"])
    XCTAssertEqual(stringSplit("xabaabax", separator: "aba"), ["x", "", "x"])
    XCTAssertEqual(stringSplit("a::b::::c::", separator: "::"), ["a", "b", "", "c", ""])
    XCTAssertEqual(stringSplit("short", separator: "longer-than-input"), ["short"])

    // Multi-byte UTF-8 separators.
    XCTAssertEqual(stringSplit("लंगर—शब्द—कोश", separator: "—"), ["लंगर", "शब्द", "कोश"])
    XCTAssertEqual(stringSplit("—a—", separator: "—"), ["", "a", ""])
    XCTAssertEqual(stringSplit("😀😁😀😁😀", separator: "😀😁"), ["", "", "😀"])
  }

  func testKMPReplaceCorrectness() {
    // Empty target, empty input, no-match, and oversized target.
    XCTAssertEqual(stringReplace("abc", "", "X"), "abc")
    XCTAssertEqual(stringReplace("", "", "X"), "")
    XCTAssertEqual(stringReplace("", "a", "X"), "")
    XCTAssertEqual(stringReplace("abc", "z", "X"), "abc")
    XCTAssertEqual(stringReplace("ab", "abc", "X"), "ab")

    // Single-byte target including empty replacement and replacement containing target.
    XCTAssertEqual(stringReplace("a-b-c", "-", "_"), "a_b_c")
    XCTAssertEqual(stringReplace("-a-", "-", ""), "a")
    XCTAssertEqual(stringReplace("aaa", "a", "aa"), "aaaaaa")

    // Overlapping multi-byte patterns consume left-to-right non-overlapping matches.
    XCTAssertEqual(stringReplace("aaaa", "aa", "X"), "XX")
    XCTAssertEqual(stringReplace("aaa", "aa", "X"), "Xa")
    XCTAssertEqual(stringReplace("abaaba", "aba", "X"), "XX")
    XCTAssertEqual(stringReplace("ababa", "aba", "X"), "Xba")
    XCTAssertEqual(stringReplace("aabaaabaaac", "aabaaac", "Z"), "aabaZ")
    XCTAssertEqual(stringReplace("xxabxxcdxx", "xx", ""), "abcd")
    XCTAssertEqual(stringReplace("xxabxx", "xx", "xxx"), "xxxabxxx")

    // Multi-byte UTF-8 targets and replacements.
    XCTAssertEqual(stringReplace("लंगर—लंगर", "—", " – "), "लंगर – लंगर")
    XCTAssertEqual(stringReplace("café café", "é", "e"), "cafe cafe")
    XCTAssertEqual(stringReplace("😀😁😀😁😀", "😀😁", "🎉"), "🎉🎉😀")
  }

  func testKMPAdversarialQuadraticRegressionCompletesInLinearTime() {
    let haystack = String(repeating: "a", count: 100_000)
    let missNeedle = String(repeating: "a", count: 9_999) + "b"
    let hitHaystack = haystack + "b"
    let upperMissNeedle = String(repeating: "A", count: 9_999) + "B"
    let upperHitHaystack = String(repeating: "a", count: 99_999) + "B"

    let clock = ContinuousClock()
    let elapsed = clock.measure {
      XCTAssertNil(stringIndexOf(haystack, missNeedle))
      XCTAssertEqual(stringIndexOf(hitHaystack, missNeedle), 90_001)

      XCTAssertFalse(stringContainsCaseInsensitive(haystack, upperMissNeedle))
      XCTAssertTrue(stringContainsCaseInsensitive(upperHitHaystack, upperMissNeedle))

      XCTAssertEqual(stringSplit(haystack, separator: missNeedle), [haystack])
      let splitHit = stringSplit(hitHaystack, separator: missNeedle)
      XCTAssertEqual(splitHit.count, 2)
      XCTAssertEqual(splitHit[0].utf8.count, 90_001)
      XCTAssertEqual(splitHit[1], "")

      XCTAssertEqual(stringReplace(haystack, missNeedle, "X"), haystack)
      let replacedHit = stringReplace(hitHaystack, missNeedle, "X")
      XCTAssertEqual(replacedHit.utf8.count, 90_002)
      XCTAssertTrue(replacedHit.hasSuffix("X"))
    }
    XCTAssertLessThan(elapsed, .seconds(1))

    // Also verify high match-count linear behavior on repeated periodic segments.
    let periodic = String(repeating: "aaab", count: 10_000)
    let periodicElapsed = clock.measure {
      let parts = stringSplit(periodic, separator: "aaab")
      XCTAssertEqual(parts.count, 10_001)
      let replaced = stringReplace(periodic, "aaab", "c")
      XCTAssertEqual(replaced.utf8.count, 10_000)
    }
    XCTAssertLessThan(periodicElapsed, .seconds(1))
  }
}
