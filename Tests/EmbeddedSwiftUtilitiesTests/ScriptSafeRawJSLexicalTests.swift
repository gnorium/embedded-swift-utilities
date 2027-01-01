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
      scriptSafeRawJS("const r1 = /[</script]/u; const r2 = /<!--/u;"),
      #"const r1 = /[\x3c/script]/u; const r2 = /\x3c!--/u;"#
    )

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
