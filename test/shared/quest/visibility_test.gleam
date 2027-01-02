//// The rule that hides a unit whose visibility prerequisite fails
//// (`genesis_prime/shared/quest/visibility`). Expected values come from these places:
//// - `Creature2.prerequisiteIdVisibility`: the client never tests the column; it removes a
////   unit only on the server's 0x355 or a 0x262 flag of 128, so the server decides, and a
////   prerequisite that passes, one the server does not read and none (0) show the unit.
//// - `Prerequisite 41803` (`table_rows -- Prerequisite 41803`): flags 1 (OR), type 43
////   comparison 1 on quest 10527 value 3 or on quest 10532 value 3 (objective index 3,
////   open: in the active list, not done, reachable). Quest 10527's objective 3 is
////   QuestObjective 21323 (flags 3: it waits for the earlier objectives without flag 0x20,
////   which are 21321 and 21324 at indexes 0 and 2, so a done mask of 0b101 opens it).
//// - `Prerequisite 36456` and `36463` (`table_rows -- Prerequisite 36456 36463`), which
////   Fragment Zero's eggs (Creature2 68811, 68812) and its found Captain Hugo (67961) name
////   as their visibility: type 118, the status of a public event objective
////   (`Prerequisite.prerequisiteTypeId.118`); 1 is open and 2 done.
//// - `Prerequisite 15881` (`table_rows -- Prerequisite 15881 15634 15880`), the visibility
////   of Creature2 39904, the Timed Explosive: flags 1 (OR) over 15634 (quest 7898) and
////   15880 (quest 8042), each of which asks that goal 1 does not count this unit (type 94,
////   comparison 2, value 1), that goal 0 does (type 94, comparison 1, value 0) and that the
////   quest is accepted (type 6).

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Inactive, Succeeded,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId, PublicEventId}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news.{type News, type ObjectiveNews}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite, Subject}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/visibility
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import gleam/string
import qcheck
import shared/quest/prerequisite_support
import support/character_tables
import support/fixture_tables
import support/quest_support
import tools/owned_test

/// A player whose quest log is this.
fn player_with(log log: QuestView) -> prerequisite.Subject {
  Subject(
    ..prerequisite_support.holding(held: [], second_unit: option.None),
    quests: Some(log),
  )
}

pub fn a_type_47_visibility_condition_is_not_decided_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 13046 (Creature2 34586's) is type 47 comparison 2. Type 47 fails every
  // cast, effect and gossip entry (`Prerequisite.prerequisiteTypeId.47`, slot 0x140001ba0
  // returns false), but the client never tests Creature2's visibility column, so a
  // creature behind it stays shown until the server's reading of that gate is settled
  // (an open question).
  // The same holds for the client's other stub types 27, 30, 76, 142 and 167, which call the
  // same slot (`Prerequisite.prerequisiteTypeId.27` and the others): Prerequisite 18689
  // (type 27, Creature2 45883's) and 7616 (type 76, flags 1, Creature2 23110's) are real rows;
  // the rows of 30 (as 2249), 142 and 167 (as 24027's first condition) are planted.
  let gates = [
    #(
      47,
      prerequisite_support.single(id: 13_046, condition: #(47, 2, 0, 12_156)),
    ),
    #(27, prerequisite_support.single(id: 18_689, condition: #(27, 1, 0, 0))),
    #(
      76,
      prerequisite_support.loaded(id: 7616, rows: [
        prerequisite_support.row(id: 7616, flags: 1, conditions: [
          #(76, 1, 8276, 0),
        ]),
      ]),
    ),
    #(30, prerequisite_support.single(id: 2249, condition: #(30, 1, 3611, 48))),
    #(142, prerequisite_support.single(id: 7, condition: #(142, 1, 0, 1))),
    #(167, prerequisite_support.single(id: 8, condition: #(167, 1, 6, 0))),
  ]
  let subject = player_with(log: quest_support.view_of(rows: []))
  list.each(gates, fn(gate) {
    let #(type_id, gated) = gate
    assert prerequisite.check(prerequisite: gated, subject:)
      == prerequisite.Fails
      as { "a cast behind type " <> int.to_string(type_id) <> " fails" }
    assert prerequisite.check_for_visibility(prerequisite: gated, subject:)
      == prerequisite.NotRead(prerequisite_type: type_id)
      as {
        "a visibility prerequisite behind type "
        <> int.to_string(type_id)
        <> " is not decided"
      }
    assert prerequisite_support.failing([gated], subject) == set.new()
      as {
        "so the creature behind type "
        <> int.to_string(type_id)
        <> " stays shown"
      }
  })
}

pub fn visibility_hides_a_failing_prerequisite_and_shows_a_passing_or_unread_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let arrow = prerequisite_support.from_client(number: 41_803)
  let open_objective_3 =
    quest_support.view_of(rows: [
      quest_support.active(
        quest_id: 10_527,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 0b101,
        progress: [1, 0, 1, 0, 0],
      ),
    ])
  assert prerequisite_support.failing(
      [arrow],
      player_with(log: open_objective_3),
    )
    == set.new()
    as "quest 10527 with objective 3 open passes Prerequisite 41803 (type 43 on quest 10527 value 3), so the unit is shown"
  assert prerequisite_support.failing(
      [arrow],
      player_with(log: quest_support.view_of(rows: [])),
    )
    == set.from_list([PrerequisiteId(41_803)])
    as "neither quest in the log fails Prerequisite 41803 (type 43 needs the objective in the active list), so the unit is hidden"
  assert !prerequisite.is_read(type_id: 188)
    as "the condition type 188 is one the server does not read"
  let unread = prerequisite_support.single(id: 7, condition: #(188, 1, 0, 0))
  assert prerequisite_support.failing(
      [unread],
      player_with(log: quest_support.view_of(rows: [])),
    )
    == set.new()
    as "a type-188 condition reads as not read, which does not hide the unit"
  // Visibility reads the status of a goal the player is told of, as a gate does, and not
  // whether it counts a bit.
  let status_gate =
    prerequisite_support.single(id: 8, condition: #(118, 1, 228, 1))
  let bit_gate =
    prerequisite_support.single(id: 9, condition: #(119, 2, 228, 0))
  let without = player_with(log: quest_support.view_of(rows: []))
  let told =
    prerequisite_support.told_of(subject: without, objectives: [
      prerequisite_support.goal(id: 228, status: Active, count: 0),
    ])
  assert prerequisite.check(prerequisite: status_gate, subject: told)
    == prerequisite.Passes
    && prerequisite.check(prerequisite: bit_gate, subject: told)
    == prerequisite.Passes
    as "a gate reads goal 228 as open with no bit counted"
  assert prerequisite_support.failing([status_gate, bit_gate], without)
    == set.from_list([PrerequisiteId(8)])
    as "a player told of no event reads goal 228 as inactive"
  assert prerequisite_support.failing([status_gate, bit_gate], told)
    == set.new()
    as "type 118 reads goal 228 as open and type 119 is not read"
}

/// The visibility prerequisite of each of these creatures' rows, loaded: they name one.
fn gate_of(creatures: List(Int)) -> Prerequisite {
  let tables = fixture_tables.shared()
  let assert [id] =
    list.map(creatures, fn(creature) {
      let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
        as int.to_string(creature)
      row.prerequisite_id_visibility
    })
    |> list.unique
    as "they wait for one prerequisite"
  let assert Ok(loaded) =
    prerequisite.load(
      id: PrerequisiteId(id),
      lookups: prerequisite.lookups_of(tables:),
    )
    as int.to_string(id)
  loaded
}

/// The player, told it takes part in Fragment Zero's event with these goals.
fn in_the_event(objectives: List(ObjectiveNews)) -> goals.Goals {
  prerequisite_support.goals_held(event_id: 680, objectives:)
}

fn after_news(held: goals.Goals, news: News) -> goals.Goals {
  goals.told(goals: held, news:, event_of: fn(_) { Ok(PublicEventId(680)) })
}

/// Whether a player that holds these goals sees a unit behind the gate.
fn shows(gate: Prerequisite, held: goals.Goals) -> Bool {
  let player =
    Subject(..player_with(log: quest_support.view_of(rows: [])), goals: held)
  set.is_empty(prerequisite_support.failing([gate], player))
}

pub fn a_unit_that_waits_for_an_event_goal_shows_only_while_it_is_open_test() -> Nil {
  use <- owned_test.run(60_000)
  // The small and the large Xenobite egg wait for goal 4632 to be open (Prerequisite
  // 36456: type 118, comparison 1, object 4632, value 1).
  let egg = gate_of([68_811, 68_812])
  let goal = fn(status) {
    prerequisite_support.goal(id: 4632, status:, count: 0)
  }
  let open = in_the_event([goal(Active)])
  let left =
    after_news(
      open,
      news.Left(event_id: PublicEventId(680), reason: LeftArea, done: []),
    )
  let ended =
    after_news(
      open,
      news.Ended(end: news.End(
        event_id: PublicEventId(680),
        won: True,
        elapsed_ms: 0,
        objectives: [],
        standing: option.None,
      )),
    )
  [
    #("a player told of no event", goals.none(), False),
    #("a goal not open yet", in_the_event([goal(Inactive)]), False),
    #("the goal open", open, True),
    #(
      "the goal as it opens during the run",
      after_news(in_the_event([]), news.ObjectiveChanged(goal(Active))),
      True,
    ),
    #("the goal done", in_the_event([goal(Succeeded)]), False),
    #("a player that left the event", left, False),
    #("the event ended", ended, False),
  ]
  |> list.each(fn(row) {
    let #(why, held, shown) = row
    assert #(why, shows(egg, held)) == #(why, shown)
  })
}

pub fn the_found_hugo_leaves_sight_once_he_is_found_test() -> Nil {
  use <- owned_test.run(60_000)
  // Captain Hugo as he is found waits for goal 4445 not to be done (Prerequisite 36463:
  // type 118, comparison 2, object 4445, value 2).
  let hugo = gate_of([67_961])
  let goal = fn(status) {
    in_the_event([prerequisite_support.goal(id: 4445, status:, count: 0)])
  }
  assert shows(hugo, goals.none())
  assert shows(hugo, goal(Active))
  assert !shows(hugo, goal(Succeeded)) as "he is found"
}

pub fn a_mount_display_is_hidden_from_a_dominion_character_and_shown_to_an_exile_test() -> Nil {
  use <- owned_test.run(60_000)
  // `table_rows -- Prerequisite 19`: type 250 comparison 1 value 167, the player's base
  // faction is Exile (Faction2 167); the four EXILE mount displays of the tutorial hold it
  // as their Creature2 `prerequisiteIdVisibility`, and 74787 holds none.
  let tables = character_tables.shared()
  let assert Ok(exiles_only) =
    prerequisite.load(
      id: PrerequisiteId(19),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold Prerequisite 19"
  let faction = fn(faction_id) {
    Subject(
      ..prerequisite_support.holding(held: [], second_unit: option.None),
      factions: Some(prerequisite.Factions(
        current: faction_id,
        base: faction_id,
      )),
    )
  }
  assert prerequisite_support.failing([exiles_only], faction(167)) == set.new()
    as "an Exile (167) passes Prerequisite 19, so the mount displays are shown"
  assert prerequisite_support.failing([exiles_only], faction(166))
    == set.from_list([PrerequisiteId(19)])
    as "a Dominion character (166) fails it, so the mount displays are hidden and 74787, with no prerequisite, is shown"
}

/// The list places of the explosives of a quest: its goals name 16 units, 8 in each side's
/// hall.
const places = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]

/// The keys of the explosives at these list places.
fn explosives_at(listed: List(Int)) -> set.Set(visibility.SightKey) {
  set.from_list(
    list.map(listed, visibility.ListPlace(PrerequisiteId(15_881), _)),
  )
}

pub fn a_condition_on_the_units_own_list_place_is_judged_for_each_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let loaded = prerequisite_support.from_client(number: 15_881)
  let gates = [
    visibility.Gate(
      prerequisite: loaded,
      keys: list.map(places, visibility.key(
        prerequisite: loaded,
        checklist_index: _,
      )),
    ),
  ]
  let but_place_3 = list.filter(places, fn(place) { place != 3 })
  // #(what, the bits the marker goal counts, the bits the explosive goal counts, hidden)
  let rows = [
    #("no marker counted", 0, 0, places),
    #("marker 3 counted", 0b1000, 0, but_place_3),
    #("explosive 3 counted as well", 0b1000, 0b1000, places),
  ]
  list.each([7898, 8042], fn(quest_id) {
    list.each(rows, fn(row) {
      let #(what, markers, explosives, hidden) = row
      let log =
        quest_support.view_of(rows: [
          quest_support.active(
            quest_id:,
            state: 1,
            placeholder: 0,
            tracked: False,
            done_mask: 0,
            progress: [markers, explosives],
          ),
        ])
      assert visibility.hidden(gates, player_with(log:))
        == explosives_at(hidden)
        as { "quest " <> int.to_string(quest_id) <> ": " <> what }
    })
  })
}

/// The keys of the gates that fail when the prerequisite is asked for each key by itself,
/// with the key's place, if it has one, as the check's creature.
fn asked_key_by_key(
  gates: List(visibility.Gate),
  subject: prerequisite.Subject,
) -> set.Set(visibility.SightKey) {
  list.flat_map(gates, fn(gate) {
    list.filter(gate.keys, fn(key) {
      let subject = case key {
        visibility.EveryUnit(..) -> subject
        visibility.ListPlace(checklist_index:, ..) ->
          prerequisite.counting(subject:, checklist_index:)
      }
      prerequisite.check_for_visibility(
        prerequisite: gate.prerequisite,
        subject:,
      )
      == prerequisite.Fails
    })
  })
  |> set.from_list
}

pub fn the_places_not_counted_judged_together_hide_what_each_key_alone_does_test() -> Nil {
  use <- owned_test.run(60_000)
  // 15875 and 15881 read quests 7898 and 8042, and 24746 reads quests 7664 and 8054, each
  // through the rows it nests. The keys are every unit's and all 32 places.
  let places =
    int.range(from: 0, to: 32, with: [], run: fn(found, at) { [at, ..found] })
  let gates =
    list.map([15_875, 15_881, 24_746], fn(number) {
      let id = PrerequisiteId(number)
      visibility.Gate(
        prerequisite: prerequisite_support.from_client(number:),
        keys: [
          visibility.EveryUnit(id),
          ..list.map(places, visibility.ListPlace(id, _))
        ],
      )
    })
  // Both quests of a prerequisite are held, each with its own masks for goals 0 and 1.
  // The first two quests have two objectives, the others three.
  let pairs = [#(7898, 8042, []), #(7664, 8054, [0])]
  let agrees = fn(masks: #(Int, Int, Int, Int), done_mask: Int) {
    list.each(pairs, fn(quests) {
      let #(first, second, third, fourth) = masks
      let row = fn(quest_id, progress) {
        quest_support.active(
          quest_id:,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask:,
          progress:,
        )
      }
      let subject =
        player_with(
          log: quest_support.view_of(rows: [
            row(quests.0, [first, second, ..quests.2]),
            row(quests.1, [third, fourth, ..quests.2]),
          ]),
        )
      assert visibility.hidden(gates, subject)
        == asked_key_by_key(gates, subject)
        as {
          "quests "
          <> string.inspect(quests)
          <> ", masks "
          <> string.inspect(masks)
          <> ", done "
          <> int.to_string(done_mask)
        }
    })
  }
  let all = 0xFFFFFFFF
  list.each([0, 1], fn(done_mask) {
    agrees(#(0, 0, 0, 0), done_mask)
    agrees(#(all, 0, all, 0), done_mask)
    agrees(#(all, all, all, all), done_mask)
  })
  let mask = qcheck.bounded_int(from: 0, to: all)
  use #(masks, done_mask) <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple2(
      qcheck.tuple4(mask, mask, mask, mask),
      qcheck.bounded_int(from: 0, to: 3),
    ),
  )
  agrees(masks, done_mask)
}

pub fn a_condition_that_reads_no_unit_has_one_key_for_all_its_units_test() -> Nil {
  use <- owned_test.run(60_000)
  // Type 4 is the current faction and type 6 a quest's state.
  let read_no_unit = [
    #(7, prerequisite_support.single(id: 7, condition: #(4, 1, 0, 167))),
    #(8, prerequisite_support.single(id: 8, condition: #(6, 1, 0, 1))),
  ]
  list.each(read_no_unit, fn(row) {
    let #(id, loaded) = row
    assert list.map([0, 1, 31], visibility.key(
        prerequisite: loaded,
        checklist_index: _,
      ))
      |> list.unique
      == [visibility.EveryUnit(PrerequisiteId(id))]
      as { "prerequisite " <> int.to_string(id) <> " reads no unit" }
  })
  // 15881 reads the unit only through the rows it nests, and has a key for each place.
  assert list.map([0, 5], visibility.key(
      prerequisite: prerequisite_support.from_client(number: 15_881),
      checklist_index: _,
    ))
    == [
      visibility.ListPlace(PrerequisiteId(15_881), 0),
      visibility.ListPlace(PrerequisiteId(15_881), 5),
    ]
    as "a condition that reads the unit through a nested row"
}
