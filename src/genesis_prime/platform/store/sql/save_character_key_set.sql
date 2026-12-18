-- The character's key set replaced whole, in one statement: the account `$2` holds the character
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
