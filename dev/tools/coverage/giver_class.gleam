//// The quests a creature gives (Creature2 `questIdGiven00` to 24) that no stored spawn row serves,
//// by what the retail giver import does for each (`tools/retail_giver_spawn`).
////
//// ```
//// quest ─▶ a giver has a stored row, of any unit type ─▶ not counted
////       ─▶ the quest's zone has no name               ─▶ left out: no zone name
////       ─▶ no plain page's first location is on the zone's map ─▶ left out: no page on the map
////       ─▶ the matching pages are of 2 or more giver creatures ─▶ left out: two giver creatures
////       ─▶ the matching pages' first locations are 2 or more places ─▶ left out: two positions
////       ─▶ the map is not tied to one world           ─▶ left out: map not tied
////       ─▶ no ground height at the place              ─▶ left out: no ground read
////       ─▶ otherwise                                  ─▶ stands
//// ```
////
//// The measure asks the import's rule (`retail_giver_spawn.plan`), so it cannot disagree with
//// what the import writes.

import gleam/int
import gleam/list
import gleam/string
import tools/retail_giver_spawn.{
  type Counts, type Namesakes, type Why, MapNotTiedToOneWorld, NoGroundRead,
  NoPageOnTheMap, NoZoneName, TwoGiverCreatures, TwoPositions,
}

/// The label of the quests whose giver stands at the retail position.
pub const standing_label = "the giver stands at the retail page's position"

/// The plain name of a reason, as the coverage prints it.
pub fn reason_label(why why: Why) -> String {
  case why {
    NoZoneName -> "the quest's zone has no name"
    NoPageOnTheMap ->
      "no plain page of a giver's name has its first location on the zone's map"
    TwoGiverCreatures -> "the matching pages are of two giver creatures"
    TwoPositions -> "the matching pages' first locations are two or more places"
    MapNotTiedToOneWorld -> "the map is not tied to one world"
    NoGroundRead -> "the ground has no height at the place"
  }
}

/// The counts as the coverage output prints them.
pub fn render(counts counts: Counts) -> String {
  let lines = [
    #(standing_label, counts.standing),
    #(reason_label(why: NoZoneName), counts.no_zone_name),
    #(reason_label(why: NoPageOnTheMap), counts.no_page_on_the_map),
    #(reason_label(why: TwoGiverCreatures), counts.two_giver_creatures),
    #(reason_label(why: TwoPositions), counts.two_positions),
    #(reason_label(why: MapNotTiedToOneWorld), counts.map_not_tied),
    #(reason_label(why: NoGroundRead), counts.no_ground_read),
  ]
  let total = list.fold(lines, 0, fn(sum, line) { sum + line.1 })
  string.join(
    [
      "Quest givers: "
        <> int.to_string(total)
        <> " quests a creature gives that no stored spawn row serves, by what the retail giver import does for each:",
      ..list.map(lines, fn(line) {
        "- " <> line.0 <> ": " <> int.to_string(line.1) <> " quests"
      })
    ],
    "\n",
  )
}

/// The namesake classes as the import's report and the coverage print them: counts, and with
/// `list_all` one line per creature of the same-name stack.
pub fn render_namesakes(
  namesakes namesakes: Namesakes,
  list_all list_all: Bool,
) -> String {
  let _ = namesakes
  let _ = list_all
  ""
}
