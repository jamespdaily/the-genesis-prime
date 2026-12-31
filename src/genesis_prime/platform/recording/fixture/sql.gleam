//// This module contains the code to run the sql queries defined in
//// `./src/genesis_prime/platform/recording/fixture/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import gleam/option.{type Option}
import pog

/// A row you get from running the `account_sequence` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/account_sequence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AccountSequenceRow {
  AccountSequenceRow(last_value: Int, is_called: Bool)
}

/// Where the account id sequence stands: the last value it gave (or the value it
/// gives first, when it has given none) and whether it has given one, which the
/// fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
/// with `setval`, so an account a replay makes gets the id it got live.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn account_sequence(
  db: pog.Connection,
) -> Result(pog.Returned(AccountSequenceRow), pog.QueryError) {
  let decoder = {
    use last_value <- decode.field(0, decode.int)
    use is_called <- decode.field(1, decode.bool)
    decode.success(AccountSequenceRow(last_value:, is_called:))
  }

  "-- Where the account id sequence stands: the last value it gave (or the value it
-- gives first, when it has given none) and whether it has given one, which the
-- fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
-- with `setval`, so an account a replay makes gets the id it got live.
select last_value, is_called from account_account_id_seq;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AccountsNamedRow {
  AccountsNamedRow(
    account_id: Int,
    login_name: String,
    srp_salt: BitArray,
    srp_verifier: BitArray,
    game_account_id: String,
  )
}

/// The accounts with these login names, in the order of their ids, with every
/// column the fixture of a recorded session keeps
/// (genesis_prime/platform/recording/fixture): the id the session's rows name, the
/// login name, the SRP salt and verifier and the game account's GUID as its
/// 8-4-4-4-12 text. `created_at` is left out: it is the time a row was made,
/// which no flow reads.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(AccountsNamedRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    use login_name <- decode.field(1, decode.string)
    use srp_salt <- decode.field(2, decode.bit_array)
    use srp_verifier <- decode.field(3, decode.bit_array)
    use game_account_id <- decode.field(4, decode.string)
    decode.success(AccountsNamedRow(
      account_id:,
      login_name:,
      srp_salt:,
      srp_verifier:,
      game_account_id:,
    ))
  }

  "-- The accounts with these login names, in the order of their ids, with every
-- column the fixture of a recorded session keeps
-- (genesis_prime/platform/recording/fixture): the id the session's rows name, the
-- login name, the SRP salt and verifier and the game account's GUID as its
-- 8-4-4-4-12 text. `created_at` is left out: it is the time a row was made,
-- which no flow reads.
select
  account_id,
  login_name,
  srp_salt,
  srp_verifier,
  game_account_id::text as game_account_id
from account
where login_name = any($1)
order by account_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `action_slots_of_characters_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/action_slots_of_characters_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ActionSlotsOfCharactersOfAccountsNamedRow {
  ActionSlotsOfCharactersOfAccountsNamedRow(
    character_id: Int,
    action_set: Int,
    slot: Int,
    spell4_base_id: Option(Int),
  )
}

/// The action slots saved for the characters of the accounts with these login names,
/// in the order of their characters, sets and slots, with every column the fixture
/// of a recorded session keeps (genesis_prime/platform/recording/fixture): the
/// character, the set, the slot and the ability, NULL for an empty slot.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn action_slots_of_characters_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(
  pog.Returned(ActionSlotsOfCharactersOfAccountsNamedRow),
  pog.QueryError,
) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use action_set <- decode.field(1, decode.int)
    use slot <- decode.field(2, decode.int)
    use spell4_base_id <- decode.field(3, decode.optional(decode.int))
    decode.success(ActionSlotsOfCharactersOfAccountsNamedRow(
      character_id:,
      action_set:,
      slot:,
      spell4_base_id:,
    ))
  }

  "-- The action slots saved for the characters of the accounts with these login names,
-- in the order of their characters, sets and slots, with every column the fixture
-- of a recorded session keeps (genesis_prime/platform/recording/fixture): the
-- character, the set, the slot and the ability, NULL for an empty slot.
select
  character_id,
  action_set::int as action_set,
  slot::int as slot,
  spell4_base_id
from character_action_slot
where character_id in (
  select character_id
  from character
  where account_id in (
    select account_id from account where login_name = any($1)
  )
)
order by character_id, action_set, slot;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `character_item_sequence` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/character_item_sequence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CharacterItemSequenceRow {
  CharacterItemSequenceRow(last_value: Int, is_called: Bool)
}

/// Where the item guid sequence stands: the last value it gave (or the value it
/// gives first, when it has given none) and whether it has given one, which the
/// fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
/// with `setval`, so an item a replay makes gets the guid it got live.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn character_item_sequence(
  db: pog.Connection,
) -> Result(pog.Returned(CharacterItemSequenceRow), pog.QueryError) {
  let decoder = {
    use last_value <- decode.field(0, decode.int)
    use is_called <- decode.field(1, decode.bool)
    decode.success(CharacterItemSequenceRow(last_value:, is_called:))
  }

  "-- Where the item guid sequence stands: the last value it gave (or the value it
-- gives first, when it has given none) and whether it has given one, which the
-- fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
-- with `setval`, so an item a replay makes gets the guid it got live.
select last_value, is_called from character_item_item_guid_seq;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `character_sequence` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/character_sequence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CharacterSequenceRow {
  CharacterSequenceRow(last_value: Int, is_called: Bool)
}

/// Where the character id sequence stands: the last value it gave (or the value it
/// gives first, when it has given none) and whether it has given one, which the
/// fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
/// with `setval`, so a character a replay makes gets the id it got live.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn character_sequence(
  db: pog.Connection,
) -> Result(pog.Returned(CharacterSequenceRow), pog.QueryError) {
  let decoder = {
    use last_value <- decode.field(0, decode.int)
    use is_called <- decode.field(1, decode.bool)
    decode.success(CharacterSequenceRow(last_value:, is_called:))
  }

  "-- Where the character id sequence stands: the last value it gave (or the value it
-- gives first, when it has given none) and whether it has given one, which the
-- fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
-- with `setval`, so a character a replay makes gets the id it got live.
select last_value, is_called from character_character_id_seq;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `characters_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/characters_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CharactersOfAccountsNamedRow {
  CharactersOfAccountsNamedRow(
    character_id: Int,
    account_id: Int,
    session_epoch: Int,
    save_sequence: Int,
    name: String,
    gender: Int,
    race_id: Int,
    class_id: Int,
    faction_id: Int,
    level: Int,
    path: Int,
    world_id: Int,
    world_zone_id: Int,
    position_x: Float,
    position_y: Float,
    position_z: Float,
    rotation_yaw: Float,
    rotation_pitch: Float,
    rotation_roll: Float,
    look_labels: List(Int),
    look_values: List(Int),
    bones: List(Int),
    needs_rename: Bool,
    health: Option(Int),
    experience: Option(Int),
    bind_point_id: Int,
    rest_experience: Int,
    soldier_experience: Int,
    settler_experience: Int,
    scientist_experience: Int,
    explorer_experience: Int,
    unlocked_paths: Int,
    path_changed_at: Option(Int),
    shown_title_id: Int,
    input_key_set: Int,
    active_action_set: Int,
    return_world_id: Option(Int),
    return_world_zone_id: Option(Int),
    return_position_x: Option(Float),
    return_position_y: Option(Float),
    return_position_z: Option(Float),
    return_rotation_yaw: Option(Float),
    return_rotation_pitch: Option(Float),
    return_rotation_roll: Option(Float),
    copy_instance: Option(Int),
    friend_requests_blocked: Bool,
    holomark: Int,
    nameplate_guild_id: Option(Int),
    costume_index: Option(Int),
    last_saved_at_unix_ms: Int,
  )
}

/// The characters of the accounts with these login names, in the order of their
/// ids, with every column the fixture of a recorded session keeps
/// (genesis_prime/platform/recording/fixture): the id, the account it belongs to, the
/// session epoch that fences a stale save and the number of the last save of that
/// login, what the character list shows, where it stands and which way it faces,
/// its look and bones, its rename mark, the health and the experience it was
/// saved with (NULL when none was), its bind point (0 when it never bound), its
/// rested experience pool, the mask of the paths it has unlocked, the time of its
/// last path change (NULL when it never changed its path, in Unix milliseconds as
/// the column holds it), the title it shows (0 for none), the action set it plays and the
/// time of its last save, with the place it left for a plot (all eight columns
/// NULL when it has left for none), the dungeon copy its place lies in (NULL for none),
/// the costume it wears (NULL for none)
/// (`last_saved_at_unix_ms`,
/// in whole Unix milliseconds, the precision load_character.sql answers it at: a
/// replay applies the fixture later than the recording, and the entry counts the
/// time away from the recorded clock and this saved time, so the fixture keeps the
/// time and not the moment of the apply).
/// `created_at` is left out: it is the time a row was made, which no flow reads.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn characters_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(CharactersOfAccountsNamedRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use account_id <- decode.field(1, decode.int)
    use session_epoch <- decode.field(2, decode.int)
    use save_sequence <- decode.field(3, decode.int)
    use name <- decode.field(4, decode.string)
    use gender <- decode.field(5, decode.int)
    use race_id <- decode.field(6, decode.int)
    use class_id <- decode.field(7, decode.int)
    use faction_id <- decode.field(8, decode.int)
    use level <- decode.field(9, decode.int)
    use path <- decode.field(10, decode.int)
    use world_id <- decode.field(11, decode.int)
    use world_zone_id <- decode.field(12, decode.int)
    use position_x <- decode.field(13, decode.float)
    use position_y <- decode.field(14, decode.float)
    use position_z <- decode.field(15, decode.float)
    use rotation_yaw <- decode.field(16, decode.float)
    use rotation_pitch <- decode.field(17, decode.float)
    use rotation_roll <- decode.field(18, decode.float)
    use look_labels <- decode.field(19, decode.list(decode.int))
    use look_values <- decode.field(20, decode.list(decode.int))
    use bones <- decode.field(21, decode.list(decode.int))
    use needs_rename <- decode.field(22, decode.bool)
    use health <- decode.field(23, decode.optional(decode.int))
    use experience <- decode.field(24, decode.optional(decode.int))
    use bind_point_id <- decode.field(25, decode.int)
    use rest_experience <- decode.field(26, decode.int)
    use soldier_experience <- decode.field(27, decode.int)
    use settler_experience <- decode.field(28, decode.int)
    use scientist_experience <- decode.field(29, decode.int)
    use explorer_experience <- decode.field(30, decode.int)
    use unlocked_paths <- decode.field(31, decode.int)
    use path_changed_at <- decode.field(32, decode.optional(decode.int))
    use shown_title_id <- decode.field(33, decode.int)
    use input_key_set <- decode.field(34, decode.int)
    use active_action_set <- decode.field(35, decode.int)
    use return_world_id <- decode.field(36, decode.optional(decode.int))
    use return_world_zone_id <- decode.field(37, decode.optional(decode.int))
    use return_position_x <- decode.field(38, decode.optional(decode.float))
    use return_position_y <- decode.field(39, decode.optional(decode.float))
    use return_position_z <- decode.field(40, decode.optional(decode.float))
    use return_rotation_yaw <- decode.field(41, decode.optional(decode.float))
    use return_rotation_pitch <- decode.field(42, decode.optional(decode.float))
    use return_rotation_roll <- decode.field(43, decode.optional(decode.float))
    use copy_instance <- decode.field(44, decode.optional(decode.int))
    use friend_requests_blocked <- decode.field(45, decode.bool)
    use holomark <- decode.field(46, decode.int)
    use nameplate_guild_id <- decode.field(47, decode.optional(decode.int))
    use costume_index <- decode.field(48, decode.optional(decode.int))
    use last_saved_at_unix_ms <- decode.field(49, decode.int)
    decode.success(CharactersOfAccountsNamedRow(
      character_id:,
      account_id:,
      session_epoch:,
      save_sequence:,
      name:,
      gender:,
      race_id:,
      class_id:,
      faction_id:,
      level:,
      path:,
      world_id:,
      world_zone_id:,
      position_x:,
      position_y:,
      position_z:,
      rotation_yaw:,
      rotation_pitch:,
      rotation_roll:,
      look_labels:,
      look_values:,
      bones:,
      needs_rename:,
      health:,
      experience:,
      bind_point_id:,
      rest_experience:,
      soldier_experience:,
      settler_experience:,
      scientist_experience:,
      explorer_experience:,
      unlocked_paths:,
      path_changed_at:,
      shown_title_id:,
      input_key_set:,
      active_action_set:,
      return_world_id:,
      return_world_zone_id:,
      return_position_x:,
      return_position_y:,
      return_position_z:,
      return_rotation_yaw:,
      return_rotation_pitch:,
      return_rotation_roll:,
      copy_instance:,
      friend_requests_blocked:,
      holomark:,
      nameplate_guild_id:,
      costume_index:,
      last_saved_at_unix_ms:,
    ))
  }

  "-- The characters of the accounts with these login names, in the order of their
-- ids, with every column the fixture of a recorded session keeps
-- (genesis_prime/platform/recording/fixture): the id, the account it belongs to, the
-- session epoch that fences a stale save and the number of the last save of that
-- login, what the character list shows, where it stands and which way it faces,
-- its look and bones, its rename mark, the health and the experience it was
-- saved with (NULL when none was), its bind point (0 when it never bound), its
-- rested experience pool, the mask of the paths it has unlocked, the time of its
-- last path change (NULL when it never changed its path, in Unix milliseconds as
-- the column holds it), the title it shows (0 for none), the action set it plays and the
-- time of its last save, with the place it left for a plot (all eight columns
-- NULL when it has left for none), the dungeon copy its place lies in (NULL for none),
-- the costume it wears (NULL for none)
-- (`last_saved_at_unix_ms`,
-- in whole Unix milliseconds, the precision load_character.sql answers it at: a
-- replay applies the fixture later than the recording, and the entry counts the
-- time away from the recorded clock and this saved time, so the fixture keeps the
-- time and not the moment of the apply).
-- `created_at` is left out: it is the time a row was made, which no flow reads.
select
  character_id,
  account_id,
  session_epoch,
  save_sequence,
  name,
  gender::int as gender,
  race_id::int as race_id,
  class_id::int as class_id,
  faction_id,
  level,
  path::int as path,
  world_id,
  world_zone_id,
  position_x,
  position_y,
  position_z,
  rotation_yaw,
  rotation_pitch,
  rotation_roll,
  look_labels,
  look_values,
  bones,
  needs_rename,
  health,
  experience,
  bind_point_id,
  rest_experience,
  soldier_experience,
  settler_experience,
  scientist_experience,
  explorer_experience,
  unlocked_paths,
  path_changed_at,
  shown_title_id,
  input_key_set,
  active_action_set::int as active_action_set,
  return_world_id,
  return_world_zone_id,
  return_position_x,
  return_position_y,
  return_position_z,
  return_rotation_yaw,
  return_rotation_pitch,
  return_rotation_roll,
  copy_instance,
  friend_requests_blocked,
  holomark,
  nameplate_guild_id,
  costume_index,
  floor(extract(epoch from last_saved_at) * 1000)::bigint
    as last_saved_at_unix_ms
from character
where account_id in (
  select account_id from account where login_name = any($1)
)
order by character_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `crafted_items_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/crafted_items_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CraftedItemsOfAccountsNamedRow {
  CraftedItemsOfAccountsNamedRow(
    item_guid: Int,
    core_item2_id: Int,
    property_ids: List(Int),
    charges: List(Int),
    charge_step: Int,
    split: Int,
    crafter_character_id: Int,
  )
}

/// The crafted_item rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
/// order of their guids, with every column: what a crafted item keeps beside its row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn crafted_items_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(CraftedItemsOfAccountsNamedRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    use core_item2_id <- decode.field(1, decode.int)
    use property_ids <- decode.field(2, decode.list(decode.int))
    use charges <- decode.field(3, decode.list(decode.int))
    use charge_step <- decode.field(4, decode.int)
    use split <- decode.field(5, decode.int)
    use crafter_character_id <- decode.field(6, decode.int)
    decode.success(CraftedItemsOfAccountsNamedRow(
      item_guid:,
      core_item2_id:,
      property_ids:,
      charges:,
      charge_step:,
      split:,
      crafter_character_id:,
    ))
  }

  "-- The crafted_item rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
-- order of their guids, with every column: what a crafted item keeps beside its row.
select
  item_guid,
  core_item2_id,
  property_ids,
  charges,
  charge_step,
  split,
  crafter_character_id
from crafted_item
where item_guid in (
  select item_guid
  from character_item
  where character_id in (
    select character_id
    from character
    where account_id in (
      select account_id from account where login_name = any($1)
    )
  )
)
order by item_guid;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `currencies_of_characters_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/currencies_of_characters_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CurrenciesOfCharactersOfAccountsNamedRow {
  CurrenciesOfCharactersOfAccountsNamedRow(
    character_id: Int,
    currency_type_id: Int,
    amount: Int,
  )
}

/// The currencies held by the characters of the accounts with these login names,
/// in the order of their characters and types, with every column the fixture of a
/// recorded session keeps (genesis_prime/platform/recording/fixture): the character
/// that holds it, the currency type and the amount.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn currencies_of_characters_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(
  pog.Returned(CurrenciesOfCharactersOfAccountsNamedRow),
  pog.QueryError,
) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use currency_type_id <- decode.field(1, decode.int)
    use amount <- decode.field(2, decode.int)
    decode.success(CurrenciesOfCharactersOfAccountsNamedRow(
      character_id:,
      currency_type_id:,
      amount:,
    ))
  }

  "-- The currencies held by the characters of the accounts with these login names,
-- in the order of their characters and types, with every column the fixture of a
-- recorded session keeps (genesis_prime/platform/recording/fixture): the character
-- that holds it, the currency type and the amount.
select
  character_id,
  currency_type_id::int as currency_type_id,
  amount
from character_currency
where character_id in (
  select character_id
  from character
  where account_id in (
    select account_id from account where login_name = any($1)
  )
)
order by character_id, currency_type_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `item_runes_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/item_runes_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ItemRunesOfAccountsNamedRow {
  ItemRunesOfAccountsNamedRow(
    item_guid: Int,
    slot_word: Int,
    rune_item_ids: List(Int),
  )
}

/// The item_runes rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
/// order of their guids, with every column: the rune slots an item keeps beside its row once
/// its slots or runes were changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn item_runes_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(ItemRunesOfAccountsNamedRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    use slot_word <- decode.field(1, decode.int)
    use rune_item_ids <- decode.field(2, decode.list(decode.int))
    decode.success(ItemRunesOfAccountsNamedRow(
      item_guid:,
      slot_word:,
      rune_item_ids:,
    ))
  }

  "-- The item_runes rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
-- order of their guids, with every column: the rune slots an item keeps beside its row once
-- its slots or runes were changed.
select
  item_guid,
  slot_word,
  rune_item_ids
from item_runes
where item_guid in (
  select item_guid
  from character_item
  where character_id in (
    select character_id
    from character
    where account_id in (
      select account_id from account where login_name = any($1)
    )
  )
)
order by item_guid;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `items_of_characters_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/items_of_characters_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ItemsOfCharactersOfAccountsNamedRow {
  ItemsOfCharactersOfAccountsNamedRow(
    item_guid: Int,
    character_id: Int,
    item2_id: Int,
    location: Int,
    bag_index: Int,
    stack_count: Int,
    random_stats: Int,
    charges: Option(Int),
    item_flags: Int,
    expires_at_unix_ms: Option(Int),
    refund_until_unix_ms: Option(Int),
    refund_unit_price: Option(Int),
    refund_currency_type_id: Option(Int),
    durability_lost: Int,
  )
}

/// The items held by the characters of the accounts with these login names, in
/// the order of their guids, with every column the fixture of a recorded session
/// keeps (genesis_prime/platform/recording/fixture): the guid, the character that
/// holds it, the item's id, its place, its stack count, its random-stat word and its
/// charges (null for a row saved before the column existed), its flags byte and the Unix
/// milliseconds it runs out (null for an item that does not), and the three columns of its
/// refund (all null for a stack with no refund), and the points of durability it has lost.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn items_of_characters_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(ItemsOfCharactersOfAccountsNamedRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    use character_id <- decode.field(1, decode.int)
    use item2_id <- decode.field(2, decode.int)
    use location <- decode.field(3, decode.int)
    use bag_index <- decode.field(4, decode.int)
    use stack_count <- decode.field(5, decode.int)
    use random_stats <- decode.field(6, decode.int)
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.int)
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    use refund_until_unix_ms <- decode.field(10, decode.optional(decode.int))
    use refund_unit_price <- decode.field(11, decode.optional(decode.int))
    use refund_currency_type_id <- decode.field(12, decode.optional(decode.int))
    use durability_lost <- decode.field(13, decode.int)
    decode.success(ItemsOfCharactersOfAccountsNamedRow(
      item_guid:,
      character_id:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
      refund_until_unix_ms:,
      refund_unit_price:,
      refund_currency_type_id:,
      durability_lost:,
    ))
  }

  "-- The items held by the characters of the accounts with these login names, in
-- the order of their guids, with every column the fixture of a recorded session
-- keeps (genesis_prime/platform/recording/fixture): the guid, the character that
-- holds it, the item's id, its place, its stack count, its random-stat word and its
-- charges (null for a row saved before the column existed), its flags byte and the Unix
-- milliseconds it runs out (null for an item that does not), and the three columns of its
-- refund (all null for a stack with no refund), and the points of durability it has lost.
select
  item_guid,
  character_id,
  item2_id,
  location::int as location,
  bag_index,
  stack_count,
  random_stats,
  charges,
  item_flags::int as item_flags,
  expires_at_unix_ms,
  refund_until_unix_ms,
  refund_unit_price,
  refund_currency_type_id,
  durability_lost::int as durability_lost
from character_item
where character_id in (
  select character_id
  from character
  where account_id in (
    select account_id from account where login_name = any($1)
  )
)
order by item_guid;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `mail_sequence` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/mail_sequence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MailSequenceRow {
  MailSequenceRow(last_value: Int, is_called: Bool)
}

/// Where the mail id sequence stands: the last value it gave (or the value it
/// gives first, when it has given none) and whether it has given one, which the
/// fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
/// with `setval`, so a mail a replay makes gets the id it got live.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn mail_sequence(
  db: pog.Connection,
) -> Result(pog.Returned(MailSequenceRow), pog.QueryError) {
  let decoder = {
    use last_value <- decode.field(0, decode.int)
    use is_called <- decode.field(1, decode.bool)
    decode.success(MailSequenceRow(last_value:, is_called:))
  }

  "-- Where the mail id sequence stands: the last value it gave (or the value it
-- gives first, when it has given none) and whether it has given one, which the
-- fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
-- with `setval`, so a mail a replay makes gets the id it got live.
select last_value, is_called from \"character\".character_mail_mail_id_seq;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `quests_of_characters_of_accounts_named` query
/// defined in `./src/genesis_prime/platform/recording/fixture/sql/quests_of_characters_of_accounts_named.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type QuestsOfCharactersOfAccountsNamedRow {
  QuestsOfCharactersOfAccountsNamedRow(
    character_id: Int,
    quest_id: Int,
    state: Int,
    completed_at_microseconds: Int,
    placeholder_objective_id: Option(Int),
    tracked: Option(Bool),
    done_mask: Option(Int),
    progress: Option(List(Int)),
    quest_ms_left: Option(Int),
    objective_ms_left: Option(List(Int)),
    kill_mask: Option(List(Int)),
    used_objective: Option(List(Int)),
    used_spawn: Option(List(Int)),
  )
}

/// The quests recorded for the characters of the accounts with these login names,
/// in the order of their characters and quest ids, with every column the fixture
/// of a recorded session keeps (genesis_prime/platform/recording/fixture). A row of a
/// state but 1 and 2 has no active entry, so its active columns and its two arrays of objects
/// counted are NULL. Only a
/// completed row (state 3) has a time (`character_quest_completed_has_a_time`):
/// `completed_at_microseconds` is its Unix time in whole microseconds, the
/// column's own precision, and 0 for a row of another state, since squirrel cannot
/// type a computed column that may be NULL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn quests_of_characters_of_accounts_named(
  db: pog.Connection,
  arg_1: List(String),
) -> Result(pog.Returned(QuestsOfCharactersOfAccountsNamedRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use quest_id <- decode.field(1, decode.int)
    use state <- decode.field(2, decode.int)
    use completed_at_microseconds <- decode.field(3, decode.int)
    use placeholder_objective_id <- decode.field(4, decode.optional(decode.int))
    use tracked <- decode.field(5, decode.optional(decode.bool))
    use done_mask <- decode.field(6, decode.optional(decode.int))
    use progress <- decode.field(7, decode.optional(decode.list(decode.int)))
    use quest_ms_left <- decode.field(8, decode.optional(decode.int))
    use objective_ms_left <- decode.field(
      9,
      decode.optional(decode.list(decode.int)),
    )
    use kill_mask <- decode.field(10, decode.optional(decode.list(decode.int)))
    use used_objective <- decode.field(
      11,
      decode.optional(decode.list(decode.int)),
    )
    use used_spawn <- decode.field(12, decode.optional(decode.list(decode.int)))
    decode.success(QuestsOfCharactersOfAccountsNamedRow(
      character_id:,
      quest_id:,
      state:,
      completed_at_microseconds:,
      placeholder_objective_id:,
      tracked:,
      done_mask:,
      progress:,
      quest_ms_left:,
      objective_ms_left:,
      kill_mask:,
      used_objective:,
      used_spawn:,
    ))
  }

  "-- The quests recorded for the characters of the accounts with these login names,
-- in the order of their characters and quest ids, with every column the fixture
-- of a recorded session keeps (genesis_prime/platform/recording/fixture). A row of a
-- state but 1 and 2 has no active entry, so its active columns and its two arrays of objects
-- counted are NULL. Only a
-- completed row (state 3) has a time (`character_quest_completed_has_a_time`):
-- `completed_at_microseconds` is its Unix time in whole microseconds, the
-- column's own precision, and 0 for a row of another state, since squirrel cannot
-- type a computed column that may be NULL.
select
  character_id,
  quest_id,
  state::int as state,
  coalesce(floor(extract(epoch from completed_at) * 1000000), 0)::bigint
    as completed_at_microseconds,
  placeholder_objective_id,
  tracked,
  done_mask,
  progress,
  quest_ms_left,
  objective_ms_left,
  kill_mask,
  used_objective,
  used_spawn
from character_quest
where character_id in (
  select character_id
  from character
  where account_id in (
    select account_id from account where login_name = any($1)
  )
)
order by character_id, quest_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
