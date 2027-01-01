//// What world entry sends and decides for a class's innate
//// (`genesis_prime/character/world_entry`), on the client's tables. Expected values
//// come from these places.
//// - `lua.ActionBarFrame.ActionBarInnate`: the innate button needs the active
////   spell's Spell4Base as an ability item (0x111, location 4), its tier (0x1A0)
////   and 0x19F {0} once the player exists, so they follow 0x19B; the innate is no
////   action set slot, so 0x19D keeps bar slots 0 to 2 (`opcode.0x19d`).
//// - `opcode.0x111.ability_bag`, `opcode.0x1a0`: an ability's item has location 4
////   and reason 49 adds it; an entry of the book holds four action sets and tier 1
////   is the first. The bag index is the server's choice, the one after the
////   abilities, 3.
//// - Spell4.description: each class has one spell named "On Start" (46707, 58450, 75261,
////   52081, 70634, 69704, of Spell4Base 30683, 37934, 51530, 34305, 47601, 46810), which
////   the client never casts and which stands from each join beside the innate passive.
//// - `Class.spell4IdInnateAbilityPassive00`: Warrior 44926, Engineer 45000 and
////   Stalker 45057 have a slot-0 passive, whose Spell4Base is 29035, 29076 and
////   29131; the client never casts it, so the server starts it at each join.
//// Skipped where the client's tables are not on the machine, but for the entry of
//// a class with no innate, which the client's Class row with its innate cleared
//// gives.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/message/ability_tier.{AbilityTier}
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_shortcut.{ActionShortcut}
import genesis_prime/data/message/innate_index_set.{InnateIndexSet}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/item/gear
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/player/copies
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import support/client_tables
import support/fixture_tables
import unit/cast/cast_support

import character/ability/limited_action_set_support as limited_support
import character/world_entry_support
import gleam/bit_array
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/planted_table
import support/worn_item_support
import tools/owned_test
import unitest

/// A class's id, its three level-1 abilities, its slot-0 innate's Spell4Base and
/// the Spell4Base of its slot-0 passive, when it has one.
fn classes() -> List(#(Int, List(Int), Int, option.Option(Int))) {
  [
    #(1, [18_309, 37_968, 38_017], 30_828, Some(29_035)),
    #(2, [26_468, 25_473, 25_635], 31_779, Some(29_076)),
    #(3, [19_102, 19_019, 19_022], 38_012, None),
    #(4, [38_201, 16_322, 26_543], 46_615, None),
    #(5, [23_148, 23_161, 23_173], 30_075, Some(29_131)),
    #(7, [27_638, 20_684, 20_325], 31_213, None),
  ]
}

pub fn the_entry_sends_the_innate_after_the_abilities_and_0x19f_after_0x19d_for_each_class_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(classes(), fn(class) {
    let #(class_id, _, _, _) = class
    let #(effects, _) =
      world_entry_support.entry(
        tables: client_tables.shared(),
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let frames = world_entry_support.frames_of(effects:)
    assert cast_support.ids(frames:)
      == [
        0x00AD,
        0x0262,
        0x019B,
        0x092C,
        0x0169,
        0x0188,
        0x025E,
        0x00AE,
        0x03BE,
        0x03A6,
        0x0507,
        0x035F,
        0x07D3,
        0x0252,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x01A0,
        0x019D,
        0x019F,
        0x06BC,
        0x06B4,
        0x0636,
        0x00F1,
        0x0061,
      ]
      as {
        "lua.ActionBarFrame.ActionBarInnate: class "
        <> int.to_string(class_id)
        <> " gets the innate's 0x111 after its three abilities' and before 0x1A0, 0x19D as before, then 0x19F, all after 0x19B and before 0x6BC, which 0x6B4 follows"
      }
  })
}

pub fn the_innates_item_is_its_spell4_base_at_location_4_bag_index_3_with_reason_49_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(classes(), fn(class) {
    let #(class_id, abilities, innate_base, _) = class
    let #(effects, _) =
      world_entry_support.entry(
        tables: client_tables.shared(),
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let held =
      world_entry_support.items_added(frames: world_entry_support.frames_of(
        effects:,
      ))
      |> list.filter(fn(added) { added.held_item.item.location == 4 })
    assert list.map(held, fn(added) { added.held_item.item.item_id })
      == list.append(abilities, [
        innate_base,
        recall_spells.recall_item_base,
        recall_spells.house_item_base,
        recall_spells.escape_item_base,
      ])
      as "opcode.0x111.ability_bag: the item id of an ability is its Spell4Base, the Recall Ability, House and Escape House items' after the innate's"
    assert list.map(held, fn(added) { added.held_item.item.bag_index })
      == [0, 1, 2, 3, 4, 5, 6]
      as "the innate is held after the three abilities, at index 3, then the Recall Ability item, the House item and the Escape House item"
    assert list.all(held, fn(added) { added.held_item.reason == 49 })
      as "opcode.0x111.ability_bag: reason 49 holds the item with no book change"
    let assert Ok(innate) =
      list.find(held, fn(added) { added.held_item.item.bag_index == 3 })
      as "the bag holds an item at index 3"
    assert innate.held_item.item.item_id == innate_base
      && innate.held_item.item.location == 4
      && innate.held_item.item.bag_index == 3
      && innate.held_item.reason == 49
  })
}

pub fn one_0x1a0_sets_tier_1_of_the_abilities_and_the_innate_in_action_sets_0_to_3_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(classes(), fn(class) {
    let #(class_id, abilities, innate_base, _) = class
    let #(effects, _) =
      world_entry_support.entry(
        tables: client_tables.shared(),
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let frames = world_entry_support.frames_of(effects:)
    let assert Ok(tiers) =
      ability_tiers.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x01A0) }.body,
      )
      as "0x1a0 decodes"
    assert tiers.tiers
      == list.flat_map(
        list.append(
          list.append(abilities, [
            innate_base,
            recall_spells.recall_item_base,
            recall_spells.house_item_base,
            recall_spells.escape_item_base,
          ]),
          world_entry_support.alternate_bases(class_id:, level: 1),
        ),
        fn(base) {
          list.map([0, 1, 2, 3], fn(action_set_index) {
            AbilityTier(spell4_base_id: base, tier: 1, action_set_index:)
          })
        },
      )
      as "opcode.0x1a0: tier 1 of the three abilities, the innate, the Recall Ability item, the House item and the Escape House item, and of the alternates of the abilities, in each of the four action sets"
  })
}

pub fn the_action_set_keeps_the_three_bar_abilities_and_0x19f_names_slot_0_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(classes(), fn(class) {
    let #(class_id, abilities, _, _) = class
    let #(effects, _) =
      world_entry_support.entry(
        tables: client_tables.shared(),
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let frames = world_entry_support.frames_of(effects:)
    let assert Ok(set) =
      action_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019D) }.body,
      )
      as "0x19d decodes"
    assert set.shortcuts
      == list.index_map(abilities, fn(base, slot) {
        ActionShortcut(
          shortcut_type: 4,
          location: 4,
          bag_index: slot,
          object_id: base,
        )
      })
      as "opcode.0x19d: the innate is in no action set, so slots 0 to 2 hold the three abilities as before"
    assert innate_index_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019F) }.body,
      )
      == Ok(InnateIndexSet(innate_index: 0))
      as "opcode.0x19f: index 0, so the button points at slot 0's active spell and not the slot-1 passive"
  })
}

/// A class's id, its "On Start" Spell4 and that spell's Spell4Base.
fn start_passives() -> List(#(Int, Int, Int)) {
  [
    #(1, 46_707, 30_683),
    #(2, 58_450, 37_934),
    #(3, 75_261, 51_530),
    #(4, 52_081, 34_305),
    #(5, 70_634, 47_601),
    #(7, 69_704, 46_810),
  ]
}

pub fn each_class_enters_the_world_with_its_start_passive_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let plans = spell_plan.pressable_plans(tables:)
  list.each(start_passives(), fn(row) {
    let #(class_id, spell4_id, _) = row
    let why = "class " <> int.to_string(class_id)
    // A map change enters the character again, so this is its join too.
    let #(_, entered) =
      world_entry_support.entry(
        tables:,
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let wanted = casting.wanted_of(entered:, tables:, plans:).standing
    let caster = cast_support.caster()
    let stand = fn(state) {
      cast.standing_changed(
        cast: state,
        caster:,
        wanted:,
        now: cast_support.at(ms: 1000),
      )
    }
    let #(state, started) = stand(entered.cast)
    assert list.count(cast_support.started_in(effects: started), fn(start) {
        start.spell4_id == spell4_id
      })
      == 1
      as { why <> " starts its start passive once" }
    let #(state, _) =
      cast_support.answered_as(
        caster:,
        state:,
        effects: started,
        at: 1000,
        struck: [],
        rolls: [],
      )
    let #(state, _) =
      cast.died(cast: state, caster:, now: cast_support.at(ms: 2000))
    let #(_, again) = stand(state)
    assert again == []
      as { why <> " still holds it after a death, so nothing starts again" }
  })
}

pub fn the_entry_always_asks_for_the_standing_spells_and_the_wanted_list_holds_the_classs_passives_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(classes(), fn(class) {
    let #(class_id, _, _, passive) = class
    let assert Ok(#(_, _, start)) =
      list.find(start_passives(), fn(row) { row.0 == class_id })
      as "each class has a start passive"
    let #(_, entered) =
      world_entry_support.entry(
        tables: client_tables.shared(),
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 1,
        ),
      )
    let #(wanted, warnings) =
      casting.standing_wanted(
        entered:,
        tables: client_tables.shared(),
        plans: cast_support.real_plans(),
      )
    assert list.map(wanted, fn(standing) { standing.spell.spell4_base_id.value })
      == case passive {
        Some(base) -> [base, start]
        None -> [start]
      }
      as "the list the start works from holds the class's slot-0 passive, if any, then its start passive"
    assert warnings == []
  })
}

pub fn a_class_with_no_innate_is_sent_neither_the_innates_item_nor_0x19f_and_wants_only_its_start_passive_test() -> Nil {
  use <- owned_test.run(60_000)
  // No client Class row lacks an innate (spell4IdInnateAbilityActive00 is not 0
  // in all six), so the Engineer's row is edited to have none: the test's subject.
  fixture_tables.changed(
    table: "Class",
    id: 2,
    with: [#("spell4IdInnateAbilityActive00", planted_table.Integer(0))],
    body: fn(tables) {
      let #(effects, entered) =
        world_entry_support.entry(
          tables:,
          character: world_entry_support.character(
            class: 2,
            faction: 166,
            level: 1,
          ),
        )
      let frames = world_entry_support.frames_of(effects:)
      assert list.length(
          list.filter(world_entry_support.items_added(frames:), fn(added) {
            added.held_item.item.location == 4
          }),
        )
        == 6
        as "the Class row names no innate: the three abilities, the Recall Ability item, the House item and the Escape House item"
      assert !list.contains(cast_support.ids(frames:), 0x019F)
        as "0x19f is sent only with an innate to point the button at"
      assert entered.loadout.innate == None
      let #(wanted, warnings) =
        casting.standing_wanted(
          entered:,
          tables:,
          plans: spell_plan.plans(tables),
        )
      assert list.map(wanted, fn(standing) { standing.spell.spell4_id.value })
        == [58_450]
        && warnings == []
        as "a class with no innate passive wants its start passive alone"
      let #(state, written) =
        cast.standing_changed(
          cast: entered.cast,
          caster: cast_support.caster(),
          wanted: [],
          now: cast_support.at(ms: 1000),
        )
      assert state == entered.cast && written == []
        as "an empty list against an empty set changes and writes nothing"
    },
  )
}

pub fn the_wanted_list_holds_the_innate_passive_of_the_loadout_and_leaves_out_a_base_the_plans_lack_with_a_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Engineer's slot-0 passive is Spell4Base 29076 (`Class.spell4IdInnateAbilityPassive00`,
  // Spell4 45000); the plans are planted, so the test does not read the client's spell tree.
  let #(_, entered) =
    world_entry_support.entry(
      tables: fixture_tables.shared(),
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
    )
  let tables = fixture_tables.shared()
  let passive = cast_support.child(spell4_id: 45_000, base: 29_076)
  let start = cast_support.child(spell4_id: 58_450, base: 37_934)
  let plans = cast_support.plans_of([passive, start])
  let #(wanted, warnings) = casting.standing_wanted(entered:, tables:, plans:)
  assert wanted
    == [
      cast_state.Standing(spell: passive, from: None),
      cast_state.Standing(spell: start, from: None),
    ]
    as "the loadout's passive and the class's start passive are wanted, each as the plan of its Spell4Base"
  assert warnings == []
  let #(wanted, warnings) =
    casting.standing_wanted(
      entered:,
      tables:,
      plans: dict.delete(plans, 29_076),
    )
  assert wanted == [cast_state.Standing(spell: start, from: None)]
    as "a base the plans lack is not in the list, so the rule never sees it"
  assert warnings
    == [
      cast_state.Log(
        level: LogWarning,
        text: "the innate passive with Spell4Base 29076 is in no plan, so it is not started",
      ),
    ]
    as "and is one warning"
}

pub fn the_wanted_list_holds_the_amp_spells_of_set_0_in_id_order_after_the_worn_items_and_leaves_out_one_the_plans_lack_with_a_warning_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let plans = spell_plan.plans_with_later(tables)
  let worn =
    gear.of_items(
      tables:,
      level: 50,
      items: worn_item_support.held_items(items: [#(85_762, 0, 15)]),
    )
  // AMP 770's spell is 56845, 771's 56846, 772's 56847 and 863's 59436 (class 5); AMP 440 of class 3 names 41594, which
  // the plans leave out (GainAimNotRead); the class 7 AMP 220 names 57379.
  let entered_of = fn(class_id, amps) {
    let #(_, entered) =
      world_entry_support.entry(
        tables:,
        character: world_entry_support.character(
          class: class_id,
          faction: 166,
          level: 10,
        ),
      )
    let saved =
      limited_support.saved_with_amps(tables:, class_id:, level: 10, amps:)
    unit_state.State(
      ..entered,
      // The unit reads the held AMPs from its copy of the bars and the worn items' spells from
      // its copy of the gear.
      copies: copies.Copies(
        ..entered.copies,
        bars: limited_action_set.held_bars(
          saved:,
          class_bar: limited_support.class_abilities_of(tables:, class_id:),
        ),
        gear: worn,
      ),
    )
  }
  let spells_of = fn(wanted: casting.Wanted) {
    list.map(wanted.standing, fn(standing) { standing.spell.spell4_id.value })
  }
  [
    #(
      "set 0 holds the chain 770 to 772 and 863 (7 of 7 power, which the check accepts), stored out of order: the innate and start passives, the worn spell, then the AMPs' in id order",
      entered_of(5, [#(0, 863), #(0, 772), #(0, 771), #(0, 770)]),
      [45_057, 70_634, 82_325, 56_845, 56_846, 56_847, 59_436],
      [],
    ),
    #(
      "AMP 440's spell is left out of the plans, though its list passes the check (447 to 449 give the 3 power in tier 0 that 440's tier 1 needs): not in the list, named for the warning",
      entered_of(3, [#(0, 447), #(0, 448), #(0, 449), #(0, 440)]),
      [75_261, 82_325, 59_198, 59_199, 59_200],
      [41_594],
    ),
    #(
      "only the active set stands: a list in set 2 that the check accepts adds nothing",
      entered_of(5, [#(2, 770)]),
      [45_057, 70_634, 82_325],
      [],
    ),
    #("no AMP adds nothing", entered_of(5, []), [45_057, 70_634, 82_325], []),
    #(
      "a stored list holding an AMP with no EldanAugmentation row (60000) is dropped whole at entry, not wanted",
      entered_of(5, [#(0, 770), #(0, 60_000)]),
      [45_057, 70_634, 82_325],
      [],
    ),
    #(
      "a stored list holding an AMP of another class (220 is class 7's, the player is class 5) is dropped whole at entry",
      entered_of(5, [#(0, 220), #(0, 770)]),
      [45_057, 70_634, 82_325],
      [],
    ),
  ]
  |> list.each(fn(row) {
    let #(why, entered, expected, left_out) = row
    let wanted = casting.wanted_of(entered:, tables:, plans:)
    assert spells_of(wanted) == expected as why
    assert wanted.left_out == left_out as why
  })
}

/// Each frame the passive's start writes, its go answered, as the message id in hex, a
/// colon and the body's hex: the class's entry names the passive, and the first caster of
/// the cast tests casts it.
/// Item 91747, 85762 and 13272 are worn items of the client's with a power level, and 42059 and
/// 36382 are the two worn items with Item2.flags bit 3, whose curve level the client builds from
/// the wearer's, so their spells are pressed from no item (`0x14040d060`). Each expected value is
/// written here with its source: the passed-in value is GameFormula 991 below level 50 (5.0 + 0.3 x
/// level) and GameFormula 65 above (20 x e^(0.01 x (level - 50))).
pub fn the_wanted_list_carries_each_worn_items_level_and_a_level_scaled_item_carries_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // Name, the item worn, its equip spell, and what the wanted spell is pressed from: the item's
  // level with its passed-in value, or none.
  [
    #(
      "Item2 91747, power level 5: 5.0 + 0.3 x 5",
      91_747,
      82_325,
      Some(#(5, 6.5)),
    ),
    #(
      "Item2 85762, power level 116: 20 x e^(0.01 x 66)",
      85_762,
      82_325,
      Some(#(116, 38.6958)),
    ),
    #(
      "Item2 13272, power level 10: 5.0 + 0.3 x 10",
      13_272,
      30_116,
      Some(#(10, 8.0)),
    ),
    #("Item2 42059, flags bit 3, power level -1", 42_059, 69_687, None),
    #("Item2 36382, flags bit 3, power level 50", 36_382, 58_657, None),
  ]
  |> list.each(fn(row) {
    let #(name, item2_id, spell4_id, expected) = row
    let worn =
      gear.of_items(
        tables:,
        level: 50,
        items: worn_item_support.held_items(items: [#(item2_id, 0, 15)]),
      )
    let plans =
      dict.from_list([
        #(spell4_id, cast_support.child(spell4_id:, base: spell4_id)),
      ])
    let #(wanted, left_out) =
      casting.worn_wanted(gear: worn, tables:, equip_plans: plans)
    assert left_out == [] as name
    let assert [cast_state.Standing(spell:, from:)] = wanted as name
    assert spell.spell4_id.value == spell4_id as name
    let level = case from {
      Some(cast_state.Item(item_level:, ..)) -> Some(item_level)
      _ -> None
    }
    assert level == option.map(expected, fn(item) { item.0 })
      as { name <> ": the item's level the spell is pressed from" }
    case from, expected {
      Some(cast_state.Item(passed_in:, ..)), Some(#(_, value)) -> {
        assert float.loosely_equals(passed_in, value, tolerating: 0.0001)
          as { name <> ": the item's passed-in value" }
      }
      Some(_), _ | None, _ -> Nil
    }
  })
  let #(_, entered) =
    world_entry_support.entry(
      tables:,
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
    )
  let passive = cast_support.child(spell4_id: 45_000, base: 29_076)
  let #(innate, _) =
    casting.standing_wanted(
      entered:,
      tables:,
      plans: cast_support.plans_of([passive]),
    )
  assert list.map(innate, fn(standing) { standing.from }) == [None, None]
    as "the innate and start passives are pressed from no item"
}

/// The frames the entry's standing spells write, their go answered, for a character of the
/// class at level 10 who holds these AMPs (set, EldanAugmentation id). The class's start
/// passive is left out of them: the bytes pinned below are the innate passive's and the
/// AMPs', and `each_class_enters_the_world_with_its_start_passive_test` covers its start.
fn standing_frames(
  class_id class_id: Int,
  amps amps: List(#(Int, Int)),
) -> List(Frame) {
  let tables = client_tables.shared()
  let #(_, entered) =
    world_entry_support.entry(
      tables:,
      character: world_entry_support.character(
        class: class_id,
        faction: 166,
        level: 10,
      ),
    )
  let saved =
    limited_support.saved_with_amps(tables:, class_id:, level: 10, amps:)
  let entered =
    unit_state.State(
      ..entered,
      // The unit reads the held AMPs from its copy of the bars (part 7a1).
      copies: copies.Copies(
        ..entered.copies,
        bars: limited_action_set.held_bars(
          saved:,
          class_bar: limited_support.class_abilities_of(tables:, class_id:),
        ),
      ),
    )
  let wanted =
    casting.wanted_of(entered:, tables:, plans: cast_support.real_plans())
  let start_ids = list.map(start_passives(), fn(row) { row.1 })
  let caster = cast_support.caster()
  let #(state, effects) =
    cast.standing_changed(
      cast: cast_state.new(),
      caster:,
      wanted: list.filter(wanted.standing, fn(standing) {
        !list.contains(start_ids, standing.spell.spell4_id.value)
      }),
      now: cast_support.at(ms: 1000),
    )
  let #(_, effects) =
    cast_support.answered_as(
      caster:,
      state:,
      effects:,
      at: 1000,
      struck: [],
      rolls: [],
    )
  cast_support.writes(effects:)
}

fn passive_frames(class_id class_id: Int) -> List(String) {
  list.map(standing_frames(class_id:, amps: []), fn(frame) {
    int.to_base16(frame.message_id)
    <> ":"
    <> string.lowercase(bit_array.base16_encode(frame.body))
  })
}

pub fn the_entry_starts_the_passive_of_classes_1_2_and_5_with_the_frames_the_single_passive_cast_wrote_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The expected frames are what the server wrote for these casters and plans before the
  // standing set existed (the cast rule's `passive_started` of the same Spell4Base, its go
  // answered with no unit struck), captured from that code. The Engineer's passive also
  // starts and ends a child cast; the Warrior's and the Stalker's start one cast.
  let expected = [
    #(1, [
      "7FF:003800807eaff8bd0200c00100000000c0010000c04cfb639168913c70dfdffd10000000000040",
      "7F4:0038008066da1f8b448be481fbfeee87020e00000000000200a420c832010000000000000000000000e8b18c0000000000000000000000007c5335000000000000000000000080df541100000000000000000000000019370500000000000000000000000000000000",
    ]),
    #(2, [
      "7FF:00380080c8af20bf0200c00100000000c0010000c04cfb639168913c70dfdffd10000000000040",
      "7F4:0038008066da1f8b448be481fbfeee87020e000000000002008480423301000000000000000000000088ab95000000000000000000000000e46a35000000000000000000000000dcbf1100000000000000000000000000000000",
      "7FF:01380080d9b420bf82fcca0100000000c0010000c04cfb639168913c70dfdffd10000000000040",
      "7F4:0138008066da1f8b448be481fbfeee87000000000000",
      "7FE:01380080",
    ]),
    #(5, [
      "7FF:0038008001b004c00200c00100000000c0010000c04cfb639168913c70dfdffd10000000000040",
      "7F4:0038008066da1f8b448be481fbfeee87020e00000000000200a4e0d547010000000000000000000000e0f59100000000000000000000000040db340000000000000000000000809d8a1100000000000000000000004007670500000000000000000000000000000000",
    ]),
  ]
  list.each(expected, fn(row) {
    let #(class_id, frames) = row
    assert passive_frames(class_id:) == frames
      as {
        "class "
        <> int.to_string(class_id)
        <> ": the passive's frames are the bytes the single passive cast wrote"
      }
  })
  // A Stalker holding the chain 770, 771, 772 and 863 in set 0: after the passive (Spell4 45057)
  // the AMPs' spells start in AMP id order, each a root of its own with no parent.
  let roots_started =
    cast_support.cast_lines(
      frames: standing_frames(class_id: 5, amps: [
        #(0, 863),
        #(0, 770),
        #(0, 772),
        #(0, 771),
      ]),
    )
    |> list.filter(fn(line) {
      string.starts_with(line, "started ")
      && string.ends_with(line, " parent 0")
    })
    |> list.map(fn(line) {
      let assert [_, _, spell4_id, ..] = string.split(line, " ")
      spell4_id
    })
  assert roots_started == ["45057", "56845", "56846", "56847", "59436"]
    as "AMP 770, 771, 772 and 863 name Spell4 56845, 56846, 56847 and 59436: the entry starts them after the passive"
}

/// A guard, not a failing-first test: it passes on today's code, where a join builds a new
/// cast state. A state from `cast_state.new()` writes a logged warning again; this shows the
/// join builds one, whatever the player it replaces had logged.
pub fn a_rejoin_builds_a_cast_state_with_nothing_logged_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(_, played, entered) =
    world_entry_support.entry_played(
      tables: fixture_tables.shared(),
      character:,
    )
  let #(logged, warned) =
    cast.standing_unbuilt(cast: cast_state.new(), spell4_ids: [82_308])
  assert list.length(warned) == 1
    as "the left-out spell is warned of the first time it is asked for"
  assert set.size(logged.logged) == 1 as "the player's cast state has logged it"
  let #(_, rejoined, _) =
    world_entry_support.rejoined(
      character: played,
      entered: unit_state.State(..entered, cast: logged),
    )
  assert set.size(rejoined.cast.logged) == 0
    as "the player the join builds has nothing logged, so the warning is written again once per stay"
}
