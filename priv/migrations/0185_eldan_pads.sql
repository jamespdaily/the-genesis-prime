-- The teleporter pads that lead into Grimvault's closed rooms and onto the Core's floors.
-- Each pad and landing is a WorldLocation2 row of World 1061, on a teleporter prop of the
-- client's map unless the group says otherwise. The client holds no table of pairs, so each
-- group says what pairs it. A row's source is `client` where a QuestDirection entry names
-- the pad and `WorldZone.worldLocation2IdExit` names the landing, `bezgelor` where the pair
-- or its way back is bezgelor's, and `server_choice` where the server picks.

-- The pod under the Bio-Mech Facility leads to the Divergence, and a pad there leads on to
-- Phagelab Level 1: the pair of those two markers is replaced.
delete from content.teleporter_pad
where (from_world_location2_id, to_world_location2_id) in ((33429, 33464), (33464, 33429));

-- The Divergence, Phagelab Level 1 and the floors of the Core. QuestDirection 492 of quest
-- 8164 ("Pass through the Divergence to reach the Phagelabs") names 33429 and 33463, and
-- those of quests 8354 to 8357 and 8604 name the Core's pads. Each landing is the exit
-- marker of WorldZone 2299, 2336 or 2274 to 2278. No record names the
-- ways back: that each pad goes both ways is the server's choice, as 108 of bezgelor's 118
-- recorded pads do.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (33429, 33438, 'client'), (33438, 33429, 'server_choice'),
  (33463, 33464, 'client'), (33464, 33463, 'server_choice'),
  (33437, 33307, 'client'), (33307, 33437, 'server_choice'),
  (33308, 33446, 'client'), (33446, 33308, 'server_choice'),
  (33447, 33358, 'client'), (33358, 33447, 'server_choice'),
  (33366, 33431, 'client'), (33431, 33366, 'server_choice'),
  (33432, 33435, 'client'), (33435, 33432, 'server_choice');

-- Phagelab Levels 2 and 3. QuestDirection 799 of quest 8159 names both pads, 33439 and 33441,
-- and each landing is the exit marker of WorldZone 2342 or 2348. The ways back are the
-- server's choice, as above.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (33439, 33440, 'client'), (33440, 33439, 'server_choice'),
  (33441, 33442, 'client'), (33442, 33441, 'server_choice');

-- The Nursery: from its hall to the Nursery Checkpoint, the Observation Rooms, the
-- Transfusion Chamber, the six chambers of quest 9016 and the Genesis Chamber. bezgelor's
-- records, from a recording of the live game that goes through each pad both ways.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (41219, 41222, 'bezgelor'), (41222, 41219, 'bezgelor'),
  (41223, 41226, 'bezgelor'), (41226, 41223, 'bezgelor'),
  (41227, 41229, 'bezgelor'), (41229, 41227, 'bezgelor'),
  (41244, 41266, 'bezgelor'), (41266, 41244, 'bezgelor'),
  (41245, 41251, 'bezgelor'), (41251, 41245, 'bezgelor'),
  (41246, 41252, 'bezgelor'), (41252, 41246, 'bezgelor'),
  (41247, 41253, 'bezgelor'), (41253, 41247, 'bezgelor'),
  (41248, 41256, 'bezgelor'), (41256, 41248, 'bezgelor'),
  (41249, 41255, 'bezgelor'), (41255, 41249, 'bezgelor'),
  (41250, 41254, 'bezgelor'), (41254, 41250, 'bezgelor');

-- The way into the Nursery's hall is no pad: at 40798 stands the Crumbling Floor (Creature2
-- 52496), 67 m above it. The server puts a player who walks onto it at the hall's arrival
-- place (41220, the exit marker of WorldZone 2877), and leads one who walks onto that
-- place out to the surface (41221). Both are the server's choice.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (40798, 41220, 'server_choice'), (41220, 41221, 'server_choice');

-- The Decontamination and Recontamination Rooms (QuestDirection 929 to 931 and 1000 to
-- 1002, the exit markers of WorldZone 2984 and 3003).
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (41295, 41302, 'client'), (41302, 41295, 'bezgelor'),
  (42417, 42418, 'client'), (42418, 42417, 'bezgelor');

-- The Conduit, from the platforms of the Beta and Gamma Sectors (QuestDirection 887 and 892
-- to 895). 40996 is the exit marker of WorldZone 2956; 34947 is bezgelor's twin of it.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (34949, 34947, 'bezgelor'), (34947, 34949, 'bezgelor'),
  (40998, 40996, 'client'), (40996, 40998, 'bezgelor');
