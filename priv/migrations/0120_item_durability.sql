-- The durability an item has lost, in whole points. The most an item holds is its power level
-- plus 20, from the client's tables, so only the loss is kept: a new item has lost 0. An item
-- keeps its loss wherever it is held, so the realm bank's and a mail's rows hold it too.
alter table character_item
  add column durability_lost smallint not null default 0,
  add constraint character_item_durability_lost_is_not_negative check (durability_lost >= 0);

alter table account.realm_bank_item
  add column durability_lost smallint not null default 0,
  add constraint realm_bank_item_durability_lost_is_not_negative check (durability_lost >= 0);

alter table "character".mail_item
  add column durability_lost smallint not null default 0,
  add constraint mail_item_durability_lost_is_not_negative check (durability_lost >= 0);

comment on column character_item.durability_lost is
  'The points of durability the item has lost.';
comment on column account.realm_bank_item.durability_lost is
  'The points of durability the item has lost.';
comment on column "character".mail_item.durability_lost is
  'The points of durability the item has lost.';

-- How much a death takes is not in the client. 5 percent of each worn item's most durability
-- is a guess the server keeps here until a source shows the value.
alter table game_number
  drop constraint game_number_unit_is_known,
  add constraint game_number_unit_is_known
    check (unit in ('units', 'ms', 'threat', 'fraction', 'multiplier', 'count', 'percent'));

insert into game_number_name (name, unit) values
  ('gear_death_loss_percent', 'percent');

insert into game_number (name, value, unit, source) values
  ('gear_death_loss_percent', 5, 'percent', 'server_choice');

alter table game_number
  add constraint game_number_gear_death_loss_percent_is_from_1_to_100
    check (name <> 'gear_death_loss_percent' or (value between 1 and 100 and value = trunc(value)));
