-- Stores one report of the character `$1` about the character `$2` and returns the new row's
-- id: `$3` is the reason, `$4` the source, `$5` the unit the report was made on (0 for none,
-- stored as null: the store's worker sends an absent value as 0, since squirrel's generated
-- function takes no Option, so the nullif is the one place that turns it back), `$6` the days
-- from now of the report's time, `$7` whether the reporter asked to ignore the player
-- permanently and `$8` the text. A value the table's checks refuse stores nothing and fails with
-- the check's name; so does a reported character that is gone.
insert into support_report (kind, character_id, reported_character_id, reason, source, unit_id, days_from_now, ignore_permanently, text)
values ('player', $1, $2, $3, $4, nullif($5::bigint, 0), $6, $7, $8)
returning report_id;
