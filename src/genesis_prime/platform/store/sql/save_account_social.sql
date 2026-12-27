-- The account's row of its own status replaced whole, only while the character `$1` is the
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
