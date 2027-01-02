import EmbeddedSwiftUtilities
import XCTest

final class ScriptSafeRawJSLexicalTests: XCTestCase {
  func testCodePositionComparisonBeforeRegexSeparatesTokensWithoutSyntaxError() {
    let input = #"console.log(0</script/.test("script"))"#
    let output = scriptSafeRawJS(input)

    XCTAssertEqual(output, #"console.log(0< /script/.test("script"))"#)
    XCTAssertFalse(output.lowercased().contains("</script"))
    XCTAssertFalse(output.contains(#"<\/script"#))

    // Code-position comparison before unary negation & predecrement (`a < !(--b)`).
    let commentLike = "console.log(a<!--b)"
    let safeCommentLike = scriptSafeRawJS(commentLike)
    XCTAssertEqual(safeCommentLike, "console.log(a< !--b)")
    XCTAssertFalse(safeCommentLike.contains("<!--"))
  }

  func testStringsCommentsTemplatesAndRegexesEscapeInTheirOwnLexicalContext() {
    XCTAssertEqual(
      scriptSafeRawJS(#"const a = "</script>"; const b = '<!--';"#),
      #"const a = "<\/script>"; const b = '<\!--';"#
    )

    // Backslash-escaped `<` before `/script` or `<!--` inside strings must not leak raw sequences.
    let escapedOpen = scriptSafeRawJS(#"const a = "\</script>"; const b = '\<!--';"#)
    XCTAssertEqual(escapedOpen, #"const a = "\u003c/script>"; const b = '\u003c!--';"#)
    XCTAssertFalse(escapedOpen.lowercased().contains("</script"))
    XCTAssertFalse(escapedOpen.contains("<!--"))

    // Template literals: escape static text while parsing `${...}` expressions in code context.
    let template = #"const t = `</script> ${0</script/.test("script")} <!--`;"#
    let safeTemplate = scriptSafeRawJS(template)
    XCTAssertEqual(
      safeTemplate,
      #"const t = `<\/script> ${0< /script/.test("script")} <\!--`;"#
    )

    // Nested braces inside `${...}` keep template depth balanced.
    let nestedTemplate = #"const t = `${({ x: 0</script/.test("script") }).x} </script>`;"#
    XCTAssertEqual(
      scriptSafeRawJS(nestedTemplate),
      #"const t = `${({ x: 0< /script/.test("script") }).x} <\/script>`;"#
    )

    // Line comments and block comments escape safely without breaking comment termination.
    XCTAssertEqual(
      scriptSafeRawJS("// </script> <!--\nconst x = 1;"),
      "// <\\/script> <\\!--\nconst x = 1;"
    )
    XCTAssertEqual(
      scriptSafeRawJS("/* </script> <!-- */ const x = 1;"),
      "/* <\\/script> <\\!-- */ const x = 1;"
    )

    // Regex literals (including `/u` mode and character classes) use `\x3c` so every mode stays valid.
    XCTAssertEqual(
      scriptSafeRawJS("const r1 = /[</script>]/u; const r2 = /<!--/u;"),
      #"const r1 = /[\x3c/script>]/u; const r2 = /\x3c!--/u;"#
    )
    // Non-delimited `</script` prefixes (e.g. `</script]` or `</scripture>`) do not close HTML `<script>` tags.
    let nonEndTag = #"const r = /[</script]/u; const s = String.raw`</scripture>`;"#
    XCTAssertEqual(scriptSafeRawJS(nonEndTag), nonEndTag)

    // Division before string literal must not enter regex state and miss string escaping.
    let divThenString = #"const q = a / b; const s = "</script>";"#
    XCTAssertEqual(divThenString.lowercased().contains("</script"), true)
    XCTAssertEqual(
      scriptSafeRawJS(divThenString),
      #"const q = a / b; const s = "<\/script>";"#
    )

    // Regex following `if (...)` condition does not treat quotes inside regex as string delimiters.
    let ifRegex = #"if (ok) /"<!--"/.test("</script>");"#
    XCTAssertEqual(
      scriptSafeRawJS(ifRegex),
      #"if (ok) /"\x3c!--"/.test("<\/script>");"#
    )
  }

  func testCRLFLineContinuationKeepsStringAndTemplateLexicalContext() {
    let doubleQuoted = "const a = \"line1\\\r\n</script>\"; const b = \"<!--\";"
    XCTAssertEqual(
      scriptSafeRawJS(doubleQuoted),
      "const a = \"line1\\\r\n<\\/script>\"; const b = \"<\\!--\";"
    )

    let singleQuoted = "const a = 'line1\\\r\n<!--'; const b = '</script>';"
    XCTAssertEqual(
      scriptSafeRawJS(singleQuoted),
      "const a = 'line1\\\r\n<\\!--'; const b = '<\\/script>';"
    )

    let template = "const t = `line1\\\r\n</script>`; const s = \"<!--\";"
    XCTAssertEqual(
      scriptSafeRawJS(template),
      "const t = `line1\\\r\n<\\/script>`; const s = \"<\\!--\";"
    )

    // An escaped backslash before CRLF is NOT a line continuation; CR terminates the malformed string.
    let escapedBackslashThenCRLF = "const a = \"unclosed\\\\\r\nconst ok = 0</script/.test(\"x\");"
    let safe = scriptSafeRawJS(escapedBackslashThenCRLF)
    XCTAssertEqual(safe, "const a = \"unclosed\\\\\r\nconst ok = 0< /script/.test(\"x\");")
    XCTAssertFalse(safe.lowercased().contains("</script"))
  }

  func testUnicodeWhitespaceAndLineTerminatorsTerminateKeywordsBeforeRegexLiterals() {
    let unicodeSpaces: [String] = [
      "\u{00A0}",  // NO-BREAK SPACE
      "\u{1680}",  // OGHAM SPACE MARK
      "\u{2000}",  // EN QUAD
      "\u{2003}",  // EM SPACE
      "\u{200A}",  // HAIR SPACE
      "\u{2028}",  // LINE SEPARATOR
      "\u{2029}",  // PARAGRAPH SEPARATOR
      "\u{202F}",  // NARROW NO-BREAK SPACE
      "\u{205F}",  // MEDIUM MATHEMATICAL SPACE
      "\u{3000}",  // IDEOGRAPHIC SPACE
      "\u{FEFF}",  // ZERO WIDTH NO-BREAK SPACE / BOM
    ]

    for ws in unicodeSpaces {
      let retComment = "return\(ws)/<!--/.test(s)"
      XCTAssertEqual(
        scriptSafeRawJS(retComment),
        "return\(ws)/\\x3c!--/.test(s)",
        "Regex after return + Unicode whitespace must stay a regex"
      )

      let retScript = "return\(ws)/</script/.test(s)"
      XCTAssertEqual(
        scriptSafeRawJS(retScript),
        "return\(ws)/\\x3c/script/.test(s)",
        "Closing-script regex after return + Unicode whitespace must stay a regex"
      )

      let elseRegex = "else\(ws)/<!--/.test(s)"
      XCTAssertEqual(scriptSafeRawJS(elseRegex), "else\(ws)/\\x3c!--/.test(s)")

      let typeofRegex = "typeof\(ws)/<!--/.test(s)"
      XCTAssertEqual(scriptSafeRawJS(typeofRegex), "typeof\(ws)/\\x3c!--/.test(s)")
    }

    // Condition keyword separated from `(` by NBSP still classifies following `/` as regex.
    XCTAssertEqual(
      scriptSafeRawJS("if\u{00A0}(ok)\u{00A0}/<!--/.test(s)"),
      "if\u{00A0}(ok)\u{00A0}/\\x3c!--/.test(s)"
    )

    // Non-ASCII identifier followed by NBSP keeps division classification intact.
    XCTAssertEqual(
      scriptSafeRawJS("const café\u{00A0}= a / b; const s = \"</script>\";"),
      "const café\u{00A0}= a / b; const s = \"<\\/script>\";"
    )

    // Line Separator terminates a malformed regex so subsequent strings are still escaped.
    let unclosedBeforeLS = "const r = /unclosed\u{2028}const s = \"</script>\";"
    let safeUnclosed = scriptSafeRawJS(unclosedBeforeLS)
    XCTAssertEqual(safeUnclosed, "const r = /unclosed\u{2028}const s = \"<\\/script>\";")
    XCTAssertFalse(safeUnclosed.lowercased().contains("</script"))
  }

  func testDivisionAfterObjectFunctionAndClassExpressionsDoesNotCorruptLaterScript() {
    // Object literal followed by division and a subsequent `0</script/` comparison+regex.
    XCTAssertEqual(
      scriptSafeRawJS(#"const q = {} / 2; const ok = 0</script/.test("script")"#),
      #"const q = {} / 2; const ok = 0< /script/.test("script")"#
    )

    // Nested object literals, ternary branches, optional chaining, and template interpolations.
    XCTAssertEqual(
      scriptSafeRawJS(#"const q = { a: 1, b: { c: 2 } / 3 } / 4; const ok = 0</script/.test("script")"#),
      #"const q = { a: 1, b: { c: 2 } / 3 } / 4; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const q = cond ? {} / 2 : {} / 3; const s = "</script>";"#),
      #"const q = cond ? {} / 2 : {} / 3; const s = "<\/script>";"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const x = a?.b / 2; const ok = 0</script/.test("script")"#),
      #"const x = a?.b / 2; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const t = `${{} / 2} </script>`;"#),
      #"const t = `${{} / 2} <\/script>`;"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const o = { m() { if (a) {} /<!--/.test(s) } } / 2; const ok = 0</script/.test("script")"#),
      #"const o = { m() { if (a) {} /\x3c!--/.test(s) } } / 2; const ok = 0< /script/.test("script")"#
    )

    // Function, generator, async-function, class, and `export default` expressions before division.
    XCTAssertEqual(
      scriptSafeRawJS(#"const f = function() {} / 2; const ok = 0</script/.test("script")"#),
      #"const f = function() {} / 2; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const g = function* named(x = {}) {} / 2; const ok = 0</script/.test("script")"#),
      #"const g = function* named(x = {}) {} / 2; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const af = async function() {} / 2; const ok = 0</script/.test("script")"#),
      #"const af = async function() {} / 2; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"const C = class Foo extends (Base) {} / 2; const ok = 0</script/.test("script")"#),
      #"const C = class Foo extends (Base) {} / 2; const ok = 0< /script/.test("script")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"export default {} / 2; const ok = 0</script/.test("script")"#),
      #"export default {} / 2; const ok = 0< /script/.test("script")"#
    )

    // Statement blocks, declarations, arrow bodies, labels, and switch cases still allow regexes after `}`.
    XCTAssertEqual(
      scriptSafeRawJS(#"if (ok) {} /<!--/.test("</script>")"#),
      #"if (ok) {} /\x3c!--/.test("<\/script>")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"{ const x = 1; } /<!--/.test("</script>")"#),
      #"{ const x = 1; } /\x3c!--/.test("<\/script>")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"lbl: { break lbl; } /<!--/.test("</script>")"#),
      #"lbl: { break lbl; } /\x3c!--/.test("<\/script>")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS("function f() {}\n/<!--/.test(\"</script>\")"),
      "function f() {}\n/\\x3c!--/.test(\"<\\/script>\")"
    )
    XCTAssertEqual(
      scriptSafeRawJS("class C {}\n/<!--/.test(\"</script>\")"),
      "class C {}\n/\\x3c!--/.test(\"<\\/script>\")"
    )
    XCTAssertEqual(
      scriptSafeRawJS("const f = () => {}\n/<!--/.test(\"</script>\")"),
      "const f = () => {}\n/\\x3c!--/.test(\"<\\/script>\")"
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"try {} catch (e) {} finally {} /<!--/.test("</script>")"#),
      #"try {} catch (e) {} finally {} /\x3c!--/.test("<\/script>")"#
    )
    XCTAssertEqual(
      scriptSafeRawJS(#"switch (x) { case 1: {} /<!--/.test("</script>"); break; }"#),
      #"switch (x) { case 1: {} /\x3c!--/.test("<\/script>"); break; }"#
    )
    XCTAssertEqual(
      scriptSafeRawJS("return\n{ a: 1 }\n/<!--/.test(\"</script>\")"),
      "return\n{ a: 1 }\n/\\x3c!--/.test(\"<\\/script>\")"
    )
  }

  func testUnrelatedScriptsFastPathUnchangedAndSecurityInvariantHoldsForAdversarialInputs() {
    let benign = "if (a < b && c > d) { console.log(a / b); }"
    XCTAssertEqual(scriptSafeRawJS(benign), benign)

    let adversarial = [
      "</script>",
      "</SCRIPT>",
      "</ScRiPt>",
      "<!--",
      "<</script>",
      "<<!--",
      "<!--</script>",
      #"const s = "unclosed </script>"#,
      #"const s = 'unclosed <!--"#,
      "const r = /</script",
      "const r = /[</script",
      "/* unclosed </script> <!--",
      "`unclosed </script> ${0</script/",
      #"const x = "\</SCRIPT>\<!--";"#,
    ]
    for sample in adversarial {
      let safe = scriptSafeRawJS(sample)
      XCTAssertFalse(
        safe.lowercased().contains("</script"),
        "Unescaped </script leaked for input: \(sample) -> \(safe)"
      )
      XCTAssertFalse(
        safe.contains("<!--"),
        "Unescaped <!-- leaked for input: \(sample) -> \(safe)"
      )
    }
  }
}
