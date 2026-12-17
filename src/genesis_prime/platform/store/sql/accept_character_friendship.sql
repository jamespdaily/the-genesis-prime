-- The friendship of two characters stored, one row each, in one statement: the accepter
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
