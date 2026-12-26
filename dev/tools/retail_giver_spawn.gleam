//// The rule of the quest giver import (`tools/retail_giver_import` runs it): which of the
//// creatures a quest needs the world database does not stand, where Jabbithole's record puts
//// them, and the spawn row each stands as. A retail record is a lead for what the world database
//// lacks (the client's tables say who gives a quest, never where the creature stands); every
//// value taken from a page is checked against the client's own tables.
////
//// ```
//// entries: each quest with a creature giver (Creature2 questIdGiven00 to 24), and each
////   `Need` of a quest: its receivers (questIdReceive00 to 24) and the creatures of each kill
////   (QuestObjective types 2, 8 and 16), talk (3) and use (12) objective
////
//// giver ─▶ a giver has a stored row, of any unit type, in any world ─▶ out of scope, no outcome
//// need  ─▶ a creature of it has such a row, or a client circle places one of its creatures
////          for any quest                                          ─▶ the same
//// entry ─▶ no zone of the quest's chain has a name                ─▶ NoZoneName
////       ─▶ no zone of the chain, nearest first, has a plain page of a creature's name
////          whose first location is on a map named as the zone     ─▶ NoPageOnTheMap
////       ─▶ that zone's pages are of 2 or more creatures          ─▶ TwoGiverCreatures
////       ─▶ their first locations are 2 or more places            ─▶ TwoPositions
////       ─▶ the map is not tied to exactly one world              ─▶ MapNotTiedToOneWorld
////       ─▶ the ground of the world has no height at the place    ─▶ NoGroundRead
////       ─▶ otherwise                                             ─▶ Stands
//// ```
////
//// - **The chain is the quest's WorldZone, then the zones above it** (WorldZone.parentZoneId):
////   a retail map is often named as a parent (zones 1412 and 1413 are under 936 "Farside").
////   The nearest zone with a page decides, and its refusals do not fall back to a parent. Both
////   are the server's choice, marked as every retail row is.
//// - **A client circle beats a retail page**, for every need of the creature it places, so a
////   retail row never takes a creature off another quest's circle. A talk or use objective with a
////   circle is served:
////   the server stands its creature at every circle (`objective_spawn`). A receiver or kill
////   circle serves when its world is one the server places circle creatures in: one that holds
////   a stored row or a retail giver's stand.
//// - **The ground that is missing is listed** (`ground_list`), so the extractor can take it
////   (`scripts/data/terrain_extract.py --also`) and a second run stands what waited for it.
//// - **A name and a map join a creature to a page.** The creature's name text, trimmed and lower-cased,
////   equals a plain page's name, and the page's place (`jabbithole_location.position`, the first
////   location a page lists) is on the map named as a zone of the quest's chain. A page lists several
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
//// - **One stand serves every quest of its creature at that place.** Several quests of one
////   creature at one place, given, received or targeted, are one row; respawn covers a kill
////   count.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{QuestObjectiveId, WorldLocation2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn.{type Looks, type Row}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/quest_row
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
  Plan(outcomes: List(Outcome), needs: List(NeedOutcome), stands: List(Stand))
}

/// How near, in the x-z plane, a creature of the giver's name must stand to a stand to be its
/// namesake: 25 units.
const near = 25.0

/// A page that joins a giver: the giver creature with its Creature2 row, the page and the place
/// it gives.
type Hit {
  Hit(creature_id: Int, creature: Creature2, page: Page, location: Location)
}

/// An entry whose creature stands: the quest, the part (none for its giver), the hit the
/// creature joined, the world its map is tied to and the place there, at the ground's height.
type Candidate {
  Candidate(
    quest: Quest,
    part: Option(Role),
    hit: Hit,
    world_id: Int,
    place: Place,
  )
}

/// The worlds the stands of these inputs may be in: the worlds of the tied maps that a zone of
/// the chain of an entry no stored row serves names, the grounds the shell reads.
pub fn worlds(inputs inputs: Inputs) -> List(Int) {
  let tied = tied_maps(map_worlds: inputs.map_worlds)
  let needed =
    list.map(judged_needs(inputs:), fn(need) { need.quest })
    |> list.append(judged_quests(inputs:), _)
  list.flat_map(needed, fn(quest) { zone_names_of(quest:) })
  |> list.filter_map(dict.get(tied, _))
  |> list.unique
  |> list.sort(int.compare)
}

/// The names of the quest's zone and of the zones above it, nearest first, as the join compares
/// them; a zone with no name is left out.
fn zone_names_of(quest quest: Quest) -> List(String) {
  [quest.zone_name, ..list.map(quest.parents, fn(zone) { zone.name })]
  |> list.map(normal)
  |> list.filter(fn(name) { name != "" })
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

/// Whether a creature of the quest is one of `creatures`: one a stored row stands, or one a
/// client circle places.
fn is_among(creatures creatures: Set(Int), quest quest: Quest) -> Bool {
  list.any(quest.creatures, set.contains(creatures, _))
}

fn stored_creature_ids(inputs inputs: Inputs) -> Set(Int) {
  set.from_list(list.map(inputs.stored, fn(stored) { stored.creature_id }))
}

/// The quests whose giver no stored row serves, in quest id order.
fn judged_quests(inputs inputs: Inputs) -> List(Quest) {
  let stored = stored_creature_ids(inputs:)
  list.sort(inputs.quests, fn(one, other) { int.compare(one.id, other.id) })
  |> list.filter(fn(quest) { !is_among(creatures: stored, quest:) })
}

/// The needs no stored row serves, in quest id order, a quest's in the order given.
fn judged_needs(inputs inputs: Inputs) -> List(Need) {
  let stored = stored_creature_ids(inputs:)
  list.sort(inputs.needs, fn(one, other) {
    int.compare(one.quest.id, other.quest.id)
  })
  |> list.filter(fn(need) { !is_among(creatures: stored, quest: need.quest) })
}

/// Whether a client circle places a creature of the need: any circle of a talk or use objective,
/// and a receiver or kill circle in one of `served`, the worlds circle creatures are placed in.
fn circle_serves(need need: Need, served served: Set(Int)) -> Bool {
  case need.role {
    Talk(..) | Use(..) -> need.circle_worlds != []
    Receiver | Kill(..) -> list.any(need.circle_worlds, set.contains(served, _))
  }
}

/// The plan for these inputs.
pub fn plan(inputs inputs: Inputs) -> Plan {
  let by_name = pages_by_name(pages: inputs.pages)
  let tied = tied_maps(map_worlds: inputs.map_worlds)
  let judge_entry = fn(quest, part) {
    judge(inputs:, by_name:, tied:, quest:, part:)
  }
  let givers =
    judged_quests(inputs:)
    |> list.map(fn(quest) { #(quest, judge_entry(quest, None)) })
  let giver_stands = list.filter_map(givers, fn(held) { held.1 })
  let served =
    list.map(inputs.stored, fn(stored) { stored.world_id })
    |> list.append(list.map(giver_stands, fn(stand) { stand.world_id }))
    |> set.from_list
  let circled =
    list.filter(inputs.needs, circle_serves(_, served))
    |> list.flat_map(fn(need) { need.quest.creatures })
    |> set.from_list
  let needs =
    judged_needs(inputs:)
    |> list.filter(fn(need) { !is_among(creatures: circled, quest: need.quest) })
    |> list.map(fn(need) { #(need, judge_entry(need.quest, Some(need.role))) })
  let stands =
    list.append(giver_stands, list.filter_map(needs, fn(held) { held.1 }))
    |> list.sort(compare_places)
    |> list.chunk(place_of)
    |> list.filter_map(fn(group) {
      case group {
        [first, ..] -> Ok(stand_of(inputs:, first:, group:))
        [] -> Error(Nil)
      }
    })
  Plan(
    outcomes: list.map(givers, fn(held) {
      outcome_of(quest: held.0, judged: held.1)
    }),
    needs: list.map(needs, fn(held) {
      NeedOutcome(
        role: { held.0 }.role,
        outcome: outcome_of(quest: { held.0 }.quest, judged: held.1),
      )
    }),
    stands:,
  )
}

fn outcome_of(
  quest quest: Quest,
  judged judged: Result(Candidate, Why),
) -> Outcome {
  case judged {
    Ok(candidate) ->
      Stands(quest_id: quest.id, creature_id: candidate.hit.creature_id)
    Error(why) -> LeftOut(quest_id: quest.id, why:)
  }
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

/// What the rule makes of one entry nothing serves: the candidate, or the first reason that
/// holds.
fn judge(
  inputs inputs: Inputs,
  by_name by_name: Dict(String, List(Page)),
  tied tied: Dict(String, Int),
  quest quest: Quest,
  part part: Option(Role),
) -> Result(Candidate, Why) {
  let zones = zone_names_of(quest:)
  use <- bool.guard(zones == [], Error(NoZoneName))
  use #(zone, first, hits) <- result.try(
    list.find_map(zones, fn(zone) {
      case hits(inputs:, by_name:, quest:, zone:) {
        [first, ..] as hits -> Ok(#(zone, first, hits))
        [] -> Error(Nil)
      }
    })
    |> result.replace_error(NoPageOnTheMap),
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
  Candidate(quest:, part:, hit: first, world_id:, place:)
}

/// Whether the values are one value, however often it is listed.
fn one_of(values: List(a)) -> Bool {
  list.length(list.unique(values)) == 1
}

/// The pages of the quest's creatures whose place is on the map the zone names, in the order of
/// the creatures and of the file.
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

/// The stand of the candidates that share a creature, world and place, givers first and then
/// the needs, each in quest order, `first` being the group's first: the row of the creature at
/// the place, in the zone of the first quest, at the ground's height, facing yaw 0.
fn stand_of(
  inputs inputs: Inputs,
  first first: Candidate,
  group group: List(Candidate),
) -> Stand {
  Stand(
    quests: list.filter_map(group, fn(candidate) {
      case candidate.part {
        None -> Ok(candidate.quest.id)
        Some(_) -> Error(Nil)
      }
    }),
    needs: list.filter_map(group, fn(candidate) {
      case candidate.part {
        Some(role) -> Ok(#(candidate.quest.id, role))
        None -> Error(Nil)
      }
    }),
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

/// Every quest the stand serves, given or needed, each once, in id order.
pub fn quests_served(stand stand: Stand) -> List(Int) {
  list.map(stand.needs, fn(need) { need.0 })
  |> list.append(stand.quests, _)
  |> list.unique
  |> list.sort(int.compare)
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

/// The creatures of each quest a column set of Creature2 names (`ids_of`), by quest id, in
/// creature id order.
fn by_quest(
  creatures creatures: Dict(Int, Creature2),
  ids_of ids_of: fn(Creature2) -> List(Int),
) -> Dict(Int, List(Int)) {
  dict.values(creatures)
  |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
  |> list.fold(dict.new(), fn(held, creature) {
    list.fold(list.unique(ids_of(creature)), held, fn(held, quest_id) {
      case quest_id {
        0 -> held
        _ ->
          dict.upsert(held, quest_id, fn(creatures) {
            list.append(option.unwrap(creatures, []), [creature.id])
          })
      }
    })
  })
}

/// The quest in its zone, with the zones above it: `chain_of` gives a zone and the zones above
/// it, nearest first.
fn quest_in(
  id id: Int,
  zone_id zone_id: Int,
  zone_names zone_names: Dict(Int, String),
  chain_of chain_of: fn(Int) -> List(Int),
  creatures creatures: List(Int),
) -> Quest {
  let name_of = fn(zone_id) {
    dict.get(zone_names, zone_id) |> result.unwrap("")
  }
  Quest(
    id:,
    zone_id:,
    zone_name: name_of(zone_id),
    parents: list.drop(chain_of(zone_id), 1)
      |> list.map(fn(above) { Zone(id: above, name: name_of(above)) }),
    creatures:,
  )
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
  chain_of chain_of: fn(Int) -> List(Int),
) -> List(Quest) {
  let givers = by_quest(creatures:, ids_of: creature_quest.given_quest_ids)
  dict.to_list(zone_ids)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.filter_map(fn(entry) {
    let #(id, zone_id) = entry
    use givers <- result.map(dict.get(givers, id))
    quest_in(id:, zone_id:, zone_names:, chain_of:, creatures: givers)
  })
}

/// The needs of every Quest2 row of the tables, in quest id order: its receivers, when a
/// creature receives it, with its receiver circle, then each kill, talk and use objective that
/// names a creature, with the circles it marks. A circle with no WorldLocation2 row, and one in
/// the Skyplot, where nothing is placed, is none.
pub fn needs_of(
  tables tables: store.Tables,
  creatures creatures: Dict(Int, Creature2),
  zone_names zone_names: Dict(Int, String),
) -> List(Need) {
  let receivers =
    by_quest(creatures:, ids_of: creature_quest.received_quest_ids)
  let circle_worlds = fn(marker_ids) {
    list.filter_map(marker_ids, fn(marker_id) {
      world_location2.get(tables:, id: WorldLocation2Id(marker_id))
      |> result.map(fn(circle) { circle.world_id })
    })
    |> list.filter(fn(world_id) { world_id != start_place.skyplot_world })
    |> list.unique
  }
  quest2.all(tables)
  |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
  |> list.flat_map(fn(quest) {
    let need = fn(role, creatures, marker_ids) {
      Need(
        role:,
        quest: quest_in(
          id: quest.id,
          zone_id: quest.world_zone_id,
          zone_names:,
          chain_of: top_zone.chain(tables:, world_zone_id: _),
          creatures:,
        ),
        circle_worlds: circle_worlds(marker_ids),
      )
    }
    let receiver = case dict.get(receivers, quest.id) {
      Ok(creatures) -> [
        need(Receiver, creatures, [quest.world_location2_id_receiver]),
      ]
      Error(Nil) -> []
    }
    let targets =
      quest_row.objective_ids(quest:)
      |> list.filter_map(fn(objective_id) {
        use objective <- result.try(quest_objective.get(
          tables:,
          id: QuestObjectiveId(objective_id),
        ))
        use #(role, creatures) <- result.map(target_of(tables:, objective:))
        need(role, creatures, quest_row.marker_ids(objective:))
      })
    list.append(receiver, targets)
  })
}

/// The part and the creatures of a kill, talk or use objective that names any.
fn target_of(
  tables tables: store.Tables,
  objective objective: QuestObjective,
) -> Result(#(Role, List(Int)), Nil) {
  let kind = objective_kind.of_row(objective)
  let named = case
    objective_kind.placed_target(kind),
    objective_kind.talked_creature(kind),
    objective_kind.used_creature(kind)
  {
    Ok(placed), _, _ ->
      Ok(#(Kill(objective.id), target_group.placed_creatures(tables:, placed:)))
    Error(Nil), Ok(creature), _ -> Ok(#(Talk(objective.id), [creature.value]))
    Error(Nil), Error(Nil), Ok(creature) ->
      Ok(#(Use(objective.id), [creature.value]))
    Error(Nil), Error(Nil), Error(Nil) -> Error(Nil)
  }
  case named {
    Ok(#(_, [])) -> Error(Nil)
    other -> other
  }
}

/// The places the plan has no ground for, one `world,x,z` line each, once, in world, x and z
/// order: what `scripts/data/terrain_extract.py --also` reads.
pub fn ground_list(plan plan: Plan) -> String {
  list.map(plan.needs, fn(need) { need.outcome })
  |> list.append(plan.outcomes, _)
  |> list.filter_map(fn(outcome) {
    case outcome {
      LeftOut(why: NoGroundRead(world_id:, x:, z:), ..) ->
        Ok(#(0, world_id, x, z))
      LeftOut(..) | Stands(..) -> Error(Nil)
    }
  })
  |> list.unique
  |> list.sort(compare_keys)
  |> list.map(fn(place) {
    int.to_string(place.1)
    <> ","
    <> float.to_string(place.2)
    <> ","
    <> float.to_string(place.3)
    <> "\n"
  })
  |> string.concat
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
    quests: list.flat_map(stands, quests_served)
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
        quests: quests_served(stand),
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
