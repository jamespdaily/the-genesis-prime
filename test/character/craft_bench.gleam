//// A crafter at a station, as the plain craft's tests plant one: a level 10 character of the
//// fixture with a book, known schematics, a satchel and bags, beside a station whose window it
//// holds. By default it is a Technologist who knows recipe 1243 and holds nothing to make it.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/unit/sight/shown
import gleam/list
import gleam/option.{type Option, Some}
import gleam/set
import shared/item/item_charge_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/trainer_support as trainers

/// Creature2 56722: a station of tradeskill 1.
pub const weapons_station = 56_722

/// The plain recipe the most tests use.
pub const weapon = 1243

/// The material ids of recipe 1243's satchel materials, Item2 14781 and 14982.
pub const metal_id = 11

pub const cloth_id = 107

/// The first guid of the stacks planted in the bags.
pub const first_guid = 9001

/// What a test plants: the station, the player's reach to it, the book and the schematics, the
/// satchel and the stacks in the bags (an item and a count each, planted from slot 0 with the guids
/// from 9001), and the window held.
pub type Setup {
  Setup(
    station: Int,
    gap: Float,
    tradeskills: List(store.HeldTradeskill),
    schematics: List(Int),
    satchel: List(store.HeldMaterial),
    bags: List(#(Int, Int)),
    window: Option(interaction.OpenWindow),
    quests: List(store.QuestRow),
  )
}

/// A character of tradeskill 16 at 0 experience who knows recipe 1243 and holds nothing to make
/// it, at a station in reach whose window it holds.
pub fn setup() -> Setup {
  Setup(
    station: weapons_station,
    gap: 1.0,
    tradeskills: [
      store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
    ],
    schematics: [weapon],
    satchel: [],
    bags: [],
    window: Some(interaction.Station(unit_id: trainers.unit)),
    quests: [],
  )
}

/// The materials of recipe 1243 for one craft: ten of the metal and four of the cloth.
pub fn weapon_materials() -> Setup {
  Setup(..setup(), satchel: [
    store.HeldMaterial(material_id: metal_id, count: 10),
    store.HeldMaterial(material_id: cloth_id, count: 4),
  ])
}

pub type Bench {
  Bench(state: State, rules: Rules, picture: shown.Picture)
}

pub fn bench(setup setup: Setup, tables tables: table_store.Tables) -> Bench {
  let #(player, rules) =
    driver.a_player_in(tables:, level: 10, quests: setup.quests)
  let kept =
    list.filter(player.character.items, fn(item) { item.location != 1 })
  let planted = item_charge_support.bag_stacks(stacks: setup.bags, first_guid:)
  Bench(
    state: State(
      ..player.character,
      items: list.append(kept, planted),
      tradeskills: setup.tradeskills,
      schematics: set.from_list(setup.schematics),
      materials: setup.satchel,
      window: setup.window,
    ),
    rules: trainers.rules_with_the_vendor(rules:),
    picture: trainers.picture_with_the_vendor(
      creature_id: setup.station,
      gap: setup.gap,
    ),
  )
}

/// The craft message of the attached unit, the station being the unit of the picture.
pub fn craft_message(
  bench bench: Bench,
  schematic schematic: Int,
  count count: Int,
) -> character_message.Message {
  character_message.Craft(
    from: bench.state.unit,
    station: trainers.unit,
    schematic:,
    count:,
    facts: facts_support.at(picture: bench.picture, now_ms: 1000),
  )
}

/// A Weaponsmith's circuit figures for its weapon, item type 51, with no talent.
pub fn untalented(tables tables: table_store.Tables) -> circuit.Values {
  circuit.values(
    tables:,
    bonuses: talent_bonus.of(picks: [], tables:),
    tradeskill_id: 1,
    output_type_id: 51,
  )
}
