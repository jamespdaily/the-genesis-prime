//// What the dashboard's palette and page tests share: the paths of the
//// repository files they read, a reader of their flat CSS (rules and declarations), the
//// palette's `light-dark` values, WCAG 2 contrast, and the table of colour
//// pairs the stylesheet draws.
////
//// The reader takes flat CSS only (a rule inside a rule stops the test), which
//// is all `palette.css` and `style.css` hold.

import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// Where the tests read the dashboard's files, relative to the repository.
pub const dashboard_folder = "dev/tools/dashboard"

pub const palette_path = "dev/tools/dashboard/palette.css"

pub const style_path = "dev/tools/dashboard/style.css"

/// One `property: value` of a rule, the value with its white space squeezed to
/// single spaces.
pub type Declaration {
  Declaration(property: String, value: String)
}

/// A rule of the stylesheet: its selector, its declarations, and the head of
/// the at-rule block it sits in (`@media (...)` or `@keyframes name`), or `""`
/// for a rule of the top level.
pub type Rule {
  Rule(selector: String, declarations: List(Declaration), within: String)
}

/// The rules of flat CSS text in file order. At-rules with a block (`@font-face`)
/// are rules whose selector is the at-rule's head.
pub fn rules(css: String) -> List(Rule) {
  without_comments(css)
  |> string.split("}")
  |> list.filter_map(fn(chunk) {
    case string.split(chunk, "{") {
      [selector, body] ->
        Ok(Rule(
          selector: squeeze(selector),
          declarations: declarations(body),
          within: "",
        ))
      [text] ->
        case string.trim(text) {
          "" -> Error(Nil)
          _ -> panic as "CSS text outside a block"
        }
      _ ->
        panic as "the CSS holds a block inside a block, which the reader does not take"
    }
  })
}

/// Why the reader refuses a stylesheet.
pub type ReadProblem {
  /// A `{` that no `}` closes.
  UnclosedBlock
  /// A `}` that closes no `{`.
  ClosingWithoutOpening
  /// Text that belongs to no block, or a block head that holds a `;`.
  StrayText(text: String)
  /// A block inside a rule that is not an at-rule, or inside a block of an
  /// at-rule's block.
  BlockTooDeep(head: String)
}

/// The rules of CSS text in file order, with the blocks of an at-rule read as
/// the rules inside them (each carries the at-rule's head in `within`), or why
/// the text is not read: a brace without its pair, text outside a block, or a
/// block nested deeper than one at-rule.
pub fn read_rules(_css: String) -> Result(List(Rule), ReadProblem) {
  panic as "the reader of media and keyframes blocks is not built"
}

fn declarations(body: String) -> List(Declaration) {
  string.split(body, ";")
  |> list.filter_map(fn(text) {
    case string.split_once(text, ":") {
      Ok(#(property, value)) ->
        Ok(Declaration(property: string.trim(property), value: squeeze(value)))
      Error(Nil) -> Error(Nil)
    }
  })
}

/// The text with each run of white space made one space and the ends trimmed.
pub fn squeeze(text: String) -> String {
  text
  |> string.replace("\n", " ")
  |> string.replace("\t", " ")
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" })
  |> string.join(" ")
}

pub fn without_comments(css: String) -> String {
  case string.split(css, "/*") {
    [] -> ""
    [first, ..rest] ->
      list.fold(rest, first, fn(kept, piece) {
        case string.split_once(piece, "*/") {
          Ok(#(_, after)) -> kept <> after
          Error(Nil) -> panic as "a comment in the CSS is not closed"
        }
      })
  }
}

/// The declarations of the first rule with this selector.
pub fn declarations_of(
  rules rules: List(Rule),
  selector selector: String,
) -> Result(List(Declaration), Nil) {
  list.find(rules, fn(rule) { rule.selector == selector })
  |> result.map(fn(rule) { rule.declarations })
}

/// The value of the first declaration of this property.
pub fn value_of(
  declarations declarations: List(Declaration),
  property property: String,
) -> Result(String, Nil) {
  list.find(declarations, fn(declaration) { declaration.property == property })
  |> result.map(fn(declaration) { declaration.value })
}

/// The roles of the palette that have an alpha on either side, in the palette's
/// order: the washes, which shade a shape and are never text or a line.
pub fn translucent_roles(palette_css: String) -> List(String) {
  let has_alpha = fn(side) {
    parse_colour(side)
    |> result.map(fn(colour) { colour.alpha <. 1.0 })
    |> result.unwrap(False)
  }
  palette_roles(palette_css)
  |> list.filter(fn(declaration) {
    light_dark_sides(declaration.value)
    |> result.map(fn(sides) { has_alpha(sides.0) || has_alpha(sides.1) })
    |> result.unwrap(False)
  })
  |> list.map(fn(declaration) { declaration.property })
}

/// The custom properties of the palette's `:root` rule: every colour and font
/// role it gives.
pub fn palette_roles(palette_css: String) -> List(Declaration) {
  let assert Ok(root) = declarations_of(rules(palette_css), ":root")
    as "the palette has a :root rule"
  list.filter(root, fn(declaration) {
    string.starts_with(declaration.property, "--")
  })
}

/// The parts of `text` between commas that sit outside any parentheses, each
/// trimmed.
pub fn split_top_level(text: String) -> List(String) {
  let #(_, last, parts) =
    list.fold(string.to_graphemes(text), #(0, "", []), fn(state, grapheme) {
      let #(depth, current, parts) = state
      case grapheme {
        "(" -> #(depth + 1, current <> grapheme, parts)
        ")" -> #(depth - 1, current <> grapheme, parts)
        "," if depth == 0 -> #(depth, "", [current, ..parts])
        _ -> #(depth, current <> grapheme, parts)
      }
    })
  list.reverse([last, ..parts]) |> list.map(string.trim)
}

/// Why a palette value is not a `light-dark(light, dark)` pair of colours.
pub type ValueProblem {
  NotLightDark
  MissingSide
  NotAColour(text: String)
  NotSixDigitHex(digits: String)
  NotFourNumbers
  ChannelAbove255(text: String)
  ChannelNotANumber(text: String)
  AlphaOutOfRange(text: String)
}

/// The problem as one line of words.
pub fn describe(problem: ValueProblem) -> String {
  case problem {
    NotLightDark -> "is not a light-dark(light, dark) pair"
    MissingSide -> "light-dark( does not hold a light side and a dark side"
    NotAColour(text:) -> "is neither #rrggbb nor rgba(r, g, b, a): " <> text
    NotSixDigitHex(digits:) -> "is not a six digit hex colour: #" <> digits
    NotFourNumbers -> "rgba( does not hold four numbers"
    ChannelAbove255(text:) -> "channel " <> text <> " is above 255"
    ChannelNotANumber(text:) ->
      "channel " <> text <> " is not a number from 0 to 255"
    AlphaOutOfRange(text:) -> "alpha " <> text <> " is not a number from 0 to 1"
  }
}

/// The two sides of a `light-dark(light, dark)` value, or why it is not one.
pub fn light_dark_sides(
  value: String,
) -> Result(#(String, String), ValueProblem) {
  use <- bool.guard(
    when: !{
      string.starts_with(value, "light-dark(") && string.ends_with(value, ")")
    },
    return: Error(NotLightDark),
  )
  case split_top_level(string.slice(value, 11, string.length(value) - 12)) {
    [light, dark] if light != "" && dark != "" -> Ok(#(light, dark))
    _ -> Error(MissingSide)
  }
}

/// A colour as the palette writes it: red, green and blue 0 to 255, alpha 0 to 1.
pub type Colour {
  Colour(red: Int, green: Int, blue: Int, alpha: Float)
}

/// A `#rrggbb` or an `rgba(r, g, b, a)` colour, or why the text is not one. A
/// channel above 255 or an alpha outside 0 to 1 is refused.
pub fn parse_colour(text: String) -> Result(Colour, ValueProblem) {
  case text {
    "#" <> digits -> parse_hex(digits)
    _ -> {
      use <- bool.guard(
        when: !{
          string.starts_with(text, "rgba(") && string.ends_with(text, ")")
        },
        return: Error(NotAColour(text:)),
      )
      parse_rgba(string.slice(text, 5, string.length(text) - 6))
    }
  }
}

fn parse_hex(digits: String) -> Result(Colour, ValueProblem) {
  let pair = fn(start) { string.slice(digits, start, 2) |> int.base_parse(16) }
  case string.length(digits), pair(0), pair(2), pair(4) {
    6, Ok(red), Ok(green), Ok(blue) ->
      Ok(Colour(red:, green:, blue:, alpha: 1.0))
    _, _, _, _ -> Error(NotSixDigitHex(digits:))
  }
}

fn parse_rgba(inside: String) -> Result(Colour, ValueProblem) {
  case split_top_level(inside) {
    [red, green, blue, alpha] -> {
      use red <- result.try(parse_channel(red))
      use green <- result.try(parse_channel(green))
      use blue <- result.try(parse_channel(blue))
      use alpha <- result.try(parse_alpha(alpha))
      Ok(Colour(red:, green:, blue:, alpha:))
    }
    _ -> Error(NotFourNumbers)
  }
}

fn parse_channel(text: String) -> Result(Int, ValueProblem) {
  case int.parse(text) {
    Ok(channel) if channel > 255 -> Error(ChannelAbove255(text:))
    Ok(channel) if channel >= 0 -> Ok(channel)
    _ -> Error(ChannelNotANumber(text:))
  }
}

fn parse_alpha(text: String) -> Result(Float, ValueProblem) {
  let parsed = case float.parse(text) {
    Ok(alpha) -> Ok(alpha)
    Error(Nil) -> int.parse(text) |> result.map(int.to_float)
  }
  case parsed {
    Ok(alpha) if alpha >=. 0.0 && alpha <=. 1.0 -> Ok(alpha)
    _ -> Error(AlphaOutOfRange(text:))
  }
}

/// Which side of a palette role a test reads.
pub type Scheme {
  Light
  Dark
}

/// The opaque colour of a palette role on one side. A role the palette lacks, a
/// side that is not a colour, or a colour with an alpha stops the test: the
/// contrast of a wash is not this reader's.
pub fn colour(
  roles roles: List(Declaration),
  role role: String,
  scheme scheme: Scheme,
) -> Colour {
  let assert Ok(value) = value_of(roles, role) as "the palette gives the role"
  let assert Ok(#(light, dark)) = light_dark_sides(value)
    as "the role is a light-dark pair"
  let side = case scheme {
    Light -> light
    Dark -> dark
  }
  let assert Ok(colour) = parse_colour(side) as "the side is a colour"
  assert colour.alpha == 1.0 as "the contrast reader takes opaque colours"
  colour
}

/// The opaque colour a translucent `wash` role makes when it is laid over the
/// opaque `base` role: each channel is the wash's channel times its alpha plus
/// the base's times what the alpha leaves, rounded to a whole number.
pub fn wash_over(
  roles _roles: List(Declaration),
  wash _wash: String,
  base _base: String,
  scheme _scheme: Scheme,
) -> Colour {
  panic as "laying a wash over a base is not built"
}

/// WCAG 2.x contrast ratio of two opaque colours: (lighter luminance + 0.05)
/// over (darker luminance + 0.05).
pub fn contrast(first: Colour, second: Colour) -> Float {
  let first = luminance(first)
  let second = luminance(second)
  case first >. second {
    True -> { first +. 0.05 } /. { second +. 0.05 }
    False -> { second +. 0.05 } /. { first +. 0.05 }
  }
}

/// WCAG 2.x relative luminance of an sRGB colour.
fn luminance(colour: Colour) -> Float {
  0.2126
  *. linear(colour.red)
  +. 0.7152
  *. linear(colour.green)
  +. 0.0722
  *. linear(colour.blue)
}

fn linear(channel: Int) -> Float {
  let value = int.to_float(channel) /. 255.0
  case value <=. 0.03928 {
    True -> value /. 12.92
    False -> {
      let assert Ok(power) = float.power({ value +. 0.055 } /. 1.055, 2.4)
        as "a positive base has a power"
      power
    }
  }
}

/// What a pair of colours is for: text (WCAG 1.4.3, 4.5 to 1), the tab
/// underline or a stroke or shape fill of a picture, which are non-text marks
/// (WCAG 1.4.11, 3 to 1). The text of a picture is `Text`, set by `fill`.
pub type Kind {
  Text
  Underline
  Graphic
}

/// A foreground role drawn on a background role by these `style.css` selectors:
/// each sets `property` to the foreground role, on the box that holds it, whose
/// background the stylesheet gives: `body` is the ground, `.card`, `.log`,
/// `.zone`, `.zone-picture` and the pictures of the Overview the surface,
/// `.log-body` the log ground. `property` is `color` for text, `border-bottom-color` for
/// the tab underline, and `stroke` or `fill` for a picture.
pub type Pair {
  Pair(
    foreground: String,
    background: String,
    kind: Kind,
    property: String,
    selectors: List(String),
  )
}

/// The selectors of the rules outside any block that set `animation` to
/// something other than `none` and that no rule of the block `@media
/// (prefers-reduced-motion: reduce)` sets to `animation: none`.
pub fn animations_left_running(_css: String) -> List(String) {
  panic as "the reduced-motion check is not built"
}

/// Every colour pair the stylesheet draws, with the selectors that draw it. The
/// on-accent pair has no selector: no rule uses that role yet.
pub fn pairs() -> List(Pair) {
  let text = fn(foreground, background, selectors) {
    Pair(foreground:, background:, kind: Text, property: "color", selectors:)
  }
  let picture_text = fn(foreground, selectors) {
    Pair(
      foreground:,
      background: "--surface",
      kind: Text,
      property: "fill",
      selectors:,
    )
  }
  let stroke = fn(foreground, selectors) {
    Pair(
      foreground:,
      background: "--surface",
      kind: Graphic,
      property: "stroke",
      selectors:,
    )
  }
  let shape = fn(foreground, selectors) {
    Pair(
      foreground:,
      background: "--surface",
      kind: Graphic,
      property: "fill",
      selectors:,
    )
  }
  [
    text("--text", "--ground", [
      "body",
      ".tabs a[aria-current=\"page\"]",
      ".theme-toggle:hover",
    ]),
    text("--text", "--surface", [".role-text .state", ".zone"]),
    text("--text", "--log-ground", [".line"]),
    text("--text-dim", "--ground", [".tabs a", "h2", ".theme-toggle"]),
    text("--text-dim", "--surface", [
      ".empty",
      ".fact .detail",
      ".fact .why",
      ".log-head h3",
      ".zone .worlds",
    ]),
    text("--text-faint", "--surface", [
      ".label",
      ".fact .name",
      ".log-head .path",
    ]),
    text("--text-faint", "--log-ground", [".line .cut"]),
    text("--accent", "--log-ground", [".mark"]),
    Pair(
      foreground: "--accent",
      background: "--ground",
      kind: Underline,
      property: "border-bottom-color",
      selectors: [".tabs a[aria-current=\"page\"]"],
    ),
    text("--data", "--surface", [".role-data .state"]),
    text("--ok", "--surface", [".role-ok .state", ".status.role-ok"]),
    text("--warn", "--surface", [".role-warn .state", ".status.role-warn"]),
    text("--bad", "--surface", [".role-bad .state", ".status.role-bad"]),
    text("--ok", "--log-ground", [".line.role-ok"]),
    text("--warn", "--log-ground", [".line.role-warn"]),
    text("--bad", "--log-ground", [".line.role-bad"]),
    text("--on-accent", "--accent", []),
    text("--idle", "--surface", [".role-idle .state"]),
    // The Overview's picture and charts, drawn on the surface. Meaning is in
    // the words and the dash style as well; the roles never carry it alone.
    picture_text("--text", [".part text"]),
    picture_text("--text-dim", [".link text", ".chart text"]),
    stroke("--ok", [".part.role-ok rect"]),
    stroke("--warn", [".part.role-warn rect"]),
    stroke("--bad", [".part.role-bad rect"]),
    stroke("--text-dim", [
      ".part.client rect",
      ".link.unmeasured line",
      ".link.unreadable line",
      ".series.processes",
    ]),
    stroke("--text-faint", [".chart .axis"]),
    stroke("--data", [".link.game line", ".series.busy"]),
    stroke("--accent", [".series.memory"]),
    shape("--data", [".dot.busy"]),
    shape("--accent", [".dot.memory"]),
    shape("--text-dim", [".dot.processes"]),
  ]
}
