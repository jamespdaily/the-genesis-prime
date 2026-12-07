//// What the dashboard's palette and page tests share: the paths of the
//// repository files they read, a reader of their flat CSS (rules and declarations), the
//// palette's `light-dark` values, WCAG 2 contrast, and the table of colour
//// pairs the stylesheet draws.
////
//// The reader takes rules at the top level and the rules inside one level of
//// at-rule block (`@media`, `@keyframes`), which is all `palette.css` and
//// `style.css` hold; a block deeper than that stops the test.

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

/// The rules of CSS text in file order, as `read_rules` reads them. A text the
/// reader refuses stops the test.
pub fn rules(css: String) -> List(Rule) {
  case read_rules(css) {
    Ok(rules) -> rules
    Error(problem) ->
      panic as { "the CSS is not read: " <> string.inspect(problem) }
  }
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

/// A block the reader has opened and not yet closed: its head, and whether a
/// block has opened inside it (it then holds rules, not declarations).
type Frame {
  Frame(head: String, holds_blocks: Bool)
}

/// The rules of CSS text in file order, with the blocks of an at-rule read as
/// the rules inside them (each carries the at-rule's head in `within`), or why
/// the text is not read: a brace without its pair, text outside a block, or a
/// block nested deeper than one at-rule. An at-rule that holds declarations
/// (`@font-face`) is one rule whose selector is its head. A brace inside a
/// string or a comment is not told from a block's: the stylesheets hold none.
pub fn read_rules(css: String) -> Result(List(Rule), ReadProblem) {
  scan(string.to_graphemes(without_comments(css)), "", [], [])
}

fn scan(
  rest: List(String),
  text: String,
  open: List(Frame),
  found: List(Rule),
) -> Result(List(Rule), ReadProblem) {
  case rest {
    [] ->
      case open, string.trim(text) {
        [_, ..], _ -> Error(UnclosedBlock)
        [], "" -> Ok(list.reverse(found))
        [], stray -> Error(StrayText(squeeze(stray)))
      }
    ["{", ..rest] -> {
      use open <- result.try(open_block(head: squeeze(text), inside: open))
      scan(rest, "", open, found)
    }
    ["}", ..rest] ->
      case open {
        [] -> Error(ClosingWithoutOpening)
        [frame, ..outer] -> {
          use found <- result.try(close_block(frame, text, outer, found))
          scan(rest, "", outer, found)
        }
      }
    [grapheme, ..rest] -> scan(rest, text <> grapheme, open, found)
  }
}

/// The blocks open after a `{` whose head is `head`: a block may open at the top
/// level or inside an at-rule that is itself at the top level.
fn open_block(
  head head: String,
  inside open: List(Frame),
) -> Result(List(Frame), ReadProblem) {
  use outer <- result.try(case open {
    [] -> Ok([])
    [Frame(head: parent, ..), ..outer] ->
      case outer == [] && string.starts_with(parent, "@") {
        True -> Ok([Frame(head: parent, holds_blocks: True)])
        False -> Error(BlockTooDeep(parent))
      }
  })
  case string.contains(head, ";") {
    True -> Error(StrayText(head))
    False -> Ok([Frame(head:, holds_blocks: False), ..outer])
  }
}

/// The rules found after a `}` that closes `frame`, whose last text is `text`: a
/// block that holds declarations is a rule, one that holds blocks is not.
fn close_block(
  frame: Frame,
  text: String,
  outer: List(Frame),
  found: List(Rule),
) -> Result(List(Rule), ReadProblem) {
  let body = string.trim(text)
  case frame.holds_blocks, body {
    True, "" -> Ok(found)
    True, _ -> Error(StrayText(squeeze(body)))
    False, _ -> {
      let within = case outer {
        [Frame(head:, ..), ..] -> head
        [] -> ""
      }
      Ok([
        Rule(selector: frame.head, declarations: declarations(body), within:),
        ..found
      ])
    }
  }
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

/// The text between each `start` in `text` and the next `stop`, or to the end of
/// the text when no `stop` follows.
pub fn between(
  text: String,
  start start: String,
  stop stop: String,
) -> List(String) {
  case string.split(text, start) {
    [] -> []
    [_, ..pieces] ->
      list.map(pieces, fn(piece) {
        case string.split_once(piece, stop) {
          Ok(#(inside, _)) -> inside
          Error(Nil) -> piece
        }
      })
  }
}

/// The role named by each `var(--role)` in `text`.
pub fn roles_used(text: String) -> List(String) {
  between(text, start: "var(", stop: ")")
}

/// The declarations of the first rule at the top level with this selector.
pub fn declarations_of(
  rules rules: List(Rule),
  selector selector: String,
) -> Result(List(Declaration), Nil) {
  list.find(rules, fn(rule) { rule.within == "" && rule.selector == selector })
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

/// The colour of a palette role on one side, its alpha kept.
fn role_side(roles: List(Declaration), role: String, scheme: Scheme) -> Colour {
  let assert Ok(value) = value_of(roles, role) as "the palette gives the role"
  let assert Ok(#(light, dark)) = light_dark_sides(value)
    as "the role is a light-dark pair"
  let side = case scheme {
    Light -> light
    Dark -> dark
  }
  let assert Ok(colour) = parse_colour(side) as "the side is a colour"
  colour
}

/// The opaque colour of a palette role on one side. A role the palette lacks, a
/// side that is not a colour, or a colour with an alpha stops the test: the
/// contrast of a wash is `wash_over`'s.
pub fn colour(
  roles roles: List(Declaration),
  role role: String,
  scheme scheme: Scheme,
) -> Colour {
  let colour = role_side(roles, role, scheme)
  assert colour.alpha == 1.0 as "the contrast reader takes opaque colours"
  colour
}

/// The opaque colour a translucent `wash` role makes when it is laid over the
/// opaque `base` role: each channel is the wash's channel times its alpha plus
/// the base's times what the alpha leaves, rounded to a whole number.
pub fn wash_over(
  roles roles: List(Declaration),
  wash wash: String,
  base base: String,
  scheme scheme: Scheme,
) -> Colour {
  let top = role_side(roles, wash, scheme)
  let under = colour(roles:, role: base, scheme:)
  let mix = fn(over: Int, below: Int) {
    float.round(
      int.to_float(over)
      *. top.alpha
      +. int.to_float(below)
      *. { 1.0 -. top.alpha },
    )
  }
  Colour(
    red: mix(top.red, under.red),
    green: mix(top.green, under.green),
    blue: mix(top.blue, under.blue),
    alpha: 1.0,
  )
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
/// `.zone`, `.controls button`, `.zone-picture` and the pictures of the
/// Overview the surface, `.log-body` the log ground, `.track` the raised track
/// under a chart's plot. `property` is `color` for text, `border-bottom-color`
/// for the tab underline, and `stroke` or `fill` for a picture.
pub type Pair {
  Pair(
    foreground: String,
    background: String,
    kind: Kind,
    property: String,
    selectors: List(String),
  )
}

/// The selectors of the rules outside any block that set `animation` (or
/// `animation-name`) to something other than `none` and that no rule of the
/// block `@media (prefers-reduced-motion: reduce)` sets to `none` under the same
/// selector. WCAG 2.2.2 and technique C39.
pub fn animations_left_running(css: String) -> List(String) {
  let all = rules(css)
  let animation_values = fn(rule: Rule) {
    list.filter_map(rule.declarations, fn(declaration) {
      case
        list.contains(["animation", "animation-name"], declaration.property)
      {
        True -> Ok(declaration.value)
        False -> Error(Nil)
      }
    })
  }
  let stilled =
    list.filter(all, fn(rule) {
      rule.within == "@media (prefers-reduced-motion: reduce)"
      && list.contains(animation_values(rule), "none")
    })
    |> list.map(fn(rule) { rule.selector })
  list.filter(all, fn(rule) {
    rule.within == ""
    && list.any(animation_values(rule), fn(value) { value != "none" })
  })
  |> list.map(fn(rule) { rule.selector })
  |> list.filter(fn(selector) { !list.contains(stilled, selector) })
  |> list.unique
}

/// The roles of the text a flashed row draws in its own colour, and the roles
/// whose text is measured on the accent wash laid over the card: the row's mark
/// and the warn colour of a restart's state.
pub const flash_text_roles = ["--accent", "--warn"]

/// The roles a rule gives as a box's or a shape's backdrop, as `#(selector,
/// property, role)`: no mark is drawn in them, so they are no foreground and
/// have no pair. The charts' track is the background of the pairs on `--raised`.
pub const backdrops = [#(".track", "fill", "--raised")]

/// Every colour pair the stylesheet draws, with the selectors that draw it. The
/// on-accent pair has no selector: no rule uses that role yet. The translucent
/// roles are in no pair: they shade a shape and draw no text or line.
pub fn pairs() -> List(Pair) {
  let text = fn(foreground, background, selectors) {
    Pair(foreground:, background:, kind: Text, property: "color", selectors:)
  }
  let picture_text = fn(foreground, background, selectors) {
    Pair(foreground:, background:, kind: Text, property: "fill", selectors:)
  }
  let stroke = fn(foreground, background, selectors) {
    Pair(
      foreground:,
      background:,
      kind: Graphic,
      property: "stroke",
      selectors:,
    )
  }
  let shape = fn(foreground, background, selectors) {
    Pair(foreground:, background:, kind: Graphic, property: "fill", selectors:)
  }
  [
    text("--text", "--ground", [
      "body",
      ".tabs a[aria-current=\"page\"]",
      ".theme-toggle:hover",
    ]),
    text("--text", "--surface", [
      ".role-text .state",
      ".zone",
      ".controls button",
    ]),
    text("--text", "--log-ground", [".line", ".coverage-text"]),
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
    text("--accent", "--ground", [".subtitle", ".coverage-breach"]),
    text("--data", "--ground", [".coverage-clean"]),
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
    // The Overview's picture, drawn on the surface. Meaning is in the words and
    // the dash style as well; the roles never carry it alone.
    picture_text("--text", "--surface", [".part text"]),
    picture_text("--text-dim", "--surface", [".link text", ".chart text"]),
    stroke("--ok", "--surface", [".part.role-ok rect"]),
    stroke("--warn", "--surface", [".part.role-warn rect"]),
    stroke("--bad", "--surface", [".part.role-bad rect"]),
    stroke("--text-dim", "--surface", [
      ".part.client rect",
      ".link.unmeasured line",
      ".link.unreadable line",
    ]),
    stroke("--data", "--surface", [".link.game line"]),
    shape("--accent", "--surface", [".link-dot"]),
    // The charts: a legend line and the axis sit on the card, and the track,
    // the lines, the dots and the "No sample yet" caption sit on the raised
    // track, so each has its pair on both where it is drawn on both.
    picture_text("--text-dim", "--raised", [".chart text"]),
    stroke("--text-faint", "--surface", [".chart .axis"]),
    stroke("--text-faint", "--raised", [".chart .axis"]),
    stroke("--data", "--surface", [".series.busy", ".series.memory"]),
    stroke("--data", "--raised", [".series.busy", ".series.memory"]),
    stroke("--accent", "--surface", [".series.processes"]),
    stroke("--accent", "--raised", [".series.processes"]),
    shape("--data", "--raised", [".dot.busy", ".dot.memory"]),
    shape("--accent", "--raised", [".dot.processes"]),
  ]
}
