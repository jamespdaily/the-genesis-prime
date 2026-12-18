-- The bug reports and suggestions players send, one row each, kept for the people who run the
-- server to read. Nothing in the server reads them back.
--
-- A bug report holds the category the player chose; a suggestion holds none (the check below).
-- The unit and the quest are the ids the player's client sent, and are null when it sent 0 for
-- none; no row is checked against the world, since a unit is gone once it despawns. The 1 to
-- 500 limit of the text is a backstop this project chose; the client states none. The check
-- counts code points, a looser bound than the 500 UTF-16 units the rule keeps. The report
-- outlives its character: when the character is deleted the row stays and its character is
-- cleared.
create table "character".support_report (
  report_id bigint generated always as identity,
  kind text not null,
  character_id bigint,
  subcategory_id integer,
  unit_id bigint,
  quest_id bigint,
  text text not null,
  created_at timestamptz not null default now(),
  constraint support_report_pkey primary key (report_id),
  constraint support_report_kind_known
    check (kind in ('bug', 'suggestion')),
  constraint support_report_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete set null,
  constraint support_report_subcategory_by_kind
    check ((kind = 'bug') = (subcategory_id is not null)),
  constraint support_report_text_fits
    check (char_length(text) between 1 and 500)
);
create index support_report_by_created
  on "character".support_report (created_at, report_id);
comment on table "character".support_report is 'A bug report or a suggestion a player sent, kept as sent.';
comment on column "character".support_report.report_id is 'The report''s key, never made twice.';
comment on column "character".support_report.kind is 'What the player sent: bug for a bug report, suggestion for a suggestion.';
comment on column "character".support_report.character_id is 'The character that sent it; null once that character is deleted.';
comment on column "character".support_report.subcategory_id is 'The bug subcategory the player chose, the id of a row of the client''s BugSubcategory table; null for a suggestion.';
comment on column "character".support_report.unit_id is 'The id of the unit the player had selected, as the client sent it; null when it sent none.';
comment on column "character".support_report.quest_id is 'The id of the quest the player named, as the client sent it; null when it sent none.';
comment on column "character".support_report.text is 'What the player wrote.';
comment on column "character".support_report.created_at is 'When the server stored the report.';
