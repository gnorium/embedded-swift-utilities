// Strict RFC 8259 JSON extraction utilities for Embedded Swift (WASM).
// Iterative, byte-based parsing without Foundation or Unicode normalization.

/// Explicit failure reasons for strict RFC 8259 JSON extraction.
public enum JSONExtractionError: Error, Equatable, Sendable {
  case inputTooLarge
  case nestingTooDeep
  case unexpectedEndOfInput
  case expectedObject
  case expectedArray
  case expectedColon
  case expectedCommaOrClosingDelimiter
  case mismatchedClosingDelimiter
  case invalidStringEscape
  case unescapedControlCharacter
  case unescapedQuote
  case invalidNumber
  case invalidLiteral
  case trailingData
}

/// Default structural bounds enforced by strict JSON extraction.
public enum JSONExtractionLimits {
  public static let defaultMaxDepth = 128
  public static let defaultMaxBytes = 64 * 1024 * 1024
}

/// Extract a top-level string value for a given key from a strictly valid RFC 8259 JSON object.
/// Uses structural top-level member parsing so nested keys, string contents, or malformed JSON
/// cannot hijack or fabricate the match, without allocating `String` copies for non-matching values.
public func extractJSONString(_ json: String, key: String) -> String? {
  guard json.utf8.count <= JSONExtractionLimits.defaultMaxBytes else { return nil }
  let bytes = Array(json.utf8)
  guard case .success(let range?) = extractTopLevelMemberRange(
    bytes, key: key, maxDepth: JSONExtractionLimits.defaultMaxDepth, maxBytes: JSONExtractionLimits.defaultMaxBytes)
  else { return nil }
  let (start, end) = range
  guard end - start >= 2, bytes[start] == 34, bytes[end - 1] == 34 else { return nil }
  switch decodeStrictJSONStringSlice(bytes, start: start + 1, end: end - 1) {
  case .success(let decoded): return decoded
  case .failure: return nil
  }
}

/// Strictly decode RFC 8259 JSON string-body escapes (`\n`, `\"`, `\\`, `\uXXXX`, surrogate pairs)
/// into UTF-8 text. Rejects unescaped control characters (`U+0000...U+001F`), unescaped double
/// quotes (`"`), unknown escape sequences (`\q`), truncated `\u` escapes, and unpaired surrogates.
public func decodeStrictJSONEscapes(_ raw: String) -> String? {
  guard raw.utf8.count <= JSONExtractionLimits.defaultMaxBytes else { return nil }
  let bytes = Array(raw.utf8)
  switch decodeStrictJSONStringSlice(bytes, start: 0, end: bytes.count) {
  case .success(let decoded):
    return decoded
  case .failure:
    return nil
  }
}

/// Decode JSON string-body escapes (`\n`, `\"`, `\\`, `\uXXXX`, …) into real characters
/// in a single pass so escaped backslashes before `uXXXX` (`\\u0041`) stay literal `\u0041`.
/// Unrecognized escape sequences are preserved verbatim rather than dropping the backslash.
/// For strict RFC 8259 validation use `decodeStrictJSONEscapes(_:)` or `parseJSONStringLiteral(_:)`.
public func decodeJSONEscapes(_ raw: String) -> String {
  let bytes = Array(raw.utf8)
  var result: [UInt8] = []
  result.reserveCapacity(bytes.count)
  var i = 0
  while i < bytes.count {
    if bytes[i] != 92 {  // not '\'
      result.append(bytes[i])
      i += 1
      continue
    }
    guard i + 1 < bytes.count else {
      result.append(92)
      break
    }
    switch bytes[i + 1] {
    case 110: result.append(10)  // \n
    case 114: result.append(13)  // \r
    case 116: result.append(9)  // \t
    case 34: result.append(34)  // \"
    case 92: result.append(92)  // \\
    case 47: result.append(47)  // \/
    case 98: result.append(8)  // \b
    case 102: result.append(12)  // \f
    case 117:  // \uXXXX (and surrogate pairs) decoded directly in this single pass
      if let (codepoint, consumed) = decodeUnicodeEscapeAt(bytes, index: i, limit: bytes.count) {
        appendUTF8Scalar(codepoint, to: &result)
        i += consumed
        continue
      }
      result.append(92)
      result.append(117)
      i += 2
      continue
    default:
      result.append(92)
      result.append(bytes[i + 1])
    }
    i += 2
  }
  return String(decoding: result, as: UTF8.self)
}

/// Extract a top-level integer value for a given key from a strictly valid RFC 8259 JSON object
/// (e.g. `"width":123`). Rejects nested keys, non-integer literals (`0.95`, `1e3`), leading zeros
/// (`01`), overflows, and malformed JSON without allocating `String` copies for skipped members.
public func extractJSONInt(_ json: String, key: String) -> Int? {
  guard json.utf8.count <= JSONExtractionLimits.defaultMaxBytes else { return nil }
  let bytes = Array(json.utf8)
  guard case .success(let range?) = extractTopLevelMemberRange(
    bytes, key: key, maxDepth: JSONExtractionLimits.defaultMaxDepth, maxBytes: JSONExtractionLimits.defaultMaxBytes)
  else { return nil }
  return parseStrictJSONIntSlice(bytes, start: range.0, end: range.1)
}

private func parseStrictJSONIntSlice(_ utf8: [UInt8], start: Int, end: Int) -> Int? {
  guard start < end else { return nil }
  var pos = start
  var isNeg = false
  if utf8[pos] == 45 {  // '-'
    isNeg = true
    pos += 1
  }
  guard pos < end else { return nil }
  // RFC 8259 §6: leading zeros are forbidden ('01', '00', '-01').
  if utf8[pos] == 48 && pos + 1 < end {
    return nil
  }
  var acc = 0
  while pos < end {
    let b = utf8[pos]
    guard b >= 48 && b <= 57 else { return nil }
    let digit = Int(b - 48)
    let mul = acc.multipliedReportingOverflow(by: 10)
    guard !mul.overflow else { return nil }
    if isNeg {
      let sub = mul.partialValue.subtractingReportingOverflow(digit)
      guard !sub.overflow else { return nil }
      acc = sub.partialValue
    } else {
      let add = mul.partialValue.addingReportingOverflow(digit)
      guard !add.overflow else { return nil }
      acc = add.partialValue
    }
    pos += 1
  }
  return acc
}

/// Strictly scans a JSON object and returns the raw byte range `(start, end)` of the first
/// top-level member matching `key`, validating the entire RFC 8259 object without allocating
/// `String` copies for skipped keys or values.
private func extractTopLevelMemberRange(
  _ bytes: [UInt8],
  key targetKey: String,
  maxDepth: Int,
  maxBytes: Int
) -> Result<(Int, Int)?, JSONExtractionError> {
  guard maxBytes >= 0, bytes.count <= maxBytes else { return .failure(.inputTooLarge) }
  guard maxDepth >= 1 else { return .failure(.nestingTooDeep) }
  let targetBytes = Array(targetKey.utf8)

  var i = jsonSkipSpace(bytes, 0)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
  guard bytes[i] == 123 else { return .failure(.expectedObject) }  // '{'
  i += 1
  i = jsonSkipSpace(bytes, i)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

  if bytes[i] == 125 {  // '}'
    i = jsonSkipSpace(bytes, i + 1)
    guard i == bytes.count else { return .failure(.trailingData) }
    return .success(nil)
  }

  var matched: (Int, Int)? = nil

  while true {
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
    if bytes[i] == 93 { return .failure(.mismatchedClosingDelimiter) }
    guard bytes[i] == 34 else { return .failure(.invalidLiteral) }  // '"'

    let keyStart = i
    let keyEnd: Int
    switch validateJSONString(bytes, from: keyStart) {
    case .success(let next):
      keyEnd = next
      i = next
    case .failure(let err):
      return .failure(err)
    }

    let isMatch: Bool
    if matched == nil {
      // Fast path when the key contains no backslash escapes: compare raw UTF-8 bytes directly.
      var hasEscape = false
      var k = keyStart + 1
      let bodyEnd = keyEnd - 1
      while k < bodyEnd {
        if bytes[k] == 92 { hasEscape = true; break }
        k += 1
      }
      if !hasEscape {
        if bodyEnd - (keyStart + 1) == targetBytes.count {
          var eq = true
          for offset in 0..<targetBytes.count {
            if bytes[keyStart + 1 + offset] != targetBytes[offset] { eq = false; break }
          }
          isMatch = eq
        } else {
          isMatch = false
        }
      } else {
        switch decodeStrictJSONStringSlice(bytes, start: keyStart + 1, end: bodyEnd) {
        case .success(let decodedKey): isMatch = stringEquals(decodedKey, targetKey)
        case .failure(let err): return .failure(err)
        }
      }
    } else {
      isMatch = false
    }

    i = jsonSkipSpace(bytes, i)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
    guard bytes[i] == 58 else { return .failure(.expectedColon) }  // ':'
    i = jsonSkipSpace(bytes, i + 1)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    let valueStart = i
    let valueEnd: Int
    switch scanJSONValue(bytes, from: valueStart, initialDepth: 1, maxDepth: maxDepth) {
    case .success(let end):
      valueEnd = end
    case .failure(let err):
      return .failure(err)
    }

    if isMatch {
      matched = (valueStart, valueEnd)
    }

    i = jsonSkipSpace(bytes, valueEnd)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    if bytes[i] == 44 {  // ','
      i = jsonSkipSpace(bytes, i + 1)
      continue
    } else if bytes[i] == 125 {  // '}'
      i = jsonSkipSpace(bytes, i + 1)
      guard i == bytes.count else { return .failure(.trailingData) }
      return .success(matched)
    } else if bytes[i] == 93 {  // ']'
      return .failure(.mismatchedClosingDelimiter)
    } else {
      return .failure(.expectedCommaOrClosingDelimiter)
    }
  }
}

/// A strictly valid JSON object's top-level fields in the order written: each key with its
/// value—a string's decoded, anything else (a number, `true`, an array, an object) as written.
/// Empty for `{}` or any malformed / non-object input.
public func jsonTopLevelFields(_ json: String) -> [(String, String)] {
  guard case .success(let members) = parseJSONObjectMembers(json) else { return [] }
  var fields: [(String, String)] = []
  fields.reserveCapacity(members.count)
  for (key, raw) in members {
    fields.append((key, jsonStringLiteral(raw) ?? raw))
  }
  return fields
}

/// Strictly parses a JSON object's top-level members in written order, distinguishing an empty
/// object (`{}`) from malformed input. Enforces full RFC 8259 syntax on keys and nested values,
/// matching delimiters, complete input consumption, `maxDepth`, and `maxBytes`.
public func parseJSONObjectMembers(
  _ json: String,
  maxDepth: Int = JSONExtractionLimits.defaultMaxDepth,
  maxBytes: Int = JSONExtractionLimits.defaultMaxBytes
) -> Result<[(String, String)], JSONExtractionError> {
  guard maxBytes >= 0, json.utf8.count <= maxBytes else { return .failure(.inputTooLarge) }
  guard maxDepth >= 1 else { return .failure(.nestingTooDeep) }
  let bytes = Array(json.utf8)

  var i = jsonSkipSpace(bytes, 0)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
  guard bytes[i] == 123 else { return .failure(.expectedObject) }  // '{'
  i += 1
  i = jsonSkipSpace(bytes, i)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

  var members: [(String, String)] = []
  if bytes[i] == 125 {  // '}'
    i = jsonSkipSpace(bytes, i + 1)
    guard i == bytes.count else { return .failure(.trailingData) }
    return .success(members)
  }

  while true {
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
    if bytes[i] == 93 { return .failure(.mismatchedClosingDelimiter) }
    guard bytes[i] == 34 else { return .failure(.invalidLiteral) }  // '"'

    let key: String
    switch parseJSONString(bytes, from: i) {
    case .success(let pair):
      key = pair.0
      i = pair.1
    case .failure(let err):
      return .failure(err)
    }

    i = jsonSkipSpace(bytes, i)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
    guard bytes[i] == 58 else { return .failure(.expectedColon) }  // ':'
    i = jsonSkipSpace(bytes, i + 1)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    let valueStart = i
    let valueEnd: Int
    switch scanJSONValue(bytes, from: valueStart, initialDepth: 1, maxDepth: maxDepth) {
    case .success(let end):
      valueEnd = end
    case .failure(let err):
      return .failure(err)
    }

    members.append((key, String(decoding: bytes[valueStart..<valueEnd], as: UTF8.self)))
    i = jsonSkipSpace(bytes, valueEnd)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    if bytes[i] == 44 {  // ','
      i = jsonSkipSpace(bytes, i + 1)
      continue
    } else if bytes[i] == 125 {  // '}'
      i = jsonSkipSpace(bytes, i + 1)
      guard i == bytes.count else { return .failure(.trailingData) }
      return .success(members)
    } else if bytes[i] == 93 {  // ']'
      return .failure(.mismatchedClosingDelimiter)
    } else {
      return .failure(.expectedCommaOrClosingDelimiter)
    }
  }
}

/// A strictly valid JSON object's members in the order written: each key, decoded, with its
/// value exactly as written—a string still in its quotes—so a caller can tell `"[1]"` from `[1]`
/// and descend into an object or an array. Empty for `{}` or any malformed / non-object input.
public func jsonObjectMembers(_ json: String) -> [(String, String)] {
  switch parseJSONObjectMembers(json) {
  case .success(let members):
    return members
  case .failure:
    return []
  }
}

/// Strictly parses a JSON array's top-level elements in written order, distinguishing an empty
/// array (`[]`) from malformed input. Enforces full RFC 8259 syntax on every nested element,
/// matching delimiters, complete input consumption, `maxDepth`, and `maxBytes`.
public func parseJSONArrayElements(
  _ json: String,
  maxDepth: Int = JSONExtractionLimits.defaultMaxDepth,
  maxBytes: Int = JSONExtractionLimits.defaultMaxBytes
) -> Result<[String], JSONExtractionError> {
  guard maxBytes >= 0, json.utf8.count <= maxBytes else { return .failure(.inputTooLarge) }
  guard maxDepth >= 1 else { return .failure(.nestingTooDeep) }
  let bytes = Array(json.utf8)

  var i = jsonSkipSpace(bytes, 0)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
  guard bytes[i] == 91 else { return .failure(.expectedArray) }  // '['
  i += 1
  i = jsonSkipSpace(bytes, i)
  guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

  var elements: [String] = []
  if bytes[i] == 93 {  // ']'
    i = jsonSkipSpace(bytes, i + 1)
    guard i == bytes.count else { return .failure(.trailingData) }
    return .success(elements)
  }

  while true {
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }
    if bytes[i] == 125 { return .failure(.mismatchedClosingDelimiter) }
    if bytes[i] == 93 { return .failure(.invalidLiteral) }  // trailing comma

    let valueStart = i
    let valueEnd: Int
    switch scanJSONValue(bytes, from: valueStart, initialDepth: 1, maxDepth: maxDepth) {
    case .success(let end):
      valueEnd = end
    case .failure(let err):
      return .failure(err)
    }

    elements.append(String(decoding: bytes[valueStart..<valueEnd], as: UTF8.self))
    i = jsonSkipSpace(bytes, valueEnd)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    if bytes[i] == 44 {  // ','
      i = jsonSkipSpace(bytes, i + 1)
      continue
    } else if bytes[i] == 93 {  // ']'
      i = jsonSkipSpace(bytes, i + 1)
      guard i == bytes.count else { return .failure(.trailingData) }
      return .success(elements)
    } else if bytes[i] == 125 {  // '}'
      return .failure(.mismatchedClosingDelimiter)
    } else {
      return .failure(.expectedCommaOrClosingDelimiter)
    }
  }
}

/// A strictly valid JSON array's elements in order, each exactly as written—a string still
/// in its quotes. Empty for `[]` or any malformed / non-array input.
public func jsonArrayElements(_ json: String) -> [String] {
  switch parseJSONArrayElements(json) {
  case .success(let elements):
    return elements
  case .failure:
    return []
  }
}

/// Strictly parses a single RFC 8259 JSON string literal (`"..."`), returning its decoded text
/// or an explicit `JSONExtractionError`.
public func parseJSONStringLiteral(
  _ raw: String,
  maxBytes: Int = JSONExtractionLimits.defaultMaxBytes
) -> Result<String, JSONExtractionError> {
  guard maxBytes >= 0, raw.utf8.count <= maxBytes else { return .failure(.inputTooLarge) }
  let bytes = Array(raw.utf8)
  guard bytes.count >= 2, bytes[0] == 34 else { return .failure(.invalidLiteral) }
  switch parseJSONString(bytes, from: 0) {
  case .failure(let err):
    return .failure(err)
  case .success(let pair):
    guard pair.1 == bytes.count else { return .failure(.trailingData) }
    return .success(pair.0)
  }
}

/// A JSON string literal's text, quotes removed and escapes strictly decoded; `nil` when `raw`
/// is not a valid RFC 8259 JSON string literal.
public func jsonStringLiteral(_ raw: String) -> String? {
  switch parseJSONStringLiteral(raw) {
  case .success(let decoded):
    return decoded
  case .failure:
    return nil
  }
}

// MARK: - Internal RFC 8259 Iterative Scanner & String Decoder

private enum JSONContainerState {
  case objectExpectKeyOrEnd
  case objectExpectColon
  case objectExpectValue
  case objectExpectCommaOrEnd
  case objectExpectKey
  case arrayExpectValueOrEnd
  case arrayExpectCommaOrEnd
  case arrayExpectValue
}

@inline(__always)
private func jsonIsSpace(_ byte: UInt8) -> Bool {
  byte == 32 || byte == 9 || byte == 10 || byte == 13
}

@inline(__always)
private func jsonSkipSpace(_ bytes: [UInt8], _ start: Int) -> Int {
  var i = start
  while i < bytes.count, jsonIsSpace(bytes[i]) { i += 1 }
  return i
}

/// Parses `\uXXXX` (and optional trailing surrogate pair `\uYYYY`) starting at `bytes[index] == '\\'`.
/// Returns `(scalar, bytesConsumed)` on valid scalar (excluding lone surrogates), or `nil`.
private func decodeUnicodeEscapeAt(_ bytes: [UInt8], index i: Int, limit: Int) -> (UInt32, Int)? {
  guard i + 5 < limit, bytes[i] == 92, bytes[i + 1] == 117 else { return nil }
  let h3 = hexVal(bytes[i + 2])
  let h2 = hexVal(bytes[i + 3])
  let h1 = hexVal(bytes[i + 4])
  let h0 = hexVal(bytes[i + 5])
  guard h3 >= 0 && h2 >= 0 && h1 >= 0 && h0 >= 0 else { return nil }

  var codepoint = UInt32(h3) << 12 | UInt32(h2) << 8 | UInt32(h1) << 4 | UInt32(h0)
  if codepoint >= 0xDC00 && codepoint <= 0xDFFF {
    // Lone low surrogate is invalid.
    return nil
  }
  if codepoint >= 0xD800 && codepoint <= 0xDBFF {
    // High surrogate MUST be immediately paired with a low surrogate.
    guard i + 11 < limit, bytes[i + 6] == 92, bytes[i + 7] == 117 else { return nil }
    let l3 = hexVal(bytes[i + 8])
    let l2 = hexVal(bytes[i + 9])
    let l1 = hexVal(bytes[i + 10])
    let l0 = hexVal(bytes[i + 11])
    guard l3 >= 0 && l2 >= 0 && l1 >= 0 && l0 >= 0 else { return nil }
    let low = UInt32(l3) << 12 | UInt32(l2) << 8 | UInt32(l1) << 4 | UInt32(l0)
    guard low >= 0xDC00 && low <= 0xDFFF else { return nil }
    codepoint = 0x10000 + ((codepoint - 0xD800) << 10) + (low - 0xDC00)
    return (codepoint, 12)
  }
  return (codepoint, 6)
}

@inline(__always)
private func appendUTF8Scalar(_ codepoint: UInt32, to result: inout [UInt8]) {
  if codepoint <= 0x7F {
    result.append(UInt8(codepoint))
  } else if codepoint <= 0x7FF {
    result.append(UInt8(0xC0 | (codepoint >> 6)))
    result.append(UInt8(0x80 | (codepoint & 0x3F)))
  } else if codepoint <= 0xFFFF {
    result.append(UInt8(0xE0 | (codepoint >> 12)))
    result.append(UInt8(0x80 | ((codepoint >> 6) & 0x3F)))
    result.append(UInt8(0x80 | (codepoint & 0x3F)))
  } else if codepoint <= 0x10FFFF {
    result.append(UInt8(0xF0 | (codepoint >> 18)))
    result.append(UInt8(0x80 | ((codepoint >> 12) & 0x3F)))
    result.append(UInt8(0x80 | ((codepoint >> 6) & 0x3F)))
    result.append(UInt8(0x80 | (codepoint & 0x3F)))
  }
}

/// Strictly decodes the body of a JSON string (excluding surrounding quotes) in `start..<end`.
/// Rejects unescaped control characters (`0x00...0x1F`), unescaped double quotes (`0x22`),
/// unknown escapes, truncated `\u` escapes, and unpaired surrogates per RFC 8259 §7.
private func decodeStrictJSONStringSlice(
  _ bytes: [UInt8],
  start: Int,
  end: Int
) -> Result<String, JSONExtractionError> {
  var result: [UInt8] = []
  result.reserveCapacity(end - start)
  var i = start
  while i < end {
    let b = bytes[i]
    if b < 0x20 {
      return .failure(.unescapedControlCharacter)
    }
    if b == 0x22 {  // unescaped '"'
      return .failure(.unescapedQuote)
    }
    if b != 92 {  // not '\'
      result.append(b)
      i += 1
      continue
    }
    guard i + 1 < end else { return .failure(.invalidStringEscape) }
    switch bytes[i + 1] {
    case 34: result.append(34); i += 2  // \"
    case 92: result.append(92); i += 2  // \\
    case 47: result.append(47); i += 2  // \/
    case 98: result.append(8); i += 2  // \b
    case 102: result.append(12); i += 2  // \f
    case 110: result.append(10); i += 2  // \n
    case 114: result.append(13); i += 2  // \r
    case 116: result.append(9); i += 2  // \t
    case 117:  // \uXXXX
      guard let (codepoint, consumed) = decodeUnicodeEscapeAt(bytes, index: i, limit: end) else {
        return .failure(.invalidStringEscape)
      }
      appendUTF8Scalar(codepoint, to: &result)
      i += consumed
    default:
      return .failure(.invalidStringEscape)
    }
  }
  return .success(String(decoding: result, as: UTF8.self))
}

/// Parses and validates a JSON string starting at `bytes[start] == '"'`.
/// Returns `(decodedString, nextIndexAfterClosingQuote)`.
private func parseJSONString(
  _ bytes: [UInt8],
  from start: Int
) -> Result<(String, Int), JSONExtractionError> {
  guard start < bytes.count, bytes[start] == 34 else { return .failure(.invalidLiteral) }
  var result: [UInt8] = []
  var i = start + 1
  while i < bytes.count {
    let b = bytes[i]
    if b == 34 {  // closing '"'
      return .success((String(decoding: result, as: UTF8.self), i + 1))
    }
    if b < 0x20 {
      return .failure(.unescapedControlCharacter)
    }
    if b != 92 {
      result.append(b)
      i += 1
      continue
    }
    guard i + 1 < bytes.count else { return .failure(.unexpectedEndOfInput) }
    switch bytes[i + 1] {
    case 34: result.append(34); i += 2
    case 92: result.append(92); i += 2
    case 47: result.append(47); i += 2
    case 98: result.append(8); i += 2
    case 102: result.append(12); i += 2
    case 110: result.append(10); i += 2
    case 114: result.append(13); i += 2
    case 116: result.append(9); i += 2
    case 117:
      guard let (codepoint, consumed) = decodeUnicodeEscapeAt(bytes, index: i, limit: bytes.count) else {
        return .failure(.invalidStringEscape)
      }
      appendUTF8Scalar(codepoint, to: &result)
      i += consumed
    default:
      return .failure(.invalidStringEscape)
    }
  }
  return .failure(.unexpectedEndOfInput)
}

/// Validates a JSON string starting at `bytes[start] == '"'` without allocating the decoded string.
/// Returns index one past closing quote.
private func validateJSONString(_ bytes: [UInt8], from start: Int) -> Result<Int, JSONExtractionError> {
  var i = start + 1
  while i < bytes.count {
    let b = bytes[i]
    if b == 34 { return .success(i + 1) }
    if b < 0x20 { return .failure(.unescapedControlCharacter) }
    if b != 92 {
      i += 1
      continue
    }
    guard i + 1 < bytes.count else { return .failure(.unexpectedEndOfInput) }
    switch bytes[i + 1] {
    case 34, 92, 47, 98, 102, 110, 114, 116:
      i += 2
    case 117:
      guard let (_, consumed) = decodeUnicodeEscapeAt(bytes, index: i, limit: bytes.count) else {
        return .failure(.invalidStringEscape)
      }
      i += consumed
    default:
      return .failure(.invalidStringEscape)
    }
  }
  return .failure(.unexpectedEndOfInput)
}

/// Validates an RFC 8259 JSON number starting at `start` and returns index one past its end.
private func validateJSONNumber(_ bytes: [UInt8], from start: Int) -> Result<Int, JSONExtractionError> {
  var i = start
  if i < bytes.count && bytes[i] == 45 {  // '-'
    i += 1
  }
  guard i < bytes.count else { return .failure(.invalidNumber) }
  if bytes[i] == 48 {  // '0'
    i += 1
    // RFC 8259 §6: leading zeros are forbidden ('01', '00', '-01').
    if i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 {
      return .failure(.invalidNumber)
    }
  } else if bytes[i] >= 49 && bytes[i] <= 57 {  // '1'-'9'
    i += 1
    while i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 {
      i += 1
    }
  } else {
    return .failure(.invalidNumber)
  }

  // Optional fraction: '.' 1*DIGIT
  if i < bytes.count && bytes[i] == 46 {  // '.'
    i += 1
    guard i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 else {
      return .failure(.invalidNumber)
    }
    while i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 {
      i += 1
    }
  }

  // Optional exponent: ('e'/'E') ['+'/'-'] 1*DIGIT
  if i < bytes.count && (bytes[i] == 101 || bytes[i] == 69) {  // 'e' / 'E'
    i += 1
    if i < bytes.count && (bytes[i] == 43 || bytes[i] == 45) {  // '+' / '-'
      i += 1
    }
    guard i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 else {
      return .failure(.invalidNumber)
    }
    while i < bytes.count && bytes[i] >= 48 && bytes[i] <= 57 {
      i += 1
    }
  }

  return .success(i)
}

private func validateJSONScalar(_ bytes: [UInt8], from start: Int) -> Result<Int, JSONExtractionError> {
  guard start < bytes.count else { return .failure(.unexpectedEndOfInput) }
  let b = bytes[start]
  if b == 34 {  // '"'
    return validateJSONString(bytes, from: start)
  }
  if b == 45 || (b >= 48 && b <= 57) {  // '-' or '0'-'9'
    return validateJSONNumber(bytes, from: start)
  }
  if b == 116 {  // 't' -> true
    guard start + 3 < bytes.count,
      bytes[start + 1] == 114, bytes[start + 2] == 117, bytes[start + 3] == 101
    else { return .failure(.invalidLiteral) }
    return .success(start + 4)
  }
  if b == 102 {  // 'f' -> false
    guard start + 4 < bytes.count,
      bytes[start + 1] == 97, bytes[start + 2] == 108, bytes[start + 3] == 115, bytes[start + 4] == 101
    else { return .failure(.invalidLiteral) }
    return .success(start + 5)
  }
  if b == 110 {  // 'n' -> null
    guard start + 3 < bytes.count,
      bytes[start + 1] == 117, bytes[start + 2] == 108, bytes[start + 3] == 108
    else { return .failure(.invalidLiteral) }
    return .success(start + 4)
  }
  if b == 93 || b == 125 {
    return .failure(.mismatchedClosingDelimiter)
  }
  return .failure(.invalidLiteral)
}

/// Iteratively validates one complete RFC 8259 JSON value starting at `bytes[start]`
/// (scalar, array, or object) with bounded nesting depth and strict delimiter matching.
/// Returns the index one past the end of the value.
private func scanJSONValue(
  _ bytes: [UInt8],
  from start: Int,
  initialDepth: Int,
  maxDepth: Int
) -> Result<Int, JSONExtractionError> {
  guard start < bytes.count else { return .failure(.unexpectedEndOfInput) }
  let first = bytes[start]
  if first != 123 && first != 91 {
    return validateJSONScalar(bytes, from: start)
  }

  guard initialDepth + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
  var stack: [JSONContainerState] = [first == 123 ? .objectExpectKeyOrEnd : .arrayExpectValueOrEnd]
  var i = start + 1

  while !stack.isEmpty {
    i = jsonSkipSpace(bytes, i)
    guard i < bytes.count else { return .failure(.unexpectedEndOfInput) }

    let topIndex = stack.count - 1
    let state = stack[topIndex]
    let b = bytes[i]

    switch state {
    case .objectExpectKeyOrEnd:
      if b == 125 {  // '}'
        _ = stack.popLast()
        i += 1
      } else if b == 34 {  // '"'
        switch validateJSONString(bytes, from: i) {
        case .success(let next):
          i = next
          stack[topIndex] = .objectExpectColon
        case .failure(let err):
          return .failure(err)
        }
      } else if b == 93 {  // ']'
        return .failure(.mismatchedClosingDelimiter)
      } else {
        return .failure(.invalidLiteral)
      }

    case .objectExpectKey:
      if b == 34 {  // '"'
        switch validateJSONString(bytes, from: i) {
        case .success(let next):
          i = next
          stack[topIndex] = .objectExpectColon
        case .failure(let err):
          return .failure(err)
        }
      } else if b == 93 {
        return .failure(.mismatchedClosingDelimiter)
      } else {
        return .failure(.invalidLiteral)
      }

    case .objectExpectColon:
      guard b == 58 else { return .failure(.expectedColon) }  // ':'
      i += 1
      stack[topIndex] = .objectExpectValue

    case .objectExpectValue:
      stack[topIndex] = .objectExpectCommaOrEnd
      if b == 123 {  // '{'
        guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
        stack.append(.objectExpectKeyOrEnd)
        i += 1
      } else if b == 91 {  // '['
        guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
        stack.append(.arrayExpectValueOrEnd)
        i += 1
      } else {
        switch validateJSONScalar(bytes, from: i) {
        case .success(let next): i = next
        case .failure(let err): return .failure(err)
        }
      }

    case .objectExpectCommaOrEnd:
      if b == 44 {  // ','
        i += 1
        stack[topIndex] = .objectExpectKey
      } else if b == 125 {  // '}'
        _ = stack.popLast()
        i += 1
      } else if b == 93 {  // ']'
        return .failure(.mismatchedClosingDelimiter)
      } else {
        return .failure(.expectedCommaOrClosingDelimiter)
      }

    case .arrayExpectValueOrEnd:
      if b == 93 {  // ']'
        _ = stack.popLast()
        i += 1
      } else if b == 125 {  // '}'
        return .failure(.mismatchedClosingDelimiter)
      } else {
        stack[topIndex] = .arrayExpectCommaOrEnd
        if b == 123 {  // '{'
          guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
          stack.append(.objectExpectKeyOrEnd)
          i += 1
        } else if b == 91 {  // '['
          guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
          stack.append(.arrayExpectValueOrEnd)
          i += 1
        } else {
          switch validateJSONScalar(bytes, from: i) {
          case .success(let next): i = next
          case .failure(let err): return .failure(err)
          }
        }
      }

    case .arrayExpectValue:
      if b == 125 {  // '}'
        return .failure(.mismatchedClosingDelimiter)
      } else if b == 93 {  // ']' (trailing comma)
        return .failure(.invalidLiteral)
      } else {
        stack[topIndex] = .arrayExpectCommaOrEnd
        if b == 123 {  // '{'
          guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
          stack.append(.objectExpectKeyOrEnd)
          i += 1
        } else if b == 91 {  // '['
          guard initialDepth + stack.count + 1 <= maxDepth else { return .failure(.nestingTooDeep) }
          stack.append(.arrayExpectValueOrEnd)
          i += 1
        } else {
          switch validateJSONScalar(bytes, from: i) {
          case .success(let next): i = next
          case .failure(let err): return .failure(err)
          }
        }
      }

    case .arrayExpectCommaOrEnd:
      if b == 44 {  // ','
        i += 1
        stack[topIndex] = .arrayExpectValue
      } else if b == 93 {  // ']'
        _ = stack.popLast()
        i += 1
      } else if b == 125 {  // '}'
        return .failure(.mismatchedClosingDelimiter)
      } else {
        return .failure(.expectedCommaOrClosingDelimiter)
      }
    }
  }

  return .success(i)
}
