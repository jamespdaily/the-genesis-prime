-- The five energy shards of Wilderrun (quest 7759) and the pads of the Strange Glade and of the
-- Luminai complex.
--
-- The shard (Creature2 58900) stands because objective 18016 needs it: the client's visibility
-- prerequisite 28688 ties it to that goal, and a player meets the goal by moving through it.
insert into content.standing_creature (creature_id, objective_id, source)
values
  (58900, 18016, 'client');

-- The glade's pad (WorldLocation2 32354) leads to the exit marker of the complex (32360, WorldZone
-- 2184 worldLocation2IdExit). No record of the client names the way back: it is bezgelor's.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (32354, 32360, 'client'),
  (32360, 32354, 'bezgelor');
