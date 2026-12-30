extension String.StringInterpolation {
  public mutating func appendInterpolation(_ value: Int) {
    appendLiteral(intToString(value))
  }

  public mutating func appendInterpolation(_ value: Double) {
    appendLiteral(doubleToString(value))
  }

  public mutating func appendInterpolation(_ value: Float) {
    appendLiteral(doubleToString(Double(value)))
  }

  public mutating func appendInterpolation(_ value: String) {
    appendLiteral(value)
  }

  public mutating func appendInterpolation(_ value: StaticString) {
    value.withUTF8Buffer { buffer in
      let str = String(decoding: buffer, as: UTF8.self)
      appendLiteral(str)
    }
  }

  public mutating func appendInterpolation(_ value: Bool) {
    appendLiteral(value ? "true" : "false")
  }
}

extension String {
  public mutating func append(_ value: Int) {
    self.append(intToString(value))
  }

  public mutating func append(_ value: Double) {
    self.append(doubleToString(value))
  }

  public mutating func append(_ value: Float) {
    self.append(doubleToString(Double(value)))
  }

  public mutating func append(_ value: Bool) {
    self.append(value ? "true" : "false")
  }
}
