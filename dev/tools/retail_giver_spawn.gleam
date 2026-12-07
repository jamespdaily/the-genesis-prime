//// The rule of the quest giver import (`tools/retail_giver_import` runs it): which quest givers
//// the world database does not stand, where Jabbithole's record puts them, and the spawn row
//// each stands as. A retail record is a lead for what the world database lacks (the client's
//// tables say who gives a quest, never where the creature stands); every value taken from a page
//// is checked against the client's own tables.
////
//// ```
//// quests with a creature giver (Creature2 questIdGiven00 to 24)
////   ─▶ any giver has a stored row, of any unit type, in any world ─▶ out of scope, no outcome
////   ─▶ the quest's WorldZone has no name                          ─▶ NoZoneName
////   ─▶ no plain page of a giver's name has its first location on
////      a map named as the zone                                    ─▶ NoPageOnTheMap
////   ─▶ the matching pages are of 2 or more giver creatures        ─▶ TwoGiverCreatures
////   ─▶ the matching pages' first locations are 2 or more places   ─▶ TwoPositions
////   ─▶ the map is not tied to exactly one world                   ─▶ MapNotTiedToOneWorld
////   ─▶ the ground of the world has no height at the place         ─▶ NoGroundRead
////   ─▶ otherwise                                                  ─▶ Stands
//// ```
////
//// - **A name and a map join a giver to a page.** The giver's name text, trimmed and lower-cased,
////   equals a plain page's name, and the page's first location is on the map named as the
////   quest's zone. A page lists several locations when the creature stands in several places;
////   the first is the one taken and the stand says "location 1 of N".
//// - **A map is tied to a world by creatures the world database stands.** A creature with a
////   stored row of unit type 0 whose name has exactly one page, of exactly one location, ties the
////   page's map to the world of its nearest stored row when that row is within 25 units of the
////   page's position in x and z. A map every such creature ties to the one world is tied; a map
////   two worlds claim, or none does, is not.
//// - **The height is the ground's, the facing a guess.** The page has no y and no facing, so the
////   row stands at the terrain's height at the place (building floors are not read) and faces
////   yaw 0, which the row marks a guess (`facing_guess`). A place with no ground read leaves the
////   quest out, never at height 0.
//// - **The row is what `spawn.creature_row` gives the creature:** unit type, display, outfit and
////   faction come from the creature's Creature2 row, as any row the server stands.
//// - **One stand serves every quest of its creature on that map.** Several quests of one giver
////   at one place are one row.

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/spawn.{type Looks, type Row}
import gleam/dict.{type Dict}
import tools/jabbithole_location.{type Location, type Page}

/// A quest a creature gives: its Quest2 id, the WorldZone it is in (0 when it names none) with
/// that zone's name (empty when the zone has no name text) and the creatures that give it.
pub type Quest {
  Quest(id: Int, zone_id: Int, zone_name: String, givers: List(Int))
}

/// A stored spawn row, as far as the rule reads it: the unit type of the row, its creature, its
/// world and its place on the ground.
pub type Stored {
  Stored(creature_id: Int, entity_type: Int, world_id: Int, x: Float, z: Float)
}

/// What the rule reads: the quests with a creature giver, every Creature2 row with the name
/// text of its creature, the stored rows the importer did not write, the plain pages with
/// locations, the ground of each world a stand may be in and the tables' looks and factions.
pub type Inputs {
  Inputs(
    quests: List(Quest),
    creatures: Dict(Int, Creature2),
    names: Dict(Int, String),
    stored: List(Stored),
    pages: List(Page),
    grounds: Dict(Int, Ground),
    looks: Looks,
    factions: Factions,
  )
}

/// Why a quest's giver is left out.
pub type Why {
  NoZoneName
  NoPageOnTheMap
  TwoGiverCreatures
  TwoPositions
  MapNotTiedToOneWorld
  NoGroundRead
}

/// What the rule did for a quest no stored row serves.
pub type Outcome {
  /// The quest's giver stands, as the `Stand` of the creature, world and place says.
  Stands(quest_id: Int, creature_id: Int)
  LeftOut(quest_id: Int, why: Why)
}

/// A creature standing in a world at a place a page gives: the quests it serves there, the
/// page and the location it was read from, how many locations the page lists and the spawn row
/// (its id 0: the table gives the id). The row's page address and capture are the page's.
pub type Stand {
  Stand(
    quests: List(Int),
    page: Page,
    location: Location,
    locations: Int,
    row: Row,
  )
}

/// The outcome of each quest in quest id order, and the stands, in creature, world and place
/// order.
pub type Plan {
  Plan(outcomes: List(Outcome), stands: List(Stand))
}

/// The worlds the stands of these inputs may be in, which are the worlds a map is tied to: the
/// grounds the shell reads.
pub fn worlds(inputs _inputs: Inputs) -> List(Int) {
  []
}

/// The plan for these inputs.
pub fn plan(inputs _inputs: Inputs) -> Plan {
  Plan(outcomes: [], stands: [])
}

/// The quests of the client's tables that a creature gives, with their zones' names: each
/// Quest2 row some Creature2 row lists in `questIdGiven00` to 24. `zone_names` holds the WorldZone
/// name texts by zone id.
pub fn quests_of(
  creatures _creatures: Dict(Int, Creature2),
  zone_ids _zone_ids: Dict(Int, Int),
  zone_names _zone_names: Dict(Int, String),
) -> List(Quest) {
  []
}

/// How many quests were left out for each reason, and how many stand.
pub type Counts {
  Counts(
    standing: Int,
    no_zone_name: Int,
    no_page_on_the_map: Int,
    two_giver_creatures: Int,
    two_positions: Int,
    map_not_tied: Int,
    no_ground_read: Int,
  )
}

/// The counts of these outcomes.
pub fn counts(outcomes _outcomes: List(Outcome)) -> Counts {
  Counts(0, 0, 0, 0, 0, 0, 0)
}

/// The creatures a plan's stands have a namesake of: a creature of another id and the same name
/// text that stands within 25 units in x and z of the stand in the same world, in any stored row
/// or in another stand, with the quests of the stands.
pub type Namesakes {
  Namesakes(creatures: List(Int), quests: List(Int))
}

/// The namesakes of the plan's stands over the inputs' stored rows.
pub fn namesakes(inputs _inputs: Inputs, plan _plan: Plan) -> Namesakes {
  Namesakes(creatures: [], quests: [])
}
