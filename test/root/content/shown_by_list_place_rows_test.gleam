//// The units judged by a place on a quest's list (the Timed Explosives of quests 7898 and
//// 8042, the arrows beside the Flank Points of 7664 and 8054, and the sample tubes in the
//// refrigerators of 8025 and 8848) over this server's stored places. Expected values come
//// from these places.
//// - `priv/places/grimvault.sql` stores 16 units of Creature2 39841, the Timed Explosive
////   Marker, and 16 of Creature2 39904, the Timed Explosive, one of each at each place, 8
////   places in each side's hall.
//// - Goals 14039 and 14540 are checklists over the markers and 14482 and 14541 over the
////   explosives. `Prerequisite 15875` (the marker's visibility) and `15881` (the
////   explosive's) read the unit's own place on those lists (type 94).
//// - It also stores six Flank Points of each side (Creature2 38456 and 40419) and twelve
////   Flank Point Arrows (54696), which no checklist counts. `Prerequisite 24746`, the
////   arrow's, is 14858 or 15998: each passes while the side's goal of quest 7664 or 8054
////   does not count the unit (type 94) and the goal is open (type 43).
//// - `priv/places/crashed_ships.sql` stores 8 Medical Refrigerators and 8 Filled Sample Tubes
////   of each side (Creature2 50989 and 51030 in the Fist, 51176 and 51319 in the
////   Widowmaker), a tube in each refrigerator. Goals 14504 and 15882 are checklists of 6 over
////   the tubes (TargetGroups 7539 and 7554), 16140 and 16136 over the refrigerators (7473 and
////   7553). `Prerequisite 20957` and `22090`, the tubes' visibility: a checklist counts this
////   place of the quest's refrigerators (type 94, comparison 1, value 1) and not of its tubes
////   (type 94, comparison 2, value 0).
//// - Goals 16145 and 16147 are hidden items that name no creature, which the server finishes
////   with the quest (`objective.uncountable_hidden`).
//// - A refrigerator's link is `Creature2.questAnimStateId` with its objective index 1, a
////   tube's with index 0 (`SetAnimStatePrerequisiteState`, `0x14046c4d0`).

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/prerequisite.{Subject}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/activate
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/creature/spawn_support
import shared/quest/prerequisite_support
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/quest_support
import support/settle_support
import tools/owned_test

const marker = 39_841

const explosive = 39_904

const arrow = 54_696

fn of_creature(
  objects: List(StaticObject),
  creature: Int,
) -> List(StaticObject) {
  list.filter(objects, fn(object) {
    object.creature_id == Creature2Id(creature)
  })
}

/// The load of the stored rows of these creatures.
fn stored_of(creatures: List(Int)) -> spawn.Selection {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let selection =
    spawn_support.selected_from_client(
      rows: list.filter(content_support.stored_spawns(database:), fn(row) {
        list.contains(creatures, row.creature_id)
      }),
      vendor_creatures: set.new(),
    )
  assert selection.refusals == [] as "every stored row loads"
  selection
}

/// Whether a player whose quest log is `quests` is shown a unit of World 1061 that a
/// prerequisite gates.
fn shown_to(
  selection selection: spawn.Selection,
  quests quests: QuestView,
) -> fn(StaticObject) -> Bool {
  let assert Ok(gates) = dict.get(selection.visibility, 1061)
    as "World 1061 has gates"
  let hidden =
    visibility.hidden(
      gates:,
      subject: Subject(
        ..prerequisite_support.holding(held: [], second_unit: None),
        quests: Some(quests),
      ),
    )
  fn(one: StaticObject) {
    let assert Some(key) = one.visibility as "the unit has a key"
    !set.contains(hidden, key)
  }
}

pub fn a_marker_and_its_explosive_share_their_list_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection = stored_of([marker, explosive])
  let objects = spawn_support.objects_in(selection)
  let markers = of_creature(objects, marker)
  let explosives = of_creature(objects, explosive)
  assert #(list.length(markers), list.length(explosives)) == #(16, 16)
    as "the 16 pairs"
  let places =
    list.map(markers, fn(one) {
      let assert [pair] =
        list.filter(explosives, fn(other) { other.place == one.place })
        as "one explosive stands where the marker stands"
      let place = one.checklist_index
      assert pair.checklist_index == place
        as "the pair is at one place on the lists"
      assert one.visibility
        == Some(visibility.ListPlace(PrerequisiteId(15_875), place))
        as "the marker is shown by its place"
      assert pair.visibility
        == Some(visibility.ListPlace(PrerequisiteId(15_881), place))
        as "and so is its explosive"
      place
    })
  assert list.sort(places, int.compare)
    == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
    as "each pair has a place of its own"
}

pub fn a_flank_point_arrow_stays_shown_when_a_flank_point_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(7664, 38_456), #(8054, 40_419)], fn(side) {
    let #(quest_id, flank_point) = side
    let selection = stored_of([flank_point, arrow])
    let objects = spawn_support.objects_in(selection)
    let arrows = of_creature(objects, arrow)
    assert list.length(arrows) == 12 as "the arrows of both sides"
    let assert [first] =
      list.filter(of_creature(objects, flank_point), fn(one) {
        one.checklist_index == 0
      })
      as "one Flank Point of the side is at place 0"
    // The tank is used (goal 0) and goal 1 counts the point at place 0.
    let shown =
      shown_to(
        selection:,
        quests: quest_support.view_of(rows: [
          quest_support.active(
            quest_id:,
            state: 1,
            placeholder: 0,
            tracked: False,
            done_mask: 0b1,
            progress: [1, 0b1, 0],
          ),
        ]),
      )
    assert !shown(first) as "the counted point is hidden"
    assert list.all(arrows, shown)
      as "no checklist counts an arrow, so the point's place is none of its own"
  })
}

/// A side's quest for the samples of its ship.
type Samples {
  Samples(quest_id: Int, refrigerator: Int, tube: Int, visibility: Int)
}

const sides = [
  Samples(
    quest_id: 8025,
    refrigerator: 50_989,
    tube: 51_030,
    visibility: 20_957,
  ),
  Samples(
    quest_id: 8848,
    refrigerator: 51_176,
    tube: 51_319,
    visibility: 22_090,
  ),
]

/// The load of a side's stored refrigerators and tubes, and each refrigerator with the tube
/// that stands in it, in the order of their list places.
fn pairs_of(
  side side: Samples,
) -> #(spawn.Selection, List(#(StaticObject, StaticObject))) {
  let selection = stored_of([side.refrigerator, side.tube])
  let objects = spawn_support.objects_in(selection)
  let tubes = of_creature(objects, side.tube)
  let refrigerators =
    of_creature(objects, side.refrigerator)
    |> list.sort(fn(one, other) {
      int.compare(one.checklist_index, other.checklist_index)
    })
  assert #(list.length(refrigerators), list.length(tubes)) == #(8, 8)
    as "the 8 pairs of the ship"
  let pairs =
    list.map(refrigerators, fn(refrigerator) {
      let assert [tube] =
        list.filter(tubes, fn(tube) { tube.place == refrigerator.place })
        as "one tube stands in the refrigerator"
      #(refrigerator, tube)
    })
  #(selection, pairs)
}

/// The log's view of the side's quest with these masks counted for its tubes (objective 0)
/// and its refrigerators (objective 1).
fn counted(
  side side: Samples,
  tubes tubes: Int,
  refrigerators refrigerators: Int,
) -> QuestView {
  quest_support.view_of(rows: [
    quest_support.active(
      quest_id: side.quest_id,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 0,
      progress: [tubes, refrigerators, 0],
    ),
  ])
}

/// The list places of the pairs whose tube the player is shown.
fn shown_tubes(
  selection selection: spawn.Selection,
  pairs pairs: List(#(StaticObject, StaticObject)),
  quests quests: QuestView,
) -> List(Int) {
  let shown = shown_to(selection:, quests:)
  list.filter(pairs, fn(pair) { shown(pair.1) })
  |> list.map(fn(pair) { { pair.1 }.checklist_index })
}

pub fn a_refrigerator_and_its_tube_share_their_list_place_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(sides, fn(side) {
    let #(_, pairs) = pairs_of(side)
    let places =
      list.map(pairs, fn(pair) {
        let #(refrigerator, tube) = pair
        let place = refrigerator.checklist_index
        assert tube.checklist_index == place
          as "the pair is at one place on the lists"
        assert tube.visibility
          == Some(visibility.ListPlace(PrerequisiteId(side.visibility), place))
          as "the tube is shown by its place"
        place
      })
    assert places == [0, 1, 2, 3, 4, 5, 6, 7]
      as "each pair has a place of its own"
  })
  // No tube is left for the server to stand at a ship's door.
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let placed =
    collect.placed_over(
      tables: character_tables.content_tables(),
      stored: content_support.stored_spawns(database:)
        |> list.filter(fn(row) {
          list.contains(
            list.flat_map(sides, fn(side) { [side.refrigerator, side.tube] }),
            row.creature_id,
          )
        }),
    )
  assert list.flatten([
      placed.rows,
      placed.stand_rows,
      placed.click_rows,
      placed.checklist_rows,
    ])
    |> list.filter(fn(row) {
      list.any(sides, fn(side) { row.creature_id == side.tube })
    })
    == []
}

pub fn a_tube_is_shown_once_its_refrigerator_is_opened_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(sides, fn(side) {
    let #(selection, pairs) = pairs_of(side)
    // #(what, the tubes counted, the refrigerators counted, the tubes shown)
    [
      #("no refrigerator opened", 0, 0, []),
      #("the third opened", 0, 0b100, [2]),
      #("its tube taken", 0b100, 0b100, []),
      #("the fourth opened after it", 0b100, 0b1100, [3]),
    ]
    |> list.each(fn(row) {
      let #(what, tubes, refrigerators, shown) = row
      assert shown_tubes(
          selection:,
          pairs:,
          quests: counted(side:, tubes:, refrigerators:),
        )
        == shown
        as what
    })
  })
}

pub fn a_tube_whose_refrigerator_is_shut_is_not_offered_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(sides, fn(side) {
    let #(selection, pairs) = pairs_of(side)
    let places = [0, 1, 2, 3, 4, 5, 6, 7]
    list.each(places, fn(shut) {
      // Every refrigerator but this one is opened.
      let opened = 0xff - int.bitwise_shift_left(1, shut)
      assert shown_tubes(
          selection:,
          pairs:,
          quests: counted(side:, tubes: 0, refrigerators: opened),
        )
        == list.filter(places, fn(place) { place != shut })
        as int.to_string(shut)
    })
  })
}

pub fn six_refrigerators_and_six_tubes_finish_the_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let activations = activate.activations(tables:)
  list.each(sides, fn(side) {
    let #(selection, pairs) = pairs_of(side)
    let scripts =
      objective.ScriptRows(
        ..objective.no_rows(),
        uncountable_hidden: objective.uncountable_hidden(
          tables:,
          standing: set.from_list([side.refrigerator, side.tube]),
          touches: [],
        ),
      )
    // A use of the unit as the server takes one, with the settle after it: its link is open
    // and its use offered, and neither is once it is counted.
    let used = fn(log: quest_log.QuestLog, unit: StaticObject) {
      let creature = unit.creature_id
      let assert Ok(row) = creature2.get(tables:, id: creature)
        as "the tables hold the creature"
      let assert Ok(activate.Planned(..)) =
        dict.get(activations.spells, row.spell4_id_activate00)
        as "the server casts the unit's activate spell"
      let SpawnId(number) = unit.id
      let target = quest_support.unit_of(creature: creature.value)
      let ref = quest_support.unit_ref(unit_id: number)
      let offer = fn(log) {
        let view = quest_log.view(log:)
        #(
          objective_link.of(
            tables:,
            activations:,
            subject: prerequisite_support.holding(held: [], second_unit: None),
            quests: view,
            row:,
            checklist_index: unit.checklist_index,
          ),
          objective.use_targets(view:, tables:, scripts:)(
            target,
            unit.checklist_index,
            ref,
          ),
        )
      }
      assert offer(log) == #(activate.OpenLink, True)
      let advanced =
        objective.advance(
          log:,
          tables:,
          event: objective_event.Used(
            target:,
            checklist_index: unit.checklist_index,
            unit: ref,
            by_item: False,
          ),
          reused: set.new(),
          scripts:,
          now_ms: 0,
        )
      let settled =
        settle_support.settled(
          log: advanced.log,
          tables:,
          items: [],
          place: unit.place,
          arrivals: set.new(),
          rows: scripts,
          held: set.new(),
        )
      assert offer(settled.log) == #(activate.ClosedLink, False)
      objective.Advanced(
        log: settled.log,
        effects: list.append(advanced.effects, settled.effects),
      )
    }
    let achieved = objective.SendState(quest_id: side.quest_id, state: 2)
    let #(log, states) =
      list.map_fold(
        list.take(pairs, 6),
        quest_support.logged(tables:, quest_id: side.quest_id, done: []),
        fn(log, pair) {
          let #(refrigerator, tube) = pair
          let shown = fn(log) {
            shown_to(selection:, quests: quest_log.view(log:))(tube)
          }
          assert !shown(log) as "the tube waits for its refrigerator"
          let opened = used(log, refrigerator).log
          assert shown(opened) as "the opened refrigerator shows its tube"
          let taken = used(opened, tube)
          #(taken.log, list.contains(taken.effects, achieved))
        },
      )
    assert states == [False, False, False, False, False, True]
      as "the sixth tube achieves the quest"
    assert quest_log.open_objectives(
        log:,
        quest: quest_support.quest_of(id: side.quest_id),
      )
      == []
  })
}
