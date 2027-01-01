-- The two crashed ships of Western Grimvault in World 1061: the Fist of Azrion (WorldZone 2081)
-- and the Widowmaker (WorldZone 2309), 500 apart along x under the ground. Written by hand: the
-- exit console of each ship. The yes at a ship's consoles is a row of `content.zone_exit`.
--
-- The exit consoles (Creature2 38467 and 46792) are `bezgelor` rows of bezgelor 3211739ae's
-- designed_scenery.json: x and z in the metre the retail record gives, height and facing from
-- bezgelor. Their displays are the one entry of each creature's display group.
--
-- compared with spawn.tsv e343e8f9966072cf0147fe738cb19e2ebc9987440e9f8325babda3133ddef002

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('bezgelor', 10, 38467, 1061, 2081, 1536.6, -1528.75, -4266.84, 1.5708, 0, -1.5708, 27415, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 46792, 1061, 2309, 2036.57, -1528.5, -4266.77, 1.5708, 0, -1.5708, 27725, 0, 219, 219, 0, 0, null, null, false);
