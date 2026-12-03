-- How many items a kill drops and how many of an item a dropped stack holds. The client
-- holds no loot table and the retail record of drops holds no count: its "Drop chance" is a
-- share of the recorded drops, not a chance per kill, and it gives no stack size. So one item
-- per kill and a stack of one are the server's choice (Jim, 2026-12-02), each a row here, and
-- the pick and the grant read them (genesis_prime/data/world/game_number).
--
-- The unit `count` is new: a whole number of items, not a length, a time or a ratio. A count
-- is a whole number of 1 or more, held by the table
-- (`game_number_loot_counts_are_whole_numbers_of_1_or_more`).

alter table game_number
  drop constraint game_number_unit_is_known,
  add constraint game_number_unit_is_known
    check (unit in ('units', 'ms', 'threat', 'fraction', 'multiplier', 'count'));

insert into game_number_name (name, unit) values
  ('loot_items_per_kill', 'count'),
  ('loot_stack_count', 'count');

alter table game_number
  add constraint game_number_loot_counts_are_whole_numbers_of_1_or_more
    check (name not in ('loot_items_per_kill', 'loot_stack_count') or (value >= 1 and value = trunc(value)));

insert into game_number (name, value, unit, source) values
  ('loot_items_per_kill', 1, 'count', 'server_choice'),
  ('loot_stack_count', 1, 'count', 'server_choice');
