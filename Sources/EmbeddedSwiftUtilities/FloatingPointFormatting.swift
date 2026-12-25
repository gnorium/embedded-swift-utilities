// Embedded-Swift / WASM-safe exact IEEE 754 Double formatting (Burger–Dybvig Dragon4)
// and exact IEEE 754 decimal-to-Double parsing.
// Uses pure base-2^32 unsigned integer arithmetic with zero Foundation, zero stdlib
// String(Double) / strtod, and zero Unicode normalization dependencies.

/// Convert a `Double` to its shortest exact round-trip decimal representation.
/// Non-finite values serialize explicitly as `"NaN"`, `"Infinity"`, or `"-Infinity"`.
public func doubleToString(_ value: Double) -> String {
  if value.isNaN { return "NaN" }
  if value.isInfinite { return value.sign == .minus ? "-Infinity" : "Infinity" }
  return formatFiniteDoubleExact(value)
}

/// Format a `Double` as an RFC 8259 JSON number preserving exact IEEE 754 round-trip
/// precision for every finite value. Non-finite values (`NaN`, `±Infinity`) serialize as `"null"`.
public func jsonDoubleToString(_ value: Double) -> String {
  guard value.isFinite else { return "null" }
  return formatFiniteDoubleExact(value)
}

/// Convert a decimal string to a finite `Double` with exact IEEE 754 round-to-nearest-even
/// rounding, without using stdlib `strtod` (unavailable/unstable in Embedded Swift).
/// Supports optional sign (`+`/`-`), decimal point, and scientific notation (`e`/`E` exponent).
/// Returns `nil` for malformed inputs or values that overflow past `Double.greatestFiniteMagnitude`.
public func parseDouble(_ str: String) -> Double? {
  let bytes = Array(str.utf8)
  if bytes.isEmpty { return nil }

  var i = 0
  var isNegative = false
  if bytes[0] == 45 {  // '-'
    isNegative = true
    i = 1
  } else if bytes[0] == 43 {  // '+'
    i = 1
  }

  // Every binary64 midpoint has at most 768 significant decimal digits; keeping
  // 770 digits plus a sticky flag preserves exact ordering against all midpoints.
  let maxSigDigits = 770
  let expClamp: Int64 = 1_000_000_000_000
  var sigDigits: [UInt8] = []
  sigDigits.reserveCapacity(32)
  var truncatedNonZero = false
  var decExp: Int64 = 0
  var hasSeenDecimal = false
  var hasDigits = false
  var explicitExp: Int64 = 0

  while i < bytes.count {
    let byte = bytes[i]
    if byte == 46 {  // '.'
      if hasSeenDecimal { return nil }
      hasSeenDecimal = true
    } else if byte >= 48 && byte <= 57 {  // '0'-'9'
      hasDigits = true
      let d = byte - 48
      if !hasSeenDecimal {
        if sigDigits.isEmpty && d == 0 {
          // Leading integer zero: does not contribute to significant digits or exponent.
        } else if sigDigits.count < maxSigDigits {
          sigDigits.append(d)
        } else {
          if decExp < expClamp { decExp += 1 }
          if d != 0 { truncatedNonZero = true }
        }
      } else {
        if sigDigits.isEmpty && d == 0 {
          if decExp > -expClamp { decExp -= 1 }
        } else if sigDigits.count < maxSigDigits {
          sigDigits.append(d)
          if decExp > -expClamp { decExp -= 1 }
        } else {
          if d != 0 { truncatedNonZero = true }
        }
      }
    } else if byte == 101 || byte == 69 {  // 'e' or 'E'
      guard hasDigits else { return nil }
      i += 1
      var expNegative = false
      if i < bytes.count && (bytes[i] == 45 || bytes[i] == 43) {
        expNegative = bytes[i] == 45
        i += 1
      }
      var hasExpDigits = false
      var expMagnitude: Int64 = 0
      while i < bytes.count {
        let eb = bytes[i]
        guard eb >= 48 && eb <= 57 else { return nil }
        hasExpDigits = true
        if expMagnitude < expClamp {
          expMagnitude = expMagnitude * 10 + Int64(eb - 48)
        }
        i += 1
      }
      guard hasExpDigits else { return nil }
      explicitExp = expNegative ? -expMagnitude : expMagnitude
      break
    } else {
      return nil
    }
    i += 1
  }

  guard hasDigits else { return nil }
  let signBit: UInt64 = isNegative ? (UInt64(1) << 63) : 0

  // Exact zero regardless of exponent magnitude.
  if sigDigits.isEmpty {
    return Double(bitPattern: signBit)
  }

  if truncatedNonZero {
    // Append a sticky digit '1' so the rational value stays strictly above any
    // midpoint matching the first 770 digits.
    sigDigits.append(1)
    decExp -= 1
  } else {
    // Trim trailing zeros to keep BigUInt small and cancel huge-mantissa + negative-exponent forms
    // such as "1" + 309 zeros + "e-309".
    while let last = sigDigits.last, last == 0 {
      _ = sigDigits.popLast()
      decExp += 1
    }
  }

  let totalExp = decExp + explicitExp
  let sciExp = totalExp + Int64(sigDigits.count - 1)
  if sciExp > 308 { return nil }
  if sciExp < -324 { return Double(bitPattern: signBit) }

  // Safe to convert to Int: -1095 <= totalExp <= 308.
  let exp10 = Int(totalExp)

  // Clinger fast path: <= 15 digits (exact in Double) and |exp10| <= 22 (exact powers of 10).
  if sigDigits.count <= 15 && exp10 >= -22 && exp10 <= 22 {
    var significand: UInt64 = 0
    for d in sigDigits {
      significand = significand * 10 + UInt64(d)
    }
    let scale = exactDoublePow10(exp10 < 0 ? -exp10 : exp10)
    let magnitude = exp10 >= 0 ? (Double(significand) * scale) : (Double(significand) / scale)
    return Double(bitPattern: signBit | magnitude.bitPattern)
  }

  // Exact arbitrary-precision conversion via BigUInt.
  let decimalInt = BigUInt.fromDecimalDigits(sigDigits)
  var num: BigUInt
  var den: BigUInt
  if exp10 >= 0 {
    num = BigUInt.multiply(decimalInt, BigUInt.pow5(exp10))
    num.shiftLeft(exp10)
    den = BigUInt(1)
  } else {
    let negExp = -exp10
    num = decimalInt
    den = BigUInt.pow5(negExp)
    den.shiftLeft(negExp)
  }

  // Exact p = floor(log2(num / den)).
  let exp2 = num.bitLength - den.bitLength
  let p: Int
  if exp2 >= 0 {
    var shiftedDen = den
    shiftedDen.shiftLeft(exp2)
    p = BigUInt.compare(num, shiftedDen) < 0 ? (exp2 - 1) : exp2
  } else {
    var shiftedNum = num
    shiftedNum.shiftLeft(-exp2)
    p = BigUInt.compare(shiftedNum, den) < 0 ? (exp2 - 1) : exp2
  }

  if p > 1023 { return nil }
  if p < -1075 { return Double(bitPattern: signBit) }

  let isNormal = p >= -1022
  let binExp = isNormal ? (p - 52) : -1074
  var scaledNum = num
  var scaledDen = den
  if binExp < 0 {
    scaledNum.shiftLeft(-binExp)
  } else if binExp > 0 {
    scaledDen.shiftLeft(binExp)
  }

  // Exact binary long division for 0 <= q < 2^53 and exact remainder.
  let shift = p - binExp  // 52 for normal, -1...51 for subnormal
  var q: UInt64 = 0
  var rem = scaledNum
  if shift >= 0 {
    var div = scaledDen
    div.shiftLeft(shift)
    var bit = shift
    while bit >= 0 {
      if BigUInt.compare(rem, div) >= 0 {
        rem.subtract(div)
        q |= (UInt64(1) << bit)
      }
      if bit > 0 {
        div.shiftRightOne()
      }
      bit -= 1
    }
  }

  // Round to nearest, ties to even.
  rem.shiftLeft(1)
  let midCmp = BigUInt.compare(rem, scaledDen)
  if midCmp > 0 || (midCmp == 0 && (q & 1) == 1) {
    q += 1
  }

  if isNormal {
    var rawExp = p + 1023
    if q == (UInt64(1) << 53) {
      q >>= 1
      rawExp += 1
    }
    if rawExp >= 2047 { return nil }
    let rawMant = q & 0x000F_FFFF_FFFF_FFFF
    return Double(bitPattern: signBit | (UInt64(rawExp) << 52) | rawMant)
  } else {
    if q == 0 {
      return Double(bitPattern: signBit)
    }
    if q == (UInt64(1) << 52) {
      // Subnormal rounded up to Double.leastNormalMagnitude.
      return Double(bitPattern: signBit | (UInt64(1) << 52))
    }
    return Double(bitPattern: signBit | q)
  }
}

@inline(__always)
private func exactDoublePow10(_ n: Int) -> Double {
  switch n {
  case 0: return 1e0
  case 1: return 1e1
  case 2: return 1e2
  case 3: return 1e3
  case 4: return 1e4
  case 5: return 1e5
  case 6: return 1e6
  case 7: return 1e7
  case 8: return 1e8
  case 9: return 1e9
  case 10: return 1e10
  case 11: return 1e11
  case 12: return 1e12
  case 13: return 1e13
  case 14: return 1e14
  case 15: return 1e15
  case 16: return 1e16
  case 17: return 1e17
  case 18: return 1e18
  case 19: return 1e19
  case 20: return 1e20
  case 21: return 1e21
  case 22: return 1e22
  default: return 1e0
  }
}

/// Shortest-round-trip IEEE 754 `Double` formatter implementing Burger–Dybvig (Dragon4).
/// Formats values with `-6 <= exp10 < 16` in fixed-point decimal without trailing `.0`
/// on exact integers, and values outside that range in scientific notation (`e+N`/`e-N`).
private func formatFiniteDoubleExact(_ value: Double) -> String {
  let bits = value.bitPattern
  let isNegative = (bits >> 63) != 0
  let rawExp = Int((bits >> 52) & 0x7FF)
  let rawMant = bits & 0x000F_FFFF_FFFF_FFFF

  if rawExp == 0 && rawMant == 0 {
    return isNegative ? "-0" : "0"
  }

  let isEven = (rawMant & 1) == 0
  let m: UInt64
  let e: Int
  let lowerBoundaryIsCloser: Bool
  if rawExp == 0 {
    m = rawMant
    e = -1074
    lowerBoundaryIsCloser = false
  } else {
    m = (UInt64(1) << 52) | rawMant
    e = rawExp - 1075
    lowerBoundaryIsCloser = (rawMant == 0 && rawExp > 1)
  }

  let bitWidth = 64 - m.leadingZeroBitCount
  let p2 = (bitWidth - 1) + e
  // Floor estimate of p2 * log10(2), using 78913 / 2^18 ≈ 0.301029205.
  // |p2| <= 1074, so |p2 * 78913| <= 84,752,562 (fits safely in 32-bit Int on wasm32).
  let prod = p2 * 78913
  var k = prod >= 0 ? (prod >> 18) : -(((-prod) + 262143) >> 18)

  var rShift: Int
  var sShift: Int
  var mPlusShift: Int
  var mMinusShift: Int
  if e >= 0 {
    if !lowerBoundaryIsCloser {
      rShift = e + 1
      sShift = 1
      mPlusShift = e
      mMinusShift = e
    } else {
      rShift = e + 2
      sShift = 2
      mPlusShift = e + 1
      mMinusShift = e
    }
  } else {
    if !lowerBoundaryIsCloser {
      rShift = 1
      sShift = 1 - e
      mPlusShift = 0
      mMinusShift = 0
    } else {
      rShift = 2
      sShift = 2 - e
      mPlusShift = 1
      mMinusShift = 0
    }
  }

  var r: BigUInt
  var s: BigUInt
  var mPlus: BigUInt
  var mMinus: BigUInt
  if k > 0 {
    sShift += k
    r = BigUInt(m)
    s = BigUInt.pow5(k)
    mPlus = BigUInt(1)
    mMinus = BigUInt(1)
  } else if k < 0 {
    let negK = -k
    rShift += negK
    mPlusShift += negK
    mMinusShift += negK
    let p5 = BigUInt.pow5(negK)
    r = BigUInt.multiply(p5, BigUInt(m))
    s = BigUInt(1)
    mPlus = p5
    mMinus = p5
  } else {
    r = BigUInt(m)
    s = BigUInt(1)
    mPlus = BigUInt(1)
    mMinus = BigUInt(1)
  }

  var common = rShift < sShift ? rShift : sShift
  if mPlusShift < common { common = mPlusShift }
  if mMinusShift < common { common = mMinusShift }
  if common > 0 {
    rShift -= common
    sShift -= common
    mPlusShift -= common
    mMinusShift -= common
  }

  r.shiftLeft(rShift)
  s.shiftLeft(sShift)
  mPlus.shiftLeft(mPlusShift)
  mMinus.shiftLeft(mMinusShift)

  while exceedsHigh(r, mPlus, s, isEven: isEven) {
    s.multiply(by: 10)
    k += 1
  }
  while true {
    var r10 = r
    r10.multiply(by: 10)
    var mPlus10 = mPlus
    mPlus10.multiply(by: 10)
    if exceedsHigh(r10, mPlus10, s, isEven: isEven) {
      break
    }
    r = r10
    mPlus = mPlus10
    mMinus.multiply(by: 10)
    k -= 1
  }

  var digits: [UInt8] = []
  digits.reserveCapacity(18)
  while true {
    r.multiply(by: 10)
    mPlus.multiply(by: 10)
    mMinus.multiply(by: 10)
    let q = r.divModSingleDigit(by: s)
    let lowCmp = BigUInt.compare(r, mMinus)
    let low = isEven ? lowCmp <= 0 : lowCmp < 0
    let highCmp = BigUInt.compare(BigUInt.add(r, mPlus), s)
    let high = isEven ? highCmp >= 0 : highCmp > 0
    if low && !high {
      digits.append(q)
      break
    } else if high && !low {
      digits.append(q + 1)
      break
    } else if low && high {
      var r2 = r
      r2.shiftLeft(1)
      let midCmp = BigUInt.compare(r2, s)
      if midCmp < 0 {
        digits.append(q)
      } else if midCmp > 0 {
        digits.append(q + 1)
      } else {
        digits.append((q & 1) == 0 ? q : q + 1)
      }
      break
    } else {
      digits.append(q)
    }
  }

  var out: [UInt8] = []
  out.reserveCapacity(26)
  if isNegative {
    out.append(45)  // '-'
  }

  let exp10 = k - 1
  if exp10 >= -6 && exp10 < 16 {
    if k >= digits.count {
      for d in digits { out.append(48 + d) }
      var zeros = k - digits.count
      while zeros > 0 {
        out.append(48)  // '0'
        zeros -= 1
      }
    } else if k > 0 {
      for i in 0..<k { out.append(48 + digits[i]) }
      out.append(46)  // '.'
      for i in k..<digits.count { out.append(48 + digits[i]) }
    } else {
      out.append(48)  // '0'
      out.append(46)  // '.'
      var zeros = -k
      while zeros > 0 {
        out.append(48)  // '0'
        zeros -= 1
      }
      for d in digits { out.append(48 + d) }
    }
  } else {
    out.append(48 + digits[0])
    if digits.count > 1 {
      out.append(46)  // '.'
      for i in 1..<digits.count { out.append(48 + digits[i]) }
    }
    out.append(101)  // 'e'
    let absExp: Int
    if exp10 >= 0 {
      out.append(43)  // '+'
      absExp = exp10
    } else {
      out.append(45)  // '-'
      absExp = -exp10
    }
    var expDigits: [UInt8] = []
    var n = absExp
    repeat {
      expDigits.append(UInt8(48 + (n % 10)))
      n /= 10
    } while n > 0
    var i = expDigits.count - 1
    while i >= 0 {
      out.append(expDigits[i])
      i -= 1
    }
  }

  return String(decoding: out, as: UTF8.self)
}

private func exceedsHigh(_ r: BigUInt, _ mPlus: BigUInt, _ s: BigUInt, isEven: Bool) -> Bool {
  let cmp = BigUInt.compare(BigUInt.add(r, mPlus), s)
  return isEven ? cmp >= 0 : cmp > 0
}

private struct BigUInt {
  // Little-endian base 2^32 limbs, normalized without trailing zero limbs (0 is []).
  var limbs: [UInt32]

  init(_ value: UInt64) {
    let low = UInt32(truncatingIfNeeded: value)
    let high = UInt32(truncatingIfNeeded: value >> 32)
    if high != 0 {
      self.limbs = [low, high]
    } else if low != 0 {
      self.limbs = [low]
    } else {
      self.limbs = []
    }
  }

  private init(limbs: [UInt32]) {
    var trimmed = limbs
    while let last = trimmed.last, last == 0 {
      _ = trimmed.popLast()
    }
    self.limbs = trimmed
  }

  var bitLength: Int {
    guard let top = limbs.last else { return 0 }
    return (limbs.count - 1) * 32 + (32 - top.leadingZeroBitCount)
  }

  static func fromDecimalDigits(_ digits: [UInt8]) -> BigUInt {
    var result = BigUInt(0)
    var i = 0
    while i < digits.count {
      var chunk: UInt32 = 0
      var factor: UInt32 = 1
      let end = (i + 9) < digits.count ? (i + 9) : digits.count
      while i < end {
        chunk = chunk * 10 + UInt32(digits[i])
        factor *= 10
        i += 1
      }
      result.multiply(by: factor)
      result.addSmall(chunk)
    }
    return result
  }

  mutating func addSmall(_ value: UInt32) {
    if value == 0 { return }
    if limbs.isEmpty {
      limbs = [value]
      return
    }
    var carry = UInt64(value)
    var i = 0
    while carry != 0 && i < limbs.count {
      let sum = UInt64(limbs[i]) + carry
      limbs[i] = UInt32(truncatingIfNeeded: sum)
      carry = sum >> 32
      i += 1
    }
    if carry != 0 {
      limbs.append(UInt32(truncatingIfNeeded: carry))
    }
  }

  mutating func shiftLeft(_ bits: Int) {
    if bits <= 0 || limbs.isEmpty { return }
    let wordShift = bits >> 5
    let bitShift = bits & 31
    var out = [UInt32](repeating: 0, count: wordShift)
    out.reserveCapacity(wordShift + limbs.count + 1)
    if bitShift == 0 {
      out.append(contentsOf: limbs)
    } else {
      var carry: UInt32 = 0
      let invShift = 32 - bitShift
      for limb in limbs {
        out.append((limb << bitShift) | carry)
        carry = limb >> invShift
      }
      if carry != 0 {
        out.append(carry)
      }
    }
    self.limbs = out
  }

  mutating func shiftRightOne() {
    var carry: UInt32 = 0
    var i = limbs.count - 1
    while i >= 0 {
      let limb = limbs[i]
      limbs[i] = (limb >> 1) | (carry << 31)
      carry = limb & 1
      i -= 1
    }
    while let last = limbs.last, last == 0 {
      _ = limbs.popLast()
    }
  }

  mutating func multiply(by factor: UInt32) {
    if factor == 0 || limbs.isEmpty {
      limbs = []
      return
    }
    if factor == 1 { return }
    var carry: UInt64 = 0
    let f = UInt64(factor)
    for i in 0..<limbs.count {
      let prod = UInt64(limbs[i]) * f + carry
      limbs[i] = UInt32(truncatingIfNeeded: prod)
      carry = prod >> 32
    }
    if carry != 0 {
      limbs.append(UInt32(truncatingIfNeeded: carry))
    }
  }

  static func multiply(_ a: BigUInt, _ b: BigUInt) -> BigUInt {
    if a.limbs.isEmpty || b.limbs.isEmpty { return BigUInt(0) }
    var out = [UInt32](repeating: 0, count: a.limbs.count + b.limbs.count)
    for i in 0..<a.limbs.count {
      let ai = UInt64(a.limbs[i])
      if ai == 0 { continue }
      var carry: UInt64 = 0
      for j in 0..<b.limbs.count {
        let sum = UInt64(out[i + j]) + ai * UInt64(b.limbs[j]) + carry
        out[i + j] = UInt32(truncatingIfNeeded: sum)
        carry = sum >> 32
      }
      out[i + b.limbs.count] = UInt32(truncatingIfNeeded: UInt64(out[i + b.limbs.count]) + carry)
    }
    return BigUInt(limbs: out)
  }

  static func pow5(_ exp: Int) -> BigUInt {
    var result = BigUInt(1)
    var base = BigUInt(5)
    var n = exp
    while n > 0 {
      if (n & 1) != 0 {
        result = multiply(result, base)
      }
      n >>= 1
      if n > 0 {
        base = multiply(base, base)
      }
    }
    return result
  }

  static func add(_ a: BigUInt, _ b: BigUInt) -> BigUInt {
    let n = a.limbs.count > b.limbs.count ? a.limbs.count : b.limbs.count
    var out: [UInt32] = []
    out.reserveCapacity(n + 1)
    var carry: UInt64 = 0
    for i in 0..<n {
      let av = i < a.limbs.count ? UInt64(a.limbs[i]) : 0
      let bv = i < b.limbs.count ? UInt64(b.limbs[i]) : 0
      let sum = av + bv + carry
      out.append(UInt32(truncatingIfNeeded: sum))
      carry = sum >> 32
    }
    if carry != 0 {
      out.append(UInt32(truncatingIfNeeded: carry))
    }
    return BigUInt(limbs: out)
  }

  static func compare(_ a: BigUInt, _ b: BigUInt) -> Int {
    if a.limbs.count != b.limbs.count {
      return a.limbs.count < b.limbs.count ? -1 : 1
    }
    var i = a.limbs.count - 1
    while i >= 0 {
      if a.limbs[i] != b.limbs[i] {
        return a.limbs[i] < b.limbs[i] ? -1 : 1
      }
      i -= 1
    }
    return 0
  }

  mutating func subtract(_ other: BigUInt) {
    var borrow: UInt64 = 0
    for i in 0..<limbs.count {
      let av = UInt64(limbs[i])
      let bv = i < other.limbs.count ? UInt64(other.limbs[i]) : 0
      let sub = bv + borrow
      if av >= sub {
        limbs[i] = UInt32(truncatingIfNeeded: av - sub)
        borrow = 0
      } else {
        limbs[i] = UInt32(truncatingIfNeeded: (UInt64(1) << 32) + av - sub)
        borrow = 1
      }
    }
    while let last = limbs.last, last == 0 {
      _ = limbs.popLast()
    }
  }

  mutating func divModSingleDigit(by divisor: BigUInt) -> UInt8 {
    var q: UInt8 = 0
    while BigUInt.compare(self, divisor) >= 0 {
      subtract(divisor)
      q += 1
    }
    return q
  }
}
