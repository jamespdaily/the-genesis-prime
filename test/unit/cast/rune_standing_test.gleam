//// The spells of set bonuses among a player's standing casts
//// (`genesis_prime/unit/spell/casting` `wanted_of`), and what a gear copy that reaches one
//// writes. Expected values come from these places.
//// - The tiers: Spell4 85638 and 85639 are in stack group 2318, cap 1, at priorities 100 and
////   200 (`Spell4StackGroup`), so the higher takes the lower one's place.
//// - A set spell's level folds that set's runes in slot order, level = (level x power + rune
////   level x rune power) / total power, rounded down at each rune (`0x14040c0b0`).
//// - 0x93a carries the changed properties (`opcode.0x93a`), 0x7ff starts a cast and 0x7fe
////   ends it.

import character/world_entry_support
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/worn_gear.{SetSpell}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/copy
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies
import genesis_prime/unit/spell/casting
import genesis_prime/unit/spell/passed_in_value
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import root/unit_take_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/rune_set_support as runes
import support/worn_item_support
import tools/owned_test

const lower_tier = 85_638

const higher_tier = 85_639

/// The equip spell of Item2 91747 and 85762 (ItemSpecial 9402), a worn item's.
const worn_spell = 82_325

const proxy_effect = 26

/// The standing spells the player wearing `items` wants among the two tiers and the worn
/// items' spell, in order, each with what it is pressed from.
fn wanted(
  tables tables,
  items items: List(HeldItem),
) -> List(#(Int, Option(cast_state.PressedFrom))) {
  let #(_, entered) =
    world_entry_support.entry(
      tables:,
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
    )
  let entered =
    unit_state.State(
      ..entered,
      copies: copies.Copies(
        ..entered.copies,
        gear: gear.of_items(tables:, items:, level: 1),
      ),
    )
  casting.wanted_of(
    entered:,
    tables:,
    plans: spell_plan.plans_with_later(tables),
  ).standing
  |> list.map(fn(standing) { #(standing.spell.spell4_id.value, standing.from) })
  |> list.filter(fn(standing) {
    list.contains([lower_tier, higher_tier, worn_spell], standing.0)
  })
}

fn spells(tables tables, items items: List(HeldItem)) -> List(Int) {
  list.map(wanted(tables:, items:), fn(standing) { standing.0 })
}

fn set_spells(tables tables, items items: List(HeldItem)) {
  gear.of_items(tables:, items:, level: 1).set_spells
  |> list.sort(fn(first, second) {
    int.compare(first.spell4_id, second.spell4_id)
  })
}

pub fn each_set_spell_stands_once_and_a_higher_tier_takes_the_lower_ones_place_test() -> Nil {
  use <- owned_test.run(120_000)
  let tables = fixture_tables.shared()
  let power3 = [runes.chest([runes.set52_power2, runes.set52_a])]
  let power2 = [runes.chest([runes.set52_power2, 0])]
  assert spells(tables:, items: power3) == [higher_tier]
    as "the higher tier takes the lower one's place"
  assert spells(tables:, items: power2) == [lower_tier]
    as "and a rune taken out gives the lower one again"
  assert spells(
      tables:,
      items: worn_item_support.held_items(items: [
        #(85_762, 0, 15),
        #(91_747, 0, 16),
      ]),
    )
    == [worn_spell, worn_spell]
    as "a group with no rune or set spell is left as it is"
  // Set 3's first bonus made to name set 52's first spell. Set 3's rune has level 30 and
  // set 52's level 80.
  fixture_tables.changed(
    table: "ItemSetBonus",
    id: 14,
    with: [
      #("spell4Id", Integer(lower_tier)),
      #("unitProperty2Id", Integer(0)),
    ],
    body: fn(tables) {
      list.each(
        [
          [runes.set3_power2, runes.set52_a, runes.set52_b],
          [runes.set52_a, runes.set52_b, runes.set3_power2],
        ],
        fn(ids) {
          assert set_spells(tables:, items: [runes.chest(ids)])
            == [SetSpell(lower_tier, 80)]
            as "two sets that name one spell give it once, at the higher level"
          assert spells(tables:, items: [runes.chest(ids)]) == [lower_tier]
        },
      )
    },
  )
  fixture_tables.changed(
    table: "Item2",
    id: runes.set52_power2,
    with: [#("powerLevel", Integer(90))],
    body: fn(tables) {
      let two_items = [
        runes.second_chest([runes.set52_a, runes.set52_b]),
        runes.legs([runes.set52_power2, 0]),
      ]
      assert set_spells(tables:, items: two_items) == [SetSpell(lower_tier, 90)]
        as "two items that name one spell give it once, at the higher level"
    },
  )
  fixture_tables.changes(
    edits: [
      #("Item2", runes.set52_a, [#("powerLevel", Integer(10))]),
      #("Item2", runes.set52_b, [#("powerLevel", Integer(15))]),
      #("Item2", runes.set52_c, [#("powerLevel", Integer(20))]),
    ],
    body: fn(tables) {
      let in_order = [
        runes.chest([runes.set52_a, runes.set52_b, runes.set52_c]),
      ]
      assert set_spells(tables:, items: in_order)
        == [SetSpell(lower_tier, 14), SetSpell(higher_tier, 14)]
        as "10 and 15 give 12, then 12, 12 and 20 give 14"
      assert set_spells(tables:, items: [
          runes.chest([runes.set52_a, runes.set52_c, runes.set52_b]),
        ])
        == [SetSpell(lower_tier, 15), SetSpell(higher_tier, 15)]
        as "the slot order counts"
      assert wanted(tables:, items: in_order)
        == [
          #(
            higher_tier,
            Some(cast_state.Item(
              item_level: 14,
              passed_in: passed_in_value.of_level(tables:, level: 14),
            )),
          ),
        ]
        as "the spell is pressed from the set's level"
    },
  )
  // The higher tier's effect made a Proxy to itself, which no plan is built for.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 225_168,
    with: [
      #("effectType", Integer(proxy_effect)),
      #("dataBits00", Integer(higher_tier)),
    ],
    body: fn(tables) {
      assert !dict.has_key(spell_plan.standing_plans(tables), higher_tier)
        as "the setup: the higher tier is not planned"
      assert spells(tables:, items: power3) == [lower_tier]
        as "a higher tier the plans lack leaves the lower one standing"
    },
  )
  // The worn item's spell put in the tiers' group at the lower tier's priority.
  fixture_tables.changed(
    table: "Spell4",
    id: worn_spell,
    with: [
      #("spell4StackGroupId", Integer(2318)),
      #("stackPriority", Integer(100)),
    ],
    body: fn(tables) {
      let items =
        list.append(
          power2,
          worn_item_support.held_items(items: [#(91_747, 0, 16)]),
        )
      assert spells(tables:, items:) == [worn_spell]
        as "at equal priority the worn item's spell stays and the set's does not start"
    },
  )
}

fn ids(outs outs: List(Out)) -> List(Int) {
  list.map(out.frames(outs:), fn(frame) { frame.message_id })
}

fn standing_ids(unit unit: unit_state.State) -> List(Int) {
  dict.values(unit.cast.standing)
  |> list.map(fn(key) { key.spell4_id })
  |> list.filter(fn(id) { list.contains([lower_tier, higher_tier], id) })
}

fn cast_of(unit unit: unit_state.State) -> List(Int) {
  dict.to_list(unit.cast.standing)
  |> list.filter_map(fn(entry) {
    case { entry.1 }.spell4_id == higher_tier {
      True -> Ok(entry.0)
      False -> Error(Nil)
    }
  })
}

pub fn a_gear_copy_that_reaches_a_bonus_sends_the_properties_and_starts_the_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let copied = fn(unit: unit_state.State, worn: gear.Gear) {
    unit_take_support.take(
      state: unit,
      input: unit_input.FromCharacter(
        message: unit_message.Copy(
          from: unit_take_support.the_character(),
          revision: unit.copies.revisions.gear + 1,
          change: copy.GearChanged(gear: worn),
          before: [],
        ),
      ),
    )
  }
  let of = fn(items) { gear.of_items(tables:, items:, level: 1) }
  let bare = of([runes.chest([0, 0, 0])])
  let reached =
    of([
      runes.chest([runes.set3_power2, runes.set52_power2, runes.set52_a]),
    ])
  let start = copied(unit_take_support.entered(), bare).0
  let #(geared, outs) = copied(start, reached)
  assert list.contains(ids(outs:), 0x093A) as "the properties are told"
  assert list.contains(ids(outs:), 0x07FF) as "and the spell starts"
  assert standing_ids(geared) == [higher_tier]
  let assert Ok(most) = gear.max_health(tables:, gear: reached, level: 1)
    as "CreatureLevel has row 1"
  assert player_life.vitals(life: geared.life).max_health == most
  // The same set's runes worn in another item, at the same level.
  let moved =
    of([
      runes.second_chest([runes.set3_power2, 0]),
      runes.legs([runes.set52_power2, runes.set52_a]),
    ])
  assert moved.set_spells == reached.set_spells
    as "the setup: the same spells at the same levels"
  let #(kept, outs) = copied(geared, moved)
  assert !list.contains(ids(outs:), 0x07FF)
    && !list.contains(ids(outs:), 0x07FE)
    as "the same level from another item keeps the cast"
  assert cast_of(kept) == cast_of(geared)
  let lowered =
    worn_gear.Gear(
      ..moved,
      set_spells: list.map(moved.set_spells, fn(spell) {
        SetSpell(..spell, level: 70)
      }),
    )
  let #(restarted, outs) = copied(kept, lowered)
  assert list.contains(ids(outs:), 0x07FE) && list.contains(ids(outs:), 0x07FF)
    as "another level ends the cast and starts it again"
  assert cast_of(restarted) != cast_of(kept)
  let #(after, outs) = copied(restarted, bare)
  assert list.contains(ids(outs:), 0x07FE) as "the reverse ends it"
  assert list.contains(ids(outs:), 0x093A)
  assert standing_ids(after) == []
  assert player_life.vitals(life: after.life).max_health
    == player_life.vitals(life: start.life).max_health
}
