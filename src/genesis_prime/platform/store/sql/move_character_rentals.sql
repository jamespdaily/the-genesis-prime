-- Moves the end of each rented mount of the character `$1` on by the time the player was away:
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
