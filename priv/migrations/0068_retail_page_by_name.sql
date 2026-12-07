-- The retail page by name: a second `content_source` of the retail import's rows in
-- `creature_auto_attack` and `creature_special`. A row of it is an auto-attack or a special
-- that every plain retail page of a creature's name lists, for a creature that no stored
-- spawn places, so the name-and-world rule (`retail_record`) cannot match it to a page.
--
-- Like a `retail_record` row it is written by a run of the import (`retail_record_import`):
-- it carries the run that wrote it (`import_id`) and, once retired, the run that retired it
-- (`retired_by_import`), and has no `source_row`. The check on runs lets both sources carry
-- one; a row of any other source still carries none.
--
-- The column `creature_special.cooldown_source` is unchanged: the rule that gave a cooldown
-- is the client's own column or the server's guess, whichever source a row has.

insert into content_source (name) values ('retail_page_by_name');

alter table creature_auto_attack
  drop constraint creature_auto_attack_only_a_retail_record_row_has_a_run,
  add constraint creature_auto_attack_only_an_import_row_has_a_run
    check (
      source in ('retail_record', 'retail_page_by_name')
      or (import_id is null and retired_by_import is null)
    );

alter table creature_special
  drop constraint creature_special_only_a_retail_record_row_has_a_run,
  add constraint creature_special_only_an_import_row_has_a_run
    check (
      source in ('retail_record', 'retail_page_by_name')
      or (import_id is null and retired_by_import is null)
    );
