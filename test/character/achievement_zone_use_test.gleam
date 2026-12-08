//// The achievements a reported zone (type 8) and a use of a creature (type 16) tick, in the
//// character's rule (`character_rule`: `ZoneChanged`, `TerrainReady`, `Counted`, `Completing`).
//// Expected values come from these places.
//// - `opcode.0x63a`, `opcode.0xf2`: the client reports the zone the player is in, and the unit
////   tells it to the character. That a type 8 slot means entering its zone is the server's marked
////   guess; the client holds no rule for what raises a checklist's progress. Jim approved on
////   2026-12-08 that an ancestor counts: a zone reported inside a zone a slot names ticks it, the
////   ancestors being the `parentZoneId` chain the rule already rolls the top zone from
////   (`top_zone.chain`).
//// - `0x14048c100` names a type 8 slot through a WorldZone row and a type 16 slot through a
////   Creature2 row. That a type 16 slot means using the creature (the player's own activate spell
////   of it, `Counted(Used(by_item: False))`) is the server's marked guess too; a use by an item's
////   spell is not owed.
//// - The unit raises `Counted(Used)` before the `Advanced` of the same go, so the use is owed
////   from the count only; an advance that carries a use owes nothing by itself.
//// - The batch is taken at the end of an input (`Completing`), as the kill's is
////   (`achievement_kill_test`): a unit's event asks nothing and ends nothing, and the changes of
////   one input are one ask, in ascending achievement id.
//// - The fixture holds Achievement 1386, a hidden Dominion row of one slot, zone 1321, whose
////   chain is 1321, 1215, 483; zone 1220 is a top zone with a child 1272. The creatures are rows
////   the fixture holds: 73464, 73465, 24099, 12516. The other zones and the added achievements
////   are rows `achievement_support` adds.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{SavingAchievements}
import genesis_prime/character/character_rule.{type Out}
import genesis_prime/character/message as character_message
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/store/store
import genesis_prime/shared/player/top_zone
import gleam/list
import gleam/option.{None, Some}
import support/achievement_support.{type Listed, AddedZone}
import support/character_rule_driver_support as driver
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The Virtual Battle Beast.
const beast = 73_464

const dagun = 73_465

const bot = 24_099

/// A creature no achievement below names.
const bruiser = 12_516

/// The spawn of the creature the player uses.
const spawn = 11

/// A report of a zone, as the unit tells it to the character: the client's 0x63a or its 0xf2.
type Report {
  Report(
    name: String,
    message: fn(Int, unit_address.UnitAddress) -> character_message.Message,
  )
}

fn both_reports() -> List(Report) {
  [
    Report(name: "0x63a", message: fn(world_zone_id, from) {
      driver.a_zone_changed(world_zone_id:, from:)
    }),
    Report(name: "0xf2", message: fn(world_zone_id, from) {
      driver.a_terrain_ready(world_zone_id:, from:)
    }),
  ]
}

/// The end of an input.
fn end_of_input() -> character_message.Message {
  loot.end_of_input()
}

/// The fixture's tables with Achievement 1386 made a type 6 row, which names no zone.
fn with_no_zone_named(body body: fn(table_store.Tables) -> a) -> a {
  achievement_support.with_listed_after(
    changes: [#("Achievement", 1386, [#("achievementTypeId", Integer(6))])],
    listed: [],
    body:,
  )
}

/// A player of level 10 holding nothing takes these messages, told by its own unit: the state and
/// the outs of the last.
fn taking(
  tables tables: table_store.Tables,
  messages messages: fn(unit_address.UnitAddress) ->
    List(character_message.Message),
) -> #(State, List(Out)) {
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  driver.steps(state:, rules:, messages: messages(entered.unit.address))
}

/// The type 16 achievement of most tests: two creatures, one a type 5 slot's too.
fn pair_used() -> Listed {
  achievement_support.use_listing(id: 20_002, creatures: [beast, dagun])
}

/// A type 5 achievement of one creature, which a use never ticks.
fn bot_killed() -> Listed {
  achievement_support.creature_listing(id: 20_001, creatures: [bot])
}

/// The entry of an achievement of one slot once it is met, at the tests' clock.
fn met(id id: Int) -> store.HeldAchievement {
  achievement_support.held(
    id:,
    word_a: 1,
    completed: world_entry_support.filetime,
  )
}

pub fn a_reported_zone_a_slot_names_owes_the_zone_and_asks_nothing_in_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use control <- with_no_zone_named
  let tables = fixture_tables.shared()
  list.each(both_reports(), fn(report) {
    let #(without, without_outs) =
      taking(tables: control, messages: fn(from) {
        [report.message(1321, from)]
      })
    assert without.achievements_owed == []
      as { report.name <> ": a zone no slot names owes nothing" }
    let #(owing, outs) =
      taking(tables:, messages: fn(from) { [report.message(1321, from)] })
    assert owing.achievements_owed == [achievement_earn.Zone(1321)]
      as { report.name <> ": the zone a type 8 slot names is owed" }
    assert !driver.asks_or_ends(outs)
      as { report.name <> ": a unit's event asks nothing and ends nothing" }
    assert owing.asking == None as { report.name <> ": no ask is open" }
    assert owing.achievements == []
      as { report.name <> ": nothing is ticked before the end of the input" }
    assert outs == without_outs
      as { report.name <> ": the chat's outs are the outs without the owing" }
  })
}

pub fn a_reported_zone_no_slot_names_is_not_owed_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(both_reports(), fn(report) {
    list.each(
      [
        #("zone 0", 0),
        #("a zone no slot names", 1348),
        #("a zone with no row", 999_999),
        #("a parent of the zone a slot names", 1215),
        #("the top zone of the zone a slot names", 483),
      ],
      fn(row) {
        let #(when, world_zone_id) = row
        let #(reported, outs) =
          taking(tables:, messages: fn(from) {
            [report.message(world_zone_id, from)]
          })
        assert reported.achievements_owed == []
          as { report.name <> ": " <> when <> " owes nothing" }
        assert !character.owes_completion(state: reported)
          as { report.name <> ": " <> when <> " fires no completion" }
        assert !driver.asks_or_ends(outs)
          as { report.name <> ": " <> when <> " asks nothing" }
      },
    )
    let #(control, _) =
      taking(tables:, messages: fn(from) { [report.message(1321, from)] })
    assert character.owes_completion(state: control)
      as { report.name <> ": the zone a slot names does fire one" }
  })
}

pub fn a_reported_zone_inside_a_slot_zone_owes_the_slot_zone_test() -> Nil {
  use <- owned_test.run(60_000)
  // Zone 4814 is added under 1220, 1267 under 4814, and 5001 under a parent with no row.
  use tables <- achievement_support.with_listed_and_added(
    added: [
      AddedZone(world_zone_id: 4814, parent_zone_id: 1220),
      AddedZone(world_zone_id: 1267, parent_zone_id: 4814),
      AddedZone(world_zone_id: 5001, parent_zone_id: 999_999),
    ],
    listed: [
      achievement_support.zone_listing(id: 20_001, zones: [1220]),
      achievement_support.zone_listing(id: 20_002, zones: [5001]),
    ],
  )
  list.each(both_reports(), fn(report) {
    list.each(
      [
        #("a child of the slot zone", 4814, [achievement_earn.Zone(1220)]),
        #("a grandchild of the slot zone", 1267, [achievement_earn.Zone(1220)]),
        #("the fixture's child of the slot zone", 1272, [
          achievement_earn.Zone(1220),
        ]),
        #("the slot zone itself", 1220, [achievement_earn.Zone(1220)]),
        #("a zone whose parent has no row", 5001, [achievement_earn.Zone(5001)]),
      ],
      fn(row) {
        let #(when, world_zone_id, owed) = row
        let #(reported, _) =
          taking(tables:, messages: fn(from) {
            [report.message(world_zone_id, from)]
          })
        assert reported.achievements_owed == owed
          as {
            report.name <> ": " <> when <> " owes its own chain's slot zones"
          }
      },
    )
  })
  use <- unitest.guard(client_tables.present())
  assert top_zone.chain(tables: client_tables.shared(), world_zone_id: 1267)
    == [1267, 4814, 1220]
    as "the client's zone 1267 is inside 4814, which is inside 1220"
}

pub fn the_same_zone_reported_twice_asks_once_and_then_asks_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let from = entered.unit.address
  let #(drained, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_zone_changed(world_zone_id: 1321, from:),
      driver.a_terrain_ready(world_zone_id: 1321, from:),
      end_of_input(),
    ])
  let changes = [met(id: 1386)]
  assert list.filter(outs, loot.is_ask)
    == [driver.achievement_ask_for(state:, rules:, changes:)]
    as "both reports of the zone in one input are one ask with one change"
  assert drained.asking == Some(SavingAchievements(changes:))
    as "the character waits for the answer"
  assert drained.achievements_owed == [] as "and the queue is empty"
  let #(answered, _) =
    driver.steps(state: drained, rules:, messages: [
      driver.an_achievements_answer(store.AchievementsSaved),
    ])
  assert answered.achievements == changes as "the answer keeps the entry"
  let #(again, outs) =
    driver.steps(state: answered, rules:, messages: [
      driver.a_zone_changed(world_zone_id: 1321, from:),
    ])
  assert again.achievements_owed == [achievement_earn.Zone(1321)]
    as "a report after the answer owes again"
  assert !driver.asks_or_ends(outs) as "and asks nothing in the event"
  let #(settled, outs) =
    driver.steps(state: again, rules:, messages: [end_of_input()])
  assert settled.achievements_owed == []
    as "the end of the input empties the queue"
  assert list.filter(outs, loot.is_ask) == []
    as "and asks nothing, the entry being complete"
  assert settled.achievements == changes as "and the entry is as it was"
}

pub fn a_use_of_a_creature_a_type_16_slot_names_owes_the_used_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair_used()])
  let #(used, outs) =
    taking(tables:, messages: fn(from) {
      [driver.a_use_of(creature: beast, spawn:, by_item: False, from:)]
    })
  assert used.achievements_owed == [achievement_earn.UsedCreature(beast)]
    as "the use of a creature a type 16 slot names owes the used creature"
  assert !driver.asks_or_ends(outs)
    as "a unit's event asks nothing and ends nothing"
  assert used.asking == None as "no ask is open"
  assert used.achievements == []
    as "nothing is ticked before the end of the input"
  let #(twice, _) =
    taking(tables:, messages: fn(from) {
      [
        driver.a_use_of(creature: beast, spawn:, by_item: False, from:),
        driver.a_use_of(creature: dagun, spawn:, by_item: False, from:),
      ]
    })
  assert twice.achievements_owed
    == [
      achievement_earn.UsedCreature(beast),
      achievement_earn.UsedCreature(dagun),
    ]
    as "two uses are owed in the order they happened"
}

pub fn a_use_by_an_item_owes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair_used()])
  let #(by_item, outs) =
    taking(tables:, messages: fn(from) {
      [driver.a_use_of(creature: beast, spawn:, by_item: True, from:)]
    })
  assert by_item.achievements_owed == []
    as "a use by an item's spell is not the use of the creature"
  assert !character.owes_completion(state: by_item) as "and fires no completion"
  assert !driver.asks_or_ends(outs) as "and asks nothing"
  let #(own, _) =
    taking(tables:, messages: fn(from) {
      [driver.a_use_of(creature: beast, spawn:, by_item: False, from:)]
    })
  assert own.achievements_owed == [achievement_earn.UsedCreature(beast)]
    as "while the creature's own use of the same row is owed"
}

pub fn a_use_of_a_creature_no_type_16_slot_names_is_not_owed_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    pair_used(),
    bot_killed(),
  ])
  list.each(
    [
      #("a creature only a type 5 slot names", bot),
      #("a creature no slot names", bruiser),
    ],
    fn(row) {
      let #(when, creature) = row
      let #(used, outs) =
        taking(tables:, messages: fn(from) {
          [driver.a_use_of(creature:, spawn:, by_item: False, from:)]
        })
      assert used.achievements_owed == []
        as { "the use of " <> when <> " owes nothing" }
      assert !character.owes_completion(state: used)
        as "and fires no completion"
      assert outs == [] as "and writes and logs nothing"
    },
  )
  let #(named, _) =
    taking(tables:, messages: fn(from) {
      [driver.a_use_of(creature: beast, spawn:, by_item: False, from:)]
    })
  assert named.achievements_owed == [achievement_earn.UsedCreature(beast)]
    as "while the use of a creature the type 16 slot names is owed"
}

pub fn an_advance_that_carries_a_use_owes_nothing_by_itself_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair_used()])
  let #(advanced, outs) =
    taking(tables:, messages: fn(from) {
      [driver.an_advance_with_a_use(creature: beast, spawn:, from:)]
    })
  assert advanced.achievements_owed == []
    as "an advance that carries a use owes nothing, the count having been told before it"
  assert !driver.asks_or_ends(outs) as "and asks nothing"
  let #(both, _) =
    taking(tables:, messages: fn(from) {
      [
        driver.a_use_of(creature: beast, spawn:, by_item: False, from:),
        driver.an_advance_with_a_use(creature: beast, spawn:, from:),
      ]
    })
  assert both.achievements_owed == [achievement_earn.UsedCreature(beast)]
    as "a use that both counts and advances is owed once"
}

pub fn a_zone_a_use_and_a_kill_in_one_input_ask_once_with_one_change_per_achievement_test() -> Nil {
  use <- owned_test.run(60_000)
  // The fixture's Achievement 1386 is the zone's; the others hold one slot each.
  use tables <- achievement_support.with_listed(listed: [
    bot_killed(),
    achievement_support.use_listing(id: 20_003, creatures: [dagun]),
  ])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let from = entered.unit.address
  let #(drained, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_zone_changed(world_zone_id: 1321, from:),
      driver.a_use_of(creature: dagun, spawn:, by_item: False, from:),
      driver.a_kill_of(creature: bot, from:),
      end_of_input(),
    ])
  let changes = [met(id: 1386), met(id: 20_001), met(id: 20_003)]
  assert list.filter(outs, loot.is_ask)
    == [driver.achievement_ask_for(state:, rules:, changes:)]
    as "a zone, a use and a kill of one input are one ask, one change for each achievement, in ascending id"
  assert drained.asking == Some(SavingAchievements(changes:))
    as "the character waits for the answer"
  assert drained.achievements_owed == [] as "and the queue is empty"
}
