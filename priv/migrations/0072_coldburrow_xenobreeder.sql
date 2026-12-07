-- The Coldburrow Xenobreeder (Creature2 36884, "Northern Wilds - 1 - Skeech Queen - RangedDPS
-- [NW-CBC]"): one spawn row and one drop list, written by hand.
--
-- Why by hand: the Xenobreeder drops Xenobreeder's Head (Item2 6954), which starts quest 3783
-- ("Off with Her Head!") through the item's `quest2IdActivation`, and the world database holds no
-- row of the creature, so the quest could not start. The drop import covers only creatures that
-- stand, and leaves out a creature that has a Drops page and a page without (the rule of
-- 2026-12-02), which is this one. Writing it here is the one exception, decided on 2026-12-06.
-- Each other quest with the same gap is its own decision.
--
-- The spawn row (source `retail_record`, no run, so no importer counts or retires it) stands at
-- the place Jabbithole's page `coldburrow-xenobreeder-1` (zone 1, Northern Wilds, captured
-- 2017-09-02 20:16:14) gives: the page lists 43 sightings, and x 5056 and z -5786 are the medians
-- of their x and z. A median of a spread of sightings is not a sighting, so `location_guess_of`
-- stays null: the row is not "location 1 of N". The values the page does not give:
--   - area 597 is the server's pick: the area of the nearest world-database row of a creature
--     whose description names `[NW-CBC]`, 66 units from the point;
--   - rotation 0 is the server's pick (`facing_guess` is true: the page gives no facing);
--   - the height, -713.39, is bezgelor's y for the creature, which bezgelor marks as its own
--     guess. It is kept because the ground read at the place, -393.074, is 320 above it: the
--     terrain files hold the hill over the cavern and no cave floor, and the world database's
--     six nearest rows of area 597 (66 to 95 units away) stand at y -706 to -719. The server
--     keeps a stored height that is more than 2 off the ground.
-- The faction (463), the display (24656) and the outfit (0) are the client's Creature2 row
-- and its display group's one entry.
--
-- The drop list (source `server_choice`: the importer owns, and may retire, a `retail_record`
-- list, and this one is not its) is the first, newest table of the page `coldburrow-xenobreeder-219`
-- (zone 219, Coldburrow Cavern, captured 2017-09-02 18:45:19): 126 kills, with the items and the
-- drops of each as the page prints them. The page marks three facts, which are retail's: the
-- Head is the quest item, the table is of version 'Drop 5', and the kills are 126. The weights
-- are the drops, as for every list.

insert into spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values (
  'retail_record', 0, 36884, 426, 597, 5056, -713.39, -5786,
  0, 0, 0, 24656, 0,
  463, 463, 0, 0,
  'http://www.jabbithole.com/npcs/coldburrow-xenobreeder-1', '20170902201614', true
);

with list as (
  insert into creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    36884, 126, 'http://www.jabbithole.com/npcs/coldburrow-xenobreeder-219',
    '20170902184519', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (6954, 83),
  (14516, 23),
  (8195, 12),
  (50806, 4),
  (50848, 1),
  (50882, 1),
  (50867, 1),
  (51172, 1)
) as drop (item2_id, drops);
