//// The dashboard's HTML document: the title bar with a link to every page of the
//// page list, the stylesheets, and the server component element whose runtime
//// the websocket starts. A page is a title and a path inside the key prefix
//// (`dashboard/access`); its runtime has a path of its own.
////
//// - Every link, stylesheet and the runtime's route is written relative to the
////   document (`style.css`, not `/style.css`), so it stays under the key
////   prefix the document was opened at.
//// - A view names colours and fonts only by the roles `palette.css` defines.
//// - The page follows the system's light or dark setting. The button at the
////   right of the title bar's first row switches it, and `theme_script` keeps
////   the choice in the browser's storage. The page links come last in the bar,
////   so that they wrap to a row of their own.

import gleam/list
import gleam/string
import gleam/uri
import lustre/attribute
import lustre/element.{type Element}
import lustre/element/html
import lustre/server_component

/// Which page a `Page` is, so that what a page needs to run (its runtimes, what
/// they subscribe to) is chosen by the page itself and not by its title or path.
pub type Key {
  OverviewKey
  LogsKey
  MapKey
  DeveloperKey
  ControlsKey
  CoverageKey
}

/// One page of the dashboard: its key, the title its link shows and the path
/// it is served at.
pub type Page {
  Page(key: Key, title: String, path: String)
}

/// A path inside the key prefix as a link relative to the document: the
/// prefix's own page is `./`, any other path is its name.
pub fn relative_link(path: String) -> String {
  case string.drop_start(path, 1) {
    "" -> "./"
    name -> name
  }
}

/// The path inside the key prefix that a page's runtime connects to: the
/// Overview's is `/ws` and every other page's is its path and `-ws`, so no two
/// pages share one.
pub fn runtime_path(page: Page) -> String {
  case page.path {
    "/" -> "/ws"
    path -> path <> "-ws"
  }
}

/// The path inside the key prefix of the picture of an asset's ground: the
/// asset's name, percent-encoded, between `/ground/` and `.png`.
pub fn picture_path(asset asset: String) -> String {
  "/ground/" <> uri.percent_encode(asset) <> ".png"
}

/// The script that restores the person's light or dark choice before the page
/// paints and switches it when the toggle is clicked. It sets `data-theme` on
/// the document element, which `palette.css` turns into a colour scheme. Every
/// access to the browser's storage is inside `try`, because a browser that blocks
/// storage throws on a read and on a write, and then the choice lasts only for
/// the visit. Only "light" and "dark" are taken from storage.
pub const theme_script =
  "(function () {
  var root = document.documentElement;
  try {
    var saved = localStorage.getItem(\"genesis-theme\");
    if (saved === \"light\" || saved === \"dark\") {
      root.setAttribute(\"data-theme\", saved);
    }
  } catch (error) {}
  document.addEventListener(\"click\", function (event) {
    if (!(event.target instanceof Element) || !event.target.closest(\".theme-toggle\")) {
      return;
    }
    var shown = root.getAttribute(\"data-theme\") ||
      (matchMedia(\"(prefers-color-scheme: dark)\").matches ? \"dark\" : \"light\");
    var next = shown === \"dark\" ? \"light\" : \"dark\";
    root.setAttribute(\"data-theme\", next);
    try {
      localStorage.setItem(\"genesis-theme\", next);
    } catch (error) {}
  });
})();"

/// The document served for `current`: its runtime connects to the page's own
/// runtime path.
pub fn document(pages pages: List(Page), current current: Page) -> String {
  html.html([attribute.lang("en")], [
    html.head([], [
      html.meta([attribute.charset("utf-8")]),
      html.meta([
        attribute.name("viewport"),
        attribute.content("width=device-width, initial-scale=1"),
      ]),
      html.title([], "Genesis Prime - " <> current.title),
      html.script([], theme_script),
      html.link([
        attribute.rel("stylesheet"),
        attribute.href(relative_link("/palette.css")),
      ]),
      html.link([
        attribute.rel("stylesheet"),
        attribute.href(relative_link("/style.css")),
      ]),
      server_component.script(),
    ]),
    html.body([], [
      html.div([attribute.class("console")], [
        html.header([attribute.class("bar")], [
          html.span([attribute.class("brand")], [html.text("Genesis Prime")]),
          html.span(
            [attribute.class("divider"), attribute.aria_hidden(True)],
            [],
          ),
          html.span([attribute.class("subtitle")], [html.text("dashboard")]),
          html.button(
            [
              attribute.type_("button"),
              attribute.class("theme-toggle"),
              attribute.title("Switch between the light and the dark theme"),
            ],
            [html.text("Light / dark")],
          ),
          navigation(pages:, current:),
        ]),
        html.main([attribute.class("page")], [
          server_component.element(
            [server_component.route(relative_link(runtime_path(current)))],
            [],
          ),
        ]),
      ]),
    ]),
  ])
  |> element.to_document_string
}

/// A link to each page, in the page list's order, with `current` marked.
fn navigation(
  pages pages: List(Page),
  current current: Page,
) -> Element(message) {
  html.nav(
    [attribute.class("tabs")],
    list.map(pages, fn(page) { link(page, current) }),
  )
}

fn link(page: Page, current: Page) -> Element(message) {
  let marked = case page.path == current.path {
    True -> [attribute.aria_current("page")]
    False -> []
  }
  html.a([attribute.href(relative_link(page.path)), ..marked], [
    html.text(page.title),
  ])
}
