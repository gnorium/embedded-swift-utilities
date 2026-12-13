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

/// Neutralizes case-insensitive `</script` and `<!--` sequences so JavaScript embedded inside
/// an HTML `<script>` element cannot close the element or enter script-data-escaped state.
public func scriptSafeRawJS(_ js: String) -> String {
  let bytes = Array(js.utf8)
  guard bytes.count >= 4 else { return js }
  var result: [UInt8] = []
  var changed = false
  var i = 0
  func lower(_ b: UInt8) -> UInt8 { (b >= 65 && b <= 90) ? (b + 32) : b }
  while i < bytes.count {
    if bytes[i] == 0x3C {
      if i + 7 < bytes.count && bytes[i + 1] == 0x2F
        && lower(bytes[i + 2]) == 0x73  // s
        && lower(bytes[i + 3]) == 0x63  // c
        && lower(bytes[i + 4]) == 0x72  // r
        && lower(bytes[i + 5]) == 0x69  // i
        && lower(bytes[i + 6]) == 0x70  // p
        && lower(bytes[i + 7]) == 0x74  // t
      {
        if !changed {
          changed = true
          result.reserveCapacity(bytes.count + 8)
          result.append(contentsOf: bytes[0..<i])
        }
        result.append(contentsOf: [0x3C, 0x5C, 0x2F])  // <\/
        i += 2
        continue
      }
      if i + 3 < bytes.count && bytes[i + 1] == 0x21 && bytes[i + 2] == 0x2D && bytes[i + 3] == 0x2D {
        if !changed {
          changed = true
          result.reserveCapacity(bytes.count + 8)
          result.append(contentsOf: bytes[0..<i])
        }
        result.append(contentsOf: [0x3C, 0x5C, 0x21])  // <\!
        i += 2
        continue
      }
    }
    if changed { result.append(bytes[i]) }
    i += 1
  }
  return changed ? String(decoding: result, as: UTF8.self) : js
}
