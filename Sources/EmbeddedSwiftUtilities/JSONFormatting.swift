/// Escapes a string for inclusion in a JSON string value.
/// Handles ALL JSON-required escapes: backslash, quote, and all control characters (U+0000–U+001F).
public func jsonEscapeString(_ str: String) -> String {
  let bytes = Array(str.utf8)
  var result: [UInt8] = []
  for byte in bytes {
    switch byte {
    case 0x5C:
      result.append(0x5C)
      result.append(0x5C)  // \ → \\
    case 0x22:
      result.append(0x5C)
      result.append(0x22)  // " → \"
    case 0x0A:
      result.append(0x5C)
      result.append(0x6E)  // newline → \n
    case 0x0D:
      result.append(0x5C)
      result.append(0x72)  // CR → \r
    case 0x09:
      result.append(0x5C)
      result.append(0x74)  // tab → \t
    case 0x08:
      result.append(0x5C)
      result.append(0x62)  // backspace → \b
    case 0x0C:
      result.append(0x5C)
      result.append(0x66)  // form feed → \f
    case 0x00...0x1F:
      // Other control chars → \u00XX
      result.append(0x5C)  // \
      result.append(0x75)  // u
      result.append(0x30)  // 0
      result.append(0x30)  // 0
      let hi = byte >> 4
      let lo = byte & 0x0F
      result.append(hi < 10 ? 0x30 + hi : 0x61 + hi - 10)
      result.append(lo < 10 ? 0x30 + lo : 0x61 + lo - 10)
    default:
      result.append(byte)
    }
  }
  return String(decoding: result, as: UTF8.self)
}

/// Makes already-formatted JSON safe to embed verbatim inside an HTML `<script>`
/// element by escaping `<`, `>`, `&`, and U+2028/U+2029 as `\uXXXX` sequences.
/// Leaves ordinary JSON responses (such as TEI XML strings) untouched.
public func scriptSafeJSON(_ json: String) -> String {
  let bytes = Array(json.utf8)
  var result: [UInt8] = []
  result.reserveCapacity(bytes.count)
  var i = 0
  while i < bytes.count {
    let byte = bytes[i]
    switch byte {
    case 0x3C:  // '<' -> \u003c
      result.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, 0x33, 0x63])
      i += 1
    case 0x3E:  // '>' -> \u003e
      result.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, 0x33, 0x65])
      i += 1
    case 0x26:  // '&' -> \u0026
      result.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, 0x32, 0x36])
      i += 1
    case 0xE2 where i + 2 < bytes.count && bytes[i + 1] == 0x80 && (bytes[i + 2] == 0xA8 || bytes[i + 2] == 0xA9):
      // U+2028 (LS) -> \u2028, U+2029 (PS) -> \u2029
      result.append(contentsOf: [0x5C, 0x75, 0x32, 0x30, 0x32, bytes[i + 2] == 0xA8 ? 0x38 : 0x39])
      i += 3
    default:
      result.append(byte)
      i += 1
    }
  }
  return String(decoding: result, as: UTF8.self)
}

/// Escapes a string for inclusion inside a double-quoted CSS string literal (`"..."`),
/// neutralizing quotes, backslashes, newlines, NUL, and `<` (preventing `</style>` breakout).
public func cssEscapeString(_ str: String) -> String {
  var result: [UInt8] = []
  result.reserveCapacity(str.utf8.count)
  for byte in str.utf8 {
    switch byte {
    case 0x5C:  // '\' -> '\\'
      result.append(0x5C)
      result.append(0x5C)
    case 0x22:  // '"' -> '\"'
      result.append(0x5C)
      result.append(0x22)
    case 0x0A:  // '\n' -> '\a '
      result.append(contentsOf: [0x5C, 0x61, 0x20])
    case 0x0D:  // '\r' -> '\d '
      result.append(contentsOf: [0x5C, 0x64, 0x20])
    case 0x0C:  // '\f' -> '\c '
      result.append(contentsOf: [0x5C, 0x63, 0x20])
    case 0x00:  // NUL -> '\fffd '
      result.append(contentsOf: [0x5C, 0x66, 0x66, 0x66, 0x64, 0x20])
    case 0x3C:  // '<' -> '\3c '
      result.append(contentsOf: [0x5C, 0x33, 0x63, 0x20])
    default:
      result.append(byte)
    }
  }
  return String(decoding: result, as: UTF8.self)
}

/// Neutralizes any case-insensitive `</style` sequence so raw CSS embedded inside an HTML
/// `<style>` element cannot close the element and break out into HTML.
public func styleSafeCSS(_ css: String) -> String {
  let bytes = Array(css.utf8)
  guard bytes.count >= 7 else { return css }
  var result: [UInt8] = []
  var changed = false
  var i = 0
  func lower(_ b: UInt8) -> UInt8 { (b >= 65 && b <= 90) ? (b + 32) : b }
  while i < bytes.count {
    if bytes[i] == 0x3C && i + 6 < bytes.count && bytes[i + 1] == 0x2F
      && lower(bytes[i + 2]) == 0x73  // s
      && lower(bytes[i + 3]) == 0x74  // t
      && lower(bytes[i + 4]) == 0x79  // y
      && lower(bytes[i + 5]) == 0x6C  // l
      && lower(bytes[i + 6]) == 0x65  // e
    {
      if !changed {
        changed = true
        result.reserveCapacity(bytes.count + 8)
        result.append(contentsOf: bytes[0..<i])
      }
      // Replace `</` with `<\2f ` so HTML raw-text scanning does not see `</style`.
      result.append(contentsOf: [0x3C, 0x5C, 0x32, 0x66, 0x20])
      i += 2
      continue
    }
    if changed { result.append(bytes[i]) }
    i += 1
  }
  return changed ? String(decoding: result, as: UTF8.self) : css
}

@inline(__always)
private func scriptSafeLowerASCII(_ byte: UInt8) -> UInt8 {
  (byte >= 0x41 && byte <= 0x5A) ? (byte + 32) : byte
}

@inline(__always)
private func matchesClosingScriptTag(_ bytes: [UInt8], at i: Int) -> Bool {
  i + 7 < bytes.count
    && bytes[i] == 0x3C
    && bytes[i + 1] == 0x2F
    && scriptSafeLowerASCII(bytes[i + 2]) == 0x73  // s
    && scriptSafeLowerASCII(bytes[i + 3]) == 0x63  // c
    && scriptSafeLowerASCII(bytes[i + 4]) == 0x72  // r
    && scriptSafeLowerASCII(bytes[i + 5]) == 0x69  // i
    && scriptSafeLowerASCII(bytes[i + 6]) == 0x70  // p
    && scriptSafeLowerASCII(bytes[i + 7]) == 0x74  // t
}

@inline(__always)
private func matchesHTMLCommentOpen(_ bytes: [UInt8], at i: Int) -> Bool {
  i + 3 < bytes.count
    && bytes[i] == 0x3C
    && bytes[i + 1] == 0x21
    && bytes[i + 2] == 0x2D
    && bytes[i + 3] == 0x2D
}

private func jsSliceEquals(_ bytes: [UInt8], _ start: Int, _ end: Int, _ literal: StaticString) -> Bool {
  literal.withUTF8Buffer { buf in
    guard end - start == buf.count else { return false }
    var k = 0
    while k < buf.count {
      if bytes[start + k] != buf[k] { return false }
      k += 1
    }
    return true
  }
}

private func isJSRegexPrecedingKeyword(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Bool {
  switch end - start {
  case 2:
    return jsSliceEquals(bytes, start, end, "in")
      || jsSliceEquals(bytes, start, end, "of")
      || jsSliceEquals(bytes, start, end, "do")
  case 3:
    return jsSliceEquals(bytes, start, end, "new")
  case 4:
    return jsSliceEquals(bytes, start, end, "case")
      || jsSliceEquals(bytes, start, end, "else")
      || jsSliceEquals(bytes, start, end, "void")
  case 5:
    return jsSliceEquals(bytes, start, end, "await")
      || jsSliceEquals(bytes, start, end, "throw")
      || jsSliceEquals(bytes, start, end, "yield")
  case 6:
    return jsSliceEquals(bytes, start, end, "delete")
      || jsSliceEquals(bytes, start, end, "return")
      || jsSliceEquals(bytes, start, end, "typeof")
  case 10:
    return jsSliceEquals(bytes, start, end, "instanceof")
  default:
    return false
  }
}

private func isJSParenConditionKeyword(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Bool {
  switch end - start {
  case 2:
    return jsSliceEquals(bytes, start, end, "if")
  case 3:
    return jsSliceEquals(bytes, start, end, "for")
  case 4:
    return jsSliceEquals(bytes, start, end, "with")
  case 5:
    return jsSliceEquals(bytes, start, end, "while")
  default:
    return false
  }
}

@inline(__always)
private func isJSIdentifierStartByte(_ byte: UInt8) -> Bool {
  (byte >= 0x41 && byte <= 0x5A)
    || (byte >= 0x61 && byte <= 0x7A)
    || byte == 0x5F
    || byte == 0x24
    || byte >= 0x80
}

@inline(__always)
private func isJSIdentifierPartByte(_ byte: UInt8) -> Bool {
  isJSIdentifierStartByte(byte) || (byte >= 0x30 && byte <= 0x39)
}

/// Neutralizes case-insensitive `</script` and `<!--` sequences so JavaScript embedded inside
/// an HTML `<script>` element cannot close the element or enter script-data-escaped state,
/// using lexical-context-aware escaping so valid code expressions like `0</script/.test("script")`
/// separate `<` and `/script/` cleanly without turning valid JS into a syntax error.
public func scriptSafeRawJS(_ js: String) -> String {
  let bytes = Array(js.utf8)
  guard bytes.count >= 4 else { return js }

  var hasDanger = false
  var scan = 0
  while scan < bytes.count {
    if bytes[scan] == 0x3C
      && (matchesClosingScriptTag(bytes, at: scan) || matchesHTMLCommentOpen(bytes, at: scan))
    {
      hasDanger = true
      break
    }
    scan += 1
  }
  guard hasDanger else { return js }

  enum LexState {
    case code
    case singleString
    case doubleString
    case templateText
    case lineComment
    case blockComment
    case regex(inCharClass: Bool)
  }

  var result: [UInt8] = []
  result.reserveCapacity(bytes.count + 16)
  var state = LexState.code
  var expectRegex = true
  var afterDot = false
  var lastKeywordTakesParenCondition = false
  var parenEndsCondition: [Bool] = []
  var templateBraceDepths: [Int] = []
  var i = 0

  while i < bytes.count {
    let b = bytes[i]
    switch state {
    case .singleString, .doubleString:
      let quote: UInt8
      switch state {
      case .singleString: quote = 0x27
      default: quote = 0x22
      }
      if b == 0x5C {  // '\'
        if i + 1 < bytes.count {
          if bytes[i + 1] == 0x3C
            && (matchesClosingScriptTag(bytes, at: i + 1)
              || matchesHTMLCommentOpen(bytes, at: i + 1))
          {
            // Neutralize `\</script` and `\<!--` via `\u003c` (preserves literal `<`).
            result.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, 0x33, 0x63])
            i += 2
          } else {
            result.append(b)
            result.append(bytes[i + 1])
            i += 2
          }
        } else {
          result.append(b)
          i += 1
        }
        continue
      }
      if b == 0x3C {
        if matchesClosingScriptTag(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x2F])  // <\/
          i += 2
          continue
        }
        if matchesHTMLCommentOpen(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x21])  // <\!
          i += 2
          continue
        }
      }
      result.append(b)
      i += 1
      if b == quote || b == 0x0A || b == 0x0D {
        state = .code
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
      }

    case .templateText:
      if b == 0x5C {  // '\'
        if i + 1 < bytes.count {
          if bytes[i + 1] == 0x3C
            && (matchesClosingScriptTag(bytes, at: i + 1)
              || matchesHTMLCommentOpen(bytes, at: i + 1))
          {
            result.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, 0x33, 0x63])
            i += 2
          } else {
            result.append(b)
            result.append(bytes[i + 1])
            i += 2
          }
        } else {
          result.append(b)
          i += 1
        }
        continue
      }
      if b == 0x3C {
        if matchesClosingScriptTag(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x2F])  // <\/
          i += 2
          continue
        }
        if matchesHTMLCommentOpen(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x21])  // <\!
          i += 2
          continue
        }
      }
      if b == 0x24 && i + 1 < bytes.count && bytes[i + 1] == 0x7B {  // '${'
        result.append(0x24)
        result.append(0x7B)
        i += 2
        templateBraceDepths.append(0)
        state = .code
        expectRegex = true
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      result.append(b)
      i += 1
      if b == 0x60 {  // '`'
        state = .code
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
      }

    case .lineComment:
      if b == 0x3C {
        if matchesClosingScriptTag(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x2F])  // <\/
          i += 2
          continue
        }
        if matchesHTMLCommentOpen(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x21])  // <\!
          i += 2
          continue
        }
      }
      if b == 0xE2 && i + 2 < bytes.count && bytes[i + 1] == 0x80
        && (bytes[i + 2] == 0xA8 || bytes[i + 2] == 0xA9)
      {
        result.append(b)
        result.append(bytes[i + 1])
        result.append(bytes[i + 2])
        i += 3
        state = .code
        continue
      }
      result.append(b)
      i += 1
      if b == 0x0A || b == 0x0D {
        state = .code
      }

    case .blockComment:
      if b == 0x2A && i + 1 < bytes.count && bytes[i + 1] == 0x2F {  // '*/'
        result.append(0x2A)
        result.append(0x2F)
        i += 2
        state = .code
        continue
      }
      if b == 0x3C {
        if matchesClosingScriptTag(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x2F])  // <\/
          i += 2
          continue
        }
        if matchesHTMLCommentOpen(bytes, at: i) {
          result.append(contentsOf: [0x3C, 0x5C, 0x21])  // <\!
          i += 2
          continue
        }
      }
      result.append(b)
      i += 1

    case .regex(let inCharClass):
      if b == 0x5C {  // '\'
        if i + 1 < bytes.count {
          let next = bytes[i + 1]
          if next == 0x3C
            && (matchesClosingScriptTag(bytes, at: i + 1)
              || matchesHTMLCommentOpen(bytes, at: i + 1))
          {
            // `\x3c` is valid in all JS RegExp modes (including `/u` and `/v`).
            result.append(contentsOf: [0x5C, 0x78, 0x33, 0x63])
            i += 2
          } else if next == 0x0A || next == 0x0D {
            result.append(b)
            i += 1
            state = .code
            expectRegex = false
            afterDot = false
            lastKeywordTakesParenCondition = false
          } else {
            result.append(b)
            result.append(next)
            i += 2
          }
        } else {
          result.append(b)
          i += 1
        }
        continue
      }
      if b == 0x3C
        && (matchesClosingScriptTag(bytes, at: i) || matchesHTMLCommentOpen(bytes, at: i))
      {
        // Escape `<` as `\x3c` (valid inside and outside `[...]` and in `/u`/`/v` regexes)
        // and advance 1 byte so a closing `/` immediately after `<` still ends the regex.
        result.append(contentsOf: [0x5C, 0x78, 0x33, 0x63])
        i += 1
        continue
      }
      if b == 0x0A || b == 0x0D {
        result.append(b)
        i += 1
        state = .code
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x5B && !inCharClass {  // '['
        result.append(b)
        i += 1
        state = .regex(inCharClass: true)
        continue
      }
      if b == 0x5D && inCharClass {  // ']'
        result.append(b)
        i += 1
        state = .regex(inCharClass: false)
        continue
      }
      if b == 0x2F && !inCharClass {  // '/' closes regex literal
        result.append(b)
        i += 1
        while i < bytes.count
          && ((bytes[i] >= 0x41 && bytes[i] <= 0x5A) || (bytes[i] >= 0x61 && bytes[i] <= 0x7A))
        {
          result.append(bytes[i])
          i += 1
        }
        state = .code
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      result.append(b)
      i += 1

    case .code:
      // Whitespace preserves operator/regex expectation state.
      if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C || b == 0x0B {
        result.append(b)
        i += 1
        continue
      }
      if b == 0xC2 && i + 1 < bytes.count && bytes[i + 1] == 0xA0 {  // U+00A0
        result.append(b)
        result.append(bytes[i + 1])
        i += 2
        continue
      }
      if b == 0xE2 && i + 2 < bytes.count && bytes[i + 1] == 0x80
        && (bytes[i + 2] == 0xA8 || bytes[i + 2] == 0xA9)
      {
        result.append(b)
        result.append(bytes[i + 1])
        result.append(bytes[i + 2])
        i += 3
        continue
      }
      if b == 0xEF && i + 2 < bytes.count && bytes[i + 1] == 0xBB && bytes[i + 2] == 0xBF {
        result.append(b)
        result.append(bytes[i + 1])
        result.append(bytes[i + 2])
        i += 3
        continue
      }
      if b == 0x3C {  // '<'
        result.append(0x3C)
        if matchesClosingScriptTag(bytes, at: i) || matchesHTMLCommentOpen(bytes, at: i) {
          // Separate `<` operator from following `/script` regex or `!--` unary sequence.
          result.append(0x20)
        }
        i += 1
        expectRegex = true
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x2F {  // '/'
        if i + 1 < bytes.count && bytes[i + 1] == 0x2F {
          result.append(0x2F)
          result.append(0x2F)
          i += 2
          state = .lineComment
          continue
        }
        if i + 1 < bytes.count && bytes[i + 1] == 0x2A {
          result.append(0x2F)
          result.append(0x2A)
          i += 2
          state = .blockComment
          continue
        }
        result.append(0x2F)
        i += 1
        if expectRegex {
          state = .regex(inCharClass: false)
        } else {
          expectRegex = true
        }
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x27 {  // '\''
        result.append(b)
        i += 1
        state = .singleString
        continue
      }
      if b == 0x22 {  // '"'
        result.append(b)
        i += 1
        state = .doubleString
        continue
      }
      if b == 0x60 {  // '`'
        result.append(b)
        i += 1
        state = .templateText
        continue
      }
      if b == 0x28 {  // '('
        result.append(b)
        i += 1
        parenEndsCondition.append(lastKeywordTakesParenCondition)
        lastKeywordTakesParenCondition = false
        expectRegex = true
        afterDot = false
        continue
      }
      if b == 0x29 {  // ')'
        result.append(b)
        i += 1
        let wasCondition = parenEndsCondition.popLast() ?? false
        expectRegex = wasCondition
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x5B {  // '['
        result.append(b)
        i += 1
        expectRegex = true
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x5D {  // ']'
        result.append(b)
        i += 1
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x7B {  // '{'
        result.append(b)
        i += 1
        if !templateBraceDepths.isEmpty {
          templateBraceDepths[templateBraceDepths.count - 1] += 1
        }
        expectRegex = true
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x7D {  // '}'
        result.append(b)
        i += 1
        if !templateBraceDepths.isEmpty {
          if templateBraceDepths[templateBraceDepths.count - 1] == 0 {
            templateBraceDepths.removeLast()
            state = .templateText
            continue
          } else {
            templateBraceDepths[templateBraceDepths.count - 1] -= 1
          }
        }
        expectRegex = true
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if (b == 0x2B || b == 0x2D) && i + 1 < bytes.count && bytes[i + 1] == b {
        // Prefix `++`/`--` leaves `expectRegex` true; postfix leaves it false.
        result.append(b)
        result.append(b)
        i += 2
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if b == 0x2E {  // '.'
        if i + 2 < bytes.count && bytes[i + 1] == 0x2E && bytes[i + 2] == 0x2E {
          result.append(0x2E)
          result.append(0x2E)
          result.append(0x2E)
          i += 3
          expectRegex = true
          afterDot = false
          lastKeywordTakesParenCondition = false
          continue
        }
        if i + 1 < bytes.count && bytes[i + 1] >= 0x30 && bytes[i + 1] <= 0x39 {
          result.append(0x2E)
          i += 1
          while i < bytes.count {
            let c = bytes[i]
            if (c >= 0x30 && c <= 0x39) || c == 0x5F {
              result.append(c)
              i += 1
            } else if (c == 0x65 || c == 0x45) {
              result.append(c)
              i += 1
              if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) {
                result.append(bytes[i])
                i += 1
              }
            } else {
              break
            }
          }
          expectRegex = false
          afterDot = false
          lastKeywordTakesParenCondition = false
          continue
        }
        result.append(0x2E)
        i += 1
        expectRegex = false
        afterDot = true
        lastKeywordTakesParenCondition = false
        continue
      }
      if b >= 0x30 && b <= 0x39 {  // numeric literal
        let isHex =
          b == 0x30 && i + 1 < bytes.count && (bytes[i + 1] == 0x78 || bytes[i + 1] == 0x58)
        result.append(b)
        i += 1
        while i < bytes.count {
          let c = bytes[i]
          if (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x7A)
            || (c >= 0x41 && c <= 0x5A) || c == 0x5F
          {
            result.append(c)
            i += 1
            if !isHex && (c == 0x65 || c == 0x45) && i < bytes.count
              && (bytes[i] == 0x2B || bytes[i] == 0x2D)
            {
              result.append(bytes[i])
              i += 1
            }
          } else {
            break
          }
        }
        expectRegex = false
        afterDot = false
        lastKeywordTakesParenCondition = false
        continue
      }
      if isJSIdentifierStartByte(b) {
        let start = i
        result.append(b)
        i += 1
        while i < bytes.count && isJSIdentifierPartByte(bytes[i]) {
          result.append(bytes[i])
          i += 1
        }
        if afterDot {
          expectRegex = false
          lastKeywordTakesParenCondition = false
        } else if isJSParenConditionKeyword(bytes, start, i) {
          expectRegex = false
          lastKeywordTakesParenCondition = true
        } else if isJSRegexPrecedingKeyword(bytes, start, i) {
          expectRegex = true
          lastKeywordTakesParenCondition = false
        } else {
          expectRegex = false
          lastKeywordTakesParenCondition = false
        }
        afterDot = false
        continue
      }
      result.append(b)
      i += 1
      expectRegex = true
      afterDot = false
      lastKeywordTakesParenCondition = false
    }
  }

  return String(decoding: result, as: UTF8.self)
}
