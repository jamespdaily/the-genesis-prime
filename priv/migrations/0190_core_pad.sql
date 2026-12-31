-- The pad of the Inner Core Chamber leads into The Core, a world of its own (World 1982), and
-- the pad it lands on leads back. QuestDirection 489 of quest 8356 names 33436, and 33753 is the
-- exit marker of WorldZone 2306, so the way in is `client`. No record names the way back: that
-- the pad goes both ways is the server's choice.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values (33436, 33753, 'client'), (33753, 33436, 'server_choice');
