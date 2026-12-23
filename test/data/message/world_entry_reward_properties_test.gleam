//// What world entry sends in 0x092C, the player's reward properties
//// (`genesis_prime/character/world_entry`, `genesis_prime/shared/item/reward_property`).
//// Expected values come from these places.
//// - `opcode.0x92c.bag_slots`: the client reads each allowance from the integer
////   properties it was sent, data 0: Hybrid tier 1 gives the 17 of
////   `reward_property_test` (Trading 14 = 1 from row 60, ActiveContractSlots 37
////   = 4 from row 226, BagSlots 26 = 4, BankSlots 13 = 2, and the rest).
//// - `lua.AccountItemLib.GetPremiumTier.users`: the tier 0x097F sends is the
////   tier the client reads the premium values for, so the values 0x92C carries
////   are those of that tier.
//// - The body is the schema's layout (`schema.toml`, 0x140c1f178): an 8-bit count
////   of entries, and for each the property in 6 bits, the data in 32, the value as
////   a 2-bit type 1 and 32 bits, and an 8-bit count of modifiers, each value
////   starting at the next bit, least significant bit first. 17 entries are
////   8 + 17 x (6 + 32 + 2 + 32 + 8) = 1,368 bits, 171 bytes.
//// - The message comes once per play, after 0x19B (the unit that is the player).
////   Where in the entry burst the client wants it is not proven by the client; the
////   server's place is the one `world_entry` states.

import character/world_entry_support
import genesis_prime/data/message/premium_tier.{PremiumTier}
import genesis_prime/data/message/reward_properties.{RewardProperties}
import genesis_prime/data/message/reward_property_entry.{RewardPropertyEntry}
import genesis_prime/data/message/reward_property_integer.{RewardPropertyInteger}
import genesis_prime/link/character_select
import genesis_prime/platform/socket/frame
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/item/reward_property
import gleam/bit_array
import gleam/list
import support/character_support
import support/character_tables
import tools/owned_test
import unit/cast/cast_support

fn reward_property_frame() -> frame.Frame {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(effects, _) = world_entry_support.entry(tables:, character:)
  world_entry_support.only_frame(
    frames: world_entry_support.frames_of(effects:),
    message_id: reward_properties.message_id,
  )
}

pub fn entry_sends_every_reward_property_the_tier_gives_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(effects, _) = world_entry_support.entry(tables:, character:)
  let frames = world_entry_support.frames_of(effects:)
  let frame =
    world_entry_support.only_frame(
      frames:,
      message_id: reward_properties.message_id,
    )
  let integer = fn(property_id, value) {
    RewardPropertyEntry(
      property_id:,
      data: 0,
      value: RewardPropertyInteger(value:),
      modifiers: [],
    )
  }
  assert reward_properties.decode(frame.body)
    == Ok(
      RewardProperties(properties: [
        integer(11, 4),
        integer(12, 1),
        integer(13, 2),
        integer(14, 1),
        integer(15, 30),
        integer(16, 30),
        integer(17, 30),
        integer(18, 1),
        integer(19, 1),
        integer(21, 1),
        integer(23, 1),
        integer(25, 250),
        integer(26, 4),
        integer(28, 1),
        integer(29, 2),
        integer(35, 5),
        integer(37, 4),
      ]),
    )
    as "the 17 integer properties of Hybrid tier 1 in ascending id order, each with data 0 and no modifiers"
  assert bit_array.byte_size(frame.body) == 171
    as "8 + 17 x 80 bits by the schema's layout"
  let ids = cast_support.ids(frames:)
  let after_the_player_unit = list.drop_while(ids, fn(id) { id != 0x019B })
  assert list.contains(after_the_player_unit, 0x092C)
    as "0x92C is sent after 0x19B"
  assert list.count(ids, fn(id) { id == 0x092C }) == 1 as "once per play"
}

pub fn the_premium_tier_and_the_reward_values_name_the_same_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    character_select.listed(
      asking,
      character_support.unequipped([]),
      filetime: 133_900_000_000_000_000,
      realm_id: 1,
      max_characters: 2,
      character_slots: 6,
      account_currencies: [],
      tables: character_tables.shared(),
    )
  let assert Ok(character_select.Send(frame: tier_frame)) =
    list.find(effects, fn(effect) {
      case effect {
        character_select.Send(frame:) ->
          frame.message_id == premium_tier.message_id
        character_select.Ask(..)
        | character_select.Warn(..)
        | character_select.TellGuilds(..) -> False
      }
    })
  let assert Ok(PremiumTier(tier:)) = premium_tier.decode(tier_frame.body)
  let sent = reward_property_frame()
  let assert Ok(carried) = reward_properties.decode(sent.body)
  assert carried
    == reward_property.message(values: reward_property.premium_values(
      tables: character_tables.shared(),
      system: 1,
      tier:,
    ))
    as "the values 0x92C carries are the premium values of the tier 0x097F sent, so Trading is 1 only if that tier is 1"
  assert list.any(carried.properties, fn(entry) {
    entry.property_id == 14 && entry.value == RewardPropertyInteger(value: 1)
  })
    as "Trading (14) is 1 at the tier sent"
}
