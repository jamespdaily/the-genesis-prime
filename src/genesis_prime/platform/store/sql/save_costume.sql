-- Stores the costume at the index `$4` of the character `$1` of the account `$2`, with the mask of
-- shown slots `$5` and the seven items `$6`, over the one stored there, only while the character is
-- still held by the login that asks (`session_epoch` $3). No row means nothing changed.
insert into character_costume (character_id, costume_index, shown_slots, item2_ids, dyes)
select character.character_id, $4::int::smallint, $5, $6::int[], array_fill(0::bigint, array[7])
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
on conflict (character_id, costume_index) do update
  set shown_slots = excluded.shown_slots,
    item2_ids = excluded.item2_ids,
    dyes = excluded.dyes
returning costume_index::int as costume_index;
