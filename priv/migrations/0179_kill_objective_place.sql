-- A zone's place file holds the kill steps of its stands, so that a step never lacks the
-- units it counts: the file's rows are replaced with it, as `0176_place_files` says of the
-- other tables' `place` column.

alter table content.kill_objective add column place text not null default coalesce(current_setting('content.place', true), '');

comment on column content.kill_objective.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration: a place file replaces every row that names it.';
