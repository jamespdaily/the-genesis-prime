-- Stores one bug report or suggestion of the character `$2` and returns the new row's id. `$1`
-- is the kind ('bug' or 'suggestion'). A subcategory, a unit or a quest the client sent as 0
-- (`$3`, `$4`, `$5`) is stored as null, for none: the store's worker sends an absent value as 0,
-- since squirrel's generated function takes no Option, so the nullif is the one place that
-- turns it back. A text or a combination of kind and
-- subcategory the table's checks refuse stores nothing and fails with the check's name; so does
-- a character that is gone.
insert into support_report (kind, character_id, subcategory_id, unit_id, quest_id, text)
values ($1, $2, nullif($3::int, 0), nullif($4::bigint, 0), nullif($5::bigint, 0), $6)
returning report_id;
