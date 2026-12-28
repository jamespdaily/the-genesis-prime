//// What the owner's client is told of its bot (genesis_prime/unit/summon/summoned_unit):
//// the create of a unit of type 24, the pet bars and 0x68 at its start, the bars cleared,
//// 0x77f and 0x355 at its end. The client adds a pet by 0x68 and takes one from its pets by 0x77f alone
//// (`opcode.0x68`, `0x1403b6de0.pets`).

import genesis_prime/data/message/action_bar_shortcuts.{ActionBarShortcuts}
import genesis_prime/data/message/float32
import genesis_prime/data/message/pet_added
import genesis_prime/data/message/pet_removed
import genesis_prime/data/message/unit_create_pet
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/message/unit_stat.{type UnitStat}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/spell/summon
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/summon/summoned_unit
import gleam/int
import gleam/list
import gleam/option.{None}
import support/fixture_tables
import support/pet_support
import support/place_support
import tools/owned_test
import unit/cast/cast_support

const bot_unit_id = 1_073_748_992

const owner_unit_id = 7

/// The state with the pet out and no bot.
fn pet_out() -> summoned_unit.State {
  holding(cast_support.vind_pup_summon())
}

fn pet() -> unit_news.Pet {
  unit_news.Pet(
    ..pet_support.pet(),
    place: place_support.live_character_place(),
  )
}

fn bot_summon() -> summon.Summon {
  pet_support.summon(bot_unit_id, 27_002)
}

/// The state with the bot out.
fn out() -> summoned_unit.State {
  holding(bot_summon())
}

fn holding(summon: summon.Summon) -> summoned_unit.State {
  summoned_unit.added(state: summoned_unit.new(), summon:, pet: pet())
}

fn bar(body: BitArray) -> action_bar_shortcuts.ActionBarShortcuts {
  let assert Ok(sent) = action_bar_shortcuts.decode(body)
    as "a 0x16c of the client's layout"
  sent
}

pub fn the_owner_is_told_the_unit_and_then_the_pet_test() -> Nil {
  use <- owned_test.run(5000)
  let assert [
    Frame(create_id, create_body),
    Frame(command_id, command_bar),
    Frame(own_id, own_bar),
    Frame(added_id, added_body),
  ] =
    summoned_unit.made_frames(
      state: out(),
      summon: bot_summon(),
      pet: pet(),
      server_time_ms: 90_000,
    )
    as "the create, the bars, then 0x68: PetSpawned lists only pets whose unit exists"
  assert #(command_id, own_id) == #(0x16c, 0x16c)
  assert bar(command_bar) == ActionBarShortcuts(1, 299, bot_unit_id)
  assert bar(own_bar) == ActionBarShortcuts(2, 499, bot_unit_id)
  assert #(create_id, added_id) == #(0x262, 0x68)
  let assert Ok(create) = unit_create_pet.decode(create_body)
  assert create.unit_id == bot_unit_id
  assert create.owner_unit_id == owner_unit_id
  assert create.creature_id == 42_683
  assert create.tail.server_time_estimate_start == 90_000
    as "the client takes a sample of the server's time from each create"
  assert list.contains(
    create.tail.stats,
    unit_fields.integer_stat(stat_id: unit_fields.health_stat, value: 512),
  )
  assert list.contains(
    create.tail.stats,
    unit_fields.integer_stat(stat_id: unit_fields.level_stat, value: 50),
  )
  let health = float32.to_bits(512.0)
  assert list.contains(
    create.tail.properties,
    UnitProperty(property_id: 7, base: health, value: health),
  )
    as "Base Health, else the bot's maximum health is 1"
  assert #(create.tail.display_info_id, create.tail.faction_id)
    == #(31_000, 167)
  assert pet_added.decode(added_body)
    == Ok(pet_added.PetAdded(
      unit_id: bot_unit_id,
      spell4_id: 42_814,
      valid_stances: 0x1f,
      stance: 0x01,
    ))
}

pub fn leaving_the_map_tells_the_owner_each_pet_is_gone_test() -> Nil {
  use <- owned_test.run(5000)
  let assert [
    Frame(own_id, own_bar),
    Frame(removed_id, removed_body),
    Frame(command_id, command_bar),
    Frame(gone_id, gone_body),
  ] = summoned_unit.gone_frames(state: out(), summon: bot_summon())
    as "its bar cleared, 0x77f while the unit still exists, the command bar, then 0x355"
  assert #(own_id, removed_id, command_id, gone_id)
    == #(0x16c, 0x77f, 0x16c, 0x355)
  assert bar(own_bar) == ActionBarShortcuts(2, 0, 0)
  assert bar(command_bar) == ActionBarShortcuts(1, 0, 0)
  assert pet_removed.decode(removed_body)
    == Ok(pet_removed.PetRemoved(unit_id: bot_unit_id))
  let assert Ok(destroyed) = unit_destroyed.decode(gone_body)
  assert destroyed.unit_id == bot_unit_id
}

pub fn a_pet_shows_no_pet_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert cast_support.ids(summoned_unit.made_frames(
      state: pet_out(),
      summon: cast_support.vind_pup_summon(),
      pet: pet(),
      server_time_ms: 90_000,
    ))
    == [0x262, 0x68]
    as "a pet alone has no bar of its own and shows no command bar"
  let dismiss_all = fn(state) {
    summoned_unit.command(state:, tables:, bar: 1, slot: 2)
  }
  assert dismiss_all(pet_out()) == Error(Nil) as "the command bar is not shown"
  // With a bot out too, the commands name the bot alone.
  let both =
    summoned_unit.added(state: pet_out(), summon: bot_summon(), pet: pet())
  assert dismiss_all(both) == Ok(summoned_unit.DismissAllButton)
  assert list.map(summoned_unit.bots(both), fn(one) { one.summon.unit_id })
    == [bot_unit_id]
    as "what Dismiss All and Go To name"
  assert list.length(summoned_unit.bots(summoned_unit.go_to(both, pet().place)))
    == 1
  let #(_, frames, refused) =
    summoned_unit.stance_picked(state: both, unit_id: 0, bits: 0x02, now_ms: 0)
  assert refused == None
  assert cast_support.ids(frames) == [0x68f]
    as "a stance for all answers for the bot only"
}

pub fn a_pet_is_told_as_a_unit_and_then_as_a_pet_test() -> Nil {
  use <- owned_test.run(5000)
  let assert [Frame(create_id, create_body), Frame(added_id, added_body)] =
    summoned_unit.made_frames(
      state: pet_out(),
      summon: cast_support.vind_pup_summon(),
      pet: pet(),
      server_time_ms: 90_000,
    )
    as "0x262, then 0x68: PetSpawned lists only pets whose unit exists"
  assert #(create_id, added_id) == #(0x262, 0x68)
  let assert Ok(create) = unit_create_pet.decode(create_body)
  assert #(create.unit_id, create.owner_unit_id)
    == #(cast_support.first_pet_unit_id, owner_unit_id)
  // bezgelor's pet that is no bot: no valid stance, and Assist.
  assert pet_added.decode(added_body)
    == Ok(pet_added.PetAdded(
      unit_id: cast_support.first_pet_unit_id,
      spell4_id: 78_503,
      valid_stances: 0,
      stance: 0x01,
    ))
  let assert [Frame(removed_id, removed_body), Frame(gone_id, gone_body)] =
    summoned_unit.gone_frames(
      state: pet_out(),
      summon: cast_support.vind_pup_summon(),
    )
    as "0x77f while the unit still exists, then 0x355"
  assert #(removed_id, gone_id) == #(0x77f, 0x355)
  assert pet_removed.decode(removed_body)
    == Ok(pet_removed.PetRemoved(unit_id: cast_support.first_pet_unit_id))
  let assert Ok(destroyed) = unit_destroyed.decode(gone_body)
  assert destroyed.unit_id == cast_support.first_pet_unit_id
}

/// The health and Base Health of the create the owner is written for a summon of the creature,
/// for an owner of this level whose maximum health is 9000.
fn created_health(
  creature_id: Int,
  level: Int,
) -> #(List(UnitStat), List(Int)) {
  let summon =
    summon.Summon(
      ..bot_summon(),
      bot: summon.Bot(creature_id: Creature2Id(creature_id), attack: None),
    )
  let assert Ok(pet) =
    summoned_unit.pet_of(
      tables: fixture_tables.shared(),
      summon:,
      owner_unit_id:,
      owner_max_health: 9000,
      level:,
      faction_id: 167,
      place: place_support.live_character_place(),
    )
    as "the creature's rows give a unit"
  let assert [Frame(0x262, body), ..] =
    summoned_unit.made_frames(
      state: summoned_unit.added(state: summoned_unit.new(), summon:, pet:),
      summon:,
      pet:,
      server_time_ms: 90_000,
    )
  let assert Ok(create) = unit_create_pet.decode(body)
  #(
    list.filter(create.tail.stats, fn(stat) {
      stat.stat_id == unit_fields.health_stat
    }),
    list.filter_map(create.tail.properties, fn(property) {
      case property.property_id {
        7 -> Ok(property.base)
        _ -> Error(Nil)
      }
    }),
  )
}

pub fn each_bot_is_created_with_its_owners_maximum_health_test() -> Nil {
  use <- owned_test.run(5000)
  // Creature2ArcheType 18, every bot's, multiplies Base Health by 0 (0x1404585c0), and the
  // client creates a unit of type 24 with health 0 dead (0x140457bc5).
  use creature_id <- list.each([
    42_682, 42_683, 42_684, 42_685, 59_845, 59_846, 59_847, 59_848,
  ])
  use level <- list.each([10, 50])
  assert created_health(creature_id, level)
    == #(
      [unit_fields.integer_stat(stat_id: unit_fields.health_stat, value: 9000)],
      [float32.to_bits(9000.0)],
    )
    as { "bot " <> int.to_string(creature_id) }
}

pub fn a_summoned_creature_with_health_of_its_own_keeps_it_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let assert Ok(#(own, _)) =
    pet_unit.body_at(tables:, creature_id: Creature2Id(19_308), level: 10)
  assert own > 0 && own != 9000 as "the rows give the creature its own health"
  assert created_health(19_308, 10)
    == #(
      [unit_fields.integer_stat(stat_id: unit_fields.health_stat, value: own)],
      [float32.to_bits(int.to_float(own))],
    )
}
