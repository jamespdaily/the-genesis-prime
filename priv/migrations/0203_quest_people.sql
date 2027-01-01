-- The creatures of the three open worlds that a quest goal names for a talk or a cast and that
-- are Friendly to both player factions, so that only a row here stands them (the
-- standing_creature table). Each row names one goal of its creature; the client names the
-- creature there.
--
-- A talk goal (QuestObjective type 3) names its creature in `data`. Creature2 24359 and 24360
-- are targets of the talk checklist 8209 (type 18) of quest 5544, whose TargetGroup 4163 lists
-- 24358 to 24362: the five stand together, each with its own bit. Creature2 31054 is listed by
-- the reward pane of the cast goal 12521.
insert into content.standing_creature (creature_id, objective_id, source)
values
  -- World 22
  (13663, 5078, 'client'),
  (13809, 5084, 'client'),
  (13993, 5207, 'client'),
  (30224, 10271, 'client'),
  (39374, 14405, 'client'),
  (48657, 9793, 'client'),
  (58572, 14703, 'client'),
  (71582, 19316, 'client'),
  -- World 51
  (24119, 8239, 'client'),
  (24120, 8240, 'client'),
  (24121, 8241, 'client'),
  (24122, 8242, 'client'),
  (24358, 8315, 'client'),
  (24359, 8209, 'client'),
  (24360, 8209, 'client'),
  (24361, 8318, 'client'),
  (24362, 8211, 'client'),
  (24376, 8212, 'client'),
  (26210, 8857, 'client'),
  (26286, 8933, 'client'),
  (26717, 9047, 'client'),
  (31054, 12521, 'client'),
  (33720, 12918, 'client'),
  (33887, 13061, 'client'),
  (35625, 12987, 'client'),
  -- World 1061
  (34727, 13201, 'client'),
  (37790, 15118, 'client'),
  (41796, 14877, 'client'),
  (42418, 16114, 'client'),
  (47030, 16133, 'client'),
  (51479, 13978, 'client'),
  (58989, 17906, 'client'),
  (62404, 18122, 'client'),
  (62418, 18267, 'client'),
  (63359, 18422, 'client'),
  (70251, 19002, 'client');
