//// The rule of the quest giver import (`tools/retail_giver_import` runs it): which of the
//// creatures a quest needs the world database does not stand, where Jabbithole's record puts
//// them, and the spawn row each stands as. The client's tables say who gives a quest, never
//// where the creature stands, so a page is a lead, checked against the client's own tables.
////
//// ```
//// entries: each quest with a creature giver (Creature2 questIdGiven00 to 24), and each `Need`:
////   its receivers (questIdReceive00 to 24) and the creatures of each kill (QuestObjective
////   types 2, 8 and 16), talk (3) and use (12) objective
////
//// giver ─▶ a giver has a stored row outside the built dungeons and expeditions ─▶ no outcome
//// need  ─▶ a creature of it has such a row, or a client circle places one, in any world ─▶ none
//// entry ─▶ no zone of the quest's chain has a name                ─▶ NoZoneName
////       ─▶ no zone of the chain, nearest first, has a plain page of a creature's name
////          whose first location is on a map named as the zone     ─▶ NoPageOnTheMap
////       ─▶ that zone's pages are of 2 or more creatures          ─▶ TwoGiverCreatures
////       ─▶ their first locations are 2 or more places            ─▶ TwoPositions
////       ─▶ the map is not tied to exactly one world              ─▶ MapNotTiedToOneWorld
////       ─▶ the content load neither starts nor sends the creature ─▶ NotStarted
////       ─▶ a giver, and a circle places it in the page's world   ─▶ AtItsCircle
////       ─▶ no namesake near, and the ground has no height there  ─▶ NoGroundRead
////       ─▶ the client only ever calls the player as the creature ─▶ CallOnly
////       ─▶ otherwise                                             ─▶ Stands
//// need left out, a creature of it standing by a giver's row of the plan ─▶ none
//// ```
////
//// - **The chain is the quest's WorldZone, then the zones above it** (WorldZone.parentZoneId):
////   a retail map is often named as a parent (zones 1412 and 1413 are under 936 "Farside").
////   Matching a parent, and the nearest zone with a page deciding (refusals included), are the
////   server's choices, marked as every retail row is.
//// - **A name and a map join a creature to a page**, its place the first location the page lists
////   (`jabbithole_location.position`). The client's MapZoneWorldJoin ties the map to a world.
//// - **A client circle beats a retail page**, since a stored row of a creature in a world takes
////   the place of the units the circles place there. The circles are the server's own placement
////   (`objective_spawn.place`), asked until every circle yielded to still stands beside the
////   written rows (`plan_with_standing_circles`).
//// - **A creature that only calls stands nowhere** (`call_only`): its page is another creature's
////   of the same name. It limits this import alone: a stored row of such a creature stays.
//// - **The height** is that of a stored row of a creature of the same name within 5 units in x
////   and z, where there is one: creatures in caves and buildings stand far off the terrain,
////   which is all the ground holds. Else it is the ground's, never 0. The page has no height and
////   no facing, so the row faces yaw 0, marked a guess (`facing_guess`).
//// - **The row** is `spawn.creature_row`'s with the unit type the circle placement gives the
////   creature (`spawn.paired_unit_type`).
//// - **One stand serves every quest of its creature at that place**; respawn covers a kill count.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/root/content/spawn as content_spawn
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
import gleam/pair
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_location.{type Location, type Page, Location}
import tools/map_zone_worlds

/// A quest and the creatures of one part in it: its Quest2 id, the WorldZone it is in (0 when
/// it names none) with that zone's name (empty when the zone has no name text), the names of the
/// zones above it, nearest first, and the creatures (its givers, or the ones a `Need` names).
pub type Quest {
  Quest(
    id: Int,
    zone_id: Int,
    zone_name: String,
    parent_names: List(String),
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

/// A creature a quest needs besides its giver: the part, and the quest with the creatures that
/// fill it.
pub type Need {
  Need(role: Role, quest: Quest)
}

/// What the rule did for a need nothing else serves.
pub type NeedOutcome {
  NeedOutcome(role: Role, outcome: Outcome)
}

/// A stored spawn row, as far as the rule reads it: its id, the unit type of the row, its
/// creature, its world, its place on the ground and its height.
pub type Stored {
  Stored(
    spawn_id: SpawnId,
    creature_id: Int,
    entity_type: Int,
    world_id: Int,
    x: Float,
    y: Float,
    z: Float,
  )
}

/// What the rule reads: the quests with a creature giver, every Creature2 row with the name
/// text of its creature, the needs of each quest, the stored rows the importer did not write, the
/// plain pages with locations, the ground of each world a stand may be in and the tables' looks
/// and factions, `call_only`, the creatures that only ever call (`call_only`), `unstarted`, the
/// creatures the server would not start, `circled`, the (world, creature) pairs the client's
/// circles place (`plan_with_standing_circles` sets the last two), and `built_worlds`, the worlds
/// of the built dungeons and expeditions.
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
    call_only: Set(Int),
    unstarted: Set(Int),
    circled: Set(#(Int, Int)),
    built_worlds: List(Int),
  )
}

/// Why a quest's giver, or a need of it, is left out.
pub type Why {
  NoZoneName
  NoPageOnTheMap
  TwoGiverCreatures
  TwoPositions
  MapNotTiedToOneWorld
  NoGroundRead(world_id: Int, x: Float, z: Float)
  /// The content load would neither start the creature (`creature_id`) nor send it as a static
  /// object, so a row would stand nobody.
  NotStarted(creature_id: Int)
  /// The creature (`creature_id`) only ever calls the player (`call_only`), so the page is of
  /// another creature of its name.
  CallOnly(creature_id: Int)
}

/// What the rule did for an entry (a quest's giver, or a need of it) nothing else serves.
pub type Outcome {
  /// The entry's creature stands, as the `Stand` of the creature, world and place says.
  Stands(quest_id: Int, creature_id: Int)
  /// The giver's creature is one a client circle places in the world of its page (`world_id`),
  /// so no retail row is written for it.
  AtItsCircle(quest_id: Int, creature_id: Int, world_id: Int)
  LeftOut(quest_id: Int, why: Why)
}

/// A creature standing in a world at a place a page gives: the quests it serves there, the
/// page and the location it was read from, the stand's mark (`location_mark` of the count of
/// locations the page lists, derived once here), whether its height is a stored namesake's
/// (else the ground's) and the spawn row (its id 0: the table gives the
/// id). The row's page address and capture are the page's. `quests` are the ones the creature
/// gives here; `needs` the quests it stands here for in another part.
pub type Stand {
  Stand(
    quests: List(Int),
    needs: List(#(Int, Role)),
    page: Page,
    location: Location,
    mark: Option(Int),
    at_namesake_height: Bool,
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

/// How near, in the x-z plane, a stored namesake must stand to a page's place for the stand to
/// take its height: 5 units.
const height_reach = 5.0

/// A page that joins an entry: the creature with its Creature2 row, the page and the place
/// it gives.
type Hit {
  Hit(creature_id: Int, creature: Creature2, page: Page, location: Location)
}

/// An entry whose page joins a map tied to one world: the quest, the part (none for its
/// giver), the hit the creature joined and that world.
type Candidate {
  Candidate(quest: Quest, part: Option(Role), hit: Hit, world_id: Int)
}

/// A candidate with its place in its world, at the ground's height or a stored namesake's.
type Grounded {
  Grounded(candidate: Candidate, place: Place, at_namesake_height: Bool)
}

/// An entry's candidate, with that candidate at its height or why it cannot stand
/// there; or why its pages give none.
type Judged =
  Result(#(Candidate, Result(Grounded, Why)), Why)

/// Each entry no stored row serves, as judged, in quest id order.
type Entries {
  Entries(givers: List(#(Quest, Judged)), needs: List(#(Need, Judged)))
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
  [quest.zone_name, ..quest.parent_names]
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

/// The creatures with a stored row outside the built dungeons and expeditions. A row inside one
/// serves no quest out in the world: its player is not there yet, so the creature still stands
/// outside (Freight Supervisor Lola, Creature2 71762, inside Fragment Zero and at its
/// transports).
fn stored_creature_ids(inputs inputs: Inputs) -> Set(Int) {
  inputs.stored
  |> list.filter(fn(row) { !list.contains(inputs.built_worlds, row.world_id) })
  |> list.map(fn(row) { row.creature_id })
  |> set.from_list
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

/// The plan whose circles still stand once its rows are written, with `inputs` holding them as
/// `circled` and the creatures the server would not start as `unstarted`. `placed` gives the
/// (world, creature) pairs the circles place over the stored rows and the rows handed to it.
/// `started` gives the creatures the content load starts or sends of the rows handed to it,
/// which are one row of each creature the pages give, each with an id of its own.
///
/// A written row can take another creature's circle unit (a quest has one receiver stand, and a
/// stored row of any of its receivers takes it), so what stands before the rows exist does not
/// settle who yields. The first set is what stands with a row of no creature in each world of
/// `worlds`, which serves every world a stand may be in and takes no unit away. Then the
/// set's plan is made, its rows are placed over, and the pairs of the set that no longer stand
/// are taken out, until none is lost. The set only shrinks, so this ends. The plan writes no
/// row for a pair it holds (a giver yields to it, and a need with its creature is served), so a
/// lost pair is a creature with no unit in that world. A world whose every candidate yields
/// gets no row, so its circles are lost and its candidates stand.
pub fn plan_with_standing_circles(
  inputs inputs: Inputs,
  placed placed: fn(List(Row)) -> Result(Set(#(Int, Int)), failure),
  started started: fn(List(Row)) -> Result(Set(Int), failure),
) -> Result(#(Inputs, Plan), failure) {
  let entries = entries(inputs:)
  let asked = asked_rows(inputs:, entries:)
  use starting <- result.try(started(asked))
  let unstarted =
    set.difference(from: content_spawn.standing(asked), minus: starting)
  use circled <- result.try(placed(list.map(worlds(inputs:), inert_row)))
  without_lost_circles(
    inputs: Inputs(..inputs, unstarted:, circled:),
    entries:,
    placed:,
  )
}

/// One row of each creature the entries' pages give, as it would be written but at height 0,
/// with the creature's id as the row's: what the content load is asked about.
fn asked_rows(inputs inputs: Inputs, entries entries: Entries) -> List(Row) {
  list.append(
    list.map(entries.givers, fn(held) { held.1 }),
    list.map(entries.needs, fn(held) { held.1 }),
  )
  |> result.values
  |> list.map(fn(joined) { #({ joined.0 }.hit.creature_id, joined.0) })
  |> dict.from_list
  |> dict.to_list
  |> list.filter_map(fn(entry) {
    let #(creature_id, candidate) = entry
    use place <- result.map(place_at(candidate:, height: 0.0))
    row_of(
      inputs:,
      id: SpawnId(creature_id),
      creature: candidate.hit.creature,
      place:,
    )
  })
}

/// The plan of the entries with the pairs of `circled` that its rows take away left out of
/// `inputs`, planned again until none is.
fn without_lost_circles(
  inputs inputs: Inputs,
  entries entries: Entries,
  placed placed: fn(List(Row)) -> Result(Set(#(Int, Int)), failure),
) -> Result(#(Inputs, Plan), failure) {
  let plan = decide(inputs:, entries:)
  use standing <- result.try(
    placed(list.map(plan.stands, fn(stand) { stand.row })),
  )
  let held = set.intersection(inputs.circled, standing)
  case set.size(held) == set.size(inputs.circled) {
    True -> Ok(#(inputs, plan))
    False ->
      without_lost_circles(
        inputs: Inputs(..inputs, circled: held),
        entries:,
        placed:,
      )
  }
}

/// A spawn row of no creature (Creature2 holds no id 0), which stands nothing and serves no
/// quest: it makes its world one the placement serves.
fn inert_row(world_id: Int) -> Row {
  spawn.Row(
    id: SpawnId(0),
    entity_type: 0,
    creature_id: 0,
    world_id:,
    area_id: 0,
    x: 0.0,
    y: 0.0,
    z: 0.0,
    rotation_x: 0.0,
    rotation_y: 0.0,
    rotation_z: 0.0,
    display_info_id: 0,
    outfit_info_id: 0,
    faction_id: 0,
    base_faction_id: 0,
    world_object_id: 0,
    world_socket_id: 0,
    health: None,
    level: None,
  )
}

/// The plan for these inputs, over the circles they hold.
pub fn plan(inputs inputs: Inputs) -> Plan {
  decide(inputs:, entries: entries(inputs:))
}

/// What the pages and the ground give the entries, which no circle changes.
fn entries(inputs inputs: Inputs) -> Entries {
  let by_name = pages_by_name(pages: inputs.pages)
  let tied = tied_maps(map_worlds: inputs.map_worlds)
  // Each entry: the candidate its page gives, and that candidate at its height.
  let namesakes = stored_by_name(inputs:)
  let judge_entry = fn(quest, part) {
    use candidate <- result.map(join(inputs:, by_name:, tied:, quest:, part:))
    #(candidate, grounded(inputs:, namesakes:, candidate:))
  }
  let givers =
    judged_quests(inputs:)
    |> list.map(fn(quest) { #(quest, judge_entry(quest, None)) })
  let needs =
    judged_needs(inputs:)
    |> list.map(fn(need) { #(need, judge_entry(need.quest, Some(need.role))) })
  Entries(givers:, needs:)
}

/// The plan of the entries: which the server would not start, which yield to a circle of
/// `circled`, what stands, and which needs a giver's row serves.
fn decide(inputs inputs: Inputs, entries entries: Entries) -> Plan {
  let circled_creatures = set.map(inputs.circled, pair.second)
  let givers =
    list.map(entries.givers, fn(held) {
      let #(quest, judged) = held
      case if_started(inputs:, judged:) {
        Ok(#(candidate, at_ground)) ->
          case
            set.contains(inputs.circled, #(
              candidate.world_id,
              candidate.hit.creature_id,
            ))
          {
            True -> #(
              AtItsCircle(
                quest_id: quest.id,
                creature_id: candidate.hit.creature_id,
                world_id: candidate.world_id,
              ),
              Error(Nil),
            )
            False -> settled(inputs:, quest:, judged: at_ground)
          }
        Error(why) -> settled(inputs:, quest:, judged: Error(why))
      }
    })
  let stood_by_givers =
    list.filter_map(givers, fn(held) {
      result.map(held.1, fn(grounded) { grounded.candidate.hit.creature_id })
    })
    |> set.from_list
  let needs =
    entries.needs
    |> list.filter(fn(held) {
      !is_among(creatures: circled_creatures, quest: { held.0 }.quest)
    })
    |> list.filter_map(fn(held) {
      let #(need, judged) = held
      let at_ground =
        if_started(inputs:, judged:)
        |> result.try(fn(joined) { joined.1 })
      let #(outcome, stand) =
        settled(inputs:, quest: need.quest, judged: at_ground)
      // a creature of the part that stands by a giver's row serves it
      let served =
        result.is_error(stand)
        && is_among(creatures: stood_by_givers, quest: need.quest)
      case served {
        True -> Error(Nil)
        False -> Ok(#(NeedOutcome(role: need.role, outcome:), stand))
      }
    })
  let stands =
    list.append(
      list.filter_map(givers, fn(held) { held.1 }),
      list.filter_map(needs, fn(held) { held.1 }),
    )
    |> list.sort(compare_places)
    |> list.chunk(fn(grounded) { place_of(grounded.candidate) })
    |> list.filter_map(fn(group) {
      case group {
        [first, ..] -> Ok(stand_of(inputs:, first:, group:))
        [] -> Error(Nil)
      }
    })
  Plan(
    outcomes: list.map(givers, fn(held) { held.0 }),
    needs: list.map(needs, fn(held) { held.0 }),
    stands:,
  )
}

/// The entry as judged, left out when the server would not start the creature its page gives.
fn if_started(inputs inputs: Inputs, judged judged: Judged) -> Judged {
  use #(candidate, at_ground) <- result.try(judged)
  let creature_id = candidate.hit.creature_id
  case set.contains(inputs.unstarted, creature_id) {
    True -> Error(NotStarted(creature_id:))
    False -> Ok(#(candidate, at_ground))
  }
}

/// The words of a Creature2 row's note (`description`) that say the creature only calls the
/// player or is not spawned, as the note reads with its letters alone, lower-cased: the client's
/// authors write "Comm Call", "Comm.Call", "COMM-ONLY", "(NoSpawn)" and "NOT Spawned".
const call_only_notes = [
  "commcall", "comcall", "commonly", "commsonly", "communicatoronly",
  "commgiveronly", "nospawn", "notspawned",
]

/// The creatures that only ever call the player: the row's note says so (`call_only_notes`) and
/// each quest the creature gives comes by its own call. `calls` holds the (quest, creature) pairs
/// of the calls that ring, so every quest such a creature gives starts without it standing.
pub fn call_only(
  creatures creatures: Dict(Int, Creature2),
  calls calls: Set(#(Int, Int)),
) -> Set(Int) {
  dict.values(creatures)
  |> list.filter_map(fn(creature) {
    let given = creature_quest.distinct_given_quest_ids(creature)
    let only_calls =
      given != []
      && list.all(given, fn(quest_id) {
        set.contains(calls, #(quest_id, creature.id))
      })
      && notes_a_caller(note: creature.description)
    case only_calls {
      True -> Ok(creature.id)
      False -> Error(Nil)
    }
  })
  |> set.from_list
}

/// Whether the note's letters hold one of `call_only_notes`.
fn notes_a_caller(note note: String) -> Bool {
  let letters =
    string.lowercase(note)
    |> string.to_graphemes
    |> list.filter(string.contains("abcdefghijklmnopqrstuvwxyz", _))
    |> string.concat
  list.any(call_only_notes, string.contains(letters, _))
}

/// The outcome of an entry no circle takes, with the candidate that stands when it does: a creature
/// that only calls never does.
fn settled(
  inputs inputs: Inputs,
  quest quest: Quest,
  judged judged: Result(Grounded, Why),
) -> #(Outcome, Result(Grounded, Nil)) {
  let judged = {
    use grounded <- result.try(judged)
    let creature_id = grounded.candidate.hit.creature_id
    case set.contains(inputs.call_only, creature_id) {
      True -> Error(CallOnly(creature_id:))
      False -> Ok(grounded)
    }
  }
  case judged {
    Ok(grounded) -> #(
      Stands(
        quest_id: quest.id,
        creature_id: grounded.candidate.hit.creature_id,
      ),
      Ok(grounded),
    )
    Error(why) -> #(LeftOut(quest_id: quest.id, why:), Error(Nil))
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

/// The square of the distance in x and z from a place to a stored row.
fn distance_squared(x x: Float, z z: Float, of other: Stored) -> Float {
  let across = x -. other.x
  let down = z -. other.z
  across *. across +. down *. down
}

/// The stored rows by the name of their creature (`name_of`); a creature with no name has none.
fn stored_by_name(inputs inputs: Inputs) -> Dict(String, List(Stored)) {
  list.group(inputs.stored, fn(row) {
    name_of(inputs:, creature_id: row.creature_id)
  })
  |> dict.delete("")
}

/// The height of the stored row of a creature of the candidate's name that is nearest to the
/// page's place in x and z, among those of its world within `height_reach`; the lowest row id on
/// a tie.
fn namesake_height(
  inputs inputs: Inputs,
  namesakes namesakes: Dict(String, List(Stored)),
  candidate candidate: Candidate,
) -> Result(Float, Nil) {
  let Location(x:, z:, ..) = candidate.hit.location
  dict.get(namesakes, name_of(inputs:, creature_id: candidate.hit.creature_id))
  |> result.unwrap([])
  |> list.filter_map(fn(row) {
    let away = distance_squared(x:, z:, of: row)
    case
      row.world_id == candidate.world_id
      && away <=. height_reach *. height_reach
    {
      True -> Ok(#(away, row))
      False -> Error(Nil)
    }
  })
  |> list.sort(fn(one, other) {
    let #(SpawnId(one_id), SpawnId(other_id)) = #(
      { one.1 }.spawn_id,
      { other.1 }.spawn_id,
    )
    float.compare(one.0, other.0)
    |> order.break_tie(int.compare(one_id, other_id))
  })
  |> list.first
  |> result.map(fn(nearest) { { nearest.1 }.y })
}

/// The candidate of one entry no stored row serves, or the first reason its pages give none.
fn join(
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
  use world_id <- result.map(
    dict.get(tied, zone) |> result.replace_error(MapNotTiedToOneWorld),
  )
  Candidate(quest:, part:, hit: first, world_id:)
}

/// The candidate at a stored namesake's height (`namesake_height`), or else at the ground's, in
/// its world, in the quest's zone, or why it cannot stand there.
fn grounded(
  inputs inputs: Inputs,
  namesakes namesakes: Dict(String, List(Stored)),
  candidate candidate: Candidate,
) -> Result(Grounded, Why) {
  let Candidate(hit:, world_id:, ..) = candidate
  let Location(x:, z:, ..) = hit.location
  use #(height, at_namesake_height) <- result.try(
    case namesake_height(inputs:, namesakes:, candidate:) {
      Ok(height) -> Ok(#(height, True))
      Error(Nil) ->
        dict.get(inputs.grounds, world_id)
        |> result.try(fn(ground) {
          terrain.height_at(ground:, x:, z:) |> result.replace_error(Nil)
        })
        |> result.map(fn(height) { #(height, False) })
        |> result.replace_error(NoGroundRead(world_id:, x:, z:))
    },
  )
  use place <- result.map(
    place_at(candidate:, height:)
    |> result.replace_error(MapNotTiedToOneWorld),
  )
  Grounded(candidate:, place:, at_namesake_height:)
}

/// The candidate's place at a height, facing yaw 0, in its quest's zone.
fn place_at(
  candidate candidate: Candidate,
  height height: Float,
) -> Result(Place, Nil) {
  let Location(x:, z:, ..) = candidate.hit.location
  start_place.place(
    world_id: candidate.world_id,
    world_zone_id: candidate.quest.zone_id,
    x:,
    y: height,
    z:,
    facing: start_place.unturned,
  )
}

/// The row of a creature at a place, as the import writes it: `spawn.creature_row`'s, with the
/// unit type the circle placement gives the creature.
fn row_of(
  inputs inputs: Inputs,
  id id: SpawnId,
  creature creature: Creature2,
  place place: Place,
) -> Row {
  spawn.Row(
    ..spawn.creature_row(
      looks: inputs.looks,
      factions: inputs.factions,
      id:,
      creature:,
      place:,
      level: None,
    ),
    entity_type: spawn.paired_unit_type(creature:),
  )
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

fn compare_places(one: Grounded, other: Grounded) -> order.Order {
  compare_keys(place_of(one.candidate), place_of(other.candidate))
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
/// the place, in the zone of the first quest, at the first one's height, facing yaw 0.
fn stand_of(
  inputs inputs: Inputs,
  first first: Grounded,
  group group: List(Grounded),
) -> Stand {
  let Grounded(place:, at_namesake_height:, ..) = first
  let group = list.map(group, fn(grounded) { grounded.candidate })
  let first = first.candidate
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
    at_namesake_height:,
    row: row_of(inputs:, id: SpawnId(0), creature: first.hit.creature, place:),
  )
}

/// Every quest the stand serves, given or needed, each once, in id order.
fn quests_served(stand stand: Stand) -> List(Int) {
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

/// The mark of the stand that serves this quest's giver: none when no stand does.
pub fn quest_mark(
  stands stands: List(Stand),
  quest_id quest_id: Int,
) -> Option(Int) {
  mark_of(stands:, serves: fn(stand) { list.contains(stand.quests, quest_id) })
}

/// The mark of the stand that serves this part of a quest: none when no stand does.
pub fn need_mark(
  stands stands: List(Stand),
  quest_id quest_id: Int,
  role role: Role,
) -> Option(Int) {
  mark_of(stands:, serves: fn(stand) {
    list.contains(stand.needs, #(quest_id, role))
  })
}

fn mark_of(
  stands stands: List(Stand),
  serves serves: fn(Stand) -> Bool,
) -> Option(Int) {
  case list.find(stands, serves) {
    Ok(stand) -> stand.mark
    Error(Nil) -> None
  }
}

/// The stands that carry a mark and the stands that do not.
pub fn by_mark(stands stands: List(Stand)) -> #(List(Stand), List(Stand)) {
  list.partition(stands, fn(stand) { stand.mark != None })
}

/// The Creature2 rows in id order.
fn in_id_order(creatures creatures: Dict(Int, Creature2)) -> List(Creature2) {
  dict.values(creatures)
  |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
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
    parent_names: list.drop(chain_of(zone_id), 1) |> list.map(name_of),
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
  let givers =
    creature_quest.creatures_by_quest(
      creatures: in_id_order(creatures:),
      listed: creature_quest.distinct_given_quest_ids,
      held: fn(creature) { creature.id },
    )
  dict.to_list(zone_ids)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.filter_map(fn(entry) {
    let #(id, zone_id) = entry
    use givers <- result.map(dict.get(givers, id))
    quest_in(id:, zone_id:, zone_names:, chain_of:, creatures: givers)
  })
}

/// The needs of every Quest2 row of the tables, in quest id order: its receivers, when a
/// creature receives it, then each kill, talk and use objective that names a creature.
pub fn needs_of(
  tables tables: store.Tables,
  creatures creatures: Dict(Int, Creature2),
  zone_names zone_names: Dict(Int, String),
) -> List(Need) {
  let receivers =
    creature_quest.creatures_by_quest(
      creatures: in_id_order(creatures:),
      listed: creature_quest.distinct_received_quest_ids,
      held: fn(creature) { creature.id },
    )
  quest2.all(tables)
  |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
  |> list.flat_map(fn(quest) {
    let need = fn(role, creatures) {
      Need(
        role:,
        quest: quest_in(
          id: quest.id,
          zone_id: quest.world_zone_id,
          zone_names:,
          chain_of: top_zone.chain(tables:, world_zone_id: _),
          creatures:,
        ),
      )
    }
    let receiver = case dict.get(receivers, quest.id) {
      Ok(creatures) -> [need(Receiver, creatures)]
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
        need(role, creatures)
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
      LeftOut(..) | Stands(..) | AtItsCircle(..) -> Error(Nil)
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
    at_its_circle: Int,
    no_zone_name: Int,
    no_page_on_the_map: Int,
    two_giver_creatures: Int,
    two_positions: Int,
    map_not_tied: Int,
    no_ground_read: Int,
    not_started: Int,
    call_only: Int,
  )
}

/// The counts of these outcomes.
pub fn counts(outcomes outcomes: List(Outcome)) -> Counts {
  list.fold(outcomes, Counts(0, 0, 0, 0, 0, 0, 0, 0, 0, 0), fn(counts, outcome) {
    case outcome {
      Stands(..) -> Counts(..counts, standing: counts.standing + 1)
      AtItsCircle(..) ->
        Counts(..counts, at_its_circle: counts.at_its_circle + 1)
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
      LeftOut(why: NotStarted(..), ..) ->
        Counts(..counts, not_started: counts.not_started + 1)
      LeftOut(why: CallOnly(..), ..) ->
        Counts(..counts, call_only: counts.call_only + 1)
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
  let namesakes = stored_by_name(inputs:)
  list.filter(plan.stands, fn(stand) {
    let creature_id = stand.row.creature_id
    dict.get(namesakes, name_of(inputs:, creature_id:))
    |> result.unwrap([])
    |> list.any(fn(row) {
      row.creature_id != creature_id
      && row.world_id == stand.row.world_id
      && distance_squared(x: stand.row.x, z: stand.row.z, of: row)
      <=. near *. near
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
