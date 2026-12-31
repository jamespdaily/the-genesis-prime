-- Drop lists written by hand for seven creatures, so that each drops the item that starts its
-- quest (the item's `quest2IdActivation`):
--
--   creature                          item                               quest
--   21534 Site 14 Augmentor           12523                              4832
--   24878 Quartermaster An'dal        14251                              5743
--   30321 Doomsting                   17621                              6630
--   35991 Grimclaw                    40692                              9412
--   39644 Bulgoth the Wallbreaker     21417 (Bulgoth's Toe)              7678
--   25989 Eldan Augmentor             15031                              5967
--   27358 Arvin Wildvine              15521 (the Wildvine Chronicle)     6146
--
-- Why by hand: the drop import leaves each creature out or takes a page without the item.
--   - 21534: 2 of its 9 spawns stand in another zone than its page's.
--   - 24878, 30321: the page's Eliteness differs from the creature's.
--   - 25989: its page is of zone 57, The Elder Vault, which is no zone of its spawn. The page's
--     places lie beside the spawn, and its level (4) and health (570) are the creature's.
--   - 35991, 39644, 27358: the page the import takes does not list the item.
--
-- Each list is the first, newest ('Drop 5') table of one Jabbithole page, with its kills, items
-- and the drops of each as the page prints them. Its source is `server_choice`: the import owns,
-- and may retire, a `retail_record` list, and these are not its. A row of a deprecated item is
-- kept as the page has it; the load leaves such an item out of what a kill can give.
--
-- Two rows are no record of a page: no page lists Bulgoth's Toe or the Wildvine Chronicle. Each
-- item is the creature's by the client's own quest text (469518 for quest 7678,
-- `$(creature=39644)`, "its big toe"; 238582 for quest 6146, `$(creature=27358)`, whose
-- scribblings are the chronicle). HOW OFTEN IT DROPPED IS A GUESS of this server: 5 of the 21
-- kills of Bulgoth's page and 3 of the 12 of Arvin's, near the 68 of 271 the page of the Site 14
-- Augmentor gives its own start item.
--
-- Where a run of the drop import has written a list of 35991, 39644 or 27358, the list is
-- retired first by that run, since a creature holds one list that no run has retired.

update content.creature_drop_list set retired_by_import = import_id
where creature_id in (35991, 39644, 27358) and source = 'retail_record' and retired_by_import is null;

-- Site 14 Augmentor
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    21534, 271, 'http://www.jabbithole.com/npcs/site-14-augmentor-17',
    '20170915072307', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (7439, 78),
  (12523, 68),
  (14402, 39),
  (7661, 15),
  (14401, 12),
  (14781, 5),
  (36218, 5),
  (29604, 5),
  (14775, 3),
  (29609, 3),
  (55123, 2),
  (40213, 2),
  (55595, 2),
  (14782, 2),
  (40214, 2),
  (54976, 2),
  (55245, 2),
  (55016, 2),
  (55126, 2),
  (54986, 1),
  (34739, 1),
  (54948, 1),
  (54937, 1),
  (50808, 1),
  (55118, 1),
  (54998, 1),
  (54975, 1),
  (55031, 1),
  (55064, 1),
  (55090, 1),
  (55373, 1),
  (29316, 1),
  (55211, 1),
  (55015, 1),
  (54931, 1),
  (54968, 1),
  (54942, 1),
  (55043, 1),
  (55390, 1)
) as drop (item2_id, drops);

-- Quartermaster An'dal
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    24878, 46, 'http://www.jabbithole.com/npcs/quartermaster-andal-417',
    '20170915211001', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (14251, 32),
  (7997, 6),
  (29321, 5),
  (14517, 2),
  (14518, 1)
) as drop (item2_id, drops);

-- Doomsting
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    30321, 98, 'http://www.jabbithole.com/npcs/doomsting-5',
    '20170911113123', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (3031, 31),
  (17621, 10),
  (7509, 10),
  (14402, 6),
  (14401, 6),
  (14287, 6),
  (18639, 5),
  (50807, 5),
  (51957, 3),
  (40216, 2),
  (31510, 2),
  (21614, 2),
  (40217, 2),
  (51804, 1),
  (51800, 1),
  (51814, 1),
  (51801, 1),
  (51905, 1),
  (51743, 1),
  (51713, 1),
  (21933, 1)
) as drop (item2_id, drops);

-- Grimclaw
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    35991, 35, 'http://www.jabbithole.com/npcs/grimclaw-328',
    '20170902010127', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (38746, 13),
  (29321, 4),
  (40305, 2),
  (29322, 2),
  (29613, 2),
  (40311, 1),
  (30584, 1),
  (71254, 1),
  (68831, 1),
  (67667, 1),
  (70675, 1),
  (71253, 1),
  (40692, 1),
  (20735, 1),
  (40307, 1),
  (68841, 1),
  (69507, 1)
) as drop (item2_id, drops);

-- Bulgoth the Wallbreaker
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    39644, 21, 'http://www.jabbithole.com/npcs/bulgoth-the-wallbreaker-53',
    '20170902005309', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (8396, 10),
  (14407, 2),
  (36229, 2),
  (14423, 1),
  (71337, 1),
  (44295, 1),
  (68303, 1),
  (69509, 1),
  (34738, 1),
  (21918, 1),
  (21417, 5)  -- a guess: no page lists the item
) as drop (item2_id, drops);

-- Eldan Augmentor
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    25989, 31, 'http://www.jabbithole.com/npcs/eldan-augmentor-57',
    '20170902103537', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (15031, 18),
  (7438, 8),
  (50806, 3),
  (14400, 1),
  (50826, 1)
) as drop (item2_id, drops);

-- Arvin Wildvine
with list as (
  insert into content.creature_drop_list (creature_id, kills, page_url, captured, version, source)
  values (
    27358, 12, 'http://www.jabbithole.com/npcs/arvin-wildvine-15',
    '20170902111716', 'Drop 5', 'server_choice'
  )
  returning id, kills, source
)
insert into content.creature_drop (list_id, kills, source, item2_id, drops)
select list.id, list.kills, list.source, drop.item2_id, drop.drops
from list, (values
  (14516, 3),
  (14401, 3),
  (7465, 3),
  (55075, 1),
  (54974, 1),
  (18065, 1),
  (15521, 3)  -- a guess: no page lists the item
) as drop (item2_id, drops);
