//// The dashboard's document and stylesheets as a reader of the files finds
//// them: no view or stylesheet names a colour of its own, the header holds the
//// brand lockup and the tabs on a row of their own, every class a view adds for
//// the Eldan launcher's look has a rule, the document carries
//// the theme toggle and the script that restores the choice before the
//// stylesheets load, and that script survives blocked storage. The behaviour
//// of the script in a browser is the live check (CI has no JavaScript engine);
//// these are checks of its text. Evidence: `page.gleam`; the measured fact that
//// a module script is deferred and that blocked storage throws `SecurityError`
//// on both a read and a write (Chrome 158); the ask of 2026-12-05.

import code_rule/source
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import lustre/element
import tools/dashboard/connection_picture
import tools/dashboard/dashboard_markup_support as markup
import tools/dashboard/dashboard_palette_support.{type Declaration} as support
import tools/dashboard/dashboard_reading_support as reading_support
import tools/dashboard/developer
import tools/dashboard/host_reading.{Fresh, Reading}
import tools/dashboard/load_chart
import tools/dashboard/overview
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
      && !list.all(tokens_of(declaration.value), is_colourless_token)
    })
    |> list.map(fn(declaration) {
      rule.selector <> ": " <> declaration.property <> ": " <> declaration.value
    })
  })
}

/// The words of a value, with a comma between two parts of it (a `box-shadow` of
/// two roles) read as a space.
fn tokens_of(value: String) -> List(String) {
  string.replace(value, ",", " ") |> support.squeeze |> string.split(" ")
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

/// The text between each `start` in `text` and the next `stop`, or to the end of
/// the text when no `stop` follows.
fn between(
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
fn roles_used(text: String) -> List(String) {
  between(text, start: "var(", stop: ")")
}

/// The custom properties the views set themselves and the stylesheet reads with
/// `var(--name)`: layout, not colour, so the palette gives them no value.
const layout_variables: List(String) = ["--dx"]

/// The names in `text`'s `var(--name)` that are neither a role the palette gives
/// nor one of the views' layout variables.
fn unnamed_roles(text: String, given: List(String)) -> List(String) {
  list.filter(roles_used(text), fn(role) {
    !list.contains(given, role) && !list.contains(layout_variables, role)
  })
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

/// Whether a colour rule is one the table of pairs leaves out: a translucent
/// role, which shades a shape and draws no text or line; a backdrop of the
/// table; or the text colour of a flashed row, which the contrast test measures
/// on the wash laid over the card.
fn needs_no_pair(
  row: #(String, String, String),
  translucent: List(String),
) -> Bool {
  list.contains(translucent, row.2)
  || list.contains(support.backdrops, row)
  || {
    string.contains(row.0, ".flash")
    && row.1 == "color"
    && list.contains(support.flash_text_roles, row.2)
  }
}

/// What is wrong between `css`'s colour rules and the table of pairs: a rule
/// that sets `color`, `stroke` or `fill` to a role the table gives no pair with
/// that selector and property, a pair whose selector is no rule of `css` that
/// sets the pair's property to that role, and a backdrop that no rule sets.
fn pair_problems(css: String) -> List(String) {
  let rules = support.rules(css)
  let translucent = support.translucent_roles(source.read(support.palette_path))
  let unpaired =
    list.filter_map(colour_rules(rules), fn(row) {
      let covered =
        needs_no_pair(row, translucent)
        || list.any(support.pairs(), fn(pair) {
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
  let unset_backdrops =
    list.filter_map(support.backdrops, fn(backdrop) {
      case list.contains(colour_rules(rules), backdrop) {
        True -> Error(Nil)
        False ->
          Ok(
            backdrop.0 <> " does not set " <> backdrop.1 <> " to " <> backdrop.2,
          )
      }
    })
  list.flatten([unpaired, stale, unset_backdrops])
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
    assert unnamed_roles(file.1, given) == [] as file.0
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

  // A box-shadow of two roles set apart by a comma holds no raw colour; a raw
  // colour in it is found, and so is one in the frame of a keyframes block.
  assert colour_property_problems(
      ".x { box-shadow: 0 0 4px var(--accent), 0 0 12px var(--line); }",
    )
    == []
  assert colour_property_problems(
      ".x { box-shadow: 0 0 4px var(--accent), 0 0 12px #fff; }",
    )
    == [".x: box-shadow: 0 0 4px var(--accent), 0 0 12px #fff"]
  assert colour_property_problems(
      "@keyframes glow { 50% { box-shadow: 0 0 6px #fff; } }",
    )
    == ["50%: box-shadow: 0 0 6px #fff"]

  // `var(--dx)` is a layout variable the views set, not a role, so it needs no
  // palette value; a misspelt role still has none.
  assert unnamed_roles(".x { transform: translateX(var(--dx)); }", given) == []
  assert unnamed_roles(".x { color: var(--acent); }", given) == ["--acent"]
  assert unnamed_roles(
      ".x { transform: translateX(var(--dx)); color: var(--acent); }",
      given,
    )
    == ["--acent"]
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

    // One button, in the title bar's first row before the page links, so the
    // keyboard order is the order drawn: a button that submits nothing, with the
    // toggle's class and a name.
    let assert Ok(#(_, from_bar)) =
      string.split_once(document, "<header class=\"bar\">")
      as what
    let assert Ok(#(bar, _)) = string.split_once(from_bar, "</header>") as what
    let assert Ok(#(first_row, _)) = string.split_once(bar, "<nav") as what
    let buttons = markup.opening_tags(first_row, "button")
    assert markup.opening_tags(document, "button") == buttons as what
    let assert [button] = buttons as what
    assert markup.attribute_value(button, "type") == Ok("button") as what
    assert markup.attribute_value(button, "class") == Ok("theme-toggle") as what
    let assert Ok(#(_, from_button)) = string.split_once(first_row, button)
      as what
    let assert Ok(#(shown, _)) = string.split_once(from_button, "</button>")
      as what
    assert string.trim(shown) != ""
      || markup.attribute_value(button, "aria-label") != Error(Nil)
      as what

    // One classic inline script comes before the first stylesheet link, and the
    // module script of the runtime after the stylesheet links.
    let assert Ok(#(before_links, from_links)) =
      string.split_once(document, "<link")
      as what
    assert markup.opening_tags(before_links, "script") == ["<script>"] as what
    assert string.contains(
      before_links,
      "<script>" <> page.theme_script <> "</script>",
    )
      as what
    let assert Ok(#(links, _)) =
      string.split_once(from_links, "<script type=\"module\"")
      as what
    let stylesheets = markup.opening_tags("<link" <> links, "link")
    assert list.map(stylesheets, markup.attribute_value(_, "rel"))
      == [Ok("stylesheet"), Ok("stylesheet")]
      as what

    // Every link, stylesheet and runtime route is relative to the document.
    let hrefs =
      list.flatten([
        list.map(stylesheets, markup.attribute_value(_, "href")),
        list.map(markup.opening_tags(bar, "a"), markup.attribute_value(
          _,
          "href",
        )),
      ])
    assert list.length(hrefs) > 2 as what
    list.each(hrefs, fn(href) {
      let assert Ok(link) = href as what
      assert is_relative(link) as { what <> ": " <> link }
    })
    let assert [component] =
      markup.opening_tags(document, "lustre-server-component")
      as what
    let assert Ok(route) = markup.attribute_value(component, "route") as what
    assert is_relative(route) as what
  })
}

pub fn the_header_holds_the_brand_a_pink_divider_and_subtitle_and_the_tabs_on_a_row_of_their_own_test() -> Nil {
  use <- owned_test.run(5000)

  let pages = dashboard_support.pages()
  assert pages != []
  list.each(pages, fn(current) {
    let what = current.title
    let document = page.document(pages:, current:)
    let assert Ok(#(_, from_bar)) =
      string.split_once(document, "<header class=\"bar\">")
      as what
    let assert Ok(#(bar, _)) = string.split_once(from_bar, "</header>") as what

    // The first row holds the lockup, then the toggle: the brand, a divider that
    // is a mark and says nothing (hidden from reading aids, empty) and the
    // subtitle, each directly after the one before.
    let spans = markup.opening_tags(bar, "span")
    assert list.map(spans, markup.attribute_value(_, "class"))
      == [Ok("brand"), Ok("divider"), Ok("subtitle")]
      as what
    let assert [brand, divider, subtitle] = spans as what
    assert markup.attribute_value(divider, "aria-hidden") == Ok("true") as what
    assert string.starts_with(
      bar,
      brand
        <> "Genesis Prime</span>"
        <> divider
        <> "</span>"
        <> subtitle
        <> "dashboard</span>",
    )
      as what

    // The tabs come last, so that they wrap to a row of their own; the toggle is
    // in the first row, before them.
    let assert Ok(#(first_row, from_tabs)) = string.split_once(bar, "<nav")
      as what
    assert list.length(markup.opening_tags(first_row, "button")) == 1 as what
    assert string.ends_with(bar, "</nav>") as what
    let tabs = "<nav" <> from_tabs
    assert list.map(markup.opening_tags(tabs, "nav"), markup.attribute_value(
        _,
        "class",
      ))
      == [Ok("tabs")]
      as what

    // Every page has a link, and the one marked as the current page is the
    // current page's.
    let links = markup.opening_tags(tabs, "a")
    assert list.length(links) == list.length(pages) as what
    let current_links =
      list.filter(links, fn(link) {
        markup.attribute_value(link, "aria-current") == Ok("page")
      })
    let assert [marked] = current_links as what
    assert markup.attribute_value(marked, "href")
      == Ok(page.relative_link(current.path))
      as what
  })
}

/// A class a view adds for the look: the view that writes it and the markup that
/// view draws at a reading that makes the class appear.
type Look {
  Look(class: String, view: String, markup: String)
}

/// The classes of the elements of `markup`: each word of each `class="..."`.
fn class_names(markup: String) -> List(String) {
  between(markup, start: "class=\"", stop: "\"")
  |> list.flat_map(string.split(_, " "))
}

/// The classes a selector names: each word that follows a `.`.
fn selector_classes(selector: String) -> List(String) {
  case string.split(selector, ".") {
    [] -> []
    [_, ..pieces] ->
      list.map(pieces, fn(piece) {
        string.to_graphemes(piece)
        |> list.take_while(is_word)
        |> string.join("")
      })
  }
}

/// What is wrong between the classes the views write and the stylesheet's
/// rules: a class its view does not write at that reading, and a class that no
/// selector of `css` names (said once, however many views write it).
fn look_problems(looks: List(Look), css: String) -> List(String) {
  let named =
    list.flat_map(support.rules(css), fn(rule) {
      selector_classes(rule.selector)
    })
  let unwritten =
    list.filter_map(looks, fn(look) {
      case list.contains(class_names(look.markup), look.class) {
        True -> Error(Nil)
        False -> Ok(look.view <> " does not write " <> look.class)
      }
    })
  let unruled =
    list.filter_map(looks, fn(look) {
      case list.contains(named, look.class) {
        True -> Error(Nil)
        False -> Ok(look.class <> " has no rule in the stylesheet")
      }
    })
    |> list.unique
  list.append(unwritten, unruled)
}

pub fn every_class_the_views_add_for_the_look_has_a_rule_in_the_stylesheet_test() -> Nil {
  use <- owned_test.run(5000)

  // A reading with 3 game connections, a run of two samples for the charts and a
  // supervisor that restarted: it makes every class appear.
  let pages = dashboard_support.pages()
  let assert [current, ..] = pages
  let reading =
    Reading(
      ..reading_support.fresh(10_000),
      connections: Fresh(3, 10_000),
      health: reading_support.health_with_tree(
        reading_support.supervision_with_a_restart(),
      ),
      history: reading_support.history_of_two_samples(at: 10_000),
    )
  let document = page.document(pages:, current:)
  let picture = element.to_string(connection_picture.view(reading:))
  let busy =
    element.to_string(load_chart.busy(
      history: reading.history,
      now_ms: reading.composed_ms,
    ))
  let size =
    element.to_string(load_chart.size(
      history: reading.history,
      now_ms: reading.composed_ms,
    ))
  let overview_page =
    element.to_string(overview.view(overview.Model(reading: Some(reading))))
  let developer_page =
    element.to_string(developer.view(developer.Model(reading: Some(reading))))
  let looks = [
    Look("divider", "the document", document),
    Look("subtitle", "the document", document),
    Look("link-dot", "the connection picture", picture),
    Look("track", "the busy chart", busy),
    Look("track", "the size chart", size),
    Look("area", "the busy chart", busy),
    Look("area", "the size chart", size),
    Look("flash", "the Overview", overview_page),
    Look("flash", "the Developer page", developer_page),
  ]

  // Each class is written by its view and is a selector in style.css.
  let style = source.read(support.style_path)
  assert look_problems(looks, style) == []

  // The check can fail: a stylesheet without the `.area` rule names `area`, and a
  // view that does not write the class at its reading is named.
  let without_area = string.replace(style, ".area", ".planted")
  assert without_area != style as "the planted edit applied"
  assert look_problems(looks, without_area)
    == ["area has no rule in the stylesheet"]
  let healthy_overview =
    element.to_string(
      overview.view(
        overview.Model(reading: Some(reading_support.fresh(10_000))),
      ),
    )
  assert look_problems([Look("flash", "the Overview", healthy_overview)], style)
    == ["the Overview does not write flash"]
}

/// The size of a `font-size` value written in pixels: `28px` is 28.
fn pixels(value: String) -> Result(Int, Nil) {
  case string.split_once(value, "px") {
    Ok(#(number, "")) -> int.parse(number)
    Ok(#(_, _)) | Error(Nil) -> Error(Nil)
  }
}

pub fn the_card_titles_and_the_big_figures_use_the_title_font_role_and_the_developer_facts_keep_theirs_test() -> Nil {
  use <- owned_test.run(5000)

  // This reads the stylesheet's text only: that the title font loads is the live
  // check. A card title and the Overview's big figures (the uptime and the game
  // connections, which sit in `.monitor`) take the title font by its role and
  // are larger than a Developer fact's state.
  let rules = support.rules(source.read(support.style_path))
  let declared = fn(selector, property) {
    support.declarations_of(rules, selector)
    |> result.try(fn(declarations) { support.value_of(declarations, property) })
  }
  assert declared(".label", "font-family") == Ok("var(--font-title)")
  assert declared(".monitor .fact .state", "font-family")
    == Ok("var(--font-title)")
  let assert Ok(figure) =
    declared(".monitor .fact .state", "font-size") |> result.try(pixels)
    as "a big figure has a size in pixels"

  // The Developer page's facts keep the text font and their size: their states
  // are long words ("children 2, restarts seen 0") that do not fit a figure.
  assert declared(".fact .state", "font-family") == Error(Nil)
  let assert Ok(fact) =
    declared(".fact .state", "font-size") |> result.try(pixels)
    as "a fact's state has a size in pixels"
  assert fact == 16
  assert figure > fact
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
