//// The dashboard's document and stylesheets as a reader of the files finds
//// them: no view or stylesheet names a colour of its own, the document carries
//// the theme toggle and the script that restores the choice before the
//// stylesheets load, and that script survives blocked storage. The behaviour
//// of the script in a browser is the live check (CI has no JavaScript engine);
//// these are checks of its text. Evidence: `page.gleam`; the measured fact that
//// a module script is deferred and that blocked storage throws `SecurityError`
//// on both a read and a write (Chrome 158); the ask of 2026-12-05.

import code_rule/source
import gleam/list
import gleam/pair
import gleam/result
import gleam/string
import tools/dashboard/dashboard_palette_support.{type Declaration} as support
import tools/dashboard/page
import tools/dashboard_support
import tools/owned_test

/// Each dashboard file that may not name a colour: its path and its text. Every
/// `.gleam` file of the dashboard's folder, and `style.css`.
fn colourless_files() -> List(#(String, String)) {
  let views =
    list.map(source.files(under: support.dashboard_folder), fn(file) {
      #(file.path, file.text)
    })
  [#(support.style_path, source.read(support.style_path)), ..views]
}

/// The hex colours and colour functions in `text`, each as written. A hex colour
/// is `#` and 3, 4, 6 or 8 hex digits that no word character follows.
fn raw_colours(text: String) -> List(String) {
  list.append(hex_colours(text), colour_functions(text))
}

fn hex_colours(text: String) -> List(String) {
  case string.split(text, "#") {
    [] -> []
    [_, ..pieces] ->
      list.filter_map(pieces, fn(piece) {
        let graphemes = string.to_graphemes(piece)
        let digits = list.take_while(graphemes, is_hex_digit)
        let next = list.drop(graphemes, list.length(digits)) |> list.first
        let wanted = list.contains([3, 4, 6, 8], list.length(digits))
        case wanted, next {
          True, Error(Nil) -> Ok("#" <> string.join(digits, ""))
          True, Ok(next) ->
            case is_word(next) {
              True -> Error(Nil)
              False -> Ok("#" <> string.join(digits, ""))
            }
          False, _ -> Error(Nil)
        }
      })
  }
}

fn is_hex_digit(grapheme: String) -> Bool {
  string.contains("0123456789abcdefABCDEF", grapheme)
}

fn is_word(grapheme: String) -> Bool {
  string.contains(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-",
    grapheme,
  )
}

/// The colour functions called in `text`: `name(` with no word character before.
fn colour_functions(text: String) -> List(String) {
  list.filter(
    ["rgb", "rgba", "hsl", "hsla", "oklch", "color-mix", "light-dark"],
    fn(name) {
      let pieces = string.split(text, name <> "(")
      list.take(pieces, list.length(pieces) - 1)
      |> list.any(fn(before) {
        let previous = string.slice(before, -1, 1)
        previous == "" || !is_word(previous)
      })
    },
  )
}

/// Every declaration of a colour property in `css` whose value holds more than
/// `var(--role)`, `transparent` or `none` beside a width or a line style, as
/// `selector: property: value`.
fn colour_property_problems(css: String) -> List(String) {
  support.rules(css)
  |> list.filter(fn(rule) { !string.starts_with(rule.selector, "@") })
  |> list.flat_map(fn(rule) {
    list.filter(rule.declarations, fn(declaration: Declaration) {
      is_colour_property(declaration.property)
      && !list.all(string.split(declaration.value, " "), is_colourless_token)
    })
    |> list.map(fn(declaration) {
      rule.selector <> ": " <> declaration.property <> ": " <> declaration.value
    })
  })
}

fn is_colour_property(property: String) -> Bool {
  list.contains(["background", "fill", "stroke"], property)
  || string.contains(property, "color")
  || list.any(
    ["border", "outline", "box-shadow", "text-shadow", "text-decoration"],
    fn(start) { string.starts_with(property, start) },
  )
}

/// A token of a colour property's value that is no raw colour: a role, the two
/// colour keywords the dashboard allows, a width or a line style.
fn is_colourless_token(token: String) -> Bool {
  let width = string.contains("0123456789.", string.slice(token, 0, 1))
  let role = string.starts_with(token, "var(--") && string.ends_with(token, ")")
  width
  || role
  || list.contains(
    [
      "transparent", "none", "hidden", "solid", "dashed", "dotted", "double",
      "groove", "ridge", "inset", "outset", "thin", "medium", "thick",
    ],
    token,
  )
}

/// The role named by each `var(--role)` in `text`.
fn roles_used(text: String) -> List(String) {
  case string.split(text, "var(") {
    [] -> []
    [_, ..pieces] ->
      list.map(pieces, fn(piece) {
        case string.split_once(piece, ")") {
          Ok(#(inside, _)) -> inside
          Error(Nil) -> piece
        }
      })
  }
}

/// The colour properties a pair of the contrast table can cover: `color` for
/// text, `stroke` and `fill` for a picture.
const paired_properties = ["color", "stroke", "fill"]

/// The rules that set `color`, `stroke` or `fill` to a role, as
/// `#(selector, property, role)`.
fn colour_rules(rules: List(support.Rule)) -> List(#(String, String, String)) {
  list.flat_map(rules, fn(rule) {
    list.filter_map(paired_properties, fn(property) {
      case support.value_of(rule.declarations, property) {
        Ok("var(" <> role) ->
          Ok(#(rule.selector, property, string.drop_end(role, 1)))
        Ok(_) | Error(Nil) -> Error(Nil)
      }
    })
  })
}

/// What is wrong between `css`'s colour rules and the table of pairs: a rule
/// that sets `color`, `stroke` or `fill` to a role the table gives no pair with
/// that selector and property, and a pair whose selector is no rule of `css`
/// that sets the pair's property to that role.
fn pair_problems(css: String) -> List(String) {
  let rules = support.rules(css)
  let unpaired =
    list.filter_map(colour_rules(rules), fn(row) {
      let covered =
        list.any(support.pairs(), fn(pair) {
          pair.property == row.1
          && pair.foreground == row.2
          && list.contains(pair.selectors, row.0)
        })
      case covered {
        True -> Error(Nil)
        False ->
          Ok(
            row.0
            <> " sets "
            <> row.1
            <> " to "
            <> row.2
            <> ", which has no pair",
          )
      }
    })
  let stale =
    list.flat_map(support.pairs(), fn(pair) {
      list.filter_map(pair.selectors, fn(selector) {
        let sets = case support.declarations_of(rules, selector) {
          Ok(declarations) ->
            support.value_of(declarations, pair.property)
            == Ok("var(" <> pair.foreground <> ")")
          Error(Nil) -> False
        }
        case sets {
          True -> Error(Nil)
          False ->
            Ok(
              selector
              <> " does not set "
              <> pair.property
              <> " to "
              <> pair.foreground,
            )
        }
      })
    })
  list.append(unpaired, stale)
}

pub fn no_view_or_stylesheet_names_a_raw_colour_test() -> Nil {
  use <- owned_test.run(5000)

  let files = colourless_files()
  // The folder read found the views and the stylesheet.
  let paths = list.map(files, fn(file) { file.0 })
  assert list.contains(paths, support.style_path)
  list.each(
    [
      "overview", "developer", "monitor_status", "connection_picture",
      "load_chart", "history",
    ],
    fn(module) {
      let path = support.dashboard_folder <> "/" <> module <> ".gleam"
      assert list.contains(paths, path) as { "the scan holds " <> path }
    },
  )
  assert list.contains(paths, support.dashboard_folder <> "/logs.gleam")
  assert list.contains(paths, support.dashboard_folder <> "/page.gleam")

  // No file but palette.css holds a hex colour or a colour function, `light-dark`
  // included.
  list.each(files, fn(file) {
    assert raw_colours(file.1) == [] as file.0
  })

  // Each colour property of style.css is a role, `transparent` or `none`.
  let style = source.read(support.style_path)
  assert colour_property_problems(style) == []

  // Every role a file names is a role palette.css gives.
  let given =
    list.map(support.palette_roles(source.read(support.palette_path)), fn(d) {
      d.property
    })
  list.each(files, fn(file) {
    list.each(roles_used(file.1), fn(role) {
      assert list.contains(given, role) as { file.0 <> " names " <> role }
    })
  })

  // Every colour a rule sets with `color:` has a pair in the contrast table, and
  // every pair names rules that draw it.
  assert pair_problems(style) == []

  // The checks can fail.
  assert raw_colours(".x { color: #fff; }") == ["#fff"]
  assert raw_colours("rgba(0, 0, 0, 0.5) and no_light-dark(") == ["rgba"]
  assert raw_colours("issue #12 and a word #abcdefg") == []
  assert colour_property_problems(".x { color: #fff; }") == [".x: color: #fff"]
  assert colour_property_problems(
      ".x { border-bottom: 2px solid var(--line); background: none; }",
    )
    == []
  let planted_unpaired = style <> ".x { color: var(--ok); }"
  assert pair_problems(planted_unpaired)
    == [".x sets color to --ok, which has no pair"]
  // A stroke and a fill need a pair as text does, and the idle grey never
  // draws a picture.
  let planted_stroke = style <> ".x { stroke: var(--idle); }"
  assert pair_problems(planted_stroke)
    == [".x sets stroke to --idle, which has no pair"]
  let planted_fill = style <> ".x { fill: var(--ok); }"
  assert pair_problems(planted_fill)
    == [".x sets fill to --ok, which has no pair"]
}

/// The text of every opening tag called `name` in `html`, from `<` to `>`.
fn opening_tags(html: String, name: String) -> List(String) {
  case string.split(html, "<" <> name) {
    [] -> []
    [_, ..pieces] ->
      list.filter_map(pieces, fn(piece) {
        case string.first(piece), string.split_once(piece, ">") {
          Ok(" "), Ok(#(inside, _)) | Ok(">"), Ok(#(inside, _)) ->
            Ok("<" <> name <> inside <> ">")
          _, _ -> Error(Nil)
        }
      })
  }
}

/// The value of an attribute of an opening tag.
fn attribute_value(tag: String, name: String) -> Result(String, Nil) {
  string.split_once(tag, " " <> name <> "=\"")
  |> result.try(fn(split) { string.split_once(split.1, "\"") })
  |> result.map(pair.first)
}

fn is_relative(link: String) -> Bool {
  link != "" && !string.starts_with(link, "/") && !string.contains(link, "://")
}

pub fn the_document_carries_the_theme_toggle_and_a_script_that_runs_before_the_stylesheets_test() -> Nil {
  use <- owned_test.run(5000)

  let pages = dashboard_support.pages()
  assert pages != []
  list.each(pages, fn(current) {
    let what = current.title
    let document = page.document(pages:, current:)

    // One button, in the title bar after the page links: a button that submits
    // nothing, with the toggle's class and a name.
    let assert Ok(#(_, from_bar)) =
      string.split_once(document, "<header class=\"bar\">")
      as what
    let assert Ok(#(bar, _)) = string.split_once(from_bar, "</header>") as what
    let assert Ok(#(_, after_navigation)) = string.split_once(bar, "</nav>")
      as what
    let buttons = opening_tags(after_navigation, "button")
    assert opening_tags(document, "button") == buttons as what
    let assert [button] = buttons as what
    assert attribute_value(button, "type") == Ok("button") as what
    assert attribute_value(button, "class") == Ok("theme-toggle") as what
    let assert Ok(#(_, from_button)) =
      string.split_once(after_navigation, button)
      as what
    let assert Ok(#(shown, _)) = string.split_once(from_button, "</button>")
      as what
    assert string.trim(shown) != ""
      || attribute_value(button, "aria-label") != Error(Nil)
      as what

    // One classic inline script comes before the first stylesheet link, and the
    // module script of the runtime after the stylesheet links.
    let assert Ok(#(before_links, from_links)) =
      string.split_once(document, "<link")
      as what
    assert opening_tags(before_links, "script") == ["<script>"] as what
    assert string.contains(
      before_links,
      "<script>" <> page.theme_script <> "</script>",
    )
      as what
    let assert Ok(#(links, _)) =
      string.split_once(from_links, "<script type=\"module\"")
      as what
    let stylesheets = opening_tags("<link" <> links, "link")
    assert list.map(stylesheets, attribute_value(_, "rel"))
      == [Ok("stylesheet"), Ok("stylesheet")]
      as what

    // Every link, stylesheet and runtime route is relative to the document.
    let hrefs =
      list.flatten([
        list.map(stylesheets, attribute_value(_, "href")),
        list.map(opening_tags(bar, "a"), attribute_value(_, "href")),
      ])
    assert list.length(hrefs) > 2 as what
    list.each(hrefs, fn(href) {
      let assert Ok(link) = href as what
      assert is_relative(link) as { what <> ": " <> link }
    })
    let assert [component] = opening_tags(document, "lustre-server-component")
      as what
    let assert Ok(route) = attribute_value(component, "route") as what
    assert is_relative(route) as what
  })
}

/// What is wrong with a theme script's text, one line each: it does not both
/// read and store the choice; a `localStorage` access sits outside `try` (blocked
/// storage throws on a read and on a write); the click handler is not on
/// `document`; a stored value reaches `data-theme` before being compared with
/// "light" and with "dark"; the choice is stored before `data-theme` is set.
fn script_problems(script: String) -> List(String) {
  let reads_and_stores =
    string.contains(script, "localStorage.getItem(")
    && string.contains(script, "localStorage.setItem(")
  let guarded = [
    #(reads_and_stores, "the script does not read and store the choice"),
    #(untried_accesses(script) == 0, "localStorage is touched outside try"),
  ]
  let handler = case
    string.split_once(script, "document.addEventListener(\"click\"")
  {
    Error(Nil) -> [#(False, "the click handler is not on document")]
    Ok(#(load, click)) -> [
      #(
        compares_before_setting(load),
        "a stored value reaches data-theme unchecked",
      ),
      #(
        sets_before_storing(click),
        "the choice is stored before data-theme is set",
      ),
    ]
  }
  list.filter_map(list.append(guarded, handler), fn(check) {
    case check.0 {
      True -> Error(Nil)
      False -> Ok(check.1)
    }
  })
}

/// How many `localStorage` accesses sit outside a `try {` block that is still
/// open at the access.
fn untried_accesses(script: String) -> Int {
  case string.split(script, "localStorage") {
    [] -> 0
    [first, ..accesses] -> {
      let #(_, outside) =
        list.fold(accesses, #(first, 0), fn(state, after) {
          let #(before, outside) = state
          let outside = case inside_try(before) {
            True -> outside
            False -> outside + 1
          }
          #(before <> "localStorage" <> after, outside)
        })
      outside
    }
  }
}

/// Whether the text, which ends where an access begins, ends inside a `try {`
/// block: its last `try {` has not been closed.
fn inside_try(before: String) -> Bool {
  case list.reverse(string.split(before, "try {")) {
    [after_last_try, _, ..] ->
      list.fold_until(
        string.to_graphemes(after_last_try),
        1,
        fn(depth, grapheme) {
          case grapheme {
            "{" -> list.Continue(depth + 1)
            "}" if depth == 1 -> list.Stop(0)
            "}" -> list.Continue(depth - 1)
            _ -> list.Continue(depth)
          }
        },
      )
      > 0
    _ -> False
  }
}

/// Whether the script's load part compares a stored value with both "light" and
/// "dark" before its first `data-theme` is set.
fn compares_before_setting(load: String) -> Bool {
  case string.split_once(load, "setAttribute(\"data-theme\"") {
    Ok(#(before_set, _)) ->
      string.contains(before_set, "=== \"light\"")
      && string.contains(before_set, "=== \"dark\"")
    Error(Nil) -> False
  }
}

/// Whether the click handler sets `data-theme` and only then stores.
fn sets_before_storing(click: String) -> Bool {
  case string.split_once(click, "setAttribute(\"data-theme\"") {
    Ok(#(before_set, after_set)) ->
      !string.contains(before_set, "setItem(")
      && string.contains(after_set, "setItem(")
    Error(Nil) -> False
  }
}

pub fn the_theme_script_survives_blocked_storage_and_accepts_only_light_or_dark_test() -> Nil {
  use <- owned_test.run(5000)

  // The real script has none of the faults.
  assert script_problems(page.theme_script) == []

  // Each check can fail. A read and a write of storage outside try:
  assert script_problems(
      "var v = localStorage.getItem(\"k\"); localStorage.setItem(\"k\", v); document.addEventListener(\"click\", f);",
    )
    == [
      "localStorage is touched outside try",
      "a stored value reaches data-theme unchecked",
      "the choice is stored before data-theme is set",
    ]

  // A stored value that sets data-theme with no comparison:
  assert script_problems(
      "try { root.setAttribute(\"data-theme\", localStorage.getItem(\"k\")); } catch (e) {} document.addEventListener(\"click\", function () { root.setAttribute(\"data-theme\", n); try { localStorage.setItem(\"k\", n); } catch (e) {} });",
    )
    == ["a stored value reaches data-theme unchecked"]

  // A store made before the attribute is set:
  assert script_problems(
      "try { var v = localStorage.getItem(\"k\"); if (v === \"light\" || v === \"dark\") { root.setAttribute(\"data-theme\", v); } } catch (e) {} document.addEventListener(\"click\", function () { try { localStorage.setItem(\"k\", n); } catch (e) {} root.setAttribute(\"data-theme\", n); });",
    )
    == ["the choice is stored before data-theme is set"]

  // A click handler on an element instead of the document:
  assert script_problems(
      "try { localStorage.getItem(\"k\"); localStorage.setItem(\"k\", n); } catch (e) {} button.addEventListener(\"click\", f);",
    )
    == ["the click handler is not on document"]
}
