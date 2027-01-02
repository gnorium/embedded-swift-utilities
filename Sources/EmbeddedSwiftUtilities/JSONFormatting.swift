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
private func isScriptEndTagDelimiter(_ byte: UInt8) -> Bool {
  byte == 0x09  // TAB
    || byte == 0x0A  // LF
    || byte == 0x0C  // FF
    || byte == 0x0D  // CR (normalized to LF during HTML input preprocessing)
    || byte == 0x20  // SPACE
    || byte == 0x2F  // '/'
    || byte == 0x3E  // '>'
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
    && (i + 8 == bytes.count || isScriptEndTagDelimiter(bytes[i + 8]))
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

private func isJSStatementRegexKeyword(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Bool {
  switch end - start {
  case 2:
    return jsSliceEquals(bytes, start, end, "do")
  case 4:
    return jsSliceEquals(bytes, start, end, "else")
  default:
    return false
  }
}

private func isJSExpressionKeyword(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Bool {
  switch end - start {
  case 2:
    return jsSliceEquals(bytes, start, end, "in")
      || jsSliceEquals(bytes, start, end, "of")
  case 3:
    return jsSliceEquals(bytes, start, end, "new")
  case 4:
    return jsSliceEquals(bytes, start, end, "case")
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

private func isJSRestrictedLineTerminatorKeyword(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Bool {
  switch end - start {
  case 5:
    return jsSliceEquals(bytes, start, end, "throw")
      || jsSliceEquals(bytes, start, end, "yield")
  case 6:
    return jsSliceEquals(bytes, start, end, "return")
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
private func jsLineTerminatorLength(_ bytes: [UInt8], at i: Int) -> Int {
  let b = bytes[i]
  if b == 0x0A || b == 0x0D {
    return 1
  }
  if b == 0xE2 && i + 2 < bytes.count && bytes[i + 1] == 0x80
    && (bytes[i + 2] == 0xA8 || bytes[i + 2] == 0xA9)
  {
    return 3
  }
  return 0
}

/// Returns the UTF-8 byte length of an ECMAScript WhiteSpace or LineTerminator
/// sequence at `i` (ASCII whitespace/linebreaks, all Unicode `Zs` space separators,
/// U+FEFF ZWNBSP/BOM, and U+2028/U+2029), or `0` if `bytes[i]` does not start one.
@inline(__always)
private func jsWhitespaceOrLineTerminatorLength(_ bytes: [UInt8], at i: Int) -> Int {
  let b = bytes[i]
  if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C || b == 0x0B {
    return 1
  }
  if b < 0x80 {
    return 0
  }
  if b == 0xC2 && i + 1 < bytes.count && bytes[i + 1] == 0xA0 {  // U+00A0 NBSP
    return 2
  }
  if i + 2 < bytes.count {
    let b1 = bytes[i + 1]
    let b2 = bytes[i + 2]
    if b == 0xE1 && b1 == 0x9A && b2 == 0x80 {  // U+1680 Ogham Space Mark
      return 3
    }
    if b == 0xE2 {
      if b1 == 0x80 {
        if (b2 >= 0x80 && b2 <= 0x8A)  // U+2000..U+200A
          || b2 == 0xA8  // U+2028 Line Separator
          || b2 == 0xA9  // U+2029 Paragraph Separator
          || b2 == 0xAF  // U+202F Narrow No-Break Space
        {
          return 3
        }
      } else if b1 == 0x81 && b2 == 0x9F {  // U+205F Medium Mathematical Space
        return 3
      }
    }
    if b == 0xE3 && b1 == 0x80 && b2 == 0x80 {  // U+3000 Ideographic Space
      return 3
    }
    if b == 0xEF && b1 == 0xBB && b2 == 0xBF {  // U+FEFF ZWNBSP / BOM
      return 3
    }
  }
  return 0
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

  enum BraceKind {
    case templateExpr
    case objectLiteral
    case expressionBody
    case block
  }

  enum DelimiterKind {
    case root
    case paren(endsCondition: Bool, endsFunctionExprParams: Bool)
    case bracket
    case brace(BraceKind)
  }

  struct ScopeFrame {
    let kind: DelimiterKind
    var ternaryDepth: Int
    var pendingClassExpr: Bool
  }

  enum PendingFuncExpr {
    case none
    case afterFunction
    case afterStar
    case afterName
  }

  struct LexContext {
    var expectRegex = true
    var canStartObjectLiteral = false
    var afterDot = false
    var lastKeywordTakesParenCondition = false
    var afterRestrictedKeyword = false
    var afterExport = false
    var afterExportDefault = false
    var afterAsyncInExpression = false
    var pendingFuncExpr = PendingFuncExpr.none
    var nextBraceIsExpressionBody = false

    mutating func resetTransient() {
      afterDot = false
      lastKeywordTakesParenCondition = false
      afterRestrictedKeyword = false
      afterExport = false
      afterExportDefault = false
      afterAsyncInExpression = false
      pendingFuncExpr = .none
      nextBraceIsExpressionBody = false
    }

    mutating func endExpression() {
      expectRegex = false
      canStartObjectLiteral = false
      resetTransient()
    }

    mutating func expectExpression() {
      expectRegex = true
      canStartObjectLiteral = true
      resetTransient()
    }

    mutating func expectStatement() {
      expectRegex = true
      canStartObjectLiteral = false
      resetTransient()
    }
  }

  var result: [UInt8] = []
  result.reserveCapacity(bytes.count + 16)
  var state = LexState.code
  var ctx = LexContext()
  var frames: [ScopeFrame] = [ScopeFrame(kind: .root, ternaryDepth: 0, pendingClassExpr: false)]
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
          if bytes[i + 1] == 0x0D && i + 2 < bytes.count && bytes[i + 2] == 0x0A {
            // ES5+ CRLF LineContinuation (`\\\r\n`) consumes both CR and LF inside the string.
            result.append(b)
            result.append(0x0D)
            result.append(0x0A)
            i += 3
          } else if bytes[i + 1] == 0x3C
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
        ctx.endExpression()
      }

    case .templateText:
      if b == 0x5C {  // '\'
        if i + 1 < bytes.count {
          if bytes[i + 1] == 0x0D && i + 2 < bytes.count && bytes[i + 2] == 0x0A {
            result.append(b)
            result.append(0x0D)
            result.append(0x0A)
            i += 3
          } else if bytes[i + 1] == 0x3C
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
        frames.append(
          ScopeFrame(kind: .brace(.templateExpr), ternaryDepth: 0, pendingClassExpr: false)
        )
        state = .code
        ctx.expectExpression()
        continue
      }
      result.append(b)
      i += 1
      if b == 0x60 {  // '`'
        state = .code
        ctx.endExpression()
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
      let ltLen = jsLineTerminatorLength(bytes, at: i)
      if ltLen > 0 {
        var k = 0
        while k < ltLen {
          result.append(bytes[i + k])
          k += 1
        }
        i += ltLen
        if ctx.afterRestrictedKeyword {
          ctx.canStartObjectLiteral = false
          ctx.afterRestrictedKeyword = false
        }
        ctx.afterAsyncInExpression = false
        state = .code
        continue
      }
      result.append(b)
      i += 1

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
      let ltLen = jsLineTerminatorLength(bytes, at: i)
      if ltLen > 0 {
        var k = 0
        while k < ltLen {
          result.append(bytes[i + k])
          k += 1
        }
        i += ltLen
        if ctx.afterRestrictedKeyword {
          ctx.canStartObjectLiteral = false
          ctx.afterRestrictedKeyword = false
        }
        ctx.afterAsyncInExpression = false
        continue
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
          } else if jsLineTerminatorLength(bytes, at: i + 1) > 0 {
            result.append(b)
            i += 1
            state = .code
            ctx.endExpression()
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
      let ltLen = jsLineTerminatorLength(bytes, at: i)
      if ltLen > 0 {
        var k = 0
        while k < ltLen {
          result.append(bytes[i + k])
          k += 1
        }
        i += ltLen
        state = .code
        ctx.endExpression()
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
        ctx.endExpression()
        continue
      }
      result.append(b)
      i += 1

    case .code:
      // Whitespace preserves operator/regex expectation state; line terminators also
      // end no-LineTerminator productions after `return`/`throw`/`yield`/`async`.
      let wsLen = jsWhitespaceOrLineTerminatorLength(bytes, at: i)
      if wsLen > 0 {
        let isLineTerm = jsLineTerminatorLength(bytes, at: i) > 0
        var k = 0
        while k < wsLen {
          result.append(bytes[i + k])
          k += 1
        }
        i += wsLen
        if isLineTerm {
          if ctx.afterRestrictedKeyword {
            ctx.canStartObjectLiteral = false
            ctx.afterRestrictedKeyword = false
          }
          ctx.afterAsyncInExpression = false
        }
        continue
      }
      if b == 0x3C {  // '<'
        result.append(0x3C)
        if matchesClosingScriptTag(bytes, at: i) || matchesHTMLCommentOpen(bytes, at: i) {
          // Separate `<` operator from following `/script` regex or `!--` unary sequence.
          result.append(0x20)
        }
        i += 1
        ctx.expectExpression()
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
        if ctx.expectRegex {
          state = .regex(inCharClass: false)
          ctx.canStartObjectLiteral = false
          ctx.resetTransient()
        } else {
          ctx.expectExpression()
        }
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
        let isFuncExprParams: Bool
        switch ctx.pendingFuncExpr {
        case .none:
          isFuncExprParams = false
        case .afterFunction, .afterStar, .afterName:
          isFuncExprParams = true
        }
        frames.append(
          ScopeFrame(
            kind: .paren(
              endsCondition: ctx.lastKeywordTakesParenCondition,
              endsFunctionExprParams: isFuncExprParams
            ),
            ternaryDepth: 0,
            pendingClassExpr: false
          )
        )
        ctx.expectExpression()
        continue
      }
      if b == 0x29 {  // ')'
        result.append(b)
        i += 1
        var wasCondition = false
        var wasFuncExprParams = false
        if frames.count > 1 {
          switch frames[frames.count - 1].kind {
          case .paren(let endsCondition, let endsFunctionExprParams):
            frames.removeLast()
            wasCondition = endsCondition
            wasFuncExprParams = endsFunctionExprParams
          default:
            break
          }
        }
        ctx.expectRegex = wasCondition
        ctx.canStartObjectLiteral = false
        ctx.resetTransient()
        ctx.nextBraceIsExpressionBody = wasFuncExprParams
        continue
      }
      if b == 0x5B {  // '['
        result.append(b)
        i += 1
        frames.append(ScopeFrame(kind: .bracket, ternaryDepth: 0, pendingClassExpr: false))
        ctx.expectExpression()
        continue
      }
      if b == 0x5D {  // ']'
        result.append(b)
        i += 1
        if frames.count > 1 {
          switch frames[frames.count - 1].kind {
          case .bracket:
            frames.removeLast()
          default:
            break
          }
        }
        ctx.endExpression()
        continue
      }
      if b == 0x7B {  // '{'
        result.append(b)
        i += 1
        let braceKind: BraceKind
        if ctx.nextBraceIsExpressionBody {
          braceKind = .expressionBody
        } else if frames[frames.count - 1].pendingClassExpr {
          frames[frames.count - 1].pendingClassExpr = false
          braceKind = .expressionBody
        } else if ctx.canStartObjectLiteral {
          braceKind = .objectLiteral
        } else {
          braceKind = .block
        }
        frames.append(
          ScopeFrame(kind: .brace(braceKind), ternaryDepth: 0, pendingClassExpr: false)
        )
        ctx.expectStatement()
        continue
      }
      if b == 0x7D {  // '}'
        result.append(b)
        i += 1
        var closedBrace: BraceKind? = nil
        var idx = frames.count - 1
        while idx >= 1 {
          switch frames[idx].kind {
          case .brace(let kind):
            closedBrace = kind
            frames.removeLast(frames.count - idx)
            idx = 0
          default:
            idx -= 1
          }
        }
        if let kind = closedBrace {
          switch kind {
          case .templateExpr:
            state = .templateText
            continue
          case .objectLiteral, .expressionBody:
            ctx.endExpression()
            continue
          case .block:
            ctx.expectStatement()
            continue
          }
        }
        ctx.expectStatement()
        continue
      }
      if b == 0x3B {  // ';'
        result.append(b)
        i += 1
        frames[frames.count - 1].ternaryDepth = 0
        frames[frames.count - 1].pendingClassExpr = false
        ctx.expectStatement()
        continue
      }
      if b == 0x3D {  // '=' or '=>'
        if i + 1 < bytes.count && bytes[i + 1] == 0x3E {  // '=>'
          result.append(0x3D)
          result.append(0x3E)
          i += 2
          ctx.expectStatement()
          continue
        }
        result.append(b)
        i += 1
        ctx.expectExpression()
        continue
      }
      if b == 0x3F {  // '?', '??', or '?.'
        if i + 1 < bytes.count && bytes[i + 1] == 0x3F {  // '??'
          result.append(0x3F)
          result.append(0x3F)
          i += 2
          ctx.expectExpression()
          continue
        }
        if i + 1 < bytes.count && bytes[i + 1] == 0x2E {  // '?.'
          let isDecimal =
            i + 2 < bytes.count && bytes[i + 2] >= 0x30 && bytes[i + 2] <= 0x39
          if !isDecimal {
            result.append(0x3F)
            result.append(0x2E)
            i += 2
            ctx.endExpression()
            ctx.afterDot = true
            continue
          }
        }
        result.append(b)
        i += 1
        frames[frames.count - 1].ternaryDepth += 1
        ctx.expectExpression()
        continue
      }
      if b == 0x3A {  // ':'
        result.append(b)
        i += 1
        let topIndex = frames.count - 1
        let isExpressionColon: Bool
        if frames[topIndex].ternaryDepth > 0 {
          frames[topIndex].ternaryDepth -= 1
          isExpressionColon = true
        } else {
          switch frames[topIndex].kind {
          case .brace(.objectLiteral):
            isExpressionColon = true
          default:
            isExpressionColon = false
          }
        }
        if isExpressionColon {
          ctx.expectExpression()
        } else {
          ctx.expectStatement()
        }
        continue
      }
      if b == 0x2A {  // '*'
        result.append(b)
        i += 1
        let nextFuncExpr: PendingFuncExpr
        switch ctx.pendingFuncExpr {
        case .afterFunction:
          nextFuncExpr = .afterStar
        default:
          nextFuncExpr = .none
        }
        ctx.expectExpression()
        ctx.pendingFuncExpr = nextFuncExpr
        continue
      }
      if (b == 0x2B || b == 0x2D) && i + 1 < bytes.count && bytes[i + 1] == b {
        // Prefix `++`/`--` leaves `expectRegex` true; postfix leaves it false.
        result.append(b)
        result.append(b)
        i += 2
        ctx.canStartObjectLiteral = false
        ctx.resetTransient()
        continue
      }
      if b == 0x2E {  // '.'
        if i + 2 < bytes.count && bytes[i + 1] == 0x2E && bytes[i + 2] == 0x2E {
          result.append(0x2E)
          result.append(0x2E)
          result.append(0x2E)
          i += 3
          ctx.expectExpression()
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
          ctx.endExpression()
          continue
        }
        result.append(0x2E)
        i += 1
        ctx.endExpression()
        ctx.afterDot = true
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
        ctx.endExpression()
        continue
      }
      if isJSIdentifierStartByte(b) {
        let start = i
        result.append(b)
        i += 1
        while i < bytes.count && isJSIdentifierPartByte(bytes[i])
          && jsWhitespaceOrLineTerminatorLength(bytes, at: i) == 0
        {
          result.append(bytes[i])
          i += 1
        }
        if ctx.afterDot {
          ctx.endExpression()
        } else {
          let wasObjectLiteralPos = ctx.canStartObjectLiteral
          let wasExport = ctx.afterExport
          let wasExportDefault = ctx.afterExportDefault
          let wasAsyncExpr = ctx.afterAsyncInExpression
          let wasFuncExpr = ctx.pendingFuncExpr

          if isJSParenConditionKeyword(bytes, start, i) {
            ctx.endExpression()
            ctx.lastKeywordTakesParenCondition = true
          } else if isJSStatementRegexKeyword(bytes, start, i) {
            ctx.expectStatement()
          } else if isJSExpressionKeyword(bytes, start, i) {
            ctx.expectExpression()
            ctx.afterRestrictedKeyword = isJSRestrictedLineTerminatorKeyword(bytes, start, i)
          } else if jsSliceEquals(bytes, start, i, "export") {
            ctx.endExpression()
            ctx.afterExport = true
          } else if wasExport && jsSliceEquals(bytes, start, i, "default") {
            ctx.expectExpression()
            ctx.afterExportDefault = true
          } else if jsSliceEquals(bytes, start, i, "async") {
            ctx.endExpression()
            ctx.afterAsyncInExpression = wasObjectLiteralPos && !wasExportDefault
          } else if jsSliceEquals(bytes, start, i, "function") {
            ctx.endExpression()
            if (wasObjectLiteralPos || wasAsyncExpr) && !wasExportDefault {
              ctx.pendingFuncExpr = .afterFunction
            }
          } else if jsSliceEquals(bytes, start, i, "class") {
            ctx.endExpression()
            if wasObjectLiteralPos && !wasExportDefault {
              frames[frames.count - 1].pendingClassExpr = true
            }
          } else {
            ctx.endExpression()
            switch wasFuncExpr {
            case .afterFunction, .afterStar:
              ctx.pendingFuncExpr = .afterName
            case .none, .afterName:
              break
            }
          }
        }
        continue
      }
      result.append(b)
      i += 1
      ctx.expectExpression()
    }
  }

  return String(decoding: result, as: UTF8.self)
}
