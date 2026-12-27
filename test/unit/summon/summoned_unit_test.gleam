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
import genesis_prime/data/table/id.{
  Creature2Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/spell/summon
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/summon/summoned_unit
import gleam/list
import gleam/option.{None}
import support/place_support
import tools/owned_test

const bot_unit_id = 1_073_748_992

const owner_unit_id = 7

fn summon() -> summon.Summon {
  summon.Summon(
    key: summon.Key(cast_id: 1, effect_id: Spell4EffectsId(97_661), phase: 0),
    unit_id: bot_unit_id,
    spell4_id: Spell4Id(42_814),
    spell4_base: Spell4BaseId(27_002),
    bot: summon.Bot(creature_id: Creature2Id(42_683), attack: None),
    limiter: None,
  )
}

fn pet() -> unit_news.Pet {
  unit_news.Pet(
    owner_unit_id:,
    creature_id: Creature2Id(42_683),
    health: 512,
    level: 50,
    display_info_id: 31_000,
    faction_id: 167,
    place: place_support.live_character_place(),
  )
}

/// The state with the bot out.
fn out() -> summoned_unit.State {
  summoned_unit.added(state: summoned_unit.new(), summon: summon(), pet: pet())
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
      summon: summon(),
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
  ] = summoned_unit.gone_frames(state: out(), summon: summon())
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
