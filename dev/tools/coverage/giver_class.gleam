//// The quests a creature gives (Creature2 `questIdGiven00` to 24) that no stored spawn row serves,
//// by what the retail giver import does for each (`tools/retail_giver_spawn`).
////
//// ```
//// quest ─▶ a giver has a stored row, of any unit type ─▶ not counted
////       ─▶ the quest's zone has no name               ─▶ left out: no zone name
////       ─▶ no plain page on the zone's map            ─▶ left out: no page on the map
////       ─▶ pages of 2 or more giver creatures         ─▶ left out: two giver creatures
////       ─▶ pages at 2 or more places                  ─▶ left out: two positions
////       ─▶ the map is not tied to one world           ─▶ left out: map not tied
////       ─▶ no ground height at the place              ─▶ left out: no ground read
////       ─▶ otherwise                                  ─▶ stands
//// ```
////
//// The measure asks the import's rule (`retail_giver_spawn.plan`), so it cannot disagree with
//// what the import writes.

import tools/retail_giver_spawn.{type Counts, type Why}

/// The label of the quests whose giver stands at the retail position.
pub const standing_label = "the giver stands at the retail page's position"

/// The plain name of a reason, as the coverage prints it.
pub fn reason_label(why _why: Why) -> String {
  ""
}

/// The counts as the coverage output prints them.
pub fn render(counts _counts: Counts) -> String {
  ""
}
