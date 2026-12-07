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

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/string
import tools/retail_giver_spawn.{
  type Counts, type Crowd, type Namesakes, type Stacked, type Stand,
  type Standing, type Why, MapNotTiedToOneWorld, NoGroundRead, NoPageOnTheMap,
  NoZoneName, TwoGiverCreatures, TwoPositions,
}

/// The label of the quests whose giver stands at the retail position, with the guess a mark
/// names when the page lists several.
pub fn standing_label(mark _mark: Option(Int)) -> String {
  "the giver stands at the retail page's position"
}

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

/// The counts as the coverage output prints them, the standing quests split by the stands'
/// marks.
pub fn render(counts counts: Counts, stands _stands: List(Stand)) -> String {
  let lines = [
    #(standing_label(mark: option.None), counts.standing),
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

/// The namesake classes as the import's report and the coverage print them: the counts of each,
/// the vetting list's counts and, with `list_all`, a line for each creature of the same-name
/// stack (the other-name stack is counted only).
pub fn render_namesakes(
  namesakes namesakes: Namesakes,
  list_all list_all: Bool,
) -> String {
  let stack = fn(stacked: Stacked) {
    "places "
    <> int.to_string(stacked.places)
    <> ", creatures "
    <> int.to_string(list.length(stacked.crowd.creatures))
    <> ", quests "
    <> int.to_string(list.length(stacked.crowd.quests))
  }
  let lines = [
    "Namesakes: "
      <> crowd_counts(namesakes.stored)
      <> " stand within 25 units of a stored row of a creature of the same name",
    "Stacked, same name: "
      <> stack(namesakes.same_name)
      <> ": each stands at a place with another creature of its name that the import also writes",
    "Stacked, other names: "
      <> stack(namesakes.other_names)
      <> ": each stands at a place with a creature of another name that the import also writes",
    "Vetting list: "
      <> crowd_counts(namesakes.vetting)
      <> ", the stored namesakes and the creatures stacked with one of their name",
  ]
  let each = case list_all {
    False -> []
    True -> list.map(namesakes.same_name.standings, standing_line)
  }
  string.join(list.append(lines, each), "\n")
}

fn crowd_counts(crowd: Crowd) -> String {
  int.to_string(list.length(crowd.creatures))
  <> " creatures and "
  <> int.to_string(list.length(crowd.quests))
  <> " quests"
}

fn standing_line(standing: Standing) -> String {
  "- "
  <> standing.name
  <> " (creature "
  <> int.to_string(standing.creature_id)
  <> ") at world "
  <> int.to_string(standing.world_id)
  <> ", x "
  <> float.to_string(standing.x)
  <> ", z "
  <> float.to_string(standing.z)
  <> ": quests "
  <> string.join(list.map(standing.quests, int.to_string), ", ")
}
