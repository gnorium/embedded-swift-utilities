/// Embedded-safe number formatting (no ICU tables).

/// Convert Int to String with thousands separators without Unicode normalization.
public func formatNumberWithCommas(_ n: Int) -> String {
  if n == 0 { return "0" }
  let isNegative = n < 0
  var m = n.magnitude
  var rev: [UInt8] = []
  var count = 0
  while m > 0 {
    if count > 0 && count % 3 == 0 { rev.append(44) }  // ','
    rev.append(48 + UInt8(m % 10))
    m /= 10
    count += 1
  }
  if isNegative { rev.append(45) }  // '-'
  var out: [UInt8] = []
  out.reserveCapacity(rev.count)
  for i in stride(from: rev.count - 1, through: 0, by: -1) {
    out.append(rev[i])
  }
  return String(decoding: out, as: UTF8.self)
}
