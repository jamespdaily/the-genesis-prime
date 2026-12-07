-- The rows of `spawn` a quest giver import stands for the quest givers the world database does
-- not place (`retail_giver_import`): rows of source `retail_record` at the position a retail
-- page gives, at the terrain's height, with a facing the import guesses.
--
-- A run records itself in `retail_giver_import` with the SHA-256 of the file it read and the
-- counts it made, writes the rows it wants and retires the rows it no longer produces, as the
-- retail drop import does (0056): no row is deleted, a retired row stays with the run that
-- retired it, and the load reads only the rows no run has retired. Only an import writes the
-- columns added here, and only a row of source `retail_record` may hold them.

create table retail_giver_import (
  id bigint generated always as identity,
  started_at timestamptz not null default now(),
  input_sha256 text not null,
  rows_added integer not null,
  rows_retired integer not null,
  rows_kept integer not null,
  constraint retail_giver_import_pkey primary key (id),
  constraint retail_giver_import_input_sha256_is_a_digest
    check (input_sha256 ~ '^[0-9a-f]{64}$'),
  constraint retail_giver_import_counts_are_not_negative
    check (least(rows_added, rows_retired, rows_kept) >= 0)
);
comment on table retail_giver_import is 'The runs of the quest giver import, one row each, with the counts the run made.';
comment on column retail_giver_import.input_sha256 is 'The SHA-256 of the page file the run read.';

alter table spawn
  add column import_id bigint,
  add column retired_by_import bigint,
  add column page_url text,
  add column captured text,
  add column facing_guess boolean not null default false,
  add constraint spawn_import_id_is_a_run
    foreign key (import_id) references retail_giver_import (id),
  add constraint spawn_retired_by_import_is_a_run
    foreign key (retired_by_import) references retail_giver_import (id),
  add constraint spawn_captured_is_a_stamp check (captured ~ '^[0-9]{14}$'),
  add constraint spawn_page_url_and_captured_come_together
    check ((page_url is null) = (captured is null)),
  add constraint spawn_a_run_row_names_its_page
    check (import_id is null or page_url is not null),
  add constraint spawn_only_a_run_retires_a_run_row
    check (retired_by_import is null or import_id is not null),
  add constraint spawn_only_a_retail_record_has_a_run_or_a_page
    check (
      source = 'retail_record'
      or (import_id is null and page_url is null and not facing_guess)
    );
comment on column spawn.import_id is 'The run of the quest giver import that wrote the row; none for a row another source wrote.';
comment on column spawn.retired_by_import is 'The run that stopped producing the row; the load reads only rows no run has retired.';
comment on column spawn.page_url is 'The address of the retail page the row''s position was read from.';
comment on column spawn.captured is 'When the page was captured, as 14 digits (year, month, day, hour, minute, second).';
comment on column spawn.facing_guess is 'True when the row''s facing is the importer''s guess: the retail page gives none.';

-- A creature stands once at a place among the rows no run has retired.
create unique index spawn_run_creature_world_place_is_unique
  on spawn (creature_id, world_id, x, z)
  where import_id is not null and retired_by_import is null;
