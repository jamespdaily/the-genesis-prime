//// The creatures an objective needs that no stored spawn of the marker's world
//// holds: one row per creature at each of the objective's markers, placed once
//// at the start beside the stored rows and started as a stored row is
//// (`spawn.select`), so the player sees it, kills or clicks it and the
//// objective counts.
////
////   client's tables + stored rows
////     -> `place` -> rows (kill), click_rows (click), skipped, click_skipped, unread_links
////
//// - Kill objectives: QuestObjective types 2, 8 and 16, and the kill table's type 5 rows.
//// - A kill table row's pane creature that is no NonPlayer and that a stored spawn stands, as
////   an object too, is not stood again (`stored_objects`).
//// - Type 2's data is a Creature2 id; types 8 and 16's a TargetGroup (`target_group`).
//// - An objective's markers are its worldLocationsIdIndicator00 to 03, WorldLocation2 circles.
//// - A circle: `WorldLocation2.position0` to 2, `radius`, facing0 to 3 as `start_place` reads.
//// - The client draws a unit at the height sent (`terrain_height.server_view`).
//// - The client lifts onto the ground a unit at most 2 below it (`unit.ground_lift`).
//// - A ring slot's height: `terrain.height_at` there when it can be, else the marker's own.
//// - Place in the circle is the server's choice: the count dealt to the markers one at a time.
//// - One at the centre; else a ring at half the marker's radius, facing the centre, widened
////   so that the units of one creature stand a metre apart, a marked guess (`ring_radius`:
////   k = the most units of one creature there). Its units are dealt into one lane of
////   k steps (`ring_points`); other creatures may stand as near as they fall.
//// - A shared marker stands one set: each creature as many as the largest count asked of it.
//// - One quest's kill and click objectives that name one creature at one marker stand it
////   once, for the larger count: a click want a kill stand of its quest serves is dropped.
//// - A creature stands with what `spawn.creature_row` gives its Creature2 row.
//// - A placed id: `spawn_id.first_placed_id` + rank of (kind, marker, creature, nth) (`rank_space`).
//// - The load refuses a stored row whose id is at or above `spawn_id.first_placed_id` (`refusals`).
//// - A pair that is not placed is reported once at the start (`Skipped`).
//// - Kill types 15 and 46 name no creature to place.
//// - A dungeon's stored creatures decide who counts for its event's goals: a kill objective
////   stands none that counts for a goal a stored creature counts for (`goal_doubles`). So the
////   Veteran Selene, level 50, does not stand beside the Normal one.
//// - Click objectives: QuestObjective types 5 and 32, whose creature `objective_link.links` ties.
//// - The click table's rows place the pane's clickable creatures (`activate.offers_click`).
//// - A stored row serves its creature's nearest marker in its world (tie: lower marker id).
//// - An unserved marker gets the creature at its centre, as its CreationTypeEnum's unit type.
//// - Click skips and unread links are reported (`click_skipped`, `unread_links`).
//// - Collect objectives: QuestObjective type 4 whose item has an Item2 row, and whose creature
////   `objective_link.links` ties: its creature stands at each of its markers as a click target
////   does, in rank blocks after every other kind's (`rank_space`), on the ring after theirs.
//// - A placed creature respawns at its place as a stored row's does.
//// - A placed click target stays after it is used.
//// - Talk, use and choice stands, in the training world (`start_place.training_world`): the
////   creature of a QuestObjective type 3 or 12 (its data; records QuestObjective.type.3.marker
////   and QuestObjective.type.12.marker) and the terminal of a type 23
////   choice objective (`departures.choice_terminal`) each stand once at the marker's centre
////   unless a stored row of it that the selection starts, of any unit type, is in the world
////   (`stored_creatures`: a terminal is stored as a static object).
//// - Beyond stands, at every other circle of those objectives, in every world with a
////   WorldLocation2 row (`beyond_stands`; the client reads a circle as a marker only, records
////   QuestObjective.worldLocationsIdIndicator and QuestObjective.type.23.marker): a type 3 or 12 objective's creature stands at its
////   circle's centre, or on the ring when several units stand there; a type 23 objective that
////   is no terminal's choice stands the creatures of its group (`target_group.listed_creatures`),
////   the circle in the order of its markers taking the creature at its index modulo the
////   group's size. A creature stored in the circle's world, or already standing at that
////   marker or within its radius, adds none. Their rank block follows the receivers'.
//// - Checklist units (types 14, 18, and 10 with a group), for a quest's objective with a circle
////   and no stored row of a creature of its group in any world (`checklist_stands`): `count`
////   units, dealt to its circles one at a time, each in its circle's world, and to the
////   creatures of its group in turn. The client counts one bit for each unit's checklist index
////   (`0x140550c50`, `0x140611680`), so a count of N needs N units; the load gives the indexes
////   (`checklist_index`). It reads the circle for display only (record
////   QuestObjective.worldLocationsIdIndicator), so the places are the server's marked guess:
////   the marker's ring, whose radius is at most 50 m (`widest_checklist_ring`). Their rank
////   block follows the beyond stands'.
//// - The circles of a place-counted checklist objective (`place_count`) are its
////   QuestDirection's places, not its indicator circles: the server counts only a unit
////   standing in a place the player reached (record QuestObjective.21294.places). It stands a
////   unit at each place, past its count when it names more places than that.
//// - A checklist with some stored units and fewer than its count stands the ones it misses at
////   the places of its QuestDirection that no stored unit is in or nearest to, else on its
////   circles' rings (`missing_circle_ids`); their rank block follows the checklist units'.
//// - Receiver stands, in every world that holds a stored spawn but the Skyplot
////   (`served_worlds`): the creature that receives a
////   quest (Creature2 `questIdReceive`) stands once at the centre of the quest's Quest2
////   `WorldLocation2IdReceiver` circle, unless a stored row of any creature that receives the
////   quest, of any unit type, is in the circle's world. Its rank block follows the collects'.
//// - A receiver whose visibility prerequisite fails knowing only that the quest is achieved
////   counts as none, stored or not (`hidden_receivers`); one that takes its place beyond the
////   training world moves no other stand (`beside_none`). A quest whose every receiver hides
////   is reported.
//// - A creature stands once for the circles of one world that lie within one circle's radius
////   of each other, at the smaller circle's centre, the lowest marker id on a tie
////   (`without_near_copies`).
//// - Of the creatures that receive one quest the one that receives the fewest quests stands,
////   the lowest id on a tie: the client has no rule for which stands, so this is the server's
////   marked guess (the Exile twin, Quest2 10520's row 51693, stands only 74812, which receives
////   1 quest where 73491 receives 3). The Exile's stored rows win, so its side is unchanged.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/kind/creation_type
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/kind/target_group_kind
import genesis_prime/data/message/float32
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{
  Creature2Id, PrerequisiteId, QuestObjectiveId, TargetGroupId, WorldLocation2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/target_group as target_group_row
import genesis_prime/data/table/world_location2.{type WorldLocation2}
import genesis_prime/data/world/combatant
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place, Facing}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind.{type Kinds}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_unit_type.{
  Destructible, Harvest, NonPlayer, Turret,
}
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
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
import gleam_community/maths

/// The rows placed, in the order of the objectives that need them, and the pairs
/// that were not.
pub type Placed {
  Placed(
    rows: List(Row),
    skipped: List(Skipped),
    click_rows: List(Row),
    click_skipped: List(Skipped),
    unread_links: List(UnreadLink),
    stand_rows: List(Row),
    stand_skipped: List(Skipped),
    checklist_rows: List(Row),
    checklist_skipped: List(Skipped),
  )
}

/// Every row placed, whatever its kind: the kill rows, then the click rows, then the stands,
/// then the checklist units.
pub fn rows_of(placed: Placed) -> List(Row) {
  list.flatten([
    placed.rows,
    placed.click_rows,
    placed.stand_rows,
    placed.checklist_rows,
  ])
}

/// What the placement does for a collect objective (QuestObjective type 4) a creature row links
/// to, whose item has an Item2 row: the first group that fits, in this order.
pub type CollectGroup {
  /// A creature of it stands at one of its markers, placed.
  CollectPlaced
  /// A stored row of its creature serves one of its markers.
  CollectServed
  /// It has markers and none is placed or served: each is listed, not placed (in practice a
  /// marker in a world with no stored spawn, `NoSpawnsInWorld`).
  CollectInEmptyWorld
  /// It has no marker, and a stored row of its creature stands somewhere.
  CollectStoredWithoutMarker
  /// It has no marker and no stored row of its creature: nothing stands for it.
  CollectNoHolder
}

/// The group of each collect objective a creature row links, with its QuestObjective id, in id
/// order, given the stored rows. It asks the stands the placement makes (`collect_stands`), so
/// it cannot disagree with `place`.
pub fn collect_outcomes(
  tables tables: table_store.Tables,
  stored stored: List(Row),
) -> List(#(Int, CollectGroup)) {
  let worlds = served_worlds(stored:)
  let #(linked, _) = linked_objectives(tables:, reading: Collecting)
  let wanted = collect_stands(tables:, worlds:, stored:)
  let standing =
    list.flat_map(wanted.stands, fn(stand) { stand.wants })
    |> list.map(fn(want) { #(want.creature.id, want.marker_id) })
    |> set.from_list
  let held = stored_creatures(stored:) |> set.map(fn(pair) { pair.1 })
  list.group(linked, fn(pair) { { pair.1 }.id })
  |> dict.to_list
  |> list.map(fn(entry) {
    let #(objective_id, pairs) = entry
    let keys =
      marked_pairs(linked: pairs)
      |> list.map(fn(pair) { #(pair.1.id, pair.2) })
    let group = case keys {
      [] -> unmarked_group(pairs:, held:)
      _ -> marked_group(keys:, standing:, served: wanted.served)
    }
    #(objective_id, group)
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The group of a collect objective none of whose links has a marker row: a creature of its
/// links has a stored row (`held`, the creatures of the stored rows) or none.
fn unmarked_group(
  pairs pairs: List(#(Creature2, QuestObjective)),
  held held: Set(Int),
) -> CollectGroup {
  use <- bool.guard(
    when: list.any(pairs, fn(pair) { set.contains(held, { pair.0 }.id) }),
    return: CollectStoredWithoutMarker,
  )
  CollectNoHolder
}

/// The group of a collect objective with markers, by its (creature, marker) keys: one
/// the placement stands, or a stored row serves, or neither, as the worlds hold no stored row.
fn marked_group(
  keys keys: List(#(Int, Int)),
  standing standing: Set(#(Int, Int)),
  served served: Set(#(Int, Int)),
) -> CollectGroup {
  use <- bool.guard(
    when: list.any(keys, fn(key) { set.contains(standing, key) }),
    return: CollectPlaced,
  )
  use <- bool.guard(
    when: list.any(keys, fn(key) { set.contains(served, key) }),
    return: CollectServed,
  )
  CollectInEmptyWorld
}

/// What the placement does for the receiver of a quest that a creature receives
/// (Creature2 `questIdReceive00` to 24): the first group that fits, in this order.
pub type ReceiverGroup {
  /// The quest names no receiver circle (`WorldLocation2IdReceiver` is 0).
  ReceiverWithoutCircle
  /// The quest names a circle that has no WorldLocation2 row.
  ReceiverCircleWithoutRow
  /// A stored row of a creature that receives the quest, one the player sees at the turn-in
  /// or, when every receiver hides then, any, is in the circle's world.
  ReceiverServed
  /// The circle's world holds no stored spawn: listed, not placed (`NoSpawnsInWorld`).
  ReceiverInEmptyWorld
  /// The creature chosen to receive it is of a unit type the server does not start.
  ReceiverNotStarted
  /// A creature stands at the circle, or at another circle of the same creature in the world
  /// that lies within one circle's radius of this one (`without_near_copies`): placed.
  ReceiverPlaced
}

/// The outcome for one quest's receiver, with the two things the coverage lists beside it.
pub type ReceiverOutcome {
  ReceiverOutcome(
    quest_id: Int,
    group: ReceiverGroup,
    /// Whether the quest also names an alternate receiver circle, which gets no stand.
    has_alternate_circle: Bool,
    /// Whether several creatures that show at the turn-in receive the quest
    /// (`shown_receivers`), so the one that stands is the server's guess (`receiving_fewest`).
    guessed: Bool,
  )
}

/// The outcome of each quest a creature receives, in quest id order, given the stored rows.
/// It asks the pairs and stands the placement makes (`receiver_pairs`, `pair_stands`), so it
/// cannot disagree with `place`. The two flags are for the quests the placement chooses a
/// creature for, a stand or not: those with a circle and no stored receiver in its world.
pub fn receiver_outcomes(
  tables tables: table_store.Tables,
  stored stored: List(Row),
) -> List(ReceiverOutcome) {
  let worlds = served_worlds(stored:)
  let held = stored_creatures(stored:)
  let receivers = receivers_by_quest(tables:)
  let receiving = quests_with_receivers(tables:, receivers:)
  let hides = hides_in(hidden: hidden_receivers(tables:, receiving:))
  let pairs =
    receiver_pairs(receiving:, stored: held, hides:, circle_in: fn(_) { True })
  let chosen = list.map(pairs, fn(pair) { pair.source_id }) |> set.from_list
  let skips =
    pair_stands(tables:, worlds:, stored: held, pairs:).1
    |> list.map(fn(skipped) { #(skipped.objective_id, skipped.why) })
    |> dict.from_list
  quest2.all(tables)
  |> list.filter(fn(quest) { dict.has_key(receivers, quest.id) })
  |> list.map(fn(quest) {
    let group = case
      quest.world_location2_id_receiver,
      world_location2.get(
        tables:,
        id: WorldLocation2Id(quest.world_location2_id_receiver),
      )
    {
      0, _ -> ReceiverWithoutCircle
      _, Error(Nil) -> ReceiverCircleWithoutRow
      _, Ok(_) ->
        case set.contains(chosen, quest.id), dict.get(skips, quest.id) {
          False, _ -> ReceiverServed
          True, Ok(NotStarted(..)) -> ReceiverNotStarted
          // The other skip a pair has is its marker's: the circle's world holds no stored spawn.
          True, Ok(_) -> ReceiverInEmptyWorld
          True, Error(Nil) -> ReceiverPlaced
        }
    }
    let choosing = set.contains(chosen, quest.id)
    ReceiverOutcome(
      quest_id: quest.id,
      group:,
      has_alternate_circle: choosing
        && list.any(
        [
          quest.world_location2_id_alt_receiver00,
          quest.world_location2_id_alt_receiver01,
          quest.world_location2_id_alt_receiver02,
        ],
        fn(circle_id) { circle_id != 0 },
      ),
      guessed: choosing
        && list.length(shown_receivers(
        quest_id: quest.id,
        candidates: result.unwrap(dict.get(receivers, quest.id), []),
        hides:,
      ))
        > 1,
    )
  })
  |> list.sort(fn(a, b) { int.compare(a.quest_id, b.quest_id) })
}

/// What the placement does for a quest objective whose step a creature stands for: the first
/// group that fits, in this order.
pub type StepGroup {
  /// A checklist objective counts more units than a mask has bits (`quest_row.mask_bits`).
  StepCountOverIndexes
  /// A checklist objective's TargetGroup is no list of creatures, or the client's test group.
  StepGroupNotRead
  /// The objective names no circle.
  StepWithoutCircle
  /// The objective's creature has no Creature2 row.
  StepNoCreatureRow
  /// The objective's TargetGroup has no row or lists no creature.
  StepNamesNoCreature
  /// A circle of the objective has no WorldLocation2 row.
  StepCircleWithoutRow
  /// A circle's world holds no stored spawn: listed, not placed.
  StepInEmptyWorld
  /// The creature's unit type is one the server does not start.
  StepNotStarted
  /// A stored row of its creature is in every circle's world, or, for a checklist objective,
  /// one of a creature of its group is in any world: no stand is made.
  StepServed
  /// A creature stands at its circle, or another circle of the creature that lies within one
  /// circle's radius of it; for a checklist, a unit stands at one of its places.
  StepPlaced
  /// A choice no terminal names whose circles are all in the training world, or a checklist
  /// objective of no quest that no group above fits: the placement stands nothing for it.
  StepNoRule
}

/// The outcome for one talk, use, choice or checklist objective.
pub type StepOutcome {
  StepOutcome(objective_id: Int, group: StepGroup, checklist: Bool)
}

/// The outcome of each talk, use, choice and checklist objective, in objective id order, given
/// the stored rows. It asks the pairs and stands the placement makes (`objective_pairs`,
/// `beyond_pairs`, `pair_stands`, `checklist_plan`), and can differ from `place` only for a
/// checklist objective no quest holds: `place` stands nothing for it and reports nothing,
/// while its group here is served, or the reason of what was left out, and `StepNoRule`
/// where it would stand units. A checklist objective's group is `checklist_outcome`'s; any
/// other's is the first that fits of no circle, a skip the objective has, a stored row of its
/// creature in every circle's world, a pair, and else no rule.
pub fn step_outcomes(
  tables tables: table_store.Tables,
  stored stored: List(Row),
) -> List(StepOutcome) {
  let worlds = served_worlds(stored:)
  let held = stored_creatures(stored:)
  let quests = quests_of_objectives(tables:)
  let units = units_by_creature(stored:)
  let any_world = beyond_worlds(tables:)
  let #(training, training_no_rows) = objective_pairs(tables:)
  let #(beyond, beyond_no_rows) = beyond_pairs(tables:)
  let skips =
    list.flatten([
      training_no_rows,
      beyond_no_rows,
      pair_stands(tables:, worlds:, stored: held, pairs: training).1,
      pair_stands(tables:, worlds: any_world, stored: held, pairs: beyond).1,
    ])
    |> list.group(fn(skipped) { skipped.objective_id })
  let pairs =
    list.group(list.append(training, beyond), fn(pair) { pair.source_id })
  let held_there = fn(pair: TalkPair) {
    case world_location2.get(tables:, id: WorldLocation2Id(pair.marker_id)) {
      Ok(circle) -> set.contains(held, #(circle.world_id, pair.creature.id))
      Error(Nil) -> False
    }
  }
  quest_objective.all(tables)
  |> list.filter_map(fn(objective) {
    let kind = objective_kind.of_row(objective)
    let own_pairs = result.unwrap(dict.get(pairs, objective.id), [])
    let objective_skips = result.unwrap(dict.get(skips, objective.id), [])
    let checklist = unit_checklist_group(kind:)
    let group = case checklist, stood_of(objective:) {
      Ok(found), _ ->
        Ok(checklist_outcome(
          plan: checklist_plan(
            tables:,
            worlds: any_world,
            units_of: units,
            objective:,
            group: found,
          ),
          objective:,
          in_quest: dict.has_key(quests, objective.id),
        ))
      Error(Nil), Error(Nil) -> Error(Nil)
      Error(Nil), Ok(_) ->
        Ok(pairs_outcome(
          objective:,
          skips: objective_skips,
          pairs: own_pairs,
          held_there:,
        ))
    }
    result.map(group, fn(group) {
      StepOutcome(
        objective_id: objective.id,
        group:,
        checklist: result.is_ok(checklist),
      )
    })
  })
  |> list.sort(fn(a, b) { int.compare(a.objective_id, b.objective_id) })
}

/// The group of a talk, use or choice objective: no circle, else the reason of its first skip,
/// else no rule when it has no pair, served when a stored row of its creature is in the circle's
/// world of every pair (`held_there`), and else placed.
fn pairs_outcome(
  objective objective: QuestObjective,
  skips skips: List(Skipped),
  pairs pairs: List(TalkPair),
  held_there held_there: fn(TalkPair) -> Bool,
) -> StepGroup {
  case quest_row.marker_ids(objective:), skips, pairs {
    [], _, _ -> StepWithoutCircle
    _, [first, ..], _ -> step_group_of(why: first.why)
    _, [], [] -> StepNoRule
    _, [], _ ->
      case list.all(pairs, held_there) {
        True -> StepServed
        False -> StepPlaced
      }
  }
}

/// The group of a checklist objective by what `checklist_plan` makes of it: served, placed
/// when a quest holds it, else the reason of the first thing it left out, else no circle.
fn checklist_outcome(
  plan plan: Result(Checklist, Nil),
  objective objective: QuestObjective,
  in_quest in_quest: Bool,
) -> StepGroup {
  case plan {
    Error(Nil) -> StepServed
    Ok(Checklist(whole:, missing:, left_out:)) ->
      case
        list.append(whole, missing),
        left_out,
        quest_row.marker_ids(objective:)
      {
        [_, ..], _, _ if in_quest -> StepPlaced
        [], [why, ..], _ -> step_group_of(why:)
        _, _, [] -> StepWithoutCircle
        _, _, _ -> StepNoRule
      }
  }
}

/// The group of an objective whose pair was left out for this reason.
fn step_group_of(why why: Why) -> StepGroup {
  case why {
    NoCreatureRow(..) -> StepNoCreatureRow
    NamesNoCreature(..) -> StepNamesNoCreature
    NoMarkerRow(..) -> StepCircleWithoutRow
    NoSpawnsInWorld(..) -> StepInEmptyWorld
    NotStarted(..) -> StepNotStarted
    CountOverIndexes(..) -> StepCountOverIndexes
    GroupNotCreatureList(..) | TestGroup(..) -> StepGroupNotRead
    TurretHasNoKind(..) ->
      panic as "a talk, use or choice pair is never left out as a turret"
    GoalCreatureStored(..) ->
      panic as "a talk, use or choice pair is never left out for a dungeon's goal"
    EveryReceiverHides(..) ->
      panic as "a talk, use or choice pair is never left out for a quest's receivers"
  }
}

/// The world and the centre (x, z) of the circle of each receiver stand and each talk, use or
/// choice stand the placement makes outside the training world, and of each checklist stand
/// (`receiver_stands`, `beyond_stands`, `checklist_stands`), given the stored rows. The load
/// reads the ground square of each, where its file exists, and the stands of a world no stored
/// row is in are among them.
pub fn stand_circles(
  tables tables: table_store.Tables,
  stored stored: List(Row),
) -> List(#(Int, Float, Float)) {
  let worlds = served_worlds(stored:)
  let held = stored_creatures(stored:)
  let receiving =
    quests_with_receivers(tables:, receivers: receivers_by_quest(tables:))
  let hides = hides_in(hidden: hidden_receivers(tables:, receiving:))
  let receivers =
    receiver_stands(tables:, receiving:, worlds:, stored: held, hides:)
  let beyond =
    beyond_stands(
      tables:,
      worlds: beyond_worlds(tables:),
      stored: held,
      after: standing_at(stands: receivers.held),
    ).0
  let checklists = checklist_stands(tables:, stored:)
  list.flatten([
    list.map(receivers.held, fn(stand) { stand.marker }),
    list.map(
      beside_none(
        added: receivers.added,
        standing: list.append(receivers.held, beyond),
      ),
      fn(stand) { stand.marker },
    ),
    list.map(beyond, fn(stand) { stand.marker }),
    list.map(list.append(checklists.whole, checklists.missing), fn(stand) {
      stand.marker
    }),
  ])
  |> list.map(fn(marker) {
    #(
      marker.row.world_id,
      start_place.x(marker.place),
      start_place.z(marker.place),
    )
  })
}

/// A click link of a creature that names no objective the tables hold, and why.
pub type UnreadLink {
  UnreadLink(creature_id: Int, quest_id: Int, index: Int, why: LinkWhy)
}

/// Why a creature's link names no objective.
pub type LinkWhy {
  /// The client has no Quest2 row for the quest.
  NoQuestRow
  /// The quest has no objective at the index: past its last, or below 0.
  NoObjectiveAtIndex
  /// A slot of the quest names a QuestObjective row the client's table lacks.
  NoObjectiveRow(objective_id: Int)
}

/// An objective's creature or marker that was left out, and why.
pub type Skipped {
  Skipped(objective_id: Int, why: Why)
}

/// Why a creature or a marker was left out.
pub type Why {
  /// The creature has no Creature2 row.
  NoCreatureRow(creature_id: Int)
  /// The objective's TargetGroup has no row or lists no creature.
  NamesNoCreature(group_id: Int)
  /// The marker has no WorldLocation2 row.
  NoMarkerRow(marker_id: Int)
  /// The marker is in a world the server holds no stored spawn for, or in the Skyplot
  /// (`served_worlds`).
  NoSpawnsInWorld(marker_id: Int, world_id: Int)
  /// The creature's row makes it a turret (Creature2.creationTypeEnum 13) and the
  /// server has no creature_kind row for it, so it would stand as a static object.
  TurretHasNoKind(creature_id: Int)
  /// The unit type the creature's CreationTypeEnum pairs with is one the server does
  /// not start (`spawn.select`).
  NotStarted(creature_id: Int, unit_type: Int)
  /// The creature counts for a goal of the dungeon's event that a stored creature of its
  /// world, `stored_id`, counts for already (`goal_doubles`).
  GoalCreatureStored(creature_id: Int, stored_id: Int, world_id: Int)
  /// A checklist objective counts more units than a mask has bits.
  CountOverIndexes(count: Int)
  /// A checklist objective's TargetGroup is no list of creatures.
  GroupNotCreatureList(group_id: Int)
  /// A checklist objective's TargetGroup is the client's test group.
  TestGroup(group_id: Int)
  /// Every creature that receives a quest is hidden once the quest is achieved, so the player
  /// sees none to hand it in to. The pair's `objective_id` is the Quest2 id.
  EveryReceiverHides(creature_ids: List(Int))
}

/// A marker of an objective: its row and the place its centre is.
type Marker {
  Marker(row: WorldLocation2, place: Place)
}

/// What one objective asks for, as far as the tables let it: the creatures with
/// a Creature2 row, the markers with a row in a world with a stored spawn, and its
/// count.
type Job {
  Job(
    objective_id: Int,
    creatures: List(Creature2),
    markers: List(Marker),
    count: Int,
  )
}

/// The rows to stand for the kill objectives, given the rows the stored spawn
/// table holds: only a marker in a world one of them is in gets creatures, and a
/// creature a stored spawn of that world already stands as a creature (`held_by`)
/// is left to it, as is one that counts for a dungeon goal a stored creature counts for
/// (`goal_doubles`). A creature stands with its chosen faction when it has one
/// (`factions`), and as the unit type its Creature2 row gives it; a turret creature
/// with no kind of its own is left out (`TurretHasNoKind`), since no server fight
/// would run it.
/// `kills` is the kill table's objectives (genesis_prime/character/quest/kill_objective), whose reward
/// pane names the creatures to place as a type 8 or 16 objective's data does, and `clicks`
/// the click table's (genesis_prime/character/quest/click_objective), whose pane's clickable creatures
/// stand at the marker as a linked creature does. Both sets hold type 5 objectives only: a
/// placed spawn's id is the rank of its kind, marker and creature, and the ranks are worked
/// out for the type 5 objectives, so another type's objective in either set crashes the
/// placement.
/// Pure: the tables, the chosen factions, the kinds, the two tables and the stored rows are
/// all it reads.
pub fn place(
  tables tables: table_store.Tables,
  stored stored: List(Row),
  factions factions: Factions,
  kinds kinds: Kinds,
  kills kills: Set(Int),
  clicks clicks: Set(Int),
  grounds grounds: Dict(Int, Ground),
) -> Placed {
  let worlds = served_worlds(stored:)
  let planned = planned_jobs(tables:, kills:, worlds:, kinds: Some(kinds))
  let jobs =
    planned
    |> list.filter_map(fn(pair) { option.to_result(pair.0, Nil) })
  let held = held_by(stored:, kinds:)
  let doubles = goal_doubles(tables:, held:)
  let skipped =
    list.flat_map(planned, fn(pair) { pair.1 })
    |> list.append(
      list.flat_map(jobs, doubles_left_out(job: _, held:, doubles:)),
    )
    |> list.unique
  let served = set.union(held, set.from_list(dict.keys(doubles)))
  let looks = spawn.looks(tables:)
  let held_anywhere = stored_creatures(stored:)
  let job_stands =
    list.map(jobs, fn(job) {
      let held = case set.contains(kills, job.objective_id) {
        True -> set.union(served, stored_objects(job:, stored: held_anywhere))
        False -> served
      }
      #(job, stands_of(job:, held:))
    })
  let stands =
    job_stands
    |> list.flat_map(fn(pair) { pair.1 })
    |> combined
  let quests = quests_of_objectives(tables:)
  let kill_units = kill_units(quests:, job_stands:)
  let #(click_stands, click_skipped, unread_links) =
    click_stands(tables:, clicks:, worlds:, stored:, quests:, kill_units:)
  let receiving =
    quests_with_receivers(tables:, receivers: receivers_by_quest(tables:))
  let hidden = hidden_receivers(tables:, receiving:)
  let hides = hides_in(hidden:)
  let #(talk_stands, talk_skipped) =
    talk_stands(tables:, receiving:, worlds:, stored: held_anywhere, hides:)
  let receivers =
    receiver_stands(tables:, receiving:, worlds:, stored: held_anywhere, hides:)
  let collect = collect_stands(tables:, worlds:, stored:)
  let #(beyond_stands, beyond_skipped) =
    beyond_stands(
      tables:,
      worlds: beyond_worlds(tables:),
      stored: held_anywhere,
      after: list.flatten([
        standing_at(stands: click_stands),
        standing_at(stands: collect.stands),
        standing_at(stands: receivers.held),
        units_at(stands:),
      ]),
    )
  let added_receivers =
    beside_none(
      added: receivers.added,
      standing: list.append(receivers.held, beyond_stands),
    )
  let checklists = checklist_stands(tables:, stored:)
  let rings =
    ring_occupants(
      occupants: list.flatten([
        units_at(stands:),
        standing_at(stands: click_stands),
        standing_at(stands: talk_stands),
        standing_at(stands: collect.stands),
        standing_at(stands: receivers.held),
        standing_at(stands: beyond_stands),
        units_at(stands: checklists.whole),
      ]),
      checklist: markers_of(stands: checklists.whole),
    )
  // What takes a hidden receiver's place or a short checklist's is laid out apart, so that no
  // unit above moves.
  let added_rings =
    ring_occupants(
      occupants: list.append(
        standing_at(stands: added_receivers),
        units_at(stands: checklists.missing),
      ),
      checklist: markers_of(stands: checklists.missing),
    )
    |> outside(rings:)
  let ranks = rank_space(tables:, receiving:)
  let rows =
    crowd_rows(
      stands:,
      blocks: ranks.kills,
      taken: dict.new(),
      looks:,
      factions:,
      rings:,
      grounds:,
      as_type: fn(row, _) { row },
    )
  let kill_slots =
    slot_counts(
      stands: list.map(stands, fn(stand) {
        #(stand.marker, list.length(stand.creatures))
      }),
    )
  let rows_for = fn(of: List(ClickStand), blocks, taken) {
    want_rows(stands: of, blocks:, taken:, looks:, factions:, rings:, grounds:)
  }
  let click_rows = rows_for(click_stands, ranks.clicks, kill_slots)
  let after_clicks = slots_taken(taken: kill_slots, stands: click_stands)
  let stand_rows = rows_for(talk_stands, ranks.stands, after_clicks)
  let after_talks = slots_taken(taken: after_clicks, stands: talk_stands)
  let collect_rows = rows_for(collect.stands, ranks.collects, after_talks)
  let after_collects = slots_taken(taken: after_talks, stands: collect.stands)
  let receiver_rows = rows_for(receivers.held, ranks.receivers, after_collects)
  let after_receivers =
    slots_taken(taken: after_collects, stands: receivers.held)
  let beyond_rows = rows_for(beyond_stands, ranks.beyond, after_receivers)
  let added_receiver_rows =
    want_rows(
      stands: added_receivers,
      blocks: ranks.receivers,
      taken: dict.new(),
      looks:,
      factions:,
      rings: added_rings,
      grounds:,
    )
  let checklist_crowd = fn(stands, blocks, taken, rings) {
    crowd_rows(
      stands:,
      blocks:,
      taken:,
      looks:,
      factions:,
      rings:,
      grounds:,
      as_type: fn(row, creature) {
        spawn.Row(..row, entity_type: spawn.paired_unit_type(creature:))
      },
    )
  }
  let checklist_rows =
    list.append(
      checklist_crowd(
        checklists.whole,
        ranks.checklists,
        slots_taken(taken: after_receivers, stands: beyond_stands),
        rings,
      ),
      checklist_crowd(
        checklists.missing,
        ranks.missing,
        slots_taken(taken: dict.new(), stands: added_receivers),
        added_rings,
      ),
    )
  Placed(
    rows:,
    skipped:,
    click_rows: list.append(click_rows, collect_rows),
    click_skipped: list.unique(list.append(click_skipped, collect.skipped)),
    unread_links:,
    stand_rows: list.flatten([
      stand_rows,
      receiver_rows,
      added_receiver_rows,
      beyond_rows,
    ]),
    stand_skipped: list.flatten([
      talk_skipped,
      receivers.skipped,
      beyond_skipped,
      hidden_receiver_skips(receiving:, hidden:),
    ]),
    checklist_rows:,
    checklist_skipped: checklists.skipped,
  )
}

/// The (quest, marker, creature) triples the kill stands of these jobs place: each creature
/// of a stand, for each quest the job's objective is one of (`quests`).
fn kill_units(
  quests quests: Dict(Int, List(Int)),
  job_stands job_stands: List(#(Job, List(Stand))),
) -> Set(#(Int, Int, Int)) {
  list.flat_map(job_stands, fn(pair) {
    let #(job, stands) = pair
    let quest_ids = result.unwrap(dict.get(quests, job.objective_id), [])
    list.flat_map(stands, fn(stand) {
      list.flat_map(stand.creatures, fn(creature) {
        list.map(quest_ids, fn(quest_id) {
          #(quest_id, stand.marker.row.id, creature.id)
        })
      })
    })
  })
  |> set.from_list
}

/// The quests each objective is one of, by the objective's id.
fn quests_of_objectives(
  tables tables: table_store.Tables,
) -> Dict(Int, List(Int)) {
  list.fold(quest2.all(tables), dict.new(), fn(by_objective, quest) {
    list.fold(
      quest_row.objective_ids(quest:),
      by_objective,
      fn(by_objective, objective_id) {
        dict.upsert(by_objective, objective_id, fn(held) {
          [quest.id, ..option.unwrap(held, [])]
        })
      },
    )
  })
}

/// Whether the kill stands already place the want's creature at its marker for a quest
/// its objective is one of: that quest's objectives name the creature at the marker once,
/// and the kill stand's units serve them all.
fn served_by_kill(
  want want: Want,
  quests quests: Dict(Int, List(Int)),
  kill_units kill_units: Set(#(Int, Int, Int)),
) -> Bool {
  result.unwrap(dict.get(quests, want.objective_id), [])
  |> list.any(fn(quest_id) {
    set.contains(kill_units, #(quest_id, want.marker_id, want.creature.id))
  })
}

/// The least distance between two units of one creature, a server's marked guess: 260 of the
/// 15,671 stored retail rows (1.7 percent) have a sibling of the same creature within 1 m,
/// and the 5th percentile of the gap is 1.7 m.
const least_gap = 1.0

/// The radius of a marker's ring when its most-held creature has `units` units on it: the
/// larger of half the marker's radius and the radius at which `units` units of that creature,
/// evenly dealt round the ring, stand at least `least_gap` apart (the chord of 2 pi / units of
/// that radius). Creatures of other kinds may stand as near as they fall, so only the most
/// units of one creature widens it.
pub fn ring_radius(
  marker_radius marker_radius: Float,
  units units: Int,
) -> Float {
  case units {
    n if n <= 1 -> marker_radius /. 2.0
    _ ->
      float.max(
        marker_radius /. 2.0,
        least_gap /. { 2.0 *. maths.sin(maths.pi() /. int.to_float(units)) },
      )
  }
}

/// One ring slot: the angle of its point on the ring and the ring's radius.
pub type RingSlot {
  RingSlot(angle: Float, reach: Float)
}

/// The slots of the ring of the creatures a marker stands, `occupants` their Creature2 ids in
/// slot order: one slot at the centre for one occupant, else the ring of `ring_radius` for the
/// most units `k` any creature has, cut into `k` * `w` equal steps, each slot a step of its
/// own. The steps are `w` lanes of `k`, a lane's steps `w` apart, and a creature's units
/// are dealt into one lane (`deal_lanes`), so two of its units are at least 1 / `k` of the
/// circle apart and stand `least_gap` apart on that radius. Units of different creatures
/// stand on different steps, and with one unit each they are 2 pi / (number of creatures)
/// apart in the order of the slots.
pub fn ring_points(
  marker_radius marker_radius: Float,
  occupants occupants: List(Int),
) -> List(RingSlot) {
  case occupants {
    [] -> []
    [_] -> [RingSlot(angle: 0.0, reach: 0.0)]
    _ -> {
      let by_size =
        list.index_map(occupants, fn(creature, slot) { #(creature, slot) })
        |> list.group(fn(entry) { entry.0 })
        |> dict.values
        |> list.map(fn(held) {
          list.map(held, fn(entry) { entry.1 }) |> list.sort(int.compare)
        })
        |> list.sort(fn(one, other) {
          int.compare(list.length(other), list.length(one))
          |> order.break_tie(int.compare(
            result.unwrap(list.first(one), 0),
            result.unwrap(list.first(other), 0),
          ))
        })
      let most =
        list.fold(by_size, 0, fn(most, slots) {
          int.max(most, list.length(slots))
        })
      let #(lanes, dealt) =
        lanes_for(sizes: by_size, most:, total: list.length(occupants))
      let reach = ring_radius(marker_radius:, units: most)
      list.flat_map(dealt, fn(entry) {
        let #(lane, before, slots) = entry
        list.index_map(slots, fn(slot, nth) {
          #(slot, lane + { before + nth } * lanes)
        })
      })
      |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
      |> list.map(fn(entry) {
        RingSlot(
          angle: 2.0
            *. maths.pi()
            *. int.to_float(entry.1)
            /. int.to_float(most * lanes),
          reach:,
        )
      })
    }
  }
}

/// The fewest lanes of `most` steps, from as many as the `total` units fill, that hold every
/// creature of `sizes` (the slots of its units, the most units first) each wholly in one
/// lane, with each creature's lane, the steps taken before it in that lane and its slots. A
/// lane for each creature always holds them, so the search ends there.
fn lanes_for(
  sizes sizes: List(List(Int)),
  most most: Int,
  total total: Int,
) -> #(Int, List(#(Int, Int, List(Int)))) {
  search_lanes(sizes:, most:, lanes: { total + most - 1 } / most)
}

fn search_lanes(
  sizes sizes: List(List(Int)),
  most most: Int,
  lanes lanes: Int,
) -> #(Int, List(#(Int, Int, List(Int)))) {
  case deal_lanes(sizes:, lanes:, most:) {
    Ok(dealt) -> #(lanes, dealt)
    Error(Nil) -> search_lanes(sizes:, most:, lanes: lanes + 1)
  }
}

/// Each creature of `sizes` in the first of `lanes` lanes of `most` steps with room for all
/// its units: the lane, the steps taken in it before the creature, and its slots; none when a
/// creature fits no lane.
fn deal_lanes(
  sizes sizes: List(List(Int)),
  lanes lanes: Int,
  most most: Int,
) -> Result(List(#(Int, Int, List(Int))), Nil) {
  list.try_fold(sizes, #(list.repeat(0, lanes), []), fn(state, slots) {
    let #(taken, dealt) = state
    let units = list.length(slots)
    use lane <- result.try(
      list.index_map(taken, fn(held, lane) { #(lane, held) })
      |> list.find(fn(lane) { lane.1 + units <= most }),
    )
    Ok(
      #(
        list.index_map(taken, fn(held, other) {
          case other == lane.0 {
            True -> held + units
            False -> held
          }
        }),
        [#(lane.0, lane.1, slots), ..dealt],
      ),
    )
  })
  |> result.map(fn(state) { state.1 })
}

/// The rows of these stands, each want a row of its creature at the slot after those `taken`
/// holds for its marker, as the unit type its CreationTypeEnum pairs with, with the id of its
/// block in `blocks`.
fn want_rows(
  stands stands: List(ClickStand),
  blocks blocks: Dict(#(Int, Int), Block),
  taken taken: Dict(Int, Int),
  looks looks: spawn.Looks,
  factions factions: Factions,
  rings rings: Dict(Int, Ring),
  grounds grounds: Dict(Int, Ground),
) -> List(Row) {
  list.flat_map(stands, fn(stand) {
    let places = free_places(marker: stand.marker, taken:, rings:, grounds:)
    list.map(list.zip(stand.wants, places), fn(entry) {
      let #(want, place) = entry
      spawn.Row(
        ..spawn.creature_row(
          looks:,
          factions:,
          id: placed_id(
            blocks:,
            marker: stand.marker,
            creature: want.creature,
            nth: 0,
          ),
          creature: want.creature,
          place:,
          level: None,
        ),
        entity_type: spawn.paired_unit_type(creature: want.creature),
      )
    })
  })
}

/// The slots each marker has taken once these stands are placed after the `taken` ones.
fn slots_taken(
  taken taken: Dict(Int, Int),
  stands stands: List(ClickStand),
) -> Dict(Int, Int) {
  list.fold(stands, taken, fn(taken, stand) {
    dict.upsert(taken, stand.marker.row.id, fn(held) {
      option.unwrap(held, 0) + list.length(stand.wants)
    })
  })
}

/// The Creature2 ids the kill, click, collect, talk and checklist objectives name, whether or
/// not a stored spawn or a marker lets the server place them: the creatures `planned_jobs`,
/// `click_pairs`, `pane_pairs`, the collect links, `objective_pairs`, `beyond_pairs`,
/// `receiver_pairs` and `checklist_stands` read,
/// which the attack guess judges when no stored spawn stands them. Ids with no Creature2 row
/// are in it too. A receiver pair names the receiver a quest would have with no stored row of
/// its own, in the worlds the `stored` rows are in: a receiver in a world with no stored spawn
/// never stands (`NoSpawnsInWorld`), so nothing reads its name or guesses its attack.
pub fn named_creatures(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  clicks clicks: Set(Int),
  stored stored: List(Row),
) -> Set(Int) {
  let worlds = served_worlds(stored:)
  let killed = combatant.kill_named(tables:, kills:)
  let clicked =
    list.append(click_pairs(tables:).0, pane_pairs(tables:, clicks:))
    |> list.map(fn(pair) { { pair.1 }.id })
  let collected =
    marked_pairs(linked: linked_objectives(tables:, reading: Collecting).0)
    |> list.map(fn(pair) { { pair.1 }.id })
  let receiving =
    quests_with_receivers(tables:, receivers: receivers_by_quest(tables:))
  let talked =
    list.flatten([
      objective_pairs(tables:).0,
      beyond_pairs(tables:).0,
      receiver_pairs(
        receiving:,
        stored: set.new(),
        hides: hides_in(hidden: hidden_receivers(tables:, receiving:)),
        circle_in: fn(world_id) { set.contains(worlds, world_id) },
      ),
    ])
    |> list.map(fn(pair) { pair.creature.id })
  let checklists = checklist_stands(tables:, stored:)
  let checklisted =
    list.append(checklists.whole, checklists.missing)
    |> list.flat_map(fn(stand) {
      list.map(stand.creatures, fn(creature) { creature.id })
    })
  set.union(
    killed,
    set.from_list(list.flatten([clicked, collected, talked, checklisted])),
  )
}

/// What each kill objective asks for, with what is wrong with it (`plan`).
fn planned_jobs(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  worlds worlds: Set(Int),
  kinds kinds: Option(Kinds),
) -> List(#(Option(Job), List(Skipped))) {
  target_group.kill_targets(tables:, kills:)
  |> list.map(fn(pair) {
    plan(tables:, worlds:, kinds:, objective: pair.0, named: pair.1)
  })
}

/// The stored rows whose id is one the server places from: each is refused, so that a
/// placed spawn's id never names a stored row too.
pub fn refusals(stored stored: List(Row)) -> List(Refusal) {
  list.filter_map(stored, fn(row) {
    case spawn_id.is_placed(row.id) {
      True ->
        Ok(refusal.Refusal(
          table: "spawn",
          row: refusal.RowId(number_of(row:)),
          rule: "its id is at or above "
            <> int.to_string(spawn_id.first_placed_id)
            <> ", where the spawns the server places begin",
        ))
      False -> Error(Nil)
    }
  })
}

/// Where the ranks of one (marker, creature) start and how many it holds.
type Block {
  Block(start: Int, size: Int)
}

/// The ranks of every (marker WorldLocation2 id, Creature2 id) a placement can ask for,
/// the kill rows', the click rows', the stands', the collect rows', the receivers', the
/// beyond stands' and the checklist units' apart. A kill row of a creature at a marker takes
/// the block's `start` plus its nth stand there; a click row stands once.
type RankSpace {
  RankSpace(
    kills: Dict(#(Int, Int), Block),
    clicks: Dict(#(Int, Int), Block),
    stands: Dict(#(Int, Int), Block),
    collects: Dict(#(Int, Int), Block),
    receivers: Dict(#(Int, Int), Block),
    beyond: Dict(#(Int, Int), Block),
    checklists: Dict(#(Int, Int), Block),
    missing: Dict(#(Int, Int), Block),
  )
}

/// The ranks of the client's tables alone, so that no stored row, added or deleted, moves
/// a placed spawn's id and a quest's used objects of it are kept across a login. A triple
/// of (kind, marker, creature) holds a block of ranks for each creature a kill objective
/// (types 2, 8 and 16, and every type 5 objective as one that asks to kill) or a click
/// objective (every type 5 objective that asks to click, and the creatures that
/// `objective_link.links` ties to an objective of type 5 or 32) can stand at a marker. They
/// are worked out as the placement works them out, in every world as if it held a stored
/// row, with no stored row to serve a marker and no turret creature left out, so that no
/// server table but the client's decides a rank. The kill triples come first, each kind in
/// marker then creature order. A block holds as many ranks as the most any objective deals
/// that creature at that marker (`slots_of`), which a marker's stand never exceeds: it
/// takes the largest count of each creature over its objectives, not their sum. The
/// collect block (the creatures a type 4 objective links) follows every kill, click and stand
/// block, and the receiver block (the creatures that receive a quest at a circle beyond the
/// training world) follows the collect block, and the beyond block (the talk, use and choice
/// creatures at circles beyond the training world) follows the receiver block, and the
/// checklist block (`checklist_sizes`) follows the beyond block, so no id of an earlier block
/// moves. Two blocks follow every other: the units a short checklist misses (`missing_sizes`),
/// then every receiver of a quest at its circle that has no rank yet, since any of them can
/// stand in place of one that hides (they join `stands` and `receivers`, whose own blocks are
/// dealt as if none hid). What the server reads of a visibility prerequisite decides no rank.
fn rank_space(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
) -> RankSpace {
  let every_type_5 =
    quest_objective.all(tables)
    |> list.filter(fn(objective) {
      objective_kind.of_row(objective) == objective_kind.Scripted
    })
    |> list.map(fn(objective) { objective.id })
    |> set.from_list
  let worlds = circle_worlds(tables:)
  let kill_sizes =
    planned_jobs(tables:, kills: every_type_5, worlds:, kinds: None)
    |> list.filter_map(fn(pair) { option.to_result(pair.0, Nil) })
    |> list.fold(dict.new(), job_sizes)
  let click_sizes =
    click_stands(
      tables:,
      clicks: every_type_5,
      worlds:,
      stored: [],
      quests: dict.new(),
      kill_units: set.new(),
    ).0
    |> sizes_of
  // The talk, use, choice and receiver stands of the training world, as every pair the tables
  // name there with no stored row to hold its creature: a block of one each, after the clicks'.
  let stand_sizes =
    talk_pairs(tables:, receiving:, stored: set.new(), hides: hides_none).0
    |> list.map(fn(pair) { #(#(pair.marker_id, pair.creature.id), 1) })
    |> dict.from_list
  let #(kills, kill_ranks) = blocks_from(sizes: kill_sizes, start: 0)
  let #(clicks, click_ranks) =
    blocks_from(sizes: click_sizes, start: kill_ranks)
  let #(stands, stand_ranks) =
    blocks_from(sizes: stand_sizes, start: click_ranks)
  // The collect objectives' creatures, as every pair the tables name with no stored row to
  // serve a marker: a block of one each, after the stands', so that no id of an earlier kind
  // moves.
  let collect_sizes =
    collect_stands(tables:, worlds:, stored: []).stands |> sizes_of
  let #(collects, collect_ranks) =
    blocks_from(sizes: collect_sizes, start: stand_ranks)
  // The receivers beyond the training world, as every circle the tables name in any world with
  // no stored row to hold its creature, whichever circle another stand of the creature leaves
  // out (a stored row may serve that one's quest instead): a block of one each, after the
  // collects', so that no id of an earlier kind moves.
  let receiver_sizes =
    receiver_circle_stands(
      tables:,
      receiving:,
      worlds:,
      stored: set.new(),
      hides: hides_none,
    ).0
    |> sizes_of
  let #(receivers, receiver_ranks) =
    blocks_from(sizes: receiver_sizes, start: collect_ranks)
  // The talk, use and choice stands beyond the training world, as every circle the tables name
  // in any world with no stored row to hold its creature: a block of one each, after the
  // receivers', so that no id of an earlier kind moves.
  let beyond_sizes =
    beyond_circle_stands(tables:, worlds:, stored: set.new()).0
    |> sizes_of
  let #(beyond, beyond_ranks) =
    blocks_from(sizes: beyond_sizes, start: receiver_ranks)
  let #(checklists, checklist_ranks) =
    blocks_from(sizes: checklist_sizes(tables:), start: beyond_ranks)
  let #(missing, missing_ranks) =
    blocks_from(sizes: missing_sizes(tables:), start: checklist_ranks)
  let any_receiver =
    list.flat_map(receiving, fn(entry) {
      let #(quest, _, candidates) = entry
      list.map(candidates, fn(creature) {
        #(#(quest.world_location2_id_receiver, creature.id), 1)
      })
    })
    |> dict.from_list
    |> dict.drop(dict.keys(dict.merge(stand_sizes, receiver_sizes)))
  let #(shown, _) = blocks_from(sizes: any_receiver, start: missing_ranks)
  RankSpace(
    kills:,
    clicks:,
    stands: dict.merge(stands, shown),
    collects:,
    receivers: dict.merge(receivers, shown),
    beyond:,
    checklists:,
    missing:,
  )
}

/// `sizes` with a block of `size` or more at the key.
fn at_least(
  sizes sizes: Dict(#(Int, Int), Int),
  key key: #(Int, Int),
  size size: Int,
) -> Dict(#(Int, Int), Int) {
  dict.upsert(sizes, key, fn(held) { int.max(option.unwrap(held, 0), size) })
}

/// The block sizes of the checklist units: for each circle of each checklist objective and
/// each creature its group lists, the largest count an objective asks of it there, which no
/// marker's stand exceeds (`combined`).
fn checklist_sizes(
  tables tables: table_store.Tables,
) -> Dict(#(Int, Int), Int) {
  unit_sizes(
    tables:,
    objectives: checklist_objectives(tables:),
    places: checklist_circle_ids(tables:, objective: _),
  )
}

/// The block sizes of the units a short checklist can miss, as `checklist_sizes` for each
/// objective of at most `quest_row.mask_bits` units, at each place its missing units can stand
/// at: its circles and its QuestDirection's places.
fn missing_sizes(tables tables: table_store.Tables) -> Dict(#(Int, Int), Int) {
  unit_sizes(
    tables:,
    objectives: list.filter(checklist_objectives(tables:), fn(pair) {
      { pair.0 }.count <= quest_row.mask_bits
    }),
    places: fn(objective) {
      place_count.places(tables:, objective:)
      |> list.map(fn(place) { place.id })
      |> list.append(checklist_circle_ids(tables:, objective:), _)
    },
  )
}

/// For each objective, place of `places` and creature the objective's group lists, a block as
/// large as the largest count asked of it there.
fn unit_sizes(
  tables tables: table_store.Tables,
  objectives objectives: List(#(QuestObjective, Int)),
  places places: fn(QuestObjective) -> List(Int),
) -> Dict(#(Int, Int), Int) {
  list.fold(objectives, dict.new(), fn(sizes, pair) {
    let #(objective, group) = pair
    let creatures = target_group.creatures_of(tables:, group:)
    list.fold(places(objective), sizes, fn(sizes, marker_id) {
      list.fold(creatures, sizes, fn(sizes, creature) {
        at_least(
          sizes,
          key: #(marker_id, creature.value),
          size: objective.count,
        )
      })
    })
  })
}

/// The TargetGroup whose units a checklist objective counts when a unit stands for each: types
/// 14, 18 and 10 with data (`objective_kind.checklist_target`; types 27 and 28 name a
/// PathSoldierActivate row and are not placed here).
fn unit_checklist_group(kind kind: objective_kind.Kind) -> Result(Int, Nil) {
  case objective_kind.checklist_target(kind) {
    Ok(objective_kind.UnitsOfGroup(target_group_id:)) ->
      Ok(target_group_id.value)
    _ -> Error(Nil)
  }
}

/// Every checklist objective `unit_checklist_group` gives a group, with that group.
fn checklist_objectives(
  tables tables: table_store.Tables,
) -> List(#(QuestObjective, Int)) {
  quest_objective.all(tables)
  |> list.filter_map(fn(objective) {
    unit_checklist_group(kind: objective_kind.of_row(objective))
    |> result.map(fn(group) { #(objective, group) })
  })
}

/// TargetGroup 1 holds Creature2 1 ("Generic Creature - Test Unit"), 1972 and 1974 ("[PH]"
/// placeholders) and 1955, which has no row: the client's test group, so no unit of it is
/// placed (QuestObjective 16257 names it).
const test_creature_group = 1

/// The WorldLocation2 circles a checklist objective's units are dealt to: the places of its
/// QuestDirection, in entry order, when the server counts it by presence (`place_count`),
/// else its indicator circles. An objective with no indicator circle has none, whatever
/// its places.
fn checklist_circle_ids(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
) -> List(Int) {
  let marker_ids = quest_row.marker_ids(objective:)
  use <- bool.guard(marker_ids == [], [])
  case place_count.is_place_counted(tables:, objective:) {
    True ->
      place_count.places(tables:, objective:)
      |> list.map(fn(place) { place.id })
    False -> marker_ids
  }
}

/// What a checklist objective stands: the units of one no stored row serves (`whole`), the
/// ones a short one misses (`missing`), and what was left out.
type Checklist {
  Checklist(whole: List(Stand), missing: List(Stand), left_out: List(Why))
}

/// The stored rows the selection starts, by their Creature2 id.
fn units_by_creature(stored stored: List(Row)) -> Dict(Int, List(Row)) {
  list.filter(stored, fn(row) {
    spawn.starts_entity_type(entity_type: row.entity_type)
  })
  |> list.group(fn(row) { row.creature_id })
}

/// What a checklist objective stands, in the worlds `worlds`, given the stored rows by creature
/// (`units_by_creature`). Its stored units are the rows, in any world, of a creature its group
/// lists. With none it stands its
/// count at its circles (`whole`). With fewer than its count it stands the ones it misses
/// (`missing`) at the places of `missing_circle_ids`, the creatures with no stored unit first.
/// With its count stored it stands nothing: `Error(Nil)`, or an empty plan for an objective
/// with no circle. A count over the mask's bits, the test group, a group that is no list of
/// creatures (a union or a creature set), a group with no creature, a creature with no row or
/// whose unit type the server does not start, and a circle that cannot hold a creature are
/// left out.
fn checklist_plan(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  units_of units_of: Dict(Int, List(Row)),
  objective objective: QuestObjective,
  group group: Int,
) -> Result(Checklist, Nil) {
  let nothing = Checklist(whole: [], missing: [], left_out: [])
  let left_out = fn(why) { Ok(Checklist(..nothing, left_out: [why])) }
  use <- bool.lazy_guard(objective.count > quest_row.mask_bits, fn() {
    left_out(CountOverIndexes(count: objective.count))
  })
  let circle_ids = checklist_circle_ids(tables:, objective:)
  let listed =
    target_group.creatures_of(tables:, group:)
    |> list.map(fn(creature) { creature.value })
    |> list.unique
  let units =
    list.flat_map(listed, fn(creature_id) {
      result.unwrap(dict.get(units_of, creature_id), [])
    })
  use <- bool.guard(circle_ids == [] && units == [], Ok(nothing))
  use <- bool.lazy_guard(group == test_creature_group, fn() {
    left_out(TestGroup(group_id: group))
  })
  use <- bool.lazy_guard(listed == [], fn() {
    left_out(unlisted(tables:, group:))
  })
  let short_by = objective.count - list.length(units)
  use <- bool.lazy_guard(short_by <= 0, fn() {
    case circle_ids {
      [] -> Ok(nothing)
      _ -> Error(Nil)
    }
  })
  let #(found, rowless) =
    list.map(listed, fn(creature_id) {
      creature2.get(tables, Creature2Id(creature_id))
      |> result.replace_error(NoCreatureRow(creature_id:))
    })
    |> partitioned
  let #(started, unstarted) = list.partition(found, is_started)
  let #(held, unheld) =
    list.partition(started, fn(creature) { dict.has_key(units_of, creature.id) })
  let marker_ids = case units {
    [] -> circle_ids
    _ -> missing_circle_ids(tables:, objective:, units:)
  }
  let #(markers, marker_skips) =
    list.map(marker_ids, fn(marker_id) {
      marker_of(tables:, worlds:, marker_id:)
    })
    |> partitioned
  let whys =
    list.flatten([rowless, list.map(unstarted, not_started), marker_skips])
  Ok(case units {
    [] ->
      Checklist(
        ..nothing,
        whole: stands_in_world(
          creatures: started,
          markers:,
          count: checklist_units(tables:, objective:, markers:),
        ),
        left_out: whys,
      )
    _ ->
      Checklist(
        ..nothing,
        missing: stands_in_world(
          creatures: list.append(unheld, held),
          markers:,
          count: short_by,
        ),
        left_out: whys,
      )
  })
}

/// The WorldLocation2 ids the missing units of a short checklist are dealt to: the places of
/// its QuestDirection, in entry order, that are in a world of one of its circles (of its stored
/// `units`, when it has no circle) and hold no stored unit of the group: a place holds one
/// within its radius, and one it is the nearest place to, so that a unit stored a little off
/// its place keeps it. With no such place, its circles, whose ring is the server's marked guess.
fn missing_circle_ids(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
  units units: List(Row),
) -> List(Int) {
  let circles =
    place_count.locations(ids: quest_row.marker_ids(objective:), tables:)
  let worlds = case circles {
    [] -> list.map(units, fn(row) { row.world_id })
    _ -> list.map(circles, fn(circle) { circle.world_id })
  }
  let places =
    place_count.places(tables:, objective:)
    |> list.filter(fn(place) { list.contains(worlds, place.world_id) })
  let nearest_to_one =
    list.filter_map(
      units,
      nearest(row: _, candidates: places, circle: fn(place) { place }),
    )
    |> list.map(fn(place) { place.id })
    |> set.from_list
  let free =
    places
    |> list.filter(fn(place) {
      !set.contains(nearest_to_one, place.id)
      && !list.any(units, fn(row) {
        row.world_id == place.world_id
        && squared_gap(#(row.x, row.z), centre(circle: place))
        <=. place.radius *. place.radius
      })
    })
    |> list.map(fn(place) { place.id })
    |> list.unique
  case free {
    [] -> checklist_circle_ids(tables:, objective:)
    _ -> free
  }
}

/// Why a group with no creature listed stands nothing: a row of a type that lists none (a
/// union or a creature set), or no row or no creature.
fn unlisted(tables tables: table_store.Tables, group group: Int) -> Why {
  case target_group_row.get(tables:, id: TargetGroupId(group)) {
    Ok(row) ->
      case target_group_kind.names_creatures(target_group_kind.of_row(row)) {
        True -> NamesNoCreature(group_id: group)
        False -> GroupNotCreatureList(group_id: group)
      }
    Error(Nil) -> NamesNoCreature(group_id: group)
  }
}

/// How many units a checklist objective stands at its circles: its count, or one for each place
/// of a place-counted one that names more places than it counts, since a place with no unit
/// counts nothing however long the player stands there.
fn checklist_units(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
  markers markers: List(Marker),
) -> Int {
  case place_count.is_place_counted(tables:, objective:) {
    True -> int.max(objective.count, list.length(markers))
    False -> objective.count
  }
}

/// The units of the checklist objectives of the quests (`checklist_plan`), and the things
/// left out: a circle two objectives ask units of stands one set of each kind (`combined`).
type ChecklistStands {
  ChecklistStands(
    whole: List(Stand),
    missing: List(Stand),
    skipped: List(Skipped),
  )
}

/// The stands of the checklist objectives of the quests, given the stored rows.
fn checklist_stands(
  tables tables: table_store.Tables,
  stored stored: List(Row),
) -> ChecklistStands {
  let worlds = beyond_worlds(tables:)
  let quests = quests_of_objectives(tables:)
  let units = units_by_creature(stored:)
  let plans =
    checklist_objectives(tables:)
    |> list.filter_map(fn(pair) {
      let #(objective, group) = pair
      // One with no circle and too high a count is nothing to stand, and no skip.
      use <- bool.guard(
        !dict.has_key(quests, objective.id)
          || objective.count > quest_row.mask_bits
          && checklist_circle_ids(tables:, objective:) == [],
        Error(Nil),
      )
      use plan <- result.map(checklist_plan(
        tables:,
        worlds:,
        units_of: units,
        objective:,
        group:,
      ))
      #(objective.id, plan)
    })
  ChecklistStands(
    whole: combined(list.flat_map(plans, fn(plan) { { plan.1 }.whole })),
    missing: combined(list.flat_map(plans, fn(plan) { { plan.1 }.missing })),
    skipped: list.flat_map(plans, fn(plan) {
      list.map({ plan.1 }.left_out, fn(why) { Skipped(plan.0, why) })
    })
      |> list.unique,
  )
}

/// The creatures each of these stands puts at its marker, as `ring_occupants` takes them.
fn units_at(stands stands: List(Stand)) -> List(#(Marker, List(Int))) {
  list.map(stands, fn(stand) {
    #(stand.marker, list.map(stand.creatures, fn(creature) { creature.id }))
  })
}

/// The block sizes of these stands: one rank for each creature at each marker.
fn sizes_of(stands stands: List(ClickStand)) -> Dict(#(Int, Int), Int) {
  stands
  |> list.flat_map(fn(stand) {
    list.map(stand.wants, fn(want) {
      #(#(stand.marker.row.id, want.creature.id), 1)
    })
  })
  |> dict.from_list
}

/// `sizes` with, for each creature of the job at each marker, the ranks the job deals it
/// there (`slots_of`) when that is more than `sizes` holds.
fn job_sizes(
  sizes sizes: Dict(#(Int, Int), Int),
  job job: Job,
) -> Dict(#(Int, Int), Int) {
  list.fold(markers_by_world(job:), sizes, fn(sizes, world) {
    let markers = world.1
    list.index_fold(markers, sizes, fn(sizes, marker, index) {
      let slots =
        slots_of(count: job.count, markers: list.length(markers), index:)
      list.fold(job.creatures, sizes, fn(sizes, creature) {
        at_least(sizes, key: #(marker.row.id, creature.id), size: slots)
      })
    })
  })
}

/// The blocks of these sizes in key order, the first starting at `start`, and the rank
/// the next block would start at.
fn blocks_from(
  sizes sizes: Dict(#(Int, Int), Int),
  start start: Int,
) -> #(Dict(#(Int, Int), Block), Int) {
  let #(blocks, next) =
    dict.to_list(sizes)
    |> list.sort(fn(a, b) {
      int.compare(a.0.0, b.0.0)
      |> order.break_tie(int.compare(a.0.1, b.0.1))
    })
    |> list.fold(#([], start), fn(state, entry) {
      let #(blocks, at) = state
      #([#(entry.0, Block(start: at, size: entry.1)), ..blocks], at + entry.1)
    })
  #(dict.from_list(blocks), next)
}

/// The id of the `nth` row (from 0) of the creature at the marker among those of its
/// kind, `blocks` being the kind's. A triple the ranks lack, or an nth past its block,
/// is a bug of `rank_space`, whose triples hold every row the stands can make.
fn placed_id(
  blocks blocks: Dict(#(Int, Int), Block),
  marker marker: Marker,
  creature creature: Creature2,
  nth nth: Int,
) -> SpawnId {
  let assert Ok(Block(start:, size:)) =
    dict.get(blocks, #(marker.row.id, creature.id))
    as "the rank space holds a block for every creature a marker stands"
  assert nth < size
    as "the rank space holds a block as large as the creature's stands at the marker"
  SpawnId(spawn_id.first_placed_id + start + nth)
}

/// The units one marker stands for the kill objectives, or for the checklist objectives, each
/// unit's creature in the order of the ring's slots.
type Stand {
  Stand(marker: Marker, creatures: List(Creature2))
}

/// The click, talk, use, choice and receiver targets one marker stands, in creature id order,
/// after the creatures of its kill `Stand`.
type ClickStand {
  ClickStand(marker: Marker, wants: List(Want))
}

/// The stands of the jobs with each marker's made one: a marker two jobs ask
/// creatures of stands the creatures of the first job as it dealt them, then
/// of each later job those it asks of more than the stand holds, so each job keeps
/// what it asked at the marker, a creature two jobs ask once stands once (the larger
/// count), and no two creatures share a ring slot. The markers are in the order
/// they first show.
fn combined(stands stands: List(Stand)) -> List(Stand) {
  list.fold(stands, [], fn(kept: List(Stand), stand: Stand) {
    case
      list.any(kept, fn(other) { other.marker.row.id == stand.marker.row.id })
    {
      True ->
        list.map(kept, fn(other) {
          case other.marker.row.id == stand.marker.row.id {
            True ->
              Stand(
                ..other,
                creatures: with_largest_counts(
                  held: other.creatures,
                  added: stand.creatures,
                ),
              )
            False -> other
          }
        })
      False -> [stand, ..kept]
    }
  })
  |> list.reverse
}

/// The creatures held, then each creature of `added` as many times as `added` has it
/// beyond the times it is held.
fn with_largest_counts(
  held held: List(Creature2),
  added added: List(Creature2),
) -> List(Creature2) {
  let times = fn(creatures: List(Creature2), creature: Creature2) {
    list.count(creatures, fn(one) { one.id == creature.id })
  }
  list.unique(added)
  |> list.flat_map(fn(creature) {
    list.repeat(creature, times(added, creature) - times(held, creature))
  })
  |> list.append(held, _)
}

/// How many creatures each marker stands, by the marker's id, from the number each of
/// its stands holds.
fn slot_counts(stands stands: List(#(Marker, Int))) -> Dict(Int, Int) {
  list.map(stands, fn(stand) { #({ stand.0 }.row.id, stand.1) })
  |> dict.from_list
}

/// The ring of a marker: the Creature2 ids it stands in all, in slot order, and the radius of
/// the circle the ring is laid out in.
type Ring {
  Ring(
    occupants: List(Int),
    radius: Float,
    /// How many units the marker stands already, which these are laid out outside of; 0 for
    /// the marker's own ring.
    standing: Int,
  )
}

/// The farthest the ring of a marker that stands checklist units reaches from its centre,
/// unless the units need more to keep `least_gap` apart: a marked guess, since the client
/// reads an objective's circle for display only and the circles run to 1,000 m. Such a marker's
/// ring is laid out in a circle of at most twice this radius (`ring_radius` puts it at half),
/// whatever else stands on it.
const widest_checklist_ring = 50.0

/// The ring of each marker, by the marker's id, from the creatures each stand puts there in the
/// order given: kill, click, talk, use, choice, collect, receiver and checklist. `checklist` is
/// the markers that stand checklist units (`widest_checklist_ring`). Only placed creatures
/// count: a stored row at the marker takes no slot, so a stand at the centre can overlap it
/// (Artemis Zin 74861 and the stored Dorian Walker 73491 at receiver row 51743, a stated gap in
/// `gaps`).
fn ring_occupants(
  occupants occupants: List(#(Marker, List(Int))),
  checklist checklist: Set(Int),
) -> Dict(Int, Ring) {
  list.fold(occupants, dict.new(), fn(rings, entry) {
    let #(marker, more) = entry
    let radius = case set.contains(checklist, marker.row.id) {
      True -> float.min(marker.row.radius, 2.0 *. widest_checklist_ring)
      False -> marker.row.radius
    }
    dict.upsert(rings, marker.row.id, fn(held) {
      let before = case held {
        Some(Ring(occupants:, ..)) -> occupants
        None -> []
      }
      Ring(occupants: list.append(before, more), radius:, standing: 0)
    })
  })
}

/// The markers of these stands, by id.
fn markers_of(stands stands: List(Stand)) -> Set(Int) {
  list.map(stands, fn(stand) { stand.marker.row.id }) |> set.from_list
}

/// The rings of units added to markers: one that `rings` has already is laid out outside what
/// stands on it, at the radius it has (`outer_points`).
fn outside(
  added added: Dict(Int, Ring),
  rings rings: Dict(Int, Ring),
) -> Dict(Int, Ring) {
  dict.map_values(added, fn(marker_id, ring) {
    case dict.get(rings, marker_id) {
      Ok(Ring(occupants:, radius:, ..)) ->
        Ring(..ring, radius:, standing: list.length(occupants))
      Error(Nil) -> ring
    }
  })
}

/// The slots of units added to a marker that stands `standing` others already: evenly on a
/// ring `least_gap` outside the others' (`ring_radius` of that many), or wider when the added
/// ones need it, so that none of the others moves. The server's marked guess.
fn outer_points(
  marker_radius marker_radius: Float,
  standing standing: Int,
  occupants occupants: List(Int),
) -> List(RingSlot) {
  let units = list.length(occupants)
  let reach =
    float.max(
      ring_radius(marker_radius:, units: standing) +. least_gap,
      ring_radius(marker_radius:, units:),
    )
  list.index_map(occupants, fn(_, slot) {
    RingSlot(
      angle: 2.0 *. maths.pi() *. int.to_float(slot) /. int.to_float(units),
      reach:,
    )
  })
}

/// The ring of the marker. Every marker that has a row to place is in `rings`
/// (`ring_occupants` lists the creatures of each stand's marker).
fn ring_of(rings rings: Dict(Int, Ring), marker marker: Marker) -> Ring {
  let assert Ok(ring) = dict.get(rings, marker.row.id)
    as "a marker that stands a creature has a ring"
  ring
}

/// The places of the marker's ring after the slots `taken` holds for it.
fn free_places(
  marker marker: Marker,
  taken taken: Dict(Int, Int),
  rings rings: Dict(Int, Ring),
  grounds grounds: Dict(Int, Ground),
) -> List(Place) {
  ring_places(marker:, ring: ring_of(rings:, marker:), grounds:)
  |> list.drop(result.unwrap(dict.get(taken, marker.row.id), 0))
}

/// The rows of these stands, each unit a row of its creature at the slot after those `taken`
/// holds for its marker, with the id of its creature's nth unit in its block of `blocks`, and
/// `as_type` given each row and its creature.
fn crowd_rows(
  stands stands: List(Stand),
  blocks blocks: Dict(#(Int, Int), Block),
  taken taken: Dict(Int, Int),
  looks looks: spawn.Looks,
  factions factions: Factions,
  rings rings: Dict(Int, Ring),
  grounds grounds: Dict(Int, Ground),
  as_type as_type: fn(Row, Creature2) -> Row,
) -> List(Row) {
  list.flat_map(stands, fn(stand) {
    let places = free_places(marker: stand.marker, taken:, rings:, grounds:)
    list.index_map(list.zip(stand.creatures, places), fn(entry, slot) {
      let #(creature, place) = entry
      spawn.creature_row(
        looks:,
        factions:,
        id: placed_id(
          blocks:,
          marker: stand.marker,
          creature:,
          nth: list.count(list.take(stand.creatures, slot), fn(earlier) {
            earlier.id == creature.id
          }),
        ),
        creature:,
        place:,
        level: None,
      )
      |> as_type(creature)
    })
  })
}

/// An objective's marker a creature is linked to (`objective_link.links`): the
/// creature stands there for the objective's use to count.
type Want {
  Want(objective_id: Int, creature: Creature2, marker_id: Int, marker: Marker)
}

/// The click targets to stand, marker by marker in marker id order, and the pairs that
/// were not placed. A creature a kill stand of the same quest already stands at the
/// marker serves the click (`served_by_kill`) and is not stood again. Every creature that
/// `objective_link.links` ties to a type 5 or 32 objective with a marker is wanted at each
/// marker. A stored row of the creature of any unit type serves the one marker it stands
/// nearest in its own world, and a marker no row serves gets the creature, as the unit
/// type its CreationTypeEnum pairs with (`spawn.paired_unit_type`), several creatures of one
/// marker in creature-id order. A pair of a marker with no row or no stored spawn in its
/// world is skipped as the kill path skips it, and one whose unit type the server does
/// not start is skipped as `NotStarted`.
fn click_stands(
  tables tables: table_store.Tables,
  clicks clicks: Set(Int),
  worlds worlds: Set(Int),
  stored stored: List(Row),
  quests quests: Dict(Int, List(Int)),
  kill_units kill_units: Set(#(Int, Int, Int)),
) -> #(List(ClickStand), List(Skipped), List(UnreadLink)) {
  let #(linked_pairs, unread_links) = click_pairs(tables:)
  let pairs = list.append(linked_pairs, pane_pairs(tables:, clicks:))
  let wanted = wanted(tables:, pairs:, worlds:, stored:, quests:, kill_units:)
  #(wanted.stands, wanted.skipped, unread_links)
}

/// What becomes of (objective, creature, marker) pairs: the wants whose marker can hold a
/// creature, the (creature, marker) pairs a stored row serves, the stands of the rest, and
/// the pairs left out.
type Wanted {
  Wanted(
    wants: List(Want),
    served: Set(#(Int, Int)),
    stands: List(ClickStand),
    skipped: List(Skipped),
  )
}

/// The stands of the pairs, as `click_stands` describes for its own: a pair of a marker with
/// no row or no stored spawn in its world is skipped, a stored row serves the one marker of
/// its creature it stands nearest, and a creature of an unserved marker stands there.
fn wanted(
  tables tables: table_store.Tables,
  pairs pairs: List(#(Int, Creature2, Int)),
  worlds worlds: Set(Int),
  stored stored: List(Row),
  quests quests: Dict(Int, List(Int)),
  kill_units kill_units: Set(#(Int, Int, Int)),
) -> Wanted {
  let #(wants, marker_skips) = wants_at_markers(tables:, worlds:, pairs:)
  let served = served_by(stored:, wants:)
  let unserved =
    list.filter(wants, fn(want) {
      !set.contains(served, #(want.creature.id, want.marker_id))
      && !served_by_kill(want:, quests:, kill_units:)
    })
  let #(stands, not_started) = stands_of_wants(wants: unserved)
  Wanted(
    wants:,
    served:,
    stands:,
    skipped: list.unique(list.append(marker_skips, not_started)),
  )
}

/// The wants of (objective, creature, marker) pairs whose marker can hold a creature
/// (`marker_of`), and the pairs whose marker cannot, as skips.
fn wants_at_markers(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  pairs pairs: List(#(Int, Creature2, Int)),
) -> #(List(Want), List(Skipped)) {
  list.map(pairs, fn(pair) {
    let #(objective_id, creature, marker_id) = pair
    case marker_of(tables:, worlds:, marker_id:) {
      Ok(marker) -> Ok(Want(objective_id:, creature:, marker_id:, marker:))
      Error(why) -> Error(Skipped(objective_id, why))
    }
  })
  |> partitioned
}

/// The stands of the creatures `objective_link.links` ties to a collect objective (type 4,
/// whose item has an Item2 row), at each marker of the objective, made as the click stands
/// are (`wanted`). Their links are read for the click objectives already, so their unread
/// links are not reported again.
fn collect_stands(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  stored stored: List(Row),
) -> Wanted {
  let #(linked, _) = linked_objectives(tables:, reading: Collecting)
  wanted(
    tables:,
    pairs: marked_pairs(linked:),
    worlds:,
    stored:,
    quests: dict.new(),
    kill_units: set.new(),
  )
}

/// The stands of these wants, marker by marker in marker id order, each creature once at a
/// marker in creature-id order, and the wants whose unit type the server does not start
/// (`NotStarted`).
fn stands_of_wants(
  wants wants: List(Want),
) -> #(List(ClickStand), List(Skipped)) {
  let #(started, unstarted) =
    list.partition(wants, fn(want) { is_started(want.creature) })
  let skipped =
    list.map(unstarted, fn(want) {
      Skipped(want.objective_id, not_started(want.creature))
    })
  let stands =
    started
    |> list.sort(fn(a, b) {
      int.compare(a.marker_id, b.marker_id)
      |> order.break_tie(int.compare(a.creature.id, b.creature.id))
    })
    |> once_each
    |> list.chunk(fn(want) { want.marker_id })
    |> list.map(fn(group) {
      let assert [first, ..] = group
        as "a chunk of a list holds at least one element"
      ClickStand(marker: first.marker, wants: group)
    })
  #(stands, skipped)
}

/// One creature that stands at one marker for a talk, use, choice or receiver: `source_id` is the
/// QuestObjective's id, or the Quest2's for a receiver.
type TalkPair {
  TalkPair(source_id: Int, creature: Creature2, marker_id: Int)
}

/// The talk, use, choice and receiver stands of the training world: each creature of
/// `talk_pairs` that no stored row of any unit type has in its marker's world (`stored`) stands
/// once at the marker (`pair_stands`), and the pairs that were not placed (the marker's world
/// holds no stored spawn, or the unit type is one the server does not start, or the
/// objective's creature has no Creature2 row).
fn talk_stands(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  hides hides: Hides,
) -> #(List(ClickStand), List(Skipped)) {
  pairs_stands(
    tables:,
    worlds:,
    stored:,
    found: talk_pairs(tables:, receiving:, stored:, hides:),
  )
}

/// The receiver stands of every world but the training world, and the quests left out: `held`
/// are the ones the choice with no receiver hidden makes too (`hides_none`), `added` the ones
/// that take a hidden receiver's place, which are stood so that no other stand moves
/// (`beside_none`).
type Receivers {
  Receivers(
    held: List(ClickStand),
    added: List(ClickStand),
    skipped: List(Skipped),
  )
}

/// Each creature of `receiver_pairs` whose circle is beyond the training world stands once at
/// the circle, except at a circle that lies within one circle's radius of another the creature
/// stands at in the world (`without_near_copies`), and the quests whose circle's world holds no
/// stored spawn, or whose creature is of a unit type the server does not start, are skipped.
fn receiver_stands(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  hides hides: Hides,
) -> Receivers {
  let circles = fn(hides) {
    receiver_circle_stands(tables:, receiving:, worlds:, stored:, hides:)
  }
  let #(stands, skipped) = circles(hides)
  let unhidden = circles(hides_none).0 |> sizes_of
  let wants_where = fn(keep: fn(Bool) -> Bool) {
    list.filter_map(stands, fn(stand) {
      let wants =
        list.filter(stand.wants, fn(want) {
          keep(dict.has_key(unhidden, #(stand.marker.row.id, want.creature.id)))
        })
      case wants {
        [] -> Error(Nil)
        _ -> Ok(ClickStand(..stand, wants:))
      }
    })
  }
  let held = without_near_copies(stands: wants_where(fn(is) { is }), after: [])
  let added =
    without_near_copies(
      stands: wants_where(fn(is) { !is }),
      after: standing_at(stands: held),
    )
  Receivers(held:, added:, skipped:)
}

/// The farthest apart two circles' centres are for one creature's stands to count as copies:
/// the server's guess, which holds Quest2 4696's two stands (9.4 m apart) as one.
const widest_copy_reach = 15.0

/// `added` without each creature that a stand of `standing` has in the same world within the
/// radius of either stand's circle, and at most `widest_copy_reach`: it is there to be handed
/// to, and a second one beside it would be a copy (the stand it has keeps its place and id).
fn beside_none(
  added added: List(ClickStand),
  standing standing: List(ClickStand),
) -> List(ClickStand) {
  list.filter_map(added, fn(stand) {
    let wants =
      list.filter(stand.wants, fn(want) {
        !list.any(standing, fn(other) {
          let reach =
            float.max(other.marker.row.radius, stand.marker.row.radius)
            |> float.min(widest_copy_reach)
          other.marker.row.world_id == stand.marker.row.world_id
          && start_place.squared_ground_distance(
            first: other.marker.place,
            second: stand.marker.place,
          )
          <=. reach *. reach
          && list.any(other.wants, fn(held) {
            held.creature.id == want.creature.id
          })
        })
      })
    case wants {
      [] -> Error(Nil)
      _ -> Ok(ClickStand(..stand, wants:))
    }
  })
}

/// The creatures each of these stands stands at its marker, as `without_near_copies` takes
/// them: the Creature2 ids.
fn standing_at(stands stands: List(ClickStand)) -> List(#(Marker, List(Int))) {
  list.map(stands, fn(stand) {
    #(stand.marker, list.map(stand.wants, fn(want) { want.creature.id }))
  })
}

/// The world of every circle the client has a row of, the Skyplot too: the worlds the ranks are
/// worked out in (`rank_space`), so a world the placement leaves out moves no id.
fn circle_worlds(tables tables: table_store.Tables) -> Set(Int) {
  world_location2.all(tables)
  |> list.map(fn(row) { row.world_id })
  |> set.from_list
}

/// The worlds the beyond stands are placed in, whether a stored spawn is in them or not: every
/// circle's, but for the Skyplot (`off_the_plots`).
fn beyond_worlds(tables tables: table_store.Tables) -> Set(Int) {
  circle_worlds(tables:) |> off_the_plots
}

/// The talk, use and choice stands of every world but the training world: each creature of
/// `beyond_pairs` that no stored row of any unit type has in its circle's world (`stored`)
/// stands once at the circle (`pair_stands`), except at a circle that lies within its radius of
/// another the creature stands at in the world, or of a stand `after` that holds it, which
/// includes the same circle (`without_near_copies`): a creature a kill, click, collect or
/// receiver stand already stands at the circle serves the objective. The pairs left out are
/// the skips.
fn beyond_stands(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  after after: List(#(Marker, List(Int))),
) -> #(List(ClickStand), List(Skipped)) {
  let #(stands, skipped) = beyond_circle_stands(tables:, worlds:, stored:)
  #(without_near_copies(stands:, after:), skipped)
}

/// The stand of each beyond pair at its own circle (`pair_stands`), with no circle left out for
/// another's nearness: every circle a talk, use or choice creature can stand at, which is the
/// rank space's.
fn beyond_circle_stands(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
) -> #(List(ClickStand), List(Skipped)) {
  pairs_stands(tables:, worlds:, stored:, found: beyond_pairs(tables:))
}

/// The stand of each receiver pair at its own circle (`pair_stands`), with no circle left out
/// for another's nearness: every circle a receiver can stand at, which is the rank space's.
fn receiver_circle_stands(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  hides hides: Hides,
) -> #(List(ClickStand), List(Skipped)) {
  let pairs =
    receiver_pairs(receiving:, stored:, hides:, circle_in: fn(world_id) {
      world_id != start_place.training_world
    })
  let #(stands, skipped) = pair_stands(tables:, worlds:, stored:, pairs:)
  #(stands, list.unique(skipped))
}

/// The stands, in marker id order, with one stand of a creature for the circles of one world
/// that lie within one circle's radius of each other: the circles are taken from the smallest
/// radius up, the lowest marker id first on a tie, and a creature's stand at a circle is left
/// out when the centre of a circle it already stands at in the world (`<=`, in x and z) is
/// within this circle's radius, so the centre it stands at is inside every circle it was left
/// out of. Radii are ordered to the millimetre, so that radii which differ by the rounding of
/// a 32-bit float tie (WorldLocation2 19369's radius is 1.0000002 m, 19614's is 1 m). The
/// comparison is by circle centre, not by where the stand is: a creature on a ring stands at
/// half its circle's radius from the centre. The creatures `after` (by marker) are taken as
/// already standing at their circles' centres, before any of `stands`.
fn without_near_copies(
  stands stands: List(ClickStand),
  after after: List(#(Marker, List(Int))),
) -> List(ClickStand) {
  let to_the_millimetre = fn(stand: ClickStand) {
    float.to_precision(stand.marker.row.radius, 3)
  }
  let smallest_first =
    list.sort(stands, fn(a, b) {
      float.compare(to_the_millimetre(a), to_the_millimetre(b))
      |> order.break_tie(int.compare(a.marker.row.id, b.marker.row.id))
    })
  let standing =
    list.fold(after, dict.new(), fn(centres, stand) {
      let #(marker, creature_ids) = stand
      let here = #(start_place.x(marker.place), start_place.z(marker.place))
      list.fold(creature_ids, centres, fn(centres, creature_id) {
        dict.upsert(centres, #(marker.row.world_id, creature_id), fn(held) {
          [here, ..option.unwrap(held, [])]
        })
      })
    })
  let #(_, kept) =
    list.fold(smallest_first, #(standing, dict.new()), fn(state, stand) {
      let #(centres, kept) = state
      let here = #(
        start_place.x(stand.marker.place),
        start_place.z(stand.marker.place),
      )
      let radius = stand.marker.row.radius
      let wants =
        list.filter(stand.wants, fn(want) {
          let key = #(stand.marker.row.world_id, want.creature.id)
          !list.any(result.unwrap(dict.get(centres, key), []), fn(centre) {
            squared_gap(centre, here) <=. radius *. radius
          })
        })
      let centres =
        list.fold(wants, centres, fn(centres, want) {
          dict.upsert(
            centres,
            #(stand.marker.row.world_id, want.creature.id),
            fn(held) { [here, ..option.unwrap(held, [])] },
          )
        })
      #(centres, dict.insert(kept, stand.marker.row.id, wants))
    })
  list.filter_map(stands, fn(stand) {
    case dict.get(kept, stand.marker.row.id) {
      Ok([_, ..] as wants) -> Ok(ClickStand(..stand, wants:))
      _ -> Error(Nil)
    }
  })
}

/// The stands of the pairs a search found (`pair_stands`), with the skips of the search and of
/// the stands together, once each.
fn pairs_stands(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  found found: #(List(TalkPair), List(Skipped)),
) -> #(List(ClickStand), List(Skipped)) {
  let #(stands, skipped) =
    pair_stands(tables:, worlds:, stored:, pairs: found.0)
  #(stands, list.unique(list.append(found.1, skipped)))
}

/// The stands of these pairs: each pair whose marker can hold a creature (`marker_of`) and
/// whose creature no stored row of any unit type has in the marker's world (`stored`) stands
/// once at the marker, as the unit type its CreationTypeEnum pairs with. The pairs left out
/// are the skips: a marker with no row or no stored spawn in its world, and a unit type the
/// server does not start.
fn pair_stands(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  stored stored: Set(#(Int, Int)),
  pairs pairs: List(TalkPair),
) -> #(List(ClickStand), List(Skipped)) {
  let #(wants, marker_skips) =
    wants_at_markers(
      tables:,
      worlds:,
      pairs: list.map(pairs, fn(pair) {
        #(pair.source_id, pair.creature, pair.marker_id)
      }),
    )
  let unserved =
    list.filter(wants, fn(want) {
      !set.contains(stored, #(want.marker.row.world_id, want.creature.id))
    })
  let #(stands, not_started) = stands_of_wants(wants: unserved)
  #(stands, list.append(marker_skips, not_started))
}

/// Every creature the training world's QuestObjective types 3 and 12 (their data) and type 23
/// choices (`departures.choice_terminal`) name, with the marker it stands at, and the
/// objectives whose creature has no Creature2 row. A marker with no WorldLocation2 row, or in
/// another world, is none.
fn objective_pairs(
  tables tables: table_store.Tables,
) -> #(List(TalkPair), List(Skipped)) {
  step_pairs(
    tables:,
    circle_in: circle_in(tables:, in_training_world: True),
    stood: fn(objective) { result.map(stood_creature_id(objective:), Creature) },
  )
}

/// Whether a circle is one `step_pairs` takes: one in the training world when
/// `in_training_world`, otherwise one in any other world. A circle the client has no row of is
/// beyond the training world, so that it is reported (`NoMarkerRow`).
fn circle_in(
  tables tables: table_store.Tables,
  in_training_world in_training_world: Bool,
) -> fn(Int) -> Bool {
  fn(marker_id) {
    case world_location2.get(tables:, id: WorldLocation2Id(marker_id)) {
      Ok(row) ->
        { row.world_id == start_place.training_world } == in_training_world
      Error(Nil) -> !in_training_world
    }
  }
}

/// What a talk, use or choice objective stands at its circles: one creature at each, or the
/// creatures of the group a choice names, one to a circle.
type Stood {
  Creature(id: Int)
  OneOfGroup(group_id: Int)
}

/// What the objective stands: `stood_creature_id`'s creature, or the group of a type 23
/// objective that is no terminal's choice.
fn stood_of(objective objective: QuestObjective) -> Result(Stood, Nil) {
  case stood_creature_id(objective:) {
    Ok(creature_id) -> Ok(Creature(creature_id))
    Error(Nil) ->
      objective_kind.used_group(objective_kind.of_row(objective))
      |> result.map(fn(group) { OneOfGroup(group.value) })
  }
}

/// Every creature the talk, use and choice objectives (types 3, 12 and 23) name at a circle
/// beyond the training world, with the circle, and the objectives whose creature has no
/// Creature2 row or whose group lists none. A circle the client has no row of is as beyond as
/// one in another world, so that it is reported (`NoMarkerRow`). A type 3 or 12 objective
/// stands its creature at each circle. A choice that is no terminal's stands the creatures its
/// group lists (`target_group.listed_creatures`, in the group's order), the nth circle taking
/// the nth creature (the circles past the last creature start again at the first) and the
/// creatures past the last circle none: the client reads the circle as a marker only and holds
/// no rule for where the group's units stand, so the spread is the server's marked guess.
fn beyond_pairs(
  tables tables: table_store.Tables,
) -> #(List(TalkPair), List(Skipped)) {
  step_pairs(
    tables:,
    circle_in: circle_in(tables:, in_training_world: False),
    stood: stood_of,
  )
}

/// Every creature the talk, use and choice objectives `stood` gives a stand to, with each of
/// the objective's circles `circle_in` accepts (`quest_row.marker_ids`), and the objectives
/// whose creature has no Creature2 row or whose group lists none. A creature is at each
/// circle; the creatures of a group go one to a circle in the circles' order, the circles past
/// the last creature starting again at the first.
fn step_pairs(
  tables tables: table_store.Tables,
  circle_in circle_in: fn(Int) -> Bool,
  stood stood: fn(QuestObjective) -> Result(Stood, Nil),
) -> #(List(TalkPair), List(Skipped)) {
  let #(pairs, no_rows) =
    quest_objective.all(tables)
    |> list.filter_map(fn(objective) {
      case
        list.filter(quest_row.marker_ids(objective:), circle_in),
        stood(objective)
      {
        [], _ | _, Error(Nil) -> Error(Nil)
        markers, Ok(stood) -> Ok(#(objective, stood, markers))
      }
    })
    |> list.flat_map(fn(entry) {
      let #(objective, stood, markers) = entry
      let creature_ids = case stood {
        Creature(id:) -> Ok([id])
        OneOfGroup(group_id:) ->
          case target_group.listed_creatures(tables:, group: group_id) {
            [] -> Error(Skipped(objective.id, NamesNoCreature(group_id:)))
            listed -> Ok(listed)
          }
      }
      case creature_ids {
        Error(skip) -> [Error(skip)]
        Ok(creature_ids) ->
          list.repeat(creature_ids, list.length(markers))
          |> list.flatten
          |> list.zip(markers, _)
          |> list.map(fn(circle) {
            let #(marker_id, creature_id) = circle
            case creature2.get(tables, Creature2Id(creature_id)) {
              Ok(creature) ->
                Ok(TalkPair(source_id: objective.id, creature:, marker_id:))
              Error(Nil) ->
                Error(Skipped(objective.id, NoCreatureRow(creature_id:)))
            }
          })
      }
    })
    |> partitioned
  #(pairs, list.unique(no_rows))
}

/// A quest a creature receives whose `WorldLocation2IdReceiver` has a WorldLocation2 row, with
/// that circle and the creatures that receive it.
type Receiving =
  #(Quest2, WorldLocation2, List(Creature2))

/// Every `Receiving`, `receivers` being the creatures that receive each quest
/// (`receivers_by_quest`). A placement reads it once and hands it down, since it takes a walk of
/// every creature.
fn quests_with_receivers(
  tables tables: table_store.Tables,
  receivers receivers: Dict(Int, List(Creature2)),
) -> List(Receiving) {
  quest2.all(tables)
  |> list.filter_map(fn(quest) {
    use circle <- result.try(world_location2.get(
      tables:,
      id: WorldLocation2Id(quest.world_location2_id_receiver),
    ))
    use candidates <- result.map(dict.get(receivers, quest.id))
    #(quest, circle, candidates)
  })
}

/// The candidates `hides` does not hide from the player handing the quest in; all of them when
/// it hides every one, since none is then a better choice than another.
fn shown_receivers(
  quest_id quest_id: Int,
  candidates candidates: List(Creature2),
  hides hides: Hides,
) -> List(Creature2) {
  case list.filter(candidates, fn(one) { !hides(quest_id, one) }) {
    [] -> candidates
    shown -> shown
  }
}

/// Whether the player handing the quest of this Quest2 id in cannot see the creature.
type Hides =
  fn(Int, Creature2) -> Bool

/// The `Hides` under which every creature is seen, as the ranks are dealt (`rank_space`).
fn hides_none(_quest_id: Int, _creature: Creature2) -> Bool {
  False
}

/// The (Quest2 id, Creature2 id) of each receiver a player cannot see at the turn-in: its
/// visibility prerequisite fails when only the quest's being achieved is known
/// (`prerequisite.of_achieved_quest`), so a condition the check cannot read, or one that names
/// another quest, hides nothing.
fn hidden_receivers(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
) -> Set(#(Int, Int)) {
  let lookups = prerequisite.lookups_of(tables:)
  list.flat_map(receiving, fn(entry) {
    let #(quest, _, candidates) = entry
    let quest_id = quest.id
    let subject = prerequisite.of_achieved_quest(quest_id:)
    list.filter_map(candidates, fn(creature) {
      use <- bool.guard(
        when: creature.prerequisite_id_visibility == 0,
        return: Error(Nil),
      )
      let id = PrerequisiteId(creature.prerequisite_id_visibility)
      let fails = case prerequisite.load(id:, lookups:) {
        Ok(found) ->
          prerequisite.check_for_visibility(prerequisite: found, subject:)
          == prerequisite.Fails
        // The client fails an id with no row (0x1404a1ca0); any other row the server
        // cannot load is unread, and hides nothing.
        Error(error) -> error == prerequisite.NoPrerequisiteRow(id:)
      }
      case fails {
        True -> Ok(#(quest_id, creature.id))
        False -> Error(Nil)
      }
    })
  })
  |> set.from_list
}

/// `hidden_receivers` as the `Hides` the pairs ask.
fn hides_in(hidden hidden: Set(#(Int, Int))) -> Hides {
  fn(quest_id, creature: Creature2) {
    set.contains(hidden, #(quest_id, creature.id))
  }
}

/// The quests with a receiver circle whose every receiver hides at the turn-in, in quest id
/// order.
fn hidden_receiver_skips(
  receiving receiving: List(Receiving),
  hidden hidden: Set(#(Int, Int)),
) -> List(Skipped) {
  receiving
  |> list.filter_map(fn(entry) {
    let #(quest, _, candidates) = entry
    use <- bool.guard(
      when: !list.all(candidates, fn(candidate) {
        set.contains(hidden, #(quest.id, candidate.id))
      }),
      return: Error(Nil),
    )
    Ok(Skipped(
      quest.id,
      EveryReceiverHides(creature_ids: list.sort(
        list.map(candidates, fn(candidate) { candidate.id }),
        int.compare,
      )),
    ))
  })
  |> list.sort(fn(a, b) { int.compare(a.objective_id, b.objective_id) })
}

/// The creature that stands at the circle each quest's Quest2 `WorldLocation2IdReceiver` names,
/// for each quest a creature receives (Creature2 `questIdReceive`) whose circle has a
/// WorldLocation2 row in a world `circle_in` accepts, with the circle (its marker). A quest has
/// one receiver stand, the one of the creatures that receive it and that `hides` does not hide
/// (all of them when it hides every one) that receives the fewest quests (`receiving_fewest`,
/// the lowest id on a tie), and none when a stored row of any of those is in the circle's world
/// (`stored`): the client names every receiver and has no rule for which
/// stands, so the choice is the server's marked guess. A quest's alternate receiver circles
/// (worldLocation2IdAltReceiver00 to 02) are not read.
fn receiver_pairs(
  receiving receiving: List(Receiving),
  stored stored: Set(#(Int, Int)),
  hides hides: Hides,
  circle_in circle_in: fn(Int) -> Bool,
) -> List(TalkPair) {
  receiving
  |> list.filter_map(fn(entry) {
    let #(quest, circle, candidates) = entry
    let marker_id = quest.world_location2_id_receiver
    use <- bool.guard(when: !circle_in(circle.world_id), return: Error(Nil))
    let shown = shown_receivers(quest_id: quest.id, candidates:, hides:)
    use <- bool.guard(
      when: list.any(shown, fn(candidate) {
        set.contains(stored, #(circle.world_id, candidate.id))
      }),
      return: Error(Nil),
    )
    use fewest <- result.map(receiving_fewest(candidates: shown))
    TalkPair(source_id: quest.id, creature: fewest, marker_id:)
  })
}

/// Every creature the training world's talk, use, choice and receiver pairs name: the
/// objectives' (`objective_pairs`) and the receivers whose circle is in the training world
/// (`receiver_pairs`), and the objectives whose creature has no Creature2 row.
fn talk_pairs(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
  stored stored: Set(#(Int, Int)),
  hides hides: Hides,
) -> #(List(TalkPair), List(Skipped)) {
  let #(objectives, no_rows) = objective_pairs(tables:)
  let receivers =
    receiver_pairs(receiving:, stored:, hides:, circle_in: fn(world_id) {
      world_id == start_place.training_world
    })
  #(list.append(objectives, receivers), no_rows)
}

/// The creature a talk, use or choice objective stands: the data's creature of a type 3 or
/// 12, a choice objective's terminal.
fn stood_creature_id(objective objective: QuestObjective) -> Result(Int, Nil) {
  let kind = objective_kind.of_row(objective)
  case
    objective_kind.talked_creature(kind),
    objective_kind.used_creature(kind)
  {
    Ok(creature), _ | _, Ok(creature) -> Ok(creature.value)
    Error(Nil), Error(Nil) ->
      departures.choice_terminal(objective_id: objective.id)
      |> option.map(fn(terminal) { terminal.value })
      |> option.to_result(Nil)
  }
}

/// The creatures that receive each quest (Creature2 `questIdReceive00` to 24), by quest id.
fn receivers_by_quest(
  tables tables: table_store.Tables,
) -> Dict(Int, List(Creature2)) {
  creature_quest.creatures_by_quest(
    creatures: creature2.all(tables),
    listed: creature_quest.distinct_received_quest_ids,
    held: fn(creature) { creature },
  )
}

/// The candidate that receives the fewest quests, the lowest id on a tie.
fn receiving_fewest(
  candidates candidates: List(Creature2),
) -> Result(Creature2, Nil) {
  let received = fn(creature) {
    list.length(creature_quest.distinct_received_quest_ids(creature))
  }
  candidates
  |> list.sort(fn(a, b) {
    int.compare(received(a), received(b))
    |> order.break_tie(int.compare(a.id, b.id))
  })
  |> list.first
}

/// Every (objective, creature, marker) of the click table's objectives: each creature of
/// the reward pane that the client offers a click on (`activate.offers_click`), at each of
/// the objective's markers, in objective order.
fn pane_pairs(
  tables tables: table_store.Tables,
  clicks clicks: Set(Int),
) -> List(#(Int, Creature2, Int)) {
  quest_objective.all(tables)
  |> list.filter(fn(objective) { set.contains(clicks, objective.id) })
  |> list.flat_map(fn(objective) {
    target_group.listed_creatures(
      tables:,
      group: quest_objective.target_group_id_reward_pane(objective).value,
    )
    |> list.unique
    |> list.filter_map(fn(creature_id) {
      creature2.get(tables, Creature2Id(creature_id))
      |> result.try(fn(row) {
        case activate.offers_click(row:) {
          True -> Ok(row)
          False -> Error(Nil)
        }
      })
    })
    |> list.flat_map(fn(creature) {
      quest_row.marker_ids(objective:)
      |> list.map(fn(marker_id) { #(objective.id, creature, marker_id) })
    })
  })
}

/// Which objectives a creature's link is read for: the click objectives (types 5 and 32,
/// whose use counts), or the collect objectives (type 4) whose item has an Item2 row, whose
/// use gives the item (`collect_source`).
type Reading {
  Clicking
  Collecting
}

/// Every (creature, objective) a creature's link names, over the objectives `reading` reads,
/// in creature order, and the links that name no objective the tables hold (the index counts
/// the quest's filled slots, as `objective.counts` reads it). A link to an objective of
/// another type is no pair and is not reported.
fn linked_objectives(
  tables tables: table_store.Tables,
  reading reading: Reading,
) -> #(List(#(Creature2, QuestObjective)), List(UnreadLink)) {
  let linked =
    creature2.all(tables)
    |> list.filter(fn(creature) { objective_link.has_link(row: creature) })
    |> list.map(fn(creature) {
      let links =
        objective_link.links(tables:, creature_id: Creature2Id(creature.id))
        |> list.map(fn(link) {
          #(link, linked_objective(tables:, reading:, link:))
        })
      let pairs =
        list.filter_map(links, fn(entry) {
          case entry.1 {
            Ok(Ok(objective)) -> Ok(objective)
            Ok(Error(Nil)) | Error(_) -> Error(Nil)
          }
        })
        |> list.unique
        |> list.map(fn(objective) { #(creature, objective) })
      let unread =
        list.filter_map(links, fn(entry) {
          let #(#(quest_id, index), read) = entry
          case read {
            Error(why) ->
              Ok(UnreadLink(creature_id: creature.id, quest_id:, index:, why:))
            Ok(_) -> Error(Nil)
          }
        })
      #(pairs, unread)
    })
  #(
    list.flat_map(linked, fn(entry) { entry.0 }),
    list.flat_map(linked, fn(entry) { entry.1 }),
  )
}

/// Every (objective, creature, marker) the links of `linked_objectives` and the objectives'
/// markers name.
fn marked_pairs(
  linked linked: List(#(Creature2, QuestObjective)),
) -> List(#(Int, Creature2, Int)) {
  list.flat_map(linked, fn(pair) {
    let #(creature, objective) = pair
    quest_row.marker_ids(objective:)
    |> list.map(fn(marker_id) { #(objective.id, creature, marker_id) })
  })
}

/// Every (objective, creature, marker) a creature's link names over the click objectives, and
/// the links that name no objective the tables hold.
fn click_pairs(
  tables tables: table_store.Tables,
) -> #(List(#(Int, Creature2, Int)), List(UnreadLink)) {
  let #(linked, unread_links) = linked_objectives(tables:, reading: Clicking)
  #(marked_pairs(linked:), unread_links)
}

/// The objective at the index of the quest when `reading` reads its type, `Error(Nil)`
/// inside when the objective is of another type, and why the tables name none.
fn linked_objective(
  tables tables: table_store.Tables,
  reading reading: Reading,
  link link: #(Int, Int),
) -> Result(Result(QuestObjective, Nil), LinkWhy) {
  let #(quest_id, index) = link
  use quest <- result.try(
    quest_row.quest_of(tables:, id: quest_id)
    |> result.map_error(fn(error) {
      case error {
        quest_row.NoQuestRow -> NoQuestRow
        quest_row.NoObjectiveRow(objective_id:) -> NoObjectiveRow(objective_id:)
      }
    }),
  )
  // `list.drop` with a negative count keeps the whole list.
  use objective <- result.try(
    case index < 0 {
      True -> Error(Nil)
      False -> list.drop(quest.objectives, index) |> list.first
    }
    |> result.replace_error(NoObjectiveAtIndex),
  )
  case reads(tables:, reading:, kind: objective.kind) {
    False -> Ok(Error(Nil))
    True ->
      quest_objective.get(tables:, id: QuestObjectiveId(objective.objective_id))
      |> result.replace_error(NoObjectiveRow(
        objective_id: objective.objective_id,
      ))
      |> result.map(Ok)
  }
}

/// Whether `reading` reads an objective of this kind: a click objective, or a collect
/// objective whose item has an Item2 row (one without it gives nothing: `collect_source`).
fn reads(
  tables tables: table_store.Tables,
  reading reading: Reading,
  kind kind: objective_kind.Kind,
) -> Bool {
  case reading {
    Clicking -> objective_kind.is_linked_use(kind)
    Collecting ->
      case objective_kind.collected_item(kind) {
        Ok(item_id) -> result.is_ok(item2.get(tables:, id: item_id))
        Error(Nil) -> False
      }
  }
}

/// The (creature, marker) pairs the stored rows serve: each row serves the nearest
/// marker of its creature's wants in its own world, in (x, z), the lower marker id
/// on a tie.
fn served_by(
  stored stored: List(Row),
  wants wants: List(Want),
) -> Set(#(Int, Int)) {
  let by_creature = list.group(wants, fn(want) { want.creature.id })
  list.filter_map(stored, fn(row) {
    use held <- result.try(dict.get(by_creature, row.creature_id))
    use want <- result.map(
      nearest(row:, candidates: held, circle: fn(want) { want.marker.row }),
    )
    #(row.creature_id, want.marker_id)
  })
  |> set.from_list
}

/// The square of the distance between two points on the ground, as (x, z), height left out, for
/// a stored row or a circle that is no `Place` (`start_place.squared_ground_distance` for two
/// places).
fn squared_gap(one: #(Float, Float), other: #(Float, Float)) -> Float {
  let dx = one.0 -. other.0
  let dz = one.1 -. other.1
  dx *. dx +. dz *. dz
}

/// A circle's centre on the ground, as `squared_gap` takes it.
fn centre(circle circle: WorldLocation2) -> #(Float, Float) {
  #(circle.position0, circle.position2)
}

/// Of `candidates`, the one whose `circle` is in the row's world and nearest it in (x, z), the
/// lowest WorldLocation2 id first so that a tie keeps it.
fn nearest(
  row row: Row,
  candidates candidates: List(a),
  circle circle: fn(a) -> WorldLocation2,
) -> Result(a, Nil) {
  let distance = fn(candidate) {
    squared_gap(#(row.x, row.z), centre(circle: circle(candidate)))
  }
  candidates
  |> list.filter(fn(candidate) { circle(candidate).world_id == row.world_id })
  |> list.sort(fn(a, b) { int.compare(circle(a).id, circle(b).id) })
  |> list.fold(Error(Nil), fn(best, candidate) {
    case best {
      Ok(held) ->
        case distance(candidate) <. distance(held) {
          True -> Ok(candidate)
          False -> best
        }
      Error(Nil) -> Ok(candidate)
    }
  })
}

/// The wants, sorted, with each (creature, marker) once: two objectives that name the
/// same pair place one row.
fn once_each(wants wants: List(Want)) -> List(Want) {
  list.fold(wants, #([], set.new()), fn(state, want) {
    let #(kept, seen) = state
    let key = #(want.creature.id, want.marker_id)
    case set.contains(seen, key) {
      True -> state
      False -> #([want, ..kept], set.insert(seen, key))
    }
  }).0
  |> list.reverse
}

/// Whether the server starts the unit type the creature stands as (`spawn.paired_unit_type`).
fn is_started(creature creature: Creature2) -> Bool {
  spawn.starts_entity_type(entity_type: spawn.paired_unit_type(creature:))
}

/// Why a creature the server does not start is left out.
fn not_started(creature creature: Creature2) -> Why {
  NotStarted(
    creature_id: creature.id,
    unit_type: spawn.paired_unit_type(creature:),
  )
}

/// What the objective asks for and what is wrong with it. An objective with no
/// marker asks for nothing and is not reported: it is no pair. With `kinds` of `None` no
/// creature is left out as a turret with no kind.
fn plan(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  kinds kinds: Option(Kinds),
  objective objective: QuestObjective,
  named named: objective_kind.PlacedTarget,
) -> #(option.Option(Job), List(Skipped)) {
  let marker_ids = quest_row.marker_ids(objective:)
  case marker_ids {
    [] -> #(None, [])
    _ -> {
      let creature_ids = target_group.placed_creatures(tables:, placed: named)
      let no_group = case creature_ids {
        [] -> [
          Skipped(
            objective.id,
            NamesNoCreature(group_id: case named {
              objective_kind.GroupOf(target_group_id:) -> target_group_id.value
              objective_kind.OneCreature(..) -> objective.data
            }),
          ),
        ]
        _ -> []
      }
      let #(found, rowless) =
        list.map(creature_ids, fn(creature_id) {
          creature2.get(tables, Creature2Id(creature_id))
          |> result.replace_error(creature_id)
        })
        |> partitioned
      let #(rows, kindless) =
        list.partition(found, fn(creature) {
          !is_unrun_turret(creature:, kinds:)
        })
      let no_rows =
        list.append(
          list.map(rowless, fn(creature_id) {
            Skipped(objective.id, NoCreatureRow(creature_id:))
          }),
          list.map(kindless, fn(creature) {
            Skipped(objective.id, TurretHasNoKind(creature_id: creature.id))
          }),
        )
      let #(markers, marker_skips) =
        list.map(marker_ids, fn(marker_id) {
          marker_of(tables:, worlds:, marker_id:)
          |> result.map_error(fn(why) { Skipped(objective.id, why) })
        })
        |> partitioned
      let job = case rows, markers {
        [], _ | _, [] -> None
        _, _ ->
          option.Some(Job(
            objective_id: objective.id,
            creatures: rows,
            markers:,
            count: objective.count,
          ))
      }
      #(job, list.flatten([no_group, no_rows, marker_skips]))
    }
  }
}

/// The values and the errors of the results, each in the order given
/// (`result.partition` reverses them).
fn partitioned(results results: List(Result(a, e))) -> #(List(a), List(e)) {
  let #(values, errors) = result.partition(results)
  #(list.reverse(values), list.reverse(errors))
}

/// The worlds that hold a stored row, but for the Skyplot (`off_the_plots`): the ones an
/// objective's creatures are placed in, the beyond stands aside (`beyond_worlds`). A hidden
/// cave's pad is a way between two places and not a creature of its world, so it makes no
/// world served.
fn served_worlds(stored stored: List(Row)) -> Set(Int) {
  list.filter(stored, fn(row) { row.creature_id != spawn.cave_pad_creature })
  |> list.map(fn(row) { row.world_id })
  |> set.from_list
  |> off_the_plots
}

/// These worlds without the Skyplot, whose maps are the players' plots: what stands on a plot
/// comes from what its owner built, so a placement by the client's markers there would stand the
/// same creatures on every plot. It is the one world the server gives a residence a map in
/// (genesis_prime/character/residence/residence_map).
fn off_the_plots(worlds: Set(Int)) -> Set(Int) {
  set.delete(worlds, start_place.skyplot_world)
}

/// The marker, or why it cannot hold a creature: no row, or a world that is not served
/// (`served_worlds`; a row in world 0 is none either, and no stored spawn is in it).
fn marker_of(
  tables tables: table_store.Tables,
  worlds worlds: Set(Int),
  marker_id marker_id: Int,
) -> Result(Marker, Why) {
  use row <- result.try(
    world_location2.get(tables:, id: WorldLocation2Id(marker_id))
    |> result.replace_error(NoMarkerRow(marker_id:)),
  )
  let no_spawns = NoSpawnsInWorld(marker_id:, world_id: row.world_id)
  use <- bool.guard(
    when: !set.contains(worlds, row.world_id),
    return: Error(no_spawns),
  )
  use place <- result.try(
    start_place.of_row(row:) |> result.replace_error(no_spawns),
  )
  Ok(Marker(row:, place:))
}

/// Whether the creature's row makes it a turret (`creature_unit_type.of_creation_type`) the
/// server has no kind for: it would stand as a static object, not fight. Never when there
/// are no `kinds` to ask.
fn is_unrun_turret(
  creature creature: Creature2,
  kinds kinds: Option(Kinds),
) -> Bool {
  case
    creature_unit_type.of_creation_type(
      creation_type: creature.creation_type_enum,
    ),
    kinds
  {
    Turret, Some(kinds) -> !dict.has_key(kinds.by_creature, creature.id)
    Turret, None | NonPlayer, _ | Harvest, _ | Destructible, _ -> False
  }
}

/// The (world, creature) pairs a stored spawn that starts as a creature stands (a
/// non-player row, or a turret row whose creature has a kind of its own: `spawn.select`).
/// A stored row that is a static object stands no creature, so it holds none.
pub fn held_by(
  stored stored: List(Row),
  kinds kinds: Kinds,
) -> Set(#(Int, Int)) {
  list.filter(stored, fn(row) {
    result.is_ok(spawn.creature_unit_type_of(kinds:, row:))
  })
  |> list.map(fn(row) { #(row.world_id, row.creature_id) })
  |> set.from_list
}

/// The (world, creature) pairs of no stored spawn that count for a goal a stored creature of
/// the world counts for (`dungeon_event.goal_creatures`), each with that creature.
fn goal_doubles(
  tables tables: table_store.Tables,
  held held: Set(#(Int, Int)),
) -> Dict(#(Int, Int), Int) {
  list.flat_map(dungeon_event.goal_creatures(tables:), fn(goal) {
    let #(world_id, creatures) = goal
    let #(stored, others) =
      list.partition(creatures, fn(id) { set.contains(held, #(world_id, id)) })
    case stored {
      [] -> []
      [first, ..] -> list.map(others, fn(id) { #(#(world_id, id), first) })
    }
  })
  |> dict.from_list
}

/// The job's creatures that a stored creature of the same goal leaves out, in each world
/// where no stored creature is the job's own: there nothing stands for its objective.
fn doubles_left_out(
  job job: Job,
  held held: Set(#(Int, Int)),
  doubles doubles: Dict(#(Int, Int), Int),
) -> List(Skipped) {
  use #(world_id, _) <- list.flat_map(markers_by_world(job:))
  let is_served =
    list.any(job.creatures, fn(creature) {
      set.contains(held, #(world_id, creature.id))
    })
  use <- bool.guard(when: is_served, return: [])
  use creature <- list.filter_map(job.creatures)
  use stored_id <- result.map(dict.get(doubles, #(world_id, creature.id)))
  Skipped(
    job.objective_id,
    GoalCreatureStored(creature_id: creature.id, stored_id:, world_id:),
  )
}

/// The (world, creature) pairs a stored spawn has that the selection starts, as a creature or
/// as a static object (`spawn.starts_entity_type`): a creature the world database stands as a
/// static object (a departures terminal, unit type 32) is there as the client draws it, so
/// `held_by`, which counts only the rows that start as creatures, is not the test of whether a
/// talk, use, choice or receiver creature needs a stand. A row of an entity type the selection
/// does not start stands nothing, so it serves no step.
fn stored_creatures(stored stored: List(Row)) -> Set(#(Int, Int)) {
  list.filter(stored, fn(row) {
    spawn.starts_entity_type(entity_type: row.entity_type)
  })
  |> list.map(fn(row) { #(row.world_id, row.creature_id) })
  |> set.from_list
}

/// The markers of the job in each world they are in, worlds in the order their markers
/// first show them and each world's markers in column order.
fn markers_by_world(job job: Job) -> List(#(Int, List(Marker))) {
  job.markers
  |> list.map(fn(marker) { marker.row.world_id })
  |> list.unique
  |> list.map(fn(world_id) {
    #(
      world_id,
      list.filter(job.markers, fn(marker) { marker.row.world_id == world_id }),
    )
  })
}

/// The (world, creature) pairs of the job's creatures that are no NonPlayer
/// (`CreationTypeEnum` not 0) and that a stored spawn of the world stands, as a static object
/// too. A kill table row counts the kill of a NonPlayer, so such a creature of its pane is the
/// object the world database stands, not a second unit to fight.
fn stored_objects(
  job job: Job,
  stored stored: Set(#(Int, Int)),
) -> Set(#(Int, Int)) {
  let others =
    job.creatures
    |> list.filter(fn(creature) {
      creation_type.kind_of(creature.creation_type_enum)
      != creation_type.NonPlayer
    })
    |> list.map(fn(creature) { creature.id })
    |> set.from_list
  set.filter(stored, fn(pair) { set.contains(others, pair.1) })
}

/// The stands of one job, world by world.
fn stands_of(job job: Job, held held: Set(#(Int, Int))) -> List(Stand) {
  list.flat_map(markers_by_world(job:), fn(world) {
    let #(world_id, markers) = world
    let creatures =
      list.filter(job.creatures, fn(creature) {
        !set.contains(held, #(world_id, creature.id))
      })
    stands_in_world(creatures:, markers:, count: job.count)
  })
}

/// How many of `count` the marker at `index` of `markers` markers is dealt, the count
/// going to the markers one at a time.
fn slots_of(count count: Int, markers markers: Int, index index: Int) -> Int {
  count
  / markers
  + case index < count % markers {
    True -> 1
    False -> 0
  }
}

/// The stands of one world: the count dealt to the markers one at a time, and the
/// creatures to the places in that order, cycling. A marker dealt none has no stand.
fn stands_in_world(
  creatures creatures: List(Creature2),
  markers markers: List(Marker),
  count count: Int,
) -> List(Stand) {
  let creature_count = list.length(creatures)
  let marker_count = list.length(markers)
  let by_turn =
    dict.from_list(
      list.index_map(creatures, fn(creature, turn) { #(turn, creature) }),
    )
  case creature_count, marker_count {
    0, _ | _, 0 -> []
    _, _ ->
      list.index_map(markers, fn(marker, index) {
        let slots = slots_of(count:, markers: marker_count, index:)
        let dealt =
          list.repeat(Nil, slots)
          |> list.index_map(fn(_, slot) { slot })
          |> list.filter_map(fn(slot) {
            // The place the count's dealing gives this slot: marker `index` is
            // dealt places index, index + markers, index + 2 markers, ...
            let turn = index + slot * marker_count
            dict.get(by_turn, turn % creature_count)
          })
        Stand(marker:, creatures: dealt)
      })
      |> list.filter(fn(stand) { stand.creatures != [] })
  }
}

/// How far above a unit the client's ground reaches to lift it: a unit at most this
/// far below the ground is lifted onto it (`unit.ground_lift`).
const ground_lift_reach = 2.0

/// The places of the slots of the marker's ring (`ring_points`), one for each occupant
/// in slot order: the marker's own place for one occupant, else a point of its ring, facing
/// the centre.
/// Positions and the facing are 32-bit floats, as a row's are. Every slot, the single
/// centre one included, stands at the ground read at its point when the marker's centre
/// stands on the ground (the marker's height within the client's lift of the ground read
/// at its centre) and the ground has a read at the point; any other slot keeps the
/// marker's height.
fn ring_places(
  marker marker: Marker,
  ring ring: Ring,
  grounds grounds: Dict(Int, Ground),
) -> List(Place) {
  let centre = marker.place
  let Ring(occupants:, radius:, standing:) = ring
  let slots = case standing {
    0 -> ring_points(marker_radius: radius, occupants:)
    _ -> outer_points(marker_radius: radius, standing:, occupants:)
  }
  let alone = standing == 0 && list.length(occupants) == 1
  list.map(slots, fn(slot) {
    let RingSlot(angle:, reach:) = slot
    case alone {
      True ->
        start_place.moved(
          place: centre,
          x: start_place.x(centre),
          y: ring_height(
            marker:,
            radius:,
            slot_x: start_place.x(centre),
            slot_z: start_place.z(centre),
            grounds:,
          ),
          z: start_place.z(centre),
        )
      False -> {
        let slot_x =
          float32.rounded(start_place.x(centre) +. reach *. maths.cos(angle))
        let slot_z =
          float32.rounded(start_place.z(centre) +. reach *. maths.sin(angle))
        start_place.moved(
          place: centre,
          x: slot_x,
          y: ring_height(marker:, radius:, slot_x:, slot_z:, grounds:),
          z: slot_z,
        )
        |> start_place.turned(
          // The unit faces (-sin yaw, -cos yaw) in (x, z): towards the centre, from
          // the circle's point at `angle`, that is (-cos angle, -sin angle).
          facing: Facing(
            yaw: float32.rounded(maths.atan2(maths.cos(angle), maths.sin(angle))),
            pitch: 0.0,
            roll: 0.0,
          ),
        )
      }
    }
  })
}

/// The height a ring slot at (`slot_x`, `slot_z`) stands at: the ground read there
/// when the marker's centre stands on the ground and the read is within the ring's
/// band of the marker's height (the ring's radius plus the client's lift: the ground
/// of a slope no steeper than 45 degrees from the centre, a server choice), else the
/// marker's height. A read outside the band is a pit, a cliff or terrain under props.
fn ring_height(
  marker marker: Marker,
  radius radius: Float,
  slot_x slot_x: Float,
  slot_z slot_z: Float,
  grounds grounds: Dict(Int, Ground),
) -> Float {
  let centre = marker.place
  let marker_height = start_place.y(centre)
  let band = radius /. 2.0 +. ground_lift_reach
  let on_the_ground = {
    use ground <- result.try(
      dict.get(grounds, marker.row.world_id)
      |> result.replace_error(Nil),
    )
    use under_centre <- result.try(
      terrain.height_at(
        ground:,
        x: start_place.x(centre),
        z: start_place.z(centre),
      )
      |> result.replace_error(Nil),
    )
    use <- bool.guard(
      when: float.absolute_value(marker_height -. under_centre)
        >. ground_lift_reach,
      return: Error(Nil),
    )
    use under_slot <- result.try(
      terrain.height_at(ground:, x: slot_x, z: slot_z)
      |> result.replace_error(Nil),
    )
    case float.absolute_value(under_slot -. marker_height) <=. band {
      True -> Ok(under_slot)
      False -> Error(Nil)
    }
  }
  case on_the_ground {
    Ok(height) -> float32.rounded(height)
    Error(Nil) -> marker_height
  }
}

/// The sentence for the log that says what a skipped pair lacked.
fn describe(noun noun: String, skipped skipped: Skipped) -> String {
  let objective = noun <> " " <> int.to_string(skipped.objective_id)
  case skipped.why {
    NoCreatureRow(creature_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which the client's table has no row of"
    NamesNoCreature(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " lists no creature"
    NoMarkerRow(marker_id:) ->
      objective
      <> "'s marker "
      <> int.to_string(marker_id)
      <> " has no WorldLocation2 row"
    NoSpawnsInWorld(marker_id:, world_id:) ->
      objective
      <> "'s marker "
      <> int.to_string(marker_id)
      <> " is in World "
      <> int.to_string(world_id)
      <> case world_id == start_place.skyplot_world {
        True -> ", the Skyplot, where the server places no objective's creature"
        False -> ", where the server holds no stored spawn"
      }
    TurretHasNoKind(creature_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", a turret the server has no creature_kind row of"
    NotStarted(creature_id:, unit_type:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which stands as unit type "
      <> int.to_string(unit_type)
      <> ", one the server does not start"
    GoalCreatureStored(creature_id:, stored_id:, world_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which counts for the dungeon goal that Creature2 "
      <> int.to_string(stored_id)
      <> ", stored in World "
      <> int.to_string(world_id)
      <> ", counts for"
    CountOverIndexes(count:) ->
      objective
      <> " counts "
      <> int.to_string(count)
      <> " units, more than the "
      <> int.to_string(quest_row.mask_bits)
      <> " checklist indexes of a mask"
    GroupNotCreatureList(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " is no list of creatures"
    TestGroup(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " is the client's group of test and placeholder creatures"
    EveryReceiverHides(creature_ids:) ->
      "Quest2 "
      <> int.to_string(skipped.objective_id)
      <> ": every creature that receives it ("
      <> string.join(list.map(creature_ids, int.to_string), ", ")
      <> ") is hidden once it is achieved"
  }
}

/// The sentence for the log that says what a creature's link to an objective lacked.
fn describe_link(link link: UnreadLink) -> String {
  let from =
    "click link of Creature2 "
    <> int.to_string(link.creature_id)
    <> " to Quest2 "
    <> int.to_string(link.quest_id)
    <> " index "
    <> int.to_string(link.index)
  case link.why {
    NoQuestRow -> from <> ": the client's table has no row of the quest"
    NoObjectiveAtIndex -> from <> ": the quest has no objective at the index"
    NoObjectiveRow(objective_id:) ->
      from
      <> ": the quest names QuestObjective "
      <> int.to_string(objective_id)
      <> ", which the client's table has no row of"
  }
}

/// The lines the start logs of a placement: how many creatures it placed for the
/// kill objectives, then each kill pair it skipped, then the same for the click
/// objectives.
pub fn report(placed placed: Placed) -> List(String) {
  list.flatten([
    [
      "kill objectives: placed "
      <> int.to_string(list.length(placed.rows))
      <> " creatures with no stored spawn in their marker's world, skipped "
      <> int.to_string(list.length(placed.skipped))
      <> " pairs",
    ],
    list.map(placed.skipped, fn(skipped) {
      describe(noun: "kill objective", skipped:)
    }),
    [
      "click objectives: placed "
      <> int.to_string(list.length(placed.click_rows))
      <> " creatures with no stored spawn at their marker, skipped "
      <> int.to_string(list.length(placed.click_skipped))
      <> " pairs and "
      <> int.to_string(list.length(placed.unread_links))
      <> " links that name no objective",
    ],
    list.map(placed.click_skipped, fn(skipped) {
      describe(noun: "click objective", skipped:)
    }),
    list.map(placed.unread_links, fn(link) { describe_link(link:) }),
    [
      "talk, use, choice and receiver stands: placed "
      <> int.to_string(list.length(placed.stand_rows))
      <> " creatures with no stored spawn in their marker's world, skipped "
      <> int.to_string(list.length(placed.stand_skipped))
      <> " pairs",
    ],
    list.map(placed.stand_skipped, fn(skipped) {
      describe(
        noun: "talk, use or choice (QuestObjective) or receiver (Quest2) stand",
        skipped:,
      )
    }),
    [
      "checklist objectives: placed "
      <> int.to_string(list.length(placed.checklist_rows))
      <> " creatures with no stored spawn of their group, skipped "
      <> int.to_string(list.length(placed.checklist_skipped))
      <> " pairs",
    ],
    list.map(placed.checklist_skipped, fn(skipped) {
      describe(noun: "checklist objective", skipped:)
    }),
  ])
}

/// The selection's refusals with those of placed rows named as such: a refusal
/// of a row whose id is one this placement gave names the table
/// "kill objective placement" or "click target placement" and the creature, the
/// world and the id, since no database holds a placed row's id. The others are
/// kept. Pass only the selection's own refusals, whose numbered rows are the spawn
/// rows.
pub fn labelled(
  refusals refusals: List(Refusal),
  placed placed: Placed,
) -> List(Refusal) {
  let by_number =
    list.append(
      list.map(placed.rows, fn(row) {
        #(number_of(row:), #("kill objective placement", row))
      }),
      list.map(placed.click_rows, fn(row) {
        #(number_of(row:), #("click target placement", row))
      }),
    )
    |> list.append(
      list.map(placed.stand_rows, fn(row) {
        #(number_of(row:), #("talk, use, choice and receiver placement", row))
      }),
    )
    |> list.append(
      list.map(placed.checklist_rows, fn(row) {
        #(number_of(row:), #("checklist unit placement", row))
      }),
    )
    |> dict.from_list
  list.map(refusals, fn(refused) {
    case refused.row {
      refusal.RowId(id:) ->
        case dict.get(by_number, id) {
          Ok(#(table, row)) ->
            refusal.Refusal(
              ..refused,
              table:,
              row: refusal.RowName(
                name: "Creature2 "
                <> int.to_string(row.creature_id)
                <> " placed in World "
                <> int.to_string(row.world_id)
                <> " as spawn id "
                <> int.to_string(id),
              ),
            )
          Error(Nil) -> refused
        }
      refusal.RowName(..) -> refused
    }
  })
}

fn number_of(row row: Row) -> Int {
  let SpawnId(number) = row.id
  number
}

/// What the placement leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Objective creature placement",
      missing: "where a talk, use or choice step's creature stands outside the training world (World 3460): the client reads the step's circle as a marker only (records QuestObjective.worldLocationsIdIndicator, QuestObjective.type.3.marker, QuestObjective.type.12.marker and QuestObjective.type.23.marker), so the creature stands at the circle's centre, or on a ring at half the radius when several units stand there (a guess; 618 stands, 323 of them in worlds that hold no stored spawn), no retail record checks the places, and a choice step that no terminal names spreads the creatures of its group one to a circle in the circle's order, so a group's creatures past its last circle stand nowhere (50 objectives, 100 creatures)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of the checklist steps (types 14, 18 and 10 with a group) that name no circle: 47 type 14 objectives with a creature-list group and no stored spawn of it have no circle, and 10 more have circles only through their QuestDirection and no indicator circle of their own; nothing is placed for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives 2889, 2901, 7207 and 7355, which count 40, 40, 500 and 99 units, more than the 32 checklist indexes of a mask: nothing is placed for them; only the done flag of 0x35f or a move of the quest by 0x35c would complete one, which the server does not do for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives with a circle whose group or creature cannot be placed: the union groups of 8222, 10011 and 10076 and the creature-set (type 9) groups of 8895, 11515 and 11516 list no creature; the groups of 5316 and 10392 have no row; the creatures of 1915 and 3673 have no Creature2 row; TargetGroup 1 of 16257 holds the client's test and placeholder creatures, and whether its real target is TargetGroup 8312 (Creature2 52465) is unknown; and 18310 and 18329 stand on the Skyplot, a plot's world",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives that their stored spawns cannot finish: the stored units of 16144 and 16152 are in another world than their circle, and 14435 has 4 of its 5 units stored and neither a circle nor a QuestDirection; nothing is placed for them; and a stored unit counts towards a checklist's units even when its own visibility prerequisite hides it while the objective is open, so none is placed in its stead (how many this leaves short is unmeasured)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "where the units a checklist short of stored units misses stand (21 units of 8 objectives): at the places of its QuestDirection that no stored unit is within the radius of or nearest to, or on its circle's ring where it has none, outside what stands there already, taken first from the creatures of its group with no stored unit (guesses); objective 18202 counts a unit only at its places (record QuestObjective.21294.places) and 3 of its 4 stored units stand 1 to 4 m outside their 1 m places, so with its 2 missing units stood it still falls short",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "whether a receiver is hidden at the turn-in is judged knowing only that the quest is achieved, so a visibility prerequisite that names another quest or anything else of the player hides nothing (a guess); the receivers of quests 5653, 5941, 5952, 6263, 6955 and 8967 all hide then, and what retail showed there is unknown: nothing else is stood",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "a click on a placed checklist unit whose creature has no activate spell and no quest link, so the client offers none and sends nothing: objectives 6540 and 14176 (type 14) wait for the action bar sets 320 (spell 36177) and 365 (spell 41003), which the server does not send (record ActionBarShortcutSet.quest_sets), and which spell or item of the client credits 7038, 16337, 16476 and 19132 (type 10) is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "where a checklist step's units stand: the client reads an objective's circle for display only (record QuestObjective.worldLocationsIdIndicator), so the 724 units of 165 objectives stand on their circle's ring, at half its radius and at most 50 m from its centre, the units of a group taking its creatures in turn and the count dealt to the circles one at a time (guesses); the cap also draws in the other units at a circle that stands checklist units. Objectives 9730 and 10099, which count a unit at a place of their QuestDirection (record QuestObjective.21294.places), stand theirs at those places instead: one unit at the centre of each of the seven places (WorldLocation2 52820 to 52826) for a count of five (a guess: which places stood a unit in retail is unknown)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the creatures of the 3 objectives the placement would stand on a plot by their marker: QuestObjective 13100 (10 Obstructive Fyrre Trees, Creature2 34356) and 13821 (6 Rootbrute Squatters, 36245) of Quest2 7115, and 18411 (the four reset buttons of the Corrupted Laboratory, 63434, 63436, 63437 and 63443) of Quest2 9585: the server does not know which plot has the quest or the building, so it places none of them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the receivers of the 744 quests whose receiver circle is in one of the 30 worlds that hold no stored spawn: no creature stands there, because the placement serves only a world that holds a stored spawn, and each is listed at the start (`NoSpawnsInWorld`)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the receivers of the 644 quests that a creature receives and that name no receiver circle (`WorldLocation2IdReceiver` 0): the client's tables hold no place for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "an alternate receiver circle (Quest2 `WorldLocation2IdAltReceiver00` to 02, 22 quests): the receiver stands only at the circle `WorldLocation2IdReceiver` names, in one world; the turn-in rule checks no circle, and whether retail put the receiver at the alternate circle too is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "which of the creatures that receive one quest stands at its receiver circle when no stored row of any of them is in the circle's world (77 quests, 36 of them placed and the other 41 in a world that holds no stored spawn): the client names them all and has no rule, so the one that receives the fewest quests stands, the lowest id on a tie (a guess, Quest2 10523's 74863 over 74861)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground under a receiver, step stand or checklist unit whose square has no area file in the client's index (38 stands in 27 squares, in worlds that hold no stored spawn, and 93 checklist units, all those of Worlds 790, 1064 and 1629): the extractor (`scripts/data/terrain_extract.py`) takes the squares each circle's disc reaches, the circle's radius plus 32 m (a guess), and the client holds no ground file there, so these read no ground: each stands at the circle's own height, which may be off the ground the client draws",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the floor under a receiver inside a building: the height read is the terrain's only, so a receiver whose circle is more than the client's 2 m lift off the terrain stands at the circle's own height",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "Artemis Zin 74861 stands at the centre of receiver row 51743 (WorldLocation2), where the client's tables put the receivers of Quest2 10540 and 10541, at the same point as the stored Dorian Walker 73491; both factions see both creatures, and whether retail put them at one point is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground under the ring of a marker whose centre is not on the ground (more than the client's 2 m lift off the ground read: an interior, a cave, a prop) or has no ground read: its creatures stand at the marker's height, which may be off the ground the client draws (298 of the 3,699 placed rows have no read at their place, 123 of them checklist units; of the 877 receiver and step stands outside World 3460, 106 have no read at their place, among them 2 in World 51, 4 in World 1061, 1 in World 1232 and 98 of the 323 in worlds that hold no stored spawn)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the least gap of 1 m between units of one creature (`least_gap`): the client has no rule, and retail has same-creature siblings within 1 m (260 of 15,671 stored rows, 5th percentile gap 1.7 m); a creature stands once for the receiver circles of one world that lie within one circle's radius of each other, at the smaller circle's centre, so the two circles of Creature2 26071 in World 1387 that are 0.016 m apart (WorldLocation2 19369 and 19614) stand it once, and no two placed rows of one creature in one world stand within 1 m; the ring widens for the most units of one creature only, and it outgrows its circle at the five radius-1 markers that stand a crowd: WorldLocation2 18112 and 44702 (10 units of one creature, ring radius 1.62 m), 32779 and 38258 (8 checklist units of one creature, 1.31 m) and 33429 (16 checklist units of Creature2 41696, 2.56 m), so every creature on such a ring stands outside the circle",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground at a ring slot that has no ground read (a hole cell, a chunk with no layer) or whose ground is farther from the marker's height than the ring's radius plus 2: the creature stands at the marker's height, which may be off the ground the client draws",
    ),
  ]
}
