// JSONFormattable extraction utilities for Embedded Swift (WASM)
// Simple byte-based parsing without Foundation
// /// Extract a string value for a given key from a JSONFormattable string
public func extractJSONString(_ json: String, key: String) -> String? {
  // The quoted key only; the colon and the value's opening quote are matched
  // with JSON's optional whitespace around them, so `"path": "x"`—how a
  // model writes tool arguments—is found as readily as `"path":"x"`.
  let pattern = "\"\(key)\""
  let patternBytes = Array(pattern.utf8)
  let patternCount = patternBytes.count

  // Always copy to a contiguous Array—`withContiguousStorageIfAvailable` returns
  // nil for many WASM/bridged strings (esp. large SSE chunk payloads), which used
  // to make a watch silently drop the entire transcript.
  let jsonBytes = Array(json.utf8)
  guard jsonBytes.count >= patternCount else { return nil }

  func isSpace(_ byte: UInt8) -> Bool {
    byte == 32 || byte == 9 || byte == 10 || byte == 13
  }

  // Find the key, then `:` and `"` past any whitespace.
  var startIndex = -1
  for i in 0...(jsonBytes.count - patternCount) {
    var match = true
    for j in 0..<patternCount {
      if jsonBytes[i + j] != patternBytes[j] {
        match = false
        break
      }
    }
    guard match else { continue }
    var k = i + patternCount
    while k < jsonBytes.count, isSpace(jsonBytes[k]) { k += 1 }
    guard k < jsonBytes.count, jsonBytes[k] == 58 else { continue }  // ':'
    k += 1
    while k < jsonBytes.count, isSpace(jsonBytes[k]) { k += 1 }
    guard k < jsonBytes.count, jsonBytes[k] == 34 else { continue }  // '"'
    startIndex = k + 1
    break
  }

  guard startIndex >= 0 && startIndex < jsonBytes.count else { return nil }

  // Find closing quote—honor even/odd backslash runs (\\") correctly.
  var endIndex = startIndex
  var escaped = false
  while endIndex < jsonBytes.count {
    let byte = jsonBytes[endIndex]
    if byte == 92 {  // '\'
      escaped = !escaped
    } else if byte == 34 && !escaped {  // '"'
      break
    } else {
      escaped = false
    }
    endIndex += 1
  }

  guard endIndex >= startIndex && endIndex < jsonBytes.count else { return nil }

  let valueBytes = Array(jsonBytes[startIndex..<endIndex])
  let raw = String(decoding: valueBytes, as: UTF8.self)
  return decodeJSONEscapes(raw)
}

/// Decode JSON string-body escapes (`\n`, `\"`, `\\`, `\uXXXX`, …) into real characters
/// in a single pass so escaped backslashes before `uXXXX` (`\\u0041`) stay literal `\u0041`.
/// Byte-level—Embedded Swift has no `Unicode.Scalar`.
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
      if i + 5 < bytes.count {
        let h3 = hexVal(bytes[i + 2])
        let h2 = hexVal(bytes[i + 3])
        let h1 = hexVal(bytes[i + 4])
        let h0 = hexVal(bytes[i + 5])
        if h3 >= 0 && h2 >= 0 && h1 >= 0 && h0 >= 0 {
          var codepoint = UInt32(h3) << 12 | UInt32(h2) << 8 | UInt32(h1) << 4 | UInt32(h0)
          var consumedExtra = 0
          if codepoint >= 0xD800 && codepoint <= 0xDBFF && i + 11 < bytes.count
            && bytes[i + 6] == 92 && bytes[i + 7] == 117
          {
            let l3 = hexVal(bytes[i + 8])
            let l2 = hexVal(bytes[i + 9])
            let l1 = hexVal(bytes[i + 10])
            let l0 = hexVal(bytes[i + 11])
            if l3 >= 0 && l2 >= 0 && l1 >= 0 && l0 >= 0 {
              let low = UInt32(l3) << 12 | UInt32(l2) << 8 | UInt32(l1) << 4 | UInt32(l0)
              if low >= 0xDC00 && low <= 0xDFFF {
                codepoint = 0x10000 + (codepoint - 0xD800) * 0x400 + (low - 0xDC00)
                consumedExtra = 6
              }
            }
          }
          if !(codepoint >= 0xD800 && codepoint <= 0xDFFF) {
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
            i += 6 + consumedExtra
            continue
          }
        }
      }
      result.append(92)
      result.append(117)
      i += 2
      continue
    default:
      result.append(bytes[i + 1])
    }
    i += 2
  }
  return String(decoding: result, as: UTF8.self)
}

/// Extract a numeric integer value for a given key from a JSON string (e.g. "width":123)
public func extractJSONInt(_ json: String, key: String) -> Int? {
  let utf8 = Array(json.utf8)
  let pattern = Array("\"\(key)\"".utf8)
  let patternCount = pattern.count
  guard utf8.count >= patternCount else { return nil }

  func isSpace(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 }

  for i in 0...(utf8.count - patternCount) {
    var match = true
    for j in 0..<patternCount {
      if utf8[i + j] != pattern[j] { match = false; break }
    }
    if !match { continue }

    var valStart = i + patternCount
    while valStart < utf8.count, isSpace(utf8[valStart]) { valStart += 1 }
    guard valStart < utf8.count, utf8[valStart] == 58 else { continue }  // ':'
    valStart += 1
    while valStart < utf8.count, isSpace(utf8[valStart]) { valStart += 1 }
    guard valStart < utf8.count else { return nil }
    // Parse integer (optionally negative) with overflow protection.
    var isNeg = false
    if utf8[valStart] == 45 { isNeg = true; valStart += 1 }
    guard valStart < utf8.count else { return nil }
    var acc = 0
    var pos = valStart
    while pos < utf8.count, utf8[pos] >= 48, utf8[pos] <= 57 {
      let digit = Int(utf8[pos] - 48)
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
    guard pos > valStart else { return nil }
    return acc
  }
  return nil
}

/// A JSON object's top-level fields in the order written: each key with its
/// value—a string's decoded, anything else (a number, `true`, an array, an
/// object) as written. Empty for anything that is not an object. Byte-level,
/// as the rest of this file.
public func jsonTopLevelFields(_ json: String) -> [(String, String)] {
  var fields: [(String, String)] = []
  for (key, raw) in jsonObjectMembers(json) {
    fields.append((key, jsonStringLiteral(raw) ?? raw))
  }
  return fields
}

/// A JSON object's members in the order written: each key, decoded, with its
/// value exactly as written—a string still in its quotes—so a caller can
/// tell `"[1]"` from `[1]` and descend into an object or an array. Empty for
/// anything that is not an object.
public func jsonObjectMembers(_ json: String) -> [(String, String)] {
  let bytes = Array(json.utf8)
  var i = jsonSkipSpace(bytes, 0)
  guard i < bytes.count, bytes[i] == 123 else { return [] }  // '{'
  i += 1
  var members: [(String, String)] = []
  while i < bytes.count {
    while i < bytes.count, jsonIsSpace(bytes[i]) || bytes[i] == 44 { i += 1 }  // ','
    guard i < bytes.count, bytes[i] == 34, let keyEnd = jsonStringEnd(bytes, i) else { break }
    let key = decodeJSONEscapes(String(decoding: Array(bytes[(i + 1)..<keyEnd]), as: UTF8.self))
    i = jsonSkipSpace(bytes, keyEnd + 1)
    guard i < bytes.count, bytes[i] == 58 else { break }  // ':'
    i = jsonSkipSpace(bytes, i + 1)
    guard i < bytes.count else { break }
    let end = jsonValueEnd(bytes, i)
    members.append((key, String(decoding: Array(bytes[i..<end]), as: UTF8.self)))
    i = jsonSkipSpace(bytes, end)
    if i < bytes.count, bytes[i] == 125 { break }  // '}'
  }
  return members
}

/// A JSON array's elements in order, each exactly as written—a string still
/// in its quotes. Empty for anything that is not an array, and for `[]`.
public func jsonArrayElements(_ json: String) -> [String] {
  let bytes = Array(json.utf8)
  var i = jsonSkipSpace(bytes, 0)
  guard i < bytes.count, bytes[i] == 91 else { return [] }  // '['
  i += 1
  var elements: [String] = []
  while i < bytes.count {
    while i < bytes.count, jsonIsSpace(bytes[i]) || bytes[i] == 44 { i += 1 }  // ','
    guard i < bytes.count, bytes[i] != 93 else { break }  // ']'
    let end = jsonValueEnd(bytes, i)
    guard end > i else { break }
    elements.append(String(decoding: Array(bytes[i..<end]), as: UTF8.self))
    i = end
  }
  return elements
}

/// A JSON string literal's text, quotes removed and escapes decoded; nil
/// when `raw` is not a string literal.
public func jsonStringLiteral(_ raw: String) -> String? {
  let bytes = Array(raw.utf8)
  guard bytes.count >= 2, bytes[0] == 34, bytes[bytes.count - 1] == 34 else { return nil }
  return decodeJSONEscapes(String(decoding: Array(bytes[1..<(bytes.count - 1)]), as: UTF8.self))
}

private func jsonIsSpace(_ byte: UInt8) -> Bool {
  byte == 32 || byte == 9 || byte == 10 || byte == 13
}

private func jsonSkipSpace(_ bytes: [UInt8], _ start: Int) -> Int {
  var i = start
  while i < bytes.count, jsonIsSpace(bytes[i]) { i += 1 }
  return i
}

/// The index of the closing quote of the string whose opening quote is at
/// `start`.
private func jsonStringEnd(_ bytes: [UInt8], _ start: Int) -> Int? {
  var k = start + 1
  var escaped = false
  while k < bytes.count {
    if bytes[k] == 92 { escaped = !escaped } else if bytes[k] == 34 && !escaped { return k } else { escaped = false }
    k += 1
  }
  return nil
}

/// One past the end of the value starting at `start`: a string through its
/// closing quote; a number, a literal, an array or an object up to the comma
/// or bracket that ends it at this depth, strings inside skipped whole and
/// trailing whitespace left out.
private func jsonValueEnd(_ bytes: [UInt8], _ start: Int) -> Int {
  if bytes[start] == 34 { return (jsonStringEnd(bytes, start) ?? (bytes.count - 1)) + 1 }
  var i = start
  var depth = 0
  while i < bytes.count {
    let byte = bytes[i]
    if byte == 34, let end = jsonStringEnd(bytes, i) { i = end + 1; continue }
    if byte == 91 || byte == 123 { depth += 1 }  // '[' '{'
    if byte == 93 || byte == 125 {  // ']' '}'
      if depth == 0 { break }
      depth -= 1
      if depth == 0 { i += 1; break }
    }
    if byte == 44 && depth == 0 { break }
    i += 1
  }
  var end = i
  while end > start, jsonIsSpace(bytes[end - 1]) { end -= 1 }
  return end
}
