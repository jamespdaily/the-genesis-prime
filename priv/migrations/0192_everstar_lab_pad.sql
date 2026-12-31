-- The door of Exo-Lab 71 on Everstar Grove's hillside leads into the lab, and a pad at the
-- landing leads back out. QuestDirection 600 names 21761, and 21763 is the exit marker of
-- WorldZone 1477, so the way in is `client`. No record names the way back: that the pad goes
-- both ways is the server's choice.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values (21761, 21763, 'client'), (21763, 21761, 'server_choice');
