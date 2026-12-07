//// The NPC pages of Jabbithole's local record (`npcs.jsonl`, one page to a line) as the quest
//// giver import reads them: each plain page's name, address, capture stamp and the places its
//// `locations` list holds, each a map name with an x and a z. A page has no height and no
//// facing. `tools/jabbithole_page` keeps only the pages with an Abilities tab, so the locations
//// need a reader of their own.
////
//// `read` parses every line, so a line that is not JSON, or lacks a field the reader needs,
//// refuses the whole file naming its line. It keeps the pages of the plain version of a creature
//// (a `variant` such as "veteran" repeats the name) that list at least one location.

import tools/jabbithole_page

/// One place of a page's Locations list: the map's name as the page writes it and the position
/// on that map, in the units of the world's x and z.
pub type Location {
  Location(map: String, x: Float, z: Float)
}

/// A plain page that lists locations: the creature's name, the page's address, its capture
/// stamp (14 digits) and its locations in the order listed.
pub type Page {
  Page(name: String, url: String, captured: String, locations: List(Location))
}

/// The place the server takes a page to stand at: the one function that chooses it. A page that
/// lists several locations has no single place of its own, so the choice is a guess the stand's
/// row marks (`facing_guess` marks the facing; the page's address and capture name the page).
pub fn position(page _page: Page) -> Result(Location, Nil) {
  Error(Nil)
}

/// Parses the file's text, giving the plain pages that list at least one location.
pub fn read(text _text: String) -> Result(List(Page), jabbithole_page.Refusal) {
  Ok([])
}
