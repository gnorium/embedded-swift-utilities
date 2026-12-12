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
