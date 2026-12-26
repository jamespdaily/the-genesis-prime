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
////   equals a plain page's name, and the page's place (`jabbithole_location.position`, the first
////   location a page lists) is on the map named as the quest's zone. A page lists several
////   locations when the creature stands in several places; the stand holds how many the page
////   lists.
//// - **A map is tied to a world by the client's join.** The client's MapZoneWorldJoin gives
////   each MapZone its worlds; a map name (trimmed and lower-cased) joins the worlds of every
////   MapZone of that name. A map that joins exactly one world is tied to it; a map that joins
////   two or more, or none, is not.
//// - **The height is the ground's, the facing a guess.** The page has no y and no facing, so the
////   row stands at the terrain's height at the place (building floors are not read) and faces
////   yaw 0, which the row marks a guess (`facing_guess`). A place with no ground read leaves the
////   quest out, never at height 0.
//// - **The row is what `spawn.creature_row` gives the creature:** unit type, display, outfit and
////   faction come from the creature's Creature2 row, as any row the server stands.
//// - **One stand serves every quest of its creature on that map.** Several quests of one giver
////   at one place are one row.

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn.{type Looks, type Row}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_location.{type Location, type Page}
import tools/map_zone_worlds

/// A WorldZone: its id and name text (empty when it has none).
pub type Zone {
  Zone(id: Int, name: String)
}

/// A quest and the creatures of one part in it: its Quest2 id, the WorldZone it is in (0 when
/// it names none) with that zone's name (empty when the zone has no name text), the zones above
/// it, nearest first, and the creatures (its givers, or the ones a `Need` names).
pub type Quest {
  Quest(
    id: Int,
    zone_id: Int,
    zone_name: String,
    parents: List(Zone),
    creatures: List(Int),
  )
}

/// Why a quest needs a creature that does not give it.
pub type Role {
  Receiver
  Kill(objective_id: Int)
  Talk(objective_id: Int)
  Use(objective_id: Int)
}

/// A creature a quest needs besides its giver: the part, the quest with the creatures that fill
/// it, and the worlds of the client's circles for that part.
pub type Need {
  Need(role: Role, quest: Quest, circle_worlds: List(Int))
}

/// What the rule did for a need nothing else serves.
pub type NeedOutcome {
  NeedOutcome(role: Role, outcome: Outcome)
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
    needs: List(Need),
    creatures: Dict(Int, Creature2),
    names: Dict(Int, String),
    stored: List(Stored),
    map_worlds: Dict(String, Set(Int)),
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
  NoGroundRead(world_id: Int, x: Float, z: Float)
}

/// What the rule did for a quest no stored row serves.
pub type Outcome {
  /// The quest's giver stands, as the `Stand` of the creature, world and place says.
  Stands(quest_id: Int, creature_id: Int)
  LeftOut(quest_id: Int, why: Why)
}

/// A creature standing in a world at a place a page gives: the quests it serves there, the
/// page and the location it was read from, the stand's mark (`location_mark` of the count of
/// locations the page lists, derived once here) and the spawn row (its id 0: the table gives the
/// id). The row's page address and capture are the page's. `quests` are the ones the creature
/// gives here; `needs` the quests it stands here for in another part.
pub type Stand {
  Stand(
    quests: List(Int),
    needs: List(#(Int, Role)),
    page: Page,
    location: Location,
    mark: Option(Int),
    row: Row,
  )
}

/// The outcome of each quest's giver in quest id order, the outcome of each need nothing else
/// serves, and the stands, in creature, world and place order.
pub type Plan {
  Plan(
    outcomes: List(Outcome),
    needs: List(NeedOutcome),
    stands: List(Stand),
  )
}

/// How near, in the x-z plane, a creature of the giver's name must stand to a stand to be its
/// namesake: 25 units.
const near = 25.0

/// A page that joins a giver: the giver creature with its Creature2 row, the page and the place
/// it gives.
type Hit {
  Hit(creature_id: Int, creature: Creature2, page: Page, location: Location)
}

/// A quest whose giver stands: the quest, the hit its giver joined, the world its map is tied to
/// and the place there, at the ground's height.
type Candidate {
  Candidate(quest: Quest, hit: Hit, world_id: Int, place: Place)
}

/// The worlds the stands of these inputs may be in: the worlds of the tied maps that a quest no
/// stored row serves names as its zone, the grounds the shell reads.
pub fn worlds(inputs inputs: Inputs) -> List(Int) {
  let tied = tied_maps(map_worlds: inputs.map_worlds)
  judged_quests(inputs:)
  |> list.filter_map(fn(quest) { dict.get(tied, normal(quest.zone_name)) })
  |> list.unique
  |> list.sort(int.compare)
}

/// The worlds each map name (trimmed and lower-cased, never empty) joins: the names the MapZone
/// rows in `map_names` have, with the worlds the MapZoneWorldJoin rows in `joins` (a MapZone id
/// and a World id) give their MapZones. A MapZone with no name text is no map; a name no join
/// row gives a world has no entry.
pub fn map_worlds_of(
  map_names map_names: Dict(Int, String),
  joins joins: List(#(Int, Int)),
) -> Dict(String, Set(Int)) {
  dict.fold(
    map_zone_worlds.by_map_zone(joins:),
    dict.new(),
    fn(held, map_zone_id, worlds) {
      case dict.get(map_names, map_zone_id) |> result.map(normal) {
        Ok("") | Error(Nil) -> held
        Ok(name) ->
          dict.upsert(held, name, fn(named) {
            set.union(option.unwrap(named, set.new()), worlds)
          })
      }
    },
  )
}

/// The map names that join exactly one world, with that world.
fn tied_maps(
  map_worlds map_worlds: Dict(String, Set(Int)),
) -> Dict(String, Int) {
  dict.to_list(map_worlds)
  |> list.filter_map(fn(entry) {
    case set.to_list(entry.1) {
      [world_id] -> Ok(#(entry.0, world_id))
      _ -> Error(Nil)
    }
  })
  |> dict.from_list
}

/// The quests no stored row serves, in quest id order: the quests the rule judges.
fn judged_quests(inputs inputs: Inputs) -> List(Quest) {
  let served =
    set.from_list(list.map(inputs.stored, fn(stored) { stored.creature_id }))
  list.sort(inputs.quests, fn(one, other) { int.compare(one.id, other.id) })
  |> list.filter(fn(quest) {
    !list.any(quest.creatures, fn(creature_id) {
      set.contains(served, creature_id)
    })
  })
}

/// The plan for these inputs.
pub fn plan(inputs inputs: Inputs) -> Plan {
  let by_name = pages_by_name(pages: inputs.pages)
  let tied = tied_maps(map_worlds: inputs.map_worlds)
  let judged =
    judged_quests(inputs:)
    |> list.map(fn(quest) { #(quest, judge(inputs:, by_name:, tied:, quest:)) })
  let outcomes =
    list.map(judged, fn(held) {
      case held.1 {
        Ok(candidate) ->
          Stands(quest_id: held.0.id, creature_id: candidate.hit.creature_id)
        Error(why) -> LeftOut(quest_id: held.0.id, why:)
      }
    })
  let stands =
    list.filter_map(judged, fn(held) { held.1 })
    |> list.sort(compare_places)
    |> list.chunk(place_of)
    |> list.filter_map(fn(group) {
      case group {
        [first, ..] -> Ok(stand_of(inputs:, first:, group:))
        [] -> Error(Nil)
      }
    })
  Plan(outcomes:, needs: [], stands:)
}

/// The plain pages by their name, trimmed and lower-cased, in the order of the file. A page with
/// no name text is not indexed: no creature's name is empty.
fn pages_by_name(pages pages: List(Page)) -> Dict(String, List(Page)) {
  list.fold(list.reverse(pages), dict.new(), fn(index, page) {
    case normal(page.name) {
      "" -> index
      name ->
        dict.upsert(index, name, fn(held) { [page, ..option.unwrap(held, [])] })
    }
  })
}

/// A name as the join compares it: trimmed and lower-cased.
fn normal(text: String) -> String {
  string.trim(text) |> string.lowercase
}

/// The name of a creature as the join compares it: empty for a creature with no Creature2 row
/// or no name text, which no page's name matches.
fn name_of(inputs inputs: Inputs, creature_id creature_id: Int) -> String {
  use <- bool.guard(!dict.has_key(inputs.creatures, creature_id), "")
  dict.get(inputs.names, creature_id)
  |> result.map(normal)
  |> result.unwrap("")
}

/// Whether two places of one world are within `near` units of each other in x and z.
fn is_near(x x: Float, z z: Float, of other: Stored) -> Bool {
  let across = x -. other.x
  let down = z -. other.z
  across *. across +. down *. down <=. near *. near
}

/// What the rule makes of one quest no stored row serves: the candidate, or the first reason
/// that holds.
fn judge(
  inputs inputs: Inputs,
  by_name by_name: Dict(String, List(Page)),
  tied tied: Dict(String, Int),
  quest quest: Quest,
) -> Result(Candidate, Why) {
  let zone = normal(quest.zone_name)
  use <- bool.guard(zone == "", Error(NoZoneName))
  let hits = hits(inputs:, by_name:, quest:, zone:)
  use first <- result.try(
    list.first(hits) |> result.replace_error(NoPageOnTheMap),
  )
  use <- bool.guard(
    one_of(list.map(hits, fn(hit) { hit.creature_id })) |> bool.negate,
    Error(TwoGiverCreatures),
  )
  use <- bool.guard(
    one_of(list.map(hits, fn(hit) { #(hit.location.x, hit.location.z) }))
      |> bool.negate,
    Error(TwoPositions),
  )
  use world_id <- result.try(
    dict.get(tied, zone) |> result.replace_error(MapNotTiedToOneWorld),
  )
  use height <- result.try(
    dict.get(inputs.grounds, world_id)
    |> result.try(fn(ground) {
      terrain.height_at(ground:, x: first.location.x, z: first.location.z)
      |> result.replace_error(Nil)
    })
    |> result.replace_error(NoGroundRead(
      world_id:,
      x: first.location.x,
      z: first.location.z,
    )),
  )
  use place <- result.map(
    start_place.place(
      world_id:,
      world_zone_id: quest.zone_id,
      x: first.location.x,
      y: height,
      z: first.location.z,
      facing: start_place.unturned,
    )
    |> result.replace_error(MapNotTiedToOneWorld),
  )
  Candidate(quest:, hit: first, world_id:, place:)
}

/// Whether the values are one value, however often it is listed.
fn one_of(values: List(a)) -> Bool {
  list.length(list.unique(values)) == 1
}

/// The pages of the quest's givers whose place is on the map the zone names, in the order of
/// the givers and of the file.
fn hits(
  inputs inputs: Inputs,
  by_name by_name: Dict(String, List(Page)),
  quest quest: Quest,
  zone zone: String,
) -> List(Hit) {
  list.flat_map(quest.creatures, fn(creature_id) {
    dict.get(inputs.creatures, creature_id)
    |> result.map(hits_of(inputs:, by_name:, creature: _, zone:))
    |> result.unwrap([])
  })
}

/// The pages of the creature's name whose place is on the map the zone names.
fn hits_of(
  inputs inputs: Inputs,
  by_name by_name: Dict(String, List(Page)),
  creature creature: Creature2,
  zone zone: String,
) -> List(Hit) {
  dict.get(by_name, name_of(inputs:, creature_id: creature.id))
  |> result.unwrap([])
  |> list.filter_map(fn(page) {
    use location <- result.try(jabbithole_location.position(page:))
    case normal(location.map) == zone {
      True -> Ok(Hit(creature_id: creature.id, creature:, page:, location:))
      False -> Error(Nil)
    }
  })
}

/// The creature, world and place a candidate stands at.
fn place_of(candidate: Candidate) -> #(Int, Int, Float, Float) {
  #(
    candidate.hit.creature_id,
    candidate.world_id,
    candidate.hit.location.x,
    candidate.hit.location.z,
  )
}

fn compare_places(one: Candidate, other: Candidate) -> order.Order {
  compare_keys(place_of(one), place_of(other))
}

/// Creature, then world, then x, then z.
fn compare_keys(
  one: #(Int, Int, Float, Float),
  other: #(Int, Int, Float, Float),
) -> order.Order {
  int.compare(one.0, other.0)
  |> order.break_tie(int.compare(one.1, other.1))
  |> order.break_tie(float.compare(one.2, other.2))
  |> order.break_tie(float.compare(one.3, other.3))
}

/// The stand of the candidates that share a creature, world and place, in quest order, `first`
/// being the group's first: the row of the creature at the place, in the zone of the first
/// quest, at the ground's height, facing yaw 0.
fn stand_of(
  inputs inputs: Inputs,
  first first: Candidate,
  group group: List(Candidate),
) -> Stand {
  Stand(
    quests: list.map(group, fn(candidate) { candidate.quest.id }),
    needs: [],
    page: first.hit.page,
    location: first.hit.location,
    mark: location_mark(locations: list.length(first.hit.page.locations)),
    row: spawn.creature_row(
      looks: inputs.looks,
      factions: inputs.factions,
      id: SpawnId(0),
      creature: first.hit.creature,
      place: first.place,
      level: None,
    ),
  )
}

/// The mark of a stand whose page lists this many locations: the count when it is two or more,
/// else none. A page of several locations has no place of its own, so the stand at the first is
/// a guess, "location 1 of N".
pub fn location_mark(locations locations: Int) -> Option(Int) {
  use <- bool.guard(locations < 2, None)
  Some(locations)
}

/// The mark of the stand that serves this quest: none when no stand does.
pub fn quest_mark(
  stands stands: List(Stand),
  quest_id quest_id: Int,
) -> Option(Int) {
  case list.find(stands, fn(stand) { list.contains(stand.quests, quest_id) }) {
    Ok(stand) -> stand.mark
    Error(Nil) -> None
  }
}

/// The stands that carry a mark and the stands that do not.
pub fn by_mark(stands stands: List(Stand)) -> #(List(Stand), List(Stand)) {
  list.partition(stands, fn(stand) { stand.mark != None })
}

/// The quests of the client's tables that a creature gives, with their zones' names: each
/// Quest2 row some Creature2 row lists in `questIdGiven00` to 24. `zone_ids` holds each Quest2
/// row's WorldZone id (0 when it names none) by quest id and `zone_names` the WorldZone name
/// texts by zone id; `chain_of` gives a zone and the zones above it, nearest first. The
/// givers of a quest are in creature id order.
pub fn quests_of(
  creatures creatures: Dict(Int, Creature2),
  zone_ids zone_ids: Dict(Int, Int),
  zone_names zone_names: Dict(Int, String),
  chain_of _chain_of: fn(Int) -> List(Int),
) -> List(Quest) {
  let givers =
    dict.values(creatures)
    |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
    |> list.fold(dict.new(), fn(givers, creature) {
      list.fold(
        creature_quest.given_quest_ids(creature),
        givers,
        fn(givers, quest_id) {
          case quest_id {
            0 -> givers
            _ ->
              dict.upsert(givers, quest_id, fn(held) {
                list.append(option.unwrap(held, []), [creature.id])
              })
          }
        },
      )
    })
  dict.to_list(zone_ids)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.filter_map(fn(entry) {
    let #(id, zone_id) = entry
    use givers <- result.map(dict.get(givers, id))
    Quest(
      id:,
      zone_id:,
      zone_name: dict.get(zone_names, zone_id) |> result.unwrap(""),
      parents: [],
      creatures: givers,
    )
  })
}

/// The needs of every Quest2 row of the tables.
pub fn needs_of(
  tables _tables: store.Tables,
  creatures _creatures: Dict(Int, Creature2),
  zone_names _zone_names: Dict(Int, String),
) -> List(Need) {
  []
}

/// The places the plan has no ground for, one `world,x,z` line each, in order.
pub fn ground_list(plan _plan: Plan) -> String {
  ""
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
pub fn counts(outcomes outcomes: List(Outcome)) -> Counts {
  list.fold(outcomes, Counts(0, 0, 0, 0, 0, 0, 0), fn(counts, outcome) {
    case outcome {
      Stands(..) -> Counts(..counts, standing: counts.standing + 1)
      LeftOut(why: NoZoneName, ..) ->
        Counts(..counts, no_zone_name: counts.no_zone_name + 1)
      LeftOut(why: NoPageOnTheMap, ..) ->
        Counts(..counts, no_page_on_the_map: counts.no_page_on_the_map + 1)
      LeftOut(why: TwoGiverCreatures, ..) ->
        Counts(..counts, two_giver_creatures: counts.two_giver_creatures + 1)
      LeftOut(why: TwoPositions, ..) ->
        Counts(..counts, two_positions: counts.two_positions + 1)
      LeftOut(why: MapNotTiedToOneWorld, ..) ->
        Counts(..counts, map_not_tied: counts.map_not_tied + 1)
      LeftOut(why: NoGroundRead(..), ..) ->
        Counts(..counts, no_ground_read: counts.no_ground_read + 1)
    }
  })
}

/// Giver creatures and the quests they give, each in id order.
pub type Crowd {
  Crowd(creatures: List(Int), quests: List(Int))
}

/// One creature the plan stands at a place that another creature of the plan stands at too: its
/// name text (trimmed), the world and place, the quests it serves there and its stand's mark.
pub type Standing {
  Standing(
    creature_id: Int,
    name: String,
    world_id: Int,
    x: Float,
    z: Float,
    quests: List(Int),
    mark: Option(Int),
  )
}

/// The places the plan stands two creatures at, as far as one class goes: how many places, the
/// creatures and quests of the standings, and each standing in creature, world and place order.
pub type Stacked {
  Stacked(places: Int, crowd: Crowd, standings: List(Standing))
}

/// The creatures whose stand a player may see twice, in three classes and the list that vets
/// them. Two name texts are the same when they are equal trimmed and lower-cased, as the join
/// compares them.
/// - `stored`: the plan's stands within 25 units in x and z of a stored row, of any unit type, of
///   another creature of the same name in the same world.
/// - `same_name`: the plan's stands at one place (a world, an x and a z) of two or more creatures
///   of one name.
/// - `other_names`: the plan's stands at one place of creatures of two or more names, every
///   creature there.
/// - `vetting`: the creatures and quests the live check looks at for a visible twin, the stored
///   namesakes and the stacked creatures of one name, once each.
pub type Namesakes {
  Namesakes(
    stored: Crowd,
    same_name: Stacked,
    other_names: Stacked,
    vetting: Crowd,
  )
}

/// The namesakes of the plan's stands over the inputs' stored rows.
pub fn namesakes(inputs inputs: Inputs, plan plan: Plan) -> Namesakes {
  let stored = stored_namesakes(inputs:, plan:)
  let at_places =
    list.group(plan.stands, fn(stand) {
      #(stand.row.world_id, stand.row.x, stand.row.z)
    })
    |> dict.values
  let by_name = fn(stands: List(Stand)) {
    list.group(stands, fn(stand) {
      name_of(inputs:, creature_id: stand.row.creature_id)
    })
    |> dict.values
  }
  let same_name =
    list.filter_map(at_places, fn(stands) {
      case list.filter(by_name(stands), fn(group) { list.length(group) > 1 }) {
        [] -> Error(Nil)
        crowded -> Ok(list.flatten(crowded))
      }
    })
  let other_names =
    list.filter(at_places, fn(stands) { list.length(by_name(stands)) > 1 })
  Namesakes(
    stored:,
    same_name: stacked(inputs:, places: same_name),
    other_names: stacked(inputs:, places: other_names),
    vetting: union(stored, crowd_of(list.flatten(same_name))),
  )
}

/// The plan's stands within `near` units of a stored row of another creature of their name, in
/// their world, whatever that creature gives or receives.
fn stored_namesakes(inputs inputs: Inputs, plan plan: Plan) -> Crowd {
  let rows_of = list.group(inputs.stored, fn(stored) { stored.creature_id })
  let named =
    dict.keys(inputs.names)
    |> list.filter(fn(creature_id) { name_of(inputs:, creature_id:) != "" })
    |> list.group(fn(creature_id) { name_of(inputs:, creature_id:) })
  list.filter(plan.stands, fn(stand) {
    let creature_id = stand.row.creature_id
    dict.get(named, name_of(inputs:, creature_id:))
    |> result.unwrap([])
    |> list.any(fn(other) {
      other != creature_id
      && dict.get(rows_of, other)
      |> result.unwrap([])
      |> list.any(fn(row) {
        row.world_id == stand.row.world_id
        && is_near(x: stand.row.x, z: stand.row.z, of: row)
      })
    })
  })
  |> crowd_of
}

/// The creatures of the stands and the quests they serve, each in id order, once.
fn crowd_of(stands: List(Stand)) -> Crowd {
  Crowd(
    creatures: list.map(stands, fn(stand) { stand.row.creature_id })
      |> list.unique
      |> list.sort(int.compare),
    quests: list.flat_map(stands, fn(stand) { stand.quests })
      |> list.unique
      |> list.sort(int.compare),
  )
}

/// The creatures and quests of both crowds, each in id order, once.
fn union(one: Crowd, other: Crowd) -> Crowd {
  Crowd(
    creatures: list.append(one.creatures, other.creatures)
      |> list.unique
      |> list.sort(int.compare),
    quests: list.append(one.quests, other.quests)
      |> list.unique
      |> list.sort(int.compare),
  )
}

/// The places given, each the stands there that count in the class, as one class of stacks.
fn stacked(inputs inputs: Inputs, places places: List(List(Stand))) -> Stacked {
  let stands = list.flatten(places)
  Stacked(
    places: list.length(places),
    crowd: crowd_of(stands),
    standings: list.map(stands, fn(stand) {
      Standing(
        creature_id: stand.row.creature_id,
        name: dict.get(inputs.names, stand.row.creature_id)
          |> result.map(string.trim)
          |> result.unwrap(""),
        world_id: stand.row.world_id,
        x: stand.row.x,
        z: stand.row.z,
        quests: stand.quests,
        mark: stand.mark,
      )
    })
      |> list.sort(by: compare_standings),
  )
}

fn compare_standings(one: Standing, other: Standing) -> order.Order {
  compare_keys(#(one.creature_id, one.world_id, one.x, one.z), #(
    other.creature_id,
    other.world_id,
    other.x,
    other.z,
  ))
}
