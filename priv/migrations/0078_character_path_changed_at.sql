-- The time of a character's last change of its active path, in Unix milliseconds, which the
-- path window's cooldown counts from and the 0x6BC at entry shows the days since (opcode.0x6bc).
--
-- The column is nullable and no row is filled: a character that never changed its path has no
-- change to count from, so it has no cooldown and the client is sent -1 days, as before the
-- column. The time is never negative, the one named check the change's statement
-- (change_path_paid.sql, change_path_free.sql) can break, answered back as `SaveRefused`.
alter table character add column path_changed_at bigint;

alter table character
  add constraint character_path_changed_at_is_not_negative
    check (path_changed_at >= 0);

comment on column character.path_changed_at is 'The time of the last change of the active path in Unix milliseconds; none while the character never changed it.';
