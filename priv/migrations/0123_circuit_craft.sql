-- A circuit craft, the craft that builds a weapon or armor round a power core, and the vendors of
-- its goods.
--
-- A held craft of a circuit recipe keeps the element drawn for each crafting socket of its
-- output, three bits for each of the five ItemStat entries: 1 Air, 2 Water, 3 Earth, 4 Fire,
-- 5 Logic, 6 Life and 7 Fusion, 0 for an entry that is no socket. A grid craft's is 0.
alter table "character".character_current_craft
  add column socket_groups integer not null default 0,
  add constraint character_current_craft_socket_groups_are_five_groups
    check (socket_groups between 0 and 32767);
comment on column "character".character_current_craft.socket_groups is 'The element of each crafting socket of a circuit craft, three bits an entry; 0 for a grid craft.';

-- The client's tables hold no vendor stock, and no retail record of this project's import names
-- who sold the power core parts, the catalysts or the weak power cores. This project chooses:
-- four vendbots sell all of them, and nine crafting suppliers the weak cores (bezgelor's guess
-- at who does). The client computes each price from its own tables. A vendor the import made
-- first becomes this project's here, so a later import keeps it and replaces its retail items
-- alone; positions from 1001 are past the longest retail list.
insert into content.vendor (creature_id, buy_multiplier, sell_multiplier, source)
select creature_id, 1.0, 1.0, 'server_choice'
from unnest(array[35997, 36130, 36131, 36133, 36411, 36428, 36430, 36432, 36452, 36454, 36466, 36467, 36469]) as chosen (creature_id)
on conflict (creature_id) do update
  set source = excluded.source, source_row = null;

-- The vendbots: the 20 power core parts, the 5 catalysts and the 5 weak power cores.
insert into content.vendor_item (creature_id, position, item_id, source)
select creature_id, 1000 + place, item_id, 'server_choice'
from unnest(array[35997, 36130, 36131, 36133]) as vendbot (creature_id)
cross join unnest(array[81866, 81867, 81868, 81869, 81870, 81871, 81872, 81873, 81874, 81875, 81876, 81877, 81878, 81879, 81880, 81881, 81882, 81883, 81884, 81885, 84010, 84011, 84012, 84013, 84014, 84106, 84107, 84108, 84109, 84110]) with ordinality as stock (item_id, place);

-- The crafting suppliers: the weak power cores.
insert into content.vendor_item (creature_id, position, item_id, source)
select creature_id, 1000 + place, item_id, 'server_choice'
from unnest(array[36411, 36428, 36430, 36432, 36452, 36454, 36466, 36467, 36469]) as supplier (creature_id)
cross join unnest(array[84106, 84107, 84108, 84109, 84110]) with ordinality as stock (item_id, place);
