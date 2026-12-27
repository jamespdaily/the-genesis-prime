-- The supply satchel's count of the material `$4` of the character `$1` of the account `$2` set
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
