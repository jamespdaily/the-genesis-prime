-- The Core: the six Defiled Consoles and Drusera in World 1982, which the pad of the Inner Core
-- Chamber leads into. Written by hand. Each stand is a `client` row at a WorldLocation2 marker of
-- WorldZone 2306, at the marker's position and facing as the client turns it
-- (`0x1401b2fe0`): the consoles (Creature2 42552) at 34637 to 34642, which QuestDirection 489
-- names, and Drusera (Creature2 41756) at 33902, the receiver marker of quest 8356. Each display is
-- the one entry of the creature's display group, and Drusera's level is the only one of its
-- Creature2 row.
--
-- Gap: Grimvault's quest 8357 With Great Power cannot be finished, as its goal 15042 counts a spell cast in Drusera's form, which the server does not have
-- Gap: the Entity (Creature2 51017), its shades at the consoles and the scene in which Drusera drives it out are not shown, so goal 16146 of quest 8356 is done as soon as it opens
-- Gap: the two portals of The Core (Creature2 51458 and 51459) do not stand, so the way out is the pad at its entrance
-- Gap: the Defiled Probes of The Core do not stand, and no goal needs them
-- Gap: whether each of several players in The Core at once sees a console as usable has not been checked

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 10, 42552, 1982, 2306, -65.756, -693.03, -39.903, -2.0944, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 42552, 1982, 2306, -0.662, -693.262, -77.329, -3.1416, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 42552, 1982, 2306, 64.383, -693.014, -40.193, 2.0944, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 42552, 1982, 2306, 64.659, -693.03, 35.457, 1.0472, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 42552, 1982, 2306, -0.991, -693.262, 73.068, 0.0, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 42552, 1982, 2306, -65.721, -693.03, 35.76, -1.0472, 0, 0, 28550, 0, 219, 219, 0, 0, null, null, false),
  ('client', 0, 41756, 1982, 2306, -78.614, -693.38, -1.891, -1.5708, 0, 0, 29337, 0, 219, 219, 0, 0, null, null, false);

insert into content.spawn_stat (spawn_id, stat, value)
select stand.id, 10, 50
from content.spawn stand
where stand.place = 'the_core' and stand.creature_id = 41756;
