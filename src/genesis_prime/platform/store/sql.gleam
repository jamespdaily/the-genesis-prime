//// This module contains the code to run the sql queries defined in
//// `./src/genesis_prime/platform/store/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/option.{type Option}
import pog

/// A row you get from running the `accept_account_invite` query
/// defined in `./src/genesis_prime/platform/store/sql/accept_account_invite.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AcceptAccountInviteRow {
  AcceptAccountInviteRow(verdict: String, other_names: List(String))
}

/// Accepts the invite `$4` that the account `$5` sent the account `$2`, whose acting character
/// `$1` is at the login `$3`, when neither account holds `$6` friends. The invite is deleted and
/// both friendship rows are made from what the delete returned. An invite past its end is
/// deleted alone, and a full list keeps it. `other_names` are the names of the inviting
/// account's characters when the invite is accepted. No row means the login has moved on.
///
/// The statement runs after lock_accounts.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn accept_account_invite(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  invite_id: Int,
  inviter_account_id: Int,
  arg_6: Int,
) -> Result(pog.Returned(AcceptAccountInviteRow), pog.QueryError) {
  let decoder = {
    use verdict <- decode.field(0, decode.string)
    use other_names <- decode.field(1, decode.list(decode.string))
    decode.success(AcceptAccountInviteRow(verdict:, other_names:))
  }

  "-- Accepts the invite `$4` that the account `$5` sent the account `$2`, whose acting character
-- `$1` is at the login `$3`, when neither account holds `$6` friends. The invite is deleted and
-- both friendship rows are made from what the delete returned. An invite past its end is
-- deleted alone, and a full list keeps it. `other_names` are the names of the inviting
-- account's characters when the invite is accepted. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql in one transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
asked as (
  select expires_at <= now() as ran_out
  from account_friend_invite
  where invite_id = $4 and invitee_account_id = $2 and inviter_account_id = $5
),
judged as (
  select case
    when not exists (select 1 from asked) then 'missing'
    when (select ran_out from asked) then 'ran_out'
    when (select count(*) from account_friendship where account_id = $2) >= $6
      then 'own_full'
    when (select count(*) from account_friendship where account_id = $5) >= $6
      then 'inviter_full'
    else 'accepted'
  end as verdict
  from held
),
taken as (
  delete from account_friend_invite as invite
  using judged
  where judged.verdict in ('accepted', 'ran_out')
    and invite.invite_id = $4
    and invite.invitee_account_id = $2
    and invite.inviter_account_id = $5
  returning invite.inviter_account_id, invite.invitee_account_id, invite.expires_at
),
made as (
  insert into account_friendship (account_id, friend_account_id)
  select side.account_id, side.friend_account_id
  from taken,
  lateral (
    values
      (taken.invitee_account_id, taken.inviter_account_id),
      (taken.inviter_account_id, taken.invitee_account_id)
  ) as side (account_id, friend_account_id)
  where taken.expires_at > now()
)
select
  judged.verdict,
  array(
    select name from character
    where account_id = $5 and judged.verdict = 'accepted'
    order by character_id
  ) as other_names
from judged;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(invite_id))
  |> pog.parameter(pog.int(inviter_account_id))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `accept_character_friendship` query
/// defined in `./src/genesis_prime/platform/store/sql/accept_character_friendship.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AcceptCharacterFriendshipRow {
  AcceptCharacterFriendshipRow(
    accepter_held: Int,
    inviter_held: Int,
    accepter_blocked: Bool,
    inviter_blocked: Bool,
    accepter_full: Bool,
    inviter_full: Bool,
    accepter_friendship_id: Int,
    accepter_friendship_type: Int,
    accepter_note: String,
    inviter_friendship_id: Int,
    inviter_friendship_type: Int,
    inviter_note: String,
  )
}

/// The friendship of two characters stored, one row each, in one statement: the accepter
/// (character `$1` of the account `$2`, `session_epoch` `$3`) and the inviter (character `$4` of the
/// account `$5`, `session_epoch` `$6`) each get a friend row (type 0, no note) about the other.
/// Each side changes only while its character is still held by the login that asks, that is while
/// its `session_epoch` is still the one that login was told (load_character.sql), and the account's
/// id is in the statement, as for a load.
/// Both rows are made or neither is. A side stops them when it is not held, when it holds a row of
/// the type 1 (Ignore) or 3 (Rival) for the pair, or when it holds `$7` rows of the type 0 (Friend)
/// and none for the pair. A row of the type 0 or 4 (Friend and Rival) for the pair is a friend row
/// already: it is kept as it is and the other side's row is made, so an accept sent twice stores
/// the rows once and a side left without its row by an earlier stop is repaired. The checks and
/// foreign keys of the table raise as in add_character_friendship.sql, which rolls the transaction
/// back and stores nothing.
/// The row it returns holds, for each side, whether the statement found the character (`held`, 0
/// or 1), whether the side stops the accept (`blocked`: a row of another type for the pair, `full`:
/// the limit) and the entry the side holds for the pair after the statement: its id, type and
/// note. They are 0, 0 and '' when the side holds none, that is when either side stopped the
/// accept. The counts read the table as it was before the statement.
///
/// The statement runs after the lock_character_for_save.sql of both characters, the lower
/// character id first, in one transaction, so it waits for a login that is raising an epoch and
/// reads the epoch that login stored, and two accepts of one pair, whichever way round, run one
/// after the other.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn accept_character_friendship(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_id_1: Int,
  character_account_id_1: Int,
  character_session_epoch_1: Int,
  arg_7: Int,
) -> Result(pog.Returned(AcceptCharacterFriendshipRow), pog.QueryError) {
  let decoder = {
    use accepter_held <- decode.field(0, decode.int)
    use inviter_held <- decode.field(1, decode.int)
    use accepter_blocked <- decode.field(2, decode.bool)
    use inviter_blocked <- decode.field(3, decode.bool)
    use accepter_full <- decode.field(4, decode.bool)
    use inviter_full <- decode.field(5, decode.bool)
    use accepter_friendship_id <- decode.field(6, decode.int)
    use accepter_friendship_type <- decode.field(7, decode.int)
    use accepter_note <- decode.field(8, decode.string)
    use inviter_friendship_id <- decode.field(9, decode.int)
    use inviter_friendship_type <- decode.field(10, decode.int)
    use inviter_note <- decode.field(11, decode.string)
    decode.success(AcceptCharacterFriendshipRow(
      accepter_held:,
      inviter_held:,
      accepter_blocked:,
      inviter_blocked:,
      accepter_full:,
      inviter_full:,
      accepter_friendship_id:,
      accepter_friendship_type:,
      accepter_note:,
      inviter_friendship_id:,
      inviter_friendship_type:,
      inviter_note:,
    ))
  }

  "-- The friendship of two characters stored, one row each, in one statement: the accepter
-- (character `$1` of the account `$2`, `session_epoch` `$3`) and the inviter (character `$4` of the
-- account `$5`, `session_epoch` `$6`) each get a friend row (type 0, no note) about the other.
-- Each side changes only while its character is still held by the login that asks, that is while
-- its `session_epoch` is still the one that login was told (load_character.sql), and the account's
-- id is in the statement, as for a load.
-- Both rows are made or neither is. A side stops them when it is not held, when it holds a row of
-- the type 1 (Ignore) or 3 (Rival) for the pair, or when it holds `$7` rows of the type 0 (Friend)
-- and none for the pair. A row of the type 0 or 4 (Friend and Rival) for the pair is a friend row
-- already: it is kept as it is and the other side's row is made, so an accept sent twice stores
-- the rows once and a side left without its row by an earlier stop is repaired. The checks and
-- foreign keys of the table raise as in add_character_friendship.sql, which rolls the transaction
-- back and stores nothing.
-- The row it returns holds, for each side, whether the statement found the character (`held`, 0
-- or 1), whether the side stops the accept (`blocked`: a row of another type for the pair, `full`:
-- the limit) and the entry the side holds for the pair after the statement: its id, type and
-- note. They are 0, 0 and '' when the side holds none, that is when either side stopped the
-- accept. The counts read the table as it was before the statement.
--
-- The statement runs after the lock_character_for_save.sql of both characters, the lower
-- character id first, in one transaction, so it waits for a login that is raising an epoch and
-- reads the epoch that login stored, and two accepts of one pair, whichever way round, run one
-- after the other.
with accepter as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
inviter as (
  select character.character_id
  from character
  where character.character_id = $4
    and character.account_id = $5
    and character.session_epoch = $6
),
accepter_row as (
  select friendship_id, friendship_type, note
  from character_friendship
  where character_id = $1 and other_character_id = $4
),
inviter_row as (
  select friendship_id, friendship_type, note
  from character_friendship
  where character_id = $4 and other_character_id = $1
),
sides as (
  select
    (select count(*) from accepter) as accepter_held,
    (select count(*) from inviter) as inviter_held,
    exists (select 1 from accepter_row where friendship_type in (1, 3)) as accepter_blocked,
    exists (select 1 from inviter_row where friendship_type in (1, 3)) as inviter_blocked,
    (not exists (select 1 from accepter_row)
      and (select count(*) from character_friendship
           where character_id = $1 and friendship_type = 0) >= $7) as accepter_full,
    (not exists (select 1 from inviter_row)
      and (select count(*) from character_friendship
           where character_id = $4 and friendship_type = 0) >= $7) as inviter_full
),
both_open as (
  select 1 as both_open
  from sides
  where accepter_held = 1 and inviter_held = 1
    and not accepter_blocked and not inviter_blocked
    and not accepter_full and not inviter_full
),
accepter_added as (
  insert into character_friendship (character_id, other_character_id, friendship_type, note)
  select $1, $4, 0, ''
  from both_open
  on conflict (character_id, other_character_id) do nothing
  returning friendship_id, friendship_type, note
),
inviter_added as (
  insert into character_friendship (character_id, other_character_id, friendship_type, note)
  select $4, $1, 0, ''
  from both_open
  on conflict (character_id, other_character_id) do nothing
  returning friendship_id, friendship_type, note
)
select
  sides.accepter_held::int as accepter_held,
  sides.inviter_held::int as inviter_held,
  sides.accepter_blocked as accepter_blocked,
  sides.inviter_blocked as inviter_blocked,
  sides.accepter_full as accepter_full,
  sides.inviter_full as inviter_full,
  coalesce((select friendship_id from accepter_added),
           (select friendship_id from accepter_row where exists (select 1 from both_open)), 0)::bigint as accepter_friendship_id,
  coalesce((select friendship_type from accepter_added),
           (select friendship_type from accepter_row where exists (select 1 from both_open)), 0)::int as accepter_friendship_type,
  coalesce((select note from accepter_added),
           (select note from accepter_row where exists (select 1 from both_open)), '')::text as accepter_note,
  coalesce((select friendship_id from inviter_added),
           (select friendship_id from inviter_row where exists (select 1 from both_open)), 0)::bigint as inviter_friendship_id,
  coalesce((select friendship_type from inviter_added),
           (select friendship_type from inviter_row where exists (select 1 from both_open)), 0)::int as inviter_friendship_type,
  coalesce((select note from inviter_added),
           (select note from inviter_row where exists (select 1 from both_open)), '')::text as inviter_note
from sides;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_id_1))
  |> pog.parameter(pog.int(character_account_id_1))
  |> pog.parameter(pog.int(character_session_epoch_1))
  |> pog.parameter(pog.int(arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `accept_neighbour` query
/// defined in `./src/genesis_prime/platform/store/sql/accept_neighbour.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AcceptNeighbourRow {
  AcceptNeighbourRow(
    held: Int,
    found: Bool,
    accepter_full: Bool,
    inviter_full: Bool,
    accepter_permission: Int,
    inviter_permission: Int,
    name: String,
    faction_id: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
  )
}

/// The link of two neighbours stored, one row in each home, in one statement: the accepter
/// (character `$1` of the account `$2`, `session_epoch` `$3`) and the inviter (character `$4`).
/// Only the accepter's login is tested: a logout does not raise an epoch, so the inviter's would
/// prove nothing. Both rows are made or neither is. A side stops them when the accepter is not
/// held, when the inviter or a home of either is gone, or when a home holds `$5` neighbours and
/// none for the other. A row that exists already is kept as it is and counts as made.
/// The row it returns holds whether the accepter was found (`held`, 0 or 1), whether the inviter
/// and both homes exist (`found`), whether each home is full, the level each home gives the
/// other after the statement, and the inviter's name, faction, class, path, level and last save,
/// which are 0 or '' when the inviter's character is gone. The counts read the tables as they were
/// before the statement.
///
/// The statement runs after the lock_neighbours.sql of both characters in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn accept_neighbour(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_id_1: Int,
  arg_5: Int,
) -> Result(pog.Returned(AcceptNeighbourRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use found <- decode.field(1, decode.bool)
    use accepter_full <- decode.field(2, decode.bool)
    use inviter_full <- decode.field(3, decode.bool)
    use accepter_permission <- decode.field(4, decode.int)
    use inviter_permission <- decode.field(5, decode.int)
    use name <- decode.field(6, decode.string)
    use faction_id <- decode.field(7, decode.int)
    use class_id <- decode.field(8, decode.int)
    use path <- decode.field(9, decode.int)
    use level <- decode.field(10, decode.int)
    use last_saved_ms <- decode.field(11, decode.int)
    decode.success(AcceptNeighbourRow(
      held:,
      found:,
      accepter_full:,
      inviter_full:,
      accepter_permission:,
      inviter_permission:,
      name:,
      faction_id:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
    ))
  }

  "-- The link of two neighbours stored, one row in each home, in one statement: the accepter
-- (character `$1` of the account `$2`, `session_epoch` `$3`) and the inviter (character `$4`).
-- Only the accepter's login is tested: a logout does not raise an epoch, so the inviter's would
-- prove nothing. Both rows are made or neither is. A side stops them when the accepter is not
-- held, when the inviter or a home of either is gone, or when a home holds `$5` neighbours and
-- none for the other. A row that exists already is kept as it is and counts as made.
-- The row it returns holds whether the accepter was found (`held`, 0 or 1), whether the inviter
-- and both homes exist (`found`), whether each home is full, the level each home gives the
-- other after the statement, and the inviter's name, faction, class, path, level and last save,
-- which are 0 or '' when the inviter's character is gone. The counts read the tables as they were
-- before the statement.
--
-- The statement runs after the lock_neighbours.sql of both characters in one transaction.
with accepter as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
inviter as (
  select
    character.character_id,
    character.name,
    character.faction_id,
    character.class_id::int as class_id,
    character.path::int as path,
    character.level,
    (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms
  from character
  where character.character_id = $4
),
accepter_home as (
  select residence_id from residence where character_id = $1
),
inviter_home as (
  select residence_id from residence where character_id = $4
),
accepter_row as (
  select permission from residence_neighbour
  where residence_id = (select residence_id from accepter_home) and character_id = $4
),
inviter_row as (
  select permission from residence_neighbour
  where residence_id = (select residence_id from inviter_home) and character_id = $1
),
sides as (
  select
    (select count(*) from accepter) as held,
    (exists (select 1 from inviter)
      and exists (select 1 from accepter_home)
      and exists (select 1 from inviter_home)) as found,
    (not exists (select 1 from accepter_row)
      and (select count(*) from residence_neighbour
           where residence_id = (select residence_id from accepter_home)) >= $5) as accepter_full,
    (not exists (select 1 from inviter_row)
      and (select count(*) from residence_neighbour
           where residence_id = (select residence_id from inviter_home)) >= $5) as inviter_full
),
both_open as (
  select 1 as both_open
  from sides
  where held = 1 and found and not accepter_full and not inviter_full
),
accepter_added as (
  insert into residence_neighbour (residence_id, character_id)
  select accepter_home.residence_id, $4
  from both_open, accepter_home
  on conflict (residence_id, character_id) do nothing
  returning permission
),
inviter_added as (
  insert into residence_neighbour (residence_id, character_id)
  select inviter_home.residence_id, $1
  from both_open, inviter_home
  on conflict (residence_id, character_id) do nothing
  returning permission
)
select
  sides.held::int as held,
  sides.found as found,
  sides.accepter_full as accepter_full,
  sides.inviter_full as inviter_full,
  coalesce((select permission from accepter_added),
           (select permission from accepter_row), 0)::int as accepter_permission,
  coalesce((select permission from inviter_added),
           (select permission from inviter_row), 0)::int as inviter_permission,
  coalesce((select name from inviter), '')::text as name,
  coalesce((select faction_id from inviter), 0)::int as faction_id,
  coalesce((select class_id from inviter), 0)::int as class_id,
  coalesce((select path from inviter), 0)::int as path,
  coalesce((select level from inviter), 0)::int as level,
  coalesce((select last_saved_ms from inviter), 0)::bigint as last_saved_ms
from sides;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_id_1))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `activate_guild_perk` query
/// defined in `./src/genesis_prime/platform/store/sql/activate_guild_perk.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ActivateGuildPerkRow {
  ActivateGuildPerkRow(active_until_ms: Int)
}

/// The perk `$2` of the guild `$1` is active for `$3` milliseconds from now.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn activate_guild_perk(
  db: pog.Connection,
  guild_id: Int,
  perk_id: Int,
  arg_3: Int,
) -> Result(pog.Returned(ActivateGuildPerkRow), pog.QueryError) {
  let decoder = {
    use active_until_ms <- decode.field(0, decode.int)
    decode.success(ActivateGuildPerkRow(active_until_ms:))
  }

  "-- The perk `$2` of the guild `$1` is active for `$3` milliseconds from now.
update \"character\".guild_perk
set active_until = now() + $3::bigint * interval '1 millisecond'
where guild_id = $1 and perk_id = $2
returning (extract(epoch from active_until) * 1000)::bigint as active_until_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(perk_id))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_account_currency` query
/// defined in `./src/genesis_prime/platform/store/sql/add_account_currency.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddAccountCurrencyRow {
  AddAccountCurrencyRow(account_currency_type_id: Int, amount: Int)
}

/// Adds to the totals an account `$1` holds of its account currencies: for the type at each
/// position of the list `$2` (an AccountCurrencyType id) the amount at the same position of the
/// list `$3` is added to the account's total, which is made at that amount when the account has
/// no row. It returns one row for each type, the type with the total after the add, in
/// ascending type order. A type may be in the list once: the rule adds the rows of one currency
/// into one change.
///
/// The rows are written in ascending type order, so the account's row locks are taken in that
/// order and two transactions of one account that add to several currencies (two characters
/// of the account turning in at once, each through its own store worker) cannot wait on each
/// other in a circle. The amount is added to the total the table holds, not set from a total the
/// login read, so a total another login of the account saved in between is part of the answer.
///
/// The statement runs after lock_character_for_save.sql, save_place.sql and
/// turn_in_rewards.sql have each returned a row, in the same transaction, so a refused, stale
/// or repeated turn-in never reaches it. A type the table's checks refuse (0 or less) or a
/// total past the 64-bit range makes the statement fail, which rolls the whole turn-in back.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_account_currency(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
  arg_3: List(Int),
) -> Result(pog.Returned(AddAccountCurrencyRow), pog.QueryError) {
  let decoder = {
    use account_currency_type_id <- decode.field(0, decode.int)
    use amount <- decode.field(1, decode.int)
    decode.success(AddAccountCurrencyRow(account_currency_type_id:, amount:))
  }

  "-- Adds to the totals an account `$1` holds of its account currencies: for the type at each
-- position of the list `$2` (an AccountCurrencyType id) the amount at the same position of the
-- list `$3` is added to the account's total, which is made at that amount when the account has
-- no row. It returns one row for each type, the type with the total after the add, in
-- ascending type order. A type may be in the list once: the rule adds the rows of one currency
-- into one change.
--
-- The rows are written in ascending type order, so the account's row locks are taken in that
-- order and two transactions of one account that add to several currencies (two characters
-- of the account turning in at once, each through its own store worker) cannot wait on each
-- other in a circle. The amount is added to the total the table holds, not set from a total the
-- login read, so a total another login of the account saved in between is part of the answer.
--
-- The statement runs after lock_character_for_save.sql, save_place.sql and
-- turn_in_rewards.sql have each returned a row, in the same transaction, so a refused, stale
-- or repeated turn-in never reaches it. A type the table's checks refuse (0 or less) or a
-- total past the 64-bit range makes the statement fail, which rolls the whole turn-in back.
insert into account_currency (account_id, account_currency_type_id, amount)
select $1::bigint, change.account_currency_type_id, change.amount
from unnest($2::int[], $3::bigint[])
  as change (account_currency_type_id, amount)
order by change.account_currency_type_id
on conflict (account_id, account_currency_type_id) do update
  set amount = account_currency.amount + excluded.amount
returning
  account_currency_type_id::int as account_currency_type_id,
  amount;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_account_item` query
/// defined in `./src/genesis_prime/platform/store/sql/add_account_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddAccountItemRow {
  AddAccountItemRow(account_item_row_id: Int)
}

/// A new entry of the AccountItem `$2` in the inventory of the account `$1`. It returns the
/// entry's id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_account_item(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
) -> Result(pog.Returned(AddAccountItemRow), pog.QueryError) {
  let decoder = {
    use account_item_row_id <- decode.field(0, decode.int)
    decode.success(AddAccountItemRow(account_item_row_id:))
  }

  "-- A new entry of the AccountItem `$2` in the inventory of the account `$1`. It returns the
-- entry's id.
insert into account_item (account_id, account_item_id)
values ($1, $2)
returning account_item_row_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_bag_item` query
/// defined in `./src/genesis_prime/platform/store/sql/add_bag_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddBagItemRow {
  AddBagItemRow(item_guid: Int)
}

/// A new stack of the character `$1` in the bag index `$2`: the part of a stack of a guild's
/// bank, with Item2 `$3`, `$4` of them, the random-stat word `$5`, the charges `$6`, the flags
/// byte `$7` and `$8` points of durability lost. The database gives it its guid. A slot that
/// holds an item breaks `character_item_one_per_slot` and the statement changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_bag_item(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: Int,
) -> Result(pog.Returned(AddBagItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(AddBagItemRow(item_guid:))
  }

  "-- A new stack of the character `$1` in the bag index `$2`: the part of a stack of a guild's
-- bank, with Item2 `$3`, `$4` of them, the random-stat word `$5`, the charges `$6`, the flags
-- byte `$7` and `$8` points of durability lost. The database gives it its guid. A slot that
-- holds an item breaks `character_item_one_per_slot` and the statement changes nothing.
insert into character_item (character_id, item2_id, location, bag_index, stack_count,
  random_stats, charges, item_flags, durability_lost)
values ($1, $3, 1, $2, $4, $5, $6, $7::int::smallint, $8::int::smallint)
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_character_friendship` query
/// defined in `./src/genesis_prime/platform/store/sql/add_character_friendship.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddCharacterFriendshipRow {
  AddCharacterFriendshipRow(
    held: Int,
    added: Int,
    friendship_id: Int,
    friendship_type: Int,
    note: String,
  )
}

/// An entry about another character added, in one statement: the character `$1` of the account
/// `$2` gets an entry about the character `$4` of the type `$5` (0 Friend, 1 Ignore, 3 Rival,
/// 4 Friend and Rival) with the note `$6`. It changes only while the character is still held by the
/// login that asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). A pair that has its entry already changes nothing, and the statement
/// answers the entry as stored, so an add sent twice stores one row and the stored type and note
/// win. The account's id is in the statement, as for a load. A refusing check or foreign key of
/// the table (character_friendship_other_character_exists, character_friendship_not_self,
/// character_friendship_type_is_named_by_the_client, character_friendship_note_fits_the_client)
/// raises, which rolls the transaction back and stores nothing. The checks run before the pair
/// is looked up, so an add of a stored pair with a note or a type the table refuses raises too
/// and does not answer the entry as stored.
/// The row it returns says whether the statement found the character (`held`, 0 or 1), whether it
/// stored the entry (`added`, 0 or 1) and the entry that the pair holds after it: its id, type and
/// note. They are 0, 0 and '' when the character is not held. `held` 1 and `added` 0 is an entry
/// that was stored before. `kept` reads the table as it was before the statement, so it finds the
/// row only when the insert did not make it.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored, and two adds of
/// one pair run one after the other.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_character_friendship(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  other_character_id: Int,
  arg_5: Int,
  arg_6: String,
) -> Result(pog.Returned(AddCharacterFriendshipRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use added <- decode.field(1, decode.int)
    use friendship_id <- decode.field(2, decode.int)
    use friendship_type <- decode.field(3, decode.int)
    use note <- decode.field(4, decode.string)
    decode.success(AddCharacterFriendshipRow(
      held:,
      added:,
      friendship_id:,
      friendship_type:,
      note:,
    ))
  }

  "-- An entry about another character added, in one statement: the character `$1` of the account
-- `$2` gets an entry about the character `$4` of the type `$5` (0 Friend, 1 Ignore, 3 Rival,
-- 4 Friend and Rival) with the note `$6`. It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A pair that has its entry already changes nothing, and the statement
-- answers the entry as stored, so an add sent twice stores one row and the stored type and note
-- win. The account's id is in the statement, as for a load. A refusing check or foreign key of
-- the table (character_friendship_other_character_exists, character_friendship_not_self,
-- character_friendship_type_is_named_by_the_client, character_friendship_note_fits_the_client)
-- raises, which rolls the transaction back and stores nothing. The checks run before the pair
-- is looked up, so an add of a stored pair with a note or a type the table refuses raises too
-- and does not answer the entry as stored.
-- The row it returns says whether the statement found the character (`held`, 0 or 1), whether it
-- stored the entry (`added`, 0 or 1) and the entry that the pair holds after it: its id, type and
-- note. They are 0, 0 and '' when the character is not held. `held` 1 and `added` 0 is an entry
-- that was stored before. `kept` reads the table as it was before the statement, so it finds the
-- row only when the insert did not make it.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored, and two adds of
-- one pair run one after the other.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
added as (
  insert into character_friendship (character_id, other_character_id, friendship_type, note)
  select allowed.character_id, $4, $5, $6
  from allowed
  on conflict (character_id, other_character_id) do nothing
  returning friendship_id, friendship_type, note
),
kept as (
  select friendship_id, friendship_type, note
  from character_friendship
  where character_id in (select character_id from allowed)
    and other_character_id = $4
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added,
  coalesce((select friendship_id from added), (select friendship_id from kept), 0)::bigint as friendship_id,
  coalesce((select friendship_type from added), (select friendship_type from kept), 0)::int as friendship_type,
  coalesce((select note from added), (select note from kept), '')::text as note;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(other_character_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.text(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_guild_bank_item` query
/// defined in `./src/genesis_prime/platform/store/sql/add_guild_bank_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddGuildBankItemRow {
  AddGuildBankItemRow(item_guid: Int)
}

/// A new stack in the slot `$3` of the tab `$2` of the bank of the guild `$1`: the part of
/// another stack, with Item2 `$4`, `$5` of them, the random-stat word `$6`, the charges `$7`, the
/// flags byte `$8` and `$9` points of durability lost. The database gives the new item its guid
/// (opcode.0x111.guid).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_guild_bank_item(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: Int,
  arg_9: Int,
) -> Result(pog.Returned(AddGuildBankItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(AddGuildBankItemRow(item_guid:))
  }

  "-- A new stack in the slot `$3` of the tab `$2` of the bank of the guild `$1`: the part of
-- another stack, with Item2 `$4`, `$5` of them, the random-stat word `$6`, the charges `$7`, the
-- flags byte `$8` and `$9` points of durability lost. The database gives the new item its guid
-- (opcode.0x111.guid).
insert into \"character\".guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost)
values (nextval(pg_get_serial_sequence('character_item', 'item_guid')), $1, $2::int::smallint,
  $3::int::smallint, $4, $5, $6, $7, $8::int::smallint, $9::int::smallint)
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_guild_bank_log` query
/// defined in `./src/genesis_prime/platform/store/sql/add_guild_bank_log.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddGuildBankLogRow {
  AddGuildBankLogRow(entry_id: Int)
}

/// A line of the log `$2` of the guild `$1`, of the kind `$3` (0 in, 1 out), by the character
/// `$4`, of `$5` credits, or of `$5` of the item whose Item2 is `$6` (0 for money). The log keeps
/// its newest 200 lines: the delete reads the log as it was before the insert, so it keeps 199 of
/// them. It returns the line's id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_guild_bank_log(
  db: pog.Connection,
  guild_id: Int,
  log: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
) -> Result(pog.Returned(AddGuildBankLogRow), pog.QueryError) {
  let decoder = {
    use entry_id <- decode.field(0, decode.int)
    decode.success(AddGuildBankLogRow(entry_id:))
  }

  "-- A line of the log `$2` of the guild `$1`, of the kind `$3` (0 in, 1 out), by the character
-- `$4`, of `$5` credits, or of `$5` of the item whose Item2 is `$6` (0 for money). The log keeps
-- its newest 200 lines: the delete reads the log as it was before the insert, so it keeps 199 of
-- them. It returns the line's id.
with trimmed as (
  delete from \"character\".guild_bank_log
  where entry_id in (
    select entry_id
    from \"character\".guild_bank_log
    where guild_id = $1 and log = $2
    order by entry_id desc
    offset 199
  )
)
insert into \"character\".guild_bank_log (guild_id, log, kind, character_id, amount, item2_id)
values ($1, $2, $3, $4, $5, $6)
returning entry_id;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(log))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_guild_bank_use` query
/// defined in `./src/genesis_prime/platform/store/sql/add_guild_bank_use.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddGuildBankUseRow {
  AddGuildBankUseRow(
    money_taken: Int,
    repair_spent: Int,
    items_taken: List(Int),
  )
}

/// Adds what the character `$2` has taken from the bank of the guild `$1` today (UTC): `$3`
/// credits, `$4` the withdrawals of each of the five tabs and `$5` credits the bank spent on its
/// repairs. A count of another day starts again at 0, and the money's and the repairs' stop at the
/// largest bigint. It returns the day's counts.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_guild_bank_use(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: List(Int),
  arg_5: Int,
) -> Result(pog.Returned(AddGuildBankUseRow), pog.QueryError) {
  let decoder = {
    use money_taken <- decode.field(0, decode.int)
    use repair_spent <- decode.field(1, decode.int)
    use items_taken <- decode.field(2, decode.list(decode.int))
    decode.success(AddGuildBankUseRow(money_taken:, repair_spent:, items_taken:))
  }

  "-- Adds what the character `$2` has taken from the bank of the guild `$1` today (UTC): `$3`
-- credits, `$4` the withdrawals of each of the five tabs and `$5` credits the bank spent on its
-- repairs. A count of another day starts again at 0, and the money's and the repairs' stop at the
-- largest bigint. It returns the day's counts.
insert into \"character\".guild_bank_use as used (guild_id, character_id, day, money_taken,
  items_taken, repair_spent)
values ($1, $2, (now() at time zone 'utc')::date, $3, $4::int[], $5)
on conflict (guild_id, character_id) do update set
  day = excluded.day,
  money_taken = case
    when used.day = excluded.day then
      least(used.money_taken::numeric + excluded.money_taken, 9223372036854775807)::bigint
    else excluded.money_taken
  end,
  repair_spent = case
    when used.day = excluded.day then
      least(used.repair_spent::numeric + excluded.repair_spent, 9223372036854775807)::bigint
    else excluded.repair_spent
  end,
  items_taken = case
    when used.day = excluded.day then array[
      used.items_taken[1] + excluded.items_taken[1], used.items_taken[2] + excluded.items_taken[2],
      used.items_taken[3] + excluded.items_taken[3], used.items_taken[4] + excluded.items_taken[4],
      used.items_taken[5] + excluded.items_taken[5]]
    else excluded.items_taken
  end
returning money_taken, repair_spent, items_taken;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_guild_news` query
/// defined in `./src/genesis_prime/platform/store/sql/add_guild_news.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddGuildNewsRow {
  AddGuildNewsRow(entry_id: Int, at_ms: Int)
}

/// Adds one line of the kind `$2` to the news of the guild `$1`, and drops what is older than
/// its newest 200, the new one among them.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_guild_news(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
) -> Result(pog.Returned(AddGuildNewsRow), pog.QueryError) {
  let decoder = {
    use entry_id <- decode.field(0, decode.int)
    use at_ms <- decode.field(1, decode.int)
    decode.success(AddGuildNewsRow(entry_id:, at_ms:))
  }

  "-- Adds one line of the kind `$2` to the news of the guild `$1`, and drops what is older than
-- its newest 200, the new one among them.
with trimmed as (
  delete from \"character\".guild_news
  where entry_id in (
    select entry_id from \"character\".guild_news
    where guild_id = $1
    order by entry_id desc
    offset 199
  )
)
insert into \"character\".guild_news (guild_id, kind, character_id, value_1, value_2)
values ($1, $2, $3, $4, $5)
returning entry_id, (extract(epoch from at) * 1000)::bigint as at_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The stacks of the letter `$1`: one of the item `$2` with `$3` charges for each count of the
/// list `$4`, at the list's position counted from 0, each under a new item guid.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_letter_items(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The stacks of the letter `$1`: one of the item `$2` with `$3` charges for each count of the
-- list `$4`, at the list's position counted from 0, each under a new item guid.
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags)
select nextval(pg_get_serial_sequence('character_item', 'item_guid')), $1, (stack.position - 1)::smallint, $2, stack.stack_count, 0, $3, 0
from unnest($4::int[]) with ordinality as stack (stack_count, position);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_market_order` query
/// defined in `./src/genesis_prime/platform/store/sql/add_market_order.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddMarketOrderRow {
  AddMarketOrderRow(
    order_id: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
  )
}

/// A new waiting order of the character `$1` for the commodity `$2`, a buy when `$3`, of `$4`
/// items at `$5` each, whose stacks hold `$6` with `$7` charges, that runs out `$8` seconds
/// after it is posted. It returns the order's id and the moments it was listed and runs out in
/// Unix milliseconds.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_market_order(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Bool,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: Int,
) -> Result(pog.Returned(AddMarketOrderRow), pog.QueryError) {
  let decoder = {
    use order_id <- decode.field(0, decode.int)
    use listed_at_unix_ms <- decode.field(1, decode.int)
    use expires_at_unix_ms <- decode.field(2, decode.int)
    decode.success(AddMarketOrderRow(
      order_id:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
    ))
  }

  "-- A new waiting order of the character `$1` for the commodity `$2`, a buy when `$3`, of `$4`
-- items at `$5` each, whose stacks hold `$6` with `$7` charges, that runs out `$8` seconds
-- after it is posted. It returns the order's id and the moments it was listed and runs out in
-- Unix milliseconds.
insert into market_order (owner_id, item2_id, is_buy, count_left, price_per_unit, stack_size, charges, expires_at)
values ($1, $2, $3, $4, $5, $6, $7, now() + ($8::int * interval '1 second'))
returning
  order_id,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.bool(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `add_reward_track_points` query
/// defined in `./src/genesis_prime/platform/store/sql/add_reward_track_points.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type AddRewardTrackPointsRow {
  AddRewardTrackPointsRow(points: Int, claimed_mask: Int)
}

/// The points a turned-in contract adds to a reward track, in one statement: the points of the
/// character `$1`'s row of the track `$4` (of the account `$2`) are set to `$6`, and the row is
/// made with no milestone claimed when the character holds none. It changes only while the
/// character is still held by the login that asks (its `session_epoch` is `$3`, as
/// load_character.sql told it) and only while the track's stored points are exactly `$5` (a
/// missing row reads as 0), so of two turn-ins that run together the second changes nothing and
/// returns no row. The check of the points is made again against the row at the moment of the
/// write. The stored claimed mask is kept. The row it returns holds the points and the claimed
/// mask after the change.
///
/// It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
/// is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn add_reward_track_points(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_reward_track_id: Int,
  character_reward_track_points: Int,
  arg_6: Int,
) -> Result(pog.Returned(AddRewardTrackPointsRow), pog.QueryError) {
  let decoder = {
    use points <- decode.field(0, decode.int)
    use claimed_mask <- decode.field(1, decode.int)
    decode.success(AddRewardTrackPointsRow(points:, claimed_mask:))
  }

  "-- The points a turned-in contract adds to a reward track, in one statement: the points of the
-- character `$1`'s row of the track `$4` (of the account `$2`) are set to `$6`, and the row is
-- made with no milestone claimed when the character holds none. It changes only while the
-- character is still held by the login that asks (its `session_epoch` is `$3`, as
-- load_character.sql told it) and only while the track's stored points are exactly `$5` (a
-- missing row reads as 0), so of two turn-ins that run together the second changes nothing and
-- returns no row. The check of the points is made again against the row at the moment of the
-- write. The stored claimed mask is kept. The row it returns holds the points and the claimed
-- mask after the change.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.points
      from character_reward_track as held
      where held.character_id = character.character_id
        and held.reward_track_id = $4
    ), 0) = $5
)
insert into character_reward_track (character_id, reward_track_id, points, claimed_mask)
select allowed.character_id, $4, $6, 0
from allowed
on conflict (character_id, reward_track_id) do update
  set points = excluded.points
  where character_reward_track.points = $5
returning points, claimed_mask;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_reward_track_id))
  |> pog.parameter(pog.int(character_reward_track_points))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `bid_market_auction` query
/// defined in `./src/genesis_prime/platform/store/sql/bid_market_auction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BidMarketAuctionRow {
  BidMarketAuctionRow(auction_id: Int)
}

/// The auction `$1` is led by the character `$3` with the bid `$2`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn bid_market_auction(
  db: pog.Connection,
  auction_id: Int,
  arg_2: Int,
  top_bidder_id: Int,
) -> Result(pog.Returned(BidMarketAuctionRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(BidMarketAuctionRow(auction_id:))
  }

  "-- The auction `$1` is led by the character `$3` with the bid `$2`.
update market_auction
set current_bid = $2, top_bidder_id = $3
where auction_id = $1
returning auction_id;
"
  |> pog.query
  |> pog.parameter(pog.int(auction_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(top_bidder_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `borrow_realm_bank_items` query
/// defined in `./src/genesis_prime/platform/store/sql/borrow_realm_bank_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BorrowRealmBankItemsRow {
  BorrowRealmBankItemsRow(item_guid: Int)
}

/// Moves the realm bank of the account `$2` into the items of its character `$1`, each at
/// location 10 and its realm bank slot, and returns the guid of each. It runs in a transaction
/// after lock_account_no_key.sql and before the item statements, so that each of them
/// reads and writes both banks' items in one table; return_realm_bank_items.sql ends every
/// such transaction and moves them back.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn borrow_realm_bank_items(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
) -> Result(pog.Returned(BorrowRealmBankItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(BorrowRealmBankItemsRow(item_guid:))
  }

  "-- Moves the realm bank of the account `$2` into the items of its character `$1`, each at
-- location 10 and its realm bank slot, and returns the guid of each. It runs in a transaction
-- after lock_account_no_key.sql and before the item statements, so that each of them
-- reads and writes both banks' items in one table; return_realm_bank_items.sql ends every
-- such transaction and moves them back.
with borrowed as (
  delete from realm_bank_item as realm
  using character
  where character.character_id = $1
    and character.account_id = $2
    and realm.account_id = $2
  returning
    realm.item_guid, realm.item2_id, realm.bag_index, realm.stack_count, realm.random_stats,
    realm.charges, realm.item_flags, realm.expires_at_unix_ms,
    realm.durability_lost
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost)
overriding system value
select item_guid, $1, item2_id, 10, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost
from borrowed
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `bring_mail_home` query
/// defined in `./src/genesis_prime/platform/store/sql/bring_mail_home.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BringMailHomeRow {
  BringMailHomeRow(held: Int)
}

/// Gives the character `$1` of the account `$2` each mail it sent whose recipient was deleted: due
/// at once, unread, with no sender, asking nothing for its goods, not returnable and never
/// running out. It changes only while the
/// character is still held by the login that asks, that is while its `session_epoch` ($3) is still
/// the one that login was told (load_character.sql). A mail with no recipient is touched by no other
/// character, so the character's row lock orders it. The row it returns says whether the statement
/// found the character held (`held`, 0 or 1).
///
/// The statement runs after lock_character_for_save.sql in one transaction, and the statements
/// that end the mail that ran out and list what is due follow it there.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn bring_mail_home(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
) -> Result(pog.Returned(BringMailHomeRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(BringMailHomeRow(held:))
  }

  "-- Gives the character `$1` of the account `$2` each mail it sent whose recipient was deleted: due
-- at once, unread, with no sender, asking nothing for its goods, not returnable and never
-- running out. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is still
-- the one that login was told (load_character.sql). A mail with no recipient is touched by no other
-- character, so the character's row lock orders it. The row it returns says whether the statement
-- found the character held (`held`, 0 or 1).
--
-- The statement runs after lock_character_for_save.sql in one transaction, and the statements
-- that end the mail that ran out and list what is due follow it there.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
home as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = null,
      returnable = false,
      cod_credits = 0,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  where character_mail.sender_id in (select character_id from allowed)
    and character_mail.recipient_id is null
  returning character_mail.mail_id
)
select (select count(*) from allowed)::int as held;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `buy_from_vendor` query
/// defined in `./src/genesis_prime/platform/store/sql/buy_from_vendor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BuyFromVendorRow {
  BuyFromVendorRow(
    amount: Int,
    item_guid: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
    refund_until_unix_ms: Option(Int),
    refund_unit_price: Option(Int),
    refund_currency_type_id: Option(Int),
    durability_lost: Option(Int),
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// A purchase from a vendor, all or none, in one statement: the amount the character `$1` of
/// the account `$2` holds of the currency type `$4` is lowered by `$6`, each stack of the
/// lists `$8` to `$10` at the same position (an item's guid, the count it is held with, the
/// count it holds after) is raised, and a stack of the Item2 `$7` is inserted at each place
/// of the lists `$11` to `$20` and `$25` (a location, a bag index, a count, the item's random-stat word, its charges, its flags byte, the Unix milliseconds it runs out, -1 for never, and the moment its refund window ends, the price of one item and that price's currency type, each -1 for a stack with no refund, and the points of durability it has lost). It changes only while
/// the character is still held by the login that asks, that is while its `session_epoch`
/// ($3) is still the one that login was told (load_character.sql), only while the character
/// holds exactly `$5` of that currency (the total the login holds) and at least `$6`, and
/// only when each stack to raise is the character's, of the Item2 `$7`, with the count it is
/// held with; otherwise it changes nothing and returns no row. A character with no row for the
/// currency holds 0 of it, so it passes only at a `$6` of 0, and then the statement makes the
/// row at 0. The account's id is in the statement, as for a load.
///
/// The supply satchel's counts change the same way: each material of the lists `$21` to `$23`
/// at the same position (a material id, the count the satchel holds of it, the count it holds
/// after) is written as a row of character_supply_satchel, only while the satchel holds the
/// count named for each of them (no row is 0), so a request made over a count that is no longer
/// the satchel's changes nothing. A count or a material the table's checks refuse breaks them at the
/// statement's end and the statement changes nothing.
///
/// `$24` is the item id the made stack takes, -1 for a new one from the table's sequence. A buy
/// back of an item that does not stack names the id the item was sold under, because what the
/// client is sent for an item is derived from that id. An id that a row still holds breaks
/// `character_item_pkey`, and the statement changes nothing.
///
/// The rows it returns are one for each stack made, each with the amount left and the word, charges, flags byte, moment it
/// runs out, refund and lost durability it was made with, and the crafted_item row of its id, all
/// NULL for an item no one crafted, which a buy back of a crafted item finds there, and so with
/// its item_runes row; one row with no stack when none is made. A place that holds an item breaks the table's
/// `character_item_one_per_slot` at the statement's end and the statement changes nothing,
/// the currency and the raised stacks included. Whether a stack may hold its new count is the
/// Item2's maxStackCount, which the rule checks. The statement runs after
/// lock_character_for_save.sql in one transaction, so it waits for a login that is raising
/// the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn buy_from_vendor(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  held_item2_id: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: List(Int),
  arg_23: List(Int),
  arg_24: Int,
  arg_25: List(Int),
) -> Result(pog.Returned(BuyFromVendorRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use location <- decode.field(2, decode.optional(decode.int))
    use bag_index <- decode.field(3, decode.optional(decode.int))
    use stack_count <- decode.field(4, decode.optional(decode.int))
    use random_stats <- decode.field(5, decode.optional(decode.int))
    use charges <- decode.field(6, decode.optional(decode.int))
    use item_flags <- decode.field(7, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(8, decode.optional(decode.int))
    use refund_until_unix_ms <- decode.field(9, decode.optional(decode.int))
    use refund_unit_price <- decode.field(10, decode.optional(decode.int))
    use refund_currency_type_id <- decode.field(11, decode.optional(decode.int))
    use durability_lost <- decode.field(12, decode.optional(decode.int))
    use core_item2_id <- decode.field(13, decode.optional(decode.int))
    use property_ids <- decode.field(
      14,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      15,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(16, decode.optional(decode.int))
    use split <- decode.field(17, decode.optional(decode.int))
    use crafter_character_id <- decode.field(18, decode.optional(decode.int))
    use rune_slot_word <- decode.field(19, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      20,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(BuyFromVendorRow(
      amount:,
      item_guid:,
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
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- A purchase from a vendor, all or none, in one statement: the amount the character `$1` of
-- the account `$2` holds of the currency type `$4` is lowered by `$6`, each stack of the
-- lists `$8` to `$10` at the same position (an item's guid, the count it is held with, the
-- count it holds after) is raised, and a stack of the Item2 `$7` is inserted at each place
-- of the lists `$11` to `$20` and `$25` (a location, a bag index, a count, the item's random-stat word, its charges, its flags byte, the Unix milliseconds it runs out, -1 for never, and the moment its refund window ends, the price of one item and that price's currency type, each -1 for a stack with no refund, and the points of durability it has lost). It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch`
-- ($3) is still the one that login was told (load_character.sql), only while the character
-- holds exactly `$5` of that currency (the total the login holds) and at least `$6`, and
-- only when each stack to raise is the character's, of the Item2 `$7`, with the count it is
-- held with; otherwise it changes nothing and returns no row. A character with no row for the
-- currency holds 0 of it, so it passes only at a `$6` of 0, and then the statement makes the
-- row at 0. The account's id is in the statement, as for a load.
--
-- The supply satchel's counts change the same way: each material of the lists `$21` to `$23`
-- at the same position (a material id, the count the satchel holds of it, the count it holds
-- after) is written as a row of character_supply_satchel, only while the satchel holds the
-- count named for each of them (no row is 0), so a request made over a count that is no longer
-- the satchel's changes nothing. A count or a material the table's checks refuse breaks them at the
-- statement's end and the statement changes nothing.
--
-- `$24` is the item id the made stack takes, -1 for a new one from the table's sequence. A buy
-- back of an item that does not stack names the id the item was sold under, because what the
-- client is sent for an item is derived from that id. An id that a row still holds breaks
-- `character_item_pkey`, and the statement changes nothing.
--
-- The rows it returns are one for each stack made, each with the amount left and the word, charges, flags byte, moment it
-- runs out, refund and lost durability it was made with, and the crafted_item row of its id, all
-- NULL for an item no one crafted, which a buy back of a crafted item finds there, and so with
-- its item_runes row; one row with no stack when none is made. A place that holds an item breaks the table's
-- `character_item_one_per_slot` at the statement's end and the statement changes nothing,
-- the currency and the raised stacks included. Whether a stack may hold its new count is the
-- Item2's maxStackCount, which the rule checks. The statement runs after
-- lock_character_for_save.sql in one transaction, so it waits for a login that is raising
-- the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.held_count, grow.new_count
  from unnest($8::bigint[], $9::int[], $10::int[])
    as grow (item_guid, held_count, new_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($21::int[], $22::int[], $23::int[])
    as change (material_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= 0
    and $5 >= $6
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = $7
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
    and not exists (
      select 1
      from satchel_changes
      where coalesce((
        select held.count
        from character_supply_satchel as held
        where held.character_id = $1
          and held.material_id = satchel_changes.material_id
      ), 0) <> satchel_changes.held_count
    )
),
spent as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, 0
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = character_currency.amount - $6
  returning amount
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, satchel_changes.material_id, satchel_changes.new_count
  from satchel_changes
  where exists (select 1 from allowed)
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
),
made as (
  insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost)
  overriding system value
  select case when $24::bigint > 0 then $24 else nextval(pg_get_serial_sequence('character_item', 'item_guid')) end, $1, $7, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1), nullif(new_stack.refund_until_unix_ms, -1), nullif(new_stack.refund_unit_price, -1), nullif(new_stack.refund_currency_type_id, -1), new_stack.durability_lost::smallint
  from unnest($11::int[], $12::int[], $13::int[], $14::bigint[], $15::int[], $16::int[], $17::bigint[], $18::bigint[], $19::int[], $20::int[], $25::int[])
    as new_stack (location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost)
  where exists (select 1 from allowed)
  returning item_guid, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost::int as durability_lost
)
select
  spent.amount as amount,
  made.item_guid,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  made.refund_until_unix_ms,
  made.refund_unit_price,
  made.refund_currency_type_id,
  made.durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from spent
left join made on true
left join crafted_item as crafted on crafted.item_guid = made.item_guid
left join item_runes as runes on runes.item_guid = made.item_guid
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_22))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_23))
  |> pog.parameter(pog.int(arg_24))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_25))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `buy_store_offer` query
/// defined in `./src/genesis_prime/platform/store/sql/buy_store_offer.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type BuyStoreOfferRow {
  BuyStoreOfferRow(account_item_row_id: Int, account_item_id: Int)
}

/// A purchase of the item store by the account `$1`, all or none, in one statement. `$3` of the
/// account currency `$2` is taken from the account's total, only while the total holds it; then
/// one entry of the account's inventory is made for each AccountItem id of `$4`, in that order,
/// and the purchase of the offer `$5`, named `$6`, is recorded. It returns each new entry's id
/// with its AccountItem id, in id order, and no row when the total is under the price, so that
/// nothing is written.
///
/// It runs after lock_character_of_login.sql and lock_account_no_key.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn buy_store_offer(
  db: pog.Connection,
  account_id: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: List(Int),
  arg_5: Int,
  arg_6: String,
) -> Result(pog.Returned(BuyStoreOfferRow), pog.QueryError) {
  let decoder = {
    use account_item_row_id <- decode.field(0, decode.int)
    use account_item_id <- decode.field(1, decode.int)
    decode.success(BuyStoreOfferRow(account_item_row_id:, account_item_id:))
  }

  "-- A purchase of the item store by the account `$1`, all or none, in one statement. `$3` of the
-- account currency `$2` is taken from the account's total, only while the total holds it; then
-- one entry of the account's inventory is made for each AccountItem id of `$4`, in that order,
-- and the purchase of the offer `$5`, named `$6`, is recorded. It returns each new entry's id
-- with its AccountItem id, in id order, and no row when the total is under the price, so that
-- nothing is written.
--
-- It runs after lock_character_of_login.sql and lock_account_no_key.sql in one transaction.
with paid as (
  update account_currency
  set amount = amount - $3::bigint
  where account_id = $1
    and account_currency_type_id = $2::int
    and amount >= $3::bigint
  returning account_id
),
delivered as (
  insert into account_item (account_id, account_item_id)
  select paid.account_id, thing.account_item_id
  from paid, unnest($4::int[]) with ordinality as thing (account_item_id, position)
  order by thing.position
  returning account_item_row_id, account_item_id
),
bought as (
  insert into account_purchase (account_id, offer_id, offer_name, account_currency_type_id, price)
  select paid.account_id, $5::int, $6::text, $2::int, $3::bigint
  from paid
)
select account_item_row_id, account_item_id
from delivered
order by account_item_row_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.text(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `change_chat_channel` query
/// defined in `./src/genesis_prime/platform/store/sql/change_chat_channel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ChangeChatChannelRow {
  ChangeChatChannelRow(
    result: Int,
    target_id: Int,
    target_name: String,
    target_is_owner: Bool,
    target_is_moderator: Bool,
    target_is_muted: Bool,
    asker_is_muted: Bool,
  )
}

/// The character `$1` makes the change `$4` to the channel `$2`. `$3` is the folded name
/// (`name_fold.fold`) of the member an action 1 to 6 changes. `$4` is the number of the client's
/// ChatChannelAction (client-facts.toml, "lua.ChatSystemLib.ChatChannelAction"):
/// 1 PassOwner       the asker's owner flag is cleared: the first half of passing ownership,
/// which promote_chat_owner.sql finishes in the same transaction (the channel
/// has at most one owner, by a unique index that is not deferred, so the two
/// changes are two statements, this one first);
/// 2 AddModerator    the named member becomes a moderator;
/// 3 RemoveModerator the named member stops being one;
/// 4 Muted           the named member may not send lines;
/// 5 Unmuted         the named member may send lines again;
/// 6 Kicked          the named member's row is deleted, and the table's trigger passes ownership
/// on if the member owned the channel and deletes the channel if it has no
/// member left;
/// 8 AddPassword     the channel's password becomes `$5`, or none if `$5` is empty;
/// 9 RemovePassword  the channel has no password.
/// `$3` is not read by 8 and 9, and `$5` is read only by 8. The member is found among the
/// channel's own rows, so a name that is no member's and a name nobody has are one answer; the
/// unique index of the folded name (migration 0005) gives at most one.
/// The checks are in this order, and the first that fails gives the result and changes nothing:
/// 1   the channel does not exist;
/// 14  the asker is not in the channel;
/// 3   the asker may not do it: only the owner does 1, 2, 3, 8 and 9, and the owner or a
/// moderator does 4, 5 and 6 (a rule taken from bezgelor's chat core, which the client does
/// not state: its senders' local checks are unread; a moderator may therefore mute or kick
/// the owner, and only the owner sets the password);
/// 20  1 to 6: the asker and the member are one character;
/// 14  1 to 6: the member is not in the channel.
/// The result is 0 when the change was made; the numbers are those of the client's results. A
/// password the table refuses raises its constraint, which rolls the transaction back and leaves
/// the old password. The row also gives the named member as the change leaves it (a kicked one as
/// it was, and after PassOwner the owner that promote_chat_owner.sql makes it), and whether the
/// asker is muted. These are read only with result 0; without a member they are 0, '' and false.
///
/// The statement runs after lock_chat_channel.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn change_chat_channel(
  db: pog.Connection,
  character_id: Int,
  channel_id: Int,
  arg_3: String,
  arg_4: Int,
  arg_5: String,
) -> Result(pog.Returned(ChangeChatChannelRow), pog.QueryError) {
  let decoder = {
    use result <- decode.field(0, decode.int)
    use target_id <- decode.field(1, decode.int)
    use target_name <- decode.field(2, decode.string)
    use target_is_owner <- decode.field(3, decode.bool)
    use target_is_moderator <- decode.field(4, decode.bool)
    use target_is_muted <- decode.field(5, decode.bool)
    use asker_is_muted <- decode.field(6, decode.bool)
    decode.success(ChangeChatChannelRow(
      result:,
      target_id:,
      target_name:,
      target_is_owner:,
      target_is_moderator:,
      target_is_muted:,
      asker_is_muted:,
    ))
  }

  "-- The character `$1` makes the change `$4` to the channel `$2`. `$3` is the folded name
-- (`name_fold.fold`) of the member an action 1 to 6 changes. `$4` is the number of the client's
-- ChatChannelAction (client-facts.toml, \"lua.ChatSystemLib.ChatChannelAction\"):
--   1 PassOwner       the asker's owner flag is cleared: the first half of passing ownership,
--                     which promote_chat_owner.sql finishes in the same transaction (the channel
--                     has at most one owner, by a unique index that is not deferred, so the two
--                     changes are two statements, this one first);
--   2 AddModerator    the named member becomes a moderator;
--   3 RemoveModerator the named member stops being one;
--   4 Muted           the named member may not send lines;
--   5 Unmuted         the named member may send lines again;
--   6 Kicked          the named member's row is deleted, and the table's trigger passes ownership
--                     on if the member owned the channel and deletes the channel if it has no
--                     member left;
--   8 AddPassword     the channel's password becomes `$5`, or none if `$5` is empty;
--   9 RemovePassword  the channel has no password.
-- `$3` is not read by 8 and 9, and `$5` is read only by 8. The member is found among the
-- channel's own rows, so a name that is no member's and a name nobody has are one answer; the
-- unique index of the folded name (migration 0005) gives at most one.
-- The checks are in this order, and the first that fails gives the result and changes nothing:
--   1   the channel does not exist;
--   14  the asker is not in the channel;
--   3   the asker may not do it: only the owner does 1, 2, 3, 8 and 9, and the owner or a
--       moderator does 4, 5 and 6 (a rule taken from bezgelor's chat core, which the client does
--       not state: its senders' local checks are unread; a moderator may therefore mute or kick
--       the owner, and only the owner sets the password);
--   20  1 to 6: the asker and the member are one character;
--   14  1 to 6: the member is not in the channel.
-- The result is 0 when the change was made; the numbers are those of the client's results. A
-- password the table refuses raises its constraint, which rolls the transaction back and leaves
-- the old password. The row also gives the named member as the change leaves it (a kicked one as
-- it was, and after PassOwner the owner that promote_chat_owner.sql makes it), and whether the
-- asker is muted. These are read only with result 0; without a member they are 0, '' and false.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with asker as (
  select is_owner, is_moderator, is_muted
  from character_chat_member
  where channel_id = $2 and character_id = $1
),
target as (
  select
    member.character_id,
    character.name,
    member.is_owner,
    member.is_moderator,
    member.is_muted
  from character
  join character_chat_member as member
    on member.character_id = character.character_id and member.channel_id = $2
  where lower(character.name collate \"und-x-icu\") = $3
),
decided as (
  select case
    when not exists (select 1 from character_chat_channel where channel_id = $2) then 1
    when not exists (select 1 from asker) then 14
    when $4 in (1, 2, 3, 8, 9) and not (select is_owner from asker) then 3
    when $4 in (4, 5, 6) and not (select is_owner or is_moderator from asker) then 3
    when $4 in (1, 2, 3, 4, 5, 6)
      and exists (select 1 from target where character_id = $1) then 20
    when $4 in (1, 2, 3, 4, 5, 6) and not exists (select 1 from target) then 14
    else 0
  end as result
),
demoted as (
  update character_chat_member
  set is_owner = false
  where channel_id = $2 and character_id = $1
    and $4 = 1 and (select result from decided) = 0
  returning 1
),
moderated as (
  update character_chat_member
  set is_moderator = ($4 = 2)
  where channel_id = $2 and character_id = (select character_id from target)
    and $4 in (2, 3) and (select result from decided) = 0
  returning 1
),
muted as (
  update character_chat_member
  set is_muted = ($4 = 4)
  where channel_id = $2 and character_id = (select character_id from target)
    and $4 in (4, 5) and (select result from decided) = 0
  returning 1
),
kicked as (
  delete from character_chat_member
  where channel_id = $2 and character_id = (select character_id from target)
    and $4 = 6 and (select result from decided) = 0
  returning 1
),
passworded as (
  update character_chat_channel
  set password = case when $4 = 8 then nullif($5::text, '') else null end
  where channel_id = $2
    and $4 in (8, 9) and (select result from decided) = 0
  returning 1
)
select
  (select result from decided)::int as result,
  coalesce((select character_id from target), 0)::bigint as target_id,
  coalesce((select name from target), '')::text as target_name,
  coalesce((select is_owner or $4 = 1 from target), false)::bool as target_is_owner,
  coalesce(
    (select case when $4 in (1, 3) then false when $4 = 2 then true else is_moderator end
     from target),
    false
  )::bool as target_is_moderator,
  coalesce(
    (select case when $4 = 4 then true when $4 = 5 then false else is_muted end from target),
    false
  )::bool as target_is_muted,
  coalesce((select is_muted from asker), false)::bool as asker_is_muted;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(channel_id))
  |> pog.parameter(pog.text(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.text(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `change_item_runes` query
/// defined in `./src/genesis_prime/platform/store/sql/change_item_runes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ChangeItemRunesRow {
  ChangeItemRunesRow(character_id: Int, made_guid: Int)
}

/// A change of an item's runes, all or none, in one statement. Each stack of the lists `$9` to
/// `$12` at the same position (an item's guid, the location it is held at, the count it is held
/// with, the count taken) that is taken whole (the count taken is the count held) is deleted,
/// and each taken in part is lowered by the count taken. The bits `$6` are set in the flags byte
/// of the item `$4`, and its item_runes row holds the slot word `$7` and the runes `$8`. A `$16`
/// above 0 is taken off the amount the character holds of the currency type `$14`. The lists
/// `$17` to `$23` at the same position, empty or of one rune that comes out of a slot (its
/// Item2, location, bag index, count, random-stat word, charges and flags byte), are inserted as
/// a new item, whose id is returned, 0 with none.
///
/// It changes only while the character `$1` of the account `$2` is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql), only while the item is the character's at the location `$5` and its
/// item_runes row holds the slot word `$24` and the runes `$13` (0 and an empty list for an
/// item with no row; a reroll changes the word and leaves the runes), and only when
/// every stack taken is the character's, at the location named, which is the inventory (1), with
/// the count it is held with and at least the count taken, and, for a cost above 0, only while
/// the character holds exactly `$15` of the currency and at least the cost; otherwise it changes
/// nothing and returns no row. Runes that a check of the table refuses, or a new item at a
/// place that holds one, break the statement and it changes nothing. The statement runs after
/// lock_character_for_save.sql in one transaction, so it waits for a login that is raising the
/// epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn change_item_runes(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  host_item_guid: Int,
  host_location: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  held_currency_type_id: Int,
  arg_15: Int,
  arg_16: Int,
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: List(Int),
  arg_23: List(Int),
  arg_24: Int,
) -> Result(pog.Returned(ChangeItemRunesRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use made_guid <- decode.field(1, decode.int)
    decode.success(ChangeItemRunesRow(character_id:, made_guid:))
  }

  "-- A change of an item's runes, all or none, in one statement. Each stack of the lists `$9` to
-- `$12` at the same position (an item's guid, the location it is held at, the count it is held
-- with, the count taken) that is taken whole (the count taken is the count held) is deleted,
-- and each taken in part is lowered by the count taken. The bits `$6` are set in the flags byte
-- of the item `$4`, and its item_runes row holds the slot word `$7` and the runes `$8`. A `$16`
-- above 0 is taken off the amount the character holds of the currency type `$14`. The lists
-- `$17` to `$23` at the same position, empty or of one rune that comes out of a slot (its
-- Item2, location, bag index, count, random-stat word, charges and flags byte), are inserted as
-- a new item, whose id is returned, 0 with none.
--
-- It changes only while the character `$1` of the account `$2` is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the item is the character's at the location `$5` and its
-- item_runes row holds the slot word `$24` and the runes `$13` (0 and an empty list for an
-- item with no row; a reroll changes the word and leaves the runes), and only when
-- every stack taken is the character's, at the location named, which is the inventory (1), with
-- the count it is held with and at least the count taken, and, for a cost above 0, only while
-- the character holds exactly `$15` of the currency and at least the cost; otherwise it changes
-- nothing and returns no row. Runes that a check of the table refuses, or a new item at a
-- place that holds one, break the statement and it changes nothing. The statement runs after
-- lock_character_for_save.sql in one transaction, so it waits for a login that is raising the
-- epoch and then reads the epoch that login stored.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($9::bigint[], $10::int[], $11::int[], $12::int[])
    as take (item_guid, location, held_count, taken_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_item as host
      where host.item_guid = $4
        and host.character_id = $1
        and host.location = $5
    )
    and coalesce(
      (select kept.slot_word from item_runes as kept where kept.item_guid = $4),
      0
    ) = $24::int
    and coalesce(
      (select kept.rune_item_ids from item_runes as kept where kept.item_guid = $4),
      '{}'
    ) = $13::int[]
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = taken.location
        and held.location = 1
        and held.stack_count = taken.held_count
        and taken.taken_count >= 1
        and taken.taken_count <= taken.held_count
    ) = (select count(*) from taken)
    and (
      $16::bigint = 0
      or (
        coalesce((
          select held.amount
          from character_currency as held
          where held.character_id = character.character_id
            and held.currency_type_id = $14
        ), 0) = $15
        and $16 > 0
        and $15 >= $16
      )
    )
),
spent as (
  update character_currency as held
  set amount = held.amount - $16
  where held.character_id = $1
    and held.currency_type_id = $14
    and $16 > 0
    and exists (select 1 from allowed)
  returning held.amount
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags)
  select $1, new_item.item2_id, new_item.location::smallint, new_item.bag_index, new_item.stack_count, new_item.random_stats, new_item.charges, new_item.item_flags::smallint
  from unnest($17::int[], $18::int[], $19::int[], $20::int[], $21::bigint[], $22::int[], $23::int[])
    as new_item (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags)
  where exists (select 1 from allowed)
  returning item_guid
),
removed as (
  delete from character_item as held
  using taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count = taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = taken.held_count - taken.taken_count
  from taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count < taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
flagged as (
  update character_item as host
  set item_flags = (host.item_flags | $6::int)::smallint
  where host.item_guid = $4
    and host.character_id = $1
    and exists (select 1 from allowed)
  returning host.item_guid
),
stored as (
  insert into item_runes (item_guid, slot_word, rune_item_ids)
  select flagged.item_guid, $7, $8::int[]
  from flagged
  on conflict (item_guid) do update
    set slot_word = excluded.slot_word, rune_item_ids = excluded.rune_item_ids
  returning item_guid
)
select allowed.character_id, coalesce(made.item_guid, 0) as made_guid
from allowed
left join made on true;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(host_item_guid))
  |> pog.parameter(pog.int(host_location))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_15))
  |> pog.parameter(pog.int(arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_22))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_23))
  |> pog.parameter(pog.int(arg_24))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `change_path_free` query
/// defined in `./src/genesis_prime/platform/store/sql/change_path_free.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ChangePathFreeRow {
  ChangePathFreeRow(character_id: Int)
}

/// A path changed with no fee, in one statement: the character `$1` of the account `$2` changes
/// its active path from `$4` to `$5` and the time of its last change from `$7` (-1 for never)
/// to `$8`. It changes nothing and returns no row unless the character is still held by the
/// login that asks (its `session_epoch` is still the `$3` that login was told,
/// load_character.sql) and holds exactly the path `$4`, the mask `$6` and the time `$7`. It
/// reads and changes no account row. The account's id is in the statement, as for a load.
///
/// A value the character table's checks refuse (a mask without the new path's bit, migration
/// 0077, or a negative time, migration 0078) fails the statement. The mask is only read: a
/// change of the path never changes the paths held.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn change_path_free(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_path: Int,
  arg_5: Int,
  character_unlocked_paths: Int,
  arg_7: Int,
  arg_8: Int,
) -> Result(pog.Returned(ChangePathFreeRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(ChangePathFreeRow(character_id:))
  }

  "-- A path changed with no fee, in one statement: the character `$1` of the account `$2` changes
-- its active path from `$4` to `$5` and the time of its last change from `$7` (-1 for never)
-- to `$8`. It changes nothing and returns no row unless the character is still held by the
-- login that asks (its `session_epoch` is still the `$3` that login was told,
-- load_character.sql) and holds exactly the path `$4`, the mask `$6` and the time `$7`. It
-- reads and changes no account row. The account's id is in the statement, as for a load.
--
-- A value the character table's checks refuse (a mask without the new path's bit, migration
-- 0077, or a negative time, migration 0078) fails the statement. The mask is only read: a
-- change of the path never changes the paths held.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
update character
set path = $5, path_changed_at = $8::bigint
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and character.path = $4
  and character.unlocked_paths = $6
  and character.path_changed_at is not distinct from nullif($7::bigint, -1)
returning character.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_path))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(character_unlocked_paths))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `change_path_paid` query
/// defined in `./src/genesis_prime/platform/store/sql/change_path_paid.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ChangePathPaidRow {
  ChangePathPaidRow(amount: Int)
}

/// A path changed with the cooldown skipped for a fee, in one statement: the character `$1` of
/// the account `$2` changes its active path from `$4` to `$5` and the time of its last change
/// from `$7` (-1 for never) to `$8`, and the account's total of the account currency type `$9`
/// is lowered from `$10` to `$11`, all or none. It changes nothing and returns no row unless
/// the character is still held by the login that asks (its `session_epoch` is still the `$3`
/// that login was told, load_character.sql), the character holds exactly the path `$4`, the
/// mask `$6` and the time `$7`, the account has a row for the currency that holds exactly `$10`
/// (a missing row reads as 0, which no fee can be paid from, so none is made), `$11` is `$10`
/// less the fee `$12`, and `$11` is not below 0. The account's id is in the statement, as for a
/// load. The row it returns holds the total after the debit.
///
/// The path's update takes its rows from the debit's, and the debit takes its row from the
/// character's conditions, so one cannot happen without the other. A value the character
/// table's checks refuse (a mask without the new path's bit, migration 0077, or a negative
/// time, migration 0078) fails the statement, which rolls the debit back with it. The mask is
/// only read: a change of the path never changes the paths held.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored. The total is the
/// account's, shared by its other characters, whose own statements do not wait for this one:
/// the debit's own condition on the amount keeps a second character's spend from using the same
/// tokens, as unlock_path.sql's does.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn change_path_paid(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_path: Int,
  arg_5: Int,
  character_unlocked_paths: Int,
  arg_7: Int,
  arg_8: Int,
  account_currency_type_id: Int,
  arg_10: Int,
  arg_11: Int,
  arg_12: Int,
) -> Result(pog.Returned(ChangePathPaidRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    decode.success(ChangePathPaidRow(amount:))
  }

  "-- A path changed with the cooldown skipped for a fee, in one statement: the character `$1` of
-- the account `$2` changes its active path from `$4` to `$5` and the time of its last change
-- from `$7` (-1 for never) to `$8`, and the account's total of the account currency type `$9`
-- is lowered from `$10` to `$11`, all or none. It changes nothing and returns no row unless
-- the character is still held by the login that asks (its `session_epoch` is still the `$3`
-- that login was told, load_character.sql), the character holds exactly the path `$4`, the
-- mask `$6` and the time `$7`, the account has a row for the currency that holds exactly `$10`
-- (a missing row reads as 0, which no fee can be paid from, so none is made), `$11` is `$10`
-- less the fee `$12`, and `$11` is not below 0. The account's id is in the statement, as for a
-- load. The row it returns holds the total after the debit.
--
-- The path's update takes its rows from the debit's, and the debit takes its row from the
-- character's conditions, so one cannot happen without the other. A value the character
-- table's checks refuse (a mask without the new path's bit, migration 0077, or a negative
-- time, migration 0078) fails the statement, which rolls the debit back with it. The mask is
-- only read: a change of the path never changes the paths held.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. The total is the
-- account's, shared by its other characters, whose own statements do not wait for this one:
-- the debit's own condition on the amount keeps a second character's spend from using the same
-- tokens, as unlock_path.sql's does.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character.path = $4
    and character.unlocked_paths = $6
    and character.path_changed_at is not distinct from nullif($7::bigint, -1)
    and $11::bigint = $10::bigint - $12::bigint
    and $11::bigint >= 0
),
debited as (
  update account_currency
  set amount = $11::bigint
  from allowed
  where account_currency.account_id = $2
    and account_currency.account_currency_type_id = $9
    and account_currency.amount = $10::bigint
  returning account_currency.amount
),
changed as (
  update character
  set path = $5, path_changed_at = $8::bigint
  from debited
  where character.character_id = $1
  returning character.character_id
)
select debited.amount
from debited, changed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_path))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(character_unlocked_paths))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(account_currency_type_id))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `change_supply_satchel` query
/// defined in `./src/genesis_prime/platform/store/sql/change_supply_satchel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ChangeSupplySatchelRow {
  ChangeSupplySatchelRow(material_id: Int)
}

/// The supply satchel's count of the material `$4` of the character `$1` of the account `$2` set
/// to `$6` (the row is made when the satchel held none), in one statement. It changes only while
/// the character is still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql), and only while the satchel holds
/// exactly `$5` of the material (no row is 0); otherwise it changes nothing and returns no row. A
/// count or a material the satchel table's checks refuse breaks them at the statement's end and
/// the statement changes nothing. The row it returns is the material written.
///
/// The statement runs after lock_character_for_save.sql in one transaction with the change it
/// goes with, so it waits for a login that is raising the epoch and then reads the epoch that
/// login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn change_supply_satchel(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_material_id: Int,
  arg_5: Int,
  arg_6: Int,
) -> Result(pog.Returned(ChangeSupplySatchelRow), pog.QueryError) {
  let decoder = {
    use material_id <- decode.field(0, decode.int)
    decode.success(ChangeSupplySatchelRow(material_id:))
  }

  "-- The supply satchel's count of the material `$4` of the character `$1` of the account `$2` set
-- to `$6` (the row is made when the satchel held none), in one statement. It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only while the satchel holds
-- exactly `$5` of the material (no row is 0); otherwise it changes nothing and returns no row. A
-- count or a material the satchel table's checks refuse breaks them at the statement's end and
-- the statement changes nothing. The row it returns is the material written.
--
-- The statement runs after lock_character_for_save.sql in one transaction with the change it
-- goes with, so it waits for a login that is raising the epoch and then reads the epoch that
-- login stored.
insert into character_supply_satchel (character_id, material_id, count)
select character.character_id, $4, $6
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and coalesce((
    select held.count
    from character_supply_satchel as held
    where held.character_id = $1
      and held.material_id = $4
  ), 0) = $5
on conflict (character_id, material_id) do update
  set count = excluded.count
returning material_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_material_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `claim_daily_login` query
/// defined in `./src/genesis_prime/platform/store/sql/claim_daily_login.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ClaimDailyLoginRow {
  ClaimDailyLoginRow(
    login_days: Int,
    streak: Int,
    last_login_day: Int,
    claimed_through: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
    entry_ids: List(Int),
    entry_account_item_ids: List(Int),
  )
}

/// The daily login rewards of the account `$2` claimed by its character `$1`, all or none, in
/// one statement. The account's row is set to the login days `$5`, streak `$6`, last login day
/// `$7` and claimed-through day `$8`, only while the character is still held by the login that
/// claims (its `session_epoch` is `$3`), the account's `claimed_through` is exactly `$4` (a
/// missing row reads as 0) and each stack to raise is the character's, of its Item2, with the
/// count it is held with. The check of `claimed_through` is made again against the row at the
/// moment of the write, so of two claims that run together the second changes nothing. Each stack
/// of the lists `$9` to `$12` at the same position (an item's guid, its Item2, the count it is
/// held with, the count it holds after) is raised, a stack is inserted for each position of the
/// lists `$13` to `$20` (an Item2, a location, a bag index, a count, the item's random-stat word,
/// its charges, its flags byte and the Unix milliseconds it runs out, -1 for never), and each
/// login day of the list `$21` adds an entry to the account inventory of the account item at the
/// same position of the list `$22`, the earliest day first. It returns one row for each stack
/// made, each with the row stored and the ids and account items of the entries added; one row
/// with no stack when none is made; and none when it changed nothing. A place that holds an item breaks the table's
/// `character_item_one_per_slot` at the statement's end and the statement changes nothing.
///
/// It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
/// is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn claim_daily_login(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  account_daily_login_claimed_through: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: Int,
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: List(Int),
) -> Result(pog.Returned(ClaimDailyLoginRow), pog.QueryError) {
  let decoder = {
    use login_days <- decode.field(0, decode.int)
    use streak <- decode.field(1, decode.int)
    use last_login_day <- decode.field(2, decode.int)
    use claimed_through <- decode.field(3, decode.int)
    use item_guid <- decode.field(4, decode.optional(decode.int))
    use item2_id <- decode.field(5, decode.optional(decode.int))
    use location <- decode.field(6, decode.optional(decode.int))
    use bag_index <- decode.field(7, decode.optional(decode.int))
    use stack_count <- decode.field(8, decode.optional(decode.int))
    use random_stats <- decode.field(9, decode.optional(decode.int))
    use charges <- decode.field(10, decode.optional(decode.int))
    use item_flags <- decode.field(11, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(12, decode.optional(decode.int))
    use entry_ids <- decode.field(13, decode.list(decode.int))
    use entry_account_item_ids <- decode.field(14, decode.list(decode.int))
    decode.success(ClaimDailyLoginRow(
      login_days:,
      streak:,
      last_login_day:,
      claimed_through:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
      entry_ids:,
      entry_account_item_ids:,
    ))
  }

  "-- The daily login rewards of the account `$2` claimed by its character `$1`, all or none, in
-- one statement. The account's row is set to the login days `$5`, streak `$6`, last login day
-- `$7` and claimed-through day `$8`, only while the character is still held by the login that
-- claims (its `session_epoch` is `$3`), the account's `claimed_through` is exactly `$4` (a
-- missing row reads as 0) and each stack to raise is the character's, of its Item2, with the
-- count it is held with. The check of `claimed_through` is made again against the row at the
-- moment of the write, so of two claims that run together the second changes nothing. Each stack
-- of the lists `$9` to `$12` at the same position (an item's guid, its Item2, the count it is
-- held with, the count it holds after) is raised, a stack is inserted for each position of the
-- lists `$13` to `$20` (an Item2, a location, a bag index, a count, the item's random-stat word,
-- its charges, its flags byte and the Unix milliseconds it runs out, -1 for never), and each
-- login day of the list `$21` adds an entry to the account inventory of the account item at the
-- same position of the list `$22`, the earliest day first. It returns one row for each stack
-- made, each with the row stored and the ids and account items of the entries added; one row
-- with no stack when none is made; and none when it changed nothing. A place that holds an item breaks the table's
-- `character_item_one_per_slot` at the statement's end and the statement changes nothing.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($9::bigint[], $10::int[], $11::int[], $12::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.claimed_through
      from account_daily_login as held
      where held.account_id = character.account_id
    ), 0) = $4
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
stored as (
  insert into account_daily_login (account_id, login_days, streak, last_login_day, claimed_through)
  select allowed.account_id, $5, $6, $7, $8
  from allowed
  on conflict (account_id) do update
    set login_days = greatest(account_daily_login.login_days, excluded.login_days),
        streak = case
          when excluded.last_login_day >= account_daily_login.last_login_day then excluded.streak
          else account_daily_login.streak
        end,
        last_login_day = greatest(account_daily_login.last_login_day, excluded.last_login_day),
        claimed_through = excluded.claimed_through
    where account_daily_login.claimed_through = $4
  returning login_days, streak, last_login_day, claimed_through
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from stored)
  returning held.item_guid
),
kept as (
  insert into account_item (account_id, account_item_id)
  select $2, day.account_item_id
  from unnest($21::int[], $22::int[]) as day (login_day, account_item_id)
  where exists (select 1 from stored)
  order by day.login_day
  returning account_item_row_id, account_item_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($13::int[], $14::int[], $15::int[], $16::int[], $17::bigint[], $18::int[], $19::int[], $20::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  stored.login_days,
  stored.streak,
  stored.last_login_day,
  stored.claimed_through,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  coalesce((select array_agg(kept.account_item_row_id order by kept.account_item_row_id) from kept), '{}') as entry_ids,
  coalesce((select array_agg(kept.account_item_id order by kept.account_item_row_id) from kept), '{}') as entry_account_item_ids
from stored
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(account_daily_login_claimed_through))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_22))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `claim_path_reward` query
/// defined in `./src/genesis_prime/platform/store/sql/claim_path_reward.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ClaimPathRewardRow {
  ClaimPathRewardRow(
    stored: Bool,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
  )
}

/// Gives the character `$1` of the account `$2` the item of the PathReward row `$4`, once, in
/// one statement. The ledger row of the reward is stored, only while the character is still held
/// by the login that claims (its `session_epoch` is `$3`) and each stack to raise is the
/// character's, of its Item2, with the count it is held with; a ledger row the character holds
/// already is left as it is, and then no item is made. Each stack of the lists `$5` to `$8` at
/// the same position (an item's guid, its Item2, the count it is held with, the count it holds
/// after) is raised, and a stack is inserted for each position of the lists `$9` to `$16` (an
/// Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
/// byte and the Unix milliseconds it runs out, -1 for never). It returns one row for each stack
/// made with `stored` true; one row with no stack when none is made, its `stored` false when the
/// ledger already held the reward; and none when the login is not the character's or a stack to
/// raise is not as held. A place that holds an item breaks the table's
/// `character_item_one_per_slot` at the statement's end and the statement changes nothing.
/// Whether a stack may hold its new count is the Item2's maxStackCount, which the rule checks.
///
/// It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
/// is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn claim_path_reward(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
) -> Result(pog.Returned(ClaimPathRewardRow), pog.QueryError) {
  let decoder = {
    use stored <- decode.field(0, decode.bool)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use item2_id <- decode.field(2, decode.optional(decode.int))
    use location <- decode.field(3, decode.optional(decode.int))
    use bag_index <- decode.field(4, decode.optional(decode.int))
    use stack_count <- decode.field(5, decode.optional(decode.int))
    use random_stats <- decode.field(6, decode.optional(decode.int))
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    decode.success(ClaimPathRewardRow(
      stored:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
    ))
  }

  "-- Gives the character `$1` of the account `$2` the item of the PathReward row `$4`, once, in
-- one statement. The ledger row of the reward is stored, only while the character is still held
-- by the login that claims (its `session_epoch` is `$3`) and each stack to raise is the
-- character's, of its Item2, with the count it is held with; a ledger row the character holds
-- already is left as it is, and then no item is made. Each stack of the lists `$5` to `$8` at
-- the same position (an item's guid, its Item2, the count it is held with, the count it holds
-- after) is raised, and a stack is inserted for each position of the lists `$9` to `$16` (an
-- Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
-- byte and the Unix milliseconds it runs out, -1 for never). It returns one row for each stack
-- made with `stored` true; one row with no stack when none is made, its `stored` false when the
-- ledger already held the reward; and none when the login is not the character's or a stack to
-- raise is not as held. A place that holds an item breaks the table's
-- `character_item_one_per_slot` at the statement's end and the statement changes nothing.
-- Whether a stack may hold its new count is the Item2's maxStackCount, which the rule checks.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($5::bigint[], $6::int[], $7::int[], $8::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
stored as (
  insert into character_path_reward (character_id, path_reward_id)
  select allowed.character_id, $4
  from allowed
  on conflict (character_id, path_reward_id) do nothing
  returning path_reward_id
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from stored)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($9::int[], $10::int[], $11::int[], $12::int[], $13::bigint[], $14::int[], $15::int[], $16::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  exists (select 1 from stored) as stored,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from allowed
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `claim_reward_track` query
/// defined in `./src/genesis_prime/platform/store/sql/claim_reward_track.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ClaimRewardTrackRow {
  ClaimRewardTrackRow(
    points: Int,
    claimed_mask: Int,
    credits: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
    entry_ids: List(Int),
  )
}

/// The claim of a reward track milestone by the character `$1` of the account `$2`, all or none,
/// in one statement. The character's row of the track `$4` is set to the claimed mask `$7`
/// (a row made with the points `$6` when it has none), only while the character is still held by
/// the login that claims (its `session_epoch` is `$3`), the track's `claimed_mask` is exactly `$5`
/// (a missing row reads as 0), the character holds exactly `$8` credits (a missing row reads as 0)
/// and each stack to raise is the character's, of its Item2, with the count it is held with. The
/// check of `claimed_mask` is made again against the row at the moment of the write, so of two
/// claims that run together the second changes nothing. The credits are set to `$9` only when
/// `$9` is not `$8` (a claim that pays none writes no credits row). Each stack of the lists `$10`
/// to `$13` at the same position (an item's guid, its Item2, the count it is held with, the count
/// it holds after) is raised, and a stack is inserted for each position of the lists `$14` to
/// `$21` (an Item2, a location, a bag index, a count, the item's random-stat word, its charges,
/// its flags byte and the Unix milliseconds it runs out, -1 for never). When the AccountItem id
/// `$22` is not 0, an entry of it is added to the account's inventory. It returns one row for
/// each stack made, each with the row the track now holds (its points and mask) and the credits
/// held after and the id of the entry added, when one is; one row with no stack when none is
/// made; and none when it changed nothing. A place
/// that holds an item breaks the table's `character_item_one_per_slot` at the statement's end and
/// the statement changes nothing. Whether a stack may hold its new count is the Item2's
/// maxStackCount, which the rule checks.
///
/// It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
/// is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn claim_reward_track(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_reward_track_id: Int,
  character_reward_track_claimed_mask: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: Int,
  arg_9: Int,
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: Int,
) -> Result(pog.Returned(ClaimRewardTrackRow), pog.QueryError) {
  let decoder = {
    use points <- decode.field(0, decode.int)
    use claimed_mask <- decode.field(1, decode.int)
    use credits <- decode.field(2, decode.int)
    use item_guid <- decode.field(3, decode.optional(decode.int))
    use item2_id <- decode.field(4, decode.optional(decode.int))
    use location <- decode.field(5, decode.optional(decode.int))
    use bag_index <- decode.field(6, decode.optional(decode.int))
    use stack_count <- decode.field(7, decode.optional(decode.int))
    use random_stats <- decode.field(8, decode.optional(decode.int))
    use charges <- decode.field(9, decode.optional(decode.int))
    use item_flags <- decode.field(10, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(11, decode.optional(decode.int))
    use entry_ids <- decode.field(12, decode.list(decode.int))
    decode.success(ClaimRewardTrackRow(
      points:,
      claimed_mask:,
      credits:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
      entry_ids:,
    ))
  }

  "-- The claim of a reward track milestone by the character `$1` of the account `$2`, all or none,
-- in one statement. The character's row of the track `$4` is set to the claimed mask `$7`
-- (a row made with the points `$6` when it has none), only while the character is still held by
-- the login that claims (its `session_epoch` is `$3`), the track's `claimed_mask` is exactly `$5`
-- (a missing row reads as 0), the character holds exactly `$8` credits (a missing row reads as 0)
-- and each stack to raise is the character's, of its Item2, with the count it is held with. The
-- check of `claimed_mask` is made again against the row at the moment of the write, so of two
-- claims that run together the second changes nothing. The credits are set to `$9` only when
-- `$9` is not `$8` (a claim that pays none writes no credits row). Each stack of the lists `$10`
-- to `$13` at the same position (an item's guid, its Item2, the count it is held with, the count
-- it holds after) is raised, and a stack is inserted for each position of the lists `$14` to
-- `$21` (an Item2, a location, a bag index, a count, the item's random-stat word, its charges,
-- its flags byte and the Unix milliseconds it runs out, -1 for never). When the AccountItem id
-- `$22` is not 0, an entry of it is added to the account's inventory. It returns one row for
-- each stack made, each with the row the track now holds (its points and mask) and the credits
-- held after and the id of the entry added, when one is; one row with no stack when none is
-- made; and none when it changed nothing. A place
-- that holds an item breaks the table's `character_item_one_per_slot` at the statement's end and
-- the statement changes nothing. Whether a stack may hold its new count is the Item2's
-- maxStackCount, which the rule checks.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($10::bigint[], $11::int[], $12::int[], $13::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.claimed_mask
      from character_reward_track as held
      where held.character_id = character.character_id
        and held.reward_track_id = $4
    ), 0) = $5
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = 1
    ), 0) = $8
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
stored as (
  insert into character_reward_track (character_id, reward_track_id, points, claimed_mask)
  select allowed.character_id, $4, $6, $7
  from allowed
  on conflict (character_id, reward_track_id) do update
    set claimed_mask = excluded.claimed_mask
    where character_reward_track.claimed_mask = $5
  returning points, claimed_mask
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, 1, $9
  from stored
  where $9 <> $8
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from stored)
  returning held.item_guid
),
kept as (
  insert into account_item (account_id, account_item_id)
  select $2, $22
  from stored
  where $22::int <> 0
  returning account_item_row_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($14::int[], $15::int[], $16::int[], $17::int[], $18::bigint[], $19::int[], $20::int[], $21::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  stored.points,
  stored.claimed_mask,
  $9::bigint as credits,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  coalesce((select array_agg(kept.account_item_row_id) from kept), '{}') as entry_ids
from stored
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_reward_track_id))
  |> pog.parameter(pog.int(character_reward_track_claimed_mask))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `clear_deleted_bidder` query
/// defined in `./src/genesis_prime/platform/store/sql/clear_deleted_bidder.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ClearDeletedBidderRow {
  ClearDeletedBidderRow(auction_id: Int)
}

/// The character `$1`, which is being deleted, leads no auction any more. With time left its
/// bid is lost and the auction has none; after the end the sale stands, so the seller is still
/// paid and the item is lost with the winner.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn clear_deleted_bidder(
  db: pog.Connection,
  top_bidder_id: Int,
) -> Result(pog.Returned(ClearDeletedBidderRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(ClearDeletedBidderRow(auction_id:))
  }

  "-- The character `$1`, which is being deleted, leads no auction any more. With time left its
-- bid is lost and the auction has none; after the end the sale stands, so the seller is still
-- paid and the item is lost with the winner.
update market_auction
set current_bid = case when ends_at > now() then 0 else current_bid end,
  top_bidder_id = null
where top_bidder_id = $1
returning auction_id;
"
  |> pog.query
  |> pog.parameter(pog.int(top_bidder_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Stores the spells `$2` (Spell4 ids) as collected by the character `$1`, each at the next free
/// position in the order given, in the same transaction as the spend of the item that gave them,
/// after the spend statement (spend_character_item.sql or delete_character_item.sql) matched: the
/// caller runs it only then, so the item's change and the spells are saved together or not at
/// all. A spell the character holds already raises
/// (character_collected_spell_pkey), which rolls the whole transaction back, the spend with it.
/// `$3` is the Unix millisecond a rented mount's time ends, or -1 for spells owned for good.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so two writes for one
/// character cannot take one position.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn collect_character_spells(
  db: pog.Connection,
  character_id: Int,
  arg_2: List(Int),
  arg_3: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Stores the spells `$2` (Spell4 ids) as collected by the character `$1`, each at the next free
-- position in the order given, in the same transaction as the spend of the item that gave them,
-- after the spend statement (spend_character_item.sql or delete_character_item.sql) matched: the
-- caller runs it only then, so the item's change and the spells are saved together or not at
-- all. A spell the character holds already raises
-- (character_collected_spell_pkey), which rolls the whole transaction back, the spend with it.
-- `$3` is the Unix millisecond a rented mount's time ends, or -1 for spells owned for good.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so two writes for one
-- character cannot take one position.
insert into character_collected_spell
  (character_id, spell4_id, position, ends_at_unix_ms)
select
  $1,
  given.spell4_id,
  (
    select coalesce(max(position), -1)
    from character_collected_spell
    where character_id = $1
  ) + given.place::int,
  nullif($3::bigint, -1)
from unnest($2::int[]) with ordinality as given(spell4_id, place);
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `convert_resource` query
/// defined in `./src/genesis_prime/platform/store/sql/convert_resource.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ConvertResourceRow {
  ConvertResourceRow(
    character_id: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
  )
}

/// A resource conversion, all or none, in one statement: what the character `$1` of the account
/// `$2` gives up and what the conversion makes. Each stack of the lists `$4` to `$7` at the same
/// position (an item's guid, the location it is held at, which is the bags, the count it is held
/// with, the count taken) that is taken whole is deleted, and each taken in part is lowered by the count taken.
/// Each material of the lists `$8` to `$10` (a material id, the count the supply satchel holds of
/// it, the count it holds after) is written as a row of character_supply_satchel. Each stack of
/// the lists `$11` to `$14` (an item's guid, its Item2, the count it is held with, the count it
/// holds after) is raised, and a stack is inserted for each position of the lists `$15` to `$22`
/// (an Item2, a location, a bag index, a count, the item's random-stat word, its charges, its
/// flags byte and the Unix milliseconds it runs out, -1 for never). Each currency of the lists
/// `$23` to `$25` (a currency type, the amount held, the amount after) is written as a row of
/// character_currency. Each account currency of the lists `$26` to `$28` (likewise) is set in
/// account_currency. Each faction of the lists `$29` to `$32` (a Faction2 id, whether a standing
/// is held, the standing held, the standing after) is written as a row of character_reputation.
///
/// It changes only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql), and only while
/// every holding named is as sent: each stack taken is the character's, at the location named,
/// with the count it is held with; the satchel holds the count named for each material (no row is
/// 0); each stack to raise is the character's, of its Item2, with the count it is held with; each
/// currency and account currency holds the amount named (no row is 0); and each faction holds the
/// standing named, or no row when none is named. Otherwise it returns no row. A count or an
/// amount that a check of the tables refuses, and a place that holds an item after the
/// statement's changes, break the statement's end and it changes nothing.
///
/// The rows it returns are one for each stack made, in the order of their guids; one row with no
/// stack when none is made. It returns no row too when an account currency changed between the
/// check and its write, so the statement runs after lock_character_for_save.sql and
/// lock_account_no_key.sql in one transaction that is rolled back when it returns no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn convert_resource(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: List(Int),
  arg_23: List(Int),
  arg_24: List(Int),
  arg_25: List(Int),
  arg_26: List(Int),
  arg_27: List(Int),
  arg_28: List(Int),
  arg_29: List(Int),
  arg_30: List(Bool),
  arg_31: List(Float),
  arg_32: List(Float),
) -> Result(pog.Returned(ConvertResourceRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use item2_id <- decode.field(2, decode.optional(decode.int))
    use location <- decode.field(3, decode.optional(decode.int))
    use bag_index <- decode.field(4, decode.optional(decode.int))
    use stack_count <- decode.field(5, decode.optional(decode.int))
    use random_stats <- decode.field(6, decode.optional(decode.int))
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    decode.success(ConvertResourceRow(
      character_id:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
    ))
  }

  "-- A resource conversion, all or none, in one statement: what the character `$1` of the account
-- `$2` gives up and what the conversion makes. Each stack of the lists `$4` to `$7` at the same
-- position (an item's guid, the location it is held at, which is the bags, the count it is held
-- with, the count taken) that is taken whole is deleted, and each taken in part is lowered by the count taken.
-- Each material of the lists `$8` to `$10` (a material id, the count the supply satchel holds of
-- it, the count it holds after) is written as a row of character_supply_satchel. Each stack of
-- the lists `$11` to `$14` (an item's guid, its Item2, the count it is held with, the count it
-- holds after) is raised, and a stack is inserted for each position of the lists `$15` to `$22`
-- (an Item2, a location, a bag index, a count, the item's random-stat word, its charges, its
-- flags byte and the Unix milliseconds it runs out, -1 for never). Each currency of the lists
-- `$23` to `$25` (a currency type, the amount held, the amount after) is written as a row of
-- character_currency. Each account currency of the lists `$26` to `$28` (likewise) is set in
-- account_currency. Each faction of the lists `$29` to `$32` (a Faction2 id, whether a standing
-- is held, the standing held, the standing after) is written as a row of character_reputation.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), and only while
-- every holding named is as sent: each stack taken is the character's, at the location named,
-- with the count it is held with; the satchel holds the count named for each material (no row is
-- 0); each stack to raise is the character's, of its Item2, with the count it is held with; each
-- currency and account currency holds the amount named (no row is 0); and each faction holds the
-- standing named, or no row when none is named. Otherwise it returns no row. A count or an
-- amount that a check of the tables refuses, and a place that holds an item after the
-- statement's changes, break the statement's end and it changes nothing.
--
-- The rows it returns are one for each stack made, in the order of their guids; one row with no
-- stack when none is made. It returns no row too when an account currency changed between the
-- check and its write, so the statement runs after lock_character_for_save.sql and
-- lock_account_no_key.sql in one transaction that is rolled back when it returns no row.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($4::bigint[], $5::int[], $6::int[], $7::int[])
    as take (item_guid, location, held_count, taken_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($8::int[], $9::int[], $10::int[])
    as change (material_id, held_count, new_count)
),
grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($11::bigint[], $12::int[], $13::int[], $14::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
currency_changes as (
  select change.currency_type_id, change.held, change.after
  from unnest($23::int[], $24::bigint[], $25::bigint[])
    as change (currency_type_id, held, after)
),
account_changes as (
  select change.account_currency_type_id, change.held, change.after
  from unnest($26::int[], $27::bigint[], $28::bigint[])
    as change (account_currency_type_id, held, after)
),
reputation_changes as (
  select change.faction2_id, change.has_held, change.held, change.after
  from unnest($29::int[], $30::boolean[], $31::real[], $32::real[])
    as change (faction2_id, has_held, held, after)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = 1
        and held.location = taken.location
        and held.stack_count = taken.held_count
        and taken.taken_count >= 1
        and taken.taken_count <= taken.held_count
    ) = (select count(*) from taken)
    and not exists (
      select 1
      from satchel_changes
      where coalesce((
        select held.count
        from character_supply_satchel as held
        where held.character_id = $1
          and held.material_id = satchel_changes.material_id
      ), 0) <> satchel_changes.held_count
    )
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
    and not exists (
      select 1
      from currency_changes
      where coalesce((
        select held.amount
        from character_currency as held
        where held.character_id = $1
          and held.currency_type_id = currency_changes.currency_type_id
      ), 0) <> currency_changes.held
    )
    and not exists (
      select 1
      from account_changes
      where coalesce((
        select held.amount
        from account_currency as held
        where held.account_id = $2
          and held.account_currency_type_id = account_changes.account_currency_type_id
      ), 0) <> account_changes.held
    )
    and not exists (
      select 1
      from reputation_changes
      left join character_reputation as held
        on held.character_id = $1
        and held.faction2_id = reputation_changes.faction2_id
      where case
        when reputation_changes.has_held then held.value is distinct from reputation_changes.held
        else held.value is not null
      end
    )
),
removed as (
  delete from character_item as held
  using taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count = taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = taken.held_count - taken.taken_count
  from taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count < taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, satchel_changes.material_id, satchel_changes.new_count
  from satchel_changes
  where exists (select 1 from allowed)
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, currency_changes.currency_type_id, currency_changes.after
  from currency_changes
  where exists (select 1 from allowed)
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning currency_type_id
),
debited as (
  update account_currency as held
  set amount = account_changes.after
  from account_changes
  where held.account_id = $2
    and held.account_currency_type_id = account_changes.account_currency_type_id
    and held.amount = account_changes.held
    and exists (select 1 from allowed)
  returning held.account_currency_type_id
),
gained as (
  insert into character_reputation (character_id, faction2_id, value)
  select $1, reputation_changes.faction2_id, reputation_changes.after
  from reputation_changes
  where exists (select 1 from allowed)
  on conflict (character_id, faction2_id) do update
    set value = excluded.value
  returning faction2_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($15::int[], $16::int[], $17::int[], $18::int[], $19::bigint[], $20::int[], $21::int[], $22::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  allowed.character_id,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from allowed
left join made on true
where (select count(*) from debited) = (select count(*) from account_changes)
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_22))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_23))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_24))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_25))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_26))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_27))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_28))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_29))
  |> pog.parameter(pog.array(fn(value) { pog.bool(value) }, arg_30))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_31))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_32))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `count_guild_members` query
/// defined in `./src/genesis_prime/platform/store/sql/count_guild_members.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CountGuildMembersRow {
  CountGuildMembersRow(member_count: Int)
}

/// How many members the guild `$1` has.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn count_guild_members(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(CountGuildMembersRow), pog.QueryError) {
  let decoder = {
    use member_count <- decode.field(0, decode.int)
    decode.success(CountGuildMembersRow(member_count:))
  }

  "-- How many members the guild `$1` has.
select count(*) as member_count
from \"character\".guild_member
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `count_guilds_of_character` query
/// defined in `./src/genesis_prime/platform/store/sql/count_guilds_of_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CountGuildsOfCharacterRow {
  CountGuildsOfCharacterRow(memberships: Int)
}

/// How many guilds of the guild type `$2` the character `$1` is in.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn count_guilds_of_character(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(CountGuildsOfCharacterRow), pog.QueryError) {
  let decoder = {
    use memberships <- decode.field(0, decode.int)
    decode.success(CountGuildsOfCharacterRow(memberships:))
  }

  "-- How many guilds of the guild type `$2` the character `$1` is in.
select count(*) as memberships
from \"character\".guild_member
where character_id = $1 and guild_type = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `craft_item` query
/// defined in `./src/genesis_prime/platform/store/sql/craft_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CraftItemRow {
  CraftItemRow(
    character_id: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
  )
}

/// A craft, all or none, in one statement: the materials the character `$1` of the account `$2`
/// gives up, the items the craft makes and the experience it earns. Each stack of the lists `$7`
/// to `$10` at the same position (an item's guid, the location it is held at, the count it is
/// held with, the count taken) that is taken whole (the count taken is the count held) is
/// deleted, and each taken in part is lowered by the count taken. Each material of the lists
/// `$11` to `$13` (a material id, each named once, the count the supply satchel holds of it, the
/// count it holds after) is written as a row of character_supply_satchel. Each stack of the lists
/// `$14` to `$17` (an item's guid, its Item2, the count it is held with, the count it holds
/// after) is raised, and a stack is inserted for each position of the lists `$18` to `$25` (an
/// Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
/// byte and the Unix milliseconds it runs out, -1 for never). A crafted_item row is inserted for
/// the stack made at each place of the lists `$26` to `$33` (a location, a bag index, the power
/// core's Item2, five properties and five charges for each place one after the other in `$29` and
/// `$30`, what one click of charge was worth, the split and the maker). The experience of the
/// character's row for the tradeskill `$4` is set to `$6`.
///
/// It changes only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql), only while
/// the character's row for the tradeskill `$4` is active and holds exactly the experience `$5`,
/// only when every stack taken is the character's, at the location named, with the count it is
/// held with and at least the count taken, only while the satchel holds the count named for
/// each material (no row is 0), and only when each stack to raise is the character's, of its
/// Item2, with the count it is held with; otherwise it changes nothing and returns no row.
/// A count or an experience that a check of the tables refuses, and a place that holds an item
/// after the statement's changes (a place a taken stack frees is free), break the statement's
/// end and it changes nothing. Whether a stack may hold its new count is the Item2's
/// maxStackCount, which the rule checks.
///
/// The rows it returns are one for each stack made, each with its Item2, its word, charges,
/// flags byte, the moment it runs out and its crafted_item row, all NULL for a stack with none,
/// in the order of the lists; one row with no stack when none is made. The statement runs after lock_character_for_save.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn craft_item(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_tradeskill_id: Int,
  held_experience: Int,
  experience: Int,
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
  arg_21: List(Int),
  arg_22: List(Int),
  arg_23: List(Int),
  arg_24: List(Int),
  arg_25: List(Int),
  arg_26: List(Int),
  arg_27: List(Int),
  arg_28: List(Int),
  arg_29: List(Int),
  arg_30: List(Int),
  arg_31: List(Int),
  arg_32: List(Int),
  arg_33: List(Int),
) -> Result(pog.Returned(CraftItemRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use item2_id <- decode.field(2, decode.optional(decode.int))
    use location <- decode.field(3, decode.optional(decode.int))
    use bag_index <- decode.field(4, decode.optional(decode.int))
    use stack_count <- decode.field(5, decode.optional(decode.int))
    use random_stats <- decode.field(6, decode.optional(decode.int))
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    use core_item2_id <- decode.field(10, decode.optional(decode.int))
    use property_ids <- decode.field(
      11,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      12,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(13, decode.optional(decode.int))
    use split <- decode.field(14, decode.optional(decode.int))
    use crafter_character_id <- decode.field(15, decode.optional(decode.int))
    decode.success(CraftItemRow(
      character_id:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
    ))
  }

  "-- A craft, all or none, in one statement: the materials the character `$1` of the account `$2`
-- gives up, the items the craft makes and the experience it earns. Each stack of the lists `$7`
-- to `$10` at the same position (an item's guid, the location it is held at, the count it is
-- held with, the count taken) that is taken whole (the count taken is the count held) is
-- deleted, and each taken in part is lowered by the count taken. Each material of the lists
-- `$11` to `$13` (a material id, each named once, the count the supply satchel holds of it, the
-- count it holds after) is written as a row of character_supply_satchel. Each stack of the lists
-- `$14` to `$17` (an item's guid, its Item2, the count it is held with, the count it holds
-- after) is raised, and a stack is inserted for each position of the lists `$18` to `$25` (an
-- Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
-- byte and the Unix milliseconds it runs out, -1 for never). A crafted_item row is inserted for
-- the stack made at each place of the lists `$26` to `$33` (a location, a bag index, the power
-- core's Item2, five properties and five charges for each place one after the other in `$29` and
-- `$30`, what one click of charge was worth, the split and the maker). The experience of the
-- character's row for the tradeskill `$4` is set to `$6`.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), only while
-- the character's row for the tradeskill `$4` is active and holds exactly the experience `$5`,
-- only when every stack taken is the character's, at the location named, with the count it is
-- held with and at least the count taken, only while the satchel holds the count named for
-- each material (no row is 0), and only when each stack to raise is the character's, of its
-- Item2, with the count it is held with; otherwise it changes nothing and returns no row.
-- A count or an experience that a check of the tables refuses, and a place that holds an item
-- after the statement's changes (a place a taken stack frees is free), break the statement's
-- end and it changes nothing. Whether a stack may hold its new count is the Item2's
-- maxStackCount, which the rule checks.
--
-- The rows it returns are one for each stack made, each with its Item2, its word, charges,
-- flags byte, the moment it runs out and its crafted_item row, all NULL for a stack with none,
-- in the order of the lists; one row with no stack when none is made. The statement runs after lock_character_for_save.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login stored.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as take (item_guid, location, held_count, taken_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($11::int[], $12::int[], $13::int[])
    as change (material_id, held_count, new_count)
),
grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($14::bigint[], $15::int[], $16::int[], $17::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_tradeskill as held
      where held.character_id = $1
        and held.tradeskill_id = $4
        and held.active
        and held.experience = $5
    )
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = taken.location
        and held.stack_count = taken.held_count
        and taken.taken_count >= 1
        and taken.taken_count <= taken.held_count
    ) = (select count(*) from taken)
    and not exists (
      select 1
      from satchel_changes
      where coalesce((
        select held.count
        from character_supply_satchel as held
        where held.character_id = $1
          and held.material_id = satchel_changes.material_id
      ), 0) <> satchel_changes.held_count
    )
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
removed as (
  delete from character_item as held
  using taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count = taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = taken.held_count - taken.taken_count
  from taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count < taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, satchel_changes.material_id, satchel_changes.new_count
  from satchel_changes
  where exists (select 1 from allowed)
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
earned as (
  update character_tradeskill as held
  set experience = $6
  where held.character_id = $1
    and held.tradeskill_id = $4
    and exists (select 1 from allowed)
  returning held.tradeskill_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($18::int[], $19::int[], $20::int[], $21::int[], $22::bigint[], $23::int[], $24::int[], $25::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
),
kept as (
  insert into crafted_item (item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id)
  select
    made.item_guid,
    craft.core_item2_id,
    ($29::int[])[craft.position::int * 5 - 4 : craft.position::int * 5],
    ($30::int[])[craft.position::int * 5 - 4 : craft.position::int * 5]::smallint[],
    craft.charge_step::smallint,
    craft.split::smallint,
    craft.crafter_character_id
  from unnest($26::int[], $27::int[], $28::int[], $31::int[], $32::int[], $33::bigint[])
    with ordinality as craft (location, bag_index, core_item2_id, charge_step, split, crafter_character_id, position)
  join made on made.location = craft.location and made.bag_index = craft.bag_index
  returning item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id
)
select
  allowed.character_id,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  kept.core_item2_id,
  kept.property_ids,
  kept.charges as socket_charges,
  kept.charge_step,
  kept.split,
  kept.crafter_character_id
from allowed
left join made on true
left join kept on kept.item_guid = made.item_guid
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_tradeskill_id))
  |> pog.parameter(pog.int(held_experience))
  |> pog.parameter(pog.int(experience))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_21))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_22))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_23))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_24))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_25))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_26))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_27))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_28))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_29))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_30))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_31))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_32))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_33))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `create_character` query
/// defined in `./src/genesis_prime/platform/store/sql/create_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CreateCharacterRow {
  CreateCharacterRow(character_id: Int)
}

/// Makes a character of an account: at the level the create gave, standing at
/// the start place the create gave (a world, a zone, a position and a facing),
/// with the experience the create gave, the credits the create gave (no row when
/// they are 0, the client's start value) and the values the create request gave.
/// The character's first saved time ($23, Unix milliseconds) is the one the create was
/// given, written as a save writes it (save_place.sql), by integer arithmetic from the
/// epoch and never the column's default of the database's own now(): a recording holds
/// the clock of the step that made the character, not the database's.
/// The character's unlocked paths hold its own path alone, its bit `1 << path` (migration 0077).
/// It makes none, and gives no row, when the
/// account already has as many characters as its slots. A name that another
/// character holds in any case breaks the unique index on
/// lower(name collate "und-x-icu"), which the caller reports as its own error.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn create_character(
  db: pog.Connection,
  arg_1: Int,
  arg_2: String,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: Int,
  arg_12: Int,
  arg_13: Int,
  arg_14: Float,
  arg_15: Float,
  arg_16: Float,
  arg_17: Int,
  arg_18: Float,
  arg_19: Float,
  arg_20: Float,
  arg_21: Int,
  arg_22: Int,
  arg_23: Int,
) -> Result(pog.Returned(CreateCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(CreateCharacterRow(character_id:))
  }

  "-- Makes a character of an account: at the level the create gave, standing at
-- the start place the create gave (a world, a zone, a position and a facing),
-- with the experience the create gave, the credits the create gave (no row when
-- they are 0, the client's start value) and the values the create request gave.
-- The character's first saved time ($23, Unix milliseconds) is the one the create was
-- given, written as a save writes it (save_place.sql), by integer arithmetic from the
-- epoch and never the column's default of the database's own now(): a recording holds
-- the clock of the step that made the character, not the database's.
-- The character's unlocked paths hold its own path alone, its bit `1 << path` (migration 0077).
-- It makes none, and gives no row, when the
-- account already has as many characters as its slots. A name that another
-- character holds in any case breaks the unique index on
-- lower(name collate \"und-x-icu\"), which the caller reports as its own error.
with made as (
  insert into character (
    account_id, name, gender, race_id, class_id, faction_id, level, path,
    world_id, world_zone_id, position_x, position_y, position_z,
    rotation_yaw, rotation_pitch, rotation_roll,
    look_labels, look_values, bones, experience, last_saved_at, unlocked_paths
  )
  select
    $1::bigint, $2::text, $3::int, $4::int, $5::int, $6::int, $17::int, $7::int,
    $12::int, $13::int, $14::real, $15::real, $16::real,
    $18::real, $19::real, $20::real,
    $8::bigint[], $9::bigint[], $10::bigint[], $21::int,
    'epoch'::timestamptz + ($23::bigint::text || ' milliseconds')::interval,
    1 << $7::int
  where (select count(*) from character where account_id = $1::bigint) < $11::bigint
  returning character_id
),
credited as (
  insert into character_currency (character_id, currency_type_id, amount)
  select character_id, 1, $22::bigint from made where $22::bigint > 0
)
select character_id from made;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.parameter(pog.float(arg_14))
  |> pog.parameter(pog.float(arg_15))
  |> pog.parameter(pog.float(arg_16))
  |> pog.parameter(pog.int(arg_17))
  |> pog.parameter(pog.float(arg_18))
  |> pog.parameter(pog.float(arg_19))
  |> pog.parameter(pog.float(arg_20))
  |> pog.parameter(pog.int(arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.parameter(pog.int(arg_23))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Stores the items a new character starts with, one row each, in the places
/// the lists give at the same position. The database gives each row its guid.
/// The `$6` list holds each item's charges. A place the character already holds an item in breaks
/// `character_item_one_per_slot`, and any other value its checks refuse breaks
/// that check; no ask of the create can, so the worker ends on either.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn create_character_items(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Stores the items a new character starts with, one row each, in the places
-- the lists give at the same position. The database gives each row its guid.
-- The `$6` list holds each item's charges. A place the character already holds an item in breaks
-- `character_item_one_per_slot`, and any other value its checks refuse breaks
-- that check; no ask of the create can, so the worker ends on either.
insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges)
select $1::bigint, item2_id, location::smallint, bag_index, stack_count, charges
from unnest($2::int[], $3::int[], $4::int[], $5::int[], $6::int[])
  as new_item (item2_id, location, bag_index, stack_count, charges);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `decline_account_invite` query
/// defined in `./src/genesis_prime/platform/store/sql/decline_account_invite.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeclineAccountInviteRow {
  DeclineAccountInviteRow(held: Int)
}

/// Deletes the invite `$4` that the account `$5` sent the account `$2`, only while the character
/// `$1` is the account `$2`'s and at the login `$3`. `held` is 0 when the login has moved on,
/// and then nothing changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn decline_account_invite(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  invite_id: Int,
  inviter_account_id: Int,
) -> Result(pog.Returned(DeclineAccountInviteRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(DeclineAccountInviteRow(held:))
  }

  "-- Deletes the invite `$4` that the account `$5` sent the account `$2`, only while the character
-- `$1` is the account `$2`'s and at the login `$3`. `held` is 0 when the login has moved on,
-- and then nothing changed.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
gone as (
  delete from account_friend_invite
  where invite_id = $4
    and invitee_account_id = $2
    and inviter_account_id = $5
    and exists (select 1 from held)
)
select count(*)::int as held
from held;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(invite_id))
  |> pog.parameter(pog.int(inviter_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_abandoned_auctions` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_abandoned_auctions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteAbandonedAuctionsRow {
  DeleteAbandonedAuctionsRow(auction_id: Int)
}

/// Among the auctions `$2`, deletes each with no leader whose seller is the character `$1`,
/// which is being deleted, or is gone already: its item is lost.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_abandoned_auctions(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(DeleteAbandonedAuctionsRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(DeleteAbandonedAuctionsRow(auction_id:))
  }

  "-- Among the auctions `$2`, deletes each with no leader whose seller is the character `$1`,
-- which is being deleted, or is gone already: its item is lost.
delete from market_auction
where auction_id = any($2::bigint[])
  and top_bidder_id is null
  and (seller_id = $1 or seller_id is null)
returning auction_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_character` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteCharacterRow {
  DeleteCharacterRow(character_id: Int)
}

/// Deletes the account's character with this id. The account's id is in the
/// statement, so another account's character, which a modified client could
/// name, is never touched. No row means the account has no such character.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_character(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
) -> Result(pog.Returned(DeleteCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(DeleteCharacterRow(character_id:))
  }

  "-- Deletes the account's character with this id. The account's id is in the
-- statement, so another account's character, which a modified client could
-- name, is never touched. No row means the account has no such character.
delete from character
where character_id = $1 and account_id = $2
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_character_item` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_character_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteCharacterItemRow {
  DeleteCharacterItemRow(item_guid: Int)
}

/// Deletes the whole stack of the item `$4` of the character `$1` of the account
/// `$2`, in one statement. It deletes only while the character is still held by
/// the login that asks, that is while its `session_epoch` ($3) is still the one
/// that login was told (load_character.sql), and only when the item is as the
/// request holds it, at the place `$5` and `$6` with the count `$7` and the charges `$8`;
/// otherwise it changes nothing and returns no row. The account's id is in the statement, as
/// for a load. The row it returns is the item it deleted.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login
/// stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_character_item(
  db: pog.Connection,
  item_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  item_guid: Int,
  item_location: Int,
  item_bag_index: Int,
  item_stack_count: Int,
  item_charges: Int,
) -> Result(pog.Returned(DeleteCharacterItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(DeleteCharacterItemRow(item_guid:))
  }

  "-- Deletes the whole stack of the item `$4` of the character `$1` of the account
-- `$2`, in one statement. It deletes only while the character is still held by
-- the login that asks, that is while its `session_epoch` ($3) is still the one
-- that login was told (load_character.sql), and only when the item is as the
-- request holds it, at the place `$5` and `$6` with the count `$7` and the charges `$8`;
-- otherwise it changes nothing and returns no row. The account's id is in the statement, as
-- for a load. The row it returns is the item it deleted.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login
-- stored.
delete from character_item as item
using character
where character.character_id = item.character_id
  and item.item_guid = $4
  and item.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and item.location = $5
  and item.bag_index = $6
  and item.stack_count = $7
  and item.charges = $8
returning item.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(item_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(item_location))
  |> pog.parameter(pog.int(item_bag_index))
  |> pog.parameter(pog.int(item_stack_count))
  |> pog.parameter(pog.int(item_charges))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_character_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_character_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteCharacterMailRow {
  DeleteCharacterMailRow(mail_id: Int)
}

/// Deletes the mail that ends with the character `$1`: mail to it that holds no goods, and any mail
/// that no character can receive once it is gone (to it from a character that was deleted, or from it
/// to one that was), with its items. Mail to it that never runs out ends too: goods it paid for, the
/// price of goods it sold and goods that came back to it are its own, as its bags are, and the
/// sender has no claim to them. Other mail that holds goods of a sender who still exists stays, and
/// the character's delete empties its recipient. Mail it sent to a character that exists stays too.
///
/// It runs after lock_character_mail.sql and before delete_character.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_character_mail(
  db: pog.Connection,
  mail_recipient_id: Int,
) -> Result(pog.Returned(DeleteCharacterMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(DeleteCharacterMailRow(mail_id:))
  }

  "-- Deletes the mail that ends with the character `$1`: mail to it that holds no goods, and any mail
-- that no character can receive once it is gone (to it from a character that was deleted, or from it
-- to one that was), with its items. Mail to it that never runs out ends too: goods it paid for, the
-- price of goods it sold and goods that came back to it are its own, as its bags are, and the
-- sender has no claim to them. Other mail that holds goods of a sender who still exists stays, and
-- the character's delete empties its recipient. Mail it sent to a character that exists stays too.
--
-- It runs after lock_character_mail.sql and before delete_character.sql in one transaction.
with ended as (
  select mail.mail_id
  from character_mail as mail
  where (mail.recipient_id = $1 and mail.sender_id is null)
    or (mail.sender_id = $1 and mail.recipient_id is null)
    or (mail.recipient_id = $1 and mail.expires_at is null)
    or (
      mail.recipient_id = $1
      and mail.gift_credits = 0
      and not exists (select 1 from mail_item as item where item.mail_id = mail.mail_id)
    )
),
items as (
  delete from mail_item
  where mail_id in (select mail_id from ended)
  returning mail_id
)
delete from character_mail
where mail_id in (select mail_id from ended)
returning mail_id;
"
  |> pog.query
  |> pog.parameter(pog.int(mail_recipient_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_current_craft` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_current_craft.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteCurrentCraftRow {
  DeleteCurrentCraftRow(craft_id: Int)
}

/// The end of the grid craft `$4` of the character `$1` of the account `$2`, by a finish or an
/// abandon. It changes only while the character is still held by the login that asks, that is
/// while its `session_epoch` ($3) is still the one that login was told (load_character.sql), and
/// only while the character's craft is the one named and holds exactly `$5` additives; otherwise
/// it changes nothing and returns no row. The row it returns names the craft.
///
/// The statement runs after lock_character_for_save.sql. A finish runs craft_item.sql after it in
/// the same transaction, so the item and the experience come only when this craft's row goes.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_current_craft(
  db: pog.Connection,
  craft_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  craft_id: Int,
  craft_additive_count: Int,
) -> Result(pog.Returned(DeleteCurrentCraftRow), pog.QueryError) {
  let decoder = {
    use craft_id <- decode.field(0, decode.int)
    decode.success(DeleteCurrentCraftRow(craft_id:))
  }

  "-- The end of the grid craft `$4` of the character `$1` of the account `$2`, by a finish or an
-- abandon. It changes only while the character is still held by the login that asks, that is
-- while its `session_epoch` ($3) is still the one that login was told (load_character.sql), and
-- only while the character's craft is the one named and holds exactly `$5` additives; otherwise
-- it changes nothing and returns no row. The row it returns names the craft.
--
-- The statement runs after lock_character_for_save.sql. A finish runs craft_item.sql after it in
-- the same transaction, so the item and the experience come only when this craft's row goes.
delete from character_current_craft as craft
using character
where craft.character_id = $1
  and craft.craft_id = $4
  and craft.additive_count = $5
  and character.character_id = craft.character_id
  and character.account_id = $2
  and character.session_epoch = $3
returning craft.craft_id;
"
  |> pog.query
  |> pog.parameter(pog.int(craft_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(craft_id))
  |> pog.parameter(pog.int(craft_additive_count))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_expired_character_items` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_expired_character_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteExpiredCharacterItemsRow {
  DeleteExpiredCharacterItemsRow(item_guid: Int)
}

/// Deletes the items of the character `$1`, the realm bank's among them while
/// borrow_realm_bank_items.sql has it there, that run out at the Unix millisecond `$2` or
/// earlier, and returns the guid of each: an item the character held that ran out while it
/// was logged out is gone before world entry reads the items. It runs on the transaction of
/// load_character.sql, after the statement that raised the epoch took the character's row, so
/// no save or request of an older login runs between the delete and the read of the items.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_expired_character_items(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(DeleteExpiredCharacterItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(DeleteExpiredCharacterItemsRow(item_guid:))
  }

  "-- Deletes the items of the character `$1`, the realm bank's among them while
-- borrow_realm_bank_items.sql has it there, that run out at the Unix millisecond `$2` or
-- earlier, and returns the guid of each: an item the character held that ran out while it
-- was logged out is gone before world entry reads the items. It runs on the transaction of
-- load_character.sql, after the statement that raised the epoch took the character's row, so
-- no save or request of an older login runs between the delete and the read of the items.
delete from character_item
where character_id = $1
  and expires_at_unix_ms is not null
  and expires_at_unix_ms <= $2
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Removes the guild `$1` and, by their foreign keys, its ranks and members.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_guild(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Removes the guild `$1` and, by their foreign keys, its ranks and members.
delete from \"character\".guild
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Removes the character `$2` from the guild `$1`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_guild_member(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Removes the character `$2` from the guild `$1`.
delete from \"character\".guild_member
where guild_id = $1 and character_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Removes the rank `$2` of the guild `$1`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_guild_rank(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Removes the rank `$2` of the guild `$1`.
delete from \"character\".guild_rank
where guild_id = $1 and rank_index = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteMailRow {
  DeleteMailRow(held: Int, mail_ids: List(Int))
}

/// Each mail of the character `$1` of the account `$2` named in the list `$4` deleted. It changes
/// only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql). Another
/// character's mail, an id deleted already, a mail that holds credits or an item and a mail not yet
/// due (`deliver_at` after now, as mark_mail_read.sql and list_due_mail.sql take it) change nothing
/// and are not returned: the client was never shown a mail not due, so it cannot name one.
/// The account's id is in the statement, as for a load.
/// The row it returns says whether the statement found the character (`held`, 0 or 1) and the
/// ids of the mail it deleted, ascending.
///
/// The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login stored, and its
/// mails are locked by ascending id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_mail(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
) -> Result(pog.Returned(DeleteMailRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use mail_ids <- decode.field(1, decode.list(decode.int))
    decode.success(DeleteMailRow(held:, mail_ids:))
  }

  "-- Each mail of the character `$1` of the account `$2` named in the list `$4` deleted. It changes
-- only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). Another
-- character's mail, an id deleted already, a mail that holds credits or an item and a mail not yet
-- due (`deliver_at` after now, as mark_mail_read.sql and list_due_mail.sql take it) change nothing
-- and are not returned: the client was never shown a mail not due, so it cannot name one.
-- The account's id is in the statement, as for a load.
-- The row it returns says whether the statement found the character (`held`, 0 or 1) and the
-- ids of the mail it deleted, ascending.
--
-- The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login stored, and its
-- mails are locked by ascending id.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from character_mail
  where character_mail.recipient_id in (select character_id from allowed)
    and character_mail.mail_id = any($4::bigint[])
    and character_mail.deliver_at <= now()
    and character_mail.gift_credits = 0
    and not exists (select 1 from mail_item as item where item.mail_id = character_mail.mail_id)
  returning character_mail.mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select array_agg(mail_id order by mail_id) from removed), '{}')::bigint[] as mail_ids;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_market_auction` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_market_auction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteMarketAuctionRow {
  DeleteMarketAuctionRow(auction_id: Int)
}

/// The auction `$1` is deleted, and its item with it: for a buyer who was deleted, or once
/// nothing is left to hand over.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_market_auction(
  db: pog.Connection,
  auction_id: Int,
) -> Result(pog.Returned(DeleteMarketAuctionRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(DeleteMarketAuctionRow(auction_id:))
  }

  "-- The auction `$1` is deleted, and its item with it: for a buyer who was deleted, or once
-- nothing is left to hand over.
delete from market_auction
where auction_id = $1
returning auction_id;
"
  |> pog.query
  |> pog.parameter(pog.int(auction_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_market_order` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_market_order.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteMarketOrderRow {
  DeleteMarketOrderRow(
    count_left: Int,
    price_per_unit: Int,
    stack_size: Int,
    charges: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
  )
}

/// The order `$1` is deleted when it is the character `$2`'s, for the commodity `$3`, and a buy
/// order when `$4`; it returns what the order held. No row means no such order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_market_order(
  db: pog.Connection,
  order_id: Int,
  owner_id: Int,
  item2_id: Int,
  is_buy: Bool,
) -> Result(pog.Returned(DeleteMarketOrderRow), pog.QueryError) {
  let decoder = {
    use count_left <- decode.field(0, decode.int)
    use price_per_unit <- decode.field(1, decode.int)
    use stack_size <- decode.field(2, decode.int)
    use charges <- decode.field(3, decode.int)
    use listed_at_unix_ms <- decode.field(4, decode.int)
    use expires_at_unix_ms <- decode.field(5, decode.int)
    decode.success(DeleteMarketOrderRow(
      count_left:,
      price_per_unit:,
      stack_size:,
      charges:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
    ))
  }

  "-- The order `$1` is deleted when it is the character `$2`'s, for the commodity `$3`, and a buy
-- order when `$4`; it returns what the order held. No row means no such order.
delete from market_order
where order_id = $1 and owner_id = $2 and item2_id = $3 and is_buy = $4
returning
  count_left,
  price_per_unit,
  stack_size,
  charges,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(order_id))
  |> pog.parameter(pog.int(owner_id))
  |> pog.parameter(pog.int(item2_id))
  |> pog.parameter(pog.bool(is_buy))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_residence_decor` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_residence_decor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteResidenceDecorRow {
  DeleteResidenceDecorRow(decor_id: Int)
}

/// Destroys decor of a residence, in the crate or placed, only while the residence is the
/// character's and the login of the epoch is its current one. Answers the ids destroyed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_residence_decor(
  db: pog.Connection,
  c_haracter_id: Int,
  c_account_id: Int,
  c_session_epoch: Int,
  r_esidence_id: Int,
  arg_5: List(Int),
) -> Result(pog.Returned(DeleteResidenceDecorRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    decode.success(DeleteResidenceDecorRow(decor_id:))
  }

  "-- Destroys decor of a residence, in the crate or placed, only while the residence is the
-- character's and the login of the epoch is its current one. Answers the ids destroyed.
delete from residence_decor d
using residence r, character c
where d.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and d.decor_id = any($5::bigint[])
returning d.decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(c_haracter_id))
  |> pog.parameter(pog.int(c_account_id))
  |> pog.parameter(pog.int(c_session_epoch))
  |> pog.parameter(pog.int(r_esidence_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `delete_residence_plug` query
/// defined in `./src/genesis_prime/platform/store/sql/delete_residence_plug.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DeleteResidencePlugRow {
  DeleteResidencePlugRow(residence_id: Int)
}

/// Takes the stored plug of plot $5 of the residence $4 away, only while the residence is the
/// character $1's of the account $2, the login of the epoch $3 is its current one and the plot
/// holds the plug $6, the one that login knows. Answers the residence id when it wrote.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_residence_plug(
  db: pog.Connection,
  c_haracter_id: Int,
  c_account_id: Int,
  c_session_epoch: Int,
  r_esidence_id: Int,
  p_lot_index: Int,
  p_housing_plug_item_id: Int,
) -> Result(pog.Returned(DeleteResidencePlugRow), pog.QueryError) {
  let decoder = {
    use residence_id <- decode.field(0, decode.int)
    decode.success(DeleteResidencePlugRow(residence_id:))
  }

  "-- Takes the stored plug of plot $5 of the residence $4 away, only while the residence is the
-- character $1's of the account $2, the login of the epoch $3 is its current one and the plot
-- holds the plug $6, the one that login knows. Answers the residence id when it wrote.
delete from residence_plug p
using residence r, character c
where p.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and p.plot_index = $5
  and p.housing_plug_item_id = $6
returning p.residence_id;
"
  |> pog.query
  |> pog.parameter(pog.int(c_haracter_id))
  |> pog.parameter(pog.int(c_account_id))
  |> pog.parameter(pog.int(c_session_epoch))
  |> pog.parameter(pog.int(r_esidence_id))
  |> pog.parameter(pog.int(p_lot_index))
  |> pog.parameter(pog.int(p_housing_plug_item_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Deletes the invites past their end that would stand in the way of a new one to the account
/// `$4`: those that wait for it, and one it sent the account `$2`. Only while the character `$1`
/// is the account `$2`'s and at the login `$3`. No account has the id 0, which names nobody.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_run_out_account_invites(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  invite_e_account_id: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Deletes the invites past their end that would stand in the way of a new one to the account
-- `$4`: those that wait for it, and one it sent the account `$2`. Only while the character `$1`
-- is the account `$2`'s and at the login `$3`. No account has the id 0, which names nobody.
delete from account_friend_invite as invite
where invite.expires_at <= now()
  and (
    invite.invitee_account_id = $4
    or (invite.inviter_account_id = $4 and invite.invitee_account_id = $2)
  )
  and exists (
    select 1
    from character
    where character.character_id = $1
      and character.account_id = $2
      and character.session_epoch = $3
  );
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(invite_e_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `deposit_guild_bank_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/deposit_guild_bank_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type DepositGuildBankStackRow {
  DepositGuildBankStackRow(item_guid: Int)
}

/// Moves a whole stack of the character `$1` into the slot `$10` of the tab `$9` of the bank of
/// the guild `$8`, under its guid, in one statement. The stack is the item `$2` in the bag index
/// `$3` holding Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7`, with
/// no moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql) and is
/// set in the bank's row, since a refund is not kept. It returns no row, and changes nothing,
/// when the stack is not as named.
///
/// The statement runs under the guild's row lock and the character's, which every write of its
/// items takes.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn deposit_guild_bank_stack(
  db: pog.Connection,
  held_character_id: Int,
  held_item_guid: Int,
  held_bag_index: Int,
  held_item2_id: Int,
  held_stack_count: Int,
  held_random_stats: Int,
  arg_7: Int,
  arg_8: Int,
  arg_9: Int,
  arg_10: Int,
) -> Result(pog.Returned(DepositGuildBankStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(DepositGuildBankStackRow(item_guid:))
  }

  "-- Moves a whole stack of the character `$1` into the slot `$10` of the tab `$9` of the bank of
-- the guild `$8`, under its guid, in one statement. The stack is the item `$2` in the bag index
-- `$3` holding Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7`, with
-- no moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql) and is
-- set in the bank's row, since a refund is not kept. It returns no row, and changes nothing,
-- when the stack is not as named.
--
-- The statement runs under the guild's row lock and the character's, which every write of its
-- items takes.
with left_bags as (
  delete from character_item as held
  where held.item_guid = $2
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $3
    and held.item2_id = $4
    and held.stack_count = $5
    and held.random_stats = $6
    and (held.item_flags | 8) = ($7::int | 8)
    and held.expires_at_unix_ms is null
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost
)
insert into \"character\".guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost)
select item_guid, $8, $9::int::smallint, $10::int::smallint, item2_id, stack_count, random_stats,
  charges, item_flags | 8, durability_lost
from left_bags
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(held_item_guid))
  |> pog.parameter(pog.int(held_bag_index))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.int(held_stack_count))
  |> pog.parameter(pog.int(held_random_stats))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `empty_mail_gift` query
/// defined in `./src/genesis_prime/platform/store/sql/empty_mail_gift.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EmptyMailGiftRow {
  EmptyMailGiftRow(mail_id: Int)
}

/// Takes the credits out of the mail `$2` of the character `$1` when it is due, has not run out and
/// holds exactly `$3`, above 0, and marks it read, keeping the moment of one that is read already, and not returnable. No
/// row means the mail is not so, and the transaction is then rolled back.
///
/// It runs after lock_character_for_save.sql, lock_mail.sql and set_currency.sql in one transaction;
/// set_currency.sql puts the same credits in the purse, for the current login alone.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn empty_mail_gift(
  db: pog.Connection,
  recipient_id: Int,
  mail_id: Int,
  gift_credits: Int,
) -> Result(pog.Returned(EmptyMailGiftRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(EmptyMailGiftRow(mail_id:))
  }

  "-- Takes the credits out of the mail `$2` of the character `$1` when it is due, has not run out and
-- holds exactly `$3`, above 0, and marks it read, keeping the moment of one that is read already, and not returnable. No
-- row means the mail is not so, and the transaction is then rolled back.
--
-- It runs after lock_character_for_save.sql, lock_mail.sql and set_currency.sql in one transaction;
-- set_currency.sql puts the same credits in the purse, for the current login alone.
update character_mail
set gift_credits = 0,
    returnable = false,
    read_at = coalesce(read_at, now())
where mail_id = $2
  and recipient_id = $1
  and deliver_at <= now()
  and (expires_at is null or expires_at > now())
  and gift_credits = $3
  and $3::bigint > 0
returning mail_id;
"
  |> pog.query
  |> pog.parameter(pog.int(recipient_id))
  |> pog.parameter(pog.int(mail_id))
  |> pog.parameter(pog.int(gift_credits))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `end_character_rentals` query
/// defined in `./src/genesis_prime/platform/store/sql/end_character_rentals.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EndCharacterRentalsRow {
  EndCharacterRentalsRow(held: Int)
}

/// Deletes the rented mounts of the character `$1` of the account `$2` whose time ended at the
/// Unix millisecond `$4` or earlier: at a load, before the collected spells are read, and when
/// a rental's timer asks. It changes only while the character is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). The row it returns says how many characters the statement found
/// (`held`, 0 or 1): held 0 is a character another login holds.
///
/// The statement runs on the transaction of a load, after load_character.sql took the
/// character's row, or after lock_character_for_save.sql.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn end_character_rentals(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(EndCharacterRentalsRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(EndCharacterRentalsRow(held:))
  }

  "-- Deletes the rented mounts of the character `$1` of the account `$2` whose time ended at the
-- Unix millisecond `$4` or earlier: at a load, before the collected spells are read, and when
-- a rental's timer asks. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). The row it returns says how many characters the statement found
-- (`held`, 0 or 1): held 0 is a character another login holds.
--
-- The statement runs on the transaction of a load, after load_character.sql took the
-- character's row, or after lock_character_for_save.sql.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
ended as (
  delete from character_collected_spell
  where character_id in (select character_id from allowed)
    and ends_at_unix_ms <= $4
)
select (select count(*) from allowed)::int as held;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `end_market_orders` query
/// defined in `./src/genesis_prime/platform/store/sql/end_market_orders.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EndMarketOrdersRow {
  EndMarketOrdersRow(
    order_id: Int,
    item2_id: Int,
    is_buy: Bool,
    count_left: Int,
    price_per_unit: Int,
    stack_size: Int,
    charges: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
  )
}

/// The orders of the character `$1` whose time is over, of the commodities `$2`, are deleted; it
/// returns what each held, in ascending id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn end_market_orders(
  db: pog.Connection,
  owner_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(EndMarketOrdersRow), pog.QueryError) {
  let decoder = {
    use order_id <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    use is_buy <- decode.field(2, decode.bool)
    use count_left <- decode.field(3, decode.int)
    use price_per_unit <- decode.field(4, decode.int)
    use stack_size <- decode.field(5, decode.int)
    use charges <- decode.field(6, decode.int)
    use listed_at_unix_ms <- decode.field(7, decode.int)
    use expires_at_unix_ms <- decode.field(8, decode.int)
    decode.success(EndMarketOrdersRow(
      order_id:,
      item2_id:,
      is_buy:,
      count_left:,
      price_per_unit:,
      stack_size:,
      charges:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
    ))
  }

  "-- The orders of the character `$1` whose time is over, of the commodities `$2`, are deleted; it
-- returns what each held, in ascending id.
with ended as (
  delete from market_order
  where owner_id = $1 and item2_id = any($2::int[]) and expires_at <= now()
  returning order_id, item2_id, is_buy, count_left, price_per_unit, stack_size, charges, listed_at, expires_at
)
select
  order_id,
  item2_id,
  is_buy,
  count_left,
  price_per_unit,
  stack_size,
  charges,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms
from ended
order by order_id;
"
  |> pog.query
  |> pog.parameter(pog.int(owner_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `end_run_out_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/end_run_out_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EndRunOutMailRow {
  EndRunOutMailRow(item_guids: List(Int))
}

/// Ends the mail in the list `$2`, sent or received by the character `$1`, that has run out. A
/// mail that holds goods (credits or an item) and whose sender exists goes home: the sender and
/// the recipient change places, and it is due at once, unread, asking nothing for its goods, not
/// returnable and never running out. Any other is deleted with its items. The row it returns holds
/// the guids of the items deleted, ascending.
///
/// It runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_either_mail.sql.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn end_run_out_mail(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(EndRunOutMailRow), pog.QueryError) {
  let decoder = {
    use item_guids <- decode.field(0, decode.list(decode.int))
    decode.success(EndRunOutMailRow(item_guids:))
  }

  "-- Ends the mail in the list `$2`, sent or received by the character `$1`, that has run out. A
-- mail that holds goods (credits or an item) and whose sender exists goes home: the sender and
-- the recipient change places, and it is due at once, unread, asking nothing for its goods, not
-- returnable and never running out. Any other is deleted with its items. The row it returns holds
-- the guids of the items deleted, ascending.
--
-- It runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_either_mail.sql.
with ended as (
  select
    mail.mail_id,
    mail.sender_id is not null
      and (
        mail.gift_credits > 0
        or exists (select 1 from mail_item as item where item.mail_id = mail.mail_id)
      ) as goes_home
  from character_mail as mail
  where (mail.recipient_id = $1 or mail.sender_id = $1)
    and mail.mail_id = any($2::bigint[])
    and mail.expires_at <= now()
),
home as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = character_mail.recipient_id,
      cod_credits = 0,
      returnable = false,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  from ended
  where character_mail.mail_id = ended.mail_id
    and ended.goes_home
),
items as (
  delete from mail_item
  where mail_id in (select mail_id from ended where not goes_home)
  returning item_guid
),
deleted as (
  delete from character_mail
  where mail_id in (select mail_id from ended where not goes_home)
)
select coalesce((select array_agg(item_guid order by item_guid) from items), '{}')::bigint[] as item_guids;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `evict_neighbour` query
/// defined in `./src/genesis_prime/platform/store/sql/evict_neighbour.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type EvictNeighbourRow {
  EvictNeighbourRow(held: Int, removed: Int)
}

/// Both rows of the link of the character `$1` (of the account `$2`, `session_epoch` `$3`) and
/// the neighbour `$4` deleted, while the character is still held by the login that asks. A link
/// that is gone deletes nothing. `held` is 0 when the login is an old one.
///
/// The statement runs after the lock_neighbours.sql of both characters in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn evict_neighbour(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(EvictNeighbourRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use removed <- decode.field(1, decode.int)
    decode.success(EvictNeighbourRow(held:, removed:))
  }

  "-- Both rows of the link of the character `$1` (of the account `$2`, `session_epoch` `$3`) and
-- the neighbour `$4` deleted, while the character is still held by the login that asks. A link
-- that is gone deletes nothing. `held` is 0 when the login is an old one.
--
-- The statement runs after the lock_neighbours.sql of both characters in one transaction.
with held as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from residence_neighbour
  using residence, held
  where residence_neighbour.residence_id = residence.residence_id
    and ((residence.character_id = $1 and residence_neighbour.character_id = $4)
      or (residence.character_id = $4 and residence_neighbour.character_id = $1))
  returning residence_neighbour.character_id
)
select
  (select count(*) from held)::int as held,
  (select count(*) from removed)::int as removed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `fill_character_item_charges` query
/// defined in `./src/genesis_prime/platform/store/sql/fill_character_item_charges.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FillCharacterItemChargesRow {
  FillCharacterItemChargesRow(item_guid: Int)
}

/// Gives the items of the lists `$4` and `$5` at the same position (an item's guid and the
/// charges to give it) their charges, all or none, in one statement: it changes rows only
/// while the character `$1` of the account `$2` is still held by the login that asks, that
/// is while its `session_epoch` ($3) is still the one that login was told (load_character.sql),
/// and only when every item named is the character's and holds none (charges null). A row
/// that already holds charges, another character's row and a stale login stop the whole fill,
/// which changes nothing and returns no row, so a replay changes no row. The rows it returns
/// are the rows it set, one for each item named.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn fill_character_item_charges(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
) -> Result(pog.Returned(FillCharacterItemChargesRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(FillCharacterItemChargesRow(item_guid:))
  }

  "-- Gives the items of the lists `$4` and `$5` at the same position (an item's guid and the
-- charges to give it) their charges, all or none, in one statement: it changes rows only
-- while the character `$1` of the account `$2` is still held by the login that asks, that
-- is while its `session_epoch` ($3) is still the one that login was told (load_character.sql),
-- and only when every item named is the character's and holds none (charges null). A row
-- that already holds charges, another character's row and a stale login stop the whole fill,
-- which changes nothing and returns no row, so a replay changes no row. The rows it returns
-- are the rows it set, one for each item named.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with fills as (
  select fill.item_guid, fill.charges
  from unnest($4::bigint[], $5::int[]) as fill (item_guid, charges)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from fills
      join character_item as held on held.item_guid = fills.item_guid
      where held.character_id = $1
        and held.charges is null
    ) = (select count(*) from fills)
)
update character_item as held
set charges = fills.charges
from fills, allowed
where held.item_guid = fills.item_guid
  and held.character_id = allowed.character_id
returning held.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `fill_market_orders` query
/// defined in `./src/genesis_prime/platform/store/sql/fill_market_orders.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FillMarketOrdersRow {
  FillMarketOrdersRow(changed: Int)
}

/// What a post trades with waiting orders: of the orders of the list `$1`, each with the count of
/// the list `$2` at the same position traded, one traded whole is deleted and one traded in part
/// is lowered. It returns how many orders it changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn fill_market_orders(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(Int),
) -> Result(pog.Returned(FillMarketOrdersRow), pog.QueryError) {
  let decoder = {
    use changed <- decode.field(0, decode.int)
    decode.success(FillMarketOrdersRow(changed:))
  }

  "-- What a post trades with waiting orders: of the orders of the list `$1`, each with the count of
-- the list `$2` at the same position traded, one traded whole is deleted and one traded in part
-- is lowered. It returns how many orders it changed.
with filled as (
  select fill.order_id, fill.traded
  from unnest($1::bigint[], $2::int[]) as fill (order_id, traded)
),
removed as (
  delete from market_order as held
  using filled
  where held.order_id = filled.order_id and held.count_left = filled.traded
  returning held.order_id
),
lowered as (
  update market_order as held
  set count_left = held.count_left - filled.traded
  from filled
  where held.order_id = filled.order_id and held.count_left > filled.traded
  returning held.order_id
)
select ((select count(*) from removed) + (select count(*) from lowered))::int as changed;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_account` query
/// defined in `./src/genesis_prime/platform/store/sql/find_account.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindAccountRow {
  FindAccountRow(
    account_id: Int,
    login_name: String,
    srp_salt: BitArray,
    srp_verifier: BitArray,
    game_account_id: String,
  )
}

/// The account with this login name, as the STS login needs it. The game
/// account id is read as its 8-4-4-4-12 text, the form the STS login's GUIDs
/// are parsed from.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_account(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(FindAccountRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    use login_name <- decode.field(1, decode.string)
    use srp_salt <- decode.field(2, decode.bit_array)
    use srp_verifier <- decode.field(3, decode.bit_array)
    use game_account_id <- decode.field(4, decode.string)
    decode.success(FindAccountRow(
      account_id:,
      login_name:,
      srp_salt:,
      srp_verifier:,
      game_account_id:,
    ))
  }

  "-- The account with this login name, as the STS login needs it. The game
-- account id is read as its 8-4-4-4-12 text, the form the STS login's GUIDs
-- are parsed from.
select
  account_id,
  login_name,
  srp_salt,
  srp_verifier,
  game_account_id::text as game_account_id
from account
where login_name = $1;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_character_by_name` query
/// defined in `./src/genesis_prime/platform/store/sql/find_character_by_name.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindCharacterByNameRow {
  FindCharacterByNameRow(
    character_id: Int,
    account_id: Int,
    name: String,
    faction_id: Int,
  )
}

/// The character with the name `$1`, as the name is folded (`character_name.fold`): the id, the
/// account, the name as stored and the faction. A name that another character holds in any case is the one
/// character, because the unique index on lower(name collate "und-x-icu") (migration 0005) allows
/// one row for each folded name; the statement compares the same expression, so that index serves
/// it. No row means no character has the name. It changes nothing and takes no lock: a character
/// deleted after the answer is met by the write that names it
/// (character_friendship_other_character_exists).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_character_by_name(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(FindCharacterByNameRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use account_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use faction_id <- decode.field(3, decode.int)
    decode.success(FindCharacterByNameRow(
      character_id:,
      account_id:,
      name:,
      faction_id:,
    ))
  }

  "-- The character with the name `$1`, as the name is folded (`character_name.fold`): the id, the
-- account, the name as stored and the faction. A name that another character holds in any case is the one
-- character, because the unique index on lower(name collate \"und-x-icu\") (migration 0005) allows
-- one row for each folded name; the statement compares the same expression, so that index serves
-- it. No row means no character has the name. It changes nothing and takes no lock: a character
-- deleted after the answer is met by the write that names it
-- (character_friendship_other_character_exists).
select character_id, account_id, name, faction_id
from character
where lower(name collate \"und-x-icu\") = $1;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_guild_member_by_name` query
/// defined in `./src/genesis_prime/platform/store/sql/find_guild_member_by_name.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindGuildMemberByNameRow {
  FindGuildMemberByNameRow(character_id: Int, rank_index: Int, permissions: Int)
}

/// The member of the guild `$1` whose character has the name `$2`, whatever its case, with its
/// rank there and the rank's permission word.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_guild_member_by_name(
  db: pog.Connection,
  member_guild_id: Int,
  arg_2: String,
) -> Result(pog.Returned(FindGuildMemberByNameRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use rank_index <- decode.field(1, decode.int)
    use permissions <- decode.field(2, decode.int)
    decode.success(FindGuildMemberByNameRow(
      character_id:,
      rank_index:,
      permissions:,
    ))
  }

  "-- The member of the guild `$1` whose character has the name `$2`, whatever its case, with its
-- rank there and the rank's permission word.
select member.character_id, member.rank_index, rank.permissions
from \"character\".guild_member as member
join character on character.character_id = member.character_id
join \"character\".guild_rank as rank
  on rank.guild_id = member.guild_id and rank.rank_index = member.rank_index
where member.guild_id = $1
  and lower(character.name collate \"und-x-icu\") = lower($2::text collate \"und-x-icu\");
"
  |> pog.query
  |> pog.parameter(pog.int(member_guild_id))
  |> pog.parameter(pog.text(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_guild_of_character` query
/// defined in `./src/genesis_prime/platform/store/sql/find_guild_of_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindGuildOfCharacterRow {
  FindGuildOfCharacterRow(guild_id: Int, rank_index: Int)
}

/// The guilds and circles the character `$1` of the account `$2` is in, in the order it joined
/// them, with its rank in each.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_guild_of_character(
  db: pog.Connection,
  member_character_id: Int,
  character_account_id: Int,
) -> Result(pog.Returned(FindGuildOfCharacterRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use rank_index <- decode.field(1, decode.int)
    decode.success(FindGuildOfCharacterRow(guild_id:, rank_index:))
  }

  "-- The guilds and circles the character `$1` of the account `$2` is in, in the order it joined
-- them, with its rank in each.
select member.guild_id, member.rank_index
from \"character\".guild_member as member
join character on character.character_id = member.character_id
where member.character_id = $1 and character.account_id = $2
order by member.joined_at, member.guild_id;
"
  |> pog.query
  |> pog.parameter(pog.int(member_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_home` query
/// defined in `./src/genesis_prime/platform/store/sql/find_home.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindHomeRow {
  FindHomeRow(
    character_id: Int,
    name: String,
    residence_id: Int,
    housing_property_info_id: Int,
    house_plug_item_id: Int,
    privacy: Int,
    link: Int,
    ignored: Bool,
  )
}

/// Whose home is named: by the owner's folded name ($1, '' for none), by the owner's character
/// id ($2, 0 for none) or by the residence id ($3, 0 for none). One row for the character, with
/// its residence and the house plot's plug (0 for no residence and for no plug), who may enter the
/// home (0 for no residence), whether the character holds an ignore entry (friendship_type 1) for
/// the character $4 who reads and the level $4 has as a neighbour of the home (-1 for no
/// neighbour). No row means nobody is named. The name is compared by the expression of the unique index (migration 0005), and each
/// other key has its own index. It changes nothing and takes no lock.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_home(
  db: pog.Connection,
  arg_1: String,
  character_id: Int,
  arg_3: Int,
  residence_neighbour_character_id: Int,
) -> Result(pog.Returned(FindHomeRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use residence_id <- decode.field(2, decode.int)
    use housing_property_info_id <- decode.field(3, decode.int)
    use house_plug_item_id <- decode.field(4, decode.int)
    use privacy <- decode.field(5, decode.int)
    use link <- decode.field(6, decode.int)
    use ignored <- decode.field(7, decode.bool)
    decode.success(FindHomeRow(
      character_id:,
      name:,
      residence_id:,
      housing_property_info_id:,
      house_plug_item_id:,
      privacy:,
      link:,
      ignored:,
    ))
  }

  "-- Whose home is named: by the owner's folded name ($1, '' for none), by the owner's character
-- id ($2, 0 for none) or by the residence id ($3, 0 for none). One row for the character, with
-- its residence and the house plot's plug (0 for no residence and for no plug), who may enter the
-- home (0 for no residence), whether the character holds an ignore entry (friendship_type 1) for
-- the character $4 who reads and the level $4 has as a neighbour of the home (-1 for no
-- neighbour). No row means nobody is named. The name is compared by the expression of the unique index (migration 0005), and each
-- other key has its own index. It changes nothing and takes no lock.
select
  character.character_id,
  character.name,
  coalesce(residence.residence_id, 0) as residence_id,
  coalesce(residence.housing_property_info_id, 0) as housing_property_info_id,
  coalesce(residence_plug.housing_plug_item_id, 0)::int as house_plug_item_id,
  coalesce(residence.privacy, 0)::int as privacy,
  coalesce(
    (
      select residence_neighbour.permission
      from residence_neighbour
      where residence_neighbour.residence_id = residence.residence_id
        and residence_neighbour.character_id = $4
    ),
    -1
  )::int as link,
  exists (
    select 1
    from character_friendship
    where character_friendship.character_id = character.character_id
      and character_friendship.other_character_id = $4
      and character_friendship.friendship_type = 1
  ) as ignored
from character
left join residence on residence.character_id = character.character_id
left join residence_plug
  on residence_plug.residence_id = residence.residence_id
  and residence_plug.plot_index = 0
where lower(character.name collate \"und-x-icu\") = $1
  or character.character_id = $2
  or character.character_id =
    (select owned.character_id from residence as owned where owned.residence_id = $3);
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(residence_neighbour_character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `find_invitee_account` query
/// defined in `./src/genesis_prime/platform/store/sql/find_invitee_account.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type FindInviteeAccountRow {
  FindInviteeAccountRow(account_id: Int, blocks: Bool)
}

/// The account an account friend invite names, one of three ways: by the login name `$1`
/// without regard to case (account_login_name_folded), by the character of the folded name `$2`
/// (as find_character_by_name.sql folds it), or by the character id `$3`. An unused way is
/// empty or 0. `blocks` says whether the character named by name refuses friend requests: the
/// other ways do not judge it. No row means nobody is named.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn find_invitee_account(
  db: pog.Connection,
  arg_1: String,
  arg_2: String,
  character_id: Int,
) -> Result(pog.Returned(FindInviteeAccountRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    use blocks <- decode.field(1, decode.bool)
    decode.success(FindInviteeAccountRow(account_id:, blocks:))
  }

  "-- The account an account friend invite names, one of three ways: by the login name `$1`
-- without regard to case (account_login_name_folded), by the character of the folded name `$2`
-- (as find_character_by_name.sql folds it), or by the character id `$3`. An unused way is
-- empty or 0. `blocks` says whether the character named by name refuses friend requests: the
-- other ways do not judge it. No row means nobody is named.
select found.account_id, found.blocks
from (
  select account.account_id, false as blocks
  from account
  where $1::text <> '' and lower(account.login_name) = lower($1::text)
  union all
  select character.account_id, character.friend_requests_blocked
  from character
  where $2::text <> '' and lower(character.name collate \"und-x-icu\") = $2::text
  union all
  select character.account_id, false
  from character
  where character.character_id = $3
) as found
limit 1;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.text(arg_2))
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `forget_costume_item` query
/// defined in `./src/genesis_prime/platform/store/sql/forget_costume_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ForgetCostumeItemRow {
  ForgetCostumeItemRow(item2_id: Int)
}

/// Takes the look of the Item2 `$4` out of the account `$2`'s, only while the character `$1` of the
/// account is still held by the login that asks (`session_epoch` $3). No row means nothing changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn forget_costume_item(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  look_item2_id: Int,
) -> Result(pog.Returned(ForgetCostumeItemRow), pog.QueryError) {
  let decoder = {
    use item2_id <- decode.field(0, decode.int)
    decode.success(ForgetCostumeItemRow(item2_id:))
  }

  "-- Takes the look of the Item2 `$4` out of the account `$2`'s, only while the character `$1` of the
-- account is still held by the login that asks (`session_epoch` $3). No row means nothing changed.
delete from account_costume_item as look
using character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and look.account_id = $2
  and look.item2_id = $4
returning look.item2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(look_item2_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `grow_bag_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/grow_bag_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type GrowBagStackRow {
  GrowBagStackRow(item_guid: Int)
}

/// Adds `$8` to a stack of the character `$1`: the item `$2` in the bag index `$3` holding
/// Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
/// compared), with no moment it runs out. It returns no row, and changes nothing, when the stack
/// is not as named.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn grow_bag_stack(
  db: pog.Connection,
  character_id: Int,
  item_guid: Int,
  bag_index: Int,
  item2_id: Int,
  stack_count: Int,
  random_stats: Int,
  arg_7: Int,
  arg_8: Int,
) -> Result(pog.Returned(GrowBagStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(GrowBagStackRow(item_guid:))
  }

  "-- Adds `$8` to a stack of the character `$1`: the item `$2` in the bag index `$3` holding
-- Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
-- compared), with no moment it runs out. It returns no row, and changes nothing, when the stack
-- is not as named.
update character_item
set stack_count = stack_count + $8
where item_guid = $2
  and character_id = $1
  and location = 1
  and bag_index = $3
  and item2_id = $4
  and stack_count = $5
  and random_stats = $6
  and (item_flags | 8) = ($7::int | 8)
  and expires_at_unix_ms is null
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.int(item2_id))
  |> pog.parameter(pog.int(stack_count))
  |> pog.parameter(pog.int(random_stats))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `grow_guild_bank_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/grow_guild_bank_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type GrowGuildBankStackRow {
  GrowGuildBankStackRow(item_guid: Int)
}

/// Adds `$3` to the stack of the item `$2` in the bank of the guild `$1`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn grow_guild_bank_stack(
  db: pog.Connection,
  guild_id: Int,
  item_guid: Int,
  arg_3: Int,
) -> Result(pog.Returned(GrowGuildBankStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(GrowGuildBankStackRow(item_guid:))
  }

  "-- Adds `$3` to the stack of the item `$2` in the bank of the guild `$1`.
update \"character\".guild_bank_item
set stack_count = stack_count + $3
where guild_id = $1 and item_guid = $2
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `insert_current_craft` query
/// defined in `./src/genesis_prime/platform/store/sql/insert_current_craft.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InsertCurrentCraftRow {
  InsertCurrentCraftRow(craft_id: Int)
}

/// The craft a grid or a circuit start stores: the character `$1` of the account `$2` holds the recipe `$4`,
/// made `$5` times at its finish, with no additive, the marker at the origin and the elements
/// `$6` of its sockets, 0 for a grid craft. It changes only
/// while the character is still held by the login that asks, that is while its `session_epoch`
/// ($3) is still the one that login was told (load_character.sql); otherwise it returns no row.
/// A character that holds a craft already breaks character_current_craft_pkey, which rolls the
/// transaction back. The row it returns holds the craft's id, which no other start has.
///
/// The statement runs after lock_character_for_save.sql and craft_item.sql in one transaction,
/// so the materials leave with it or not at all.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_current_craft(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
) -> Result(pog.Returned(InsertCurrentCraftRow), pog.QueryError) {
  let decoder = {
    use craft_id <- decode.field(0, decode.int)
    decode.success(InsertCurrentCraftRow(craft_id:))
  }

  "-- The craft a grid or a circuit start stores: the character `$1` of the account `$2` holds the recipe `$4`,
-- made `$5` times at its finish, with no additive, the marker at the origin and the elements
-- `$6` of its sockets, 0 for a grid craft. It changes only
-- while the character is still held by the login that asks, that is while its `session_epoch`
-- ($3) is still the one that login was told (load_character.sql); otherwise it returns no row.
-- A character that holds a craft already breaks character_current_craft_pkey, which rolls the
-- transaction back. The row it returns holds the craft's id, which no other start has.
--
-- The statement runs after lock_character_for_save.sql and craft_item.sql in one transaction,
-- so the materials leave with it or not at all.
insert into character_current_craft
  (character_id, tradeskill_schematic2_id, craft_count, additive_count, marker_x, marker_y,
   socket_groups)
select character.character_id, $4, $5, 0, 0, 0, $6
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
returning craft_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `insert_guild` query
/// defined in `./src/genesis_prime/platform/store/sql/insert_guild.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InsertGuildRow {
  InsertGuildRow(guild_id: Int)
}

/// A guild of the guild type `$1` with the name `$2` and the banner `$3`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_guild(
  db: pog.Connection,
  arg_1: Int,
  arg_2: String,
  arg_3: List(Int),
) -> Result(pog.Returned(InsertGuildRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    decode.success(InsertGuildRow(guild_id:))
  }

  "-- A guild of the guild type `$1` with the name `$2` and the banner `$3`.
insert into \"character\".guild (guild_type, name, banner)
values ($1, $2, $3)
returning guild_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The character `$2` as a member of rank `$3` of the guild `$1`, under the guild's type.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_guild_member(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The character `$2` as a member of rank `$3` of the guild `$1`, under the guild's type.
insert into \"character\".guild_member (character_id, guild_type, guild_id, rank_index)
select $2, guild_type, guild_id, $3
from \"character\".guild
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The ranks of the guild `$1`: the places `$2`, names `$3` and permission words `$4`, taken
/// together in order, with their tab rights words `$5` and daily money and repair limits `$6`
/// and `$7`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_guild_ranks(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
  arg_3: List(String),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The ranks of the guild `$1`: the places `$2`, names `$3` and permission words `$4`, taken
-- together in order, with their tab rights words `$5` and daily money and repair limits `$6`
-- and `$7`.
insert into \"character\".guild_rank (
  guild_id, rank_index, name, permissions,
  bank_tab_rights, bank_money_limit, bank_repair_limit
)
select
  $1, rank.rank_index, rank.name, rank.permissions,
  rank.tab_rights, rank.money_limit, rank.repair_limit
from unnest(
  $2::int[], $3::text[], $4::int[], $5::bigint[], $6::bigint[], $7::bigint[]
) as rank(rank_index, name, permissions, tab_rights, money_limit, repair_limit);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The guild `$1` has bought the bank tab `$2`, which has no name yet.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_guild_tab(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The guild `$1` has bought the bank tab `$2`, which has no name yet.
insert into \"character\".guild_bank_tab (guild_id, tab)
values ($1, $2);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `insert_hidden_centres` query
/// defined in `./src/genesis_prime/platform/store/sql/insert_hidden_centres.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InsertHiddenCentresRow {
  InsertHiddenCentresRow(tradeskill_schematic2_id: Int)
}

/// Keeps where the character `$1` has its hidden circles: the recipes `$2` (TradeskillSchematic2
/// ids) at `$3`, `$4` (three lists of one length). A circle the character holds already is left
/// where it is. The rows it returns are those it stored.
///
/// The statement runs in the transaction of a grid craft's finish, after
/// lock_character_for_save.sql and delete_current_craft.sql, which checks the epoch.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_hidden_centres(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
  arg_3: List(Float),
  arg_4: List(Float),
) -> Result(pog.Returned(InsertHiddenCentresRow), pog.QueryError) {
  let decoder = {
    use tradeskill_schematic2_id <- decode.field(0, decode.int)
    decode.success(InsertHiddenCentresRow(tradeskill_schematic2_id:))
  }

  "-- Keeps where the character `$1` has its hidden circles: the recipes `$2` (TradeskillSchematic2
-- ids) at `$3`, `$4` (three lists of one length). A circle the character holds already is left
-- where it is. The rows it returns are those it stored.
--
-- The statement runs in the transaction of a grid craft's finish, after
-- lock_character_for_save.sql and delete_current_craft.sql, which checks the epoch.
insert into character_hidden_centre (character_id, tradeskill_schematic2_id, centre_x, centre_y)
select $1, entry.schematic_id, entry.centre_x, entry.centre_y
from unnest($2::int[], $3::real[], $4::real[]) as entry (schematic_id, centre_x, centre_y)
on conflict do nothing
returning tradeskill_schematic2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `insert_residence_decor` query
/// defined in `./src/genesis_prime/platform/store/sql/insert_residence_decor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InsertResidenceDecorRow {
  InsertResidenceDecorRow(decor_id: Int)
}

/// Adds decor to a residence, one row for each element of the arrays in the order given, only
/// while the residence is the character's and the login of the epoch is its current one. A parent
/// of 0 is none. Answers the ids of the rows added; none when the fence does not hold.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_residence_decor(
  db: pog.Connection,
  c_haracter_id: Int,
  c_account_id: Int,
  c_session_epoch: Int,
  r_esidence_id: Int,
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Float),
  arg_11: List(Float),
  arg_12: List(Float),
  arg_13: List(Float),
  arg_14: List(Float),
  arg_15: List(Float),
  arg_16: List(Float),
  arg_17: List(Float),
  arg_18: List(Int),
) -> Result(pog.Returned(InsertResidenceDecorRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    decode.success(InsertResidenceDecorRow(decor_id:))
  }

  "-- Adds decor to a residence, one row for each element of the arrays in the order given, only
-- while the residence is the character's and the login of the epoch is its current one. A parent
-- of 0 is none. Answers the ids of the rows added; none when the fence does not hold.
insert into residence_decor (residence_id, housing_decor_info_id, color_shift_id, decor_type,
  mannequin_word, plot_index, scale, position_x, position_y, position_z, rotation_x, rotation_y,
  rotation_z, rotation_w, parent_decor_id)
select r.residence_id, added.info_id, added.colour, added.decor_type, added.mannequin_word,
  added.plot_index, added.scale, added.position_x, added.position_y, added.position_z,
  added.rotation_x, added.rotation_y, added.rotation_z, added.rotation_w,
  nullif(added.parent, 0)
from residence r
join character c on c.character_id = r.character_id
cross join unnest($5::int[], $6::int[], $7::int[], $8::bigint[], $9::int[], $10::real[],
  $11::real[], $12::real[], $13::real[], $14::real[], $15::real[], $16::real[], $17::real[],
  $18::bigint[]) with ordinality as added(info_id, colour, decor_type, mannequin_word,
  plot_index, scale, position_x, position_y, position_z, rotation_x, rotation_y, rotation_z,
  rotation_w, parent, place)
where c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
order by added.place
returning decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(c_haracter_id))
  |> pog.parameter(pog.int(c_account_id))
  |> pog.parameter(pog.int(c_session_epoch))
  |> pog.parameter(pog.int(r_esidence_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `invite_account_friend` query
/// defined in `./src/genesis_prime/platform/store/sql/invite_account_friend.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InviteAccountFriendRow {
  InviteAccountFriendRow(verdict: String, other_names: List(String))
}

/// Judges an account friend invite of the account `$2`, acting character `$1` at the login `$3`,
/// to the account `$4` (0 when nobody was found), and stores it when nothing stands against it.
/// `$5` says that the character named refuses friend requests, `$6` is the note, `$7` the most
/// friends of an account, `$8` the most invites that wait for one and `$9` how long one waits,
/// in seconds. The verdict is the first case that holds, in the order of the branches below.
///
/// One invite id is taken for every invite judged, stored or not, so the ids tell nobody
/// whether an address was found. `other_names` are the names of the invited account's
/// characters when the invite is stored. No row means the login has moved on.
///
/// The statement runs after lock_accounts.sql and delete_run_out_account_invites.sql in one
/// transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn invite_account_friend(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  friend_account_id: Int,
  arg_5: Bool,
  arg_6: String,
  arg_7: Int,
  arg_8: Int,
  arg_9: Int,
) -> Result(pog.Returned(InviteAccountFriendRow), pog.QueryError) {
  let decoder = {
    use verdict <- decode.field(0, decode.string)
    use other_names <- decode.field(1, decode.list(decode.string))
    decode.success(InviteAccountFriendRow(verdict:, other_names:))
  }

  "-- Judges an account friend invite of the account `$2`, acting character `$1` at the login `$3`,
-- to the account `$4` (0 when nobody was found), and stores it when nothing stands against it.
-- `$5` says that the character named refuses friend requests, `$6` is the note, `$7` the most
-- friends of an account, `$8` the most invites that wait for one and `$9` how long one waits,
-- in seconds. The verdict is the first case that holds, in the order of the branches below.
--
-- One invite id is taken for every invite judged, stored or not, so the ids tell nobody
-- whether an address was found. `other_names` are the names of the invited account's
-- characters when the invite is stored. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql and delete_run_out_account_invites.sql in one
-- transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
next_id as materialized (
  select nextval(pg_get_serial_sequence('account_friend_invite', 'invite_id'))
    as invite_id
  from held
),
judged as (
  select case
    when (select count(*) from account_friendship where account_id = $2) >= $7
      then 'own_friends_full'
    when not exists (select 1 from account where account_id = $4)
      then 'nobody_found'
    when $4 = $2
      then 'own_account'
    when exists (
      select 1 from account_friendship
      where account_id = $2 and friend_account_id = $4
    )
      then 'already_friends'
    when $5::boolean
      then 'character_blocks'
    when exists (
      select 1 from account_social where account_id = $4 and ignores_strangers
    ) and not exists (
      select 1
      from character_friendship as entry
      join character as lister on lister.character_id = entry.character_id
      join character as listed on listed.character_id = entry.other_character_id
      where lister.account_id = $4
        and listed.account_id = $2
        and entry.friendship_type in (0, 4)
    )
      then 'refuses_strangers'
    when (
      select count(*) from account_friend_invite
      where invitee_account_id = $4 and expires_at > now()
    ) >= $8
      then 'invites_full'
    when exists (
      select 1 from account_friend_invite
      where (inviter_account_id = $2 and invitee_account_id = $4)
        or (inviter_account_id = $4 and invitee_account_id = $2)
    )
      then 'invite_waits'
    when exists (
      select 1
      from character_friendship as entry
      join character as lister on lister.character_id = entry.character_id
      join character as listed on listed.character_id = entry.other_character_id
      where lister.account_id = $4
        and listed.account_id = $2
        and entry.friendship_type = 1
    )
      then 'ignored'
    else 'stored'
  end as verdict
  from held
),
stored as (
  insert into account_friend_invite (
    invite_id, inviter_account_id, invitee_account_id, note, expires_at
  )
  select next_id.invite_id, $2, $4, $6, now() + $9::int * interval '1 second'
  from judged, next_id
  where judged.verdict = 'stored'
)
select
  judged.verdict,
  array(
    select name from character
    where account_id = $4 and judged.verdict = 'stored'
    order by character_id
  ) as other_names
from judged, next_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(friend_account_id))
  |> pog.parameter(pog.bool(arg_5))
  |> pog.parameter(pog.text(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `join_or_create_chat_channel` query
/// defined in `./src/genesis_prime/platform/store/sql/join_or_create_chat_channel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type JoinOrCreateChatChannelRow {
  JoinOrCreateChatChannelRow(
    result: Int,
    channel_id: Int,
    name: String,
    is_owner: Bool,
    slot: Int,
  )
}

/// The character `$1` joins the custom chat channel named `$2`, or makes it and owns it when no
/// channel has the name. The channel is found by the name whatever the case. `$3` is the
/// password the character gave, empty for none; `$4` is the most channels a character may be in;
/// `$5` is the number the character asks to speak with, 0 for none.
/// The checks are in this order (bezgelor's chat core is the lead; the client does not state it),
/// and the first that fails gives the result and changes nothing:
/// 23  the character is in `$4` channels already, whether or not the channel exists;
/// 12  the channel exists and the character is in it, whatever password it gave;
/// 2   the channel has a password and the one given is another (the empty one is none).
/// The result is 0 when the character joined or made the channel. A new channel stores `$2` as
/// given and its password, null when empty; a joined one keeps its first spelling.
/// The member gets the number `$5` when it is from 1 to 99 and none of the character's channels
/// has it, and the lowest of 1 to 99 that none has otherwise. It keeps it while it is a member.
/// The row says the result, the channel's id (0 when the result is not 0), its stored name,
/// whether the character is its owner and the member's number (0 when the result is not 0).
/// A character that does not exist, or a name or password the table refuses, raises its
/// constraint, which rolls the transaction back, so no channel is left without a member.
///
/// The statement runs after lock_character_for_chat.sql and lock_chat_name.sql in one
/// transaction, and takes the found channel's row lock, so it follows any leave of that channel.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn join_or_create_chat_channel(
  db: pog.Connection,
  character_id: Int,
  arg_2: String,
  arg_3: String,
  arg_4: Int,
  arg_5: Int,
) -> Result(pog.Returned(JoinOrCreateChatChannelRow), pog.QueryError) {
  let decoder = {
    use result <- decode.field(0, decode.int)
    use channel_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use is_owner <- decode.field(3, decode.bool)
    use slot <- decode.field(4, decode.int)
    decode.success(JoinOrCreateChatChannelRow(
      result:,
      channel_id:,
      name:,
      is_owner:,
      slot:,
    ))
  }

  "-- The character `$1` joins the custom chat channel named `$2`, or makes it and owns it when no
-- channel has the name. The channel is found by the name whatever the case. `$3` is the
-- password the character gave, empty for none; `$4` is the most channels a character may be in;
-- `$5` is the number the character asks to speak with, 0 for none.
-- The checks are in this order (bezgelor's chat core is the lead; the client does not state it),
-- and the first that fails gives the result and changes nothing:
--   23  the character is in `$4` channels already, whether or not the channel exists;
--   12  the channel exists and the character is in it, whatever password it gave;
--   2   the channel has a password and the one given is another (the empty one is none).
-- The result is 0 when the character joined or made the channel. A new channel stores `$2` as
-- given and its password, null when empty; a joined one keeps its first spelling.
-- The member gets the number `$5` when it is from 1 to 99 and none of the character's channels
-- has it, and the lowest of 1 to 99 that none has otherwise. It keeps it while it is a member.
-- The row says the result, the channel's id (0 when the result is not 0), its stored name,
-- whether the character is its owner and the member's number (0 when the result is not 0).
-- A character that does not exist, or a name or password the table refuses, raises its
-- constraint, which rolls the transaction back, so no channel is left without a member.
--
-- The statement runs after lock_character_for_chat.sql and lock_chat_name.sql in one
-- transaction, and takes the found channel's row lock, so it follows any leave of that channel.
with mine as (
  select count(*) as places
  from character_chat_member
  where character_id = $1
),
existing as (
  select channel_id, name, password
  from character_chat_channel
  where lower(name collate \"und-x-icu\") = lower($2::text collate \"und-x-icu\")
  for no key update
),
decided as (
  select case
    when (select places from mine) >= $4 then 23
    when not exists (select 1 from existing) then 0
    when exists (
      select 1
      from character_chat_member as member
      join existing on existing.channel_id = member.channel_id
      where member.character_id = $1
    ) then 12
    when (select password from existing) is not null
      and (select password from existing) is distinct from nullif($3::text, '') then 2
    else 0
  end as result
),
created as (
  insert into character_chat_channel (name, password)
  select $2::text, nullif($3::text, '')
  from decided
  where decided.result = 0 and not exists (select 1 from existing)
  returning channel_id, name
),
target as (
  select channel_id, name from created
  union all
  select channel_id, name from existing
  where (select result from decided) = 0
),
numbered as (
  select coalesce(
    (
      select $5::bigint
      where $5::bigint between 1 and 99
        and not exists (
          select 1 from character_chat_member where character_id = $1 and slot = $5::bigint
        )
    ),
    (
      select min(free.slot)
      from generate_series(1, 99) as free (slot)
      where not exists (
        select 1 from character_chat_member as member
        where member.character_id = $1 and member.slot = free.slot
      )
    )
  )::smallint as slot
),
joined as (
  insert into character_chat_member (channel_id, character_id, is_owner, slot)
  select target.channel_id, $1, exists (select 1 from created), numbered.slot
  from target
  cross join numbered
  returning is_owner, slot
)
select
  (select result from decided)::int as result,
  coalesce((select channel_id from target), 0)::bigint as channel_id,
  coalesce((select name from target), '')::text as name,
  coalesce((select is_owner from joined), false) as is_owner,
  coalesce((select slot from joined), 0)::int as slot;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.text(arg_2))
  |> pog.parameter(pog.text(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `learn_character_schematic` query
/// defined in `./src/genesis_prime/platform/store/sql/learn_character_schematic.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LearnCharacterSchematicRow {
  LearnCharacterSchematicRow(held: Int, added: List(Int))
}

/// Recipes learned, in one statement: the character `$1` of the account `$2` learns the
/// recipes `$4` (TradeskillSchematic2 ids). It changes only while the character is still held
/// by the login that asks, that is while its `session_epoch` ($3) is still the one that login
/// was told (load_character.sql); a recipe the character holds already changes nothing. The
/// account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and the
/// recipes it stored (`added`, in id order): held 0 is a character another login holds, and a
/// recipe held already is not in `added`.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn learn_character_schematic(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
) -> Result(pog.Returned(LearnCharacterSchematicRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use added <- decode.field(1, decode.list(decode.int))
    decode.success(LearnCharacterSchematicRow(held:, added:))
  }

  "-- Recipes learned, in one statement: the character `$1` of the account `$2` learns the
-- recipes `$4` (TradeskillSchematic2 ids). It changes only while the character is still held
-- by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql); a recipe the character holds already changes nothing. The
-- account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and the
-- recipes it stored (`added`, in id order): held 0 is a character another login holds, and a
-- recipe held already is not in `added`.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
added as (
  insert into character_schematic (character_id, tradeskill_schematic2_id)
  select allowed.character_id, recipe.id
  from allowed
  cross join unnest($4::int[]) as recipe(id)
  on conflict do nothing
  returning tradeskill_schematic2_id
)
select
  (select count(*) from allowed)::int as held,
  array(
    select tradeskill_schematic2_id from added order by tradeskill_schematic2_id
  )::int[] as added;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `learn_character_schematics` query
/// defined in `./src/genesis_prime/platform/store/sql/learn_character_schematics.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LearnCharacterSchematicsRow {
  LearnCharacterSchematicsRow(tradeskill_schematic2_id: Int)
}

/// Stores the recipes `$2` (TradeskillSchematic2 ids) for the character `$1`, in the same
/// transaction as the change that taught them, after its statement matched: the spend of an item
/// (spend_character_item.sql or delete_character_item.sql), or the finish of a grid craft that
/// found a hidden recipe (delete_current_craft.sql). The change and the recipes are saved
/// together or not at all. A recipe the character
/// holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
/// refuses (character_schematic_id_is_positive) raises, which rolls the whole transaction back,
/// the spend with it. The rows it returns are the recipes it stored.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch; the statement before it has already checked the epoch.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn learn_character_schematics(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(LearnCharacterSchematicsRow), pog.QueryError) {
  let decoder = {
    use tradeskill_schematic2_id <- decode.field(0, decode.int)
    decode.success(LearnCharacterSchematicsRow(tradeskill_schematic2_id:))
  }

  "-- Stores the recipes `$2` (TradeskillSchematic2 ids) for the character `$1`, in the same
-- transaction as the change that taught them, after its statement matched: the spend of an item
-- (spend_character_item.sql or delete_character_item.sql), or the finish of a grid craft that
-- found a hidden recipe (delete_current_craft.sql). The change and the recipes are saved
-- together or not at all. A recipe the character
-- holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
-- refuses (character_schematic_id_is_positive) raises, which rolls the whole transaction back,
-- the spend with it. The rows it returns are the recipes it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the statement before it has already checked the epoch.
insert into character_schematic (character_id, tradeskill_schematic2_id)
select $1, recipe
from unnest($2::int[]) as recipe
on conflict do nothing
returning tradeskill_schematic2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `leave_chat_channel` query
/// defined in `./src/genesis_prime/platform/store/sql/leave_chat_channel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LeaveChatChannelRow {
  LeaveChatChannelRow(result: Int, was_owner: Bool)
}

/// The character `$2` leaves the channel `$1`: its member row is deleted. The table's trigger then
/// passes ownership on if the character owned the channel and deletes the channel if it has no
/// member left. The result is 0 when the row was deleted, 14 when the channel exists and the
/// character is not in it, and 1 when the channel does not exist; they are the numbers of the
/// client's results. `was_owner` is true when the deleted row was the channel's owner, so the
/// trigger has passed the ownership on if a member remains.
///
/// The statement runs after lock_chat_channel.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn leave_chat_channel(
  db: pog.Connection,
  channel_id: Int,
  character_id: Int,
) -> Result(pog.Returned(LeaveChatChannelRow), pog.QueryError) {
  let decoder = {
    use result <- decode.field(0, decode.int)
    use was_owner <- decode.field(1, decode.bool)
    decode.success(LeaveChatChannelRow(result:, was_owner:))
  }

  "-- The character `$2` leaves the channel `$1`: its member row is deleted. The table's trigger then
-- passes ownership on if the character owned the channel and deletes the channel if it has no
-- member left. The result is 0 when the row was deleted, 14 when the channel exists and the
-- character is not in it, and 1 when the channel does not exist; they are the numbers of the
-- client's results. `was_owner` is true when the deleted row was the channel's owner, so the
-- trigger has passed the ownership on if a member remains.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with left_it as (
  delete from character_chat_member
  where channel_id = $1 and character_id = $2
  returning is_owner
)
select (
  case
    when exists (select 1 from left_it) then 0
    when exists (select 1 from character_chat_channel where channel_id = $1) then 14
    else 1
  end
)::int as result,
  coalesce((select bool_or(is_owner) from left_it), false) as was_owner;
"
  |> pog.query
  |> pog.parameter(pog.int(channel_id))
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_account_purchases` query
/// defined in `./src/genesis_prime/platform/store/sql/list_account_purchases.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListAccountPurchasesRow {
  ListAccountPurchasesRow(
    purchase_id: Int,
    offer_name: String,
    account_currency_type_id: Int,
    price: Int,
    purchased_at_filetime: Int,
  )
}

/// The newest 100 purchases of the account `$1` in the item store, the newest first, each with
/// the FILETIME it was made: 100 ns units from 1601, 116444736000000000 of them before 1970.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_account_purchases(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(ListAccountPurchasesRow), pog.QueryError) {
  let decoder = {
    use purchase_id <- decode.field(0, decode.int)
    use offer_name <- decode.field(1, decode.string)
    use account_currency_type_id <- decode.field(2, decode.int)
    use price <- decode.field(3, decode.int)
    use purchased_at_filetime <- decode.field(4, decode.int)
    decode.success(ListAccountPurchasesRow(
      purchase_id:,
      offer_name:,
      account_currency_type_id:,
      price:,
      purchased_at_filetime:,
    ))
  }

  "-- The newest 100 purchases of the account `$1` in the item store, the newest first, each with
-- the FILETIME it was made: 100 ns units from 1601, 116444736000000000 of them before 1970.
select
  purchase_id,
  offer_name,
  account_currency_type_id::int as account_currency_type_id,
  price,
  (extract(epoch from purchased_at) * 10000000)::bigint + 116444736000000000 as purchased_at_filetime
from account_purchase
where account_id = $1
order by purchase_id desc
limit 100;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_characters` query
/// defined in `./src/genesis_prime/platform/store/sql/list_characters.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListCharactersRow {
  ListCharactersRow(
    character_id: Int,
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
    shown_title_id: Int,
    input_key_set: Int,
    worn_item2_ids: List(Int),
    worn_costume_index: Int,
    worn_shown_slots: Int,
    worn_costume_item2_ids: List(Int),
    worn_costume_dyes: List(Int),
  )
}

/// The account's characters as the character list needs them, in the order they
/// were created, each with the Item2 ids of the items it holds at location 0
/// (worn), in bag order, and the costume it wears (`worn_costume_index`, -1 for a character that
/// wears none or whose worn index holds no saved costume).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_characters(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(ListCharactersRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use gender <- decode.field(2, decode.int)
    use race_id <- decode.field(3, decode.int)
    use class_id <- decode.field(4, decode.int)
    use faction_id <- decode.field(5, decode.int)
    use level <- decode.field(6, decode.int)
    use path <- decode.field(7, decode.int)
    use world_id <- decode.field(8, decode.int)
    use world_zone_id <- decode.field(9, decode.int)
    use position_x <- decode.field(10, decode.float)
    use position_y <- decode.field(11, decode.float)
    use position_z <- decode.field(12, decode.float)
    use rotation_yaw <- decode.field(13, decode.float)
    use rotation_pitch <- decode.field(14, decode.float)
    use rotation_roll <- decode.field(15, decode.float)
    use look_labels <- decode.field(16, decode.list(decode.int))
    use look_values <- decode.field(17, decode.list(decode.int))
    use bones <- decode.field(18, decode.list(decode.int))
    use needs_rename <- decode.field(19, decode.bool)
    use shown_title_id <- decode.field(20, decode.int)
    use input_key_set <- decode.field(21, decode.int)
    use worn_item2_ids <- decode.field(22, decode.list(decode.int))
    use worn_costume_index <- decode.field(23, decode.int)
    use worn_shown_slots <- decode.field(24, decode.int)
    use worn_costume_item2_ids <- decode.field(25, decode.list(decode.int))
    use worn_costume_dyes <- decode.field(26, decode.list(decode.int))
    decode.success(ListCharactersRow(
      character_id:,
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
      shown_title_id:,
      input_key_set:,
      worn_item2_ids:,
      worn_costume_index:,
      worn_shown_slots:,
      worn_costume_item2_ids:,
      worn_costume_dyes:,
    ))
  }

  "-- The account's characters as the character list needs them, in the order they
-- were created, each with the Item2 ids of the items it holds at location 0
-- (worn), in bag order, and the costume it wears (`worn_costume_index`, -1 for a character that
-- wears none or whose worn index holds no saved costume).
select
  character.character_id,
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
  shown_title_id,
  input_key_set,
  array(
    select item2_id
    from character_item
    where character_item.character_id = character.character_id
      and location = 0
    order by bag_index
  ) as worn_item2_ids,
  coalesce(worn.costume_index::int, -1) as worn_costume_index,
  coalesce(worn.shown_slots, 0) as worn_shown_slots,
  coalesce(worn.item2_ids, '{}') as worn_costume_item2_ids,
  coalesce(worn.dyes, '{}') as worn_costume_dyes
from character
left join character_costume as worn
  on worn.character_id = character.character_id
  and worn.costume_index = character.costume_index
where account_id = $1
order by character.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_chat_members` query
/// defined in `./src/genesis_prime/platform/store/sql/list_chat_members.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListChatMembersRow {
  ListChatMembersRow(
    character_id: Int,
    name: String,
    is_owner: Bool,
    is_moderator: Bool,
    is_muted: Bool,
  )
}

/// The members of the channel `$1` with their character's name and their flags, in the order they
/// joined (the character's id on a tie), as the member `$2` asks for them: the first `$3`, and
/// the asker's own row when it joined after those. A channel that does not exist, or that the
/// asker is not in, has no rows.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_chat_members(
  db: pog.Connection,
  channel_id: Int,
  asker_character_id: Int,
  arg_3: Int,
) -> Result(pog.Returned(ListChatMembersRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use is_owner <- decode.field(2, decode.bool)
    use is_moderator <- decode.field(3, decode.bool)
    use is_muted <- decode.field(4, decode.bool)
    decode.success(ListChatMembersRow(
      character_id:,
      name:,
      is_owner:,
      is_moderator:,
      is_muted:,
    ))
  }

  "-- The members of the channel `$1` with their character's name and their flags, in the order they
-- joined (the character's id on a tie), as the member `$2` asks for them: the first `$3`, and
-- the asker's own row when it joined after those. A channel that does not exist, or that the
-- asker is not in, has no rows.
with first_joined as (
  select character_id
  from character_chat_member
  where channel_id = $1
  order by joined_at, character_id
  limit $3
)
select
  member.character_id,
  character.name,
  member.is_owner,
  member.is_moderator,
  member.is_muted
from character_chat_member as member
join character on character.character_id = member.character_id
where member.channel_id = $1
  and exists (
    select 1 from character_chat_member as asker
    where asker.channel_id = $1 and asker.character_id = $2
  )
  and (member.character_id = $2 or member.character_id in (select character_id from first_joined))
order by member.joined_at, member.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(channel_id))
  |> pog.parameter(pog.int(asker_character_id))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_due_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/list_due_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListDueMailRow {
  ListDueMailRow(
    mail_id: Int,
    sender_id: Int,
    subject: String,
    body: String,
    read: Bool,
    gift_credits: Int,
    cod_credits: Int,
    returnable: Bool,
    kind: Int,
    expires_in_ms: Int,
  )
}

/// The mail of the character `$1` that is due and has not run out, those in the list `$2` left
/// out: every such mail row for it, whoever sent it, in ascending id, with the sender's id (0 when
/// the sender was deleted), the subject, the body, whether it was opened (`read_at` is set), the
/// credits it holds, the credits it asks for its goods (0 with no sender to ask them), whether it
/// can be returned, its kind (0 written, 1 a payment, 2 to 7 a letter of the commodity exchange),
/// and the milliseconds until it runs out (-1 for one that never does). It changes nothing and
/// takes no lock.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_due_mail(
  db: pog.Connection,
  recipient_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(ListDueMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    use sender_id <- decode.field(1, decode.int)
    use subject <- decode.field(2, decode.string)
    use body <- decode.field(3, decode.string)
    use read <- decode.field(4, decode.bool)
    use gift_credits <- decode.field(5, decode.int)
    use cod_credits <- decode.field(6, decode.int)
    use returnable <- decode.field(7, decode.bool)
    use kind <- decode.field(8, decode.int)
    use expires_in_ms <- decode.field(9, decode.int)
    decode.success(ListDueMailRow(
      mail_id:,
      sender_id:,
      subject:,
      body:,
      read:,
      gift_credits:,
      cod_credits:,
      returnable:,
      kind:,
      expires_in_ms:,
    ))
  }

  "-- The mail of the character `$1` that is due and has not run out, those in the list `$2` left
-- out: every such mail row for it, whoever sent it, in ascending id, with the sender's id (0 when
-- the sender was deleted), the subject, the body, whether it was opened (`read_at` is set), the
-- credits it holds, the credits it asks for its goods (0 with no sender to ask them), whether it
-- can be returned, its kind (0 written, 1 a payment, 2 to 7 a letter of the commodity exchange),
-- and the milliseconds until it runs out (-1 for one that never does). It changes nothing and
-- takes no lock.
select
  mail_id,
  coalesce(sender_id, 0)::bigint as sender_id,
  subject,
  body,
  (read_at is not null) as read,
  gift_credits,
  (case when sender_id is null then 0 else cod_credits end)::bigint as cod_credits,
  (returnable and sender_id is not null) as returnable,
  kind::int as kind,
  coalesce(ceil(extract(epoch from expires_at - now()) * 1000), -1)::bigint as expires_in_ms
from character_mail
where recipient_id = $1
  and deliver_at <= now()
  and (expires_at is null or expires_at > now())
  and not (mail_id = any($2::bigint[]))
order by mail_id;
"
  |> pog.query
  |> pog.parameter(pog.int(recipient_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_due_mail_items` query
/// defined in `./src/genesis_prime/platform/store/sql/list_due_mail_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListDueMailItemsRow {
  ListDueMailItemsRow(
    mail_id: Int,
    item_guid: Int,
    item2_id: Int,
    stack_count: Int,
    random_stats: Int,
    charges: Int,
    item_flags: Int,
    durability_lost: Int,
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// The items of the mail list_due_mail.sql lists for the character `$1` and the list `$2`, by the
/// mail's id and then by position. It changes nothing and takes no lock. A mail that came since that list has
/// items here that no listed mail holds; the caller leaves them out. The columns after the item's
/// own are its crafted_item row, all NULL for an item no one crafted, then its item_runes row,
/// NULL for an item whose runes and slots never changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_due_mail_items(
  db: pog.Connection,
  mail_recipient_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(ListDueMailItemsRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.int)
    use item2_id <- decode.field(2, decode.int)
    use stack_count <- decode.field(3, decode.int)
    use random_stats <- decode.field(4, decode.int)
    use charges <- decode.field(5, decode.int)
    use item_flags <- decode.field(6, decode.int)
    use durability_lost <- decode.field(7, decode.int)
    use core_item2_id <- decode.field(8, decode.optional(decode.int))
    use property_ids <- decode.field(
      9,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      10,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(11, decode.optional(decode.int))
    use split <- decode.field(12, decode.optional(decode.int))
    use crafter_character_id <- decode.field(13, decode.optional(decode.int))
    use rune_slot_word <- decode.field(14, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      15,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(ListDueMailItemsRow(
      mail_id:,
      item_guid:,
      item2_id:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      durability_lost:,
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- The items of the mail list_due_mail.sql lists for the character `$1` and the list `$2`, by the
-- mail's id and then by position. It changes nothing and takes no lock. A mail that came since that list has
-- items here that no listed mail holds; the caller leaves them out. The columns after the item's
-- own are its crafted_item row, all NULL for an item no one crafted, then its item_runes row,
-- NULL for an item whose runes and slots never changed.
select
  item.mail_id,
  item.item_guid,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from mail_item as item
join character_mail as mail on mail.mail_id = item.mail_id
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where mail.recipient_id = $1
  and mail.deliver_at <= now()
  and (mail.expires_at is null or mail.expires_at > now())
  and not (mail.mail_id = any($2::bigint[]))
order by item.mail_id, item.position;
"
  |> pog.query
  |> pog.parameter(pog.int(mail_recipient_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_market_buys` query
/// defined in `./src/genesis_prime/platform/store/sql/list_market_buys.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListMarketBuysRow {
  ListMarketBuysRow(
    order_id: Int,
    owner_id: Int,
    name: String,
    count_left: Int,
    price_per_unit: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
    expires_in_ms: Int,
    orders: Int,
  )
}

/// The first `$2` of the buy orders of the commodity `$1`, the dearest first and among equal prices the oldest first,
/// of those whose time is not over, each with its owner's name, the moments it was listed and runs
/// out in Unix milliseconds, the milliseconds left, and `orders`, how many such orders there are
/// in all. It changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_market_buys(
  db: pog.Connection,
  market_item2_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(ListMarketBuysRow), pog.QueryError) {
  let decoder = {
    use order_id <- decode.field(0, decode.int)
    use owner_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use count_left <- decode.field(3, decode.int)
    use price_per_unit <- decode.field(4, decode.int)
    use listed_at_unix_ms <- decode.field(5, decode.int)
    use expires_at_unix_ms <- decode.field(6, decode.int)
    use expires_in_ms <- decode.field(7, decode.int)
    use orders <- decode.field(8, decode.int)
    decode.success(ListMarketBuysRow(
      order_id:,
      owner_id:,
      name:,
      count_left:,
      price_per_unit:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
      expires_in_ms:,
      orders:,
    ))
  }

  "-- The first `$2` of the buy orders of the commodity `$1`, the dearest first and among equal prices the oldest first,
-- of those whose time is not over, each with its owner's name, the moments it was listed and runs
-- out in Unix milliseconds, the milliseconds left, and `orders`, how many such orders there are
-- in all. It changes nothing.
select
  market.order_id,
  market.owner_id,
  character.name,
  market.count_left,
  market.price_per_unit,
  floor(extract(epoch from market.listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from market.expires_at) * 1000)::bigint as expires_at_unix_ms,
  ceil(extract(epoch from market.expires_at - now()) * 1000)::bigint as expires_in_ms,
  (count(*) over ())::int as orders
from market_order as market
join character on character.character_id = market.owner_id
where market.item2_id = $1 and market.is_buy and market.expires_at > now()
order by market.price_per_unit desc, market.order_id
limit $2;
"
  |> pog.query
  |> pog.parameter(pog.int(market_item2_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_market_sells` query
/// defined in `./src/genesis_prime/platform/store/sql/list_market_sells.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListMarketSellsRow {
  ListMarketSellsRow(
    order_id: Int,
    owner_id: Int,
    name: String,
    count_left: Int,
    price_per_unit: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
    expires_in_ms: Int,
    orders: Int,
  )
}

/// The first `$2` of the sell orders of the commodity `$1`, the cheapest first and among equal prices the oldest first,
/// of those whose time is not over, each with its owner's name, the moments it was listed and runs
/// out in Unix milliseconds, the milliseconds left, and `orders`, how many such orders there are
/// in all. It changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_market_sells(
  db: pog.Connection,
  market_item2_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(ListMarketSellsRow), pog.QueryError) {
  let decoder = {
    use order_id <- decode.field(0, decode.int)
    use owner_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use count_left <- decode.field(3, decode.int)
    use price_per_unit <- decode.field(4, decode.int)
    use listed_at_unix_ms <- decode.field(5, decode.int)
    use expires_at_unix_ms <- decode.field(6, decode.int)
    use expires_in_ms <- decode.field(7, decode.int)
    use orders <- decode.field(8, decode.int)
    decode.success(ListMarketSellsRow(
      order_id:,
      owner_id:,
      name:,
      count_left:,
      price_per_unit:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
      expires_in_ms:,
      orders:,
    ))
  }

  "-- The first `$2` of the sell orders of the commodity `$1`, the cheapest first and among equal prices the oldest first,
-- of those whose time is not over, each with its owner's name, the moments it was listed and runs
-- out in Unix milliseconds, the milliseconds left, and `orders`, how many such orders there are
-- in all. It changes nothing.
select
  market.order_id,
  market.owner_id,
  character.name,
  market.count_left,
  market.price_per_unit,
  floor(extract(epoch from market.listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from market.expires_at) * 1000)::bigint as expires_at_unix_ms,
  ceil(extract(epoch from market.expires_at - now()) * 1000)::bigint as expires_in_ms,
  (count(*) over ())::int as orders
from market_order as market
join character on character.character_id = market.owner_id
where market.item2_id = $1 and not market.is_buy and market.expires_at > now()
order by market.price_per_unit, market.order_id
limit $2;
"
  |> pog.query
  |> pog.parameter(pog.int(market_item2_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_migrations` query
/// defined in `./src/genesis_prime/platform/store/sql/list_migrations.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListMigrationsRow {
  ListMigrationsRow(name: String, sha256: String)
}

/// The migration files the database has run, with the SHA-256 each file had
/// (lower-case hex) when it ran, which the server compares with the files in
/// priv/migrations at start (genesis_prime/platform/migration). Fails with an undefined
/// table on a database that has no schema_migration, which the store answers as
/// a database with no record.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_migrations(
  db: pog.Connection,
) -> Result(pog.Returned(ListMigrationsRow), pog.QueryError) {
  let decoder = {
    use name <- decode.field(0, decode.string)
    use sha256 <- decode.field(1, decode.string)
    decode.success(ListMigrationsRow(name:, sha256:))
  }

  "-- The migration files the database has run, with the SHA-256 each file had
-- (lower-case hex) when it ran, which the server compares with the files in
-- priv/migrations at start (genesis_prime/platform/migration). Fails with an undefined
-- table on a database that has no schema_migration, which the store answers as
-- a database with no record.
select name, sha256
from schema_migration
order by name;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_open_homes` query
/// defined in `./src/genesis_prime/platform/store/sql/list_open_homes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListOpenHomesRow {
  ListOpenHomesRow(character_id: Int, name: String)
}

/// Up to `$2` public homes that are not the character `$1`'s own, in a random order, each by its
/// owner's id and name. With `$2` such homes or fewer, all of them. With more, the next public
/// home at or after each of `$3` random residence ids, each home once, so the time does not grow
/// with the number of homes. Every read of `residence` is of the public homes alone (the index
/// residence_open), and each name is read by the character's key: a plain join reads every
/// character when the plan is reused.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_open_homes(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
) -> Result(pog.Returned(ListOpenHomesRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    decode.success(ListOpenHomesRow(character_id:, name:))
  }

  "-- Up to `$2` public homes that are not the character `$1`'s own, in a random order, each by its
-- owner's id and name. With `$2` such homes or fewer, all of them. With more, the next public
-- home at or after each of `$3` random residence ids, each home once, so the time does not grow
-- with the number of homes. Every read of `residence` is of the public homes alone (the index
-- residence_open), and each name is read by the character's key: a plain join reads every
-- character when the plan is reused.
with few as (
  select character_id from residence
  where privacy = 0 and character_id <> $1
  order by residence_id
  limit $2::int + 1
),
sampled as (select count(*) > $2::int as needed from few),
bounds as (
  select
    (select residence_id from residence where privacy = 0 order by residence_id limit 1) as low,
    (select residence_id from residence where privacy = 0 order by residence_id desc limit 1) as high
),
points as materialized (
  select low + floor(random() * (high - low + 1))::bigint as at
  from bounds, generate_series(1, case when (select needed from sampled) then $3::int else 0 end)
),
picked as (
  select distinct home.character_id
  from points
  cross join lateral (
    select residence.character_id from residence
    where residence.privacy = 0
      and residence.residence_id >= points.at
      and residence.character_id <> $1
    order by residence.residence_id
    limit 1
  ) as home
),
listed as (
  select character_id from picked
  union
  select character_id from few where not (select needed from sampled)
)
select chosen.character_id, named.name
from (select character_id from listed order by random() limit $2::int) as chosen
cross join lateral (
  select character.name from character
  where character.character_id = chosen.character_id
  limit 1
) as named;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_own_market_orders` query
/// defined in `./src/genesis_prime/platform/store/sql/list_own_market_orders.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListOwnMarketOrdersRow {
  ListOwnMarketOrdersRow(
    order_id: Int,
    item2_id: Int,
    is_buy: Bool,
    count_left: Int,
    price_per_unit: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
    expires_in_ms: Int,
  )
}

/// Every waiting order of the character `$1`, in ascending id (the oldest first), those whose
/// time is over among them, each with the moments it was listed and runs out in Unix
/// milliseconds and the milliseconds left, 0 or less for one that ran out. It changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_own_market_orders(
  db: pog.Connection,
  owner_id: Int,
) -> Result(pog.Returned(ListOwnMarketOrdersRow), pog.QueryError) {
  let decoder = {
    use order_id <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    use is_buy <- decode.field(2, decode.bool)
    use count_left <- decode.field(3, decode.int)
    use price_per_unit <- decode.field(4, decode.int)
    use listed_at_unix_ms <- decode.field(5, decode.int)
    use expires_at_unix_ms <- decode.field(6, decode.int)
    use expires_in_ms <- decode.field(7, decode.int)
    decode.success(ListOwnMarketOrdersRow(
      order_id:,
      item2_id:,
      is_buy:,
      count_left:,
      price_per_unit:,
      listed_at_unix_ms:,
      expires_at_unix_ms:,
      expires_in_ms:,
    ))
  }

  "-- Every waiting order of the character `$1`, in ascending id (the oldest first), those whose
-- time is over among them, each with the moments it was listed and runs out in Unix
-- milliseconds and the milliseconds left, 0 or less for one that ran out. It changes nothing.
select
  order_id,
  item2_id,
  is_buy,
  count_left,
  price_per_unit,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms,
  ceil(extract(epoch from expires_at - now()) * 1000)::bigint as expires_in_ms
from market_order
where owner_id = $1
order by order_id;
"
  |> pog.query
  |> pog.parameter(pog.int(owner_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `list_run_out_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/list_run_out_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ListRunOutMailRow {
  ListRunOutMailRow(mail_id: Int)
}

/// The ids of the mail to or from the character `$1` that has run out (`expires_at` has come),
/// ascending. It changes nothing and takes no lock: lock_mail_parties.sql and lock_either_mail.sql
/// follow it in one transaction, whose `now()` is the same.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn list_run_out_mail(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(ListRunOutMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(ListRunOutMailRow(mail_id:))
  }

  "-- The ids of the mail to or from the character `$1` that has run out (`expires_at` has come),
-- ascending. It changes nothing and takes no lock: lock_mail_parties.sql and lock_either_mail.sql
-- follow it in one transaction, whose `now()` is the same.
select mail_id
from character_mail
where (recipient_id = $1 or sender_id = $1)
  and expires_at <= now()
order by mail_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_costume_items` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_costume_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountCostumeItemsRow {
  LoadAccountCostumeItemsRow(item2_id: Int)
}

/// The Item2 ids of the looks the account `$1` has unlocked, in ascending id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_costume_items(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountCostumeItemsRow), pog.QueryError) {
  let decoder = {
    use item2_id <- decode.field(0, decode.int)
    decode.success(LoadAccountCostumeItemsRow(item2_id:))
  }

  "-- The Item2 ids of the looks the account `$1` has unlocked, in ascending id.
select item2_id
from account_costume_item
where account_id = $1
order by item2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_currencies` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_currencies.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountCurrenciesRow {
  LoadAccountCurrenciesRow(account_currency_type_id: Int, amount: Int)
}

/// The account currencies an account holds, one row each, by AccountCurrencyType id. A currency
/// with no row is 0. The totals belong to the account, so every character of it reads the same.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_currencies(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountCurrenciesRow), pog.QueryError) {
  let decoder = {
    use account_currency_type_id <- decode.field(0, decode.int)
    use amount <- decode.field(1, decode.int)
    decode.success(LoadAccountCurrenciesRow(account_currency_type_id:, amount:))
  }

  "-- The account currencies an account holds, one row each, by AccountCurrencyType id. A currency
-- with no row is 0. The totals belong to the account, so every character of it reads the same.
select
  account_currency_type_id::int as account_currency_type_id,
  amount
from account_currency
where account_id = $1
order by account_currency_type_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_daily_login` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_daily_login.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountDailyLoginRow {
  LoadAccountDailyLoginRow(
    login_days: Int,
    streak: Int,
    last_login_day: Int,
    claimed_through: Int,
  )
}

/// The daily login an account holds: the login days counted, the streak, the UTC day number of the
/// last day counted and the last login day claimed. An account with no row has none.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_daily_login(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LoadAccountDailyLoginRow), pog.QueryError) {
  let decoder = {
    use login_days <- decode.field(0, decode.int)
    use streak <- decode.field(1, decode.int)
    use last_login_day <- decode.field(2, decode.int)
    use claimed_through <- decode.field(3, decode.int)
    decode.success(LoadAccountDailyLoginRow(
      login_days:,
      streak:,
      last_login_day:,
      claimed_through:,
    ))
  }

  "-- The daily login an account holds: the login days counted, the streak, the UTC day number of the
-- last day counted and the last login day claimed. An account with no row has none.
select
  login_days,
  streak,
  last_login_day,
  claimed_through
from account_daily_login
where account_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_entitlements` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_entitlements.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountEntitlementsRow {
  LoadAccountEntitlementsRow(entitlement_id: Int, entitlement_count: Int)
}

/// The entitlements the account `$1` has a stored count of, one row each, in id order. They
/// belong to the account, so every character of it reads the same.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_entitlements(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountEntitlementsRow), pog.QueryError) {
  let decoder = {
    use entitlement_id <- decode.field(0, decode.int)
    use entitlement_count <- decode.field(1, decode.int)
    decode.success(LoadAccountEntitlementsRow(
      entitlement_id:,
      entitlement_count:,
    ))
  }

  "-- The entitlements the account `$1` has a stored count of, one row each, in id order. They
-- belong to the account, so every character of it reads the same.
select
  entitlement_id,
  entitlement_count
from account_entitlement
where account_id = $1
order by entitlement_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_friend_invites` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_friend_invites.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountFriendInvitesRow {
  LoadAccountFriendInvitesRow(
    invite_id: Int,
    inviter_account_id: Int,
    name: String,
    note: String,
    seen: Bool,
    milliseconds_left: Int,
  )
}

/// The account friend invites that wait for the account `$1` and are not past their end, invite
/// ids ascending. The inviter's name is chosen as load_account_friends.sql chooses a friend's.
/// `milliseconds_left` is the time until the invite ends.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_friend_invites(
  db: pog.Connection,
  invite_e_account_id: Int,
) -> Result(pog.Returned(LoadAccountFriendInvitesRow), pog.QueryError) {
  let decoder = {
    use invite_id <- decode.field(0, decode.int)
    use inviter_account_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use note <- decode.field(3, decode.string)
    use seen <- decode.field(4, decode.bool)
    use milliseconds_left <- decode.field(5, decode.int)
    decode.success(LoadAccountFriendInvitesRow(
      invite_id:,
      inviter_account_id:,
      name:,
      note:,
      seen:,
      milliseconds_left:,
    ))
  }

  "-- The account friend invites that wait for the account `$1` and are not past their end, invite
-- ids ascending. The inviter's name is chosen as load_account_friends.sql chooses a friend's.
-- `milliseconds_left` is the time until the invite ends.
select
  invite.invite_id,
  invite.inviter_account_id,
  coalesce(social.display_name, latest.name, 'Account Friend') as name,
  invite.note,
  invite.seen,
  (extract(epoch from invite.expires_at - now()) * 1000)::bigint as milliseconds_left
from account_friend_invite as invite
left join account_social as social
  on social.account_id = invite.inviter_account_id
left join lateral (
  select character.name
  from character
  where character.account_id = invite.inviter_account_id
  order by character.last_saved_at desc, character.character_id desc
  limit 1
) as latest on true
where invite.invitee_account_id = $1 and invite.expires_at > now()
order by invite.invite_id;
"
  |> pog.query
  |> pog.parameter(pog.int(invite_e_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_friends` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_friends.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountFriendsRow {
  LoadAccountFriendsRow(
    friendship_id: Int,
    friend_account_id: Int,
    name: String,
    public_note: String,
    private_note: String,
    last_played_unix_ms: Option(Int),
  )
}

/// The account friends of the account `$1`, one row each, friendship ids ascending. The name is
/// the friend's display name, else the name of their character saved last, else 'Account Friend'
/// for an account with neither. `private_note` is the note the account `$1` wrote on the friend.
/// `last_played_unix_ms` is when a character of theirs was last saved, in Unix milliseconds, and
/// null for an account with no character.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_friends(
  db: pog.Connection,
  friendship_account_id: Int,
) -> Result(pog.Returned(LoadAccountFriendsRow), pog.QueryError) {
  let decoder = {
    use friendship_id <- decode.field(0, decode.int)
    use friend_account_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use public_note <- decode.field(3, decode.string)
    use private_note <- decode.field(4, decode.string)
    use last_played_unix_ms <- decode.field(5, decode.optional(decode.int))
    decode.success(LoadAccountFriendsRow(
      friendship_id:,
      friend_account_id:,
      name:,
      public_note:,
      private_note:,
      last_played_unix_ms:,
    ))
  }

  "-- The account friends of the account `$1`, one row each, friendship ids ascending. The name is
-- the friend's display name, else the name of their character saved last, else 'Account Friend'
-- for an account with neither. `private_note` is the note the account `$1` wrote on the friend.
-- `last_played_unix_ms` is when a character of theirs was last saved, in Unix milliseconds, and
-- null for an account with no character.
select
  friendship.friendship_id,
  friendship.friend_account_id,
  coalesce(social.display_name, latest.name, 'Account Friend') as name,
  coalesce(social.public_note, '') as public_note,
  friendship.private_note,
  (extract(epoch from latest.last_saved_at) * 1000)::bigint as \"last_played_unix_ms?\"
from account_friendship as friendship
left join account_social as social
  on social.account_id = friendship.friend_account_id
left join lateral (
  select character.name, character.last_saved_at
  from character
  where character.account_id = friendship.friend_account_id
  order by character.last_saved_at desc, character.character_id desc
  limit 1
) as latest on true
where friendship.account_id = $1
order by friendship.friendship_id;
"
  |> pog.query
  |> pog.parameter(pog.int(friendship_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_generic_unlocks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_generic_unlocks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountGenericUnlocksRow {
  LoadAccountGenericUnlocksRow(generic_unlock_entry_id: Int)
}

/// The unlock entries an account holds (GenericUnlockEntry ids), in id order. An account that
/// unlocked nothing has none.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_generic_unlocks(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountGenericUnlocksRow), pog.QueryError) {
  let decoder = {
    use generic_unlock_entry_id <- decode.field(0, decode.int)
    decode.success(LoadAccountGenericUnlocksRow(generic_unlock_entry_id:))
  }

  "-- The unlock entries an account holds (GenericUnlockEntry ids), in id order. An account that
-- unlocked nothing has none.
select generic_unlock_entry_id
from account_generic_unlock
where account_id = $1
order by generic_unlock_entry_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_items` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountItemsRow {
  LoadAccountItemsRow(account_item_row_id: Int, account_item_id: Int)
}

/// The entries of the account `$1`'s inventory, one row each, in entry id order. They belong to
/// the account, so every character of it reads the same.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_items(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountItemsRow), pog.QueryError) {
  let decoder = {
    use account_item_row_id <- decode.field(0, decode.int)
    use account_item_id <- decode.field(1, decode.int)
    decode.success(LoadAccountItemsRow(account_item_row_id:, account_item_id:))
  }

  "-- The entries of the account `$1`'s inventory, one row each, in entry id order. They belong to
-- the account, so every character of it reads the same.
select
  account_item_row_id,
  account_item_id
from account_item
where account_id = $1
order by account_item_row_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_account_key_set` query
/// defined in `./src/genesis_prime/platform/store/sql/load_account_key_set.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadAccountKeySetRow {
  LoadAccountKeySetRow(action_id: Int, words: List(Int))
}

/// The key bindings the account `$1` saved, in the order of their action ids, with the twelve
/// numbers of each as the client sent them. An account that saved none has no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_account_key_set(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LoadAccountKeySetRow), pog.QueryError) {
  let decoder = {
    use action_id <- decode.field(0, decode.int)
    use words <- decode.field(1, decode.list(decode.int))
    decode.success(LoadAccountKeySetRow(action_id:, words:))
  }

  "-- The key bindings the account `$1` saved, in the order of their action ids, with the twelve
-- numbers of each as the client sent them. An account that saved none has no row.
select action_id, words
from account_key_binding
where account_id = $1
order by action_id;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterRow {
  LoadCharacterRow(
    character_id: Int,
    session_epoch: Int,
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
    costume_index: Int,
    return_world_id: Option(Int),
    return_world_zone_id: Option(Int),
    return_position_x: Option(Float),
    return_position_y: Option(Float),
    return_position_z: Option(Float),
    return_rotation_yaw: Option(Float),
    return_rotation_pitch: Option(Float),
    return_rotation_roll: Option(Float),
    copy_instance: Option(Int),
    saved_at_unix_ms: Int,
  )
}

/// The account's character with this id, as the world's entry needs it: the
/// same columns as the list, with the saved place, the place it left for a plot
/// (all eight columns NULL for a character that has left for none), the instance of the dungeon copy the saved place lies in (`copy_instance`, NULL for none, migration 0118) and the saved health and
/// experience (NULL when none was saved) and the bind point (0 when none was set, migration
/// 0061), the rested pool, the experience on each of the four paths (migration 0076), the unlocked paths (migration 0077), the time of the last path change in Unix milliseconds
/// (`path_changed_at`, NULL for a character that never changed its path, migration 0078), the title it shows (`shown_title_id`, 0 for none, migration 0085), the key set it uses (`input_key_set`, 3 or 4, migration 0095), the index of the costume it wears (`costume_index`, -1 for none, migration 0163) and the time of the last save in Unix milliseconds
/// (`saved_at_unix_ms`, the whole milliseconds of `last_saved_at`, which the create
/// and a save write from the time they are given: the entry works out the time away
/// from its own recorded clock and this time, so the database's clock enters it only
/// for a character that existed before migration 0071; the load does not move
/// `last_saved_at`), and the character taken by
/// this login: `session_epoch` is raised by one in the same statement, with
/// `save_sequence` back to 0 for the new login, and the new epoch returned, so
/// the login that read the character is the one that holds that epoch, and a
/// save made under an earlier epoch (an older login's) finds no row to change
/// (save_place.sql). The account's id is in the
/// statement, so another account's character, which a modified client could
/// name, is never taken. No row means the account has no such character.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
) -> Result(pog.Returned(LoadCharacterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use session_epoch <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use gender <- decode.field(3, decode.int)
    use race_id <- decode.field(4, decode.int)
    use class_id <- decode.field(5, decode.int)
    use faction_id <- decode.field(6, decode.int)
    use level <- decode.field(7, decode.int)
    use path <- decode.field(8, decode.int)
    use world_id <- decode.field(9, decode.int)
    use world_zone_id <- decode.field(10, decode.int)
    use position_x <- decode.field(11, decode.float)
    use position_y <- decode.field(12, decode.float)
    use position_z <- decode.field(13, decode.float)
    use rotation_yaw <- decode.field(14, decode.float)
    use rotation_pitch <- decode.field(15, decode.float)
    use rotation_roll <- decode.field(16, decode.float)
    use look_labels <- decode.field(17, decode.list(decode.int))
    use look_values <- decode.field(18, decode.list(decode.int))
    use bones <- decode.field(19, decode.list(decode.int))
    use needs_rename <- decode.field(20, decode.bool)
    use health <- decode.field(21, decode.optional(decode.int))
    use experience <- decode.field(22, decode.optional(decode.int))
    use bind_point_id <- decode.field(23, decode.int)
    use rest_experience <- decode.field(24, decode.int)
    use soldier_experience <- decode.field(25, decode.int)
    use settler_experience <- decode.field(26, decode.int)
    use scientist_experience <- decode.field(27, decode.int)
    use explorer_experience <- decode.field(28, decode.int)
    use unlocked_paths <- decode.field(29, decode.int)
    use path_changed_at <- decode.field(30, decode.optional(decode.int))
    use shown_title_id <- decode.field(31, decode.int)
    use input_key_set <- decode.field(32, decode.int)
    use active_action_set <- decode.field(33, decode.int)
    use costume_index <- decode.field(34, decode.int)
    use return_world_id <- decode.field(35, decode.optional(decode.int))
    use return_world_zone_id <- decode.field(36, decode.optional(decode.int))
    use return_position_x <- decode.field(37, decode.optional(decode.float))
    use return_position_y <- decode.field(38, decode.optional(decode.float))
    use return_position_z <- decode.field(39, decode.optional(decode.float))
    use return_rotation_yaw <- decode.field(40, decode.optional(decode.float))
    use return_rotation_pitch <- decode.field(41, decode.optional(decode.float))
    use return_rotation_roll <- decode.field(42, decode.optional(decode.float))
    use copy_instance <- decode.field(43, decode.optional(decode.int))
    use saved_at_unix_ms <- decode.field(44, decode.int)
    decode.success(LoadCharacterRow(
      character_id:,
      session_epoch:,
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
      costume_index:,
      return_world_id:,
      return_world_zone_id:,
      return_position_x:,
      return_position_y:,
      return_position_z:,
      return_rotation_yaw:,
      return_rotation_pitch:,
      return_rotation_roll:,
      copy_instance:,
      saved_at_unix_ms:,
    ))
  }

  "-- The account's character with this id, as the world's entry needs it: the
-- same columns as the list, with the saved place, the place it left for a plot
-- (all eight columns NULL for a character that has left for none), the instance of the dungeon copy the saved place lies in (`copy_instance`, NULL for none, migration 0118) and the saved health and
-- experience (NULL when none was saved) and the bind point (0 when none was set, migration
-- 0061), the rested pool, the experience on each of the four paths (migration 0076), the unlocked paths (migration 0077), the time of the last path change in Unix milliseconds
-- (`path_changed_at`, NULL for a character that never changed its path, migration 0078), the title it shows (`shown_title_id`, 0 for none, migration 0085), the key set it uses (`input_key_set`, 3 or 4, migration 0095), the index of the costume it wears (`costume_index`, -1 for none, migration 0163) and the time of the last save in Unix milliseconds
-- (`saved_at_unix_ms`, the whole milliseconds of `last_saved_at`, which the create
-- and a save write from the time they are given: the entry works out the time away
-- from its own recorded clock and this time, so the database's clock enters it only
-- for a character that existed before migration 0071; the load does not move
-- `last_saved_at`), and the character taken by
-- this login: `session_epoch` is raised by one in the same statement, with
-- `save_sequence` back to 0 for the new login, and the new epoch returned, so
-- the login that read the character is the one that holds that epoch, and a
-- save made under an earlier epoch (an older login's) finds no row to change
-- (save_place.sql). The account's id is in the
-- statement, so another account's character, which a modified client could
-- name, is never taken. No row means the account has no such character.
update character
set session_epoch = session_epoch + 1, save_sequence = 0
where character_id = $1 and account_id = $2
returning
  character_id,
  session_epoch,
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
  active_action_set,
  coalesce(costume_index::int, -1) as costume_index,
  return_world_id,
  return_world_zone_id,
  return_position_x,
  return_position_y,
  return_position_z,
  return_rotation_yaw,
  return_rotation_pitch,
  return_rotation_roll,
  copy_instance,
  floor(extract(epoch from last_saved_at) * 1000)::bigint as saved_at_unix_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_ability_tiers` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_ability_tiers.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterAbilityTiersRow {
  LoadCharacterAbilityTiersRow(action_set: Int, spell4_base_id: Int, tier: Int)
}

/// The tiers a character holds above tier 1, in set then Spell4Base order, as the load
/// hands them to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_ability_tiers(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterAbilityTiersRow), pog.QueryError) {
  let decoder = {
    use action_set <- decode.field(0, decode.int)
    use spell4_base_id <- decode.field(1, decode.int)
    use tier <- decode.field(2, decode.int)
    decode.success(LoadCharacterAbilityTiersRow(
      action_set:,
      spell4_base_id:,
      tier:,
    ))
  }

  "-- The tiers a character holds above tier 1, in set then Spell4Base order, as the load
-- hands them to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
select
  action_set::int as action_set,
  spell4_base_id,
  tier::int as tier
from character_ability_tier
where character_id = $1
order by action_set, spell4_base_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_achievements` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_achievements.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterAchievementsRow {
  LoadCharacterAchievementsRow(
    achievement_id: Int,
    word_a: Int,
    word_b: Int,
    completed_filetime: Int,
  )
}

/// The achievement entries a character holds, in achievement id order, as the load hands them to
/// world entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_achievements(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterAchievementsRow), pog.QueryError) {
  let decoder = {
    use achievement_id <- decode.field(0, decode.int)
    use word_a <- decode.field(1, decode.int)
    use word_b <- decode.field(2, decode.int)
    use completed_filetime <- decode.field(3, decode.int)
    decode.success(LoadCharacterAchievementsRow(
      achievement_id:,
      word_a:,
      word_b:,
      completed_filetime:,
    ))
  }

  "-- The achievement entries a character holds, in achievement id order, as the load hands them to
-- world entry.
select achievement_id, word_a, word_b, completed_filetime
from character_achievement
where character_id = $1
order by achievement_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_action_amps` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_action_amps.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterActionAmpsRow {
  LoadCharacterActionAmpsRow(action_set: Int, eldan_augmentation_id: Int)
}

/// The AMPs a character holds, in set then EldanAugmentation order, as the load hands them
/// to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_action_amps(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterActionAmpsRow), pog.QueryError) {
  let decoder = {
    use action_set <- decode.field(0, decode.int)
    use eldan_augmentation_id <- decode.field(1, decode.int)
    decode.success(LoadCharacterActionAmpsRow(
      action_set:,
      eldan_augmentation_id:,
    ))
  }

  "-- The AMPs a character holds, in set then EldanAugmentation order, as the load hands them
-- to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
select
  action_set::int as action_set,
  eldan_augmentation_id
from character_action_amp
where character_id = $1
order by action_set, eldan_augmentation_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_action_set_unlocks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_action_set_unlocks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterActionSetUnlocksRow {
  LoadCharacterActionSetUnlocksRow(action_set: Int)
}

/// The action sets a character has opened with unlock items, in number order, as the load hands
/// them to world entry (genesis_prime/character/ability/limited_action_set).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_action_set_unlocks(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterActionSetUnlocksRow), pog.QueryError) {
  let decoder = {
    use action_set <- decode.field(0, decode.int)
    decode.success(LoadCharacterActionSetUnlocksRow(action_set:))
  }

  "-- The action sets a character has opened with unlock items, in number order, as the load hands
-- them to world entry (genesis_prime/character/ability/limited_action_set).
select action_set::int as action_set
from character_action_set_unlock
where character_id = $1
order by action_set;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_action_slots` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_action_slots.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterActionSlotsRow {
  LoadCharacterActionSlotsRow(
    action_set: Int,
    slot: Int,
    spell4_base_id: Option(Int),
  )
}

/// The slots of the action sets a character has saved, in set then slot order, as the
/// load hands them to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
/// An empty slot has a NULL ability.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_action_slots(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterActionSlotsRow), pog.QueryError) {
  let decoder = {
    use action_set <- decode.field(0, decode.int)
    use slot <- decode.field(1, decode.int)
    use spell4_base_id <- decode.field(2, decode.optional(decode.int))
    decode.success(LoadCharacterActionSlotsRow(
      action_set:,
      slot:,
      spell4_base_id:,
    ))
  }

  "-- The slots of the action sets a character has saved, in set then slot order, as the
-- load hands them to the ability builder's entry (genesis_prime/character/ability/limited_action_set).
-- An empty slot has a NULL ability.
select
  action_set::int as action_set,
  slot::int as slot,
  spell4_base_id
from character_action_slot
where character_id = $1
order by action_set, slot;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_collected_spells` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_collected_spells.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterCollectedSpellsRow {
  LoadCharacterCollectedSpellsRow(
    spell4_id: Int,
    position: Int,
    ends_at_unix_ms: Option(Int),
  )
}

/// The spells a character has collected, in position order, as the load hands them to world entry
/// (genesis_prime/shared/spell/ability_book).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_collected_spells(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterCollectedSpellsRow), pog.QueryError) {
  let decoder = {
    use spell4_id <- decode.field(0, decode.int)
    use position <- decode.field(1, decode.int)
    use ends_at_unix_ms <- decode.field(2, decode.optional(decode.int))
    decode.success(LoadCharacterCollectedSpellsRow(
      spell4_id:,
      position:,
      ends_at_unix_ms:,
    ))
  }

  "-- The spells a character has collected, in position order, as the load hands them to world entry
-- (genesis_prime/shared/spell/ability_book).
select spell4_id, position, ends_at_unix_ms
from character_collected_spell
where character_id = $1
order by position;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_costumes` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_costumes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterCostumesRow {
  LoadCharacterCostumesRow(
    costume_index: Int,
    shown_slots: Int,
    item2_ids: List(Int),
    dyes: List(Int),
  )
}

/// The costumes the character `$1` has saved, by index.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_costumes(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterCostumesRow), pog.QueryError) {
  let decoder = {
    use costume_index <- decode.field(0, decode.int)
    use shown_slots <- decode.field(1, decode.int)
    use item2_ids <- decode.field(2, decode.list(decode.int))
    use dyes <- decode.field(3, decode.list(decode.int))
    decode.success(LoadCharacterCostumesRow(
      costume_index:,
      shown_slots:,
      item2_ids:,
      dyes:,
    ))
  }

  "-- The costumes the character `$1` has saved, by index.
select costume_index::int as costume_index, shown_slots, item2_ids, dyes
from character_costume
where character_id = $1
order by costume_index;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_currencies` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_currencies.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterCurrenciesRow {
  LoadCharacterCurrenciesRow(currency_type_id: Int, amount: Int)
}

/// The currencies a character holds, one row each, by type. A currency with no row is 0.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_currencies(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterCurrenciesRow), pog.QueryError) {
  let decoder = {
    use currency_type_id <- decode.field(0, decode.int)
    use amount <- decode.field(1, decode.int)
    decode.success(LoadCharacterCurrenciesRow(currency_type_id:, amount:))
  }

  "-- The currencies a character holds, one row each, by type. A currency with no row is 0.
select
  currency_type_id::int as currency_type_id,
  amount
from character_currency
where character_id = $1
order by currency_type_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_decor` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_decor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterDecorRow {
  LoadCharacterDecorRow(
    decor_id: Int,
    housing_decor_info_id: Int,
    color_shift_id: Int,
    decor_type: Int,
    mannequin_word: Int,
    plot_index: Int,
    scale: Float,
    position_x: Float,
    position_y: Float,
    position_z: Float,
    rotation_x: Float,
    rotation_y: Float,
    rotation_z: Float,
    rotation_w: Float,
    parent_decor_id: Int,
  )
}

/// The decor of one character's residence as the load hands it to world entry, in the crate and
/// placed: none when the character holds no residence or no decor. A decor with no parent gives
/// 0, which is no decor's id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_decor(
  db: pog.Connection,
  r_character_id: Int,
) -> Result(pog.Returned(LoadCharacterDecorRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    use housing_decor_info_id <- decode.field(1, decode.int)
    use color_shift_id <- decode.field(2, decode.int)
    use decor_type <- decode.field(3, decode.int)
    use mannequin_word <- decode.field(4, decode.int)
    use plot_index <- decode.field(5, decode.int)
    use scale <- decode.field(6, decode.float)
    use position_x <- decode.field(7, decode.float)
    use position_y <- decode.field(8, decode.float)
    use position_z <- decode.field(9, decode.float)
    use rotation_x <- decode.field(10, decode.float)
    use rotation_y <- decode.field(11, decode.float)
    use rotation_z <- decode.field(12, decode.float)
    use rotation_w <- decode.field(13, decode.float)
    use parent_decor_id <- decode.field(14, decode.int)
    decode.success(LoadCharacterDecorRow(
      decor_id:,
      housing_decor_info_id:,
      color_shift_id:,
      decor_type:,
      mannequin_word:,
      plot_index:,
      scale:,
      position_x:,
      position_y:,
      position_z:,
      rotation_x:,
      rotation_y:,
      rotation_z:,
      rotation_w:,
      parent_decor_id:,
    ))
  }

  "-- The decor of one character's residence as the load hands it to world entry, in the crate and
-- placed: none when the character holds no residence or no decor. A decor with no parent gives
-- 0, which is no decor's id.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id, d.decor_type, d.mannequin_word,
  d.plot_index, d.scale, d.position_x, d.position_y, d.position_z, d.rotation_x, d.rotation_y,
  d.rotation_z, d.rotation_w, coalesce(d.parent_decor_id, 0) as parent_decor_id
from residence_decor d
join residence r on r.residence_id = d.residence_id
where r.character_id = $1
order by d.decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(r_character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_friendships` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_friendships.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterFriendshipsRow {
  LoadCharacterFriendshipsRow(
    friendship_id: Int,
    other_character_id: Int,
    friendship_type: Int,
    note: String,
    name: String,
    faction_id: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
  )
}

/// The entries of one character about other characters, in id order, as the load hands them to
/// world entry, each with the name, faction, class, path, level and last save of the character it
/// is about.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_friendships(
  db: pog.Connection,
  held_character_id: Int,
) -> Result(pog.Returned(LoadCharacterFriendshipsRow), pog.QueryError) {
  let decoder = {
    use friendship_id <- decode.field(0, decode.int)
    use other_character_id <- decode.field(1, decode.int)
    use friendship_type <- decode.field(2, decode.int)
    use note <- decode.field(3, decode.string)
    use name <- decode.field(4, decode.string)
    use faction_id <- decode.field(5, decode.int)
    use class_id <- decode.field(6, decode.int)
    use path <- decode.field(7, decode.int)
    use level <- decode.field(8, decode.int)
    use last_saved_ms <- decode.field(9, decode.int)
    decode.success(LoadCharacterFriendshipsRow(
      friendship_id:,
      other_character_id:,
      friendship_type:,
      note:,
      name:,
      faction_id:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
    ))
  }

  "-- The entries of one character about other characters, in id order, as the load hands them to
-- world entry, each with the name, faction, class, path, level and last save of the character it
-- is about.
select
  held.friendship_id,
  held.other_character_id,
  held.friendship_type,
  held.note,
  other.name,
  other.faction_id,
  other.class_id::int as class_id,
  other.path::int as path,
  other.level,
  (extract(epoch from other.last_saved_at) * 1000)::bigint as last_saved_ms
from character_friendship as held
join character as other on other.character_id = held.other_character_id
where held.character_id = $1
order by held.friendship_id;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_items` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterItemsRow {
  LoadCharacterItemsRow(
    item_guid: Int,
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
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// The items a character holds in its equipped slots, inventory and bank, and in its account's
/// realm bank while borrow_realm_bank_items.sql has it among them (location 10), in
/// the order world entry sends them: by location, then bag index. A row saved before the
/// charges column has no charges (null), which world entry fills. `item_flags` is the
/// item's flags byte as the client reads it and `expires_at_unix_ms` the moment it runs out
/// (NULL for an item that does not). `refund_until_unix_ms`, `refund_unit_price` and
/// `refund_currency_type_id` are the open refund of a stack bought from a vendor, all NULL for any other.
/// `durability_lost` is the points of durability the item has lost.
/// The columns after them are the item's crafted_item row, all NULL for an item no one crafted,
/// then its item_runes row, NULL for an item whose slots and runes were never changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_items(
  db: pog.Connection,
  item_character_id: Int,
) -> Result(pog.Returned(LoadCharacterItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    use location <- decode.field(2, decode.int)
    use bag_index <- decode.field(3, decode.int)
    use stack_count <- decode.field(4, decode.int)
    use random_stats <- decode.field(5, decode.int)
    use charges <- decode.field(6, decode.optional(decode.int))
    use item_flags <- decode.field(7, decode.int)
    use expires_at_unix_ms <- decode.field(8, decode.optional(decode.int))
    use refund_until_unix_ms <- decode.field(9, decode.optional(decode.int))
    use refund_unit_price <- decode.field(10, decode.optional(decode.int))
    use refund_currency_type_id <- decode.field(11, decode.optional(decode.int))
    use durability_lost <- decode.field(12, decode.int)
    use core_item2_id <- decode.field(13, decode.optional(decode.int))
    use property_ids <- decode.field(
      14,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      15,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(16, decode.optional(decode.int))
    use split <- decode.field(17, decode.optional(decode.int))
    use crafter_character_id <- decode.field(18, decode.optional(decode.int))
    use rune_slot_word <- decode.field(19, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      20,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(LoadCharacterItemsRow(
      item_guid:,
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
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- The items a character holds in its equipped slots, inventory and bank, and in its account's
-- realm bank while borrow_realm_bank_items.sql has it among them (location 10), in
-- the order world entry sends them: by location, then bag index. A row saved before the
-- charges column has no charges (null), which world entry fills. `item_flags` is the
-- item's flags byte as the client reads it and `expires_at_unix_ms` the moment it runs out
-- (NULL for an item that does not). `refund_until_unix_ms`, `refund_unit_price` and
-- `refund_currency_type_id` are the open refund of a stack bought from a vendor, all NULL for any other.
-- `durability_lost` is the points of durability the item has lost.
-- The columns after them are the item's crafted_item row, all NULL for an item no one crafted,
-- then its item_runes row, NULL for an item whose slots and runes were never changed.
select
  item.item_guid,
  item.item2_id,
  item.location::int as location,
  item.bag_index,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags::int as item_flags,
  item.expires_at_unix_ms,
  item.refund_until_unix_ms,
  item.refund_unit_price,
  item.refund_currency_type_id,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from character_item as item
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where item.character_id = $1
order by item.location, item.bag_index;
"
  |> pog.query
  |> pog.parameter(pog.int(item_character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_key_set` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_key_set.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterKeySetRow {
  LoadCharacterKeySetRow(action_id: Int, words: List(Int))
}

/// The key bindings the character `$1` saved, in the order of their action ids, with the twelve
/// numbers of each as the client sent them. The character must be the account `$2`'s: another
/// account's character has no row for it. A character that saved none has no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_key_set(
  db: pog.Connection,
  character_key_binding_character_id: Int,
  character_account_id: Int,
) -> Result(pog.Returned(LoadCharacterKeySetRow), pog.QueryError) {
  let decoder = {
    use action_id <- decode.field(0, decode.int)
    use words <- decode.field(1, decode.list(decode.int))
    decode.success(LoadCharacterKeySetRow(action_id:, words:))
  }

  "-- The key bindings the character `$1` saved, in the order of their action ids, with the twelve
-- numbers of each as the client sent them. The character must be the account `$2`'s: another
-- account's character has no row for it. A character that saved none has no row.
select character_key_binding.action_id, character_key_binding.words
from character_key_binding
join character on character.character_id = character_key_binding.character_id
where character_key_binding.character_id = $1
  and character.account_id = $2
order by character_key_binding.action_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_key_binding_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_neighbours` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_neighbours.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterNeighboursRow {
  LoadCharacterNeighboursRow(
    permission: Int,
    character_id: Int,
    name: String,
    faction_id: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
  )
}

/// The neighbours of the character `$1`, in character id order, as the load hands them to world
/// entry: each with the level the character's own home gives it, and the name, faction, class,
/// path, level and last save of the character.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_neighbours(
  db: pog.Connection,
  home_character_id: Int,
) -> Result(pog.Returned(LoadCharacterNeighboursRow), pog.QueryError) {
  let decoder = {
    use permission <- decode.field(0, decode.int)
    use character_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use faction_id <- decode.field(3, decode.int)
    use class_id <- decode.field(4, decode.int)
    use path <- decode.field(5, decode.int)
    use level <- decode.field(6, decode.int)
    use last_saved_ms <- decode.field(7, decode.int)
    decode.success(LoadCharacterNeighboursRow(
      permission:,
      character_id:,
      name:,
      faction_id:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
    ))
  }

  "-- The neighbours of the character `$1`, in character id order, as the load hands them to world
-- entry: each with the level the character's own home gives it, and the name, faction, class,
-- path, level and last save of the character.
select
  neighbour.permission::int as permission,
  other.character_id,
  other.name,
  other.faction_id,
  other.class_id::int as class_id,
  other.path::int as path,
  other.level,
  (extract(epoch from other.last_saved_at) * 1000)::bigint as last_saved_ms
from residence as home
join residence_neighbour as neighbour on neighbour.residence_id = home.residence_id
join character as other on other.character_id = neighbour.character_id
where home.character_id = $1
order by other.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(home_character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_path_missions` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_path_missions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterPathMissionsRow {
  LoadCharacterPathMissionsRow(
    path_mission_id: Int,
    completed: Bool,
    objective_word: Int,
    state_word: Int,
  )
}

/// The path mission progress a character holds, in mission id order, as the load hands it to
/// world entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_path_missions(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterPathMissionsRow), pog.QueryError) {
  let decoder = {
    use path_mission_id <- decode.field(0, decode.int)
    use completed <- decode.field(1, decode.bool)
    use objective_word <- decode.field(2, decode.int)
    use state_word <- decode.field(3, decode.int)
    decode.success(LoadCharacterPathMissionsRow(
      path_mission_id:,
      completed:,
      objective_word:,
      state_word:,
    ))
  }

  "-- The path mission progress a character holds, in mission id order, as the load hands it to
-- world entry.
select path_mission_id, completed, objective_word, state_word
from character_path_mission
where character_id = $1
order by path_mission_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_path_rewards` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_path_rewards.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterPathRewardsRow {
  LoadCharacterPathRewardsRow(path_reward_id: Int)
}

/// The PathReward rows whose items a character has been given, in id order, as the load hands
/// them to world entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_path_rewards(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterPathRewardsRow), pog.QueryError) {
  let decoder = {
    use path_reward_id <- decode.field(0, decode.int)
    decode.success(LoadCharacterPathRewardsRow(path_reward_id:))
  }

  "-- The PathReward rows whose items a character has been given, in id order, as the load hands
-- them to world entry.
select path_reward_id
from character_path_reward
where character_id = $1
order by path_reward_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_reputations` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_reputations.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterReputationsRow {
  LoadCharacterReputationsRow(faction2_id: Int, value: Float)
}

/// The standings a character has with factions, one row each, by Faction2 id. A faction with no
/// row stands at the start value the server reads.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_reputations(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterReputationsRow), pog.QueryError) {
  let decoder = {
    use faction2_id <- decode.field(0, decode.int)
    use value <- decode.field(1, decode.float)
    decode.success(LoadCharacterReputationsRow(faction2_id:, value:))
  }

  "-- The standings a character has with factions, one row each, by Faction2 id. A faction with no
-- row stands at the start value the server reads.
select
  faction2_id::int as faction2_id,
  value::float8 as value
from character_reputation
where character_id = $1
order by faction2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_residence` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_residence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterResidenceRow {
  LoadCharacterResidenceRow(
    residence_id: Int,
    housing_property_info_id: Int,
    house_plug_item_id: Int,
    privacy: Int,
  )
}

/// The residence of one character as the load hands it to world entry: no row when the character
/// holds none, the one row otherwise (a character holds at most one residence). The house plot's
/// stored plug comes with it (index 0 of residence_plug, by its primary key), 0 for no row, and
/// who may enter the home.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_residence(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LoadCharacterResidenceRow), pog.QueryError) {
  let decoder = {
    use residence_id <- decode.field(0, decode.int)
    use housing_property_info_id <- decode.field(1, decode.int)
    use house_plug_item_id <- decode.field(2, decode.int)
    use privacy <- decode.field(3, decode.int)
    decode.success(LoadCharacterResidenceRow(
      residence_id:,
      housing_property_info_id:,
      house_plug_item_id:,
      privacy:,
    ))
  }

  "-- The residence of one character as the load hands it to world entry: no row when the character
-- holds none, the one row otherwise (a character holds at most one residence). The house plot's
-- stored plug comes with it (index 0 of residence_plug, by its primary key), 0 for no row, and
-- who may enter the home.
select
  residence.residence_id,
  residence.housing_property_info_id,
  coalesce(residence_plug.housing_plug_item_id, 0)::int as house_plug_item_id,
  residence.privacy::int as privacy
from residence
left join residence_plug
  on residence_plug.residence_id = residence.residence_id
  and residence_plug.plot_index = 0
where residence.character_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_reward_tracks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_reward_tracks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterRewardTracksRow {
  LoadCharacterRewardTracksRow(
    reward_track_id: Int,
    points: Int,
    claimed_mask: Int,
  )
}

/// The reward tracks of the Contracts window a character holds, one row each, by RewardTrack id.
/// A track with no row has no points and nothing claimed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_reward_tracks(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterRewardTracksRow), pog.QueryError) {
  let decoder = {
    use reward_track_id <- decode.field(0, decode.int)
    use points <- decode.field(1, decode.int)
    use claimed_mask <- decode.field(2, decode.int)
    decode.success(LoadCharacterRewardTracksRow(
      reward_track_id:,
      points:,
      claimed_mask:,
    ))
  }

  "-- The reward tracks of the Contracts window a character holds, one row each, by RewardTrack id.
-- A track with no row has no points and nothing claimed.
select
  reward_track_id::int as reward_track_id,
  points,
  claimed_mask
from character_reward_track
where character_id = $1
order by reward_track_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_schematics` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_schematics.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterSchematicsRow {
  LoadCharacterSchematicsRow(tradeskill_schematic2_id: Int)
}

/// The recipes a character has learned, in id order, as the load hands them to world entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_schematics(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterSchematicsRow), pog.QueryError) {
  let decoder = {
    use tradeskill_schematic2_id <- decode.field(0, decode.int)
    decode.success(LoadCharacterSchematicsRow(tradeskill_schematic2_id:))
  }

  "-- The recipes a character has learned, in id order, as the load hands them to world entry.
select tradeskill_schematic2_id
from character_schematic
where character_id = $1
order by tradeskill_schematic2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_supply_satchel` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_supply_satchel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterSupplySatchelRow {
  LoadCharacterSupplySatchelRow(material_id: Int, count: Int)
}

/// The counts a character's supply satchel holds, in material id order, as the load hands them
/// to world entry: the material and its count.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_supply_satchel(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterSupplySatchelRow), pog.QueryError) {
  let decoder = {
    use material_id <- decode.field(0, decode.int)
    use count <- decode.field(1, decode.int)
    decode.success(LoadCharacterSupplySatchelRow(material_id:, count:))
  }

  "-- The counts a character's supply satchel holds, in material id order, as the load hands them
-- to world entry: the material and its count.
select material_id, count
from character_supply_satchel
where character_id = $1
order by material_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_talents` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_talents.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterTalentsRow {
  LoadCharacterTalentsRow(tradeskill_id: Int, tier_index: Int, bonus_id: Int)
}

/// The talents a character has picked, by tradeskill and tier, as the load hands them to world
/// entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_talents(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterTalentsRow), pog.QueryError) {
  let decoder = {
    use tradeskill_id <- decode.field(0, decode.int)
    use tier_index <- decode.field(1, decode.int)
    use bonus_id <- decode.field(2, decode.int)
    decode.success(LoadCharacterTalentsRow(
      tradeskill_id:,
      tier_index:,
      bonus_id:,
    ))
  }

  "-- The talents a character has picked, by tradeskill and tier, as the load hands them to world
-- entry.
select tradeskill_id, tier_index, bonus_id
from character_tradeskill_talent
where character_id = $1
order by tradeskill_id, tier_index;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_taxi_nodes` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_taxi_nodes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterTaxiNodesRow {
  LoadCharacterTaxiNodesRow(taxi_node_id: Int)
}

/// The flight path nodes a character has unlocked, in id order, as the load hands them to world
/// entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_taxi_nodes(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterTaxiNodesRow), pog.QueryError) {
  let decoder = {
    use taxi_node_id <- decode.field(0, decode.int)
    decode.success(LoadCharacterTaxiNodesRow(taxi_node_id:))
  }

  "-- The flight path nodes a character has unlocked, in id order, as the load hands them to world
-- entry.
select taxi_node_id
from character_taxi_node
where character_id = $1
order by taxi_node_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_titles` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_titles.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterTitlesRow {
  LoadCharacterTitlesRow(
    title_id: Int,
    revoked: Bool,
    received_unix_seconds: Int,
  )
}

/// The titles a character owns, in title id order, as the load hands them to world entry: the
/// title, whether it is revoked and when it was received (unix seconds).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_titles(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterTitlesRow), pog.QueryError) {
  let decoder = {
    use title_id <- decode.field(0, decode.int)
    use revoked <- decode.field(1, decode.bool)
    use received_unix_seconds <- decode.field(2, decode.int)
    decode.success(LoadCharacterTitlesRow(
      title_id:,
      revoked:,
      received_unix_seconds:,
    ))
  }

  "-- The titles a character owns, in title id order, as the load hands them to world entry: the
-- title, whether it is revoked and when it was received (unix seconds).
select title_id, revoked, received_unix_seconds
from character_title
where character_id = $1
order by title_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_character_tradeskills` query
/// defined in `./src/genesis_prime/platform/store/sql/load_character_tradeskills.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCharacterTradeskillsRow {
  LoadCharacterTradeskillsRow(tradeskill_id: Int, experience: Int, active: Bool)
}

/// The tradeskills a character knows, in id order, as the load hands them to world entry.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_character_tradeskills(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadCharacterTradeskillsRow), pog.QueryError) {
  let decoder = {
    use tradeskill_id <- decode.field(0, decode.int)
    use experience <- decode.field(1, decode.int)
    use active <- decode.field(2, decode.bool)
    decode.success(LoadCharacterTradeskillsRow(
      tradeskill_id:,
      experience:,
      active:,
    ))
  }

  "-- The tradeskills a character knows, in id order, as the load hands them to world entry.
select tradeskill_id, experience, active
from character_tradeskill
where character_id = $1
order by tradeskill_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_chat_memberships` query
/// defined in `./src/genesis_prime/platform/store/sql/load_chat_memberships.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadChatMembershipsRow {
  LoadChatMembershipsRow(
    character_id: Int,
    channel_id: Int,
    name: String,
    is_owner: Bool,
    is_moderator: Bool,
    is_muted: Bool,
    slot: Int,
  )
}

/// The places of the characters `$1` in custom chat channels, with each channel's name as first
/// typed, the character's flags and number in it and no password. The rows are in the order of the
/// character's id, then the moment it joined, then the channel's id, so a character's places come
/// in the order it joined them.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_chat_memberships(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LoadChatMembershipsRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use channel_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use is_owner <- decode.field(3, decode.bool)
    use is_moderator <- decode.field(4, decode.bool)
    use is_muted <- decode.field(5, decode.bool)
    use slot <- decode.field(6, decode.int)
    decode.success(LoadChatMembershipsRow(
      character_id:,
      channel_id:,
      name:,
      is_owner:,
      is_moderator:,
      is_muted:,
      slot:,
    ))
  }

  "-- The places of the characters `$1` in custom chat channels, with each channel's name as first
-- typed, the character's flags and number in it and no password. The rows are in the order of the
-- character's id, then the moment it joined, then the channel's id, so a character's places come
-- in the order it joined them.
select
  member.character_id,
  member.channel_id,
  channel.name,
  member.is_owner,
  member.is_moderator,
  member.is_muted,
  member.slot::int as slot
from character_chat_member as member
join character_chat_channel as channel on channel.channel_id = member.channel_id
where member.character_id = any($1::bigint[])
order by member.character_id, member.joined_at, member.channel_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_chat_owners` query
/// defined in `./src/genesis_prime/platform/store/sql/load_chat_owners.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadChatOwnersRow {
  LoadChatOwnersRow(
    channel_id: Int,
    character_id: Int,
    name: String,
    is_moderator: Bool,
    is_muted: Bool,
  )
}

/// The owner of each of the channels `$1`, with its character's name and its flags. A channel
/// that does not exist has no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_chat_owners(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LoadChatOwnersRow), pog.QueryError) {
  let decoder = {
    use channel_id <- decode.field(0, decode.int)
    use character_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use is_moderator <- decode.field(3, decode.bool)
    use is_muted <- decode.field(4, decode.bool)
    decode.success(LoadChatOwnersRow(
      channel_id:,
      character_id:,
      name:,
      is_moderator:,
      is_muted:,
    ))
  }

  "-- The owner of each of the channels `$1`, with its character's name and its flags. A channel
-- that does not exist has no row.
select
  member.channel_id,
  member.character_id,
  character.name,
  member.is_moderator,
  member.is_muted
from character_chat_member as member
join character on character.character_id = member.character_id
where member.channel_id = any($1::bigint[]) and member.is_owner
order by member.channel_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_current_craft` query
/// defined in `./src/genesis_prime/platform/store/sql/load_current_craft.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCurrentCraftRow {
  LoadCurrentCraftRow(
    craft_id: Int,
    tradeskill_schematic2_id: Int,
    craft_count: Int,
    additive_count: Int,
    marker_x: Float,
    marker_y: Float,
    socket_groups: Int,
  )
}

/// The grid or circuit craft the character `$1` has started and not yet finished or abandoned: one row or
/// none.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_current_craft(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LoadCurrentCraftRow), pog.QueryError) {
  let decoder = {
    use craft_id <- decode.field(0, decode.int)
    use tradeskill_schematic2_id <- decode.field(1, decode.int)
    use craft_count <- decode.field(2, decode.int)
    use additive_count <- decode.field(3, decode.int)
    use marker_x <- decode.field(4, decode.float)
    use marker_y <- decode.field(5, decode.float)
    use socket_groups <- decode.field(6, decode.int)
    decode.success(LoadCurrentCraftRow(
      craft_id:,
      tradeskill_schematic2_id:,
      craft_count:,
      additive_count:,
      marker_x:,
      marker_y:,
      socket_groups:,
    ))
  }

  "-- The grid or circuit craft the character `$1` has started and not yet finished or abandoned: one row or
-- none.
select craft_id, tradeskill_schematic2_id, craft_count, additive_count, marker_x, marker_y,
  socket_groups
from character_current_craft
where character_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_bank_items` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_bank_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildBankItemsRow {
  LoadGuildBankItemsRow(
    item_guid: Int,
    tab: Int,
    slot: Int,
    item2_id: Int,
    stack_count: Int,
    random_stats: Int,
    charges: Int,
    item_flags: Int,
    durability_lost: Int,
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// The items in the tabs `$2` of the bank of the guild `$1`, those in the slots `$3` alone when it
/// names any, by tab and then by slot. The columns after the item's own are its crafted_item row,
/// all NULL for an item no one crafted, then its item_runes row, NULL for an item no rune was put
/// into.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_bank_items(
  db: pog.Connection,
  item_guild_id: Int,
  arg_2: List(Int),
  arg_3: List(Int),
) -> Result(pog.Returned(LoadGuildBankItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    use tab <- decode.field(1, decode.int)
    use slot <- decode.field(2, decode.int)
    use item2_id <- decode.field(3, decode.int)
    use stack_count <- decode.field(4, decode.int)
    use random_stats <- decode.field(5, decode.int)
    use charges <- decode.field(6, decode.int)
    use item_flags <- decode.field(7, decode.int)
    use durability_lost <- decode.field(8, decode.int)
    use core_item2_id <- decode.field(9, decode.optional(decode.int))
    use property_ids <- decode.field(
      10,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      11,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(12, decode.optional(decode.int))
    use split <- decode.field(13, decode.optional(decode.int))
    use crafter_character_id <- decode.field(14, decode.optional(decode.int))
    use rune_slot_word <- decode.field(15, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      16,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(LoadGuildBankItemsRow(
      item_guid:,
      tab:,
      slot:,
      item2_id:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      durability_lost:,
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- The items in the tabs `$2` of the bank of the guild `$1`, those in the slots `$3` alone when it
-- names any, by tab and then by slot. The columns after the item's own are its crafted_item row,
-- all NULL for an item no one crafted, then its item_runes row, NULL for an item no rune was put
-- into.
select
  item.item_guid,
  item.tab::int as tab,
  item.slot::int as slot,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags::int as item_flags,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from \"character\".guild_bank_item as item
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where item.guild_id = $1 and item.tab = any($2::int[])
  and (cardinality($3::int[]) = 0 or item.slot = any($3::int[]))
order by item.tab, item.slot;
"
  |> pog.query
  |> pog.parameter(pog.int(item_guild_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_bank_log` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_bank_log.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildBankLogRow {
  LoadGuildBankLogRow(
    entry_id: Int,
    kind: Int,
    character_id: Int,
    item2_id: Int,
    amount: Int,
    at_ms: Int,
  )
}

/// The lines of the log `$2` of the guild `$1`, the newest first. A line whose character is
/// deleted is left out: the client opens no log that has a line whose name it cannot get.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_bank_log(
  db: pog.Connection,
  line_guild_id: Int,
  line_log: Int,
) -> Result(pog.Returned(LoadGuildBankLogRow), pog.QueryError) {
  let decoder = {
    use entry_id <- decode.field(0, decode.int)
    use kind <- decode.field(1, decode.int)
    use character_id <- decode.field(2, decode.int)
    use item2_id <- decode.field(3, decode.int)
    use amount <- decode.field(4, decode.int)
    use at_ms <- decode.field(5, decode.int)
    decode.success(LoadGuildBankLogRow(
      entry_id:,
      kind:,
      character_id:,
      item2_id:,
      amount:,
      at_ms:,
    ))
  }

  "-- The lines of the log `$2` of the guild `$1`, the newest first. A line whose character is
-- deleted is left out: the client opens no log that has a line whose name it cannot get.
select
  line.entry_id,
  line.kind,
  line.character_id,
  line.item2_id,
  line.amount,
  (extract(epoch from line.at) * 1000)::bigint as at_ms
from \"character\".guild_bank_log as line
join \"character\".\"character\" as made_by on made_by.character_id = line.character_id
where line.guild_id = $1 and line.log = $2
order by line.entry_id desc
limit 200;
"
  |> pog.query
  |> pog.parameter(pog.int(line_guild_id))
  |> pog.parameter(pog.int(line_log))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_bank_use` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_bank_use.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildBankUseRow {
  LoadGuildBankUseRow(
    today: Int,
    day: Int,
    money_taken: Int,
    repair_spent: Int,
    items_taken: List(Int),
  )
}

/// What the character `$2` took from the bank of the guild `$1` on the day of its count, and the
/// day (UTC) of this transaction, days counted from 1970-01-01. One row always: a character with
/// no count has the day -1 and nothing taken.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_bank_use(
  db: pog.Connection,
  used_guild_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(LoadGuildBankUseRow), pog.QueryError) {
  let decoder = {
    use today <- decode.field(0, decode.int)
    use day <- decode.field(1, decode.int)
    use money_taken <- decode.field(2, decode.int)
    use repair_spent <- decode.field(3, decode.int)
    use items_taken <- decode.field(4, decode.list(decode.int))
    decode.success(LoadGuildBankUseRow(
      today:,
      day:,
      money_taken:,
      repair_spent:,
      items_taken:,
    ))
  }

  "-- What the character `$2` took from the bank of the guild `$1` on the day of its count, and the
-- day (UTC) of this transaction, days counted from 1970-01-01. One row always: a character with
-- no count has the day -1 and nothing taken.
select
  (now() at time zone 'utc')::date - date '1970-01-01' as today,
  coalesce(used.day - date '1970-01-01', -1) as day,
  coalesce(used.money_taken, 0) as money_taken,
  coalesce(used.repair_spent, 0) as repair_spent,
  coalesce(used.items_taken, '{0,0,0,0,0}') as items_taken
from (select 1) as one
left join \"character\".guild_bank_use as used
  on used.guild_id = $1 and used.character_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(used_guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_held_ranks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_held_ranks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildHeldRanksRow {
  LoadGuildHeldRanksRow(rank_index: Int)
}

/// The rank places that some member of the guild `$1` holds.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_held_ranks(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LoadGuildHeldRanksRow), pog.QueryError) {
  let decoder = {
    use rank_index <- decode.field(0, decode.int)
    decode.success(LoadGuildHeldRanksRow(rank_index:))
  }

  "-- The rank places that some member of the guild `$1` holds.
select distinct rank_index
from \"character\".guild_member
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_membership` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_membership.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildMembershipRow {
  LoadGuildMembershipRow(guild_id: Int, rank_index: Int, permissions: Int)
}

/// The character `$1`'s rank in the guild `$2` and the rank's permission word; no row when it
/// is no member of it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_membership(
  db: pog.Connection,
  member_character_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(LoadGuildMembershipRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use rank_index <- decode.field(1, decode.int)
    use permissions <- decode.field(2, decode.int)
    decode.success(LoadGuildMembershipRow(guild_id:, rank_index:, permissions:))
  }

  "-- The character `$1`'s rank in the guild `$2` and the rank's permission word; no row when it
-- is no member of it.
select member.guild_id, member.rank_index, rank.permissions
from \"character\".guild_member as member
join \"character\".guild_rank as rank
  on rank.guild_id = member.guild_id and rank.rank_index = member.rank_index
where member.character_id = $1 and member.guild_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(member_character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_news` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_news.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildNewsRow {
  LoadGuildNewsRow(
    entry_id: Int,
    kind: Int,
    character_id: Int,
    value_1: Int,
    value_2: Int,
    at_ms: Int,
  )
}

/// The newest 200 lines of the news of the guild `$1`, the newest first.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_news(
  db: pog.Connection,
  guild_id: Int,
) -> Result(pog.Returned(LoadGuildNewsRow), pog.QueryError) {
  let decoder = {
    use entry_id <- decode.field(0, decode.int)
    use kind <- decode.field(1, decode.int)
    use character_id <- decode.field(2, decode.int)
    use value_1 <- decode.field(3, decode.int)
    use value_2 <- decode.field(4, decode.int)
    use at_ms <- decode.field(5, decode.int)
    decode.success(LoadGuildNewsRow(
      entry_id:,
      kind:,
      character_id:,
      value_1:,
      value_2:,
      at_ms:,
    ))
  }

  "-- The newest 200 lines of the news of the guild `$1`, the newest first.
select
  entry_id,
  kind,
  character_id,
  value_1,
  value_2,
  (extract(epoch from at) * 1000)::bigint as at_ms
from \"character\".guild_news
where guild_id = $1
order by entry_id desc
limit 200;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_perks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_perks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildPerksRow {
  LoadGuildPerksRow(guild_id: Int, perk_id: Int, active_until_ms: Int)
}

/// The perks of the guilds `$1`, but for their bank tabs', in the order of guild and perk:
/// `active_until_ms` is when an active one ends, in Unix milliseconds, and 0 for one that is
/// not active now.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_perks(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LoadGuildPerksRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use perk_id <- decode.field(1, decode.int)
    use active_until_ms <- decode.field(2, decode.int)
    decode.success(LoadGuildPerksRow(guild_id:, perk_id:, active_until_ms:))
  }

  "-- The perks of the guilds `$1`, but for their bank tabs', in the order of guild and perk:
-- `active_until_ms` is when an active one ends, in Unix milliseconds, and 0 for one that is
-- not active now.
select
  guild_id,
  perk_id,
  case
    when active_until > now() then (extract(epoch from active_until) * 1000)::bigint
    else 0
  end as active_until_ms
from \"character\".guild_perk
where guild_id = any($1::bigint[])
order by guild_id, perk_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_ranks` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_ranks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildRanksRow {
  LoadGuildRanksRow(
    guild_id: Int,
    rank_index: Int,
    name: String,
    permissions: Int,
    bank_tab_rights: Int,
    bank_money_limit: Int,
    bank_repair_limit: Int,
  )
}

/// The ranks of the guilds `$1`, in the order of each guild's ranks.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_ranks(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LoadGuildRanksRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use rank_index <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use permissions <- decode.field(3, decode.int)
    use bank_tab_rights <- decode.field(4, decode.int)
    use bank_money_limit <- decode.field(5, decode.int)
    use bank_repair_limit <- decode.field(6, decode.int)
    decode.success(LoadGuildRanksRow(
      guild_id:,
      rank_index:,
      name:,
      permissions:,
      bank_tab_rights:,
      bank_money_limit:,
      bank_repair_limit:,
    ))
  }

  "-- The ranks of the guilds `$1`, in the order of each guild's ranks.
select
  guild_id,
  rank_index,
  name,
  permissions,
  bank_tab_rights,
  bank_money_limit,
  bank_repair_limit
from \"character\".guild_rank
where guild_id = any($1::bigint[])
order by guild_id, rank_index;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_roster` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_roster.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildRosterRow {
  LoadGuildRosterRow(
    character_id: Int,
    rank_index: Int,
    name: String,
    gender: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
    note: String,
  )
}

/// The members of the guild `$1`, in the order of their character ids.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_roster(
  db: pog.Connection,
  member_guild_id: Int,
) -> Result(pog.Returned(LoadGuildRosterRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use rank_index <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use gender <- decode.field(3, decode.int)
    use class_id <- decode.field(4, decode.int)
    use path <- decode.field(5, decode.int)
    use level <- decode.field(6, decode.int)
    use last_saved_ms <- decode.field(7, decode.int)
    use note <- decode.field(8, decode.string)
    decode.success(LoadGuildRosterRow(
      character_id:,
      rank_index:,
      name:,
      gender:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
      note:,
    ))
  }

  "-- The members of the guild `$1`, in the order of their character ids.
select
  member.character_id,
  member.rank_index,
  character.name,
  character.gender,
  character.class_id,
  character.path,
  character.level,
  (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms,
  member.note
from \"character\".guild_member as member
join character on character.character_id = member.character_id
where member.guild_id = $1
order by member.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(member_guild_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_standings` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_standings.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildStandingsRow {
  LoadGuildStandingsRow(
    character_id: Int,
    guild_id: Int,
    guild_type: Int,
    guild_name: String,
    message_of_the_day: String,
    info_message: String,
    created_ms: Int,
    member_count: Int,
    rank_index: Int,
    name: String,
    gender: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
    note: String,
    bank_money: Int,
    flags: Int,
    banner: List(Int),
    influence: Int,
    bonus_used: Int,
    bank_tabs: List(String),
    money_taken: Int,
    repair_spent: Int,
    items_taken: List(Int),
  )
}

/// Each guild and circle of each of the characters `$1`, by character and then in the order it
/// joined them, with the character's own member record and what its row says of it, the guild's
/// type and member count, the money in its bank, its
/// influence, what it has had of today's (UTC) bonus pool and the names of its bank tabs in
/// their order, its flags word, its banner, and what the character took from the bank today (UTC).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_standings(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LoadGuildStandingsRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use guild_id <- decode.field(1, decode.int)
    use guild_type <- decode.field(2, decode.int)
    use guild_name <- decode.field(3, decode.string)
    use message_of_the_day <- decode.field(4, decode.string)
    use info_message <- decode.field(5, decode.string)
    use created_ms <- decode.field(6, decode.int)
    use member_count <- decode.field(7, decode.int)
    use rank_index <- decode.field(8, decode.int)
    use name <- decode.field(9, decode.string)
    use gender <- decode.field(10, decode.int)
    use class_id <- decode.field(11, decode.int)
    use path <- decode.field(12, decode.int)
    use level <- decode.field(13, decode.int)
    use last_saved_ms <- decode.field(14, decode.int)
    use note <- decode.field(15, decode.string)
    use bank_money <- decode.field(16, decode.int)
    use flags <- decode.field(17, decode.int)
    use banner <- decode.field(18, decode.list(decode.int))
    use influence <- decode.field(19, decode.int)
    use bonus_used <- decode.field(20, decode.int)
    use bank_tabs <- decode.field(21, decode.list(decode.string))
    use money_taken <- decode.field(22, decode.int)
    use repair_spent <- decode.field(23, decode.int)
    use items_taken <- decode.field(24, decode.list(decode.int))
    decode.success(LoadGuildStandingsRow(
      character_id:,
      guild_id:,
      guild_type:,
      guild_name:,
      message_of_the_day:,
      info_message:,
      created_ms:,
      member_count:,
      rank_index:,
      name:,
      gender:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
      note:,
      bank_money:,
      flags:,
      banner:,
      influence:,
      bonus_used:,
      bank_tabs:,
      money_taken:,
      repair_spent:,
      items_taken:,
    ))
  }

  "-- Each guild and circle of each of the characters `$1`, by character and then in the order it
-- joined them, with the character's own member record and what its row says of it, the guild's
-- type and member count, the money in its bank, its
-- influence, what it has had of today's (UTC) bonus pool and the names of its bank tabs in
-- their order, its flags word, its banner, and what the character took from the bank today (UTC).
with held as (
  select character_id, guild_id, rank_index, note, joined_at
  from \"character\".guild_member
  where character_id = any($1::bigint[])
),
-- Once for each guild, however many of the characters are in it.
counted as (
  select other.guild_id, count(*) as member_count
  from \"character\".guild_member as other
  where other.guild_id in (select guild_id from held)
  group by other.guild_id
)
select
  member.character_id,
  guild.guild_id,
  guild.guild_type,
  guild.name as guild_name,
  guild.message_of_the_day,
  guild.info_message,
  (extract(epoch from guild.created_at) * 1000)::bigint as created_ms,
  counted.member_count,
  member.rank_index,
  character.name,
  character.gender,
  character.class_id,
  character.path,
  character.level,
  (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms,
  member.note,
  guild.bank_money,
  guild.flags,
  guild.banner,
  guild.influence,
  \"character\".bonus_used_today(guild.bonus_day, guild.bonus_used) as bonus_used,
  array(
    select tab.name
    from \"character\".guild_bank_tab as tab
    where tab.guild_id = guild.guild_id
    order by tab.tab
  ) as bank_tabs,
  coalesce(used.money_taken, 0) as money_taken,
  coalesce(used.repair_spent, 0) as repair_spent,
  coalesce(used.items_taken, '{0,0,0,0,0}') as items_taken
from held as member
join counted on counted.guild_id = member.guild_id
join \"character\".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
left join \"character\".guild_bank_use as used
  on used.guild_id = member.guild_id
  and used.character_id = member.character_id
  and used.day = (now() at time zone 'utc')::date
order by member.character_id, member.joined_at, member.guild_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_guild_tabs` query
/// defined in `./src/genesis_prime/platform/store/sql/load_guild_tabs.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGuildTabsRow {
  LoadGuildTabsRow(tab: Int, name: String)
}

/// The bank tabs the guild `$1` has bought, in the order of their numbers.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_guild_tabs(
  db: pog.Connection,
  guild_id: Int,
) -> Result(pog.Returned(LoadGuildTabsRow), pog.QueryError) {
  let decoder = {
    use tab <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    decode.success(LoadGuildTabsRow(tab:, name:))
  }

  "-- The bank tabs the guild `$1` has bought, in the order of their numbers.
select tab, name
from \"character\".guild_bank_tab
where guild_id = $1
order by tab;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_hidden_centres` query
/// defined in `./src/genesis_prime/platform/store/sql/load_hidden_centres.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHiddenCentresRow {
  LoadHiddenCentresRow(
    tradeskill_schematic2_id: Int,
    centre_x: Float,
    centre_y: Float,
  )
}

/// Where the hidden circles of the character `$1` lie, those it has tried for, in id order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_hidden_centres(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadHiddenCentresRow), pog.QueryError) {
  let decoder = {
    use tradeskill_schematic2_id <- decode.field(0, decode.int)
    use centre_x <- decode.field(1, decode.float)
    use centre_y <- decode.field(2, decode.float)
    decode.success(LoadHiddenCentresRow(
      tradeskill_schematic2_id:,
      centre_x:,
      centre_y:,
    ))
  }

  "-- Where the hidden circles of the character `$1` lie, those it has tried for, in id order.
select tradeskill_schematic2_id, centre_x, centre_y
from character_hidden_centre
where character_id = $1
order by tradeskill_schematic2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_home_decor` query
/// defined in `./src/genesis_prime/platform/store/sql/load_home_decor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHomeDecorRow {
  LoadHomeDecorRow(
    decor_id: Int,
    housing_decor_info_id: Int,
    color_shift_id: Int,
    decor_type: Int,
    mannequin_word: Int,
    plot_index: Int,
    scale: Float,
    position_x: Float,
    position_y: Float,
    position_z: Float,
    rotation_x: Float,
    rotation_y: Float,
    rotation_z: Float,
    rotation_w: Float,
    parent_decor_id: Int,
  )
}

/// The placed decor of the residence $1, as a visitor is shown it: the crate (decor_type 0) is the
/// owner's alone. A decor with no parent gives 0, which is no decor's id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_home_decor(
  db: pog.Connection,
  d_residence_id: Int,
) -> Result(pog.Returned(LoadHomeDecorRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    use housing_decor_info_id <- decode.field(1, decode.int)
    use color_shift_id <- decode.field(2, decode.int)
    use decor_type <- decode.field(3, decode.int)
    use mannequin_word <- decode.field(4, decode.int)
    use plot_index <- decode.field(5, decode.int)
    use scale <- decode.field(6, decode.float)
    use position_x <- decode.field(7, decode.float)
    use position_y <- decode.field(8, decode.float)
    use position_z <- decode.field(9, decode.float)
    use rotation_x <- decode.field(10, decode.float)
    use rotation_y <- decode.field(11, decode.float)
    use rotation_z <- decode.field(12, decode.float)
    use rotation_w <- decode.field(13, decode.float)
    use parent_decor_id <- decode.field(14, decode.int)
    decode.success(LoadHomeDecorRow(
      decor_id:,
      housing_decor_info_id:,
      color_shift_id:,
      decor_type:,
      mannequin_word:,
      plot_index:,
      scale:,
      position_x:,
      position_y:,
      position_z:,
      rotation_x:,
      rotation_y:,
      rotation_z:,
      rotation_w:,
      parent_decor_id:,
    ))
  }

  "-- The placed decor of the residence $1, as a visitor is shown it: the crate (decor_type 0) is the
-- owner's alone. A decor with no parent gives 0, which is no decor's id.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id, d.decor_type, d.mannequin_word,
  d.plot_index, d.scale, d.position_x, d.position_y, d.position_z, d.rotation_x, d.rotation_y,
  d.rotation_z, d.rotation_w, coalesce(d.parent_decor_id, 0) as parent_decor_id
from residence_decor d
where d.residence_id = $1 and d.decor_type <> 0
order by d.decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(d_residence_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_home_decor_rows` query
/// defined in `./src/genesis_prime/platform/store/sql/load_home_decor_rows.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHomeDecorRowsRow {
  LoadHomeDecorRowsRow(
    decor_id: Int,
    housing_decor_info_id: Int,
    color_shift_id: Int,
    decor_type: Int,
    mannequin_word: Int,
    plot_index: Int,
    scale: Float,
    position_x: Float,
    position_y: Float,
    position_z: Float,
    rotation_x: Float,
    rotation_y: Float,
    rotation_z: Float,
    rotation_w: Float,
    parent_decor_id: Int,
  )
}

/// The placed ones among the decor ids $2 of the residence $1, as load_home_decor.sql gives them:
/// an id that is in the crate, destroyed or of another residence gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_home_decor_rows(
  db: pog.Connection,
  d_residence_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(LoadHomeDecorRowsRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    use housing_decor_info_id <- decode.field(1, decode.int)
    use color_shift_id <- decode.field(2, decode.int)
    use decor_type <- decode.field(3, decode.int)
    use mannequin_word <- decode.field(4, decode.int)
    use plot_index <- decode.field(5, decode.int)
    use scale <- decode.field(6, decode.float)
    use position_x <- decode.field(7, decode.float)
    use position_y <- decode.field(8, decode.float)
    use position_z <- decode.field(9, decode.float)
    use rotation_x <- decode.field(10, decode.float)
    use rotation_y <- decode.field(11, decode.float)
    use rotation_z <- decode.field(12, decode.float)
    use rotation_w <- decode.field(13, decode.float)
    use parent_decor_id <- decode.field(14, decode.int)
    decode.success(LoadHomeDecorRowsRow(
      decor_id:,
      housing_decor_info_id:,
      color_shift_id:,
      decor_type:,
      mannequin_word:,
      plot_index:,
      scale:,
      position_x:,
      position_y:,
      position_z:,
      rotation_x:,
      rotation_y:,
      rotation_z:,
      rotation_w:,
      parent_decor_id:,
    ))
  }

  "-- The placed ones among the decor ids $2 of the residence $1, as load_home_decor.sql gives them:
-- an id that is in the crate, destroyed or of another residence gives no row.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id, d.decor_type, d.mannequin_word,
  d.plot_index, d.scale, d.position_x, d.position_y, d.position_z, d.rotation_x, d.rotation_y,
  d.rotation_z, d.rotation_w, coalesce(d.parent_decor_id, 0) as parent_decor_id
from residence_decor d
where d.residence_id = $1 and d.decor_id = any($2) and d.decor_type <> 0
order by d.decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(d_residence_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_market_auctions` query
/// defined in `./src/genesis_prime/platform/store/sql/load_market_auctions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadMarketAuctionsRow {
  LoadMarketAuctionsRow(
    auction_id: Int,
    seller_id: Option(Int),
    seller_name: Option(String),
    top_bidder_id: Option(Int),
    bidder_name: Option(String),
    min_bid: Int,
    buyout: Int,
    current_bid: Int,
    ends_in_ms: Int,
    item_guid: Int,
    item2_id: Int,
    stack_count: Int,
    random_stats: Int,
    charges: Int,
    item_flags: Int,
    durability_lost: Int,
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// The auctions of the list `$1`, in its order, then those the character `$2` sells or leads
/// and are not in the list, in ascending id: each with the names of its seller and leader, the
/// milliseconds left (0 or less for one that ran out), its item and the item's crafted_item
/// row, all NULL for an item no one crafted, then its item_runes row, NULL for an item whose
/// runes and slots never changed. An id with no row is left out. It changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_market_auctions(
  db: pog.Connection,
  arg_1: List(Int),
  auction_seller_id: Int,
) -> Result(pog.Returned(LoadMarketAuctionsRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    use seller_id <- decode.field(1, decode.optional(decode.int))
    use seller_name <- decode.field(2, decode.optional(decode.string))
    use top_bidder_id <- decode.field(3, decode.optional(decode.int))
    use bidder_name <- decode.field(4, decode.optional(decode.string))
    use min_bid <- decode.field(5, decode.int)
    use buyout <- decode.field(6, decode.int)
    use current_bid <- decode.field(7, decode.int)
    use ends_in_ms <- decode.field(8, decode.int)
    use item_guid <- decode.field(9, decode.int)
    use item2_id <- decode.field(10, decode.int)
    use stack_count <- decode.field(11, decode.int)
    use random_stats <- decode.field(12, decode.int)
    use charges <- decode.field(13, decode.int)
    use item_flags <- decode.field(14, decode.int)
    use durability_lost <- decode.field(15, decode.int)
    use core_item2_id <- decode.field(16, decode.optional(decode.int))
    use property_ids <- decode.field(
      17,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      18,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(19, decode.optional(decode.int))
    use split <- decode.field(20, decode.optional(decode.int))
    use crafter_character_id <- decode.field(21, decode.optional(decode.int))
    use rune_slot_word <- decode.field(22, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      23,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(LoadMarketAuctionsRow(
      auction_id:,
      seller_id:,
      seller_name:,
      top_bidder_id:,
      bidder_name:,
      min_bid:,
      buyout:,
      current_bid:,
      ends_in_ms:,
      item_guid:,
      item2_id:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      durability_lost:,
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- The auctions of the list `$1`, in its order, then those the character `$2` sells or leads
-- and are not in the list, in ascending id: each with the names of its seller and leader, the
-- milliseconds left (0 or less for one that ran out), its item and the item's crafted_item
-- row, all NULL for an item no one crafted, then its item_runes row, NULL for an item whose
-- runes and slots never changed. An id with no row is left out. It changes nothing.
select
  auction.auction_id,
  auction.seller_id,
  seller.name as seller_name,
  auction.top_bidder_id,
  bidder.name as bidder_name,
  auction.min_bid,
  auction.buyout,
  auction.current_bid,
  ceil(extract(epoch from auction.ends_at - now()) * 1000)::bigint as ends_in_ms,
  auction.item_guid,
  auction.item2_id,
  auction.stack_count,
  auction.random_stats,
  auction.charges,
  auction.item_flags,
  auction.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from market_auction as auction
left join character as seller on seller.character_id = auction.seller_id
left join character as bidder on bidder.character_id = auction.top_bidder_id
left join crafted_item as crafted on crafted.item_guid = auction.item_guid
left join item_runes as runes on runes.item_guid = auction.item_guid
where auction.auction_id = any($1::bigint[])
  or auction.seller_id = $2
  or auction.top_bidder_id = $2
order by array_position($1::bigint[], auction.auction_id), auction.auction_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.int(auction_seller_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_own_status` query
/// defined in `./src/genesis_prime/platform/store/sql/load_own_status.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadOwnStatusRow {
  LoadOwnStatusRow(
    friend_requests_blocked: Bool,
    holomark: Int,
    nameplate_guild_id: Option(Int),
    display_name: Option(String),
    public_note: String,
    presence: Int,
    ignores_strangers: Bool,
    busy_reply: Option(String),
  )
}

/// The player's own status at a load: the character's block of friend requests, its choice of the
/// guild holomark, its pick for the nameplate and the row of its account, the defaults where the
/// account has none.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_own_status(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LoadOwnStatusRow), pog.QueryError) {
  let decoder = {
    use friend_requests_blocked <- decode.field(0, decode.bool)
    use holomark <- decode.field(1, decode.int)
    use nameplate_guild_id <- decode.field(2, decode.optional(decode.int))
    use display_name <- decode.field(3, decode.optional(decode.string))
    use public_note <- decode.field(4, decode.string)
    use presence <- decode.field(5, decode.int)
    use ignores_strangers <- decode.field(6, decode.bool)
    use busy_reply <- decode.field(7, decode.optional(decode.string))
    decode.success(LoadOwnStatusRow(
      friend_requests_blocked:,
      holomark:,
      nameplate_guild_id:,
      display_name:,
      public_note:,
      presence:,
      ignores_strangers:,
      busy_reply:,
    ))
  }

  "-- The player's own status at a load: the character's block of friend requests, its choice of the
-- guild holomark, its pick for the nameplate and the row of its account, the defaults where the
-- account has none.
select
  character.friend_requests_blocked,
  character.holomark,
  character.nameplate_guild_id,
  account_social.display_name,
  coalesce(account_social.public_note, '') as public_note,
  coalesce(account_social.presence, 0) as presence,
  coalesce(account_social.ignores_strangers, false) as ignores_strangers,
  account_social.busy_reply
from character
left join account_social on account_social.account_id = character.account_id
where character.character_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_quest_log` query
/// defined in `./src/genesis_prime/platform/store/sql/load_quest_log.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadQuestLogRow {
  LoadQuestLogRow(
    quest_id: Int,
    state: Int,
    completed_at: Int,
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

/// The quests a character has a record of, in quest id order, as the load hands
/// them to the quest log's decode (genesis_prime/character/quest/quest_log). A row of any state
/// but 1 and 2 has no active entry, so its active columns are NULL (the table's
/// `character_quest_active_has_its_entry`). Only a completed row has a time
/// (`character_quest_completed_has_a_time`): `completed_at` is its whole Unix seconds,
/// and 0 for a row of another state, which the decode does not read, since squirrel
/// cannot type a timestamptz or a computed column that may be NULL. The objects the
/// quest's objectives have counted are the two arrays `used_objective` and `used_spawn`: set
/// for an active row, empty while it has counted none, and NULL for any other row
/// (`character_quest_active_has_its_used_objects`).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_quest_log(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LoadQuestLogRow), pog.QueryError) {
  let decoder = {
    use quest_id <- decode.field(0, decode.int)
    use state <- decode.field(1, decode.int)
    use completed_at <- decode.field(2, decode.int)
    use placeholder_objective_id <- decode.field(3, decode.optional(decode.int))
    use tracked <- decode.field(4, decode.optional(decode.bool))
    use done_mask <- decode.field(5, decode.optional(decode.int))
    use progress <- decode.field(6, decode.optional(decode.list(decode.int)))
    use quest_ms_left <- decode.field(7, decode.optional(decode.int))
    use objective_ms_left <- decode.field(
      8,
      decode.optional(decode.list(decode.int)),
    )
    use kill_mask <- decode.field(9, decode.optional(decode.list(decode.int)))
    use used_objective <- decode.field(
      10,
      decode.optional(decode.list(decode.int)),
    )
    use used_spawn <- decode.field(11, decode.optional(decode.list(decode.int)))
    decode.success(LoadQuestLogRow(
      quest_id:,
      state:,
      completed_at:,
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

  "-- The quests a character has a record of, in quest id order, as the load hands
-- them to the quest log's decode (genesis_prime/character/quest/quest_log). A row of any state
-- but 1 and 2 has no active entry, so its active columns are NULL (the table's
-- `character_quest_active_has_its_entry`). Only a completed row has a time
-- (`character_quest_completed_has_a_time`): `completed_at` is its whole Unix seconds,
-- and 0 for a row of another state, which the decode does not read, since squirrel
-- cannot type a timestamptz or a computed column that may be NULL. The objects the
-- quest's objectives have counted are the two arrays `used_objective` and `used_spawn`: set
-- for an active row, empty while it has counted none, and NULL for any other row
-- (`character_quest_active_has_its_used_objects`).
select
  quest_id,
  state::int as state,
  coalesce(extract(epoch from completed_at), 0)::bigint as completed_at,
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
where character_id = $1
order by quest_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_account` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_account.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockAccountRow {
  LockAccountRow(account_id: Int)
}

/// Takes the account's row lock until the transaction ends, so the creates of
/// one account run one after another and each counts the characters the one
/// before it made. No row means no such account.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_account(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LockAccountRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    decode.success(LockAccountRow(account_id:))
  }

  "-- Takes the account's row lock until the transaction ends, so the creates of
-- one account run one after another and each counts the characters the one
-- before it made. No row means no such account.
select account_id
from account
where account_id = $1
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_account_no_key` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_account_no_key.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockAccountNoKeyRow {
  LockAccountNoKeyRow(account_id: Int)
}

/// Takes the account `$1`'s row lock until the transaction ends, so what one character of the
/// account does to the account's rows runs before or after the whole of another's, and each
/// statement after it reads what the one before left. A take of an account item runs it after
/// lock_character_for_save.sql and before take_account_item.sql. A realm bank save runs it before
/// borrow_realm_bank_items.sql, so another character never reads the rows while they are borrowed.
/// The lock is `no key update`, which another transaction's insert of a row that names the account
/// does not wait for (its foreign key check takes `for key share`): with `for update`, a holder of
/// the lock could wait on such an insert's row while that insert waited for it. No row means no
/// such account.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_account_no_key(
  db: pog.Connection,
  account_id: Int,
) -> Result(pog.Returned(LockAccountNoKeyRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    decode.success(LockAccountNoKeyRow(account_id:))
  }

  "-- Takes the account `$1`'s row lock until the transaction ends, so what one character of the
-- account does to the account's rows runs before or after the whole of another's, and each
-- statement after it reads what the one before left. A take of an account item runs it after
-- lock_character_for_save.sql and before take_account_item.sql. A realm bank save runs it before
-- borrow_realm_bank_items.sql, so another character never reads the rows while they are borrowed.
-- The lock is `no key update`, which another transaction's insert of a row that names the account
-- does not wait for (its foreign key check takes `for key share`): with `for update`, a holder of
-- the lock could wait on such an insert's row while that insert waited for it. No row means no
-- such account.
select account_id
from account
where account_id = $1
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_accounts` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_accounts.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockAccountsRow {
  LockAccountsRow(account_id: Int)
}

/// Takes the row lock of each account of `$1`, lower id first, until the transaction ends, so
/// two writes of one pair of accounts run one after the other whichever way round they name the
/// pair, and the statement after it in the transaction sees what the wait let in. It runs after
/// lock_character_for_save.sql, so a write takes its character, then the accounts: the other
/// writes take a character first and an account's create takes its account alone, so no cycle
/// forms. The lock is `no key update`, which a foreign key check does not wait for.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_accounts(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LockAccountsRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    decode.success(LockAccountsRow(account_id:))
  }

  "-- Takes the row lock of each account of `$1`, lower id first, until the transaction ends, so
-- two writes of one pair of accounts run one after the other whichever way round they name the
-- pair, and the statement after it in the transaction sees what the wait let in. It runs after
-- lock_character_for_save.sql, so a write takes its character, then the accounts: the other
-- writes take a character first and an account's create takes its account alone, so no cycle
-- forms. The lock is `no key update`, which a foreign key check does not wait for.
select account_id
from account
where account_id = any($1::bigint[])
order by account_id
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_chat_channels` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_chat_channels.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterChatChannelsRow {
  LockCharacterChatChannelsRow(channel_id: Int)
}

/// Takes the row lock of each custom chat channel the account's character `$1` is in, lowest
/// channel id first, until the transaction ends, so the delete of the character that follows
/// (delete_character.sql) removes its member rows with no leave, kick, pass or join of those
/// channels in flight, and the trigger that keeps a channel whole decides on rows nothing is
/// changing. Every other request that changes member rows takes the one channel's lock; a
/// request that takes several takes them in this order, so none waits in a cycle. The lock is
/// `no key update`, as lock_chat_channel.sql's is. A character the account does not have locks
/// nothing, so another account's character, which a modified client could name, costs its
/// channels nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_chat_channels(
  db: pog.Connection,
  member_character_id: Int,
  character_account_id: Int,
) -> Result(pog.Returned(LockCharacterChatChannelsRow), pog.QueryError) {
  let decoder = {
    use channel_id <- decode.field(0, decode.int)
    decode.success(LockCharacterChatChannelsRow(channel_id:))
  }

  "-- Takes the row lock of each custom chat channel the account's character `$1` is in, lowest
-- channel id first, until the transaction ends, so the delete of the character that follows
-- (delete_character.sql) removes its member rows with no leave, kick, pass or join of those
-- channels in flight, and the trigger that keeps a channel whole decides on rows nothing is
-- changing. Every other request that changes member rows takes the one channel's lock; a
-- request that takes several takes them in this order, so none waits in a cycle. The lock is
-- `no key update`, as lock_chat_channel.sql's is. A character the account does not have locks
-- nothing, so another account's character, which a modified client could name, costs its
-- channels nothing.
select channel.channel_id
from character_chat_channel as channel
where channel.channel_id in (
  select member.channel_id
  from character_chat_member as member
  join character on character.character_id = member.character_id
  where member.character_id = $1 and character.account_id = $2
)
order by channel.channel_id
for no key update of channel;
"
  |> pog.query
  |> pog.parameter(pog.int(member_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_for_chat` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_for_chat.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterForChatRow {
  LockCharacterForChatRow(character_id: Int)
}

/// Takes the character's row lock until the transaction ends, so the joins of one character to
/// custom chat channels run one after another and the count of its channels that the join
/// statement reads (join_or_create_chat_channel.sql) is the count after the join before it. The
/// lock is `no key update`, which the insert of the member row (its foreign key check takes
/// `for key share`) does not wait for. No row means no such character, which the join's insert
/// then refuses by the foreign key's name, so the answer of this statement is not read.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_for_chat(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(LockCharacterForChatRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockCharacterForChatRow(character_id:))
  }

  "-- Takes the character's row lock until the transaction ends, so the joins of one character to
-- custom chat channels run one after another and the count of its channels that the join
-- statement reads (join_or_create_chat_channel.sql) is the count after the join before it. The
-- lock is `no key update`, which the insert of the member row (its foreign key check takes
-- `for key share`) does not wait for. No row means no such character, which the join's insert
-- then refuses by the foreign key's name, so the answer of this statement is not read.
select character_id
from character
where character_id = $1
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_for_delete` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_for_delete.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterForDeleteRow {
  LockCharacterForDeleteRow(character_id: Int)
}

/// Takes the row lock of the character `$1` of the account `$2` for its deletion, until the
/// transaction ends. No row means the account has no such character, and nothing may follow.
///
/// The lock is `for update`, which waits for every transaction that has made a row naming the
/// character (a foreign key's check holds `for key share`) and stops the next one. So the statements
/// after it read each mail sent to the character, and none comes later: with the lock of
/// lock_character_for_save.sql, a mail not yet committed was missed, and its goods were left with
/// neither a recipient nor a sender when both were deleted.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_for_delete(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
) -> Result(pog.Returned(LockCharacterForDeleteRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockCharacterForDeleteRow(character_id:))
  }

  "-- Takes the row lock of the character `$1` of the account `$2` for its deletion, until the
-- transaction ends. No row means the account has no such character, and nothing may follow.
--
-- The lock is `for update`, which waits for every transaction that has made a row naming the
-- character (a foreign key's check holds `for key share`) and stops the next one. So the statements
-- after it read each mail sent to the character, and none comes later: with the lock of
-- lock_character_for_save.sql, a mail not yet committed was missed, and its goods were left with
-- neither a recipient nor a sender when both were deleted.
select character_id
from character
where character_id = $1 and account_id = $2
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_for_save` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_for_save.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterForSaveRow {
  LockCharacterForSaveRow(character_id: Int)
}

/// Takes the character's row lock until the transaction ends, so the saves of
/// one character run one after another and the save that follows reads the quest
/// rows the one before it committed (save_place.sql). The statement after it in
/// the transaction takes its snapshot once the lock is held. No row means no such
/// character for the account. The lock is `no key update`, which another
/// transaction's insert of a friendship row naming the character does not wait
/// for (its foreign key check takes `for key share`): with `for update`, an
/// accept holding the lower character's lock and waiting for the higher's made a
/// cycle with that character's own add, and the database refused one of them.
/// It still waits for another `no key update` and for the epoch raise.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_for_save(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
) -> Result(pog.Returned(LockCharacterForSaveRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockCharacterForSaveRow(character_id:))
  }

  "-- Takes the character's row lock until the transaction ends, so the saves of
-- one character run one after another and the save that follows reads the quest
-- rows the one before it committed (save_place.sql). The statement after it in
-- the transaction takes its snapshot once the lock is held. No row means no such
-- character for the account. The lock is `no key update`, which another
-- transaction's insert of a friendship row naming the character does not wait
-- for (its foreign key check takes `for key share`): with `for update`, an
-- accept holding the lower character's lock and waiting for the higher's made a
-- cycle with that character's own add, and the database refused one of them.
-- It still waits for another `no key update` and for the epoch raise.
select character_id
from character
where character_id = $1 and account_id = $2
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterMailRow {
  LockCharacterMailRow(mail_id: Int)
}

/// Takes the row lock of every mail to or from the character `$1` until the transaction ends, by
/// ascending id, so two characters who mailed each other are deleted one after the other. It runs
/// after lock_character_for_delete.sql, which lets no mail to the character come later, and the locks
/// of its chat channels and its guild.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_mail(
  db: pog.Connection,
  recipient_id: Int,
) -> Result(pog.Returned(LockCharacterMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(LockCharacterMailRow(mail_id:))
  }

  "-- Takes the row lock of every mail to or from the character `$1` until the transaction ends, by
-- ascending id, so two characters who mailed each other are deleted one after the other. It runs
-- after lock_character_for_delete.sql, which lets no mail to the character come later, and the locks
-- of its chat channels and its guild.
select mail_id
from character_mail
where recipient_id = $1
   or sender_id = $1
order by mail_id
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(recipient_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_character_of_login` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_character_of_login.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockCharacterOfLoginRow {
  LockCharacterOfLoginRow(character_id: Int)
}

/// Takes the row lock of the character `$1` of the account `$2` until the transaction ends,
/// while its login is the one of the session epoch `$3`. No row means it is not.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_character_of_login(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  session_epoch: Int,
) -> Result(pog.Returned(LockCharacterOfLoginRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockCharacterOfLoginRow(character_id:))
  }

  "-- Takes the row lock of the character `$1` of the account `$2` until the transaction ends,
-- while its login is the one of the session epoch `$3`. No row means it is not.
select character_id
from character
where character_id = $1 and account_id = $2 and session_epoch = $3
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(session_epoch))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_chat_channel` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_chat_channel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockChatChannelRow {
  LockChatChannelRow(channel_id: Int)
}

/// Takes the channel's row lock until the transaction ends, so a leave, a kick or any other change
/// to the channel's members runs after the one before it and the statement that follows
/// (leave_chat_channel.sql, change_chat_channel.sql, promote_chat_owner.sql) takes its snapshot
/// once the lock is held. The lock is `no key update`, which the insert of a member row (its
/// foreign key check takes `for key share`) does not wait for but which a join to the name waits
/// for (join_or_create_chat_channel.sql), and which the delete of a member's character takes first
/// (lock_character_chat_channels.sql), so a join cannot add a member to a channel its last member
/// is leaving. No row means no such channel, which the statement that follows answers.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_chat_channel(
  db: pog.Connection,
  channel_id: Int,
) -> Result(pog.Returned(LockChatChannelRow), pog.QueryError) {
  let decoder = {
    use channel_id <- decode.field(0, decode.int)
    decode.success(LockChatChannelRow(channel_id:))
  }

  "-- Takes the channel's row lock until the transaction ends, so a leave, a kick or any other change
-- to the channel's members runs after the one before it and the statement that follows
-- (leave_chat_channel.sql, change_chat_channel.sql, promote_chat_owner.sql) takes its snapshot
-- once the lock is held. The lock is `no key update`, which the insert of a member row (its
-- foreign key check takes `for key share`) does not wait for but which a join to the name waits
-- for (join_or_create_chat_channel.sql), and which the delete of a member's character takes first
-- (lock_character_chat_channels.sql), so a join cannot add a member to a channel its last member
-- is leaving. No row means no such channel, which the statement that follows answers.
select channel_id
from character_chat_channel
where channel_id = $1
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.int(channel_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_chat_name` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_chat_name.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockChatNameRow {
  LockChatNameRow(held: Int)
}

/// Takes a lock on the name, as the channel is found by it (the same fold as the channel table's
/// unique index), until the transaction ends, so two joins to a name no channel holds yet run one
/// after another: the second finds the channel the first made and joins it, where without the lock
/// it would insert the same name and be refused by the index. Rows are not locked, as no row
/// exists to lock yet. Counts the one locked name so that the statement gives a row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_chat_name(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(LockChatNameRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(LockChatNameRow(held:))
  }

  "-- Takes a lock on the name, as the channel is found by it (the same fold as the channel table's
-- unique index), until the transaction ends, so two joins to a name no channel holds yet run one
-- after another: the second finds the channel the first made and joins it, where without the lock
-- it would insert the same name and be refused by the index. Rows are not locked, as no row
-- exists to lock yet. Counts the one locked name so that the statement gives a row.
select count(*)::int as held
from (
  select pg_advisory_xact_lock(hashtextextended(lower($1::text collate \"und-x-icu\"), 0))
) as taken;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_deleted_character_auctions` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_deleted_character_auctions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockDeletedCharacterAuctionsRow {
  LockDeletedCharacterAuctionsRow(auction_id: Int)
}

/// Takes the row lock of each auction the character `$1` sells or leads, in ascending id, until
/// the transaction ends: the first statement of its deletion that touches an auction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_deleted_character_auctions(
  db: pog.Connection,
  seller_id: Int,
) -> Result(pog.Returned(LockDeletedCharacterAuctionsRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(LockDeletedCharacterAuctionsRow(auction_id:))
  }

  "-- Takes the row lock of each auction the character `$1` sells or leads, in ascending id, until
-- the transaction ends: the first statement of its deletion that touches an auction.
select auction_id
from market_auction
where seller_id = $1 or top_bidder_id = $1
order by auction_id
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(seller_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_either_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_either_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockEitherMailRow {
  LockEitherMailRow(mail_id: Int)
}

/// Takes the row lock of each mail in the list `$2` that the character `$1` sent or receives, by
/// ascending id, until the transaction ends. It runs after lock_character_for_save.sql and
/// lock_mail_parties.sql.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_either_mail(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(LockEitherMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(LockEitherMailRow(mail_id:))
  }

  "-- Takes the row lock of each mail in the list `$2` that the character `$1` sent or receives, by
-- ascending id, until the transaction ends. It runs after lock_character_for_save.sql and
-- lock_mail_parties.sql.
select mail_id
from character_mail
where mail_id = any($2::bigint[])
  and (recipient_id = $1 or sender_id = $1)
order by mail_id
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_guild` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_guild.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockGuildRow {
  LockGuildRow(
    guild_id: Int,
    guild_type: Int,
    bank_money: Int,
    influence: Int,
    flags: Int,
  )
}

/// Takes the row lock of the guild `$1` until the transaction ends, so the changes of one guild
/// run one after another, and reads its type, the money in its bank, its influence and its flags
/// word. No row means there is no such guild.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_guild(
  db: pog.Connection,
  guild_id: Int,
) -> Result(pog.Returned(LockGuildRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use guild_type <- decode.field(1, decode.int)
    use bank_money <- decode.field(2, decode.int)
    use influence <- decode.field(3, decode.int)
    use flags <- decode.field(4, decode.int)
    decode.success(LockGuildRow(
      guild_id:,
      guild_type:,
      bank_money:,
      influence:,
      flags:,
    ))
  }

  "-- Takes the row lock of the guild `$1` until the transaction ends, so the changes of one guild
-- run one after another, and reads its type, the money in its bank, its influence and its flags
-- word. No row means there is no such guild.
select guild_id, guild_type, bank_money, influence, flags
from \"character\".guild
where guild_id = $1
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_guild_of_character` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_guild_of_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockGuildOfCharacterRow {
  LockGuildOfCharacterRow(guild_id: Int)
}

/// Takes the row locks of the guilds and circles the character `$1` of the account `$2` is in,
/// until the transaction ends, so no change of their members runs beside its delete. In the
/// order of their ids, so that two deletions of characters who share two cannot wait for each
/// other.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_guild_of_character(
  db: pog.Connection,
  member_character_id: Int,
  character_account_id: Int,
) -> Result(pog.Returned(LockGuildOfCharacterRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    decode.success(LockGuildOfCharacterRow(guild_id:))
  }

  "-- Takes the row locks of the guilds and circles the character `$1` of the account `$2` is in,
-- until the transaction ends, so no change of their members runs beside its delete. In the
-- order of their ids, so that two deletions of characters who share two cannot wait for each
-- other.
select guild.guild_id
from \"character\".guild_member as member
join \"character\".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
where member.character_id = $1 and character.account_id = $2
order by guild.guild_id
for update of guild;
"
  |> pog.query
  |> pog.parameter(pog.int(member_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_guilds` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_guilds.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockGuildsRow {
  LockGuildsRow(guild_id: Int, influence: Int, bonus_used: Int, bank_money: Int)
}

/// Takes the row locks of the guilds `$1` in the order of their ids until the transaction ends,
/// and reads each one's influence, what it has had of today's (UTC) bonus pool and the money in its
/// bank. `for no key
/// update` lets a row that names a guild be written beside it. A guild that is gone has no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_guilds(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LockGuildsRow), pog.QueryError) {
  let decoder = {
    use guild_id <- decode.field(0, decode.int)
    use influence <- decode.field(1, decode.int)
    use bonus_used <- decode.field(2, decode.int)
    use bank_money <- decode.field(3, decode.int)
    decode.success(LockGuildsRow(
      guild_id:,
      influence:,
      bonus_used:,
      bank_money:,
    ))
  }

  "-- Takes the row locks of the guilds `$1` in the order of their ids until the transaction ends,
-- and reads each one's influence, what it has had of today's (UTC) bonus pool and the money in its
-- bank. `for no key
-- update` lets a row that names a guild be written beside it. A guild that is gone has no row.
select
  guild_id,
  influence,
  \"character\".bonus_used_today(bonus_day, bonus_used) as bonus_used,
  bank_money
from \"character\".guild
where guild_id = any($1::bigint[])
order by guild_id
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMailRow {
  LockMailRow(mail_id: Int)
}

/// Takes the row lock of each mail of the character `$1` in the list `$2` until the transaction ends,
/// by ascending id, so the statement after it reads what the last holder left and two transactions
/// that lock several mails never wait for each other in a circle. It runs after
/// lock_character_for_save.sql: a character's row is locked before any mail. A mail the character
/// does not have gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_mail(
  db: pog.Connection,
  recipient_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(LockMailRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(LockMailRow(mail_id:))
  }

  "-- Takes the row lock of each mail of the character `$1` in the list `$2` until the transaction ends,
-- by ascending id, so the statement after it reads what the last holder left and two transactions
-- that lock several mails never wait for each other in a circle. It runs after
-- lock_character_for_save.sql: a character's row is locked before any mail. A mail the character
-- does not have gives no row.
select mail_id
from character_mail
where recipient_id = $1
  and mail_id = any($2::bigint[])
order by mail_id
for update;
"
  |> pog.query
  |> pog.parameter(pog.int(recipient_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_mail_inbox` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_mail_inbox.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMailInboxRow {
  LockMailInboxRow(held: Int)
}

/// Takes a lock on the inbox of the character `$1` until the transaction ends, so two mails that
/// come to it at once are counted one after another and both never pass its cap. No row is
/// locked, as the mail to be counted may not exist yet. Only a send takes it, after the sender's
/// row lock and before send_mail.sql, which counts. Counts the one lock so that the statement
/// gives a row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_mail_inbox(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LockMailInboxRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(LockMailInboxRow(held:))
  }

  "-- Takes a lock on the inbox of the character `$1` until the transaction ends, so two mails that
-- come to it at once are counted one after another and both never pass its cap. No row is
-- locked, as the mail to be counted may not exist yet. Only a send takes it, after the sender's
-- row lock and before send_mail.sql, which counts. Counts the one lock so that the statement
-- gives a row.
select count(*)::int as held
from (
  select pg_advisory_xact_lock(hashtextextended('mail inbox ' || $1::bigint::text, 0))
) as taken;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_mail_parties` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_mail_parties.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMailPartiesRow {
  LockMailPartiesRow(character_id: Int)
}

/// Takes the key share lock of the other character of each mail in the list `$2` that the
/// character `$1` sent or receives, by ascending id, before any of those mails is locked. A
/// statement that then makes a mail name that character waits for no one. A deletion of that
/// character holds its row first and then its mail (lock_character_mail.sql), so this order is its
/// own and neither waits for the other in a circle. A character deleted meanwhile gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_mail_parties(
  db: pog.Connection,
  mail_recipient_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(LockMailPartiesRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockMailPartiesRow(character_id:))
  }

  "-- Takes the key share lock of the other character of each mail in the list `$2` that the
-- character `$1` sent or receives, by ascending id, before any of those mails is locked. A
-- statement that then makes a mail name that character waits for no one. A deletion of that
-- character holds its row first and then its mail (lock_character_mail.sql), so this order is its
-- own and neither waits for the other in a circle. A character deleted meanwhile gives no row.
select other.character_id
from character as other
where other.character_id in (
  select case when mail.recipient_id = $1 then mail.sender_id else mail.recipient_id end
  from character_mail as mail
  where mail.mail_id = any($2::bigint[])
    and (mail.recipient_id = $1 or mail.sender_id = $1)
)
order by other.character_id
for key share;
"
  |> pog.query
  |> pog.parameter(pog.int(mail_recipient_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_market_auction` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_market_auction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMarketAuctionRow {
  LockMarketAuctionRow(held: Int)
}

/// Takes the lock of the auction `$1` until the transaction ends, so the bids, cancels and
/// settlements of one auction run one after another and each reads the row the one before it
/// committed. It is an advisory lock keyed apart from every other by its first number, so no
/// row is locked before the characters the auction names are. A transaction that takes several
/// takes them in ascending id. Counts the one lock so that the statement gives a row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_market_auction(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LockMarketAuctionRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(LockMarketAuctionRow(held:))
  }

  "-- Takes the lock of the auction `$1` until the transaction ends, so the bids, cancels and
-- settlements of one auction run one after another and each reads the row the one before it
-- committed. It is an advisory lock keyed apart from every other by its first number, so no
-- row is locked before the characters the auction names are. A transaction that takes several
-- takes them in ascending id. Counts the one lock so that the statement gives a row.
select count(*)::int as held
from (select pg_advisory_xact_lock(119, $1::int)) as taken;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_market_commodity` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_market_commodity.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMarketCommodityRow {
  LockMarketCommodityRow(held: Int)
}

/// Takes the lock of the commodity `$1` (an Item2 id) until the transaction ends, so the posts,
/// cancels and settlements of one commodity run one after another and each reads the orders the
/// one before it committed. No row stands for a commodity, so the lock is an advisory one, keyed
/// apart from every other advisory lock by its first number. A transaction that takes several
/// takes them in ascending id. Counts the one lock so that the statement gives a row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_market_commodity(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(LockMarketCommodityRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(LockMarketCommodityRow(held:))
  }

  "-- Takes the lock of the commodity `$1` (an Item2 id) until the transaction ends, so the posts,
-- cancels and settlements of one commodity run one after another and each reads the orders the
-- one before it committed. No row stands for a commodity, so the lock is an advisory one, keyed
-- apart from every other advisory lock by its first number. A transaction that takes several
-- takes them in ascending id. Counts the one lock so that the statement gives a row.
select count(*)::int as held
from (select pg_advisory_xact_lock(117, $1::int)) as taken;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_market_owners` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_market_owners.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockMarketOwnersRow {
  LockMarketOwnersRow(character_id: Int)
}

/// Takes a key share lock on each character of `$1`, in ascending id, until the transaction ends:
/// the owners of the orders a post may trade with, or the sellers and leaders of auctions, which
/// a deletion of one of them then waits for. A character deleted while this waited gives no row,
/// so the orders or the auctions are read again after this.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_market_owners(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LockMarketOwnersRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockMarketOwnersRow(character_id:))
  }

  "-- Takes a key share lock on each character of `$1`, in ascending id, until the transaction ends:
-- the owners of the orders a post may trade with, or the sellers and leaders of auctions, which
-- a deletion of one of them then waits for. A character deleted while this waited gives no row,
-- so the orders or the auctions are read again after this.
select character_id
from character
where character_id = any($1::bigint[])
order by character_id
for key share;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_neighbours` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_neighbours.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockNeighboursRow {
  LockNeighboursRow(character_id: Int)
}

/// Takes the row lock of each character of `$1`, in ascending id, until the transaction ends, so
/// two writes of one pair of neighbours run one after the other whichever way round they name the
/// pair. The statement after it in the transaction sees what the wait let in. The lock is
/// `no key update`, as in lock_character_for_save.sql, but names no account: a player does not
/// hold the other character's. A character that was deleted gives no row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_neighbours(
  db: pog.Connection,
  arg_1: List(Int),
) -> Result(pog.Returned(LockNeighboursRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(LockNeighboursRow(character_id:))
  }

  "-- Takes the row lock of each character of `$1`, in ascending id, until the transaction ends, so
-- two writes of one pair of neighbours run one after the other whichever way round they name the
-- pair. The statement after it in the transaction sees what the wait let in. The lock is
-- `no key update`, as in lock_character_for_save.sql, but names no account: a player does not
-- hold the other character's. A character that was deleted gives no row.
select character_id
from character
where character_id = any($1::bigint[])
order by character_id
for no key update;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `lock_service_writer` query
/// defined in `./src/genesis_prime/platform/store/sql/lock_service_writer.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LockServiceWriterRow {
  LockServiceWriterRow(epoch: Int)
}

/// The writer row of the service `$1` while its epoch is `$2`, held until the transaction ends
/// so that no settle raises the epoch under the write. No row means a settle came first.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn lock_service_writer(
  db: pog.Connection,
  service: String,
  epoch: Int,
) -> Result(pog.Returned(LockServiceWriterRow), pog.QueryError) {
  let decoder = {
    use epoch <- decode.field(0, decode.int)
    decode.success(LockServiceWriterRow(epoch:))
  }

  "-- The writer row of the service `$1` while its epoch is `$2`, held until the transaction ends
-- so that no settle raises the epoch under the write. No row means a settle came first.
select epoch
from \"character\".service_writer
where service = $1 and epoch = $2
for share;
"
  |> pog.query
  |> pog.parameter(pog.text(service))
  |> pog.parameter(pog.int(epoch))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `mail_changes` query
/// defined in `./src/genesis_prime/platform/store/sql/mail_changes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MailChangesRow {
  MailChangesRow(gone: List(Int), next_in_ms: Int)
}

/// What a list of the mail of the character `$1` says beside the mail itself: the ids in the list
/// `$2`, ascending, that are no longer its due mail, and the milliseconds until the next mail to
/// it is due or one to or from it runs out (-1 when none will). It changes nothing and takes no
/// lock.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn mail_changes(
  db: pog.Connection,
  mail_recipient_id: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(MailChangesRow), pog.QueryError) {
  let decoder = {
    use gone <- decode.field(0, decode.list(decode.int))
    use next_in_ms <- decode.field(1, decode.int)
    decode.success(MailChangesRow(gone:, next_in_ms:))
  }

  "-- What a list of the mail of the character `$1` says beside the mail itself: the ids in the list
-- `$2`, ascending, that are no longer its due mail, and the milliseconds until the next mail to
-- it is due or one to or from it runs out (-1 when none will). It changes nothing and takes no
-- lock.
select
  coalesce((
    select array_agg(held.mail_id order by held.mail_id)
    from unnest($2::bigint[]) as held (mail_id)
    where not exists (
      select 1
      from character_mail as mail
      where mail.mail_id = held.mail_id
        and mail.recipient_id = $1
        and mail.deliver_at <= now()
        and (mail.expires_at is null or mail.expires_at > now())
    )
  ), '{}')::bigint[] as gone,
  coalesce((
    select ceil(extract(epoch from min(moment) - now()) * 1000)
    from (
      select deliver_at as moment
      from character_mail
      where recipient_id = $1 and deliver_at > now()
      union all
      select expires_at
      from character_mail
      where (recipient_id = $1 or sender_id = $1) and expires_at > now()
    ) as moments
  ), -1)::bigint as next_in_ms;
"
  |> pog.query
  |> pog.parameter(pog.int(mail_recipient_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `mark_mail_read` query
/// defined in `./src/genesis_prime/platform/store/sql/mark_mail_read.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MarkMailReadRow {
  MarkMailReadRow(held: Int, mail_ids: List(Int))
}

/// Each due mail of the character `$1` of the account `$2` named in the list `$4` marked read,
/// keeping the moment of one that is read already. It changes only while the character is still
/// held by the login that asks, that is while its `session_epoch` ($3) is still the one that login
/// was told (load_character.sql). Another character's mail and a mail not due change nothing and
/// are not returned. The account's id is in the statement, as for a load.
/// The row it returns says whether the statement found the character (`held`, 0 or 1) and the
/// ids of the mail it found, ascending.
///
/// The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login stored, and its
/// mails are locked by ascending id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn mark_mail_read(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
) -> Result(pog.Returned(MarkMailReadRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use mail_ids <- decode.field(1, decode.list(decode.int))
    decode.success(MarkMailReadRow(held:, mail_ids:))
  }

  "-- Each due mail of the character `$1` of the account `$2` named in the list `$4` marked read,
-- keeping the moment of one that is read already. It changes only while the character is still
-- held by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql). Another character's mail and a mail not due change nothing and
-- are not returned. The account's id is in the statement, as for a load.
-- The row it returns says whether the statement found the character (`held`, 0 or 1) and the
-- ids of the mail it found, ascending.
--
-- The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login stored, and its
-- mails are locked by ascending id.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
marked as (
  update character_mail
  set read_at = coalesce(character_mail.read_at, now())
  where character_mail.recipient_id in (select character_id from allowed)
    and character_mail.mail_id = any($4::bigint[])
    and character_mail.deliver_at <= now()
  returning character_mail.mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select array_agg(mail_id order by mail_id) from marked), '{}')::bigint[] as mail_ids;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `merge_character_items` query
/// defined in `./src/genesis_prime/platform/store/sql/merge_character_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MergeCharacterItemsRow {
  MergeCharacterItemsRow(item_guid: Int)
}

/// Puts `$12` of the stack of the item `$4` onto the stack of the item `$8`, in
/// one statement: the target's count is raised by `$12`, and the source's is
/// lowered by it, or the source is deleted when `$12` is all of it. The source is
/// the item held at `$5` and `$6` with the count `$7`, the target the item held at
/// `$9` and `$10` with the count `$11`, both of the character `$1` of the account
/// `$2`. It changes only while the character is still held by the login that asks,
/// that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql), only when both items are as the request holds them, and
/// only when `$12` is at least 1 and at most `$7`; otherwise it changes nothing and
/// returns no row. The account's id is in the statement, as for a load. The target keeps the
/// earlier of the two moments the items run out (the one that has a moment when only one
/// does). The target keeps the refund of the two stacks only when both hold the same one, or
/// neither does; two different refunds leave the target with none (the rule swaps instead of
/// merging them, so this is the statement's own guard). The rows it returns are the two items it changed: two, or none. Whether the target may hold
/// the sum is the Item2's maxStackCount, which the rule checks.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login
/// stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn merge_character_items(
  db: pog.Connection,
  held_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_item_guid: Int,
  held_location: Int,
  held_bag_index: Int,
  held_stack_count: Int,
  held_item_guid_1: Int,
  held_location_1: Int,
  held_bag_index_1: Int,
  held_stack_count_1: Int,
  source_stack_count: Int,
) -> Result(pog.Returned(MergeCharacterItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MergeCharacterItemsRow(item_guid:))
  }

  "-- Puts `$12` of the stack of the item `$4` onto the stack of the item `$8`, in
-- one statement: the target's count is raised by `$12`, and the source's is
-- lowered by it, or the source is deleted when `$12` is all of it. The source is
-- the item held at `$5` and `$6` with the count `$7`, the target the item held at
-- `$9` and `$10` with the count `$11`, both of the character `$1` of the account
-- `$2`. It changes only while the character is still held by the login that asks,
-- that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only when both items are as the request holds them, and
-- only when `$12` is at least 1 and at most `$7`; otherwise it changes nothing and
-- returns no row. The account's id is in the statement, as for a load. The target keeps the
-- earlier of the two moments the items run out (the one that has a moment when only one
-- does). The target keeps the refund of the two stacks only when both hold the same one, or
-- neither does; two different refunds leave the target with none (the rule swaps instead of
-- merging them, so this is the statement's own guard). The rows it returns are the two items it changed: two, or none. Whether the target may hold
-- the sum is the Item2's maxStackCount, which the rule checks.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login
-- stored.
with matched as (
  select held.item_guid
  from character_item as held
  join character on character.character_id = held.character_id
  where held.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and $12 >= 1
    and $12 <= $7
    and (
      (
        held.item_guid = $4
        and held.location = $5
        and held.bag_index = $6
        and held.stack_count = $7
      ) or (
        held.item_guid = $8
        and held.location = $9
        and held.bag_index = $10
        and held.stack_count = $11
      )
    )
),
raised as (
  update character_item as target
  set stack_count = target.stack_count + $12,
    expires_at_unix_ms = least(target.expires_at_unix_ms, pair.source_expires_at_unix_ms),
    refund_until_unix_ms = case when pair.same_refund then target.refund_until_unix_ms end,
    refund_unit_price = case when pair.same_refund then target.refund_unit_price end,
    refund_currency_type_id = case when pair.same_refund then target.refund_currency_type_id end
  from (
    select
      source.expires_at_unix_ms as source_expires_at_unix_ms,
      (also.refund_until_unix_ms is not distinct from source.refund_until_unix_ms
        and also.refund_unit_price is not distinct from source.refund_unit_price
        and also.refund_currency_type_id is not distinct from source.refund_currency_type_id) as same_refund
    from character_item as source, character_item as also
    where source.item_guid = $4
      and also.item_guid = $8
  ) as pair
  where target.item_guid = $8
    and (select count(*) from matched) = 2
  returning target.item_guid
),
lowered as (
  update character_item as source
  set stack_count = source.stack_count - $12
  where source.item_guid = $4
    and source.stack_count > $12
    and (select count(*) from matched) = 2
  returning source.item_guid
),
removed as (
  delete from character_item as source
  where source.item_guid = $4
    and source.stack_count = $12
    and (select count(*) from matched) = 2
  returning source.item_guid
)
select item_guid from raised
union all
select item_guid from lowered
union all
select item_guid from removed;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_item_guid))
  |> pog.parameter(pog.int(held_location))
  |> pog.parameter(pog.int(held_bag_index))
  |> pog.parameter(pog.int(held_stack_count))
  |> pog.parameter(pog.int(held_item_guid_1))
  |> pog.parameter(pog.int(held_location_1))
  |> pog.parameter(pog.int(held_bag_index_1))
  |> pog.parameter(pog.int(held_stack_count_1))
  |> pog.parameter(pog.int(source_stack_count))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_auction_item_to_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/move_auction_item_to_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveAuctionItemToMailRow {
  MoveAuctionItemToMailRow(item_guid: Int)
}

/// The auction `$1` is deleted and its item becomes the one item of the mail `$2`, under its
/// guid and with its own random-stat word, charges, flags and lost durability.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_auction_item_to_mail(
  db: pog.Connection,
  auction_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(MoveAuctionItemToMailRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MoveAuctionItemToMailRow(item_guid:))
  }

  "-- The auction `$1` is deleted and its item becomes the one item of the mail `$2`, under its
-- guid and with its own random-stat word, charges, flags and lost durability.
with ended as (
  delete from market_auction
  where auction_id = $1
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost)
select item_guid, $2, 0, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
from ended
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(auction_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_character_items` query
/// defined in `./src/genesis_prime/platform/store/sql/move_character_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveCharacterItemsRow {
  MoveCharacterItemsRow(item_guid: Int)
}

/// Moves held items to other places, all or none, in one statement: the moves are
/// the lists $4 to $10 at the same position (an item's guid, the location and bag
/// index it is held at, the location and bag index it goes to, the flag bits the move
/// sets in the item's flags byte, the points of durability the item has lost). A move only ever
/// adds bits: the byte after it is the byte before OR the bits. The loss is the one the
/// character holds: a death's wear reaches the row by the next place save, which writes only
/// items worn or in the bags, and a mail, a trade and a bank copy the row. It moves only
/// while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql),
/// and only when every item is at the place its move leaves; otherwise it changes
/// nothing and returns no row, the bits included. The account's id ($2) is in the statement, as for a
/// load. The rows it returns are the items it moved: as many as the moves, or none.
///
/// The places are swapped by one update under the table's deferrable unique key
/// `character_item_one_per_slot`, which is checked at the statement's end, so two
/// items that trade places pass it together. A place a check of the table refuses
/// breaks that check and nothing is moved. The statement runs after
/// lock_character_for_save.sql in one transaction, so it waits for a login that
/// is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_character_items(
  db: pog.Connection,
  held_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
) -> Result(pog.Returned(MoveCharacterItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MoveCharacterItemsRow(item_guid:))
  }

  "-- Moves held items to other places, all or none, in one statement: the moves are
-- the lists $4 to $10 at the same position (an item's guid, the location and bag
-- index it is held at, the location and bag index it goes to, the flag bits the move
-- sets in the item's flags byte, the points of durability the item has lost). A move only ever
-- adds bits: the byte after it is the byte before OR the bits. The loss is the one the
-- character holds: a death's wear reaches the row by the next place save, which writes only
-- items worn or in the bags, and a mail, a trade and a bank copy the row. It moves only
-- while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql),
-- and only when every item is at the place its move leaves; otherwise it changes
-- nothing and returns no row, the bits included. The account's id ($2) is in the statement, as for a
-- load. The rows it returns are the items it moved: as many as the moves, or none.
--
-- The places are swapped by one update under the table's deferrable unique key
-- `character_item_one_per_slot`, which is checked at the statement's end, so two
-- items that trade places pass it together. A place a check of the table refuses
-- breaks that check and nothing is moved. The statement runs after
-- lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with incoming as (
  select *
  from unnest($4::bigint[], $5::int[], $6::int[], $7::int[], $8::int[], $9::int[], $10::int[])
    as move (item_guid, from_location, from_index, to_location, to_index, flags_set, durability_lost)
),
matched as (
  select held.item_guid, incoming.to_location, incoming.to_index, incoming.flags_set,
    incoming.durability_lost
  from incoming
  join character_item as held on held.item_guid = incoming.item_guid
  join character on character.character_id = held.character_id
  where held.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and held.location = incoming.from_location
    and held.bag_index = incoming.from_index
)
update character_item as held
set location = matched.to_location::smallint,
  bag_index = matched.to_index,
  item_flags = (held.item_flags | matched.flags_set)::smallint,
  durability_lost = matched.durability_lost::smallint
from matched
where held.item_guid = matched.item_guid
  and (select count(*) from matched) = (select count(*) from incoming)
returning held.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Moves the end of each rented mount of the character `$1` on by the time the player was away:
/// from the last save, the Unix millisecond `$2`, or from the last load that moved it when no
/// save came after that one, to the load's, `$3`. A mount rented after the last save gets the
/// time since that save as well, which only a stay that ended without a save leaves.
///
/// The statement runs on the transaction of a load, after load_character.sql took the
/// character's row and before end_character_rentals.sql.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_character_rentals(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
  arg_3: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Moves the end of each rented mount of the character `$1` on by the time the player was away:
-- from the last save, the Unix millisecond `$2`, or from the last load that moved it when no
-- save came after that one, to the load's, `$3`. A mount rented after the last save gets the
-- time since that save as well, which only a stay that ended without a save leaves.
--
-- The statement runs on the transaction of a load, after load_character.sql took the
-- character's row and before end_character_rentals.sql.
update character_collected_spell
set
  ends_at_unix_ms = ends_at_unix_ms
    + greatest(0, $3::bigint - greatest($2::bigint, coalesce(end_moved_at_unix_ms, 0))),
  end_moved_at_unix_ms = $3::bigint
where character_id = $1
  and ends_at_unix_ms is not null;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_craft_marker` query
/// defined in `./src/genesis_prime/platform/store/sql/move_craft_marker.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveCraftMarkerRow {
  MoveCraftMarkerRow(additive_count: Int)
}

/// One additive added to the grid craft `$4` of the character `$1` of the account `$2`: the
/// marker lies at `$6`, `$7` and the additive count goes up by one. It changes only while the
/// character is still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql), and only while the character's craft
/// is the one named and holds exactly `$5` additives; otherwise it changes nothing and returns
/// no row. The row it returns holds the additive count after.
///
/// The statement runs after lock_character_for_save.sql and set_currency.sql in one transaction,
/// so the credits leave with it or not at all.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_craft_marker(
  db: pog.Connection,
  craft_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  craft_id: Int,
  craft_additive_count: Int,
  arg_6: Float,
  arg_7: Float,
) -> Result(pog.Returned(MoveCraftMarkerRow), pog.QueryError) {
  let decoder = {
    use additive_count <- decode.field(0, decode.int)
    decode.success(MoveCraftMarkerRow(additive_count:))
  }

  "-- One additive added to the grid craft `$4` of the character `$1` of the account `$2`: the
-- marker lies at `$6`, `$7` and the additive count goes up by one. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only while the character's craft
-- is the one named and holds exactly `$5` additives; otherwise it changes nothing and returns
-- no row. The row it returns holds the additive count after.
--
-- The statement runs after lock_character_for_save.sql and set_currency.sql in one transaction,
-- so the credits leave with it or not at all.
update character_current_craft as craft
set marker_x = $6,
    marker_y = $7,
    additive_count = craft.additive_count + 1
from character
where craft.character_id = $1
  and craft.craft_id = $4
  and craft.additive_count = $5
  and character.character_id = craft.character_id
  and character.account_id = $2
  and character.session_epoch = $3
returning craft.additive_count;
"
  |> pog.query
  |> pog.parameter(pog.int(craft_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(craft_id))
  |> pog.parameter(pog.int(craft_additive_count))
  |> pog.parameter(pog.float(arg_6))
  |> pog.parameter(pog.float(arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_from_satchel` query
/// defined in `./src/genesis_prime/platform/store/sql/move_from_satchel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveFromSatchelRow {
  MoveFromSatchelRow(
    amount: Int,
    item_guid: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
    refund_until_unix_ms: Option(Int),
    refund_unit_price: Option(Int),
    refund_currency_type_id: Option(Int),
  )
}

/// A move of material out of the supply satchel of the character `$1` of the account `$2` into
/// the bags, all or none, in one statement: the satchel's count of the material `$4` is set to
/// `$6`, each stack of the lists `$8` to `$10` at the same position (an item's guid, the count it
/// is held with, the count it holds after) is raised, and a stack of the Item2 `$7` is inserted
/// at each place of the lists `$11` to `$20` (a location, a bag index, a count, the item's
/// random-stat word, its charges, its flags byte, the Unix milliseconds it runs out, -1 for
/// never, and the moment its refund window ends, the price of one item and that price's
/// currency type, each -1 for a stack with no refund). It changes only while the character is
/// still held by the login that asks, that is while its `session_epoch` ($3) is still the one
/// that login was told (load_character.sql), only while the satchel holds exactly `$5` of the
/// material (no row is 0), and only when each stack to raise is the character's, of the Item2
/// `$7`, with the count it is held with; otherwise it changes nothing and returns no row. A
/// place that holds an item breaks the table's `character_item_one_per_slot` at the statement's
/// end and the statement changes nothing, the satchel and the raised stacks included. Whether a
/// stack may hold its new count is the Item2's maxStackCount, which the rule checks.
///
/// The rows it returns are one for each stack made, each with the satchel's count after the move
/// and the word, charges, flags byte, moment it runs out and refund it was made with; one row
/// with no stack when none is made. The statement runs after lock_character_for_save.sql in one
/// transaction, so it waits for a login that is raising the epoch and then reads the epoch that
/// login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_from_satchel(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_material_id: Int,
  arg_5: Int,
  arg_6: Int,
  held_item2_id: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
) -> Result(pog.Returned(MoveFromSatchelRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use location <- decode.field(2, decode.optional(decode.int))
    use bag_index <- decode.field(3, decode.optional(decode.int))
    use stack_count <- decode.field(4, decode.optional(decode.int))
    use random_stats <- decode.field(5, decode.optional(decode.int))
    use charges <- decode.field(6, decode.optional(decode.int))
    use item_flags <- decode.field(7, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(8, decode.optional(decode.int))
    use refund_until_unix_ms <- decode.field(9, decode.optional(decode.int))
    use refund_unit_price <- decode.field(10, decode.optional(decode.int))
    use refund_currency_type_id <- decode.field(11, decode.optional(decode.int))
    decode.success(MoveFromSatchelRow(
      amount:,
      item_guid:,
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
    ))
  }

  "-- A move of material out of the supply satchel of the character `$1` of the account `$2` into
-- the bags, all or none, in one statement: the satchel's count of the material `$4` is set to
-- `$6`, each stack of the lists `$8` to `$10` at the same position (an item's guid, the count it
-- is held with, the count it holds after) is raised, and a stack of the Item2 `$7` is inserted
-- at each place of the lists `$11` to `$20` (a location, a bag index, a count, the item's
-- random-stat word, its charges, its flags byte, the Unix milliseconds it runs out, -1 for
-- never, and the moment its refund window ends, the price of one item and that price's
-- currency type, each -1 for a stack with no refund). It changes only while the character is
-- still held by the login that asks, that is while its `session_epoch` ($3) is still the one
-- that login was told (load_character.sql), only while the satchel holds exactly `$5` of the
-- material (no row is 0), and only when each stack to raise is the character's, of the Item2
-- `$7`, with the count it is held with; otherwise it changes nothing and returns no row. A
-- place that holds an item breaks the table's `character_item_one_per_slot` at the statement's
-- end and the statement changes nothing, the satchel and the raised stacks included. Whether a
-- stack may hold its new count is the Item2's maxStackCount, which the rule checks.
--
-- The rows it returns are one for each stack made, each with the satchel's count after the move
-- and the word, charges, flags byte, moment it runs out and refund it was made with; one row
-- with no stack when none is made. The statement runs after lock_character_for_save.sql in one
-- transaction, so it waits for a login that is raising the epoch and then reads the epoch that
-- login stored.
with grown as (
  select grow.item_guid, grow.held_count, grow.new_count
  from unnest($8::bigint[], $9::int[], $10::int[])
    as grow (item_guid, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.count
      from character_supply_satchel as held
      where held.character_id = $1
        and held.material_id = $4
    ), 0) = $5
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = $7
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning count
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id)
  select $1, $7, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1), nullif(new_stack.refund_until_unix_ms, -1), nullif(new_stack.refund_unit_price, -1), nullif(new_stack.refund_currency_type_id, -1)
  from unnest($11::int[], $12::int[], $13::int[], $14::bigint[], $15::int[], $16::int[], $17::bigint[], $18::bigint[], $19::int[], $20::int[])
    as new_stack (location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id)
  where exists (select 1 from allowed)
  returning item_guid, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id
)
select
  satchel.count as amount,
  made.item_guid,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  made.refund_until_unix_ms,
  made.refund_unit_price,
  made.refund_currency_type_id
from satchel
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_material_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_guild_bank_items_to_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/move_guild_bank_items_to_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveGuildBankItemsToMailRow {
  MoveGuildBankItemsToMailRow(item_guid: Int)
}

/// Moves the items of the list `$2` of the bank of the guild `$1` into the mail `$3`, each at its
/// position in the list counted from 0, under its guid and with its own random-stat word,
/// charges, flags and lost durability.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_guild_bank_items_to_mail(
  db: pog.Connection,
  guild_id: Int,
  arg_2: List(Int),
  arg_3: Int,
) -> Result(pog.Returned(MoveGuildBankItemsToMailRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MoveGuildBankItemsToMailRow(item_guid:))
  }

  "-- Moves the items of the list `$2` of the bank of the guild `$1` into the mail `$3`, each at its
-- position in the list counted from 0, under its guid and with its own random-stat word,
-- charges, flags and lost durability.
with left_bank as (
  delete from \"character\".guild_bank_item
  where guild_id = $1 and item_guid = any($2::bigint[])
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges,
  item_flags, durability_lost)
select item_guid, $3, (array_position($2::bigint[], item_guid) - 1)::smallint, item2_id,
  stack_count, random_stats, charges, item_flags, durability_lost
from left_bank
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_guild_money` query
/// defined in `./src/genesis_prime/platform/store/sql/move_guild_money.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveGuildMoneyRow {
  MoveGuildMoneyRow(bank_money: Int)
}

/// The money in the bank of the guild `$1` moves by `$2` credits, below 0 taking out; the
/// column's check refuses a sum below 0. It returns the money left.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_guild_money(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(MoveGuildMoneyRow), pog.QueryError) {
  let decoder = {
    use bank_money <- decode.field(0, decode.int)
    decode.success(MoveGuildMoneyRow(bank_money:))
  }

  "-- The money in the bank of the guild `$1` moves by `$2` credits, below 0 taking out; the
-- column's check refuses a sum below 0. It returns the money left.
update \"character\".guild
set bank_money = bank_money + $2
where guild_id = $1
returning bank_money;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_items_to_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/move_items_to_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveItemsToMailRow {
  MoveItemsToMailRow(item_guid: Int)
}

/// Moves items of the character `$1` into the mail `$2`: each item of the lists `$3` to `$7` at the
/// same position (its guid, bag index, Item2, count and flags byte) that is still in the bags as
/// named and has no moment it runs out leaves the character's rows and becomes a row of the mail
/// under its guid, with its own random-stat word and charges, at the list's position counted from 0.
/// A refund is not kept. Bit 3 of the flags is not compared: the end of a refund sets it in
/// memory alone (item_refund `closed_at`), and the row moves with the flags it has. It returns the
/// guid of each item moved: fewer than were named means one was not as the request holds it, and the
/// transaction is then rolled back.
///
/// It runs after send_mail.sql in the send's transaction, under the character's row lock, which
/// every write of its items takes.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_items_to_mail(
  db: pog.Connection,
  held_character_id: Int,
  arg_2: Int,
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
) -> Result(pog.Returned(MoveItemsToMailRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MoveItemsToMailRow(item_guid:))
  }

  "-- Moves items of the character `$1` into the mail `$2`: each item of the lists `$3` to `$7` at the
-- same position (its guid, bag index, Item2, count and flags byte) that is still in the bags as
-- named and has no moment it runs out leaves the character's rows and becomes a row of the mail
-- under its guid, with its own random-stat word and charges, at the list's position counted from 0.
-- A refund is not kept. Bit 3 of the flags is not compared: the end of a refund sets it in
-- memory alone (item_refund `closed_at`), and the row moves with the flags it has. It returns the
-- guid of each item moved: fewer than were named means one was not as the request holds it, and the
-- transaction is then rolled back.
--
-- It runs after send_mail.sql in the send's transaction, under the character's row lock, which
-- every write of its items takes.
with named as (
  select item.item_guid, item.bag_index, item.item2_id, item.stack_count, item.item_flags,
    (item.ordinality - 1)::smallint as position
  from unnest($3::bigint[], $4::int[], $5::int[], $6::int[], $7::int[])
    with ordinality as item (item_guid, bag_index, item2_id, stack_count, item_flags, ordinality)
),
left_bags as (
  delete from character_item as held
  using named
  where held.item_guid = named.item_guid
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = named.bag_index
    and held.item2_id = named.item2_id
    and held.stack_count = named.stack_count
    and (held.item_flags | 8) = (named.item_flags | 8)
    and held.expires_at_unix_ms is null
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost, named.position
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost)
select item_guid, $2, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
from left_bags
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `move_to_satchel` query
/// defined in `./src/genesis_prime/platform/store/sql/move_to_satchel.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type MoveToSatchelRow {
  MoveToSatchelRow(item_guid: Int)
}

/// A move of `$8` items of the stack `$4` of the character `$1` of the account `$2` into the
/// supply satchel, all or none, in one statement: the stack's count is lowered by `$8` (the row is
/// deleted when none is left), and the satchel's count of the material `$9` is set to `$11`
/// (the row is made when the satchel held none). It changes only while the character is still held
/// by the login that asks, that is while its `session_epoch` ($3) is still the one that login
/// was told (load_character.sql), only while the stack is as the request holds it, at the place
/// `$5` and `$6` with the count `$7`, only while `$8` is at least 1 and at most `$7`, and only
/// while the satchel holds exactly `$10` of the material (no row is 0); otherwise it changes
/// nothing and returns no row. A count or a material the satchel table's checks refuse breaks
/// them at the statement's end and the statement changes nothing. The account's id is in the
/// statement, as for a load. The row it returns is the stack moved from.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn move_to_satchel(
  db: pog.Connection,
  item_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  item_guid: Int,
  item_location: Int,
  item_bag_index: Int,
  item_stack_count: Int,
  arg_8: Int,
  held_material_id: Int,
  arg_10: Int,
  arg_11: Int,
) -> Result(pog.Returned(MoveToSatchelRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(MoveToSatchelRow(item_guid:))
  }

  "-- A move of `$8` items of the stack `$4` of the character `$1` of the account `$2` into the
-- supply satchel, all or none, in one statement: the stack's count is lowered by `$8` (the row is
-- deleted when none is left), and the satchel's count of the material `$9` is set to `$11`
-- (the row is made when the satchel held none). It changes only while the character is still held
-- by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql), only while the stack is as the request holds it, at the place
-- `$5` and `$6` with the count `$7`, only while `$8` is at least 1 and at most `$7`, and only
-- while the satchel holds exactly `$10` of the material (no row is 0); otherwise it changes
-- nothing and returns no row. A count or a material the satchel table's checks refuse breaks
-- them at the statement's end and the statement changes nothing. The account's id is in the
-- statement, as for a load. The row it returns is the stack moved from.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select item.item_guid
  from character_item as item
  join character on character.character_id = item.character_id
  where item.item_guid = $4
    and item.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and item.location = $5
    and item.bag_index = $6
    and item.stack_count = $7
    and $8 >= 1
    and $8 <= $7
    and coalesce((
      select held.count
      from character_supply_satchel as held
      where held.character_id = $1
        and held.material_id = $9
    ), 0) = $10
),
lowered as (
  update character_item as item
  set stack_count = item.stack_count - $8
  from allowed
  where item.item_guid = allowed.item_guid
    and $7 > $8
  returning item.item_guid
),
deleted as (
  delete from character_item as item
  using allowed
  where item.item_guid = allowed.item_guid
    and $7 = $8
  returning item.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, $9, $11
  from allowed
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
)
select allowed.item_guid
from allowed
join satchel on true;
"
  |> pog.query
  |> pog.parameter(pog.int(item_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(item_location))
  |> pog.parameter(pog.int(item_bag_index))
  |> pog.parameter(pog.int(item_stack_count))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(held_material_id))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `open_bag` query
/// defined in `./src/genesis_prime/platform/store/sql/open_bag.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type OpenBagRow {
  OpenBagRow(
    character_id: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
  )
}

/// A loot bag opened or an item salvaged for the character `$1` of the account `$2`, all or none,
/// in one statement: the bag's stack (the item `$4`, at the place `$5` and `$6`, held with the
/// count `$7`) is deleted when `$8` is 0 and else set to the count `$8`; each stack of the lists
/// `$9` to `$12` at the same position (an item's guid, its Item2, the count it is held with, the
/// count it holds after) is raised, and a stack is inserted for each position of the lists `$13`
/// to `$20` (an Item2, a location, a bag index, a count, the item's random-stat word, its charges,
/// its flags byte and the Unix milliseconds it runs out, -1 for never). It changes only while the
/// character is still held by the login that asks, that is while its `session_epoch` ($3) is still
/// the one that login was told (load_character.sql), only while the bag's row and each stack to
/// raise are the character's and as the request holds them (a stack to raise is of its listed
/// Item2); otherwise it changes nothing and returns no row.
///
/// The rows it returns are one for each stack made, in the order listed, each with its Item2,
/// place, count, word, charges, flags byte and the moment it runs out; one row with no stack when
/// none is made. A place that holds an item after the statement's changes (the bag's own place is
/// free when the bag is deleted) breaks the table's `character_item_one_per_slot` at the
/// statement's end and the statement changes nothing. Whether a stack may hold its new count is
/// the Item2's maxStackCount, which the rule checks. The statement runs after
/// lock_character_for_save.sql in one transaction, so it waits for a login that is raising the
/// epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn open_bag(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  bag_item_guid: Int,
  bag_location: Int,
  bag_index: Int,
  bag_stack_count: Int,
  stack_count: Int,
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Int),
) -> Result(pog.Returned(OpenBagRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use item2_id <- decode.field(2, decode.optional(decode.int))
    use location <- decode.field(3, decode.optional(decode.int))
    use bag_index <- decode.field(4, decode.optional(decode.int))
    use stack_count <- decode.field(5, decode.optional(decode.int))
    use random_stats <- decode.field(6, decode.optional(decode.int))
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    decode.success(OpenBagRow(
      character_id:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
    ))
  }

  "-- A loot bag opened or an item salvaged for the character `$1` of the account `$2`, all or none,
-- in one statement: the bag's stack (the item `$4`, at the place `$5` and `$6`, held with the
-- count `$7`) is deleted when `$8` is 0 and else set to the count `$8`; each stack of the lists
-- `$9` to `$12` at the same position (an item's guid, its Item2, the count it is held with, the
-- count it holds after) is raised, and a stack is inserted for each position of the lists `$13`
-- to `$20` (an Item2, a location, a bag index, a count, the item's random-stat word, its charges,
-- its flags byte and the Unix milliseconds it runs out, -1 for never). It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is still
-- the one that login was told (load_character.sql), only while the bag's row and each stack to
-- raise are the character's and as the request holds them (a stack to raise is of its listed
-- Item2); otherwise it changes nothing and returns no row.
--
-- The rows it returns are one for each stack made, in the order listed, each with its Item2,
-- place, count, word, charges, flags byte and the moment it runs out; one row with no stack when
-- none is made. A place that holds an item after the statement's changes (the bag's own place is
-- free when the bag is deleted) breaks the table's `character_item_one_per_slot` at the
-- statement's end and the statement changes nothing. Whether a stack may hold its new count is
-- the Item2's maxStackCount, which the rule checks. The statement runs after
-- lock_character_for_save.sql in one transaction, so it waits for a login that is raising the
-- epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($9::bigint[], $10::int[], $11::int[], $12::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and $8 >= 0
    and exists (
      select 1
      from character_item as bag
      where bag.item_guid = $4
        and bag.character_id = $1
        and bag.location = $5
        and bag.bag_index = $6
        and bag.stack_count = $7
    )
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
removed as (
  delete from character_item as bag
  where bag.item_guid = $4
    and bag.character_id = $1
    and $8 = 0
    and exists (select 1 from allowed)
  returning bag.item_guid
),
lowered as (
  update character_item as bag
  set stack_count = $8
  where bag.item_guid = $4
    and bag.character_id = $1
    and $8 > 0
    and exists (select 1 from allowed)
  returning bag.item_guid
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($13::int[], $14::int[], $15::int[], $16::int[], $17::bigint[], $18::int[], $19::int[], $20::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  allowed.character_id,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from allowed
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(bag_item_guid))
  |> pog.parameter(pog.int(bag_location))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.int(bag_stack_count))
  |> pog.parameter(pog.int(stack_count))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_20))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `open_character_action_sets` query
/// defined in `./src/genesis_prime/platform/store/sql/open_character_action_sets.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type OpenCharacterActionSetsRow {
  OpenCharacterActionSetsRow(action_set: Int)
}

/// Stores the action sets `$2` (0 to 3) as open for the character `$1`, in the same transaction
/// as the spend of the item that opened them, after the spend statement (spend_character_item.sql
/// or delete_character_item.sql) matched: the caller runs it only then, so the item's change and
/// the open set are saved together or not at all. A set the character holds already is kept (on
/// conflict do nothing), so a retry or a second item is safe. A number the table's check refuses
/// (character_action_set_unlock_set_is_one_of_four) raises, which rolls the whole transaction
/// back, the spend with it. The rows it returns are the sets it stored.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch; the spend statement before it has already checked the epoch.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn open_character_action_sets(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(OpenCharacterActionSetsRow), pog.QueryError) {
  let decoder = {
    use action_set <- decode.field(0, decode.int)
    decode.success(OpenCharacterActionSetsRow(action_set:))
  }

  "-- Stores the action sets `$2` (0 to 3) as open for the character `$1`, in the same transaction
-- as the spend of the item that opened them, after the spend statement (spend_character_item.sql
-- or delete_character_item.sql) matched: the caller runs it only then, so the item's change and
-- the open set are saved together or not at all. A set the character holds already is kept (on
-- conflict do nothing), so a retry or a second item is safe. A number the table's check refuses
-- (character_action_set_unlock_set_is_one_of_four) raises, which rolls the whole transaction
-- back, the spend with it. The rows it returns are the sets it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the spend statement before it has already checked the epoch.
insert into character_action_set_unlock (character_id, action_set)
select $1, opened
from unnest($2::int[]) as opened
on conflict do nothing
returning action_set;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `pay_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/pay_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type PayMailRow {
  PayMailRow(sender_id: Int)
}

/// Makes the mail `$4` of the character `$1` of the account `$2` paid: it then asks nothing for its
/// goods, is read, keeping the moment of one that is read already, not returnable and never runs
/// out. It changes only while the character is still held by the login that asks, that is while
/// its `session_epoch` ($3) is still the one that login was told (load_character.sql), and only when
/// the mail is the character's, is due, has not run out and asks exactly `$5`, above 0. The row it
/// returns holds the sender's id, 0 for a sender that was deleted; no row means the mail is not so.
///
/// The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
/// in one transaction; set_currency.sql takes the price from the purse and send_payment_mail.sql
/// gives it to the sender after it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn pay_mail(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_mail_mail_id: Int,
  character_mail_cod_credits: Int,
) -> Result(pog.Returned(PayMailRow), pog.QueryError) {
  let decoder = {
    use sender_id <- decode.field(0, decode.int)
    decode.success(PayMailRow(sender_id:))
  }

  "-- Makes the mail `$4` of the character `$1` of the account `$2` paid: it then asks nothing for its
-- goods, is read, keeping the moment of one that is read already, not returnable and never runs
-- out. It changes only while the character is still held by the login that asks, that is while
-- its `session_epoch` ($3) is still the one that login was told (load_character.sql), and only when
-- the mail is the character's, is due, has not run out and asks exactly `$5`, above 0. The row it
-- returns holds the sender's id, 0 for a sender that was deleted; no row means the mail is not so.
--
-- The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
-- in one transaction; set_currency.sql takes the price from the purse and send_payment_mail.sql
-- gives it to the sender after it.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
)
update character_mail
set cod_credits = 0,
    returnable = false,
    expires_at = null,
    read_at = coalesce(character_mail.read_at, now())
where character_mail.mail_id = $4
  and character_mail.recipient_id in (select character_id from allowed)
  and character_mail.deliver_at <= now()
  and (character_mail.expires_at is null or character_mail.expires_at > now())
  and character_mail.cod_credits = $5
  and $5::bigint > 0
returning coalesce(character_mail.sender_id, 0)::bigint as sender_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_mail_mail_id))
  |> pog.parameter(pog.int(character_mail_cod_credits))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `place_guild_bank_items` query
/// defined in `./src/genesis_prime/platform/store/sql/place_guild_bank_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type PlaceGuildBankItemsRow {
  PlaceGuildBankItemsRow(item_guid: Int)
}

/// Puts each item of the list `$2` of the bank of the guild `$1` in the tab and the slot at the
/// same position of the lists `$3` and `$4`. The slots are unique at the statement's end, so one
/// statement swaps two items; a slot that another item holds breaks
/// `guild_bank_item_one_in_a_slot` and the statement changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn place_guild_bank_items(
  db: pog.Connection,
  held_guild_id: Int,
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
) -> Result(pog.Returned(PlaceGuildBankItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(PlaceGuildBankItemsRow(item_guid:))
  }

  "-- Puts each item of the list `$2` of the bank of the guild `$1` in the tab and the slot at the
-- same position of the lists `$3` and `$4`. The slots are unique at the statement's end, so one
-- statement swaps two items; a slot that another item holds breaks
-- `guild_bank_item_one_in_a_slot` and the statement changes nothing.
update \"character\".guild_bank_item as held
set tab = placed.tab::smallint, slot = placed.slot::smallint
from unnest($2::bigint[], $3::int[], $4::int[]) as placed (item_guid, tab, slot)
where held.guild_id = $1 and held.item_guid = placed.item_guid
returning held.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(held_guild_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `post_market_auction` query
/// defined in `./src/genesis_prime/platform/store/sql/post_market_auction.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type PostMarketAuctionRow {
  PostMarketAuctionRow(auction_id: Int)
}

/// Lists a stack of the character `$1` of the account `$2` for auction, all or none, in one
/// statement: the stack leaves the character's rows, the purse of the currency type `$4` goes
/// from `$5` to `$6`, and the auction is made from the stack that left, under its guid. The
/// stack is the item `$7` in the bag index `$8` holding Item2 `$9`, `$10` of them, the
/// random-stat word `$11`, the flags byte `$12` and `$29` points of durability lost, with no
/// moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql). `$13` is
/// the minimum bid, `$14` the buyout and `$15` how many seconds the auction lasts. `$16` to `$28`
/// are what a search reads of the item. It changes only while the login of the session epoch `$3`
/// holds the character, which holds exactly `$5` of the currency (a missing row being 0);
/// otherwise it changes nothing and returns no row.
///
/// The statement runs after lock_character_for_save.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn post_market_auction(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  held_item_guid: Int,
  held_bag_index: Int,
  held_item2_id: Int,
  held_stack_count: Int,
  held_random_stats: Int,
  arg_12: Int,
  arg_13: Int,
  arg_14: Int,
  arg_15: Int,
  arg_16: Int,
  arg_17: Int,
  arg_18: Int,
  arg_19: Int,
  arg_20: Int,
  arg_21: Int,
  arg_22: Int,
  arg_23: Int,
  arg_24: Int,
  arg_25: Int,
  arg_26: List(Int),
  arg_27: List(Int),
  arg_28: List(Float),
  held_durability_lost: Int,
) -> Result(pog.Returned(PostMarketAuctionRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    decode.success(PostMarketAuctionRow(auction_id:))
  }

  "-- Lists a stack of the character `$1` of the account `$2` for auction, all or none, in one
-- statement: the stack leaves the character's rows, the purse of the currency type `$4` goes
-- from `$5` to `$6`, and the auction is made from the stack that left, under its guid. The
-- stack is the item `$7` in the bag index `$8` holding Item2 `$9`, `$10` of them, the
-- random-stat word `$11`, the flags byte `$12` and `$29` points of durability lost, with no
-- moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql). `$13` is
-- the minimum bid, `$14` the buyout and `$15` how many seconds the auction lasts. `$16` to `$28`
-- are what a search reads of the item. It changes only while the login of the session epoch `$3`
-- holds the character, which holds exactly `$5` of the currency (a missing row being 0);
-- otherwise it changes nothing and returns no row.
--
-- The statement runs after lock_character_for_save.sql in one transaction.
with paid as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
),
left_bags as (
  delete from character_item as held
  where held.item_guid = $7
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $8
    and held.item2_id = $9
    and held.stack_count = $10
    and held.random_stats = $11
    and (held.item_flags | 8) = ($12::int | 8)
    and held.durability_lost = $29
    and held.expires_at_unix_ms is null
    and exists (select 1 from paid)
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost
),
purse as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, $4, $6
  from left_bags
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
)
insert into market_auction (seller_id, min_bid, buyout, ends_at, item_guid, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost, family, category, item_type, quality, item_level, race_mask,
  class_mask, faction_id, required_level, proficiency_mask, rune_types, property_ids,
  property_values)
select $1, $13, $14, now() + $15::bigint * interval '1 second', item_guid, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost, $16, $17, $18, $19, $20, $21, $22, $23, $24, $25,
  $26::smallint[], $27::int[], $28::real[]
from left_bags
returning auction_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(held_item_guid))
  |> pog.parameter(pog.int(held_bag_index))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.int(held_stack_count))
  |> pog.parameter(pog.int(held_random_stats))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.parameter(pog.int(arg_14))
  |> pog.parameter(pog.int(arg_15))
  |> pog.parameter(pog.int(arg_16))
  |> pog.parameter(pog.int(arg_17))
  |> pog.parameter(pog.int(arg_18))
  |> pog.parameter(pog.int(arg_19))
  |> pog.parameter(pog.int(arg_20))
  |> pog.parameter(pog.int(arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.parameter(pog.int(arg_23))
  |> pog.parameter(pog.int(arg_24))
  |> pog.parameter(pog.int(arg_25))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_26))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_27))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_28))
  |> pog.parameter(pog.int(held_durability_lost))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `promote_chat_owner` query
/// defined in `./src/genesis_prime/platform/store/sql/promote_chat_owner.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type PromoteChatOwnerRow {
  PromoteChatOwnerRow(character_id: Int)
}

/// The second half of passing a channel's ownership: the member `$2` of the channel `$1` becomes its
/// owner and no longer a moderator, as an owner is never one. It gives the member's id, one row
/// when the member is in the channel and none otherwise. It runs after change_chat_channel.sql
/// (action 1) answered 0, in the same transaction, when the channel has no owner.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn promote_chat_owner(
  db: pog.Connection,
  channel_id: Int,
  character_id: Int,
) -> Result(pog.Returned(PromoteChatOwnerRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(PromoteChatOwnerRow(character_id:))
  }

  "-- The second half of passing a channel's ownership: the member `$2` of the channel `$1` becomes its
-- owner and no longer a moderator, as an owner is never one. It gives the member's id, one row
-- when the member is in the channel and none otherwise. It runs after change_chat_channel.sql
-- (action 1) answered 0, in the same transaction, when the channel has no owner.
update character_chat_member
set is_owner = true, is_moderator = false
where channel_id = $1 and character_id = $2
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(channel_id))
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `raise_service_writer_epoch` query
/// defined in `./src/genesis_prime/platform/store/sql/raise_service_writer_epoch.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RaiseServiceWriterEpochRow {
  RaiseServiceWriterEpochRow(epoch: Int)
}

/// Raises the writer epoch of the service `$1` and returns it. A write that was asked before
/// this and names the older epoch changes nothing, and this statement waits for one that holds
/// the row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn raise_service_writer_epoch(
  db: pog.Connection,
  service: String,
) -> Result(pog.Returned(RaiseServiceWriterEpochRow), pog.QueryError) {
  let decoder = {
    use epoch <- decode.field(0, decode.int)
    decode.success(RaiseServiceWriterEpochRow(epoch:))
  }

  "-- Raises the writer epoch of the service `$1` and returns it. A write that was asked before
-- this and names the older epoch changes nothing, and this statement waits for one that holds
-- the row.
update \"character\".service_writer
set epoch = epoch + 1
where service = $1
returning epoch;
"
  |> pog.query
  |> pog.parameter(pog.text(service))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `read_character_epoch` query
/// defined in `./src/genesis_prime/platform/store/sql/read_character_epoch.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ReadCharacterEpochRow {
  ReadCharacterEpochRow(session_epoch: Int)
}

/// The `session_epoch` the character `$1` of the account `$2` holds: the login that is its
/// current one. A plain read by primary key that changes nothing; a save that reads it after
/// lock_character_for_save.sql in one transaction reads the epoch that statement waited for. No row
/// means no such character for the account.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn read_character_epoch(
  db: pog.Connection,
  character_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(ReadCharacterEpochRow), pog.QueryError) {
  let decoder = {
    use session_epoch <- decode.field(0, decode.int)
    decode.success(ReadCharacterEpochRow(session_epoch:))
  }

  "-- The `session_epoch` the character `$1` of the account `$2` holds: the login that is its
-- current one. A plain read by primary key that changes nothing; a save that reads it after
-- lock_character_for_save.sql in one transaction reads the epoch that statement waited for. No row
-- means no such character for the account.
select session_epoch
from character
where character_id = $1 and account_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `read_character_info` query
/// defined in `./src/genesis_prime/platform/store/sql/read_character_info.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ReadCharacterInfoRow {
  ReadCharacterInfoRow(
    character_id: Int,
    name: String,
    faction_id: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_saved_ms: Int,
  )
}

/// The name, faction, class, path, level and last save of the character with this id, for the
/// client's character info lookup (0x0597). It is the character's own row whoever holds it: a plain read
/// by primary key that takes no lock and changes nothing, so the owner's login, its
/// `session_epoch` and its saves are as they were (load_character.sql raises the epoch, which a
/// lookup must not). No row means no character has the id, as after delete_character.sql.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn read_character_info(
  db: pog.Connection,
  arg_1: Int,
) -> Result(pog.Returned(ReadCharacterInfoRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use faction_id <- decode.field(2, decode.int)
    use class_id <- decode.field(3, decode.int)
    use path <- decode.field(4, decode.int)
    use level <- decode.field(5, decode.int)
    use last_saved_ms <- decode.field(6, decode.int)
    decode.success(ReadCharacterInfoRow(
      character_id:,
      name:,
      faction_id:,
      class_id:,
      path:,
      level:,
      last_saved_ms:,
    ))
  }

  "-- The name, faction, class, path, level and last save of the character with this id, for the
-- client's character info lookup (0x0597). It is the character's own row whoever holds it: a plain read
-- by primary key that takes no lock and changes nothing, so the owner's login, its
-- `session_epoch` and its saves are as they were (load_character.sql raises the epoch, which a
-- lookup must not). No row means no character has the id, as after delete_character.sql.
select
  character_id,
  name,
  faction_id,
  class_id::int as class_id,
  path::int as path,
  level,
  (extract(epoch from last_saved_at) * 1000)::bigint as last_saved_ms
from character
where character_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `remove_account_friend` query
/// defined in `./src/genesis_prime/platform/store/sql/remove_account_friend.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RemoveAccountFriendRow {
  RemoveAccountFriendRow(removed: Bool, other_names: List(String))
}

/// Removes both rows of the friendship of the account `$2` with the account `$5`, only while the
/// character `$1` is the account `$2`'s and at the login `$3`, and the account's own row of the
/// pair has the friendship id `$4`. `removed` says that it had, and `other_names` are then the
/// names of the other account's characters. No row means the login has moved on.
///
/// The statement runs after lock_accounts.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn remove_account_friend(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  friendship_id: Int,
  friend_account_id: Int,
) -> Result(pog.Returned(RemoveAccountFriendRow), pog.QueryError) {
  let decoder = {
    use removed <- decode.field(0, decode.bool)
    use other_names <- decode.field(1, decode.list(decode.string))
    decode.success(RemoveAccountFriendRow(removed:, other_names:))
  }

  "-- Removes both rows of the friendship of the account `$2` with the account `$5`, only while the
-- character `$1` is the account `$2`'s and at the login `$3`, and the account's own row of the
-- pair has the friendship id `$4`. `removed` says that it had, and `other_names` are then the
-- names of the other account's characters. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql in one transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
own as (
  select 1 as one
  from account_friendship
  where friendship_id = $4
    and account_id = $2
    and friend_account_id = $5
    and exists (select 1 from held)
),
gone as (
  delete from account_friendship
  where exists (select 1 from own)
    and (
      (account_id = $2 and friend_account_id = $5)
      or (account_id = $5 and friend_account_id = $2)
    )
)
select
  exists (select 1 from own) as removed,
  array(
    select name from character
    where account_id = $5 and exists (select 1 from own)
    order by character_id
  ) as other_names
from held;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(friendship_id))
  |> pog.parameter(pog.int(friend_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `remove_character_friendship` query
/// defined in `./src/genesis_prime/platform/store/sql/remove_character_friendship.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RemoveCharacterFriendshipRow {
  RemoveCharacterFriendshipRow(held: Int, removed: Int)
}

/// An entry removed, in one statement: the entry `$4` of the character `$1` of the account `$2` is
/// deleted. It changes only while the character is still held by the login that asks, that is while
/// its `session_epoch` ($3) is still the one that login was told (load_character.sql). The entry is
/// found by its id and its owner, so another character's entry is not found and a row that is
/// already gone is not found. The account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
/// entries it deleted (`removed`, 0 or 1): held 0 is a character another login holds, held 1 and
/// removed 0 an id that the character does not hold.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn remove_character_friendship(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_friendship_friendship_id: Int,
) -> Result(pog.Returned(RemoveCharacterFriendshipRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use removed <- decode.field(1, decode.int)
    decode.success(RemoveCharacterFriendshipRow(held:, removed:))
  }

  "-- An entry removed, in one statement: the entry `$4` of the character `$1` of the account `$2` is
-- deleted. It changes only while the character is still held by the login that asks, that is while
-- its `session_epoch` ($3) is still the one that login was told (load_character.sql). The entry is
-- found by its id and its owner, so another character's entry is not found and a row that is
-- already gone is not found. The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
-- entries it deleted (`removed`, 0 or 1): held 0 is a character another login holds, held 1 and
-- removed 0 an id that the character does not hold.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from character_friendship
  using allowed
  where character_friendship.friendship_id = $4
    and character_friendship.character_id = allowed.character_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from removed)::int as removed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_friendship_friendship_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `rename_character` query
/// defined in `./src/genesis_prime/platform/store/sql/rename_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RenameCharacterRow {
  RenameCharacterRow(name: String)
}

/// Gives the account's marked character the name and clears the mark, in one
/// update. No row means the account has no such character or it is not marked.
/// A name that another character holds in any case breaks the unique index on
/// lower(name collate "und-x-icu"), which the caller reports as its own error,
/// and the mark stays.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn rename_character(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  arg_3: String,
) -> Result(pog.Returned(RenameCharacterRow), pog.QueryError) {
  let decoder = {
    use name <- decode.field(0, decode.string)
    decode.success(RenameCharacterRow(name:))
  }

  "-- Gives the account's marked character the name and clears the mark, in one
-- update. No row means the account has no such character or it is not marked.
-- A name that another character holds in any case breaks the unique index on
-- lower(name collate \"und-x-icu\"), which the caller reports as its own error,
-- and the mark stays.
update character
set name = $3, needs_rename = false
where character_id = $1 and account_id = $2 and needs_rename
returning name;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.text(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `repair_character_items` query
/// defined in `./src/genesis_prime/platform/store/sql/repair_character_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RepairCharacterItemsRow {
  RepairCharacterItemsRow(amount: Int)
}

/// A repair at a vendor, all or none, in one statement: the amount the character `$1` of the
/// account `$2` holds of the currency type `$4` is lowered by `$6`, and each item of the lists
/// `$7` and `$8` at the same position (its guid, the points it has lost after) is given its new
/// loss, whatever loss the row holds: a death's wear reaches the row with a later place save,
/// so the row may be behind the character. It changes only while the character is still held by the login
/// that asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql), only while the character holds exactly `$5` of that currency (the
/// total the login holds, a missing row being 0) and at least `$6`, and only when every item
/// named is the character's, worn (location 0) or in its bags (location 1); otherwise it
/// changes nothing and returns no row. It returns the amount left.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn repair_character_items(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: List(Int),
  arg_8: List(Int),
) -> Result(pog.Returned(RepairCharacterItemsRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    decode.success(RepairCharacterItemsRow(amount:))
  }

  "-- A repair at a vendor, all or none, in one statement: the amount the character `$1` of the
-- account `$2` holds of the currency type `$4` is lowered by `$6`, and each item of the lists
-- `$7` and `$8` at the same position (its guid, the points it has lost after) is given its new
-- loss, whatever loss the row holds: a death's wear reaches the row with a later place save,
-- so the row may be behind the character. It changes only while the character is still held by the login
-- that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the character holds exactly `$5` of that currency (the
-- total the login holds, a missing row being 0) and at least `$6`, and only when every item
-- named is the character's, worn (location 0) or in its bags (location 1); otherwise it
-- changes nothing and returns no row. It returns the amount left.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with repaired as (
  select change.item_guid, change.lost
  from unnest($7::bigint[], $8::int[])
    as change (item_guid, lost)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= 0
    and $5 >= $6
    and (
      select count(*)
      from repaired
      join character_item as held on held.item_guid = repaired.item_guid
      where held.character_id = $1
        and held.location in (0, 1)
    ) = (select count(*) from repaired)
),
spent as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, 0
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = character_currency.amount - $6
  returning amount
),
restored as (
  update character_item as held
  set durability_lost = repaired.lost
  from repaired
  where held.item_guid = repaired.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
)
select amount
from spent;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `repair_guild_paid_items` query
/// defined in `./src/genesis_prime/platform/store/sql/repair_guild_paid_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RepairGuildPaidItemsRow {
  RepairGuildPaidItemsRow(item_guid: Int)
}

/// Makes whole each item of the lists `$2` and `$3` at the same position (its guid and the
/// points it has lost as the asker's connection holds it), for a repair a guild pays. Only an
/// item of the character `$1`, worn (location 0) or in its bags (location 1), whose row has lost
/// no more than that: a death's wear reaches the row with a later place save, so the row may be
/// behind, and a row that has lost more was worn after the ask was made. It returns a row for
/// each item it made whole, so fewer rows than items says one is not as named.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn repair_guild_paid_items(
  db: pog.Connection,
  held_character_id: Int,
  arg_2: List(Int),
  arg_3: List(Int),
) -> Result(pog.Returned(RepairGuildPaidItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(RepairGuildPaidItemsRow(item_guid:))
  }

  "-- Makes whole each item of the lists `$2` and `$3` at the same position (its guid and the
-- points it has lost as the asker's connection holds it), for a repair a guild pays. Only an
-- item of the character `$1`, worn (location 0) or in its bags (location 1), whose row has lost
-- no more than that: a death's wear reaches the row with a later place save, so the row may be
-- behind, and a row that has lost more was worn after the ask was made. It returns a row for
-- each item it made whole, so fewer rows than items says one is not as named.
with repaired as (
  select change.item_guid, change.lost
  from unnest($2::bigint[], $3::int[])
    as change (item_guid, lost)
)
update character_item as held
set durability_lost = 0
from repaired
where held.item_guid = repaired.item_guid
  and held.character_id = $1
  and held.location in (0, 1)
  and held.durability_lost <= repaired.lost
returning held.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `reset_character_talents` query
/// defined in `./src/genesis_prime/platform/store/sql/reset_character_talents.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ResetCharacterTalentsRow {
  ResetCharacterTalentsRow(held: Int, stored: Int, removed: Int)
}

/// The picked talents of one tradeskill removed: of the character `$1` of the account `$2`, those
/// of the tradeskill `$4` in the tiers `$5` with the bonuses `$6` (two lists of one length, pick i
/// being the i-th of each). It changes only while the character is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql).
/// The row it returns says how many characters the statement found (`held`, 0 or 1), how many
/// picks the tradeskill had stored (`stored`) and how many the statement removed (`removed`). The
/// caller rolls the transaction back unless both counts are the number of picks listed.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn reset_character_talents(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  picked_tradeskill_id: Int,
  arg_5: List(Int),
  arg_6: List(Int),
) -> Result(pog.Returned(ResetCharacterTalentsRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    use removed <- decode.field(2, decode.int)
    decode.success(ResetCharacterTalentsRow(held:, stored:, removed:))
  }

  "-- The picked talents of one tradeskill removed: of the character `$1` of the account `$2`, those
-- of the tradeskill `$4` in the tiers `$5` with the bonuses `$6` (two lists of one length, pick i
-- being the i-th of each). It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql).
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- picks the tradeskill had stored (`stored`) and how many the statement removed (`removed`). The
-- caller rolls the transaction back unless both counts are the number of picks listed.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from character_tradeskill_talent as picked
  using allowed, unnest($5::int[], $6::int[]) as priced (tier_index, bonus_id)
  where picked.character_id = allowed.character_id
    and picked.tradeskill_id = $4
    and picked.tier_index = priced.tier_index
    and picked.bonus_id = priced.bonus_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (
    select count(*)
    from character_tradeskill_talent as picked
    join allowed on allowed.character_id = picked.character_id
    where picked.tradeskill_id = $4
  )::int as stored,
  (select count(*) from removed)::int as removed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(picked_tradeskill_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `return_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/return_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ReturnMailRow {
  ReturnMailRow(name: String)
}

/// Sends the mail `$4` of the character `$1` of the account `$2` back to its sender: the two change
/// places, and the mail is due at once, unread, asking nothing for its goods, not returnable and
/// never running out. It changes only while the character is still held by the login that asks,
/// that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql), and only when the mail is the character's, is due, has not run out, is
/// returnable and has a sender that exists. The row it returns holds that sender's name; no row
/// means the mail is not so.
///
/// The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
/// in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn return_mail(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_mail_mail_id: Int,
) -> Result(pog.Returned(ReturnMailRow), pog.QueryError) {
  let decoder = {
    use name <- decode.field(0, decode.string)
    decode.success(ReturnMailRow(name:))
  }

  "-- Sends the mail `$4` of the character `$1` of the account `$2` back to its sender: the two change
-- places, and the mail is due at once, unread, asking nothing for its goods, not returnable and
-- never running out. It changes only while the character is still held by the login that asks,
-- that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), and only when the mail is the character's, is due, has not run out, is
-- returnable and has a sender that exists. The row it returns holds that sender's name; no row
-- means the mail is not so.
--
-- The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
-- in one transaction.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
back as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = character_mail.recipient_id,
      cod_credits = 0,
      returnable = false,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  where character_mail.mail_id = $4
    and character_mail.recipient_id in (select character_id from allowed)
    and character_mail.sender_id is not null
    and character_mail.returnable
    and character_mail.deliver_at <= now()
    and (character_mail.expires_at is null or character_mail.expires_at > now())
  returning character_mail.recipient_id
)
select character.name
from back
join character on character.character_id = back.recipient_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_mail_mail_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `return_realm_bank_items` query
/// defined in `./src/genesis_prime/platform/store/sql/return_realm_bank_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ReturnRealmBankItemsRow {
  ReturnRealmBankItemsRow(item_guid: Int)
}

/// Moves every item of the character `$1` at location 10 into its account's realm bank, under
/// its guid, and returns the guid of each. The realm bank keeps no refund.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn return_realm_bank_items(
  db: pog.Connection,
  character_id: Int,
) -> Result(pog.Returned(ReturnRealmBankItemsRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(ReturnRealmBankItemsRow(item_guid:))
  }

  "-- Moves every item of the character `$1` at location 10 into its account's realm bank, under
-- its guid, and returns the guid of each. The realm bank keeps no refund.
with returned as (
  delete from character_item
  where character_id = $1
    and location = 10
  returning item_guid, item2_id, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost
)
insert into realm_bank_item (item_guid, account_id, item2_id, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost)
select
  returned.item_guid, character.account_id, returned.item2_id, returned.bag_index,
  returned.stack_count, returned.random_stats, returned.charges, returned.item_flags,
  returned.expires_at_unix_ms, returned.durability_lost
from returned
join character on character.character_id = $1
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `retype_character_friendship` query
/// defined in `./src/genesis_prime/platform/store/sql/retype_character_friendship.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RetypeCharacterFriendshipRow {
  RetypeCharacterFriendshipRow(held: Int, retyped: Int)
}

/// The type of an entry changed in place, in one statement: the entry `$4` of the character `$1`
/// of the account `$2` gets the type `$5` (0 Friend, 1 Ignore, 3 Rival, 4 Friend and Rival), and its
/// id and note stay. It changes only while the character is still held by the login that asks, that
/// is while its `session_epoch` ($3) is still the one that login was told (load_character.sql).
/// The entry is found by its id and its owner, so another character's entry is not found; an entry
/// that already has the type is rewritten with the same value and counts as retyped. The account's
/// id is in the statement, as for a load. A type the table refuses (character_friendship_type_is_named_by_the_client) raises,
/// which rolls the transaction back.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
/// entries it found (`retyped`, 0 or 1): held 0 is a character another login holds, held 1 and
/// retyped 0 an id that the character does not hold.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn retype_character_friendship(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_friendship_friendship_id: Int,
  friendship_type: Int,
) -> Result(pog.Returned(RetypeCharacterFriendshipRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use retyped <- decode.field(1, decode.int)
    decode.success(RetypeCharacterFriendshipRow(held:, retyped:))
  }

  "-- The type of an entry changed in place, in one statement: the entry `$4` of the character `$1`
-- of the account `$2` gets the type `$5` (0 Friend, 1 Ignore, 3 Rival, 4 Friend and Rival), and its
-- id and note stay. It changes only while the character is still held by the login that asks, that
-- is while its `session_epoch` ($3) is still the one that login was told (load_character.sql).
-- The entry is found by its id and its owner, so another character's entry is not found; an entry
-- that already has the type is rewritten with the same value and counts as retyped. The account's
-- id is in the statement, as for a load. A type the table refuses (character_friendship_type_is_named_by_the_client) raises,
-- which rolls the transaction back.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
-- entries it found (`retyped`, 0 or 1): held 0 is a character another login holds, held 1 and
-- retyped 0 an id that the character does not hold.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
retyped as (
  update character_friendship
  set friendship_type = $5
  from allowed
  where character_friendship.friendship_id = $4
    and character_friendship.character_id = allowed.character_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from retyped)::int as retyped;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_friendship_friendship_id))
  |> pog.parameter(pog.int(friendship_type))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `revoke_character_titles` query
/// defined in `./src/genesis_prime/platform/store/sql/revoke_character_titles.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type RevokeCharacterTitlesRow {
  RevokeCharacterTitlesRow(held: Int, owned: Int, revoked: Int)
}

/// One title taken back from a character: the character `$1` of the account `$2` has the revoked
/// flag of its title `$4` set. It changes only while the character is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). A row that is revoked already stays as it is, so a revoke asked again
/// changes nothing; the received time is never touched.
/// The account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1), how many
/// rows of the title the character owned before the statement (`owned`, 0 or 1) and how many it
/// revoked (`revoked`, 0 or 1): held 0 is a character another login holds, owned 0 a title the
/// character has no row for, and owned 1 with revoked 0 a title revoked already.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn revoke_character_titles(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(RevokeCharacterTitlesRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use owned <- decode.field(1, decode.int)
    use revoked <- decode.field(2, decode.int)
    decode.success(RevokeCharacterTitlesRow(held:, owned:, revoked:))
  }

  "-- One title taken back from a character: the character `$1` of the account `$2` has the revoked
-- flag of its title `$4` set. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row that is revoked already stays as it is, so a revoke asked again
-- changes nothing; the received time is never touched.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- rows of the title the character owned before the statement (`owned`, 0 or 1) and how many it
-- revoked (`revoked`, 0 or 1): held 0 is a character another login holds, owned 0 a title the
-- character has no row for, and owned 1 with revoked 0 a title revoked already.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
existing as (
  select character_title.title_id
  from character_title
  join allowed on allowed.character_id = character_title.character_id
  where character_title.title_id = $4::int
),
written as (
  update character_title
  set revoked = true
  from allowed
  where character_title.character_id = allowed.character_id
    and character_title.title_id = $4::int
    and not character_title.revoked
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from existing)::int as owned,
  (select count(*) from written)::int as revoked;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_account_key_set` query
/// defined in `./src/genesis_prime/platform/store/sql/save_account_key_set.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveAccountKeySetRow {
  SaveAccountKeySetRow(held: Int)
}

/// The account's key set replaced whole, in one statement: the account `$2` holds the character
/// `$1` at the login `$3` (its `session_epoch`, as load_character.sql told that login), the actions
/// `$4` are bound with the twelve numbers each of `$5` (the numbers of every action one after the
/// other, twelve for each action id, in the order of the ids), and every other action of the
/// account's set is removed. An action already bound has its numbers replaced. A row the table's
/// checks refuse (account_key_binding_words_fit_32_bits, account_key_binding_action_id_fits_14_bits)
/// raises, which rolls the transaction back. The ids are named once each: the rule refuses a repeat.
/// The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
/// character another login holds or another account's, and then nothing was changed.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
/// that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_account_key_set(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
) -> Result(pog.Returned(SaveAccountKeySetRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveAccountKeySetRow(held:))
  }

  "-- The account's key set replaced whole, in one statement: the account `$2` holds the character
-- `$1` at the login `$3` (its `session_epoch`, as load_character.sql told that login), the actions
-- `$4` are bound with the twelve numbers each of `$5` (the numbers of every action one after the
-- other, twelve for each action id, in the order of the ids), and every other action of the
-- account's set is removed. An action already bound has its numbers replaced. A row the table's
-- checks refuse (account_key_binding_words_fit_32_bits, account_key_binding_action_id_fits_14_bits)
-- raises, which rolls the transaction back. The ids are named once each: the rule refuses a repeat.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds or another account's, and then nothing was changed.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
-- that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
wanted as (
  select
    ids.action_id,
    ($5::bigint[])[(ids.position - 1) * 12 + 1 : ids.position * 12] as words
  from unnest($4::int[]) with ordinality as ids(action_id, position)
),
removed as (
  delete from account_key_binding
  using allowed
  where account_key_binding.account_id = allowed.account_id
    and account_key_binding.action_id <> all ($4::int[])
  returning 1
),
stored as (
  insert into account_key_binding (account_id, action_id, words)
  select allowed.account_id, wanted.action_id, wanted.words
  from allowed
  cross join wanted
  on conflict (account_id, action_id) do update set words = excluded.words
  returning 1
)
select count(*)::int as held
from allowed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_account_social` query
/// defined in `./src/genesis_prime/platform/store/sql/save_account_social.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveAccountSocialRow {
  SaveAccountSocialRow(held: Int)
}

/// The account's row of its own status replaced whole, only while the character `$1` is the
/// account `$2`'s and at the login `$3` (its `session_epoch`, as load_character.sql told that
/// login). `$4` is the display name and `$8` the busy reply, each empty for none. A name another
/// account holds, without regard to case, raises account_social_display_name_unique, and a value
/// a check refuses raises that check. The row it returns says how many characters the statement
/// found (`held`, 0 or 1): held 0 changed nothing.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
/// that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_account_social(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: String,
  arg_5: String,
  arg_6: Int,
  arg_7: Bool,
  arg_8: String,
) -> Result(pog.Returned(SaveAccountSocialRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveAccountSocialRow(held:))
  }

  "-- The account's row of its own status replaced whole, only while the character `$1` is the
-- account `$2`'s and at the login `$3` (its `session_epoch`, as load_character.sql told that
-- login). `$4` is the display name and `$8` the busy reply, each empty for none. A name another
-- account holds, without regard to case, raises account_social_display_name_unique, and a value
-- a check refuses raises that check. The row it returns says how many characters the statement
-- found (`held`, 0 or 1): held 0 changed nothing.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
-- that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
stored as (
  insert into account_social (
    account_id, display_name, public_note, presence, ignores_strangers, busy_reply
  )
  select
    allowed.account_id, nullif($4::text, ''), $5, $6, $7, nullif($8::text, '')
  from allowed
  on conflict (account_id) do update set
    display_name = excluded.display_name,
    public_note = excluded.public_note,
    presence = excluded.presence,
    ignores_strangers = excluded.ignores_strangers,
    busy_reply = excluded.busy_reply
  returning 1
)
select count(*)::int as held
from allowed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.text(arg_4))
  |> pog.parameter(pog.text(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.bool(arg_7))
  |> pog.parameter(pog.text(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_bind_point` query
/// defined in `./src/genesis_prime/platform/store/sql/save_bind_point.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveBindPointRow {
  SaveBindPointRow(saved: Int)
}

/// A bind point saved, in one statement: the character `$1` of the account `$2` holds the
/// BindPoint id `$5` as its bind point. It writes only while the character is still held by
/// the login that asks, that is while its `session_epoch` is still the one that login was told
/// ($3, from load_character.sql), and only when the bind is newer than the last write of this
/// login: `save_sequence` ($4) is above the stored one, as for save_place.sql, which the bind
/// stores too, so a write that comes after a newer one of its own login matches none. A login
/// that came after raised the epoch, so a bind from an older login matches no row and changes
/// nothing. The account's id is in the statement, as for a load. A second bind overwrites the
/// first. The row it returns says how many characters the statement matched (`saved`, 0 or 1):
/// 0 is a character another login holds, a newer write of this login, or none of the account's.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_bind_point(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  session_epoch: Int,
  save_sequence: Int,
  arg_5: Int,
) -> Result(pog.Returned(SaveBindPointRow), pog.QueryError) {
  let decoder = {
    use saved <- decode.field(0, decode.int)
    decode.success(SaveBindPointRow(saved:))
  }

  "-- A bind point saved, in one statement: the character `$1` of the account `$2` holds the
-- BindPoint id `$5` as its bind point. It writes only while the character is still held by
-- the login that asks, that is while its `session_epoch` is still the one that login was told
-- ($3, from load_character.sql), and only when the bind is newer than the last write of this
-- login: `save_sequence` ($4) is above the stored one, as for save_place.sql, which the bind
-- stores too, so a write that comes after a newer one of its own login matches none. A login
-- that came after raised the epoch, so a bind from an older login matches no row and changes
-- nothing. The account's id is in the statement, as for a load. A second bind overwrites the
-- first. The row it returns says how many characters the statement matched (`saved`, 0 or 1):
-- 0 is a character another login holds, a newer write of this login, or none of the account's.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
with saved as (
  update character
  set
    bind_point_id = $5,
    save_sequence = $4
  where character_id = $1
    and account_id = $2
    and session_epoch = $3
    and save_sequence < $4
  returning character_id
)
select count(*)::int as saved from saved;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(session_epoch))
  |> pog.parameter(pog.int(save_sequence))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_achievements` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_achievements.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterAchievementsRow {
  SaveCharacterAchievementsRow(held: Int, stored: Int)
}

/// The achievement entries of one character stored, in one statement: the character `$1` of the
/// account `$2` gets the entries whose achievement ids are `$4`, first words `$5`, second words
/// `$6` and completion times `$7` (four lists of one length, entry i being the i-th of each). It
/// changes only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql). An entry
/// replaces the row of its achievement whole, with two exceptions that leave the row as it is: a
/// row that already holds its two words and its completion time, so a retry stores nothing the
/// second time, and a complete row (a completion time over 0) under an entry that is not
/// complete, so an entry worked out without the row (the answer of its save was lost) takes no
/// achievement away. A refusing check
/// of the table (character_achievement_id_is_positive, character_achievement_word_a_in_range,
/// character_achievement_word_b_in_range, character_achievement_completed_filetime_is_not_negative)
/// raises, which rolls the whole transaction back: every entry of a save is stored or none is.
/// The account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how
/// many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
/// login holds, held 1 and stored 0 entries that change no row.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_achievements(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
) -> Result(pog.Returned(SaveCharacterAchievementsRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    decode.success(SaveCharacterAchievementsRow(held:, stored:))
  }

  "-- The achievement entries of one character stored, in one statement: the character `$1` of the
-- account `$2` gets the entries whose achievement ids are `$4`, first words `$5`, second words
-- `$6` and completion times `$7` (four lists of one length, entry i being the i-th of each). It
-- changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). An entry
-- replaces the row of its achievement whole, with two exceptions that leave the row as it is: a
-- row that already holds its two words and its completion time, so a retry stores nothing the
-- second time, and a complete row (a completion time over 0) under an entry that is not
-- complete, so an entry worked out without the row (the answer of its save was lost) takes no
-- achievement away. A refusing check
-- of the table (character_achievement_id_is_positive, character_achievement_word_a_in_range,
-- character_achievement_word_b_in_range, character_achievement_completed_filetime_is_not_negative)
-- raises, which rolls the whole transaction back: every entry of a save is stored or none is.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
-- login holds, held 1 and stored 0 entries that change no row.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_achievement as held
    (character_id, achievement_id, word_a, word_b, completed_filetime)
  select allowed.character_id, entry.achievement_id, entry.word_a, entry.word_b,
    entry.completed_filetime
  from allowed,
    unnest($4::int[], $5::bigint[], $6::bigint[], $7::bigint[])
      as entry (achievement_id, word_a, word_b, completed_filetime)
  on conflict (character_id, achievement_id) do update
    set word_a = excluded.word_a,
        word_b = excluded.word_b,
        completed_filetime = excluded.completed_filetime
    where (held.completed_filetime = 0 or excluded.completed_filetime <> 0)
      and (held.word_a, held.word_b, held.completed_filetime)
      is distinct from (excluded.word_a, excluded.word_b, excluded.completed_filetime)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_key_set` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_key_set.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterKeySetRow {
  SaveCharacterKeySetRow(held: Int)
}

/// The character's key set replaced whole, in one statement: the account `$2` holds the character
/// `$1` at the login `$3` (its `session_epoch`, as load_character.sql told that login), the actions
/// `$4` are bound with the twelve numbers each of `$5` (the numbers of every action one after the
/// other, twelve for each action id, in the order of the ids), and every other action of the
/// character's set is removed. An action already bound has its numbers replaced. A row the table's
/// checks refuse (character_key_binding_words_fit_32_bits,
/// character_key_binding_action_id_fits_14_bits) raises, which rolls the transaction back. The ids
/// are named once each: the rule refuses a repeat.
/// The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
/// character another login holds or another account's, and then nothing was changed.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
/// that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_key_set(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
) -> Result(pog.Returned(SaveCharacterKeySetRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveCharacterKeySetRow(held:))
  }

  "-- The character's key set replaced whole, in one statement: the account `$2` holds the character
-- `$1` at the login `$3` (its `session_epoch`, as load_character.sql told that login), the actions
-- `$4` are bound with the twelve numbers each of `$5` (the numbers of every action one after the
-- other, twelve for each action id, in the order of the ids), and every other action of the
-- character's set is removed. An action already bound has its numbers replaced. A row the table's
-- checks refuse (character_key_binding_words_fit_32_bits,
-- character_key_binding_action_id_fits_14_bits) raises, which rolls the transaction back. The ids
-- are named once each: the rule refuses a repeat.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds or another account's, and then nothing was changed.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
-- that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
wanted as (
  select
    ids.action_id,
    ($5::bigint[])[(ids.position - 1) * 12 + 1 : ids.position * 12] as words
  from unnest($4::int[]) with ordinality as ids(action_id, position)
),
removed as (
  delete from character_key_binding
  using allowed
  where character_key_binding.character_id = allowed.character_id
    and character_key_binding.action_id <> all ($4::int[])
  returning 1
),
stored as (
  insert into character_key_binding (character_id, action_id, words)
  select allowed.character_id, wanted.action_id, wanted.words
  from allowed
  cross join wanted
  on conflict (character_id, action_id) do update set words = excluded.words
  returning 1
)
select count(*)::int as held
from allowed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_path_missions` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_path_missions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterPathMissionsRow {
  SaveCharacterPathMissionsRow(held: Int, stored: Int)
}

/// The path mission progress of one character stored together with its path experience, in one
/// statement: the character `$1` of the account `$2` gets the rows whose mission ids are `$4`,
/// completed flags `$5`, first words `$6` and second words `$7` (four lists of one length, entry i
/// being the i-th of each), and the experience totals `$8` (Soldier), `$9` (Settler), `$10`
/// (Scientist) and `$11` (Explorer). It changes only while the character is still held by the
/// login that asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). A row replaces the row of its mission whole, and a row or a total that
/// already holds its values is left as it is, so a retry stores nothing the second time. A
/// refusing check of a table (character_path_mission_id_in_range,
/// character_path_mission_objective_word_in_range, character_path_mission_state_word_in_range,
/// or a path experience check of character) raises, which rolls the whole transaction back: the
/// rows and the totals are stored together or not at all.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how
/// many rows it stored (`stored`, the mission rows and the character's row): held 0 is a
/// character another login holds, held 1 and stored 0 values the database already holds.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_path_missions(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Bool),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: Int,
  arg_9: Int,
  arg_10: Int,
  arg_11: Int,
) -> Result(pog.Returned(SaveCharacterPathMissionsRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    decode.success(SaveCharacterPathMissionsRow(held:, stored:))
  }

  "-- The path mission progress of one character stored together with its path experience, in one
-- statement: the character `$1` of the account `$2` gets the rows whose mission ids are `$4`,
-- completed flags `$5`, first words `$6` and second words `$7` (four lists of one length, entry i
-- being the i-th of each), and the experience totals `$8` (Soldier), `$9` (Settler), `$10`
-- (Scientist) and `$11` (Explorer). It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row replaces the row of its mission whole, and a row or a total that
-- already holds its values is left as it is, so a retry stores nothing the second time. A
-- refusing check of a table (character_path_mission_id_in_range,
-- character_path_mission_objective_word_in_range, character_path_mission_state_word_in_range,
-- or a path experience check of character) raises, which rolls the whole transaction back: the
-- rows and the totals are stored together or not at all.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, the mission rows and the character's row): held 0 is a
-- character another login holds, held 1 and stored 0 values the database already holds.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_path_mission as held
    (character_id, path_mission_id, completed, objective_word, state_word)
  select allowed.character_id, mission.path_mission_id, mission.completed,
    mission.objective_word, mission.state_word
  from allowed,
    unnest($4::int[], $5::boolean[], $6::bigint[], $7::bigint[])
      as mission (path_mission_id, completed, objective_word, state_word)
  on conflict (character_id, path_mission_id) do update
    set completed = excluded.completed,
        objective_word = excluded.objective_word,
        state_word = excluded.state_word
    where (held.completed, held.objective_word, held.state_word)
      is distinct from (excluded.completed, excluded.objective_word, excluded.state_word)
  returning 1
),
totalled as (
  update character
  set soldier_experience = $8::bigint,
      settler_experience = $9::bigint,
      scientist_experience = $10::bigint,
      explorer_experience = $11::bigint
  from allowed
  where character.character_id = allowed.character_id
    and (character.soldier_experience, character.settler_experience,
         character.scientist_experience, character.explorer_experience)
      is distinct from ($8::bigint, $9::bigint, $10::bigint, $11::bigint)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  ((select count(*) from written) + (select count(*) from totalled))::int as stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.bool(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_talent` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_talent.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterTalentRow {
  SaveCharacterTalentRow(held: Int, stored: Int, same: Int)
}

/// One picked talent stored: the character `$1` of the account `$2` gets the bonus `$6` in the
/// tier `$5` of the tradeskill `$4`. It changes only while the character is still held by the
/// login that asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). A tier that holds a pick is left as it is.
/// The row it returns says how many characters the statement found (`held`, 0 or 1), how many
/// rows it stored (`stored`, 0 or 1) and how many the tier already held this same pick in
/// (`same`, 0 or 1; the statement does not see the row it stores itself).
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_talent(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  picked_tradeskill_id: Int,
  picked_tier_index: Int,
  picked_bonus_id: Int,
) -> Result(pog.Returned(SaveCharacterTalentRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    use same <- decode.field(2, decode.int)
    decode.success(SaveCharacterTalentRow(held:, stored:, same:))
  }

  "-- One picked talent stored: the character `$1` of the account `$2` gets the bonus `$6` in the
-- tier `$5` of the tradeskill `$4`. It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A tier that holds a pick is left as it is.
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- rows it stored (`stored`, 0 or 1) and how many the tier already held this same pick in
-- (`same`, 0 or 1; the statement does not see the row it stores itself).
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_tradeskill_talent (character_id, tradeskill_id, tier_index, bonus_id)
  select allowed.character_id, $4, $5, $6
  from allowed
  on conflict (character_id, tradeskill_id, tier_index) do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored,
  (
    select count(*)
    from character_tradeskill_talent as picked
    where picked.character_id = $1
      and picked.tradeskill_id = $4
      and picked.tier_index = $5
      and picked.bonus_id = $6
  )::int as same;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(picked_tradeskill_id))
  |> pog.parameter(pog.int(picked_tier_index))
  |> pog.parameter(pog.int(picked_bonus_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_taxi_node` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_taxi_node.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterTaxiNodeRow {
  SaveCharacterTaxiNodeRow(held: Int, added: Int)
}

/// A flight path node unlocked, in one statement: the character `$1` of the account `$2`
/// unlocks the node `$4` (a TaxiNode id). It changes only while the character is still held by
/// the login that asks, that is while its `session_epoch` ($3) is still the one that login was
/// told (load_character.sql); a node the character holds already changes nothing. The
/// account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how
/// many rows it stored (`added`, 0 or 1): held 0 is a character another login holds, held 1 and
/// added 0 a node already stored.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_taxi_node(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(SaveCharacterTaxiNodeRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use added <- decode.field(1, decode.int)
    decode.success(SaveCharacterTaxiNodeRow(held:, added:))
  }

  "-- A flight path node unlocked, in one statement: the character `$1` of the account `$2`
-- unlocks the node `$4` (a TaxiNode id). It changes only while the character is still held by
-- the login that asks, that is while its `session_epoch` ($3) is still the one that login was
-- told (load_character.sql); a node the character holds already changes nothing. The
-- account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`added`, 0 or 1): held 0 is a character another login holds, held 1 and
-- added 0 a node already stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
added as (
  insert into character_taxi_node (character_id, taxi_node_id)
  select allowed.character_id, $4
  from allowed
  on conflict do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_titles` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_titles.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterTitlesRow {
  SaveCharacterTitlesRow(held: Int, stored: Int)
}

/// One title stored for a character: the character `$1` of the account `$2` gets the title `$4`, received at `$5` (unix seconds),
/// unless it owns it already. It changes only while the character is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql). A row that exists stays as it is, so a title saved again stores
/// nothing and a revoked row stays revoked. A refusing check of the table
/// (character_title_id_fits_14_bits) raises, which rolls the transaction back.
/// The account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how
/// many rows it stored (`stored`, 0 or 1): held 0 is a character another login holds, held 1
/// and stored 0 a title the character already owns.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_titles(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
  arg_5: Int,
) -> Result(pog.Returned(SaveCharacterTitlesRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    decode.success(SaveCharacterTitlesRow(held:, stored:))
  }

  "-- One title stored for a character: the character `$1` of the account `$2` gets the title `$4`, received at `$5` (unix seconds),
-- unless it owns it already. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row that exists stays as it is, so a title saved again stores
-- nothing and a revoked row stays revoked. A refusing check of the table
-- (character_title_id_fits_14_bits) raises, which rolls the transaction back.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 or 1): held 0 is a character another login holds, held 1
-- and stored 0 a title the character already owns.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_title (character_id, title_id, received_unix_seconds)
  select allowed.character_id, $4::int, $5::bigint
  from allowed
  on conflict (character_id, title_id) do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_character_tradeskills` query
/// defined in `./src/genesis_prime/platform/store/sql/save_character_tradeskills.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCharacterTradeskillsRow {
  SaveCharacterTradeskillsRow(held: Int, stored: Int)
}

/// The tradeskill entries of one character stored, in one statement: the character `$1` of the
/// account `$2` gets the entries whose tradeskill ids are `$4`, experiences `$5` and active
/// flags `$6` (three lists of one length, entry i being the i-th of each). It changes only while
/// the character is still held by the login that asks, that is while its `session_epoch` ($3)
/// is still the one that login was told (load_character.sql). An entry replaces the row of its
/// tradeskill whole, and a row that already holds its experience and flag is left as it is, so
/// a retry stores nothing the second time. A refusing check of the table
/// (character_tradeskill_id_is_positive, character_tradeskill_experience_in_range) raises, which
/// rolls the whole transaction back: every entry of a save is stored or none is. The account's id
/// is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how
/// many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
/// login holds, held 1 and stored 0 entries the rows already hold.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_character_tradeskills(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Bool),
) -> Result(pog.Returned(SaveCharacterTradeskillsRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use stored <- decode.field(1, decode.int)
    decode.success(SaveCharacterTradeskillsRow(held:, stored:))
  }

  "-- The tradeskill entries of one character stored, in one statement: the character `$1` of the
-- account `$2` gets the entries whose tradeskill ids are `$4`, experiences `$5` and active
-- flags `$6` (three lists of one length, entry i being the i-th of each). It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3)
-- is still the one that login was told (load_character.sql). An entry replaces the row of its
-- tradeskill whole, and a row that already holds its experience and flag is left as it is, so
-- a retry stores nothing the second time. A refusing check of the table
-- (character_tradeskill_id_is_positive, character_tradeskill_experience_in_range) raises, which
-- rolls the whole transaction back: every entry of a save is stored or none is. The account's id
-- is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
-- login holds, held 1 and stored 0 entries the rows already hold.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_tradeskill as held (character_id, tradeskill_id, experience, active)
  select allowed.character_id, entry.tradeskill_id, entry.experience, entry.active
  from allowed,
    unnest($4::int[], $5::bigint[], $6::bool[]) as entry (tradeskill_id, experience, active)
  on conflict (character_id, tradeskill_id) do update
    set experience = excluded.experience,
        active = excluded.active
    where (held.experience, held.active) is distinct from (excluded.experience, excluded.active)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.bool(value) }, arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_costume` query
/// defined in `./src/genesis_prime/platform/store/sql/save_costume.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveCostumeRow {
  SaveCostumeRow(costume_index: Int)
}

/// Stores the costume at the index `$4` of the character `$1` of the account `$2`, with the mask of
/// shown slots `$5`, the seven items `$6` and the seven packed dyes `$7`, over the one stored there,
/// and pays for its dyes, all or none, in one statement. `$8` says what pays: 0 nothing, 1 the
/// character's currency type `$9`, 2 the account's account currency type `$9`; the payment lowers
/// the amount from `$10` to `$11`.
///
/// It changes only while the character is still held by the login that asks (`session_epoch` $3)
/// and, when something pays, only while the amount held is exactly `$10`; otherwise it changes
/// nothing and returns no row. The statement runs after lock_character_for_save.sql in one
/// transaction. The account's tokens are shared by its other characters, whose statements do not
/// wait for this one: the debit's own condition on the amount keeps a second character's spend
/// from using the same tokens, as change_path_paid.sql's does.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_costume(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: Int,
  held_currency_type_id: Int,
  arg_10: Int,
  arg_11: Int,
) -> Result(pog.Returned(SaveCostumeRow), pog.QueryError) {
  let decoder = {
    use costume_index <- decode.field(0, decode.int)
    decode.success(SaveCostumeRow(costume_index:))
  }

  "-- Stores the costume at the index `$4` of the character `$1` of the account `$2`, with the mask of
-- shown slots `$5`, the seven items `$6` and the seven packed dyes `$7`, over the one stored there,
-- and pays for its dyes, all or none, in one statement. `$8` says what pays: 0 nothing, 1 the
-- character's currency type `$9`, 2 the account's account currency type `$9`; the payment lowers
-- the amount from `$10` to `$11`.
--
-- It changes only while the character is still held by the login that asks (`session_epoch` $3)
-- and, when something pays, only while the amount held is exactly `$10`; otherwise it changes
-- nothing and returns no row. The statement runs after lock_character_for_save.sql in one
-- transaction. The account's tokens are shared by its other characters, whose statements do not
-- wait for this one: the debit's own condition on the amount keeps a second character's spend
-- from using the same tokens, as change_path_paid.sql's does.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
spent as (
  update character_currency as held
  set amount = $11::bigint
  from allowed
  where $8::int = 1
    and held.character_id = allowed.character_id
    and held.currency_type_id = $9
    and held.amount = $10::bigint
  returning held.amount
),
tokens as (
  update account_currency as held
  set amount = $11::bigint
  from allowed
  where $8::int = 2
    and held.account_id = $2
    and held.account_currency_type_id = $9
    and held.amount = $10::bigint
  returning held.amount
)
insert into character_costume (character_id, costume_index, shown_slots, item2_ids, dyes)
select allowed.character_id, $4::int::smallint, $5, $6::int[], $7::bigint[]
from allowed
where $8::int = 0
  or exists (select 1 from spent)
  or exists (select 1 from tokens)
on conflict (character_id, costume_index) do update
  set shown_slots = excluded.shown_slots,
    item2_ids = excluded.item2_ids,
    dyes = excluded.dyes
returning costume_index::int as costume_index;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_daily_login` query
/// defined in `./src/genesis_prime/platform/store/sql/save_daily_login.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveDailyLoginRow {
  SaveDailyLoginRow(login_days: Int)
}

/// Stores the account's counted login day `$6` (a UTC day number) of the character `$1` of the
/// account `$2`, when the login that counts it still holds the character (its `session_epoch`
/// `$3` is the stored one): the days counted `$4` and the streak `$5` after it. The row is made
/// when the account has none, with nothing claimed. A row that already holds that day or a later
/// one is left as it is, so two characters that count the same day store it once and no save
/// lowers a count, and `claimed_through` is never touched here. It returns one row when it made
/// or raised the row and none otherwise.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_daily_login(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
) -> Result(pog.Returned(SaveDailyLoginRow), pog.QueryError) {
  let decoder = {
    use login_days <- decode.field(0, decode.int)
    decode.success(SaveDailyLoginRow(login_days:))
  }

  "-- Stores the account's counted login day `$6` (a UTC day number) of the character `$1` of the
-- account `$2`, when the login that counts it still holds the character (its `session_epoch`
-- `$3` is the stored one): the days counted `$4` and the streak `$5` after it. The row is made
-- when the account has none, with nothing claimed. A row that already holds that day or a later
-- one is left as it is, so two characters that count the same day store it once and no save
-- lowers a count, and `claimed_through` is never touched here. It returns one row when it made
-- or raised the row and none otherwise.
insert into account_daily_login (account_id, login_days, streak, last_login_day, claimed_through)
select character.account_id, $4, $5, $6, 0
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
on conflict (account_id) do update
  set login_days = excluded.login_days,
      streak = excluded.streak,
      last_login_day = excluded.last_login_day
  where account_daily_login.last_login_day < excluded.last_login_day
returning login_days;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_friend_requests_blocked` query
/// defined in `./src/genesis_prime/platform/store/sql/save_friend_requests_blocked.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveFriendRequestsBlockedRow {
  SaveFriendRequestsBlockedRow(held: Int)
}

/// Whether the character refuses friend requests, set only while the character `$1` is the
/// account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how many
/// characters the statement changed (`held`, 0 or 1).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_friend_requests_blocked(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  friend_requests_blocked: Bool,
) -> Result(pog.Returned(SaveFriendRequestsBlockedRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveFriendRequestsBlockedRow(held:))
  }

  "-- Whether the character refuses friend requests, set only while the character `$1` is the
-- account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how many
-- characters the statement changed (`held`, 0 or 1).
with stored as (
  update character
  set friend_requests_blocked = $4
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.bool(friend_requests_blocked))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_holomark_choice` query
/// defined in `./src/genesis_prime/platform/store/sql/save_holomark_choice.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveHolomarkChoiceRow {
  SaveHolomarkChoiceRow(held: Int)
}

/// What the character chose for the guild holomark, set only while the character `$1` is the
/// account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how many
/// characters the statement changed (`held`, 0 or 1).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_holomark_choice(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  holomark: Int,
) -> Result(pog.Returned(SaveHolomarkChoiceRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveHolomarkChoiceRow(held:))
  }

  "-- What the character chose for the guild holomark, set only while the character `$1` is the
-- account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how many
-- characters the statement changed (`held`, 0 or 1).
with stored as (
  update character
  set holomark = $4
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(holomark))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_input_key_set` query
/// defined in `./src/genesis_prime/platform/store/sql/save_input_key_set.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveInputKeySetRow {
  SaveInputKeySetRow(held: Int)
}

/// The kind of key set the character `$1` of the account `$2` uses is set to `$4` (3 the account's,
/// 4 its own). It changes only while the character is still held by the login that asks, that is
/// while its `session_epoch` ($3) is still the one that login was told (load_character.sql). The
/// same kind saved again leaves the row as it is and is held all the same. A refusing check of the
/// table (character_input_key_set_is_3_or_4) raises, which rolls the transaction back.
/// The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
/// character another login holds.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_input_key_set(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(SaveInputKeySetRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveInputKeySetRow(held:))
  }

  "-- The kind of key set the character `$1` of the account `$2` uses is set to `$4` (3 the account's,
-- 4 its own). It changes only while the character is still held by the login that asks, that is
-- while its `session_epoch` ($3) is still the one that login was told (load_character.sql). The
-- same kind saved again leaves the row as it is and is held all the same. A refusing check of the
-- table (character_input_key_set_is_3_or_4) raises, which rolls the transaction back.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with written as (
  update character
  set input_key_set = $4::int
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from written;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_look` query
/// defined in `./src/genesis_prime/platform/store/sql/save_look.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveLookRow {
  SaveLookRow(character_id: Int)
}

/// Stores the labels `$4`, their values `$5` and the bone values `$6` as the look of the character
/// `$1` of the account `$2`, with the race `$12` and the sex `$13` when `$11` says it takes another
/// body, and pays for it, all or none, in one statement. `$7` says what pays: 0 nothing, 1 the
/// character's currency type `$8`, 2 the account's account currency type `$8`; the payment lowers
/// the amount from `$9` to `$10`.
///
/// It changes only while the character is still held by the login that asks (`session_epoch` $3)
/// and, when something pays, only while the amount held is exactly `$9`; otherwise it changes
/// nothing and returns no row. The statement runs after lock_character_for_save.sql in one
/// transaction, and the account's tokens are debited on their own amount, as save_costume.sql's.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_look(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: Int,
  held_currency_type_id: Int,
  arg_9: Int,
  arg_10: Int,
  arg_11: Bool,
  arg_12: Int,
  arg_13: Int,
) -> Result(pog.Returned(SaveLookRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(SaveLookRow(character_id:))
  }

  "-- Stores the labels `$4`, their values `$5` and the bone values `$6` as the look of the character
-- `$1` of the account `$2`, with the race `$12` and the sex `$13` when `$11` says it takes another
-- body, and pays for it, all or none, in one statement. `$7` says what pays: 0 nothing, 1 the
-- character's currency type `$8`, 2 the account's account currency type `$8`; the payment lowers
-- the amount from `$9` to `$10`.
--
-- It changes only while the character is still held by the login that asks (`session_epoch` $3)
-- and, when something pays, only while the amount held is exactly `$9`; otherwise it changes
-- nothing and returns no row. The statement runs after lock_character_for_save.sql in one
-- transaction, and the account's tokens are debited on their own amount, as save_costume.sql's.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
spent as (
  update character_currency as held
  set amount = $10::bigint
  from allowed
  where $7::int = 1
    and held.character_id = allowed.character_id
    and held.currency_type_id = $8
    and held.amount = $9::bigint
  returning held.amount
),
tokens as (
  update account_currency as held
  set amount = $10::bigint
  from allowed
  where $7::int = 2
    and held.account_id = $2
    and held.account_currency_type_id = $8
    and held.amount = $9::bigint
  returning held.amount
)
update character
set look_labels = $4::bigint[], look_values = $5::bigint[], bones = $6::bigint[],
  race_id = case when $11::boolean then $12::int::smallint else race_id end,
  gender = case when $11::boolean then $13::int::smallint else gender end
from allowed
where character.character_id = allowed.character_id
  and (
    $7::int = 0
    or exists (select 1 from spent)
    or exists (select 1 from tokens)
  )
returning character.character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.bool(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_nameplate_guild` query
/// defined in `./src/genesis_prime/platform/store/sql/save_nameplate_guild.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveNameplateGuildRow {
  SaveNameplateGuildRow(held: Int)
}

/// The guild or circle the character picked for its nameplate, set only while the character `$1`
/// is the account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how
/// many characters the statement changed (`held`, 0 or 1).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_nameplate_guild(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  nameplate_guild_id: Int,
) -> Result(pog.Returned(SaveNameplateGuildRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveNameplateGuildRow(held:))
  }

  "-- The guild or circle the character picked for its nameplate, set only while the character `$1`
-- is the account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how
-- many characters the statement changed (`held`, 0 or 1).
with stored as (
  update character
  set nameplate_guild_id = $4
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from stored;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(nameplate_guild_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_place` query
/// defined in `./src/genesis_prime/platform/store/sql/save_place.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SavePlaceRow {
  SavePlaceRow(character_id: Int)
}

/// Saves where a character stands: its world, zone, position and facing, the place
/// it left for a plot, and the
/// health, experience and level it has, its rested pool and its quest log, in one
/// statement, so they are saved together or not at all; the experience is $15 and
/// the level it makes $16. The rested pool is $21 (the experience a kill adds to
/// its own); the same write sets `last_saved_at` to $22, the time of the save in
/// Unix milliseconds that the caller gives (its recorded clock, never the
/// database's), which load_character.sql answers back to the millisecond. The
/// experience on the four paths is $23 (Soldier), $24 (Settler), $25 (Scientist) and
/// $26 (Explorer), bigint so that a value from -2^63 to 2^63 - 1 outside the column's check
/// is refused by the check, not wrapped by the driver as an integer would be (migration
/// 0076). A path's total is never lowered: the larger of the stored one and the
/// save's is kept, because the path mission save writes the totals too and a place
/// save made before it may arrive after it; a value below 0 is still written, so that
/// the check refuses it. The action set the character plays is $27. The place the
/// player left for a plot is $29 to $36 when $28 is true, and NULL (it has left for
/// none) when it is false: the world, zone, position and facing of one place, written
/// here so that the two places are one save's. The
/// time is added to the epoch as a text interval, so it is whole-number arithmetic
/// with no float. The instance of the dungeon copy the place lies in is $38 when $37 is
/// true, and NULL (the place lies in no copy) when it is false, written here so that a
/// saved place and its copy are one save's. The health is $13 when $14 is true, and NULL (nothing saved: the
/// next entry is alive at full health) when it is false, since
/// squirrel cannot type a parameter that may be NULL. A dead player saves 0,
/// which its next entry is dead at. It writes only
/// while the character is still held by the login that made the save, that is
/// while its `session_epoch` is still the one that login raised it to
/// (load_character.sql), and only when the save is newer than the last one stored
/// for that login: `save_sequence` ($12) is above the stored one. A login that
/// came after raised the epoch, so a save from an older login matches no row and
/// changes nothing; a save of this login that comes after a newer one of its own
/// matches none either. The account's id is in the statement, as for a load. No
/// row means the epoch moved on, a newer save was stored first, or the account
/// has no such character.
///
/// The quest log is $17, a JSON array with one object for each quest the character
/// has a record of, whose keys are the columns of `character_quest` (a completed
/// time in whole Unix seconds): it is unpacked here so that squirrel needs no array
/// of arrays. The log is the whole log, so a row the character no longer has is
/// deleted and a row that changed is written, both only through the row the fence
/// above matched, so a save the fence refuses writes no quest row either. A row
/// that did not change is not written, and not locked either: `on conflict do update`
/// locks the row it finds even when its `where` turns the update away, so the insert
/// reads only the rows that are new or differ from the held one (a left join against the
/// held rows, `is distinct from` so a column that goes to or from null counts as changed),
/// and an unchanged log writes no row lock and so no WAL record for it. The objects an
/// objective has counted are two
/// columns of the row (`used_objective` and `used_spawn`, of one length, one entry
/// for each object), written, left and deleted with it and by the same statements
/// (`gone` and `put`, both reading `saved`), so a stale save changes and deletes no
/// entry, and a quest row the log leaves out takes its entries with it; a row's
/// entries are the whole set, so a save with fewer replaces the stored ones. A row
/// that is not active has NULL in both, and an active row has two arrays, empty while it has
/// counted none (`character_quest_active_has_its_used_objects`). The statement runs after
/// lock_character_for_save.sql in one transaction: a statement takes its snapshot
/// before it waits for a row another save holds, so without the lock a save that
/// waited would delete or keep quest rows by the log the earlier save had not yet
/// written, and leave a quest the later log dropped.
///
/// The action slots are $18, a JSON array with one object for each slot of each
/// action set the character has saved, whose keys are the columns of
/// `character_action_slot`; an empty array writes nothing. A slot that changed is
/// written through the row the fence above matched, so a save the fence refuses
/// writes no slot either; one that did not change is not written or locked (the
/// same filter as the quest rows), and no slot is deleted (a saved set is never
/// un-saved). Two abilities swapped between two
/// slots in one save are two updates of one statement, which the table's unique
/// key accepts because it is checked at the statement's end.
///
/// The tiers are $19, a JSON array with one object for each ability held above tier 1
/// in each action set, whose keys are the columns of `character_ability_tier`. Like the
/// quest log it is the whole list: a tier row the list leaves out is deleted (a tier
/// returned to 1 has no row, and an empty array deletes every one), and a row whose tier
/// changed is written, both only through the row the fence above matched, so a save the
/// fence refuses writes and deletes no tier row either. A row that did not change is not
/// written or locked (the same filter as the quest rows). The rows deleted are not in the
/// list and the rows written are, so the two never touch one row. Two objects for one set and ability fail the statement with an
/// error no check names.
///
/// The AMPs are $20, a JSON array with one object for each AMP held in each action set,
/// whose keys are the columns of `character_action_amp`. It is the whole list as the tiers
/// are: an AMP row the list leaves out is deleted (an empty array deletes every one) and one
/// it names is written, both only through the row the fence above matched. A row has no
/// value but its key, so one already held is not written.
///
/// The wear is $39, a JSON array with one object for each item worn or in the bags that holds
/// durability, whose keys are `item_guid` and `durability_lost`. A row of `character_item` whose
/// loss differs is written, only through the row the fence above matched, so a save the fence
/// refuses writes no item either; a row that does not differ is not written or locked, and no
/// item at another location than 0 (worn) and 1 (the bags) is touched.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_place(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  session_epoch: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Float,
  arg_7: Float,
  arg_8: Float,
  arg_9: Float,
  arg_10: Float,
  arg_11: Float,
  arg_12: Int,
  arg_13: Int,
  arg_14: Bool,
  arg_15: Int,
  arg_16: Int,
  arg_17: Json,
  arg_18: Json,
  arg_19: Json,
  arg_20: Json,
  arg_21: Int,
  arg_22: Int,
  arg_23: Int,
  arg_24: Int,
  arg_25: Int,
  arg_26: Int,
  arg_27: Int,
  arg_28: Bool,
  arg_29: Int,
  arg_30: Int,
  arg_31: Float,
  arg_32: Float,
  arg_33: Float,
  arg_34: Float,
  arg_35: Float,
  arg_36: Float,
  arg_37: Bool,
  arg_38: Int,
  arg_39: Json,
) -> Result(pog.Returned(SavePlaceRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(SavePlaceRow(character_id:))
  }

  "-- Saves where a character stands: its world, zone, position and facing, the place
-- it left for a plot, and the
-- health, experience and level it has, its rested pool and its quest log, in one
-- statement, so they are saved together or not at all; the experience is $15 and
-- the level it makes $16. The rested pool is $21 (the experience a kill adds to
-- its own); the same write sets `last_saved_at` to $22, the time of the save in
-- Unix milliseconds that the caller gives (its recorded clock, never the
-- database's), which load_character.sql answers back to the millisecond. The
-- experience on the four paths is $23 (Soldier), $24 (Settler), $25 (Scientist) and
-- $26 (Explorer), bigint so that a value from -2^63 to 2^63 - 1 outside the column's check
-- is refused by the check, not wrapped by the driver as an integer would be (migration
-- 0076). A path's total is never lowered: the larger of the stored one and the
-- save's is kept, because the path mission save writes the totals too and a place
-- save made before it may arrive after it; a value below 0 is still written, so that
-- the check refuses it. The action set the character plays is $27. The place the
-- player left for a plot is $29 to $36 when $28 is true, and NULL (it has left for
-- none) when it is false: the world, zone, position and facing of one place, written
-- here so that the two places are one save's. The
-- time is added to the epoch as a text interval, so it is whole-number arithmetic
-- with no float. The instance of the dungeon copy the place lies in is $38 when $37 is
-- true, and NULL (the place lies in no copy) when it is false, written here so that a
-- saved place and its copy are one save's. The health is $13 when $14 is true, and NULL (nothing saved: the
-- next entry is alive at full health) when it is false, since
-- squirrel cannot type a parameter that may be NULL. A dead player saves 0,
-- which its next entry is dead at. It writes only
-- while the character is still held by the login that made the save, that is
-- while its `session_epoch` is still the one that login raised it to
-- (load_character.sql), and only when the save is newer than the last one stored
-- for that login: `save_sequence` ($12) is above the stored one. A login that
-- came after raised the epoch, so a save from an older login matches no row and
-- changes nothing; a save of this login that comes after a newer one of its own
-- matches none either. The account's id is in the statement, as for a load. No
-- row means the epoch moved on, a newer save was stored first, or the account
-- has no such character.
--
-- The quest log is $17, a JSON array with one object for each quest the character
-- has a record of, whose keys are the columns of `character_quest` (a completed
-- time in whole Unix seconds): it is unpacked here so that squirrel needs no array
-- of arrays. The log is the whole log, so a row the character no longer has is
-- deleted and a row that changed is written, both only through the row the fence
-- above matched, so a save the fence refuses writes no quest row either. A row
-- that did not change is not written, and not locked either: `on conflict do update`
-- locks the row it finds even when its `where` turns the update away, so the insert
-- reads only the rows that are new or differ from the held one (a left join against the
-- held rows, `is distinct from` so a column that goes to or from null counts as changed),
-- and an unchanged log writes no row lock and so no WAL record for it. The objects an
-- objective has counted are two
-- columns of the row (`used_objective` and `used_spawn`, of one length, one entry
-- for each object), written, left and deleted with it and by the same statements
-- (`gone` and `put`, both reading `saved`), so a stale save changes and deletes no
-- entry, and a quest row the log leaves out takes its entries with it; a row's
-- entries are the whole set, so a save with fewer replaces the stored ones. A row
-- that is not active has NULL in both, and an active row has two arrays, empty while it has
-- counted none (`character_quest_active_has_its_used_objects`). The statement runs after
-- lock_character_for_save.sql in one transaction: a statement takes its snapshot
-- before it waits for a row another save holds, so without the lock a save that
-- waited would delete or keep quest rows by the log the earlier save had not yet
-- written, and leave a quest the later log dropped.
--
-- The action slots are $18, a JSON array with one object for each slot of each
-- action set the character has saved, whose keys are the columns of
-- `character_action_slot`; an empty array writes nothing. A slot that changed is
-- written through the row the fence above matched, so a save the fence refuses
-- writes no slot either; one that did not change is not written or locked (the
-- same filter as the quest rows), and no slot is deleted (a saved set is never
-- un-saved). Two abilities swapped between two
-- slots in one save are two updates of one statement, which the table's unique
-- key accepts because it is checked at the statement's end.
--
-- The tiers are $19, a JSON array with one object for each ability held above tier 1
-- in each action set, whose keys are the columns of `character_ability_tier`. Like the
-- quest log it is the whole list: a tier row the list leaves out is deleted (a tier
-- returned to 1 has no row, and an empty array deletes every one), and a row whose tier
-- changed is written, both only through the row the fence above matched, so a save the
-- fence refuses writes and deletes no tier row either. A row that did not change is not
-- written or locked (the same filter as the quest rows). The rows deleted are not in the
-- list and the rows written are, so the two never touch one row. Two objects for one set and ability fail the statement with an
-- error no check names.
--
-- The AMPs are $20, a JSON array with one object for each AMP held in each action set,
-- whose keys are the columns of `character_action_amp`. It is the whole list as the tiers
-- are: an AMP row the list leaves out is deleted (an empty array deletes every one) and one
-- it names is written, both only through the row the fence above matched. A row has no
-- value but its key, so one already held is not written.
--
-- The wear is $39, a JSON array with one object for each item worn or in the bags that holds
-- durability, whose keys are `item_guid` and `durability_lost`. A row of `character_item` whose
-- loss differs is written, only through the row the fence above matched, so a save the fence
-- refuses writes no item either; a row that does not differ is not written or locked, and no
-- item at another location than 0 (worn) and 1 (the bags) is touched.
with saved as (
  update character
  set
    world_id = $4,
    world_zone_id = $5,
    position_x = $6,
    position_y = $7,
    position_z = $8,
    rotation_yaw = $9,
    rotation_pitch = $10,
    rotation_roll = $11,
    save_sequence = $12,
    health = case when $14 then $13::int end,
    experience = $15::int,
    level = $16::int,
    rest_experience = $21::int,
    soldier_experience = case when $23::bigint < 0 then $23::bigint
      else greatest(soldier_experience, $23::bigint) end,
    settler_experience = case when $24::bigint < 0 then $24::bigint
      else greatest(settler_experience, $24::bigint) end,
    scientist_experience = case when $25::bigint < 0 then $25::bigint
      else greatest(scientist_experience, $25::bigint) end,
    explorer_experience = case when $26::bigint < 0 then $26::bigint
      else greatest(explorer_experience, $26::bigint) end,
    active_action_set = $27::int,
    return_world_id = case when $28 then $29::int end,
    return_world_zone_id = case when $28 then $30::int end,
    return_position_x = case when $28 then $31::real end,
    return_position_y = case when $28 then $32::real end,
    return_position_z = case when $28 then $33::real end,
    return_rotation_yaw = case when $28 then $34::real end,
    return_rotation_pitch = case when $28 then $35::real end,
    return_rotation_roll = case when $28 then $36::real end,
    copy_instance = case when $37 then $38::bigint end,
    last_saved_at = 'epoch'::timestamptz + ($22::bigint::text || ' milliseconds')::interval
  where character_id = $1 and account_id = $2 and session_epoch = $3
    and save_sequence < $12
  returning character_id
),
incoming as (
  select *
  from jsonb_to_recordset($17::jsonb) as quest(
    quest_id integer,
    state smallint,
    completed_at bigint,
    placeholder_objective_id integer,
    tracked boolean,
    done_mask smallint,
    progress bigint[],
    quest_ms_left integer,
    objective_ms_left integer[],
    kill_mask smallint[],
    used_objective smallint[],
    used_spawn integer[]
  )
),
gone as (
  delete from character_quest as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1 from incoming where incoming.quest_id = held.quest_id
    )
),
put as (
  insert into character_quest (
    character_id,
    quest_id,
    state,
    completed_at,
    placeholder_objective_id,
    tracked,
    done_mask,
    progress,
    quest_ms_left,
    objective_ms_left,
    kill_mask,
    used_objective,
    used_spawn
  )
  select
    saved.character_id,
    incoming.quest_id,
    incoming.state,
    to_timestamp(incoming.completed_at),
    incoming.placeholder_objective_id,
    incoming.tracked,
    incoming.done_mask,
    incoming.progress,
    incoming.quest_ms_left,
    incoming.objective_ms_left,
    incoming.kill_mask,
    incoming.used_objective,
    incoming.used_spawn
  from saved
  cross join incoming
  left join character_quest as held
    on held.character_id = saved.character_id
    and held.quest_id = incoming.quest_id
  where held.character_id is null
    or (
      held.state,
      held.completed_at,
      held.placeholder_objective_id,
      held.tracked,
      held.done_mask,
      held.progress,
      held.quest_ms_left,
      held.objective_ms_left,
      held.kill_mask,
      held.used_objective,
      held.used_spawn
    ) is distinct from (
      incoming.state,
      to_timestamp(incoming.completed_at),
      incoming.placeholder_objective_id,
      incoming.tracked,
      incoming.done_mask,
      incoming.progress,
      incoming.quest_ms_left,
      incoming.objective_ms_left,
      incoming.kill_mask,
      incoming.used_objective,
      incoming.used_spawn
    )
  on conflict (character_id, quest_id) do update
  set
    state = excluded.state,
    completed_at = excluded.completed_at,
    placeholder_objective_id = excluded.placeholder_objective_id,
    tracked = excluded.tracked,
    done_mask = excluded.done_mask,
    progress = excluded.progress,
    quest_ms_left = excluded.quest_ms_left,
    objective_ms_left = excluded.objective_ms_left,
    kill_mask = excluded.kill_mask,
    used_objective = excluded.used_objective,
    used_spawn = excluded.used_spawn
),
incoming_slots as (
  select *
  from jsonb_to_recordset($18::jsonb) as slot_row(
    action_set smallint,
    slot smallint,
    spell4_base_id integer
  )
),
put_slots as (
  insert into character_action_slot (
    character_id,
    action_set,
    slot,
    spell4_base_id
  )
  select
    saved.character_id,
    incoming_slots.action_set,
    incoming_slots.slot,
    incoming_slots.spell4_base_id
  from saved
  cross join incoming_slots
  left join character_action_slot as held
    on held.character_id = saved.character_id
    and held.action_set = incoming_slots.action_set
    and held.slot = incoming_slots.slot
  where held.character_id is null
    or held.spell4_base_id is distinct from incoming_slots.spell4_base_id
  on conflict (character_id, action_set, slot) do update
  set spell4_base_id = excluded.spell4_base_id
),
incoming_tiers as (
  select *
  from jsonb_to_recordset($19::jsonb) as tier_row(
    action_set smallint,
    spell4_base_id integer,
    tier smallint
  )
),
gone_tiers as (
  delete from character_ability_tier as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1
      from incoming_tiers
      where incoming_tiers.action_set = held.action_set
        and incoming_tiers.spell4_base_id = held.spell4_base_id
    )
),
put_tiers as (
  insert into character_ability_tier (
    character_id,
    action_set,
    spell4_base_id,
    tier
  )
  select
    saved.character_id,
    incoming_tiers.action_set,
    incoming_tiers.spell4_base_id,
    incoming_tiers.tier
  from saved
  cross join incoming_tiers
  left join character_ability_tier as held
    on held.character_id = saved.character_id
    and held.action_set = incoming_tiers.action_set
    and held.spell4_base_id = incoming_tiers.spell4_base_id
  where held.character_id is null
    or held.tier is distinct from incoming_tiers.tier
  on conflict (character_id, action_set, spell4_base_id) do update
  set tier = excluded.tier
),
incoming_amps as (
  select *
  from jsonb_to_recordset($20::jsonb) as amp_row(
    action_set smallint,
    eldan_augmentation_id integer
  )
),
gone_amps as (
  delete from character_action_amp as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1
      from incoming_amps
      where incoming_amps.action_set = held.action_set
        and incoming_amps.eldan_augmentation_id = held.eldan_augmentation_id
    )
),
put_amps as (
  insert into character_action_amp (
    character_id,
    action_set,
    eldan_augmentation_id
  )
  select
    saved.character_id,
    incoming_amps.action_set,
    incoming_amps.eldan_augmentation_id
  from saved
  cross join incoming_amps
  on conflict (character_id, action_set, eldan_augmentation_id) do nothing
),
incoming_wear as (
  select *
  from jsonb_to_recordset($39::jsonb) as wear_row(
    item_guid bigint,
    durability_lost smallint
  )
),
put_wear as (
  update character_item as held
  set durability_lost = incoming_wear.durability_lost
  from saved
  cross join incoming_wear
  where held.character_id = saved.character_id
    and held.item_guid = incoming_wear.item_guid
    and held.location in (0, 1)
    and held.durability_lost is distinct from incoming_wear.durability_lost
)
select character_id from saved;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.float(arg_6))
  |> pog.parameter(pog.float(arg_7))
  |> pog.parameter(pog.float(arg_8))
  |> pog.parameter(pog.float(arg_9))
  |> pog.parameter(pog.float(arg_10))
  |> pog.parameter(pog.float(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.parameter(pog.bool(arg_14))
  |> pog.parameter(pog.int(arg_15))
  |> pog.parameter(pog.int(arg_16))
  |> pog.parameter(pog.text(json.to_string(arg_17)))
  |> pog.parameter(pog.text(json.to_string(arg_18)))
  |> pog.parameter(pog.text(json.to_string(arg_19)))
  |> pog.parameter(pog.text(json.to_string(arg_20)))
  |> pog.parameter(pog.int(arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.parameter(pog.int(arg_23))
  |> pog.parameter(pog.int(arg_24))
  |> pog.parameter(pog.int(arg_25))
  |> pog.parameter(pog.int(arg_26))
  |> pog.parameter(pog.int(arg_27))
  |> pog.parameter(pog.bool(arg_28))
  |> pog.parameter(pog.int(arg_29))
  |> pog.parameter(pog.int(arg_30))
  |> pog.parameter(pog.float(arg_31))
  |> pog.parameter(pog.float(arg_32))
  |> pog.parameter(pog.float(arg_33))
  |> pog.parameter(pog.float(arg_34))
  |> pog.parameter(pog.float(arg_35))
  |> pog.parameter(pog.float(arg_36))
  |> pog.parameter(pog.bool(arg_37))
  |> pog.parameter(pog.int(arg_38))
  |> pog.parameter(pog.text(json.to_string(arg_39)))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_player_report` query
/// defined in `./src/genesis_prime/platform/store/sql/save_player_report.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SavePlayerReportRow {
  SavePlayerReportRow(report_id: Int)
}

/// Stores one report of the character `$1` about the character `$2` and returns the new row's
/// id: `$3` is the reason, `$4` the source, `$5` the unit the report was made on (0 for none,
/// stored as null: the store's worker sends an absent value as 0, since squirrel's generated
/// function takes no Option, so the nullif is the one place that turns it back), `$6` the days
/// from now of the report's time, `$7` whether the reporter asked to ignore the player
/// permanently and `$8` the text. A value the table's checks refuse stores nothing and fails with
/// the check's name; so does a reported character that is gone.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_player_report(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Float,
  arg_7: Bool,
  arg_8: String,
) -> Result(pog.Returned(SavePlayerReportRow), pog.QueryError) {
  let decoder = {
    use report_id <- decode.field(0, decode.int)
    decode.success(SavePlayerReportRow(report_id:))
  }

  "-- Stores one report of the character `$1` about the character `$2` and returns the new row's
-- id: `$3` is the reason, `$4` the source, `$5` the unit the report was made on (0 for none,
-- stored as null: the store's worker sends an absent value as 0, since squirrel's generated
-- function takes no Option, so the nullif is the one place that turns it back), `$6` the days
-- from now of the report's time, `$7` whether the reporter asked to ignore the player
-- permanently and `$8` the text. A value the table's checks refuse stores nothing and fails with
-- the check's name; so does a reported character that is gone.
insert into support_report (kind, character_id, reported_character_id, reason, source, unit_id, days_from_now, ignore_permanently, text)
values ('player', $1, $2, $3, $4, nullif($5::bigint, 0), $6, $7, $8)
returning report_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.float(arg_6))
  |> pog.parameter(pog.bool(arg_7))
  |> pog.parameter(pog.text(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_residence_plug` query
/// defined in `./src/genesis_prime/platform/store/sql/save_residence_plug.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveResidencePlugRow {
  SaveResidencePlugRow(residence_id: Int)
}

/// Stores the plug $7 for plot $5 of the residence $4, only while the residence is the character
/// $1's of the account $2, the login of the epoch $3 is its current one and the plot holds the
/// plug $6, the one that login knows (0 is no row). Answers the residence id when it wrote.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_residence_plug(
  db: pog.Connection,
  c_haracter_id: Int,
  c_account_id: Int,
  c_session_epoch: Int,
  r_esidence_id: Int,
  p_lot_index: Int,
  p_housing_plug_item_id: Int,
  arg_7: Int,
) -> Result(pog.Returned(SaveResidencePlugRow), pog.QueryError) {
  let decoder = {
    use residence_id <- decode.field(0, decode.int)
    decode.success(SaveResidencePlugRow(residence_id:))
  }

  "-- Stores the plug $7 for plot $5 of the residence $4, only while the residence is the character
-- $1's of the account $2, the login of the epoch $3 is its current one and the plot holds the
-- plug $6, the one that login knows (0 is no row). Answers the residence id when it wrote.
with owned as (
  select r.residence_id
  from residence r
  join character c on c.character_id = r.character_id
  where c.character_id = $1
    and c.account_id = $2
    and c.session_epoch = $3
    and r.residence_id = $4
)
insert into residence_plug (residence_id, plot_index, housing_plug_item_id)
select owned.residence_id, $5::int, $7::int
from owned
where $6::int = 0
  or exists (
    select 1
    from residence_plug p
    where p.residence_id = owned.residence_id
      and p.plot_index = $5
      and p.housing_plug_item_id = $6
  )
on conflict (residence_id, plot_index) do update
  set housing_plug_item_id = excluded.housing_plug_item_id
  where residence_plug.housing_plug_item_id = $6
returning residence_id;
"
  |> pog.query
  |> pog.parameter(pog.int(c_haracter_id))
  |> pog.parameter(pog.int(c_account_id))
  |> pog.parameter(pog.int(c_session_epoch))
  |> pog.parameter(pog.int(r_esidence_id))
  |> pog.parameter(pog.int(p_lot_index))
  |> pog.parameter(pog.int(p_housing_plug_item_id))
  |> pog.parameter(pog.int(arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_shown_title` query
/// defined in `./src/genesis_prime/platform/store/sql/save_shown_title.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveShownTitleRow {
  SaveShownTitleRow(held: Int)
}

/// The title the character `$1` of the account `$2` shows is set to `$4` (0 shows none). It changes
/// only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql). The same title
/// saved again leaves the row as it is and is held all the same. A refusing check of the table
/// (character_shown_title_id_fits_14_bits) raises, which rolls the transaction back.
/// The account's id is in the statement, as for a load.
/// The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
/// character another login holds.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_shown_title(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(SaveShownTitleRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SaveShownTitleRow(held:))
  }

  "-- The title the character `$1` of the account `$2` shows is set to `$4` (0 shows none). It changes
-- only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). The same title
-- saved again leaves the row as it is and is held all the same. A refusing check of the table
-- (character_shown_title_id_fits_14_bits) raises, which rolls the transaction back.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with written as (
  update character
  set shown_title_id = $4::int
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from written;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `save_support_report` query
/// defined in `./src/genesis_prime/platform/store/sql/save_support_report.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SaveSupportReportRow {
  SaveSupportReportRow(report_id: Int)
}

/// Stores one bug report or suggestion of the character `$2` and returns the new row's id. `$1`
/// is the kind ('bug' or 'suggestion'). A subcategory, a unit or a quest the client sent as 0
/// (`$3`, `$4`, `$5`) is stored as null, for none: the store's worker sends an absent value as 0,
/// since squirrel's generated function takes no Option, so the nullif is the one place that
/// turns it back. A text or a combination of kind and
/// subcategory the table's checks refuse stores nothing and fails with the check's name; so does
/// a character that is gone.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn save_support_report(
  db: pog.Connection,
  arg_1: String,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: String,
) -> Result(pog.Returned(SaveSupportReportRow), pog.QueryError) {
  let decoder = {
    use report_id <- decode.field(0, decode.int)
    decode.success(SaveSupportReportRow(report_id:))
  }

  "-- Stores one bug report or suggestion of the character `$2` and returns the new row's id. `$1`
-- is the kind ('bug' or 'suggestion'). A subcategory, a unit or a quest the client sent as 0
-- (`$3`, `$4`, `$5`) is stored as null, for none: the store's worker sends an absent value as 0,
-- since squirrel's generated function takes no Option, so the nullif is the one place that
-- turns it back. A text or a combination of kind and
-- subcategory the table's checks refuse stores nothing and fails with the check's name; so does
-- a character that is gone.
insert into support_report (kind, character_id, subcategory_id, unit_id, quest_id, text)
values ($1, $2, nullif($3::int, 0), nullif($4::bigint, 0), nullif($5::bigint, 0), $6)
returning report_id;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.text(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `search_market_auctions` query
/// defined in `./src/genesis_prime/platform/store/sql/search_market_auctions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SearchMarketAuctionsRow {
  SearchMarketAuctionsRow(auction_id: Int, total: Int)
}

/// The ids of one page of the auctions with time left and a seller that match, each with how
/// many match in all. `$1`, `$2` and `$3` are the Item2 family, category and type, 0 for any, and `$4` the
/// Item2 ids, empty for any. `$5` with `$6` are UnitProperty2 ids with the least value each,
/// `$7` with `$8` with the most; a property the item does not give is 0. `$9` to `$10` are the
/// item levels and `$11` to `$12` the qualities. `$13` with `$14` are rune slot types with the
/// least count of each. `$15` is the most buyout, 0 for none, which leaves out an auction with
/// no buyout. `$16`, `$17`, `$18`, `$19` and `$20` are the race, class, faction, level and
/// class proficiencies of who must be able to use the item, 0 for one not asked. `$21` is the
/// order (0 minimum bid, 1 buyout, 2 time left, 3 the value of the property `$23`), reversed
/// when `$22`. Guesses of the server's: the minimum bid's order is by the larger of the minimum
/// and the current bid, an auction with no buyout is last in both directions of the buyout's
/// order, a property the item does not give orders as 0, and equal ones go by id. `$24` is the
/// page's size and `$25` how many it skips.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn search_market_auctions(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Float),
  arg_7: List(Int),
  arg_8: List(Float),
  arg_9: Int,
  arg_10: Int,
  arg_11: Int,
  arg_12: Int,
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: Int,
  arg_16: Int,
  arg_17: Int,
  arg_18: Int,
  arg_19: Int,
  arg_20: Int,
  arg_21: Int,
  arg_22: Bool,
  arg_23: Int,
  arg_24: Int,
  arg_25: Int,
) -> Result(pog.Returned(SearchMarketAuctionsRow), pog.QueryError) {
  let decoder = {
    use auction_id <- decode.field(0, decode.int)
    use total <- decode.field(1, decode.int)
    decode.success(SearchMarketAuctionsRow(auction_id:, total:))
  }

  "-- The ids of one page of the auctions with time left and a seller that match, each with how
-- many match in all. `$1`, `$2` and `$3` are the Item2 family, category and type, 0 for any, and `$4` the
-- Item2 ids, empty for any. `$5` with `$6` are UnitProperty2 ids with the least value each,
-- `$7` with `$8` with the most; a property the item does not give is 0. `$9` to `$10` are the
-- item levels and `$11` to `$12` the qualities. `$13` with `$14` are rune slot types with the
-- least count of each. `$15` is the most buyout, 0 for none, which leaves out an auction with
-- no buyout. `$16`, `$17`, `$18`, `$19` and `$20` are the race, class, faction, level and
-- class proficiencies of who must be able to use the item, 0 for one not asked. `$21` is the
-- order (0 minimum bid, 1 buyout, 2 time left, 3 the value of the property `$23`), reversed
-- when `$22`. Guesses of the server's: the minimum bid's order is by the larger of the minimum
-- and the current bid, an auction with no buyout is last in both directions of the buyout's
-- order, a property the item does not give orders as 0, and equal ones go by id. `$24` is the
-- page's size and `$25` how many it skips.
select
  auction.auction_id,
  count(*) over ()::int as total
from market_auction as auction
where auction.ends_at > now()
  and auction.seller_id is not null
  and ($1::int = 0 or auction.family = $1)
  and ($2::int = 0 or auction.category = $2)
  and ($3::int = 0 or auction.item_type = $3)
  and (cardinality($4::int[]) = 0 or auction.item2_id = any($4::int[]))
  and not exists (
    select 1
    from unnest($5::int[], $6::real[]) as asked (property_id, bound)
    where coalesce(auction.property_values[array_position(auction.property_ids, asked.property_id)], 0)
      < asked.bound
  )
  and not exists (
    select 1
    from unnest($7::int[], $8::real[]) as asked (property_id, bound)
    where coalesce(auction.property_values[array_position(auction.property_ids, asked.property_id)], 0)
      > asked.bound
  )
  and auction.item_level between $9::int and $10::int
  and auction.quality between $11::int and $12::int
  and not exists (
    select 1
    from unnest($13::int[], $14::bigint[]) as asked (rune_type, least)
    where (
      select count(*)
      from unnest(auction.rune_types) as slot (rune_type)
      where slot.rune_type = asked.rune_type
    ) < asked.least
  )
  and ($15::bigint = 0 or auction.buyout between 1 and $15)
  and ($16::int = 0 or auction.race_mask = 0 or auction.race_mask & (1 << ($16 - 1)) <> 0)
  and ($17::int = 0 or auction.class_mask = 0 or auction.class_mask & (1 << ($17 - 1)) <> 0)
  and ($18::int = 0 or auction.faction_id = 0 or auction.faction_id = $18)
  and ($19::bigint = 0 or auction.required_level <= $19)
  and ($20::int = 0 or auction.proficiency_mask = 0 or auction.proficiency_mask & $20 <> 0)
order by
  case when $21::int = 1 then auction.buyout = 0 end,
  case when $21 = 0 and not $22::bool then greatest(auction.min_bid, auction.current_bid) end,
  case when $21 = 0 and $22 then greatest(auction.min_bid, auction.current_bid) end desc,
  case when $21 = 1 and not $22 then auction.buyout end,
  case when $21 = 1 and $22 then auction.buyout end desc,
  case when $21 = 2 and not $22 then auction.ends_at end,
  case when $21 = 2 and $22 then auction.ends_at end desc,
  case when $21 = 3 and not $22 then
    coalesce(auction.property_values[array_position(auction.property_ids, $23::int)], 0) end,
  case when $21 = 3 and $22 then
    coalesce(auction.property_values[array_position(auction.property_ids, $23)], 0) end desc,
  auction.auction_id
limit $24 offset $25;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.int(arg_15))
  |> pog.parameter(pog.int(arg_16))
  |> pog.parameter(pog.int(arg_17))
  |> pog.parameter(pog.int(arg_18))
  |> pog.parameter(pog.int(arg_19))
  |> pog.parameter(pog.int(arg_20))
  |> pog.parameter(pog.int(arg_21))
  |> pog.parameter(pog.bool(arg_22))
  |> pog.parameter(pog.int(arg_23))
  |> pog.parameter(pog.int(arg_24))
  |> pog.parameter(pog.int(arg_25))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `see_account_invite` query
/// defined in `./src/genesis_prime/platform/store/sql/see_account_invite.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SeeAccountInviteRow {
  SeeAccountInviteRow(held: Int)
}

/// Marks the invite `$4` that the account `$5` sent the account `$2` as seen, only while the
/// character `$1` is the account `$2`'s and at the login `$3`. `held` is 0 when the login has
/// moved on, and then nothing changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn see_account_invite(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  invite_id: Int,
  inviter_account_id: Int,
) -> Result(pog.Returned(SeeAccountInviteRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    decode.success(SeeAccountInviteRow(held:))
  }

  "-- Marks the invite `$4` that the account `$5` sent the account `$2` as seen, only while the
-- character `$1` is the account `$2`'s and at the login `$3`. `held` is 0 when the login has
-- moved on, and then nothing changed.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
marked as (
  update account_friend_invite
  set seen = true
  where invite_id = $4
    and invitee_account_id = $2
    and inviter_account_id = $5
    and exists (select 1 from held)
)
select count(*)::int as held
from held;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(invite_id))
  |> pog.parameter(pog.int(inviter_account_id))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `select_one` query
/// defined in `./src/genesis_prime/platform/store/sql/select_one.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SelectOneRow {
  SelectOneRow(one: Int)
}

/// The readiness probe: a read that needs no table, so it succeeds exactly when
/// the pool can run a query on a connection.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn select_one(
  db: pog.Connection,
) -> Result(pog.Returned(SelectOneRow), pog.QueryError) {
  let decoder = {
    use one <- decode.field(0, decode.int)
    decode.success(SelectOneRow(one:))
  }

  "-- The readiness probe: a read that needs no table, so it succeeds exactly when
-- the pool can run a query on a connection.
select 1 as one;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `sell_to_vendor` query
/// defined in `./src/genesis_prime/platform/store/sql/sell_to_vendor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SellToVendorRow {
  SellToVendorRow(
    amount: Int,
    item_guid: Int,
    random_stats: Int,
    charges: Int,
    item_flags: Int,
    expires_at_unix_ms: Int,
    refund_until_unix_ms: Int,
    refund_unit_price: Int,
    refund_currency_type_id: Int,
    durability_lost: Int,
    core_item2_id: Option(Int),
    property_ids: Option(List(Int)),
    socket_charges: Option(List(Int)),
    charge_step: Option(Int),
    split: Option(Int),
    crafter_character_id: Option(Int),
    rune_slot_word: Option(Int),
    rune_item_ids: Option(List(Int)),
  )
}

/// A sale to a vendor, all or none, in one statement: the amount the character `$1` of the
/// account `$2` holds of the currency type `$4` is set to `$6` (its row is made when the
/// character holds none), each stack of the lists `$7` to `$10` at the same position (an
/// item's guid, the location it is held at, the count it is held with, the count sold) that
/// is sold whole (the count sold is the count held) is deleted, and each that is sold in
/// part is lowered by the count sold. It changes only while the character is still held by
/// the login that asks, that is while its `session_epoch` ($3) is still the one that login
/// was told (load_character.sql), only while the character holds exactly `$5` of that
/// currency (the total the login holds, a missing row being 0) and not more than `$6`, and
/// only when every stack named is the character's, at the location named, with the count it
/// is held with; a stack that is missing, that another login moved or that holds another
/// count stops the whole sale, and it changes nothing and returns no row. The account's id
/// is in the statement, as for a load. The rows it returns are one for each stack sold,
/// each with the amount after the sale and the stack's random-stat word, charges, flags byte, moment it runs
/// out, lost durability and refund as the database held them (-1 for an item that does not run out, which the union's
/// column would otherwise type as never NULL), which the buyback entry keeps (a sale names at least one stack).
/// The columns after them are the stack's crafted_item row, all NULL for an item no one crafted;
/// the row itself stays, for the buy back that names the item's id again. So with its item_runes
/// row, in the last two columns.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn sell_to_vendor(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
) -> Result(pog.Returned(SellToVendorRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.int)
    use random_stats <- decode.field(2, decode.int)
    use charges <- decode.field(3, decode.int)
    use item_flags <- decode.field(4, decode.int)
    use expires_at_unix_ms <- decode.field(5, decode.int)
    use refund_until_unix_ms <- decode.field(6, decode.int)
    use refund_unit_price <- decode.field(7, decode.int)
    use refund_currency_type_id <- decode.field(8, decode.int)
    use durability_lost <- decode.field(9, decode.int)
    use core_item2_id <- decode.field(10, decode.optional(decode.int))
    use property_ids <- decode.field(
      11,
      decode.optional(decode.list(decode.int)),
    )
    use socket_charges <- decode.field(
      12,
      decode.optional(decode.list(decode.int)),
    )
    use charge_step <- decode.field(13, decode.optional(decode.int))
    use split <- decode.field(14, decode.optional(decode.int))
    use crafter_character_id <- decode.field(15, decode.optional(decode.int))
    use rune_slot_word <- decode.field(16, decode.optional(decode.int))
    use rune_item_ids <- decode.field(
      17,
      decode.optional(decode.list(decode.int)),
    )
    decode.success(SellToVendorRow(
      amount:,
      item_guid:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
      refund_until_unix_ms:,
      refund_unit_price:,
      refund_currency_type_id:,
      durability_lost:,
      core_item2_id:,
      property_ids:,
      socket_charges:,
      charge_step:,
      split:,
      crafter_character_id:,
      rune_slot_word:,
      rune_item_ids:,
    ))
  }

  "-- A sale to a vendor, all or none, in one statement: the amount the character `$1` of the
-- account `$2` holds of the currency type `$4` is set to `$6` (its row is made when the
-- character holds none), each stack of the lists `$7` to `$10` at the same position (an
-- item's guid, the location it is held at, the count it is held with, the count sold) that
-- is sold whole (the count sold is the count held) is deleted, and each that is sold in
-- part is lowered by the count sold. It changes only while the character is still held by
-- the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql), only while the character holds exactly `$5` of that
-- currency (the total the login holds, a missing row being 0) and not more than `$6`, and
-- only when every stack named is the character's, at the location named, with the count it
-- is held with; a stack that is missing, that another login moved or that holds another
-- count stops the whole sale, and it changes nothing and returns no row. The account's id
-- is in the statement, as for a load. The rows it returns are one for each stack sold,
-- each with the amount after the sale and the stack's random-stat word, charges, flags byte, moment it runs
-- out, lost durability and refund as the database held them (-1 for an item that does not run out, which the union's
-- column would otherwise type as never NULL), which the buyback entry keeps (a sale names at least one stack).
-- The columns after them are the stack's crafted_item row, all NULL for an item no one crafted;
-- the row itself stays, for the buy back that names the item's id again. So with its item_runes
-- row, in the last two columns.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with sold as (
  select sale.item_guid, sale.location, sale.held_count, sale.sold_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as sale (item_guid, location, held_count, sold_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= $5
    and (
      select count(*)
      from sold
      join character_item as held on held.item_guid = sold.item_guid
      where held.character_id = $1
        and held.location = sold.location
        and held.stack_count = sold.held_count
        and sold.sold_count >= 1
        and sold.sold_count <= sold.held_count
    ) = (select count(*) from sold)
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
),
removed as (
  delete from character_item as held
  using sold
  where held.item_guid = sold.item_guid
    and held.character_id = $1
    and sold.sold_count = sold.held_count
    and exists (select 1 from allowed)
  returning held.item_guid, held.random_stats, held.charges, held.item_flags, held.expires_at_unix_ms, held.refund_until_unix_ms, held.refund_unit_price, held.refund_currency_type_id, held.durability_lost
),
lowered as (
  update character_item as held
  set stack_count = sold.held_count - sold.sold_count
  from sold
  where held.item_guid = sold.item_guid
    and held.character_id = $1
    and sold.sold_count < sold.held_count
    and exists (select 1 from allowed)
  returning held.item_guid, held.random_stats, held.charges, held.item_flags, held.expires_at_unix_ms, held.refund_until_unix_ms, held.refund_unit_price, held.refund_currency_type_id, held.durability_lost
)
select
  paid.amount as amount,
  gone.item_guid,
  gone.random_stats,
  gone.charges,
  gone.item_flags::int as item_flags,
  coalesce(gone.expires_at_unix_ms, -1) as expires_at_unix_ms,
  coalesce(gone.refund_until_unix_ms, -1) as refund_until_unix_ms,
  coalesce(gone.refund_unit_price, -1) as refund_unit_price,
  coalesce(gone.refund_currency_type_id, -1) as refund_currency_type_id,
  gone.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from paid
join (
  select item_guid, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost from removed
  union all
  select item_guid, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost from lowered
) as gone on true
left join crafted_item as crafted on crafted.item_guid = gone.item_guid
left join item_runes as runes on runes.item_guid = gone.item_guid
order by gone.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `send_exchange_letter` query
/// defined in `./src/genesis_prime/platform/store/sql/send_exchange_letter.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SendExchangeLetterRow {
  SendExchangeLetterRow(mail_id: Int)
}

/// A letter of the commodity exchange, of the auction house or of a disbanded guild's bank to
/// the character `$1`: the body
/// `$2`, the credits `$3` and the kind `$4`, with no sender and no subject, due at once, not
/// returnable and never running out, however much mail the character holds. It returns the
/// mail's id.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn send_exchange_letter(
  db: pog.Connection,
  arg_1: Int,
  arg_2: String,
  arg_3: Int,
  arg_4: Int,
) -> Result(pog.Returned(SendExchangeLetterRow), pog.QueryError) {
  let decoder = {
    use mail_id <- decode.field(0, decode.int)
    decode.success(SendExchangeLetterRow(mail_id:))
  }

  "-- A letter of the commodity exchange, of the auction house or of a disbanded guild's bank to
-- the character `$1`: the body
-- `$2`, the credits `$3` and the kind `$4`, with no sender and no subject, due at once, not
-- returnable and never running out, however much mail the character holds. It returns the
-- mail's id.
insert into character_mail (recipient_id, subject, body, gift_credits, kind, returnable)
values ($1, '', $2, $3, $4, false)
returning mail_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `send_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/send_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SendMailRow {
  SendMailRow(held: Int, mail_id: Int, amount: Int)
}

/// A mail sent, all or none, in one statement: the character `$1` of the account `$2` lowers the
/// amount it holds of the currency type `$4` by `$6`, the price of the mail and the credits `$11`
/// it carries together, and one mail row is inserted for the character `$7` with the sender `$1`,
/// the subject `$8`, the body `$9` and the credits `$11`, asking `$13` credits for its goods, due
/// `$10` seconds after it is sent and running out `$12` days after it is sent. A character `$7`
/// that holds `$14` mails that have not run out, due or not, takes no more. It changes only while
/// the character is still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql), only while the character holds exactly
/// `$5` of that currency (the total the login holds) and at least `$6`; otherwise it changes
/// nothing. A character with no row for
/// the currency holds 0 of it, so it passes only at a `$6` of 0, and then the statement makes the
/// row at 0. The account's id is in the statement, as for a load. A refusing check or foreign key
/// of the table (character_mail_recipient_exists, character_mail_subject_fits,
/// character_mail_body_fits) raises, which rolls the transaction back, so the cost is not taken
/// when the mail is not stored.
/// The row it returns says whether the statement found the character held with the credits
/// (`held`, 0 or 1), the mail's id and the amount the character holds after the cost. They are 0,
/// 0 and 0 when it is not held.
///
/// The mail's items follow by move_items_to_mail.sql in the same transaction.
///
/// The statement runs after lock_character_for_save.sql and lock_mail_inbox.sql in one
/// transaction, so it waits for a login that is raising the epoch and then reads the epoch that
/// login stored, and counts the mail of every send before it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn send_mail(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  recipient_id: Int,
  arg_8: String,
  arg_9: String,
  arg_10: Int,
  arg_11: Int,
  arg_12: Int,
  arg_13: Int,
  arg_14: Int,
) -> Result(pog.Returned(SendMailRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use mail_id <- decode.field(1, decode.int)
    use amount <- decode.field(2, decode.int)
    decode.success(SendMailRow(held:, mail_id:, amount:))
  }

  "-- A mail sent, all or none, in one statement: the character `$1` of the account `$2` lowers the
-- amount it holds of the currency type `$4` by `$6`, the price of the mail and the credits `$11`
-- it carries together, and one mail row is inserted for the character `$7` with the sender `$1`,
-- the subject `$8`, the body `$9` and the credits `$11`, asking `$13` credits for its goods, due
-- `$10` seconds after it is sent and running out `$12` days after it is sent. A character `$7`
-- that holds `$14` mails that have not run out, due or not, takes no more. It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), only while the character holds exactly
-- `$5` of that currency (the total the login holds) and at least `$6`; otherwise it changes
-- nothing. A character with no row for
-- the currency holds 0 of it, so it passes only at a `$6` of 0, and then the statement makes the
-- row at 0. The account's id is in the statement, as for a load. A refusing check or foreign key
-- of the table (character_mail_recipient_exists, character_mail_subject_fits,
-- character_mail_body_fits) raises, which rolls the transaction back, so the cost is not taken
-- when the mail is not stored.
-- The row it returns says whether the statement found the character held with the credits
-- (`held`, 0 or 1), the mail's id and the amount the character holds after the cost. They are 0,
-- 0 and 0 when it is not held.
--
-- The mail's items follow by move_items_to_mail.sql in the same transaction.
--
-- The statement runs after lock_character_for_save.sql and lock_mail_inbox.sql in one
-- transaction, so it waits for a login that is raising the epoch and then reads the epoch that
-- login stored, and counts the mail of every send before it.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= 0
    and $5 >= $6
    and $11::bigint between 0 and $6
    and (
      select count(*)
      from character_mail
      where recipient_id = $7
        and (expires_at is null or expires_at > now())
    ) < $14
),
spent as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, 0
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = character_currency.amount - $6
  returning amount
),
made as (
  insert into character_mail (recipient_id, sender_id, subject, body, deliver_at, gift_credits, expires_at, cod_credits)
  select
    $7, allowed.character_id, $8, $9, now() + ($10::int * interval '1 second'), $11::bigint,
    now() + ($12::int * interval '1 day'), $13::bigint
  from allowed
  returning mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select mail_id from made), 0)::bigint as mail_id,
  coalesce((select amount from spent), 0)::bigint as amount;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(recipient_id))
  |> pog.parameter(pog.text(arg_8))
  |> pog.parameter(pog.text(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.parameter(pog.int(arg_11))
  |> pog.parameter(pog.int(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.parameter(pog.int(arg_14))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `send_payment_mail` query
/// defined in `./src/genesis_prime/platform/store/sql/send_payment_mail.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SendPaymentMailRow {
  SendPaymentMailRow(name: String)
}

/// The mail that brings the price `$3` of a cash on delivery from the buyer `$2` to the seller
/// `$1`: due at once, with no texts of its own (kind 1), not returnable and never running out. It
/// returns the seller's name.
///
/// It runs after pay_mail.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn send_payment_mail(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
) -> Result(pog.Returned(SendPaymentMailRow), pog.QueryError) {
  let decoder = {
    use name <- decode.field(0, decode.string)
    decode.success(SendPaymentMailRow(name:))
  }

  "-- The mail that brings the price `$3` of a cash on delivery from the buyer `$2` to the seller
-- `$1`: due at once, with no texts of its own (kind 1), not returnable and never running out. It
-- returns the seller's name.
--
-- It runs after pay_mail.sql in one transaction.
with made as (
  insert into character_mail (recipient_id, sender_id, subject, body, gift_credits, kind, returnable)
  values ($1, $2, '', '', $3, 1, false)
  returning recipient_id
)
select character.name
from made
join character on character.character_id = made.recipient_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_account_currency` query
/// defined in `./src/genesis_prime/platform/store/sql/set_account_currency.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetAccountCurrencyRow {
  SetAccountCurrencyRow(amount: Int)
}

/// An account currency set to a total, in one statement: the amount the account `$2` holds of
/// the account currency type `$4` is set to `$6` (its row is made when the account holds none;
/// the total may be lower than the one held). It changes only while the character `$1` of the
/// account is still held by the login that asks, that is while its `session_epoch` ($3) is still
/// the one that login was told (load_character.sql), and only while the account holds exactly
/// `$5` of that currency (the total the login holds, a missing row being 0); otherwise it
/// changes nothing and returns no row. The account's id is in the statement, as for a load.
/// The row it returns holds the amount after the change.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored. That lock is the
/// character's, and the total is the account's, shared by its other characters, whose own
/// statements do not wait for this one: the update's own condition on the amount, which a
/// concurrent change of the row makes false, keeps a total another character's session saved
/// meanwhile (turn-in's add_account_currency.sql) from being overwritten with one that was set
/// from the older amount.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_account_currency(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_account_currency_type_id: Int,
  account_currency_amount: Int,
  arg_6: Int,
) -> Result(pog.Returned(SetAccountCurrencyRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    decode.success(SetAccountCurrencyRow(amount:))
  }

  "-- An account currency set to a total, in one statement: the amount the account `$2` holds of
-- the account currency type `$4` is set to `$6` (its row is made when the account holds none;
-- the total may be lower than the one held). It changes only while the character `$1` of the
-- account is still held by the login that asks, that is while its `session_epoch` ($3) is still
-- the one that login was told (load_character.sql), and only while the account holds exactly
-- `$5` of that currency (the total the login holds, a missing row being 0); otherwise it
-- changes nothing and returns no row. The account's id is in the statement, as for a load.
-- The row it returns holds the amount after the change.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. That lock is the
-- character's, and the total is the account's, shared by its other characters, whose own
-- statements do not wait for this one: the update's own condition on the amount, which a
-- concurrent change of the row makes false, keeps a total another character's session saved
-- meanwhile (turn-in's add_account_currency.sql) from being overwritten with one that was set
-- from the older amount.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from account_currency as held
      where held.account_id = character.account_id
        and held.account_currency_type_id = $4
    ), 0) = $5
)
insert into account_currency (account_id, account_currency_type_id, amount)
select allowed.account_id, $4, $6
from allowed
on conflict (account_id, account_currency_type_id) do update
  set amount = excluded.amount
  where account_currency.amount = $5
returning amount;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_account_currency_type_id))
  |> pog.parameter(pog.int(account_currency_amount))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_account_friend_note` query
/// defined in `./src/genesis_prime/platform/store/sql/set_account_friend_note.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetAccountFriendNoteRow {
  SetAccountFriendNoteRow(held: Int, noted: Option(String))
}

/// The note `$5` written on the friendship `$4` of the account `$2`, on the account's own row
/// alone, only while the character `$1` is the account's and at the login `$3` (its
/// `session_epoch`, as load_character.sql told that login). The row it returns says how many
/// characters the statement found (`held`, 0 or 1): held 0 changed nothing. `noted` is null
/// when the account has no friendship of that id.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
/// that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_account_friend_note(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  friendship_id: Int,
  private_note: String,
) -> Result(pog.Returned(SetAccountFriendNoteRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use noted <- decode.field(1, decode.optional(decode.string))
    decode.success(SetAccountFriendNoteRow(held:, noted:))
  }

  "-- The note `$5` written on the friendship `$4` of the account `$2`, on the account's own row
-- alone, only while the character `$1` is the account's and at the login `$3` (its
-- `session_epoch`, as load_character.sql told that login). The row it returns says how many
-- characters the statement found (`held`, 0 or 1): held 0 changed nothing. `noted` is null
-- when the account has no friendship of that id.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
-- that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
noted as (
  update account_friendship as friendship
  set private_note = $5
  from allowed
  where friendship.account_id = allowed.account_id
    and friendship.friendship_id = $4
  returning friendship.private_note
)
select
  (select count(*)::int from allowed) as held,
  (select noted.private_note from noted) as \"noted?\";
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(friendship_id))
  |> pog.parameter(pog.text(private_note))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_character_friendship_note` query
/// defined in `./src/genesis_prime/platform/store/sql/set_character_friendship_note.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetCharacterFriendshipNoteRow {
  SetCharacterFriendshipNoteRow(held: Int, changed: Int)
}

/// The note of an entry changed in place, in one statement: the entry `$4` of the character `$1`
/// of the account `$2` gets the note `$5`, and its id and type stay. It changes only while the
/// character is still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql). The entry is found by its id and its
/// owner, so another character's entry is not found; an entry that already has the note is
/// rewritten with the same value and counts as changed. The account's id is in the statement, as
/// for a load. A note the table refuses (character_friendship_note_fits_the_client) raises, which
/// rolls the transaction back.
/// The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
/// entries it found (`changed`, 0 or 1): held 0 is a character another login holds, held 1 and
/// changed 0 an id that the character does not hold.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_character_friendship_note(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_friendship_friendship_id: Int,
  note: String,
) -> Result(pog.Returned(SetCharacterFriendshipNoteRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use changed <- decode.field(1, decode.int)
    decode.success(SetCharacterFriendshipNoteRow(held:, changed:))
  }

  "-- The note of an entry changed in place, in one statement: the entry `$4` of the character `$1`
-- of the account `$2` gets the note `$5`, and its id and type stay. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql). The entry is found by its id and its
-- owner, so another character's entry is not found; an entry that already has the note is
-- rewritten with the same value and counts as changed. The account's id is in the statement, as
-- for a load. A note the table refuses (character_friendship_note_fits_the_client) raises, which
-- rolls the transaction back.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
-- entries it found (`changed`, 0 or 1): held 0 is a character another login holds, held 1 and
-- changed 0 an id that the character does not hold.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
changed as (
  update character_friendship
  set note = $5
  from allowed
  where character_friendship.friendship_id = $4
    and character_friendship.character_id = allowed.character_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from changed)::int as changed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_friendship_friendship_id))
  |> pog.parameter(pog.text(note))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_currency` query
/// defined in `./src/genesis_prime/platform/store/sql/set_currency.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetCurrencyRow {
  SetCurrencyRow(amount: Int)
}

/// A currency set to a total, in one statement: the amount the character `$1` of the account
/// `$2` holds of the currency type `$4` is set to `$6` (its row is made when the character
/// holds none; the total may be lower than the one held). It changes only while the character
/// is still held by the login that asks, that is while its `session_epoch` ($3) is still the
/// one that login was told (load_character.sql), and only while the character holds exactly
/// `$5` of that currency (the total the login holds, a missing row being 0); otherwise it
/// changes nothing and returns no row. The account's id is in the statement, as for a load.
/// The row it returns holds the amount after the change.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for
/// a login that is raising the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_currency(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
) -> Result(pog.Returned(SetCurrencyRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    decode.success(SetCurrencyRow(amount:))
  }

  "-- A currency set to a total, in one statement: the amount the character `$1` of the account
-- `$2` holds of the currency type `$4` is set to `$6` (its row is made when the character
-- holds none; the total may be lower than the one held). It changes only while the character
-- is still held by the login that asks, that is while its `session_epoch` ($3) is still the
-- one that login was told (load_character.sql), and only while the character holds exactly
-- `$5` of that currency (the total the login holds, a missing row being 0); otherwise it
-- changes nothing and returns no row. The account's id is in the statement, as for a load.
-- The row it returns holds the amount after the change.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
)
insert into character_currency (character_id, currency_type_id, amount)
select allowed.character_id, $4, $6
from allowed
on conflict (character_id, currency_type_id) do update
  set amount = excluded.amount
returning amount;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The banner of the guild `$1` becomes `$2`, twelve numbers.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_banner(
  db: pog.Connection,
  arg_1: Int,
  banner: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The banner of the guild `$1` becomes `$2`, twelve numbers.
update \"character\".guild
set banner = $2
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, banner))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The flags word of the guild `$1` becomes `$2`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_flags(
  db: pog.Connection,
  arg_1: Int,
  flags: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The flags word of the guild `$1` becomes `$2`.
update \"character\".guild
set flags = $2
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(flags))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Each guild of `$1` takes the influence of `$2` and has had `$3` of today's (UTC) bonus pool,
/// the three lists read side by side.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_influence(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(Int),
  arg_3: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Each guild of `$1` takes the influence of `$2` and has had `$3` of today's (UTC) bonus pool,
-- the three lists read side by side.
update \"character\".guild
set
  influence = added.influence,
  bonus_used = added.bonus_used,
  bonus_day = (now() at time zone 'utc')::date
from
  unnest($1::bigint[], $2::integer[], $3::integer[])
    as added (guild_id, influence, bonus_used)
where guild.guild_id = added.guild_id;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The character `$2` of the guild `$1` takes the rank `$3`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_member_rank(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  rank_index: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The character `$2` of the guild `$1` takes the rank `$3`.
update \"character\".guild_member
set rank_index = $3
where guild_id = $1 and character_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(rank_index))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The rank `$2` of the guild `$1` takes its tab rights word `$3`, its daily money limit `$4`
/// and its daily repair limit `$5`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_rank_bank(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  bank_repair_limit: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The rank `$2` of the guild `$1` takes its tab rights word `$3`, its daily money limit `$4`
-- and its daily repair limit `$5`.
update \"character\".guild_rank
set bank_tab_rights = $3, bank_money_limit = $4, bank_repair_limit = $5
where guild_id = $1 and rank_index = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(bank_repair_limit))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The bank tab `$2` of the guild `$1` is named `$3`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_guild_tab_name(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  name: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The bank tab `$2` of the guild `$1` is named `$3`.
update \"character\".guild_bank_tab
set name = $3
where guild_id = $1 and tab = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.text(name))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_neighbour_permission` query
/// defined in `./src/genesis_prime/platform/store/sql/set_neighbour_permission.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetNeighbourPermissionRow {
  SetNeighbourPermissionRow(held: Int, changed: Int)
}

/// The level `$5` the home of the character `$1` (of the account `$2`, `session_epoch` `$3`) gives
/// the neighbour `$4`, set while the character is still held by the login that asks. `held` is 0
/// when the login is an old one, `changed` 0 when the home holds no row of the neighbour.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_neighbour_permission(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  residence_neighbour_character_id: Int,
  arg_5: Int,
) -> Result(pog.Returned(SetNeighbourPermissionRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use changed <- decode.field(1, decode.int)
    decode.success(SetNeighbourPermissionRow(held:, changed:))
  }

  "-- The level `$5` the home of the character `$1` (of the account `$2`, `session_epoch` `$3`) gives
-- the neighbour `$4`, set while the character is still held by the login that asks. `held` is 0
-- when the login is an old one, `changed` 0 when the home holds no row of the neighbour.
with held as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
changed as (
  update residence_neighbour
  set permission = $5::int
  from residence, held
  where residence_neighbour.residence_id = residence.residence_id
    and residence.character_id = held.character_id
    and residence_neighbour.character_id = $4
  returning residence_neighbour.character_id
)
select
  (select count(*) from held)::int as held,
  (select count(*) from changed)::int as changed;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(residence_neighbour_character_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `set_residence_privacy` query
/// defined in `./src/genesis_prime/platform/store/sql/set_residence_privacy.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SetResidencePrivacyRow {
  SetResidencePrivacyRow(changed: Int)
}

/// Who may enter the home of the character `$1` (of the account `$2`), set to `$4` while the
/// character is still held by the login that asks, that is while its `session_epoch` is still
/// `$3`, the one that login was told (load_character.sql). `changed` is 0 when a later login
/// holds the character, and then nothing changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn set_residence_privacy(
  db: pog.Connection,
  residence_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(SetResidencePrivacyRow), pog.QueryError) {
  let decoder = {
    use changed <- decode.field(0, decode.int)
    decode.success(SetResidencePrivacyRow(changed:))
  }

  "-- Who may enter the home of the character `$1` (of the account `$2`), set to `$4` while the
-- character is still held by the login that asks, that is while its `session_epoch` is still
-- `$3`, the one that login was told (load_character.sql). `changed` is 0 when a later login
-- holds the character, and then nothing changed.
with changed as (
  update residence
  set privacy = $4::int
  from character
  where residence.character_id = $1
    and character.character_id = residence.character_id
    and character.account_id = $2
    and character.session_epoch = $3
  returning residence.residence_id
)
select count(*)::int as changed from changed;
"
  |> pog.query
  |> pog.parameter(pog.int(residence_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `settle_character` query
/// defined in `./src/genesis_prime/platform/store/sql/settle_character.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SettleCharacterRow {
  SettleCharacterRow(
    held: Int,
    added: Int,
    residence_id: Int,
    housing_property_info_id: Int,
    house_plug_item_id: Int,
  )
}

/// A residence settled, in one statement: the character `$1` of the account `$2` holds a
/// residence on the HousingPropertyInfo row `$4`. It writes only while the character is still
/// held by the login that asks, that is while its `session_epoch` is still the one that login was
/// told ($3, from load_character.sql); a login that came after raised the epoch, so an older
/// login's settle matches no character and stores nothing. The account's id is in the statement,
/// as for a load.
///
/// A character holds one residence: when it already holds one, nothing is inserted and the row
/// returned is the one held, with the same id. The statement runs after lock_character_for_save.sql
/// in one transaction, so a second settle of the character waits for the first and finds its row.
///
/// The row it returns says how many characters the statement matched (`held`, 0 or 1: 0 is a
/// character another login holds or none of the account's), how many residences it made (`added`,
/// 0 or 1) and the residence the character holds: its id, its property and its house plot's
/// stored plug (0 for none), all 0 when `held` is 0.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn settle_character(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(SettleCharacterRow), pog.QueryError) {
  let decoder = {
    use held <- decode.field(0, decode.int)
    use added <- decode.field(1, decode.int)
    use residence_id <- decode.field(2, decode.int)
    use housing_property_info_id <- decode.field(3, decode.int)
    use house_plug_item_id <- decode.field(4, decode.int)
    decode.success(SettleCharacterRow(
      held:,
      added:,
      residence_id:,
      housing_property_info_id:,
      house_plug_item_id:,
    ))
  }

  "-- A residence settled, in one statement: the character `$1` of the account `$2` holds a
-- residence on the HousingPropertyInfo row `$4`. It writes only while the character is still
-- held by the login that asks, that is while its `session_epoch` is still the one that login was
-- told ($3, from load_character.sql); a login that came after raised the epoch, so an older
-- login's settle matches no character and stores nothing. The account's id is in the statement,
-- as for a load.
--
-- A character holds one residence: when it already holds one, nothing is inserted and the row
-- returned is the one held, with the same id. The statement runs after lock_character_for_save.sql
-- in one transaction, so a second settle of the character waits for the first and finds its row.
--
-- The row it returns says how many characters the statement matched (`held`, 0 or 1: 0 is a
-- character another login holds or none of the account's), how many residences it made (`added`,
-- 0 or 1) and the residence the character holds: its id, its property and its house plot's
-- stored plug (0 for none), all 0 when `held` is 0.
with allowed as (
  select character_id
  from character
  where character_id = $1
    and account_id = $2
    and session_epoch = $3
),
added as (
  insert into residence (character_id, housing_property_info_id)
  select character_id, $4::int
  from allowed
  where not exists (
    select 1 from residence where residence.character_id = allowed.character_id
  )
  returning residence_id, housing_property_info_id
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added,
  coalesce(
    (select residence_id from added),
    (select residence_id from residence where character_id = $1 and exists (select 1 from allowed)),
    0
  )::bigint as residence_id,
  coalesce(
    (select housing_property_info_id from added),
    (select housing_property_info_id from residence where character_id = $1 and exists (select 1 from allowed)),
    0
  )::int as housing_property_info_id,
  coalesce(
    (
      select residence_plug.housing_plug_item_id
      from residence
      join residence_plug
        on residence_plug.residence_id = residence.residence_id
        and residence_plug.plot_index = 0
      where residence.character_id = $1 and exists (select 1 from allowed)
    ),
    0
  )::int as house_plug_item_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `spend_character_item` query
/// defined in `./src/genesis_prime/platform/store/sql/spend_character_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SpendCharacterItemRow {
  SpendCharacterItemRow(item_guid: Int)
}

/// Lowers the stack count and the charges of the item `$4` of the character `$1` of
/// the account `$2` to `$8` and `$9`, in one statement. It lowers only while the
/// character is still held by the login that asks, that is while its `session_epoch`
/// ($3) is still the one that login was told (load_character.sql), and only when the
/// item is as the request holds it, at the place `$5` and `$6` with the count `$7` and
/// the charges `$10`; otherwise it changes nothing and returns no row. The account's id
/// is in the statement, as for a load. The row it returns is the item it lowered.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it
/// waits for a login that is raising the epoch and then reads the epoch that login
/// stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn spend_character_item(
  db: pog.Connection,
  item_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  item_guid: Int,
  item_location: Int,
  item_bag_index: Int,
  item_stack_count: Int,
  arg_8: Int,
  charges: Int,
  item_charges: Int,
) -> Result(pog.Returned(SpendCharacterItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(SpendCharacterItemRow(item_guid:))
  }

  "-- Lowers the stack count and the charges of the item `$4` of the character `$1` of
-- the account `$2` to `$8` and `$9`, in one statement. It lowers only while the
-- character is still held by the login that asks, that is while its `session_epoch`
-- ($3) is still the one that login was told (load_character.sql), and only when the
-- item is as the request holds it, at the place `$5` and `$6` with the count `$7` and
-- the charges `$10`; otherwise it changes nothing and returns no row. The account's id
-- is in the statement, as for a load. The row it returns is the item it lowered.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login
-- stored.
update character_item as item
set stack_count = $8,
    charges = $9
from character
where character.character_id = item.character_id
  and item.item_guid = $4
  and item.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and item.location = $5
  and item.bag_index = $6
  and item.stack_count = $7
  and item.charges = $10
returning item.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(item_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(item_location))
  |> pog.parameter(pog.int(item_bag_index))
  |> pog.parameter(pog.int(item_stack_count))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(charges))
  |> pog.parameter(pog.int(item_charges))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `spend_guild_influence` query
/// defined in `./src/genesis_prime/platform/store/sql/spend_guild_influence.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SpendGuildInfluenceRow {
  SpendGuildInfluenceRow(influence: Int, bonus_used: Int)
}

/// The guild `$1` spends `$2` of its influence; the column's check refuses a sum below 0. It
/// returns what is left and what the guild has had of today's (UTC) bonus pool.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn spend_guild_influence(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
) -> Result(pog.Returned(SpendGuildInfluenceRow), pog.QueryError) {
  let decoder = {
    use influence <- decode.field(0, decode.int)
    use bonus_used <- decode.field(1, decode.int)
    decode.success(SpendGuildInfluenceRow(influence:, bonus_used:))
  }

  "-- The guild `$1` spends `$2` of its influence; the column's check refuses a sum below 0. It
-- returns what is left and what the guild has had of today's (UTC) bonus pool.
update \"character\".guild
set influence = influence - $2
where guild_id = $1
returning
  influence,
  \"character\".bonus_used_today(bonus_day, bonus_used) as bonus_used;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `split_character_item` query
/// defined in `./src/genesis_prime/platform/store/sql/split_character_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SplitCharacterItemRow {
  SplitCharacterItemRow(item_guid: Int)
}

/// Takes `$8` off the stack of the item `$4` and makes a new stack of them at the
/// place `$9` and `$10`, in one statement. The source is the item the login holds
/// at `$5` and `$6` with the count `$7`; it is lowered only while the character is
/// still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql), and only when that item
/// is as the request holds it, of the character `$1` of the account `$2`, and
/// `$8` is at least 1 and less than `$7`, which leaves the source at 1 or more.
/// Otherwise it changes nothing and returns no row. The account's id is in the
/// statement, as for a load. The row it returns is the new stack's, whose guid
/// the database makes (opcode.0x111.guid). The new stack keeps the source's random-stat word,
/// charges, flags byte, moment it runs out, refund and lost durability, so a split never loses a
/// roll, a charge, a binding, countdown, refund or wear.
///
/// A place that holds an item breaks the table's `character_item_one_per_slot` at
/// the statement's end and the statement changes nothing, the source included. The
/// statement runs after lock_character_for_save.sql in one transaction, so it waits
/// for a login that is raising the epoch and then reads the epoch that login
/// stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn split_character_item(
  db: pog.Connection,
  source_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  source_item_guid: Int,
  source_location: Int,
  source_bag_index: Int,
  source_stack_count: Int,
  arg_8: Int,
  arg_9: Int,
  arg_10: Int,
) -> Result(pog.Returned(SplitCharacterItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(SplitCharacterItemRow(item_guid:))
  }

  "-- Takes `$8` off the stack of the item `$4` and makes a new stack of them at the
-- place `$9` and `$10`, in one statement. The source is the item the login holds
-- at `$5` and `$6` with the count `$7`; it is lowered only while the character is
-- still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only when that item
-- is as the request holds it, of the character `$1` of the account `$2`, and
-- `$8` is at least 1 and less than `$7`, which leaves the source at 1 or more.
-- Otherwise it changes nothing and returns no row. The account's id is in the
-- statement, as for a load. The row it returns is the new stack's, whose guid
-- the database makes (opcode.0x111.guid). The new stack keeps the source's random-stat word,
-- charges, flags byte, moment it runs out, refund and lost durability, so a split never loses a
-- roll, a charge, a binding, countdown, refund or wear.
--
-- A place that holds an item breaks the table's `character_item_one_per_slot` at
-- the statement's end and the statement changes nothing, the source included. The
-- statement runs after lock_character_for_save.sql in one transaction, so it waits
-- for a login that is raising the epoch and then reads the epoch that login
-- stored.
with lowered as (
  update character_item as source
  set stack_count = source.stack_count - $8
  from character
  where character.character_id = source.character_id
    and source.item_guid = $4
    and source.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and source.location = $5
    and source.bag_index = $6
    and source.stack_count = $7
    and $8 >= 1
    and $8 < $7
  returning source.item2_id, source.random_stats, source.charges, source.item_flags, source.expires_at_unix_ms, source.refund_until_unix_ms, source.refund_unit_price, source.refund_currency_type_id, source.durability_lost
)
insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost)
select $1, lowered.item2_id, $9, $10, $8, lowered.random_stats, lowered.charges, lowered.item_flags, lowered.expires_at_unix_ms, lowered.refund_until_unix_ms, lowered.refund_unit_price, lowered.refund_currency_type_id, lowered.durability_lost
from lowered
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(source_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(source_item_guid))
  |> pog.parameter(pog.int(source_location))
  |> pog.parameter(pog.int(source_bag_index))
  |> pog.parameter(pog.int(source_stack_count))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(arg_10))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `swap_trade` query
/// defined in `./src/genesis_prime/platform/store/sql/swap_trade.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SwapTradeRow {
  SwapTradeRow(moved: Int, paid: Int)
}

/// The swap of a trade, all or none, in one statement. The two sides are the lists $1 to $6 at the
/// same position: the character, its account, the epoch its login was told (load_character.sql),
/// the credits it holds, the credits it gives and the most it may hold after when it gets any.
/// The stacks are the lists $8 to $16 at the same position: the guid, the character that gives it,
/// the character that gets it, the inventory slot it is held at, the slot it goes to, its Item2,
/// its count, its flags byte and its random-stat word. $7 is the currency type of credits.
///
/// It changes only when both characters are still held by the logins that ask, each holds exactly
/// the credits named (a missing row being 0) and at least what it gives, no side that gets credits
/// passes its most, and every stack is in the giver's inventory (location 1) as named; otherwise
/// it changes nothing. Bit 3 of the flags is not compared: a login sets it in memory alone when
/// the refund of a stack ends. What a side holds after is worked out here from the two amounts
/// given, so the sum of the two purses cannot change. A stack keeps its guid and loses its refund.
///
/// The stacks change owner and slot in one update under the deferrable unique key
/// `character_item_one_per_slot`, which is checked at the statement's end, so a slot a stack leaves
/// may take one that comes.
///
/// The one row it returns counts the stacks moved and the purses written: every stack named and 2,
/// or 0 and 0. The transaction rolls back for any other count.
///
/// The statement runs after lock_character_for_save.sql for both characters, the lower character
/// id first, in one transaction, so it waits for a login that is raising an epoch and then reads
/// the epoch that login stored, and two swaps between the same two never wait in a circle.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn swap_trade(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  currency_type_id: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
) -> Result(pog.Returned(SwapTradeRow), pog.QueryError) {
  let decoder = {
    use moved <- decode.field(0, decode.int)
    use paid <- decode.field(1, decode.int)
    decode.success(SwapTradeRow(moved:, paid:))
  }

  "-- The swap of a trade, all or none, in one statement. The two sides are the lists $1 to $6 at the
-- same position: the character, its account, the epoch its login was told (load_character.sql),
-- the credits it holds, the credits it gives and the most it may hold after when it gets any.
-- The stacks are the lists $8 to $16 at the same position: the guid, the character that gives it,
-- the character that gets it, the inventory slot it is held at, the slot it goes to, its Item2,
-- its count, its flags byte and its random-stat word. $7 is the currency type of credits.
--
-- It changes only when both characters are still held by the logins that ask, each holds exactly
-- the credits named (a missing row being 0) and at least what it gives, no side that gets credits
-- passes its most, and every stack is in the giver's inventory (location 1) as named; otherwise
-- it changes nothing. Bit 3 of the flags is not compared: a login sets it in memory alone when
-- the refund of a stack ends. What a side holds after is worked out here from the two amounts
-- given, so the sum of the two purses cannot change. A stack keeps its guid and loses its refund.
--
-- The stacks change owner and slot in one update under the deferrable unique key
-- `character_item_one_per_slot`, which is checked at the statement's end, so a slot a stack leaves
-- may take one that comes.
--
-- The one row it returns counts the stacks moved and the purses written: every stack named and 2,
-- or 0 and 0. The transaction rolls back for any other count.
--
-- The statement runs after lock_character_for_save.sql for both characters, the lower character
-- id first, in one transaction, so it waits for a login that is raising an epoch and then reads
-- the epoch that login stored, and two swaps between the same two never wait in a circle.
with side as (
  select *
  from unnest($1::bigint[], $2::bigint[], $3::bigint[], $4::bigint[], $5::bigint[], $6::bigint[])
    as side (character_id, account_id, session_epoch, held, given, most)
),
stack as (
  select *
  from unnest(
    $8::bigint[], $9::bigint[], $10::bigint[], $11::int[], $12::int[], $13::int[], $14::int[],
    $15::int[], $16::bigint[]
  ) as stack (
    item_guid, giver_id, taker_id, from_index, to_index, item2_id, stack_count, item_flags,
    random_stats
  )
),
purse as (
  select side.character_id, side.held - side.given + other.given as after
  from side
  join side as other on other.character_id <> side.character_id
  join character
    on character.character_id = side.character_id
    and character.account_id = side.account_id
    and character.session_epoch = side.session_epoch
  where coalesce((
      select currency.amount
      from character_currency as currency
      where currency.character_id = side.character_id
        and currency.currency_type_id = $7
    ), 0) = side.held
    and side.given >= 0
    and side.given <= side.held
    and (other.given = 0 or side.held - side.given + other.given <= side.most)
),
matched as (
  select held.item_guid, stack.taker_id, stack.to_index
  from stack
  join character_item as held on held.item_guid = stack.item_guid
  join side as giver on giver.character_id = stack.giver_id
  join side as taker on taker.character_id = stack.taker_id
  where held.character_id = stack.giver_id
    and stack.taker_id <> stack.giver_id
    and held.location = 1
    and held.bag_index = stack.from_index
    and held.item2_id = stack.item2_id
    and held.stack_count = stack.stack_count
    and (held.item_flags | 8) = (stack.item_flags | 8)
    and held.random_stats = stack.random_stats
),
allowed as (
  select 1 as one
  where (select count(*) from purse) = 2
    and (select count(distinct item_guid) from matched) = (select count(*) from stack)
),
moved as (
  update character_item as held
  set character_id = matched.taker_id,
    bag_index = matched.to_index,
    refund_until_unix_ms = null,
    refund_unit_price = null,
    refund_currency_type_id = null
  from matched
  where held.item_guid = matched.item_guid
    and exists (select 1 from allowed)
  returning held.item_guid
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select purse.character_id, $7, purse.after
  from purse
  where exists (select 1 from allowed)
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning character_id
)
select
  (select count(*) from moved)::int as moved,
  (select count(*) from paid)::int as paid;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.int(currency_type_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `take_account_item` query
/// defined in `./src/genesis_prime/platform/store/sql/take_account_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TakeAccountItemRow {
  TakeAccountItemRow(
    total: Option(Int),
    entitlement_total: Option(Int),
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
  )
}

/// A take of the entry `$4` of the inventory of the account `$2` by its character `$1`, all or
/// none, in one statement. Nothing is written unless the character is still held by the login
/// that takes (its `session_epoch` is `$3`), the account holds the entry, each stack to raise
/// is the character's, of its Item2, with the count it is held with, and, when the entitlement
/// id `$20` is not 0, the account's stored count of it with `$21` added is at most `$22`. That
/// count is then raised by `$21`, or stored at it when the account has none. The entry is deleted,
/// or kept when `$5` is true. When the currency id `$6` is not 0, the amount `$7` is added to the
/// account's total of it, which is made at that amount when the account has no row. Each stack of
/// the lists `$8` to `$11` at the same position (an item's guid, its Item2, the count it is held
/// with, the count it holds after) is raised, and a stack is inserted for each position of the
/// lists `$12` to `$19` (an Item2, a location, a bag index, a count, the item's random-stat word,
/// its charges, its flags byte and the Unix milliseconds it runs out, -1 for never). It returns
/// one row for each stack made, each with the account's total of the currency and its stored
/// count of the entitlement after the take (each empty when the take does not change it); one
/// row with no stack when none is made; and none when it changed nothing. A place that holds an
/// item breaks the table's `character_item_one_per_slot` at the statement's end and the
/// statement changes nothing.
///
/// It runs after lock_character_for_save.sql and lock_account_no_key.sql in one transaction,
/// so it reads the epoch and the entries that the statements it waited for left.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn take_account_item(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  entry_account_item_row_id: Int,
  arg_5: Bool,
  arg_6: Int,
  arg_7: Int,
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: Int,
  arg_21: Int,
  arg_22: Int,
) -> Result(pog.Returned(TakeAccountItemRow), pog.QueryError) {
  let decoder = {
    use total <- decode.field(0, decode.optional(decode.int))
    use entitlement_total <- decode.field(1, decode.optional(decode.int))
    use item_guid <- decode.field(2, decode.optional(decode.int))
    use item2_id <- decode.field(3, decode.optional(decode.int))
    use location <- decode.field(4, decode.optional(decode.int))
    use bag_index <- decode.field(5, decode.optional(decode.int))
    use stack_count <- decode.field(6, decode.optional(decode.int))
    use random_stats <- decode.field(7, decode.optional(decode.int))
    use charges <- decode.field(8, decode.optional(decode.int))
    use item_flags <- decode.field(9, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(10, decode.optional(decode.int))
    decode.success(TakeAccountItemRow(
      total:,
      entitlement_total:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
    ))
  }

  "-- A take of the entry `$4` of the inventory of the account `$2` by its character `$1`, all or
-- none, in one statement. Nothing is written unless the character is still held by the login
-- that takes (its `session_epoch` is `$3`), the account holds the entry, each stack to raise
-- is the character's, of its Item2, with the count it is held with, and, when the entitlement
-- id `$20` is not 0, the account's stored count of it with `$21` added is at most `$22`. That
-- count is then raised by `$21`, or stored at it when the account has none. The entry is deleted,
-- or kept when `$5` is true. When the currency id `$6` is not 0, the amount `$7` is added to the
-- account's total of it, which is made at that amount when the account has no row. Each stack of
-- the lists `$8` to `$11` at the same position (an item's guid, its Item2, the count it is held
-- with, the count it holds after) is raised, and a stack is inserted for each position of the
-- lists `$12` to `$19` (an Item2, a location, a bag index, a count, the item's random-stat word,
-- its charges, its flags byte and the Unix milliseconds it runs out, -1 for never). It returns
-- one row for each stack made, each with the account's total of the currency and its stored
-- count of the entitlement after the take (each empty when the take does not change it); one
-- row with no stack when none is made; and none when it changed nothing. A place that holds an
-- item breaks the table's `character_item_one_per_slot` at the statement's end and the
-- statement changes nothing.
--
-- It runs after lock_character_for_save.sql and lock_account_no_key.sql in one transaction,
-- so it reads the epoch and the entries that the statements it waited for left.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($8::bigint[], $9::int[], $10::int[], $11::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select entry.account_item_row_id
  from character
  join account_item as entry on entry.account_id = character.account_id
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and entry.account_item_row_id = $4
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
    and (
      $20::int = 0
      or coalesce(
        (
          select stored.entitlement_count
          from account_entitlement as stored
          where stored.account_id = $2 and stored.entitlement_id = $20::int
        ),
        0
      ) + $21::int <= $22::int
    )
),
taken as (
  delete from account_item as entry
  using allowed
  where entry.account_item_row_id = allowed.account_item_row_id
    and not $5::boolean
  returning entry.account_item_row_id
),
granted as (
  insert into account_currency (account_id, account_currency_type_id, amount)
  select $2, $6::int, $7::bigint
  from allowed
  where $6::int <> 0
  on conflict (account_id, account_currency_type_id) do update
    set amount = account_currency.amount + excluded.amount
  returning amount
),
entitled as (
  insert into account_entitlement (account_id, entitlement_id, entitlement_count)
  select $2, $20::int, $21::int
  from allowed
  where $20::int <> 0
  on conflict (account_id, entitlement_id) do update
    set entitlement_count = account_entitlement.entitlement_count + excluded.entitlement_count
  returning entitlement_count
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($12::int[], $13::int[], $14::int[], $15::int[], $16::bigint[], $17::int[], $18::int[], $19::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  granted.amount as total,
  entitled.entitlement_count as entitlement_total,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from allowed
left join granted on true
left join entitled on true
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(entry_account_item_row_id))
  |> pog.parameter(pog.bool(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.int(arg_20))
  |> pog.parameter(pog.int(arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `take_bag_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/take_bag_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TakeBagStackRow {
  TakeBagStackRow(item_guid: Int)
}

/// Takes `$8` off a stack of the character `$1`: the item `$2` in the bag index `$3` holding
/// Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
/// compared), with no moment it runs out. The row goes when `$8` is all of it. It returns no
/// row, and changes nothing, when the stack is not as named or holds fewer than `$8`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn take_bag_stack(
  db: pog.Connection,
  held_character_id: Int,
  held_item_guid: Int,
  held_bag_index: Int,
  held_item2_id: Int,
  held_stack_count: Int,
  held_random_stats: Int,
  arg_7: Int,
  held_stack_count_1: Int,
) -> Result(pog.Returned(TakeBagStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(TakeBagStackRow(item_guid:))
  }

  "-- Takes `$8` off a stack of the character `$1`: the item `$2` in the bag index `$3` holding
-- Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
-- compared), with no moment it runs out. The row goes when `$8` is all of it. It returns no
-- row, and changes nothing, when the stack is not as named or holds fewer than `$8`.
with named as (
  select held.item_guid
  from character_item as held
  where held.item_guid = $2
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $3
    and held.item2_id = $4
    and held.stack_count = $5
    and held.random_stats = $6
    and (held.item_flags | 8) = ($7::int | 8)
    and held.expires_at_unix_ms is null
),
removed as (
  delete from character_item as held
  using named
  where held.item_guid = named.item_guid and held.stack_count = $8
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = held.stack_count - $8
  from named
  where held.item_guid = named.item_guid and held.stack_count > $8
  returning held.item_guid
)
select item_guid from removed
union all
select item_guid from lowered;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(held_item_guid))
  |> pog.parameter(pog.int(held_bag_index))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.int(held_stack_count))
  |> pog.parameter(pog.int(held_random_stats))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(held_stack_count_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `take_guild_bank_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/take_guild_bank_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TakeGuildBankStackRow {
  TakeGuildBankStackRow(item_guid: Int)
}

/// Takes `$3` off the stack of the item `$2` in the bank of the guild `$1`. The row goes when
/// `$3` is all of it. It returns no row, and changes nothing, when the bank does not hold the
/// item or it holds fewer than `$3`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn take_guild_bank_stack(
  db: pog.Connection,
  guild_id: Int,
  item_guid: Int,
  stack_count: Int,
) -> Result(pog.Returned(TakeGuildBankStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(TakeGuildBankStackRow(item_guid:))
  }

  "-- Takes `$3` off the stack of the item `$2` in the bank of the guild `$1`. The row goes when
-- `$3` is all of it. It returns no row, and changes nothing, when the bank does not hold the
-- item or it holds fewer than `$3`.
with removed as (
  delete from \"character\".guild_bank_item
  where guild_id = $1 and item_guid = $2 and stack_count = $3
  returning item_guid
),
lowered as (
  update \"character\".guild_bank_item
  set stack_count = stack_count - $3
  where guild_id = $1 and item_guid = $2 and stack_count > $3
  returning item_guid
)
select item_guid from removed
union all
select item_guid from lowered;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(stack_count))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `take_mail_item` query
/// defined in `./src/genesis_prime/platform/store/sql/take_mail_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TakeMailItemRow {
  TakeMailItemRow(item_guid: Int)
}

/// Moves the item `$5` out of the mail `$4` into the bags of the character `$1` of the account `$2`,
/// at the bag index `$6`, under its guid and with the words it had in the mail, and marks the mail
/// read, keeping the moment of one that is read already, and not returnable. It changes only while
/// the character is still held by the login that asks, that is while its `session_epoch` ($3) is
/// still the one that login was told (load_character.sql), and only when the mail is the character's,
/// is due, has not run out, asks nothing for its goods (or has no sender to ask it) and holds the
/// item; otherwise it changes nothing and returns no row. A slot that holds an
/// item breaks `character_item_one_per_slot`, and the statement changes nothing.
///
/// The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn take_mail_item(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_mail_mail_id: Int,
  item_guid: Int,
  arg_6: Int,
) -> Result(pog.Returned(TakeMailItemRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(TakeMailItemRow(item_guid:))
  }

  "-- Moves the item `$5` out of the mail `$4` into the bags of the character `$1` of the account `$2`,
-- at the bag index `$6`, under its guid and with the words it had in the mail, and marks the mail
-- read, keeping the moment of one that is read already, and not returnable. It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only when the mail is the character's,
-- is due, has not run out, asks nothing for its goods (or has no sender to ask it) and holds the
-- item; otherwise it changes nothing and returns no row. A slot that holds an
-- item breaks `character_item_one_per_slot`, and the statement changes nothing.
--
-- The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction.
with mail as (
  select character_mail.mail_id, character.character_id
  from character_mail
  join character on character.character_id = character_mail.recipient_id
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character_mail.mail_id = $4
    and character_mail.deliver_at <= now()
    and (character_mail.expires_at is null or character_mail.expires_at > now())
    and (character_mail.cod_credits = 0 or character_mail.sender_id is null)
),
taken as (
  delete from mail_item as item
  using mail
  where item.mail_id = mail.mail_id
    and item.item_guid = $5
  returning mail.mail_id, mail.character_id, item.item_guid, item.item2_id, item.stack_count,
    item.random_stats, item.charges, item.item_flags, item.durability_lost
),
marked as (
  update character_mail
  set returnable = false,
      read_at = coalesce(character_mail.read_at, now())
  from taken
  where character_mail.mail_id = taken.mail_id
  returning character_mail.mail_id
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, durability_lost)
overriding system value
select item_guid, character_id, item2_id, 1, $6, stack_count, random_stats, charges, item_flags, durability_lost
from taken
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_mail_mail_id))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `take_market_goods` query
/// defined in `./src/genesis_prime/platform/store/sql/take_market_goods.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TakeMarketGoodsRow {
  TakeMarketGoodsRow(character_id: Int)
}

/// What a post takes from the character `$1` of the account `$2`, all or none, in one statement:
/// the amount of the currency type `$4` is set to `$6`, and each stack of the lists `$7` to `$10`
/// at the same position (an item's guid, the location it is held at, the count it is held with,
/// the count taken) that is taken whole is deleted and each taken in part is lowered. Each
/// material of the lists `$11` to `$13` (a material id, the count the supply satchel holds of it,
/// the count it holds after) is written as a row of character_supply_satchel.
///
/// It changes only while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql), only while the
/// character holds exactly `$5` of the currency (a missing row being 0), only when every stack
/// taken is the character's, at the location named, with the count it is held with and at least
/// the count taken, and only while the satchel holds the count named for each material;
/// otherwise it changes nothing and returns no row. The row it returns names the character.
///
/// The statement runs after lock_character_for_save.sql in one transaction.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn take_market_goods(
  db: pog.Connection,
  held_character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
) -> Result(pog.Returned(TakeMarketGoodsRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(TakeMarketGoodsRow(character_id:))
  }

  "-- What a post takes from the character `$1` of the account `$2`, all or none, in one statement:
-- the amount of the currency type `$4` is set to `$6`, and each stack of the lists `$7` to `$10`
-- at the same position (an item's guid, the location it is held at, the count it is held with,
-- the count taken) that is taken whole is deleted and each taken in part is lowered. Each
-- material of the lists `$11` to `$13` (a material id, the count the supply satchel holds of it,
-- the count it holds after) is written as a row of character_supply_satchel.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), only while the
-- character holds exactly `$5` of the currency (a missing row being 0), only when every stack
-- taken is the character's, at the location named, with the count it is held with and at least
-- the count taken, and only while the satchel holds the count named for each material;
-- otherwise it changes nothing and returns no row. The row it returns names the character.
--
-- The statement runs after lock_character_for_save.sql in one transaction.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as take (item_guid, location, held_count, taken_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($11::int[], $12::int[], $13::int[])
    as change (material_id, held_count, new_count)
),
matched as (
  select held.item_guid
  from taken
  join character_item as held on held.item_guid = taken.item_guid
  where held.character_id = $1
    and held.location = taken.location
    and held.stack_count = taken.held_count
    and taken.taken_count >= 1
    and taken.taken_count <= taken.held_count
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and (select count(*) from matched) = (select count(*) from taken)
    and not exists (
      select 1
      from satchel_changes
      where coalesce((
        select held.count
        from character_supply_satchel as held
        where held.character_id = $1
          and held.material_id = satchel_changes.material_id
      ), 0) <> satchel_changes.held_count
    )
),
removed as (
  delete from character_item as held
  using taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count = taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = taken.held_count - taken.taken_count
  from taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count < taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, satchel_changes.material_id, satchel_changes.new_count
  from satchel_changes
  where exists (select 1 from allowed)
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
),
purse as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
)
select allowed.character_id
from allowed;
"
  |> pog.query
  |> pog.parameter(pog.int(held_character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `turn_in_rewards` query
/// defined in `./src/genesis_prime/platform/store/sql/turn_in_rewards.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type TurnInRewardsRow {
  TurnInRewardsRow(
    amount: Int,
    item_guid: Option(Int),
    item2_id: Option(Int),
    location: Option(Int),
    bag_index: Option(Int),
    stack_count: Option(Int),
    random_stats: Option(Int),
    charges: Option(Int),
    item_flags: Option(Int),
    expires_at_unix_ms: Option(Int),
  )
}

/// The rewards of a quest's turn-in, all or none, in one statement: the credits the character
/// `$1` of the account `$2` holds (the currency type `$4`) are set to `$6`, each stack of
/// the lists `$7` to `$10` at the same position (an item's guid, its Item2, the count it is
/// held with, the count it holds after) is raised, and a stack is inserted for each position of
/// the lists `$11` to `$18` (an Item2, a location, a bag index, a count, the item's
/// random-stat word, its charges, its flags byte and the Unix milliseconds it runs out, -1 for
/// never), and each faction of the list `$19` is given the standing at the same position of the
/// list `$20` (the total after the turn-in, a 32-bit float; its row is made when the character has
/// none). It changes only
/// while the character is still held by the login that asks, that is while its
/// `session_epoch` ($3) is still the one that login was told (load_character.sql), only while
/// the character holds exactly `$5` credits (the total the login holds, a missing row being 0)
/// and not more than `$6`, and only when each stack to raise is the character's, of its Item2,
/// with the count it is held with; otherwise it changes nothing and returns no row. The
/// account's id is in the statement, as for a load.
///
/// The rows it returns are one for each stack made, each with the credits held after, the
/// stack's Item2, its word, its charges, its flags byte and its moment it runs out, in the order of the lists; one row with no stack when none is made. A place
/// that holds an item breaks the table's `character_item_one_per_slot` at the statement's end
/// and the statement changes nothing, the credits and the raised stacks included. Whether a
/// stack may hold its new count is the Item2's maxStackCount, which the rule checks.
///
/// The statement runs after lock_character_for_save.sql and save_place.sql in one
/// transaction, so it waits for a login that is raising the epoch and then reads the epoch that
/// login stored; the caller rolls the save of the place back when this statement returns no
/// row.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn turn_in_rewards(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_currency_type_id: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Int),
  arg_11: List(Int),
  arg_12: List(Int),
  arg_13: List(Int),
  arg_14: List(Int),
  arg_15: List(Int),
  arg_16: List(Int),
  arg_17: List(Int),
  arg_18: List(Int),
  arg_19: List(Int),
  arg_20: List(Float),
) -> Result(pog.Returned(TurnInRewardsRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    use item_guid <- decode.field(1, decode.optional(decode.int))
    use item2_id <- decode.field(2, decode.optional(decode.int))
    use location <- decode.field(3, decode.optional(decode.int))
    use bag_index <- decode.field(4, decode.optional(decode.int))
    use stack_count <- decode.field(5, decode.optional(decode.int))
    use random_stats <- decode.field(6, decode.optional(decode.int))
    use charges <- decode.field(7, decode.optional(decode.int))
    use item_flags <- decode.field(8, decode.optional(decode.int))
    use expires_at_unix_ms <- decode.field(9, decode.optional(decode.int))
    decode.success(TurnInRewardsRow(
      amount:,
      item_guid:,
      item2_id:,
      location:,
      bag_index:,
      stack_count:,
      random_stats:,
      charges:,
      item_flags:,
      expires_at_unix_ms:,
    ))
  }

  "-- The rewards of a quest's turn-in, all or none, in one statement: the credits the character
-- `$1` of the account `$2` holds (the currency type `$4`) are set to `$6`, each stack of
-- the lists `$7` to `$10` at the same position (an item's guid, its Item2, the count it is
-- held with, the count it holds after) is raised, and a stack is inserted for each position of
-- the lists `$11` to `$18` (an Item2, a location, a bag index, a count, the item's
-- random-stat word, its charges, its flags byte and the Unix milliseconds it runs out, -1 for
-- never), and each faction of the list `$19` is given the standing at the same position of the
-- list `$20` (the total after the turn-in, a 32-bit float; its row is made when the character has
-- none). It changes only
-- while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), only while
-- the character holds exactly `$5` credits (the total the login holds, a missing row being 0)
-- and not more than `$6`, and only when each stack to raise is the character's, of its Item2,
-- with the count it is held with; otherwise it changes nothing and returns no row. The
-- account's id is in the statement, as for a load.
--
-- The rows it returns are one for each stack made, each with the credits held after, the
-- stack's Item2, its word, its charges, its flags byte and its moment it runs out, in the order of the lists; one row with no stack when none is made. A place
-- that holds an item breaks the table's `character_item_one_per_slot` at the statement's end
-- and the statement changes nothing, the credits and the raised stacks included. Whether a
-- stack may hold its new count is the Item2's maxStackCount, which the rule checks.
--
-- The statement runs after lock_character_for_save.sql and save_place.sql in one
-- transaction, so it waits for a login that is raising the epoch and then reads the epoch that
-- login stored; the caller rolls the save of the place back when this statement returns no
-- row.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= $5
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
),
standing as (
  insert into character_reputation (character_id, faction2_id, value)
  select allowed.character_id, given.faction2_id, given.value
  from allowed
  cross join unnest($19::int[], $20::float4[])
    as given (faction2_id, value)
  on conflict (character_id, faction2_id) do update
    set value = excluded.value
  returning faction2_id
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($11::int[], $12::int[], $13::int[], $14::int[], $15::bigint[], $16::int[], $17::int[], $18::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  paid.amount as amount,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from paid
left join made on true
order by made.item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_19))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_20))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `unlock_account_generic_entries` query
/// defined in `./src/genesis_prime/platform/store/sql/unlock_account_generic_entries.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type UnlockAccountGenericEntriesRow {
  UnlockAccountGenericEntriesRow(generic_unlock_entry_id: Int)
}

/// Gives the account `$1` the unlock entries `$2` (GenericUnlockEntry ids), in the same
/// transaction as the spend of the item that gave them, after the spend statement
/// (spend_character_item.sql or delete_character_item.sql) matched: the caller runs it only then,
/// so the item's change and the unlocks are saved together or not at all. An entry the account
/// holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
/// refuses (account_generic_unlock_entry_is_positive) raises, which rolls the whole transaction
/// back, the spend with it. The rows it returns are the entries it stored.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch; the spend statement before it has already checked the epoch.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn unlock_account_generic_entries(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(UnlockAccountGenericEntriesRow), pog.QueryError) {
  let decoder = {
    use generic_unlock_entry_id <- decode.field(0, decode.int)
    decode.success(UnlockAccountGenericEntriesRow(generic_unlock_entry_id:))
  }

  "-- Gives the account `$1` the unlock entries `$2` (GenericUnlockEntry ids), in the same
-- transaction as the spend of the item that gave them, after the spend statement
-- (spend_character_item.sql or delete_character_item.sql) matched: the caller runs it only then,
-- so the item's change and the unlocks are saved together or not at all. An entry the account
-- holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
-- refuses (account_generic_unlock_entry_is_positive) raises, which rolls the whole transaction
-- back, the spend with it. The rows it returns are the entries it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the spend statement before it has already checked the epoch.
insert into account_generic_unlock (account_id, generic_unlock_entry_id)
select $1, entry
from unnest($2::int[]) as entry
on conflict do nothing
returning generic_unlock_entry_id;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `unlock_costume_item` query
/// defined in `./src/genesis_prime/platform/store/sql/unlock_costume_item.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type UnlockCostumeItemRow {
  UnlockCostumeItemRow(item2_id: Int)
}

/// The unlock of an item's look, all or none, in one statement: a `$9` above 0 is taken off the
/// amount the character holds of the currency type `$7`, the bits `$6` are set in the flags byte of
/// the item `$4`, and the look of its Item2 `$5` is added to the account `$2`'s.
///
/// It changes only while the character `$1` of the account `$2` is still held by the login that
/// asks, that is while its `session_epoch` ($3) is still the one that login was told
/// (load_character.sql), only while the item is the character's, of that Item2, at the location
/// `$10` and the bag index `$11`, and, for a cost above 0, only while the character holds exactly
/// `$8` of the currency and at least the cost; otherwise it changes nothing and returns no row. A
/// look the account holds already breaks the statement, which then pays nothing. The statement runs
/// after lock_character_for_save.sql in one transaction, so it waits for a login that is raising
/// the epoch and then reads the epoch that login stored.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn unlock_costume_item(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  held_item_guid: Int,
  held_item2_id: Int,
  arg_6: Int,
  held_currency_type_id: Int,
  arg_8: Int,
  arg_9: Int,
  held_location: Int,
  held_bag_index: Int,
) -> Result(pog.Returned(UnlockCostumeItemRow), pog.QueryError) {
  let decoder = {
    use item2_id <- decode.field(0, decode.int)
    decode.success(UnlockCostumeItemRow(item2_id:))
  }

  "-- The unlock of an item's look, all or none, in one statement: a `$9` above 0 is taken off the
-- amount the character holds of the currency type `$7`, the bits `$6` are set in the flags byte of
-- the item `$4`, and the look of its Item2 `$5` is added to the account `$2`'s.
--
-- It changes only while the character `$1` of the account `$2` is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the item is the character's, of that Item2, at the location
-- `$10` and the bag index `$11`, and, for a cost above 0, only while the character holds exactly
-- `$8` of the currency and at least the cost; otherwise it changes nothing and returns no row. A
-- look the account holds already breaks the statement, which then pays nothing. The statement runs
-- after lock_character_for_save.sql in one transaction, so it waits for a login that is raising
-- the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_item as held
      where held.item_guid = $4
        and held.character_id = $1
        and held.item2_id = $5
        and held.location = $10
        and held.bag_index = $11
    )
    and (
      $9::bigint = 0
      or (
        coalesce((
          select held.amount
          from character_currency as held
          where held.character_id = character.character_id
            and held.currency_type_id = $7
        ), 0) = $8
        and $9 > 0
        and $8 >= $9
      )
    )
),
spent as (
  update character_currency as held
  set amount = held.amount - $9
  where held.character_id = $1
    and held.currency_type_id = $7
    and $9 > 0
    and exists (select 1 from allowed)
  returning held.amount
),
flagged as (
  update character_item as held
  set item_flags = (held.item_flags | $6::int)::smallint
  where held.item_guid = $4
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
)
insert into account_costume_item (account_id, item2_id)
select $2, $5 from allowed
returning item2_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(held_item_guid))
  |> pog.parameter(pog.int(held_item2_id))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(held_currency_type_id))
  |> pog.parameter(pog.int(arg_8))
  |> pog.parameter(pog.int(arg_9))
  |> pog.parameter(pog.int(held_location))
  |> pog.parameter(pog.int(held_bag_index))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The guild `$1` has the perk `$2`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn unlock_guild_perk(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The guild `$1` has the perk `$2`.
insert into \"character\".guild_perk (guild_id, perk_id)
values ($1, $2);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `unlock_path` query
/// defined in `./src/genesis_prime/platform/store/sql/unlock_path.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type UnlockPathRow {
  UnlockPathRow(amount: Int)
}

/// A path unlocked and paid for, in one statement: the character `$1` of the account `$2`
/// changes its unlocked paths from `$4` to `$5` and the account's total of the account currency
/// type `$6` is lowered from `$7` to `$8`, both or neither. It changes nothing and returns no
/// row unless the character is still held by the login that asks (its `session_epoch` is still
/// the `$3` that login was told, load_character.sql), the character holds exactly the mask `$4`,
/// the account has a row for the currency that holds exactly `$7` (a missing row reads as 0,
/// which no cost can be paid from, so none is made), and `$8` is from 0 to `$7`. The account's
/// id is in the statement, as for a load. The row it returns holds the total after the debit.
///
/// The mask's update takes its rows from the debit's, and the debit takes its row from the
/// character's conditions, so one cannot happen without the other. A mask the character table's
/// checks refuse (from 0 to 15, holding the active path's bit; migration 0077) fails the
/// statement, which rolls the debit back with it.
///
/// The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
/// login that is raising the epoch and then reads the epoch that login stored. That lock is the
/// character's, and the total is the account's, shared by its other characters, whose own
/// statements do not wait for this one: the debit's own condition on the amount, which a
/// concurrent change of the row makes false once it commits (the update tests the row again in
/// READ COMMITTED), keeps a second character's unlock from spending the same tokens and a
/// total another session saved meanwhile (a turn-in's add_account_currency.sql) from being
/// overwritten with one worked out from the older amount.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn unlock_path(
  db: pog.Connection,
  character_id: Int,
  character_account_id: Int,
  character_session_epoch: Int,
  character_unlocked_paths: Int,
  unlocked_paths: Int,
  account_currency_type_id: Int,
  arg_7: Int,
  arg_8: Int,
) -> Result(pog.Returned(UnlockPathRow), pog.QueryError) {
  let decoder = {
    use amount <- decode.field(0, decode.int)
    decode.success(UnlockPathRow(amount:))
  }

  "-- A path unlocked and paid for, in one statement: the character `$1` of the account `$2`
-- changes its unlocked paths from `$4` to `$5` and the account's total of the account currency
-- type `$6` is lowered from `$7` to `$8`, both or neither. It changes nothing and returns no
-- row unless the character is still held by the login that asks (its `session_epoch` is still
-- the `$3` that login was told, load_character.sql), the character holds exactly the mask `$4`,
-- the account has a row for the currency that holds exactly `$7` (a missing row reads as 0,
-- which no cost can be paid from, so none is made), and `$8` is from 0 to `$7`. The account's
-- id is in the statement, as for a load. The row it returns holds the total after the debit.
--
-- The mask's update takes its rows from the debit's, and the debit takes its row from the
-- character's conditions, so one cannot happen without the other. A mask the character table's
-- checks refuse (from 0 to 15, holding the active path's bit; migration 0077) fails the
-- statement, which rolls the debit back with it.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. That lock is the
-- character's, and the total is the account's, shared by its other characters, whose own
-- statements do not wait for this one: the debit's own condition on the amount, which a
-- concurrent change of the row makes false once it commits (the update tests the row again in
-- READ COMMITTED), keeps a second character's unlock from spending the same tokens and a
-- total another session saved meanwhile (a turn-in's add_account_currency.sql) from being
-- overwritten with one worked out from the older amount.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character.unlocked_paths = $4
    and $8::bigint between 0 and $7::bigint
),
debited as (
  update account_currency
  set amount = $8::bigint
  from allowed
  where account_currency.account_id = $2
    and account_currency.account_currency_type_id = $6
    and account_currency.amount = $7::bigint
  returning account_currency.amount
),
unlocked as (
  update character
  set unlocked_paths = $5
  from debited
  where character.character_id = $1
  returning character.character_id
)
select debited.amount
from debited, unlocked;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(character_account_id))
  |> pog.parameter(pog.int(character_session_epoch))
  |> pog.parameter(pog.int(character_unlocked_paths))
  |> pog.parameter(pog.int(unlocked_paths))
  |> pog.parameter(pog.int(account_currency_type_id))
  |> pog.parameter(pog.int(arg_7))
  |> pog.parameter(pog.int(arg_8))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The guild `$1` takes the info text `$2`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn update_guild_info_message(
  db: pog.Connection,
  arg_1: Int,
  info_message: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The guild `$1` takes the info text `$2`.
update \"character\".guild
set info_message = $2
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(info_message))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The character `$2` of the guild `$1` takes the note `$3`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn update_guild_member_note(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  note: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The character `$2` of the guild `$1` takes the note `$3`.
update \"character\".guild_member
set note = $3
where guild_id = $1 and character_id = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.text(note))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The guild `$1` takes the message of the day `$2`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn update_guild_message_of_the_day(
  db: pog.Connection,
  arg_1: Int,
  message_of_the_day: String,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The guild `$1` takes the message of the day `$2`.
update \"character\".guild
set message_of_the_day = $2
where guild_id = $1;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(message_of_the_day))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// The rank `$2` of the guild `$1` takes the name `$3` and the permission word `$4`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn update_guild_rank(
  db: pog.Connection,
  guild_id: Int,
  arg_2: Int,
  arg_3: String,
  permissions: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- The rank `$2` of the guild `$1` takes the name `$3` and the permission word `$4`.
update \"character\".guild_rank
set name = $3, permissions = $4
where guild_id = $1 and rank_index = $2;
"
  |> pog.query
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.text(arg_3))
  |> pog.parameter(pog.int(permissions))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `update_residence_decor` query
/// defined in `./src/genesis_prime/platform/store/sql/update_residence_decor.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type UpdateResidenceDecorRow {
  UpdateResidenceDecorRow(decor_id: Int)
}

/// Stores decor of a residence as given, one element of the arrays for each, only while the
/// residence is the character's and the login of the epoch is its current one. A parent of 0 is
/// none. Answers the ids stored, fewer than asked when a decor is not the residence's.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn update_residence_decor(
  db: pog.Connection,
  c_haracter_id: Int,
  c_account_id: Int,
  c_session_epoch: Int,
  r_esidence_id: Int,
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(Int),
  arg_8: List(Int),
  arg_9: List(Int),
  arg_10: List(Float),
  arg_11: List(Float),
  arg_12: List(Float),
  arg_13: List(Float),
  arg_14: List(Float),
  arg_15: List(Float),
  arg_16: List(Float),
  arg_17: List(Float),
  arg_18: List(Int),
) -> Result(pog.Returned(UpdateResidenceDecorRow), pog.QueryError) {
  let decoder = {
    use decor_id <- decode.field(0, decode.int)
    decode.success(UpdateResidenceDecorRow(decor_id:))
  }

  "-- Stores decor of a residence as given, one element of the arrays for each, only while the
-- residence is the character's and the login of the epoch is its current one. A parent of 0 is
-- none. Answers the ids stored, fewer than asked when a decor is not the residence's.
update residence_decor d
set color_shift_id = changed.colour, decor_type = changed.decor_type,
  mannequin_word = changed.mannequin_word, plot_index = changed.plot_index, scale = changed.scale,
  position_x = changed.position_x, position_y = changed.position_y,
  position_z = changed.position_z, rotation_x = changed.rotation_x,
  rotation_y = changed.rotation_y, rotation_z = changed.rotation_z,
  rotation_w = changed.rotation_w, parent_decor_id = nullif(changed.parent, 0)
from residence r, character c,
  unnest($5::bigint[], $6::int[], $7::int[], $8::bigint[], $9::int[], $10::real[], $11::real[],
  $12::real[], $13::real[], $14::real[], $15::real[], $16::real[], $17::real[], $18::bigint[])
  as changed(decor_id, colour, decor_type, mannequin_word, plot_index, scale, position_x,
  position_y, position_z, rotation_x, rotation_y, rotation_z, rotation_w, parent)
where d.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and d.decor_id = changed.decor_id
returning d.decor_id;
"
  |> pog.query
  |> pog.parameter(pog.int(c_haracter_id))
  |> pog.parameter(pog.int(c_account_id))
  |> pog.parameter(pog.int(c_session_epoch))
  |> pog.parameter(pog.int(r_esidence_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_7))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_8))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_9))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_10))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_11))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_12))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_13))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_14))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_15))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_16))
  |> pog.parameter(pog.array(fn(value) { pog.float(value) }, arg_17))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_18))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `wear_costume` query
/// defined in `./src/genesis_prime/platform/store/sql/wear_costume.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type WearCostumeRow {
  WearCostumeRow(character_id: Int)
}

/// Stores the index of the costume the character `$1` of the account `$2` wears, `$4`, -1 for none,
/// only while the character is still held by the login that asks (`session_epoch` $3). No row means
/// nothing changed.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn wear_costume(
  db: pog.Connection,
  character_id: Int,
  account_id: Int,
  session_epoch: Int,
  arg_4: Int,
) -> Result(pog.Returned(WearCostumeRow), pog.QueryError) {
  let decoder = {
    use character_id <- decode.field(0, decode.int)
    decode.success(WearCostumeRow(character_id:))
  }

  "-- Stores the index of the costume the character `$1` of the account `$2` wears, `$4`, -1 for none,
-- only while the character is still held by the login that asks (`session_epoch` $3). No row means
-- nothing changed.
update character
set costume_index = nullif($4::int, -1)::smallint
where character_id = $1
  and account_id = $2
  and session_epoch = $3
returning character_id;
"
  |> pog.query
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.int(session_epoch))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `withdraw_guild_bank_stack` query
/// defined in `./src/genesis_prime/platform/store/sql/withdraw_guild_bank_stack.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type WithdrawGuildBankStackRow {
  WithdrawGuildBankStackRow(item_guid: Int)
}

/// Moves the whole stack of the item `$3` of the bank of the guild `$2` into the bag index `$4`
/// of the character `$1`, under its guid. A slot that holds an item breaks
/// `character_item_one_per_slot` and the statement changes nothing.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn withdraw_guild_bank_stack(
  db: pog.Connection,
  arg_1: Int,
  guild_id: Int,
  item_guid: Int,
  arg_4: Int,
) -> Result(pog.Returned(WithdrawGuildBankStackRow), pog.QueryError) {
  let decoder = {
    use item_guid <- decode.field(0, decode.int)
    decode.success(WithdrawGuildBankStackRow(item_guid:))
  }

  "-- Moves the whole stack of the item `$3` of the bank of the guild `$2` into the bag index `$4`
-- of the character `$1`, under its guid. A slot that holds an item breaks
-- `character_item_one_per_slot` and the statement changes nothing.
with left_bank as (
  delete from \"character\".guild_bank_item
  where guild_id = $2 and item_guid = $3
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count,
  random_stats, charges, item_flags, durability_lost)
overriding system value
select item_guid, $1, item2_id, 1, $4, stack_count, random_stats, charges, item_flags,
  durability_lost
from left_bank
returning item_guid;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(guild_id))
  |> pog.parameter(pog.int(item_guid))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
