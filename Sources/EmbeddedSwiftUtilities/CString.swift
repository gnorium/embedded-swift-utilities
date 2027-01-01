// Keep this for C interop if needed, but prefer String.utf8.count where possible
public func cStringLength(_ ptr: UnsafePointer<CChar>) -> Int {
  var length = 0
  while ptr[length] != 0 {
    length += 1
  }
  return length
}

// The byte helpers below read the UTF-8 view in place. They used to copy each
// string into an Array first, which a server render paid on every attribute,
// CSS property and class it compared (an emptiness check copied the whole
// string).

public func stringIsEmpty(_ string: String) -> Bool {
  return string.utf8.isEmpty
}

public func emptyString() -> String {
  return String(decoding: [], as: UTF8.self)
}

public func toString(_ staticString: StaticString) -> String {
  return staticString.withUTF8Buffer { buffer in
    return String(decoding: buffer, as: UTF8.self)
  }
}

/// Strictly ASCII-only lowercase conversion (`A`–`Z` → `a`–`z`, leaving non-ASCII
/// UTF-8 bytes untouched; WASM-safe, avoids Unicode normalization).
/// Intended for ASCII protocol tokens and identifiers; human-language UI controls
/// must use Unicode-aware case folding (`WebAPIs.stringCaseFold` on client or
/// precomputed NFC case-folded search keys on server).
public func stringLowercased(_ string: String) -> String {
  let utf8 = Array(string.utf8)
  var result: [UInt8] = []
  result.reserveCapacity(utf8.count)
  for byte in utf8 {
    result.append((byte >= 65 && byte <= 90) ? byte + 32 : byte)
  }
  return String(decoding: result, as: UTF8.self)
}

/// Strictly ASCII-only uppercase conversion (`a`–`z` → `A`–`Z`, leaving non-ASCII
/// UTF-8 bytes untouched; WASM-safe, avoids Unicode normalization).
/// Intended for ASCII protocol tokens and identifiers; human-language UI controls
/// must use Unicode-aware case folding (`WebAPIs.stringCaseFold` on client or
/// precomputed NFC case-folded search keys on server).
public func stringUppercased(_ string: String) -> String {
  let utf8 = Array(string.utf8)
  var result: [UInt8] = []
  result.reserveCapacity(utf8.count)
  for byte in utf8 {
    result.append((byte >= 97 && byte <= 122) ? byte - 32 : byte)
  }
  return String(decoding: result, as: UTF8.self)
}

/// ASCII-only capitalization (WASM-safe, avoids Unicode normalization)
public func stringCapitalized(_ string: String) -> String {
  let utf8 = Array(string.utf8)
  if utf8.isEmpty { return "" }

  var result = utf8
  // Capitalize first byte if it's a-z
  if result[0] >= 97 && result[0] <= 122 {
    result[0] -= 32
  }
  return String(decoding: result, as: UTF8.self)
}

/// ASCII-only Title Case for a button's label (WASM-safe): every word's
/// first letter capitalized, except a, an, the, and, or, of, to, in, on, for,
/// with, by and as after the first word ("title form" → "Title Form").
public func stringTitleCased(_ string: String) -> String {
  let small: [String] = ["a", "an", "the", "and", "or", "of", "to", "in", "on", "for", "with", "by", "as"]
  var words: [String] = []
  var index = 0
  for word in stringSplit(string, separator: " ") {
    var isSmall = false
    if index > 0 {
      for candidate in small where stringEquals(candidate, word) { isSmall = true }
    }
    words.append(isSmall ? word : stringCapitalized(word))
    index += 1
  }
  return stringJoin(words, separator: " ")
}

public func stringEquals(_ lhs: String, _ rhs: String) -> Bool {
  let l = lhs.utf8
  let r = rhs.utf8
  if l.count != r.count { return false }
  return l.elementsEqual(r)
}

public func stringEquals(_ lhs: String?, _ rhs: String?) -> Bool {
  switch (lhs, rhs) {
  case (.none, .none): return true
  case (.some(let l), .some(let r)): return stringEquals(l, r)
  default: return false
  }
}

public func stringEquals(_ string: String, _ staticString: StaticString) -> Bool {
  return staticString.withUTF8Buffer { buffer in
    let sBytes = Array(string.utf8)
    if sBytes.count != buffer.count { return false }
    for i in 0..<buffer.count {
      if sBytes[i] != buffer[i] { return false }
    }
    return true
  }
}

/// Lexicographic comparison by UTF-8 bytes (safe for ASCII strings like ISO 8601 timestamps)
public func stringLessThanOrEqual(_ lhs: String, _ rhs: String) -> Bool {
  return stringCompare(lhs, rhs) <= 0
}

/// Lexicographic comparison by UTF-8 bytes. Returns negative if lhs < rhs, 0 if equal, positive if lhs > rhs.
public func stringCompare(_ lhs: String, _ rhs: String) -> Int {
  let bytesA = Array(lhs.utf8)
  let bytesB = Array(rhs.utf8)
  let minLen = bytesA.count < bytesB.count ? bytesA.count : bytesB.count
  for i in 0..<minLen {
    if bytesA[i] != bytesB[i] {
      return Int(bytesA[i]) - Int(bytesB[i])
    }
  }
  return bytesA.count - bytesB.count
}

public func stringContains(_ haystack: String, _ needle: String) -> Bool {
  return stringIndexOf(haystack, needle) != nil
}

public func stringStartsWith(_ string: String, _ prefix: StaticString) -> Bool {
  return prefix.withUTF8Buffer { buffer in
    let s = string.utf8
    if s.count < buffer.count { return false }
    return s.prefix(buffer.count).elementsEqual(buffer)
  }
}

public func stringStartsWith(_ string: String, _ prefix: String) -> Bool {
  let s = string.utf8
  let p = prefix.utf8
  guard s.count >= p.count else { return false }
  return s.prefix(p.count).elementsEqual(p)
}

public func stringEndsWith(_ string: String, _ suffix: String) -> Bool {
  let sBytes = Array(string.utf8)
  let suffixBytes = Array(suffix.utf8)
  guard sBytes.count >= suffixBytes.count else { return false }
  let offset = sBytes.count - suffixBytes.count
  for i in 0..<suffixBytes.count {
    if sBytes[offset + i] != suffixBytes[i] { return false }
  }
  return true
}

@inline(__always)
private func isUTF8ContinuationByte(_ byte: UInt8) -> Bool {
  (byte & 0xC0) == 0x80
}

/// Decodes a UTF-8 byte range directly from borrowed contiguous storage without copying the full source.
private func decodeUTF8BufferRange(
  _ buffer: UnsafeBufferPointer<UInt8>,
  from start: Int,
  to end: Int,
  exact: Bool
) -> String? {
  let count = buffer.count
  guard start >= 0 && end <= count && start <= end else { return nil }
  if exact {
    if start < count && isUTF8ContinuationByte(buffer[start]) {
      return nil
    }
    if end < count && isUTF8ContinuationByte(buffer[end]) {
      return nil
    }
    if start == end { return "" }
    return String(decoding: UnsafeBufferPointer(rebasing: buffer[start..<end]), as: UTF8.self)
  } else {
    var safeStart = start
    while safeStart > 0 && safeStart < count && isUTF8ContinuationByte(buffer[safeStart]) {
      safeStart -= 1
    }
    var safeEnd = end
    while safeEnd > 0 && safeEnd < count && isUTF8ContinuationByte(buffer[safeEnd]) {
      safeEnd -= 1
    }
    guard safeStart < safeEnd else { return "" }
    return String(decoding: UnsafeBufferPointer(rebasing: buffer[safeStart..<safeEnd]), as: UTF8.self)
  }
}

/// Indexed `String.UTF8View` range decoder used when a `String` has inline small-string
/// or non-contiguous storage where `withContiguousStorageIfAvailable` returns `nil`.
private func decodeUTF8ViewRange(
  _ utf8: String.UTF8View,
  count: Int,
  from start: Int,
  to end: Int,
  exact: Bool
) -> String? {
  guard start >= 0 && end <= count && start <= end else { return nil }
  if exact {
    let startIndex = utf8.index(utf8.startIndex, offsetBy: start)
    if start < count && isUTF8ContinuationByte(utf8[startIndex]) {
      return nil
    }
    let endIndex =
      start == end
      ? startIndex
      : utf8.index(startIndex, offsetBy: end - start)
    if end < count && isUTF8ContinuationByte(utf8[endIndex]) {
      return nil
    }
    if startIndex == endIndex { return "" }
    return String(decoding: utf8[startIndex..<endIndex], as: UTF8.self)
  } else {
    var startIndex = utf8.index(utf8.startIndex, offsetBy: start)
    var endIndex =
      start == end
      ? startIndex
      : utf8.index(startIndex, offsetBy: end - start)
    while startIndex > utf8.startIndex && startIndex < utf8.endIndex
      && isUTF8ContinuationByte(utf8[startIndex])
    {
      startIndex = utf8.index(before: startIndex)
    }
    while endIndex > utf8.startIndex && endIndex < utf8.endIndex
      && isUTF8ContinuationByte(utf8[endIndex])
    {
      endIndex = utf8.index(before: endIndex)
    }
    guard startIndex < endIndex else { return "" }
    return String(decoding: utf8[startIndex..<endIndex], as: UTF8.self)
  }
}

/// Shared range-decoding entry point over borrowed UTF-8 storage with an indexed view fallback.
private func decodeUTF8StringRange(
  _ string: String,
  from start: Int,
  to end: Int,
  exact: Bool
) -> String? {
  let utf8 = string.utf8
  let count = utf8.count
  guard start >= 0 && end <= count && start <= end else { return nil }
  if start == 0 && end == count {
    return string
  }
  switch utf8.withContiguousStorageIfAvailable({ buffer in
    decodeUTF8BufferRange(buffer, from: start, to: end, exact: exact)
  }) {
  case .some(let decoded):
    return decoded
  case .none:
    return decodeUTF8ViewRange(utf8, count: count, from: start, to: end, exact: exact)
  }
}

/// Returns the substring from `byteOffset` to the end of `string`.
/// If `byteOffset` lands on a UTF-8 continuation byte, retreats to the scalar's leading byte
/// so a multi-byte character is never split into U+FFFD (`EF BF BD`).
public func stringSubstring(_ string: String, from byteOffset: Int) -> String {
  let count = string.utf8.count
  guard byteOffset >= 0 && byteOffset < count else { return "" }
  return decodeUTF8StringRange(string, from: byteOffset, to: count, exact: false) ?? ""
}

/// Returns the substring in `start..<end`.
/// If either offset lands on a UTF-8 continuation byte, retreats to the enclosing scalar's
/// leading byte so multi-byte characters are never split into U+FFFD (`EF BF BD`).
public func stringSubstring(_ string: String, from start: Int, to end: Int) -> String {
  decodeUTF8StringRange(string, from: start, to: end, exact: false) ?? ""
}

/// Returns the substring from `byteOffset` to the end of a reused UTF-8 byte array,
/// retreating off continuation bytes to avoid splitting a multi-byte scalar.
public func stringSubstring(_ utf8: [UInt8], from byteOffset: Int) -> String {
  guard byteOffset >= 0 && byteOffset < utf8.count else { return "" }
  return utf8.withUnsafeBufferPointer { buffer in
    decodeUTF8BufferRange(buffer, from: byteOffset, to: buffer.count, exact: false) ?? ""
  }
}

/// Returns the substring for `start..<end` from a reused UTF-8 byte array,
/// retreating off continuation bytes to avoid splitting a multi-byte scalar.
public func stringSubstring(_ utf8: [UInt8], from start: Int, to end: Int) -> String {
  utf8.withUnsafeBufferPointer { buffer in
    decodeUTF8BufferRange(buffer, from: start, to: end, exact: false) ?? ""
  }
}

/// Returns the substring from `byteOffset` to the end of a borrowed UTF-8 byte buffer,
/// retreating off continuation bytes to avoid splitting a multi-byte scalar.
public func stringSubstring(_ utf8: UnsafeBufferPointer<UInt8>, from byteOffset: Int) -> String {
  guard byteOffset >= 0 && byteOffset < utf8.count else { return "" }
  return decodeUTF8BufferRange(utf8, from: byteOffset, to: utf8.count, exact: false) ?? ""
}

/// Returns the substring for `start..<end` from a borrowed UTF-8 byte buffer,
/// retreating off continuation bytes to avoid splitting a multi-byte scalar.
public func stringSubstring(
  _ utf8: UnsafeBufferPointer<UInt8>,
  from start: Int,
  to end: Int
) -> String {
  decodeUTF8BufferRange(utf8, from: start, to: end, exact: false) ?? ""
}

/// Strict UTF-8 scalar-boundary substring from `byteOffset` to the end of `string`.
/// Returns `nil` when `byteOffset` is out of bounds or falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(_ string: String, from byteOffset: Int) -> String? {
  let count = string.utf8.count
  guard byteOffset >= 0 && byteOffset <= count else { return nil }
  return decodeUTF8StringRange(string, from: byteOffset, to: count, exact: true)
}

/// Strict UTF-8 scalar-boundary substring for `start..<end`.
/// Returns `nil` when either offset is out of bounds, `start > end`, or either offset
/// falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(_ string: String, from start: Int, to end: Int) -> String? {
  decodeUTF8StringRange(string, from: start, to: end, exact: true)
}

/// Strict UTF-8 scalar-boundary substring from `byteOffset` to the end of a reused UTF-8 byte array.
/// Returns `nil` when `byteOffset` is out of bounds or falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(_ utf8: [UInt8], from byteOffset: Int) -> String? {
  guard byteOffset >= 0 && byteOffset <= utf8.count else { return nil }
  return utf8.withUnsafeBufferPointer { buffer in
    decodeUTF8BufferRange(buffer, from: byteOffset, to: buffer.count, exact: true)
  }
}

/// Strict UTF-8 scalar-boundary substring for `start..<end` from a reused UTF-8 byte array.
/// Returns `nil` when either offset is out of bounds, `start > end`, or either offset
/// falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(_ utf8: [UInt8], from start: Int, to end: Int) -> String? {
  utf8.withUnsafeBufferPointer { buffer in
    decodeUTF8BufferRange(buffer, from: start, to: end, exact: true)
  }
}

/// Strict UTF-8 scalar-boundary substring from `byteOffset` to the end of a borrowed UTF-8 byte buffer.
/// Returns `nil` when `byteOffset` is out of bounds or falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(_ utf8: UnsafeBufferPointer<UInt8>, from byteOffset: Int) -> String? {
  guard byteOffset >= 0 && byteOffset <= utf8.count else { return nil }
  return decodeUTF8BufferRange(utf8, from: byteOffset, to: utf8.count, exact: true)
}

/// Strict UTF-8 scalar-boundary substring for `start..<end` from a borrowed UTF-8 byte buffer.
/// Returns `nil` when either offset is out of bounds, `start > end`, or either offset
/// falls inside a multi-byte UTF-8 scalar.
public func stringSubstringExact(
  _ utf8: UnsafeBufferPointer<UInt8>,
  from start: Int,
  to end: Int
) -> String? {
  decodeUTF8BufferRange(utf8, from: start, to: end, exact: true)
}

/// First at most `count` UTF-8 bytes of a string without splitting a multi-byte scalar.
public func stringPrefix(_ string: String, _ count: Int) -> String {
  guard count > 0 else { return "" }
  let total = string.utf8.count
  if count >= total { return string }
  return decodeUTF8StringRange(string, from: 0, to: count, exact: false) ?? ""
}

@inline(__always)
private func asciiFold(_ byte: UInt8) -> UInt8 {
  return (byte >= 65 && byte <= 90) ? byte + 32 : byte
}

/// Builds the Knuth–Morris–Pratt longest proper prefix-suffix (LPS) table for `pattern` in O(m).
/// For case-insensitive search, pass an already `asciiFold`-ed pattern.
private func kmpPrefixTable(_ pattern: [UInt8]) -> [Int] {
  let m = pattern.count
  var lps = [Int](repeating: 0, count: m)
  if m <= 1 { return lps }

  var length = 0
  var i = 1
  while i < m {
    if pattern[i] == pattern[length] {
      length += 1
      lps[i] = length
      i += 1
    } else if length > 0 {
      length = lps[length - 1]
    } else {
      lps[i] = 0
      i += 1
    }
  }
  return lps
}

/// Linear-time byte-pattern search (Knuth–Morris–Pratt) starting at `start` in `haystack`.
/// For `caseInsensitive == true`, `pattern` must already be ASCII-folded via `asciiFold`.
/// For `pattern.count > 1`, `lps` must be `kmpPrefixTable(pattern)`.
private func kmpSearch(
  in haystack: [UInt8],
  pattern: [UInt8],
  lps: [Int],
  from start: Int,
  caseInsensitive: Bool
) -> Int? {
  let n = haystack.count
  let m = pattern.count
  guard start >= 0, start <= n else { return nil }
  if m == 0 { return start }
  guard m <= n - start else { return nil }

  // Fast path for single-byte needles (zero LPS table access).
  if m == 1 {
    let target = pattern[0]
    var i = start
    if caseInsensitive {
      while i < n {
        if asciiFold(haystack[i]) == target { return i }
        i += 1
      }
    } else {
      while i < n {
        if haystack[i] == target { return i }
        i += 1
      }
    }
    return nil
  }

  var i = start
  var j = 0
  if caseInsensitive {
    while i < n {
      if asciiFold(haystack[i]) == pattern[j] {
        i += 1
        j += 1
        if j == m {
          return i - m
        }
      } else if j > 0 {
        j = lps[j - 1]
      } else {
        i += 1
      }
    }
  } else {
    while i < n {
      if haystack[i] == pattern[j] {
        i += 1
        j += 1
        if j == m {
          return i - m
        }
      } else if j > 0 {
        j = lps[j - 1]
      } else {
        i += 1
      }
    }
  }
  return nil
}

/// Strictly ASCII-only case-insensitive substring check (KMP linear-time search
/// folding `A`–`Z` → `a`–`z` only, leaving non-ASCII UTF-8 bytes untouched; WASM-safe).
/// Intended for ASCII protocol identifiers (HTTP/HTML/CSS/XML/MIME tokens);
/// human-language controls must match against Unicode NFC case-folded search keys
/// (`WebAPIs.stringCaseFold` on client / NFC + Unicode lowercasing on server).
public func stringContainsCaseInsensitive(_ haystack: String, _ needle: String) -> Bool {
  if needle.utf8.isEmpty { return true }
  if needle.utf8.count > haystack.utf8.count { return false }
  let hBytes = Array(haystack.utf8)
  var foldedNeedle = Array(needle.utf8)
  for i in 0..<foldedNeedle.count {
    foldedNeedle[i] = asciiFold(foldedNeedle[i])
  }
  let lps = foldedNeedle.count > 1 ? kmpPrefixTable(foldedNeedle) : []
  return kmpSearch(
    in: hBytes, pattern: foldedNeedle, lps: lps, from: 0, caseInsensitive: true
  ) != nil
}

public func stringIndexOf(_ haystack: String, _ needle: String) -> Int? {
  if needle.utf8.isEmpty { return 0 }
  if needle.utf8.count > haystack.utf8.count { return nil }
  let hBytes = Array(haystack.utf8)
  let nBytes = Array(needle.utf8)
  let lps = nBytes.count > 1 ? kmpPrefixTable(nBytes) : []
  return kmpSearch(
    in: hBytes, pattern: nBytes, lps: lps, from: 0, caseInsensitive: false
  )
}

public func stringIndexOfChar(_ string: String, _ char: CChar) -> Int? {
  let target = UInt8(bitPattern: char)
  let utf8 = Array(string.utf8)
  var index = 0
  for byte in utf8 {
    if byte == target {
      return index
    }
    index += 1
  }
  return nil
}

public func stringTrim(_ string: String) -> String {
  let utf8 = Array(string.utf8)
  if utf8.isEmpty { return "" }

  var start = 0
  while start < utf8.count {
    let ch = utf8[start]
    if ch != 32 && ch != 9 && ch != 10 && ch != 13 {
      break
    }
    start += 1
  }

  if start == utf8.count { return "" }

  var end = utf8.count - 1
  while end >= start {
    let ch = utf8[end]
    if ch != 32 && ch != 9 && ch != 10 && ch != 13 {
      break
    }
    end -= 1
  }

  let slice = utf8[start...end]
  return String(decoding: slice, as: UTF8.self)
}

public func isWhitespace(_ char: CChar) -> Bool {
  return char == 32 || char == 9 || char == 10 || char == 13
}

public func stringRepeating(_ string: String, count: Int) -> String {
  if count <= 0 { return "" }
  if count == 1 { return string }
  var buffer = StringBuffer()
  for _ in 0..<count {
    buffer.append(string)
  }
  return buffer.build()
}

public func stringSplit(_ string: String, separator: String) -> [String] {
  if separator.utf8.isEmpty { return [string] }
  if separator.utf8.count > string.utf8.count { return [string] }
  let hBytes = Array(string.utf8)
  let nBytes = Array(separator.utf8)
  let lps = nBytes.count > 1 ? kmpPrefixTable(nBytes) : []

  var results: [String] = []
  var cursor = 0
  while let match = kmpSearch(
    in: hBytes, pattern: nBytes, lps: lps, from: cursor, caseInsensitive: false
  ) {
    if match > cursor {
      results.append(String(decoding: hBytes[cursor..<match], as: UTF8.self))
    } else {
      results.append("")
    }
    cursor = match + nBytes.count
  }

  if results.isEmpty { return [string] }
  if cursor < hBytes.count {
    results.append(String(decoding: hBytes[cursor..<hBytes.count], as: UTF8.self))
  } else {
    results.append("")
  }

  return results
}

public func stringReplace(_ string: String, _ target: String, _ replacement: String) -> String {
  if target.utf8.isEmpty { return string }
  if target.utf8.count > string.utf8.count { return string }
  let hBytes = Array(string.utf8)
  let tBytes = Array(target.utf8)
  let lps = tBytes.count > 1 ? kmpPrefixTable(tBytes) : []

  guard
    let firstMatch = kmpSearch(
      in: hBytes, pattern: tBytes, lps: lps, from: 0, caseInsensitive: false
    )
  else {
    return string
  }

  let rBytes = Array(replacement.utf8)
  var result: [UInt8] = []
  result.reserveCapacity(hBytes.count)

  var cursor = 0
  var match: Int? = firstMatch
  while let m = match {
    if m > cursor {
      result.append(contentsOf: hBytes[cursor..<m])
    }
    if !rBytes.isEmpty {
      result.append(contentsOf: rBytes)
    }
    cursor = m + tBytes.count
    match = kmpSearch(
      in: hBytes, pattern: tBytes, lps: lps, from: cursor, caseInsensitive: false
    )
  }

  if cursor < hBytes.count {
    result.append(contentsOf: hBytes[cursor..<hBytes.count])
  }

  return String(decoding: result, as: UTF8.self)
}

public func stringRemovePrefix(_ string: String, _ prefix: String) -> String {
  if stringStartsWith(string, prefix) {
    return stringSubstring(string, from: prefix.utf8.count)
  }
  return string
}

public func stringRemoveSuffix(_ string: String, _ suffix: String) -> String {
  if stringEndsWith(string, suffix) {
    return stringSubstring(string, from: 0, to: string.utf8.count - suffix.utf8.count)
  }
  return string
}

/// Safe integer parsing that avoids Unicode normalization
public func parseInt(_ string: String) -> Int? {
  guard let value = parseInt64(string) else { return nil }
  return Int(exactly: value)
}

/// Safe 64-bit signed integer parsing from ASCII UTF-8 bytes with checked overflow detection.
/// Avoids Unicode normalization and preserves identical `Int64.min...Int64.max` range on 32-bit
/// wasm32 and 64-bit platforms.
public func parseInt64(_ string: String) -> Int64? {
  let utf8 = Array(string.utf8)
  if utf8.isEmpty { return nil }

  var i = 0
  var isNegative = false

  // Handle optional leading minus
  if utf8[0] == 45 {  // '-'
    isNegative = true
    i = 1
  }

  if i >= utf8.count { return nil }

  var acc: Int64 = 0
  while i < utf8.count {
    let byte = utf8[i]
    // Check if it's a digit (0-9 = 48-57)
    guard byte >= 48 && byte <= 57 else { return nil }
    let digit = Int64(byte - 48)
    let mul = acc.multipliedReportingOverflow(by: 10)
    guard !mul.overflow else { return nil }
    if isNegative {
      let sub = mul.partialValue.subtractingReportingOverflow(digit)
      guard !sub.overflow else { return nil }
      acc = sub.partialValue
    } else {
      let add = mul.partialValue.addingReportingOverflow(digit)
      guard !add.overflow else { return nil }
      acc = add.partialValue
    }
    i += 1
  }

  return acc
}

/// Convert Int to String without Unicode normalization
public func intToString(_ value: Int) -> String {
  return int64ToString(Int64(value))
}

/// Convert Int64 to String without Unicode normalization
public func int64ToString(_ value: Int64, radix: Int = 10, uppercase: Bool = false) -> String {
  if value == 0 { return "0" }
  let safeRadix = (radix >= 2 && radix <= 36) ? UInt64(radix) : 10

  let isNegative = value < 0
  var num = value.magnitude
  var digits: [UInt8] = []

  while num > 0 {
    let digit = Int(num % safeRadix)
    if digit < 10 {
      digits.append(UInt8(48 + digit))  // ASCII '0' is 48
    } else {
      let base: UInt8 = uppercase ? 65 : 97  // 'A' : 'a'
      digits.append(base + UInt8(digit - 10))
    }
    num /= safeRadix
  }

  if isNegative {
    digits.append(45)  // ASCII '-'
  }

  // Reverse the digits
  var result: [UInt8] = []
  result.reserveCapacity(digits.count)
  for i in stride(from: digits.count - 1, through: 0, by: -1) {
    result.append(digits[i])
  }

  return String(decoding: result, as: UTF8.self)
}

public func stringIsAlphanumeric(_ string: String) -> Bool {
  let bytes = Array(string.utf8)
  if bytes.count != 1 { return false }
  let b = bytes[0]
  return (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57)
}

public func stringJoin(_ parts: [String], separator: String) -> String {
  if parts.isEmpty { return "" }
  var buffer: [UInt8] = []
  let sepBytes = Array(separator.utf8)

  var j = 0
  for part in parts {
    if j > 0 {
      for b in sepBytes {
        buffer.append(b)
      }
    }
    let pBytes = Array(part.utf8)
    for b in pBytes {
      buffer.append(b)
    }
    j += 1
  }
  return String(decoding: buffer, as: UTF8.self)
}

/// Encode raw bytes as standard RFC 4648 Base64 (WASM-safe, no Foundation).
public func base64EncodeBytes(_ input: [UInt8]) -> String {
  if input.isEmpty { return "" }
  let table: [UInt8] = Array(
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
  var result: [UInt8] = []
  result.reserveCapacity((input.count + 2) / 3 * 4)
  var i = 0
  while i + 2 < input.count {
    let b0 = input[i]
    let b1 = input[i + 1]
    let b2 = input[i + 2]
    result.append(table[Int(b0 >> 2)])
    result.append(table[Int((b0 & 0x03) << 4 | b1 >> 4)])
    result.append(table[Int((b1 & 0x0F) << 2 | b2 >> 6)])
    result.append(table[Int(b2 & 0x3F)])
    i += 3
  }
  let remaining = input.count - i
  if remaining == 1 {
    let b0 = input[i]
    result.append(table[Int(b0 >> 2)])
    result.append(table[Int((b0 & 0x03) << 4)])
    result.append(61)  // '='
    result.append(61)
  } else if remaining == 2 {
    let b0 = input[i]
    let b1 = input[i + 1]
    result.append(table[Int(b0 >> 2)])
    result.append(table[Int((b0 & 0x03) << 4 | b1 >> 4)])
    result.append(table[Int((b1 & 0x0F) << 2)])
    result.append(61)  // '='
  }
  return String(decoding: result, as: UTF8.self)
}

/// Encode string UTF-8 bytes as standard RFC 4648 Base64 (WASM-safe, no Foundation).
public func base64Encode(_ string: String) -> String {
  return base64EncodeBytes(Array(string.utf8))
}

@inline(__always)
private func base64AlphabetValue(_ byte: UInt8) -> UInt8? {
  if byte >= 65 && byte <= 90 { return byte - 65 }  // A-Z
  if byte >= 97 && byte <= 122 { return byte - 97 + 26 }  // a-z
  if byte >= 48 && byte <= 57 { return byte - 48 + 52 }  // 0-9
  if byte == 43 { return 62 }  // +
  if byte == 47 { return 63 }  // /
  return nil
}

/// Strictly decode standard RFC 4648 Base64 to raw bytes with canonical padding validation.
/// Rejects illegal characters, whitespace, non-multiple-of-4 lengths, misplaced padding,
/// and non-zero canonical padding bits (RFC 4648 §3.5).
public func base64DecodeBytes(_ encoded: String) -> [UInt8]? {
  let input = Array(encoded.utf8)
  if input.isEmpty { return [] }
  guard input.count % 4 == 0 else { return nil }

  var bytes: [UInt8] = []
  bytes.reserveCapacity((input.count / 4) * 3)

  var i = 0
  while i < input.count {
    let c0 = input[i]
    let c1 = input[i + 1]
    let c2 = input[i + 2]
    let c3 = input[i + 3]
    let isLastQuantum = (i + 4 == input.count)

    guard let v0 = base64AlphabetValue(c0), let v1 = base64AlphabetValue(c1) else {
      return nil
    }

    if c2 == 61 {  // '='
      // Double padding is only valid in the final quantum with c3 == '=' and zero trailing bits.
      guard isLastQuantum && c3 == 61 else { return nil }
      guard (v1 & 0x0F) == 0 else { return nil }
      bytes.append((v0 << 2) | (v1 >> 4))
    } else if c3 == 61 {  // '='
      // Single padding is only valid in the final quantum with zero trailing 2 bits.
      guard isLastQuantum, let v2 = base64AlphabetValue(c2) else { return nil }
      guard (v2 & 0x03) == 0 else { return nil }
      bytes.append((v0 << 2) | (v1 >> 4))
      bytes.append(((v1 & 0x0F) << 4) | (v2 >> 2))
    } else {
      guard let v2 = base64AlphabetValue(c2), let v3 = base64AlphabetValue(c3) else {
        return nil
      }
      bytes.append((v0 << 2) | (v1 >> 4))
      bytes.append(((v1 & 0x0F) << 4) | (v2 >> 2))
      bytes.append(((v2 & 0x03) << 6) | v3)
    }

    i += 4
  }

  return bytes
}

/// Validates RFC 3629 UTF-8 byte sequences (rejects overlong encodings, surrogates, and > U+10FFFF).
public func isValidUTF8(_ bytes: [UInt8]) -> Bool {
  var i = 0
  while i < bytes.count {
    let b0 = bytes[i]
    if b0 <= 0x7F {
      i += 1
    } else if b0 >= 0xC2 && b0 <= 0xDF {
      guard i + 1 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      guard b1 >= 0x80 && b1 <= 0xBF else { return false }
      i += 2
    } else if b0 == 0xE0 {
      guard i + 2 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      guard b1 >= 0xA0 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF else { return false }
      i += 3
    } else if (b0 >= 0xE1 && b0 <= 0xEC) || b0 == 0xEE || b0 == 0xEF {
      guard i + 2 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      guard b1 >= 0x80 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF else { return false }
      i += 3
    } else if b0 == 0xED {
      guard i + 2 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      guard b1 >= 0x80 && b1 <= 0x9F && b2 >= 0x80 && b2 <= 0xBF else { return false }
      i += 3
    } else if b0 == 0xF0 {
      guard i + 3 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      let b3 = bytes[i + 3]
      guard b1 >= 0x90 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF && b3 >= 0x80 && b3 <= 0xBF else {
        return false
      }
      i += 4
    } else if b0 >= 0xF1 && b0 <= 0xF3 {
      guard i + 3 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      let b3 = bytes[i + 3]
      guard b1 >= 0x80 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF && b3 >= 0x80 && b3 <= 0xBF else {
        return false
      }
      i += 4
    } else if b0 == 0xF4 {
      guard i + 3 < bytes.count else { return false }
      let b1 = bytes[i + 1]
      let b2 = bytes[i + 2]
      let b3 = bytes[i + 3]
      guard b1 >= 0x80 && b1 <= 0x8F && b2 >= 0x80 && b2 <= 0xBF && b3 >= 0x80 && b3 <= 0xBF else {
        return false
      }
      i += 4
    } else {
      return false
    }
  }
  return true
}

/// Strictly decode UTF-8 bytes into a `String`, returning `nil` on invalid UTF-8 instead of
/// replacing malformed sequences with U+FFFD.
public func decodeStrictUTF8(_ bytes: [UInt8]) -> String? {
  guard isValidUTF8(bytes) else { return nil }
  return String(decoding: bytes, as: UTF8.self)
}

/// Strictly decode standard RFC 4648 Base64 to a valid UTF-8 `String` (WASM-safe, no Unicode
/// normalization). Returns `nil` for malformed Base64, non-canonical padding, or non-UTF-8 bytes.
public func base64Decode(_ encoded: String) -> String? {
  guard let bytes = base64DecodeBytes(encoded) else { return nil }
  return decodeStrictUTF8(bytes)
}

/// Convert a hex ASCII byte to its numeric value (0-15), or -1 if invalid.
public func hexVal(_ byte: UInt8) -> Int {
  if byte >= 48 && byte <= 57 { return Int(byte - 48) }  // 0-9
  if byte >= 65 && byte <= 70 { return Int(byte - 55) }  // A-F
  if byte >= 97 && byte <= 102 { return Int(byte - 87) }  // a-f
  return -1
}

/// Decodes literal \uXXXX sequences in already-decoded text.
/// Uses manual UTF-8 encoding to avoid Unicode.Scalar (unavailable in Embedded Swift).
/// Handles surrogate pairs (\uD800\uDC00 → single codepoint).
public func decodeUnicodeEscapes(_ text: String) -> String {
  let bytes = Array(text.utf8)
  guard bytes.count >= 6 else { return text }

  var result: [UInt8] = []
  result.reserveCapacity(bytes.count)
  var i = 0
  var hasEscapes = false

  while i < bytes.count {
    // Preserve escaped backslash pairs (`\\`) verbatim so `\\uXXXX` is never
    // misinterpreted as `\` + `\uXXXX`.
    if bytes[i] == 92 && i + 1 < bytes.count && bytes[i + 1] == 92 {
      result.append(92)
      result.append(92)
      i += 2
      continue
    }
    // Check for \uXXXX pattern (backslash = 92, u = 117)
    if bytes[i] == 92 && i + 5 < bytes.count && bytes[i + 1] == 117 {
      let h3 = hexVal(bytes[i + 2])
      let h2 = hexVal(bytes[i + 3])
      let h1 = hexVal(bytes[i + 4])
      let h0 = hexVal(bytes[i + 5])
      if h3 >= 0 && h2 >= 0 && h1 >= 0 && h0 >= 0 {
        var codepoint = UInt32(h3) << 12 | UInt32(h2) << 8 | UInt32(h1) << 4 | UInt32(h0)

        // Handle surrogate pairs: \uD800-\uDBFF followed by \uDC00-\uDFFF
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

        // Skip lone surrogates
        if codepoint >= 0xD800 && codepoint <= 0xDFFF {
          result.append(bytes[i])
          i += 1
          continue
        }

        // Manual UTF-8 encode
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
        hasEscapes = true
        i += 6 + consumedExtra
        continue
      }
    }
    result.append(bytes[i])
    i += 1
  }

  guard hasEscapes else { return text }
  return String(decoding: result, as: UTF8.self)
}
