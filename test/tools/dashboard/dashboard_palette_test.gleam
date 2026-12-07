//// The dashboard's palette in its light and dark form. Evidence: the ask of
//// 2026-12-05 for the Eldan launcher's light mode (the light values are that
//// launcher's `launcher/priv/dashboard.css:73-82`, read as values, with one
//// idle grey changed to meet the contrast floor), `palette.css` at 8776e9cbe
//// for every dark value, and WCAG 2.x 1.4.3 and 1.4.11 for readability. The
//// client holds no colour data.

import code_rule/source
import gleam/float
import gleam/list
import gleam/result
import gleam/string
import tools/dashboard/dashboard_palette_support.{
  type Declaration, type ReadProblem, type Rule, type Scheme, type ValueProblem,
  BlockTooDeep, ClosingWithoutOpening, Colour, Dark, Declaration, Graphic, Light,
  Rule, StrayText, Text, UnclosedBlock, Underline,
} as support
import tools/owned_test

/// A colour role and the two values it takes.
type RoleValues {
  RoleValues(role: String, light: String, dark: String)
}

/// The 21 colour roles. Dark: `palette.css` at 8776e9cbe, unchanged, except
/// `--accent-trail`. Light: the Eldan launcher's light block, except `--idle`:
/// its `#8f978f` is 2.70 to 1 on a card, below the dark theme's 2.90 to 1, and
/// `#888f88` is 2.99 to 1. `--accent-trail` takes both sides from the Eldan
/// launcher's `launcher/priv/dashboard.css`, on Jim's instruction of
/// 2026-12-05 (the client holds no colour data).
const colour_roles = [
  RoleValues("--ground", "#e9e6da", "#091211"),
  RoleValues("--surface", "#f6f3e8", "#0f1b1a"),
  RoleValues("--raised", "#ebe7da", "#152422"),
  RoleValues("--line", "#d6d1c0", "#1d302d"),
  RoleValues("--line-strong", "#c2bba5", "#2a423e"),
  RoleValues("--text", "#0f1f1d", "#e2ebe5"),
  RoleValues("--text-dim", "#3f4d48", "#a2b5ad"),
  RoleValues("--text-faint", "#5c6863", "#82978e"),
  RoleValues("--log-ground", "#fbf9f2", "#070e0d"),
  RoleValues("--accent", "#a3268a", "#e35fcb"),
  RoleValues(
    "--accent-wash",
    "rgba(163, 38, 138, 0.09)",
    "rgba(227, 95, 203, 0.13)",
  ),
  RoleValues(
    "--accent-trail",
    "rgba(163, 38, 138, 0.05)",
    "rgba(227, 95, 203, 0.06)",
  ),
  RoleValues("--on-accent", "#ffffff", "#160a14"),
  RoleValues("--data", "#376b1a", "#9bd35a"),
  RoleValues(
    "--data-wash",
    "rgba(55, 107, 26, 0.14)",
    "rgba(155, 211, 90, 0.16)",
  ),
  RoleValues("--ok", "#1a6b5d", "#56c7b0"),
  RoleValues("--warn", "#8c5a00", "#f0b44c"),
  RoleValues("--warn-wash", "rgba(140, 90, 0, 0.1)", "rgba(240, 180, 76, 0.12)"),
  RoleValues("--bad", "#b3341c", "#ff6b4f"),
  RoleValues("--bad-wash", "rgba(179, 52, 28, 0.06)", "rgba(255, 107, 79, 0.1)"),
  RoleValues("--idle", "#888f88", "#55665f"),
]

/// The 3 font roles, one value each in both themes: `palette.css` at 8776e9cbe.
const font_roles = [
  #(
    "--font-title",
    "\"Cube Offc Cond\", \"Arial Narrow\", system-ui, sans-serif",
  ),
  #("--font-text", "\"Segoe UI\", system-ui, -apple-system, sans-serif"),
  #("--font-code", "ui-monospace, \"SF Mono\", Menlo, monospace"),
]

/// What is wrong with the palette's roles, one line each, in the table's order:
/// a role missing, a colour role that is not a `light-dark(light, dark)` pair
/// of colours that parse (a channel above 255 does not), a side that is not the
/// expected value, a font role that is not its one value, a role the table does
/// not name.
fn palette_problems(palette_css: String) -> List(String) {
  let given = support.palette_roles(palette_css)
  let colour_problems =
    list.filter_map(colour_roles, fn(row) {
      case support.value_of(given, row.role) {
        Error(Nil) -> Ok(row.role <> ": is missing")
        Ok(value) ->
          case colour_role_problem(row, value) {
            Ok(Nil) -> Error(Nil)
            Error(problem) ->
              Ok(row.role <> ": " <> describe_role_problem(problem))
          }
      }
    })
  let font_problems =
    list.filter_map(font_roles, fn(row) {
      case support.value_of(given, row.0) {
        Error(Nil) -> Ok(row.0 <> ": is missing")
        Ok(value) if value == row.1 -> Error(Nil)
        Ok(value) -> Ok(row.0 <> ": is " <> value <> ", not the one font stack")
      }
    })
  let named =
    list.append(
      list.map(colour_roles, fn(row) { row.role }),
      list.map(font_roles, fn(row) { row.0 }),
    )
  let unknown =
    list.filter_map(given, fn(declaration: Declaration) {
      case list.contains(named, declaration.property) {
        True -> Error(Nil)
        False ->
          Ok(declaration.property <> ": is a role the test does not name")
      }
    })
  list.flatten([colour_problems, font_problems, unknown])
}

/// What is wrong with one colour role's value.
type RoleProblem {
  NotAPair(problem: ValueProblem)
  BadColour(scheme: Scheme, problem: ValueProblem)
  WrongValue(scheme: Scheme, found: String, expected: String)
}

fn describe_role_problem(problem: RoleProblem) -> String {
  let side = fn(scheme) {
    case scheme {
      Light -> "light side"
      Dark -> "dark side"
    }
  }
  case problem {
    NotAPair(problem:) -> support.describe(problem)
    BadColour(scheme:, problem:) ->
      side(scheme) <> " " <> support.describe(problem)
    WrongValue(scheme:, found:, expected:) ->
      side(scheme) <> " is " <> found <> ", expected " <> expected
  }
}

fn colour_role_problem(
  row: RoleValues,
  value: String,
) -> Result(Nil, RoleProblem) {
  use #(light, dark) <- result.try(
    support.light_dark_sides(value) |> result.map_error(NotAPair),
  )
  use _ <- result.try(
    support.parse_colour(light)
    |> result.map_error(BadColour(Light, _)),
  )
  use _ <- result.try(
    support.parse_colour(dark)
    |> result.map_error(BadColour(Dark, _)),
  )
  case light == row.light, dark == row.dark {
    True, True -> Ok(Nil)
    False, _ -> Error(WrongValue(Light, found: light, expected: row.light))
    _, False -> Error(WrongValue(Dark, found: dark, expected: row.dark))
  }
}

pub fn every_colour_role_has_a_light_and_a_dark_value_test() -> Nil {
  use <- owned_test.run(5000)

  let palette = source.read(support.palette_path)

  // Every one of the 21 colour roles is a light and a dark value, the dark side
  // as it was and the light side as chosen; the 3 font roles have one value.
  assert palette_problems(palette) == []

  // The check can fail: a role with no light side, and a channel above 255.
  let no_light =
    string.replace(
      palette,
      "--accent: light-dark(#a3268a, #e35fcb);",
      "--accent: #e35fcb;",
    )
  assert no_light != palette as "the planted edit applied"
  assert palette_problems(no_light)
    == ["--accent: is not a light-dark(light, dark) pair"]
  let empty_light =
    string.replace(
      palette,
      "--accent: light-dark(#a3268a, #e35fcb);",
      "--accent: light-dark(, #e35fcb);",
    )
  assert empty_light != palette as "the planted edit applied"
  assert palette_problems(empty_light)
    == ["--accent: light-dark( does not hold a light side and a dark side"]
  let too_bright =
    string.replace(
      palette,
      "rgba(163, 38, 138, 0.09)",
      "rgba(300, 38, 138, 0.09)",
    )
  assert too_bright != palette as "the planted edit applied"
  assert palette_problems(too_bright)
    == ["--accent-wash: light side channel 300 is above 255"]
}

pub fn the_palette_declares_the_system_scheme_and_both_theme_pins_and_style_css_has_no_root_rule_test() -> Nil {
  use <- owned_test.run(5000)

  // The measured fact behind it: the component runs in a shadow root and adopts
  // the document's sheets, so a custom property on `<html>` inherits in and a
  // `:root` rule of an adopted sheet matches nothing. The scheme and the two
  // pins therefore live in palette.css's own rules, and nowhere else.
  let palette_rules = support.rules(source.read(support.palette_path))
  let assert Ok(root) = support.declarations_of(palette_rules, ":root")
    as "the palette has a :root rule"
  assert support.value_of(root, "color-scheme") == Ok("light dark")
  assert support.declarations_of(palette_rules, ":root[data-theme=\"light\"]")
    == Ok([Declaration(property: "color-scheme", value: "light")])
  assert support.declarations_of(palette_rules, ":root[data-theme=\"dark\"]")
    == Ok([Declaration(property: "color-scheme", value: "dark")])

  let style_rules = support.rules(source.read(support.style_path))
  assert style_rules != []
  list.each(style_rules, fn(rule) {
    assert !string.contains(rule.selector, ":root") as rule.selector
    assert !string.contains(rule.selector, "data-theme") as rule.selector
  })
}

/// Each colour pair whose light ratio is below its floor: 4.5 to 1 for text and
/// 3 to 1 for the underline and the strokes and shapes of a picture, or the dark pair's own ratio where that is lower
/// (a light theme is held no stricter than the dark one it joins). Left out of
/// the rule: borders (decorative, as the dark ones are), the washes (the text on
/// a flashed row's wash is measured in its own test) and the faded boxes
/// (`.fact.stale` and `.lines.stale`, opacity 0.55 in both themes, a stated gap).
fn unreadable_pairs(palette_css: String) -> List(String) {
  let roles = support.palette_roles(palette_css)
  list.filter_map(support.pairs(), fn(pair) {
    let ratio = fn(scheme) {
      support.contrast(
        support.colour(roles:, role: pair.foreground, scheme:),
        support.colour(roles:, role: pair.background, scheme:),
      )
    }
    let wanted = case pair.kind {
      Text -> 4.5
      Underline | Graphic -> 3.0
    }
    case ratio(Light) >=. float.min(wanted, ratio(Dark)) {
      True -> Error(Nil)
      False -> Ok(pair.foreground <> " on " <> pair.background)
    }
  })
}

pub fn every_light_pair_is_as_readable_as_its_dark_pair_or_wcag_aa_test() -> Nil {
  use <- owned_test.run(5000)

  // The contrast helper is the WCAG formula: black on white is 21 to 1, and
  // #767676 on white is 4.54 to 1 (the lightest grey that passes 4.5 on white).
  let black = Colour(red: 0, green: 0, blue: 0, alpha: 1.0)
  let white = Colour(red: 255, green: 255, blue: 255, alpha: 1.0)
  let grey = Colour(red: 0x76, green: 0x76, blue: 0x76, alpha: 1.0)
  assert float.to_precision(support.contrast(black, white), 2) == 21.0
  assert float.to_precision(support.contrast(white, black), 2) == 21.0
  assert float.to_precision(support.contrast(grey, white), 2) == 4.54

  // Every pair the stylesheet draws reaches its floor in light.
  let palette = source.read(support.palette_path)
  assert unreadable_pairs(palette) == []

  // The check can fail: Eldan's idle grey is 2.70 to 1 on a card, below the dark
  // idle's 2.90 to 1, so it is the one pair that fails with it.
  let eldans_idle = string.replace(palette, "#888f88", "#8f978f")
  assert eldans_idle != palette as "the planted edit applied"
  assert unreadable_pairs(eldans_idle) == ["--idle on --surface"]

  // A stroke is held to 3 to 1, not 4.5: a red of 3.51 to 1 on a card passes as
  // a stroke and fails as text, and one of 1.96 to 1 fails as both.
  let mid_red = string.replace(palette, "#b3341c", "#d9573f")
  assert mid_red != palette as "the planted edit applied"
  assert unreadable_pairs(mid_red)
    == ["--bad on --surface", "--bad on --log-ground"]
  let low_red = string.replace(palette, "#b3341c", "#ef9a8b")
  assert unreadable_pairs(low_red)
    == ["--bad on --surface", "--bad on --log-ground", "--bad on --surface"]

  // The charts are drawn on the raised track, so the axis, the lines, the dots
  // and the caption on it are pairs on `--raised` too: a track of #bfb9a2 in
  // light leaves the axis at 2.95 to 1 and every other mark above its floor
  // (the lines 3.25 and 3.33, the caption 4.51).
  let dark_track = string.replace(palette, "#ebe7da", "#bfb9a2")
  assert dark_track != palette as "the planted edit applied"
  assert unreadable_pairs(dark_track) == ["--text-faint on --raised"]
}

/// Each role of a flashed row's text, in a scheme, with its contrast to the
/// wash laid over `base`.
fn ratio_on_flash(
  roles: List(Declaration),
  foreground: String,
  base: String,
  scheme: Scheme,
) -> Float {
  support.contrast(
    support.colour(roles:, role: foreground, scheme:),
    support.wash_over(roles:, wash: "--accent-wash", base:, scheme:),
  )
}

/// The text roles of a flashed row that are below 4.5 to 1 on the accent wash
/// laid over `base`, as "role, scheme": the accent (the row's own mark) and the
/// warn colour of a restart's state.
fn unreadable_on_flash(roles: List(Declaration), base: String) -> List(String) {
  list.flat_map(support.flash_text_roles, fn(foreground) {
    list.filter_map([Light, Dark], fn(scheme) {
      case ratio_on_flash(roles, foreground, base, scheme) >=. 4.5 {
        True -> Error(Nil)
        False -> Ok(foreground <> ", " <> scheme_name(scheme))
      }
    })
  })
}

fn scheme_name(scheme: Scheme) -> String {
  case scheme {
    Light -> "light"
    Dark -> "dark"
  }
}

/// The selector and property of each declaration in the rules that names `role`.
fn givers_of(rules: List(Rule), role: String) -> List(#(String, String)) {
  list.flat_map(rules, fn(rule) {
    list.filter_map(rule.declarations, fn(declaration) {
      case string.contains(declaration.value, "var(" <> role <> ")") {
        True -> Ok(#(rule.selector, declaration.property))
        False -> Error(Nil)
      }
    })
  })
}

/// The selector and property of each declaration of the stylesheet that names the
/// accent wash.
fn accent_wash_givers(style_css: String) -> List(#(String, String)) {
  givers_of(support.rules(style_css), "--accent-wash")
}

pub fn a_flashed_row_reads_on_its_wash_over_the_card_in_light_and_dark_test() -> Nil {
  use <- owned_test.run(5000)

  let palette = source.read(support.palette_path)
  let roles = support.palette_roles(palette)

  // The wash is a blend: the accent wash over a card is the card with 9 % of the
  // light accent (13 % of the dark one) mixed in, each channel rounded.
  assert support.wash_over(
      roles:,
      wash: "--accent-wash",
      base: "--surface",
      scheme: Light,
    )
    == Colour(red: 239, green: 225, blue: 224, alpha: 1.0)
  assert support.wash_over(
      roles:,
      wash: "--accent-wash",
      base: "--surface",
      scheme: Dark,
    )
    == Colour(red: 43, green: 36, blue: 49, alpha: 1.0)

  // The accent text of the row reads 5.16 to 1 in light and 4.83 in dark on its
  // wash over a card; the warn text of a restart reads 4.62 and 8.10. Both clear
  // 4.5 (WCAG 1.4.3).
  let on_card = fn(foreground, scheme) {
    float.to_precision(
      ratio_on_flash(roles, foreground, "--surface", scheme),
      2,
    )
  }
  assert on_card("--accent", Light) == 5.16
  assert on_card("--accent", Dark) == 4.83
  assert on_card("--warn", Light) == 4.62
  assert on_card("--warn", Dark) == 8.1
  assert unreadable_on_flash(roles, "--surface") == []

  // The check can fail: the same wash over the page ground leaves the warn text
  // at 4.12 to 1 in light, so the row must sit on a card.
  assert float.to_precision(
      ratio_on_flash(roles, "--warn", "--ground", Light),
      2,
    )
    == 4.12
  assert unreadable_on_flash(roles, "--ground") == ["--warn, light"]

  // The wash backs a flashed row and nothing else: it is the pair measured here.
  let style = source.read(support.style_path)
  let givers = accent_wash_givers(style)
  let only_flash = fn(givers: List(#(String, String))) {
    list.all(givers, fn(giver) {
      string.contains(giver.0, ".flash") && giver.1 == "background"
    })
  }
  assert givers != [] as "a rule backs the flashed row with the accent wash"
  assert only_flash(givers)
  let on_a_card = style <> "\n.card {\n  background: var(--accent-wash);\n}\n"
  assert !only_flash(accent_wash_givers(on_a_card))
  let as_text = style <> "\n.flash {\n  color: var(--accent-wash);\n}\n"
  assert !only_flash(accent_wash_givers(as_text))
}

/// Each `selector property` of the stylesheet that gives a translucent role to
/// anything but a `background` or a `fill`, in file order.
fn wash_misuses(style_css: String, washes: List(String)) -> List(String) {
  let rules = support.rules(style_css)
  list.flat_map(washes, fn(wash) { givers_of(rules, wash) })
  |> list.filter(fn(giver) { !list.contains(["background", "fill"], giver.1) })
  |> list.map(fn(giver) { giver.0 <> " " <> giver.1 })
}

pub fn a_translucent_role_fills_or_backs_a_shape_and_never_draws_text_or_a_line_test() -> Nil {
  use <- owned_test.run(5000)

  // The roles with an alpha on either side, in the palette's order: the four
  // washes and the trail. `support.colour` refuses an alpha, so a pair check
  // cannot take them; their rule is that they shade a shape.
  let palette = source.read(support.palette_path)
  let washes = support.translucent_roles(palette)
  assert washes
    == [
      "--accent-wash",
      "--accent-trail",
      "--data-wash",
      "--warn-wash",
      "--bad-wash",
    ]

  // A role with an alpha on one side only is one too.
  let half_clear =
    string.replace(
      palette,
      "--ok: light-dark(#1a6b5d, #56c7b0);",
      "--ok: light-dark(#1a6b5d, rgba(86, 199, 176, 0.5));",
    )
  assert half_clear != palette as "the planted edit applied"
  assert support.translucent_roles(half_clear)
    == [
      "--accent-wash",
      "--accent-trail",
      "--data-wash",
      "--ok",
      "--warn-wash",
      "--bad-wash",
    ]

  // The stylesheet gives them to a background or a fill only.
  let style = source.read(support.style_path)
  assert wash_misuses(style, washes) == []

  // The check can fail: a stroke, a text colour, a border and a rule inside a
  // keyframes block each name a wash, and a background or a fill passes.
  assert wash_misuses(
      style <> "\n.planted {\n  stroke: var(--data-wash);\n}\n",
      washes,
    )
    == [".planted stroke"]
  assert wash_misuses(
      style <> "\n.planted {\n  color: var(--accent-wash);\n}\n",
      washes,
    )
    == [".planted color"]
  assert wash_misuses(
      style
        <> "\n@keyframes planted {\n  50% {\n    border-color: var(--bad-wash);\n  }\n}\n",
      washes,
    )
    == ["50% border-color"]
  assert wash_misuses(
      style
        <> "\n.planted {\n  background: var(--warn-wash);\n  fill: var(--data-wash);\n}\n",
      washes,
    )
    == []
}

/// The rules of a text, or why the reader does not take it.
fn read(css: String) -> Result(List(Rule), ReadProblem) {
  support.read_rules(css)
}

pub fn the_stylesheet_reader_reads_media_and_keyframes_blocks_and_refuses_unbalanced_braces_test() -> Nil {
  use <- owned_test.run(5000)

  // Flat CSS reads as it did: each rule at the top level, with no at-rule head.
  assert read(".a { color: red; margin: 0; } .b { top: 1px; }")
    == Ok([
      Rule(
        ".a",
        [
          Declaration("color", "red"),
          Declaration("margin", "0"),
        ],
        within: "",
      ),
      Rule(".b", [Declaration("top", "1px")], within: ""),
    ])
  let palette = source.read(support.palette_path)
  let assert Ok(palette_rules) = read(palette) as "the palette reads"
  assert list.map(palette_rules, fn(rule) { #(rule.selector, rule.within) })
    == [
      #(":root", ""),
      #(":root[data-theme=\"light\"]", ""),
      #(":root[data-theme=\"dark\"]", ""),
    ]

  // A block of a media query or of keyframes is read as the rules inside it,
  // each carrying the head of the block it sits in, and a rule after the block
  // is at the top level again.
  let nested =
    "@media (prefers-reduced-motion: reduce) { .a { animation: none; } }
@keyframes x { 0% { opacity: 0; } 100% { opacity: 1; } }
.b { margin: 0; }"
  assert read(nested)
    == Ok([
      Rule(
        ".a",
        [Declaration("animation", "none")],
        within: "@media (prefers-reduced-motion: reduce)",
      ),
      Rule("0%", [Declaration("opacity", "0")], within: "@keyframes x"),
      Rule("100%", [Declaration("opacity", "1")], within: "@keyframes x"),
      Rule(".b", [Declaration("margin", "0")], within: ""),
    ])

  // An at-rule that holds declarations (a font face) is one rule, as before.
  assert read("@font-face { font-family: \"A\"; }")
    == Ok([
      Rule("@font-face", [Declaration("font-family", "\"A\"")], within: ""),
    ])

  // The reader can refuse: a brace with no pair, text outside a block, and a block
  // nested deeper than one at-rule.
  assert read(".a { color: red;") == Error(UnclosedBlock)
  assert read("@media x { .a { color: red; }") == Error(UnclosedBlock)
  assert read(".a { color: red; } }") == Error(ClosingWithoutOpening)
  assert read(".a { color: red; } stray") == Error(StrayText("stray"))
  assert read(".a { .b { color: red; } }") == Error(BlockTooDeep(".a"))
  assert read("@media x { @media y { .a { color: red; } } }")
    == Error(BlockTooDeep("@media y"))
}

pub fn every_animation_in_the_stylesheet_is_switched_off_under_reduced_motion_test() -> Nil {
  use <- owned_test.run(5000)

  // The rule (WCAG 2.2.2, technique C39): a selector that animates has a rule of
  // `@media (prefers-reduced-motion: reduce)` that sets its animation to none.
  let style = source.read(support.style_path)
  assert support.animations_left_running(style) == []

  let covered =
    ".dot { animation: travel 2s linear infinite; }
.flash { animation: glow 1.4s ease-out 3; }
.still { animation: none; }
@keyframes travel { 0% { opacity: 0; } 100% { opacity: 1; } }
@media (prefers-reduced-motion: reduce) {
  .dot { animation: none; }
  .flash { animation: none; }
}"
  assert support.animations_left_running(covered) == []

  // The check can fail: a media rule dropped, a media query for another thing,
  // and a media rule that sets some other animation.
  let dropped =
    ".dot { animation: travel 2s linear infinite; }
.flash { animation: glow 1.4s ease-out 3; }
@media (prefers-reduced-motion: reduce) {
  .dot { animation: none; }
}"
  assert support.animations_left_running(dropped) == [".flash"]
  let other_query =
    ".dot { animation: travel 2s linear infinite; }
@media (min-width: 800px) {
  .dot { animation: none; }
}"
  assert support.animations_left_running(other_query) == [".dot"]
  let still_moving =
    ".dot { animation: travel 2s linear infinite; }
@media (prefers-reduced-motion: reduce) {
  .dot { animation: slow 8s linear infinite; }
}"
  assert support.animations_left_running(still_moving) == [".dot"]
}

/// The rules of the Coverage page: each rule whose selector begins with its
/// `.coverage` class.
fn coverage_rules(style_css: String) -> List(Rule) {
  list.filter(support.rules(style_css), fn(rule) {
    string.starts_with(rule.selector, ".coverage")
  })
}

/// The role named by each `var(--role)` in a value.
fn roles_in(value: String) -> List(String) {
  case string.split(value, "var(") {
    [] -> []
    [_, ..pieces] ->
      list.filter_map(pieces, fn(piece) {
        string.split_once(piece, ")") |> result.map(fn(split) { split.0 })
      })
  }
}

/// What is wrong with the Coverage page's rules, one line each: a value that
/// names a raw colour, a role the palette does not give as a light and a dark
/// value (a font is not a colour), an animation or a transition, and a text
/// block that does not scroll sideways inside itself (`overflow-x` of `auto` or
/// `scroll`, `white-space` of `pre` so that a line is not wrapped, and
/// `max-width` of `100%` so that the block is never wider than the page).
fn coverage_problems(style_css: String, palette_css: String) -> List(String) {
  let given = support.palette_roles(palette_css)
  let rules = coverage_rules(style_css)
  let colours =
    list.flat_map(rules, fn(rule) {
      list.flat_map(rule.declarations, fn(declaration) {
        let where = rule.selector <> ": " <> declaration.property
        let raw = case
          list.any(["#", "rgb", "hsl", "light-dark("], string.contains(
            declaration.value,
            _,
          ))
        {
          True -> [where <> " names a raw colour: " <> declaration.value]
          False -> []
        }
        // A font is a variable of the stylesheet, not a colour with two sides.
        let roles = case string.starts_with(declaration.property, "font") {
          True -> []
          False -> roles_in(declaration.value)
        }
        let without_pair =
          list.filter_map(roles, fn(role) {
            let pair =
              support.value_of(given, role)
              |> result.replace_error(Nil)
              |> result.try(fn(value) {
                support.light_dark_sides(value) |> result.replace_error(Nil)
              })
            case pair {
              Ok(_) -> Error(Nil)
              Error(Nil) ->
                Ok(
                  where
                  <> " names "
                  <> role
                  <> ", which has no light and dark value",
                )
            }
          })
        list.append(raw, without_pair)
      })
    })
  let moving =
    list.flat_map(rules, fn(rule) {
      list.filter_map(rule.declarations, fn(declaration) {
        case
          string.starts_with(declaration.property, "animation")
          || string.starts_with(declaration.property, "transition")
        {
          True -> Ok(rule.selector <> " sets " <> declaration.property)
          False -> Error(Nil)
        }
      })
    })
  list.flatten([colours, moving, coverage_scroll_problems(rules)])
}

/// What is wrong with the text block's rule: it is missing, or it does not
/// scroll sideways inside itself.
fn coverage_scroll_problems(rules: List(Rule)) -> List(String) {
  case support.declarations_of(rules, ".coverage-text") {
    Error(Nil) -> [".coverage-text has no rule"]
    Ok(declarations) -> {
      let scrolls =
        list.any(["overflow-x", "overflow"], fn(property) {
          case support.value_of(declarations, property) {
            Ok("auto") | Ok("scroll") -> True
            _ -> False
          }
        })
      let unscrolled = case scrolls {
        True -> []
        False -> [".coverage-text does not set overflow-x to auto or scroll"]
      }
      let unset =
        list.filter_map(
          [#("white-space", "pre"), #("max-width", "100%")],
          fn(want) {
            case support.value_of(declarations, want.0) == Ok(want.1) {
              True -> Error(Nil)
              False ->
                Ok(".coverage-text does not set " <> want.0 <> " to " <> want.1)
            }
          },
        )
      list.append(unscrolled, unset)
    }
  }
}

pub fn the_coverage_stylesheet_uses_palette_roles_only_has_a_light_and_a_dark_value_has_no_animation_and_scrolls_the_block_inside_itself_test() -> Nil {
  use <- owned_test.run(5000)

  // The page's rules take their colours from palette roles that have a light
  // and a dark value, move nothing, and scroll the block's long lines inside the
  // block (a line of 10,000 characters is as wide as the tool printed it, and
  // the page itself does not scroll sideways).
  let style = source.read(support.style_path)
  let palette = source.read(support.palette_path)
  assert coverage_problems(style, palette) == []

  // The check can fail. A block that scrolls, as the rules read it:
  let block =
    ".coverage-text { overflow-x: auto; white-space: pre; max-width: 100%; }\n"
  assert coverage_problems(block, palette) == []
  // no rule for the block; a block that wraps, or has no scroll or no limit;
  assert coverage_problems("", palette) == [".coverage-text has no rule"]
  assert coverage_problems(".coverage-text { white-space: pre-wrap; }", palette)
    == [
      ".coverage-text does not set overflow-x to auto or scroll",
      ".coverage-text does not set white-space to pre",
      ".coverage-text does not set max-width to 100%",
    ]
  // a raw colour and a role the palette does not name;
  assert coverage_problems(block <> ".coverage-head { color: #fff; }", palette)
    == [".coverage-head: color names a raw colour: #fff"]
  assert coverage_problems(
      block <> ".coverage-head { color: var(--acent); }",
      palette,
    )
    == [
      ".coverage-head: color names --acent, which has no light and dark value",
    ]
  // a role that has one value for both themes;
  let one_value =
    string.replace(
      palette,
      "--data: light-dark(#376b1a, #9bd35a);",
      "--data: #9bd35a;",
    )
  assert one_value != palette as "the planted edit applied"
  assert coverage_problems(
      block <> ".coverage-clean { color: var(--data); }",
      one_value,
    )
    == [
      ".coverage-clean: color names --data, which has no light and dark value",
    ]
  // an animation and a transition; and a rule of another page is not read.
  assert coverage_problems(
      block <> ".coverage-status { animation: glow 1s; transition: color 1s; }",
      palette,
    )
    == [
      ".coverage-status sets animation",
      ".coverage-status sets transition",
    ]
  assert coverage_problems(block <> ".zone { color: #fff; }", palette) == []
  // and a font is not read as a colour.
  assert coverage_problems(
      block <> ".coverage-head { font: 12px/1.5 var(--font-code); }",
      palette,
    )
    == []
}
