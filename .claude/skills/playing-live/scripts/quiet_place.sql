-- Where a recorded session with no --character stands its character: far from every creature the
-- server places by itself. Emptying the spawn table is not enough for that. The server also stands
-- quest creatures from the client's tables, at the quest markers no stored spawn covers
-- (root/content, objective_spawn), and the replay of a recording stands none, so a creature in the
-- player's sight is news the replay can never take.
--
-- The place is flat ground in world 51, zone 853. The nearest quest marker of that world is 1,763
-- units away on the ground plane, and a player sees 1,024 (shared/unit/sight). The height is the
-- client's own terrain there. session.sh counts the units the recording shows, so a creature that
-- comes to stand near this place fails the session.
--
-- The psql variable account is the play account's login name; the row is the account's first by
-- character_id, the one the run plays. session.sh requires exactly one returned row.
update character
set world_id = 51, world_zone_id = 853,
    position_x = 4300, position_y = -593.83, position_z = -6552,
    rotation_yaw = 0, rotation_pitch = 0, rotation_roll = 0
where character_id = (
  select character_id from character
  where account_id = (select account_id from account where login_name = :'account')
  order by character_id limit 1
)
returning character_id;
