-- The drops of a creature, as a list of items with a weight each. A list is the one a run
-- of the drop import (`retail_drop_import`) wrote for a creature, or a row another source
-- wrote. A run retires a list it no longer produces and writes a new one when a list
-- changes; no list or row is deleted, and the load reads only lists no run has retired.

create table retail_drop_import (
  id bigint generated always as identity,
  started_at timestamptz not null default now(),
  input_sha256 text not null,
  lists_added integer not null,
  lists_retired integer not null,
  lists_kept integer not null,
  constraint retail_drop_import_pkey primary key (id),
  constraint retail_drop_import_input_sha256_is_a_digest
    check (input_sha256 ~ '^[0-9a-f]{64}$'),
  constraint retail_drop_import_counts_are_not_negative
    check (least(lists_added, lists_retired, lists_kept) >= 0)
);
comment on table retail_drop_import is 'The runs of the drop import, one row each, with the counts the run made.';
comment on column retail_drop_import.input_sha256 is 'The SHA-256 of the file the run read.';

create table creature_drop_list (
  id bigint generated always as identity,
  creature_id integer not null,
  kills integer not null,
  page_url text not null,
  captured text not null,
  version text,
  source text not null,
  rank_guess boolean not null default false,
  import_id bigint,
  retired_by_import bigint,
  constraint creature_drop_list_pkey primary key (id),
  constraint creature_drop_list_id_kills_source_is_unique unique (id, kills, source),
  constraint creature_drop_list_creature_id_is_a_creature
    check (creature_id between 1 and 262143),
  constraint creature_drop_list_kills_is_positive check (kills > 0),
  constraint creature_drop_list_captured_is_a_stamp check (captured ~ '^[0-9]{14}$'),
  constraint creature_drop_list_version_is_known
    check (version is null or version in ('Drop 5', 'Drop 4', 'launch')),
  constraint creature_drop_list_source_is_a_content_source
    foreign key (source) references content_source (name),
  constraint creature_drop_list_import_id_is_a_run
    foreign key (import_id) references retail_drop_import (id),
  constraint creature_drop_list_retired_by_import_is_a_run
    foreign key (retired_by_import) references retail_drop_import (id),
  constraint creature_drop_list_only_a_retail_record_has_a_run
    check (source = 'retail_record' or (import_id is null and retired_by_import is null)),
  constraint creature_drop_list_only_a_retail_record_is_a_rank_guess
    check (source = 'retail_record' or not rank_guess)
);
create unique index creature_drop_list_creature_id_is_unique
  on creature_drop_list (creature_id) where retired_by_import is null;
comment on table creature_drop_list is 'The items a creature drops, as one list for each creature that no run has retired.';
comment on column creature_drop_list.kills is 'How many kills the list was recorded over; the weights of its rows are counts out of these kills.';
comment on column creature_drop_list.page_url is 'The address of the page the list was read from.';
comment on column creature_drop_list.captured is 'When the page was captured, as 14 digits (year, month, day, hour, minute, second).';
comment on column creature_drop_list.rank_guess is 'True when the list is a guess: the page it was read from is of another rank than the creature''s, and no creature of the page''s name fits it better.';
comment on column creature_drop_list.version is 'The game version the list is of; none when the page names no version.';

create table creature_drop (
  list_id bigint not null,
  kills integer not null,
  source text not null,
  item2_id integer not null,
  drops integer not null,
  constraint creature_drop_pkey primary key (list_id, item2_id),
  constraint creature_drop_source_is_a_content_source
    foreign key (source) references content_source (name),
  constraint creature_drop_list_has_this_kills_and_source
    foreign key (list_id, kills, source) references creature_drop_list (id, kills, source),
  constraint creature_drop_item2_id_is_positive check (item2_id > 0),
  constraint creature_drop_drops_is_within_kills check (drops between 1 and kills)
);
comment on table creature_drop is 'One item of a creature''s drop list with its weight.';
comment on column creature_drop.kills is 'The list''s kills, held again so the table checks that drops are at most kills.';
comment on column creature_drop.source is 'The list''s source, held again so a row cannot name another source than its list.';
comment on column creature_drop.drops is 'How many of the list''s kills dropped this item; the weight of the item among the list''s items.';
