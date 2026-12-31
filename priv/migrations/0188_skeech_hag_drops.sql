-- One drop list written by hand, for the Skeech Hag (Creature2 26620), so that it drops Skeech
-- Hag's Head (Item2 15028), which starts quest 5863 ("Getting a Head") through the item's
-- `quest2IdActivation`.
--
-- Why by hand: the drop import reads stored spawns only, and the world database holds no row of
-- the creature. The server stands it at the circles of goal 9027 (quest 5960), so no spawn row
-- is written here.
--
-- The list is the one Drops table of the Jabbithole page `skeech-hag-59` (zone 59, Engineering
-- Sublevel Theta, captured 2015-04-17 10:22:39), with its kills, items and the drops of each as
-- the page prints them: 40 items over 1,098 kills, 659 of them the head. The table names no
-- version, so the list has none. The page's level (5), rank and solo eliteness are the
-- creature's. Its source is `server_choice`: the import owns, and may retire, a `retail_record`
-- list, and this is not one. A row of a deprecated item is kept as the page has it; the load
-- leaves such an item out of what a kill can give.

with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, source)
  values (
    26620, 1098, 'http://www.jabbithole.com/npcs/skeech-hag-59',
    '20150417102239', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (15028, 659),
  (14516, 158),
  (8195, 125),
  (14400, 32),
  (27582, 20),
  (14838, 20),
  (20791, 16),
  (12044, 9),
  (8587, 7),
  (13812, 5),
  (12046, 4),
  (27819, 3),
  (27769, 3),
  (13355, 3),
  (50873, 2),
  (13357, 2),
  (8561, 2),
  (13682, 2),
  (10425, 2),
  (13713, 2),
  (13359, 2),
  (10426, 2),
  (10481, 1),
  (10427, 1),
  (13856, 1),
  (1204, 1),
  (27664, 1),
  (13353, 1),
  (8563, 1),
  (13638, 1),
  (13593, 1),
  (8490, 1),
  (10424, 1),
  (50806, 1),
  (50851, 1),
  (4753, 1),
  (27603, 1),
  (7339, 1),
  (50807, 1),
  (1222, 1)
) as drop (item2_id, drops);
