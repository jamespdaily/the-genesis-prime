//// This module contains the code to run the sql queries defined in
//// `./dev/bots/sitting_bot/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `account_character` query
/// defined in `./dev/bots/sitting_bot/sql/account_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AccountCharacterRow {
  AccountCharacterRow(character_id: Int)
}

/// The character with this name ($2, found as the name's unique index finds it:
/// any case, under the ICU root collation, migration 0005) of the account with
/// this login name ($1). A character of that name that another account has gives
/// no row, so it is never taken for this account's.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn account_character(
  db: pog.Connection,
  account_login_name: String,
  arg_2: String,
) -> Result(pog.Returned(AccountCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(AccountCharacterRow(character_id:))
  }

  "-- The character with this name ($2, found as the name's unique index finds it:
-- any case, under the ICU root collation, migration 0005) of the account with
-- this login name ($1). A character of that name that another account has gives
-- no row, so it is never taken for this account's.
select character_id
from character
join account using (account_id)
where account.login_name = $1
  and lower(character.name collate \"und-x-icu\") = lower($2 collate \"und-x-icu\");
"
  |> pog.query
  |> pog.parameter(pog.text(account_login_name))
  |> pog.parameter(pog.text(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `bot_profile` query
/// defined in `./dev/bots/sitting_bot/sql/bot_profile.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BotProfileRow {
  BotProfileRow(race_id: Int, class_id: Int, faction_id: Int, level: Int)
}

/// The race, class, faction and level of the character with this id ($1), of the account with
/// this login name ($2): the facts the client's own equip answers depend on. No character of
/// that id of that account gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn bot_profile(
  db: pog.Connection,
  character_id: Int,
  arg_2: String,
) -> Result(pog.Returned(BotProfileRow), pog.QueryError) {
  let decoder = {
    use race_id <- decode.field(0, decode.int)
    use class_id <- decode.field(1, decode.int)
    use faction_id <- decode.field(2, decode.int)
    use level <- decode.field(3, decode.int)
    decode.success(BotProfileRow(race_id:, class_id:, faction_id:, level:))
  }

  "-- The race, class, faction and level of the character with this id ($1), of the account with
-- this login name ($2): the facts the client's own equip answers depend on. No character of
-- that id of that account gives no row.
select race_id, class_id, faction_id, level
from character
where character_id = $1
  and account_id in (select account_id from account where login_name = $2);
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.text(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `character_faction` query
/// defined in `./dev/bots/sitting_bot/sql/character_faction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CharacterFactionRow {
  CharacterFactionRow(faction_id: Int)
}

/// The faction of the character with this name, found as the name's unique index
/// finds it (any case, under the ICU root collation: migration 0005). No character
/// of the name gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn character_faction(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(CharacterFactionRow), pog.QueryError) {
  let decoder = {
    use faction_id <- decode.field(0, decode.int)
    decode.success(CharacterFactionRow(faction_id:))
  }

  "-- The faction of the character with this name, found as the name's unique index
-- finds it (any case, under the ICU root collation: migration 0005). No character
-- of the name gives no row.
select faction_id
from character
where lower(name collate \"und-x-icu\") = lower($1 collate \"und-x-icu\");
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `character_place` query
/// defined in `./dev/bots/sitting_bot/sql/character_place.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CharacterPlaceRow {
  CharacterPlaceRow(
    character_id: Int,
    world_id: Int,
    world_zone_id: Int,
    position_x: Float,
    position_y: Float,
    position_z: Float,
  )
}

/// The character with this name, found as the name's unique index finds it (any
/// case, under the ICU root collation: migration 0005), and the place it is
/// saved at. World 0 is no place (migration 0006). No character of the name
/// gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn character_place(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(CharacterPlaceRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use world_id <- decode.field(1, decode.int)
    use world_zone_id <- decode.field(2, decode.int)
    use position_x <- decode.field(3, decode.float)
    use position_y <- decode.field(4, decode.float)
    use position_z <- decode.field(5, decode.float)
    decode.success(CharacterPlaceRow(
      character_id:,
      world_id:,
      world_zone_id:,
      position_x:,
      position_y:,
      position_z:,
    ))
  }

  "-- The character with this name, found as the name's unique index finds it (any
-- case, under the ICU root collation: migration 0005), and the place it is
-- saved at. World 0 is no place (migration 0006). No character of the name
-- gives no row.
select character_id, world_id, world_zone_id, position_x, position_y, position_z
from character
where lower(name collate \"und-x-icu\") = lower($1 collate \"und-x-icu\");
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Takes every action bar slot, spent ability tier and held AMP saved for the character with
/// this id ($1), of the account with this login name ($2), so it shows its new class's bar,
/// enters with no points spent and holds no AMP of the class it had.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_bot_action_sets(
  db: pog.Connection,
  character_id: Int,
  account_login_name: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Takes every action bar slot, spent ability tier and held AMP saved for the character with
-- this id ($1), of the account with this login name ($2), so it shows its new class's bar,
-- enters with no points spent and holds no AMP of the class it had.
with guarded as (
  select character_id
  from character
  join account using (account_id)
  where character.character_id = $1
    and account.login_name = $2
),
gone_slots as (
  delete from character_action_slot
  where character_id in (select character_id from guarded)
),
gone_tiers as (
  delete from character_ability_tier
  where character_id in (select character_id from guarded)
)
delete from character_action_amp
where character_id in (select character_id from guarded);
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.text(account_login_name))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Takes every item from the character with this id ($1), of the account with
/// this login name ($2), so the set of its new class can be given in their place.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_bot_items(
  db: pog.Connection,
  character_id: Int,
  account_login_name: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Takes every item from the character with this id ($1), of the account with
-- this login name ($2), so the set of its new class can be given in their place.
delete from character_item
where character_id = $1
  and character_id in (
    select character_id
    from character
    join account using (account_id)
    where account.login_name = $2
  );
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.text(account_login_name))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `equip_bot_character` query
/// defined in `./dev/bots/sitting_bot/sql/equip_bot_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EquipBotCharacterRow {
  EquipBotCharacterRow(character_id: Int)
}

/// Makes the character with this id ($1), of the account with this login name
/// ($5), a character of class $2 and faction $3 at level $4: it holds no saved
/// experience, so its level is the one given, and no saved health, so it enters
/// at full health. Only a character of that account is changed: no character of
/// that id of that account gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn equip_bot_character(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: String,
) -> Result(pog.Returned(EquipBotCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(EquipBotCharacterRow(character_id:))
  }

  "-- Makes the character with this id ($1), of the account with this login name
-- ($5), a character of class $2 and faction $3 at level $4: it holds no saved
-- experience, so its level is the one given, and no saved health, so it enters
-- at full health. Only a character of that account is changed: no character of
-- that id of that account gives no row.
update character
set
  class_id = $2,
  faction_id = $3,
  level = $4,
  experience = null,
  health = null
where character_id = $1
  and account_id in (select account_id from account where login_name = $5)
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.text(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Makes the bot's account when the database has none: the login name ($1), the
/// salt ($2) and verifier ($3) of its password and the game account id ($4) as
/// its 8-4-4-4-12 text. An account with the login name already there is left as
/// it is, so a run beside another, or after one, finds the same account.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_bot_account(
  db: pog.Connection,
  arg_1: String,
  arg_2: BitArray,
  arg_3: BitArray,
  arg_4: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Makes the bot's account when the database has none: the login name ($1), the
-- salt ($2) and verifier ($3) of its password and the game account id ($4) as
-- its 8-4-4-4-12 text. An account with the login name already there is left as
-- it is, so a run beside another, or after one, finds the same account.
insert into account (login_name, srp_salt, srp_verifier, game_account_id)
values ($1, $2, $3, $4::text::uuid)
on conflict (login_name) do nothing;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.bytea(arg_2))
  |> pog.parameter(pog.bytea(arg_3))
  |> pog.parameter(pog.text(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Makes the bot's character for the account with this login name ($1), named $2,
/// unless the account already has a character of that name (found as the name's
/// unique index finds it: any case, under the ICU root collation, migration
/// 0005). The race, sex, class and faction are those of CharacterCreation row 466
/// (race 1, sex 1, class 1, faction 167); it has no saved place (world 0).
/// A name another account's character holds breaks the name's unique index and
/// is refused, so the bot never takes another account's character. The path is 0, so the
/// unlocked paths hold its bit alone (migration 0077).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_bot_character(
  db: pog.Connection,
  login_name: String,
  arg_2: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Makes the bot's character for the account with this login name ($1), named $2,
-- unless the account already has a character of that name (found as the name's
-- unique index finds it: any case, under the ICU root collation, migration
-- 0005). The race, sex, class and faction are those of CharacterCreation row 466
-- (race 1, sex 1, class 1, faction 167); it has no saved place (world 0).
-- A name another account's character holds breaks the name's unique index and
-- is refused, so the bot never takes another account's character. The path is 0, so the
-- unlocked paths hold its bit alone (migration 0077).
insert into character (
  account_id, name, gender, race_id, class_id, faction_id, level, path,
  world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths
)
select account_id, $2::text, 1, 1, 1, 167, 1, 0, 0, 0, 0, 0, 0, 1
from account
where login_name = $1
  and not exists (
    select 1
    from character
    where character.account_id = account.account_id
      and lower(character.name collate \"und-x-icu\")
        = lower($2::text collate \"und-x-icu\")
  );
"
  |> pog.query
  |> pog.parameter(pog.text(login_name))
  |> pog.parameter(pog.text(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Gives the bot's character, the one of the account with this login name ($1)
/// named $2 (found as the name's unique index finds it: any case, under the ICU
/// root collation, migration 0005), the Novice set of CharacterCreation row 466,
/// the row its race, sex, class and faction come from: the five armor pieces at
/// bag indexes 0, 1, 3, 4 and 5, the shield at 15 and the weapon at 16, all at
/// location 0 (equipped) as a stack of 1 (Item2.novice_set,
/// CharacterCreation.itemId0 to itemId06), each with its row's maxCharges, which
/// is 0 for all seven. A character that already holds an
/// item is left as it is, so a run beside another gives the set once.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_bot_items(
  db: pog.Connection,
  account_login_name: String,
  arg_2: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Gives the bot's character, the one of the account with this login name ($1)
-- named $2 (found as the name's unique index finds it: any case, under the ICU
-- root collation, migration 0005), the Novice set of CharacterCreation row 466,
-- the row its race, sex, class and faction come from: the five armor pieces at
-- bag indexes 0, 1, 3, 4 and 5, the shield at 15 and the weapon at 16, all at
-- location 0 (equipped) as a stack of 1 (Item2.novice_set,
-- CharacterCreation.itemId0 to itemId06), each with its row's maxCharges, which
-- is 0 for all seven. A character that already holds an
-- item is left as it is, so a run beside another gives the set once.
insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges)
select character.character_id, set.item2_id, 0, set.bag_index, 1, 0
from character
join account using (account_id)
cross join (
  values
    (81359, 0), (81344, 1), (81381, 3), (81345, 4), (81380, 5), (8534, 15),
    (81346, 16)
) as set (item2_id, bag_index)
where account.login_name = $1
  and lower(character.name collate \"und-x-icu\") = lower($2::text collate \"und-x-icu\")
  and not exists (
    select 1
    from character_item
    where character_item.character_id = character.character_id
  );
"
  |> pog.query
  |> pog.parameter(pog.text(account_login_name))
  |> pog.parameter(pog.text(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_bot_account` query
/// defined in `./dev/bots/sitting_bot/sql/lock_bot_account.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockBotAccountRow {
  LockBotAccountRow(account_id: Int)
}

/// Takes the row lock of the account with this login name until the transaction
/// ends, so two runs make the bot's character one after another, and the second
/// finds the first's.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_bot_account(
  db: pog.Connection,
  login_name: String,
) -> Result(pog.Returned(LockBotAccountRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    decode.success(LockBotAccountRow(account_id:))
  }

  "-- Takes the row lock of the account with this login name until the transaction
-- ends, so two runs make the bot's character one after another, and the second
-- finds the first's.
select account_id
from account
where login_name = $1
for update;
"
  |> pog.query
  |> pog.parameter(pog.text(login_name))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `seat_character` query
/// defined in `./dev/bots/sitting_bot/sql/seat_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SeatCharacterRow {
  SeatCharacterRow(character_id: Int)
}

/// Puts a character at a place for a developer's database, before the character
/// logs in: its world, zone and position, facing the way a character never saved
/// facing a way does (yaw, pitch and roll 0: migration 0007). A login resets the
/// save sequence, so no save is fenced by this write. Only a character of the
/// account with this login name ($7) is moved: no character of that id of that
/// account gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn seat_character(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Float,
  arg_5: Float,
  arg_6: Float,
  arg_7: String,
) -> Result(pog.Returned(SeatCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(SeatCharacterRow(character_id:))
  }

  "-- Puts a character at a place for a developer's database, before the character
-- logs in: its world, zone and position, facing the way a character never saved
-- facing a way does (yaw, pitch and roll 0: migration 0007). A login resets the
-- save sequence, so no save is fenced by this write. Only a character of the
-- account with this login name ($7) is moved: no character of that id of that
-- account gives no row.
update character
set
  world_id = $2,
  world_zone_id = $3,
  position_x = $4,
  position_y = $5,
  position_z = $6,
  rotation_yaw = 0,
  rotation_pitch = 0,
  rotation_roll = 0
where character_id = $1
  and account_id in (select account_id from account where login_name = $7)
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.float(arg_4))
  |> pog.parameter(pog.float(arg_5))
  |> pog.parameter(pog.float(arg_6))
  |> pog.parameter(pog.text(arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_bot_faction` query
/// defined in `./dev/bots/sitting_bot/sql/set_bot_faction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetBotFactionRow {
  SetBotFactionRow(character_id: Int)
}

/// Gives the character with this id ($1), of the account with this login name ($3),
/// the faction $2 and changes nothing else of it: its class, level, saved experience,
/// saved health, items and action sets stay as they are. Only a character of that
/// account is changed: no character of that id of that account gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_bot_faction(
  db: pog.Connection,
  character_id: Int,
  faction_id: Int,
  arg_3: String,
) -> Result(pog.Returned(SetBotFactionRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(SetBotFactionRow(character_id:))
  }

  "-- Gives the character with this id ($1), of the account with this login name ($3),
-- the faction $2 and changes nothing else of it: its class, level, saved experience,
-- saved health, items and action sets stay as they are. Only a character of that
-- account is changed: no character of that id of that account gives no row.
update character
set faction_id = $2
where character_id = $1
  and account_id in (select account_id from account where login_name = $3)
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(faction_id))
  |> pog.parameter(pog.text(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_bot_level` query
/// defined in `./dev/bots/sitting_bot/sql/set_bot_level.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetBotLevelRow {
  SetBotLevelRow(character_id: Int)
}

/// Makes the character with this id ($1), of the account with this login name ($3), a
/// character of level $2 and changes nothing else of it but its saved experience and
/// saved health: it holds no saved experience, so it enters with the least experience of
/// the level, and no saved health, so it enters at full health. Its faction, class,
/// items and action sets stay as they are. Only a character of that account is
/// changed: no character of that id of that account gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_bot_level(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
  arg_3: String,
) -> Result(pog.Returned(SetBotLevelRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(SetBotLevelRow(character_id:))
  }

  "-- Makes the character with this id ($1), of the account with this login name ($3), a
-- character of level $2 and changes nothing else of it but its saved experience and
-- saved health: it holds no saved experience, so it enters with the least experience of
-- the level, and no saved health, so it enters at full health. Its faction, class,
-- items and action sets stay as they are. Only a character of that account is
-- changed: no character of that id of that account gives no row.
update character
set
  level = $2,
  experience = null,
  health = null
where character_id = $1
  and account_id in (select account_id from account where login_name = $3)
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.text(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
