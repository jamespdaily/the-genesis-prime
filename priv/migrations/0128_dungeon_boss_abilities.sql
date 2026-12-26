-- What the bosses of Stormtalon's Lair (world 382) and the Sanctuary of the Swordmaiden
-- (world 1271) strike with and cast (content.boss_ability,
-- genesis_prime/shared/creature/boss_ability).
--
-- The client names no spell for a creature and no time a cast is made at. A spell is the
-- boss's by its `Spell4.description`: the encounter tag (e312 Blade-Wind, e313 Aethros, e314
-- Stormtalon, e480 Ondu, e483 Skash, e486 Rayna, e492 Selene) or the boss's name
-- (Shallaos), except 35474 and 35475, the shared auto-attacks of an unarmed ethereal
-- elemental, which Aethros is given. Guesses, every one of them: `first_ms` and `every_ms`
-- of the specials, every health window and the order of a boss's rows. The times of 39935,
-- 36042, 39596, 39641, 39730, 42043, 42420, 43316, 63469, 42059, 75935, 42472 and 42478 are
-- another server's (bezgelor), for 39935, 36042, 39596, 43316, 63469 and 75935 those it
-- gives the spell it casts in their place; the rest are this server's.
--
-- Gap: the kits leave out each spell that needs a child cast, Selene's Shadow Whip (63614,
-- whose pull is its child cast 63598) among them; its single-target proxy 42770, whose one
-- row the load refuses as a cast that does nothing; and Stormtalon's second auto-attack
-- (39580), whose effects are the first's: the load refuses an auto-attack with a cast time.
insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  -- Blade-Wind the Invoker: Arcane Bolt; Lightning Strike, Shockwave.
  (17160, 38818, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (17160, 39935, 'special', 0, 6000, 8000, 0, 100, 'server_choice'),
  (17160, 63233, 'special', 1, 15000, 30000, 0, 100, 'server_choice'),
  -- Stormtalon: Swipe; Lightning Strike, Thunder Call, Static Wave, Lightning Rod, Lightning Storm.
  (17163, 39579, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (17163, 39596, 'special', 0, 7000, 10000, 0, 100, 'server_choice'),
  (17163, 39641, 'special', 1, 14000, 35000, 0, 100, 'server_choice'),
  (17163, 77340, 'special', 2, 14000, 35000, 0, 100, 'server_choice'),
  (17163, 77339, 'special', 3, 14000, 35000, 0, 100, 'server_choice'),
  (17163, 39796, 'special', 4, 19000, 35000, 0, 50, 'server_choice'),
  (17163, 39826, 'special', 5, 58000, 60000, 0, 100, 'server_choice'),
  -- Aethros: Swing, Swipe; Roaring Winds, Torrent, Thunderbolt, Zephyr, Tempest.
  (17166, 70404, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (17166, 70405, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (17166, 35474, 'auto', 2, 0, 0, 0, 100, 'server_choice'),
  (17166, 35475, 'auto', 3, 0, 0, 0, 100, 'server_choice'),
  (17166, 34969, 'special', 0, 5000, 30000, 0, 100, 'server_choice'),
  (17166, 36042, 'special', 1, 9000, 16000, 0, 100, 'server_choice'),
  (17166, 39730, 'special', 2, 10000, 32000, 0, 100, 'server_choice'),
  (17166, 39684, 'special', 3, 20000, 40000, 0, 100, 'server_choice'),
  (17166, 39682, 'special', 4, 0, 60000, 0, 75, 'server_choice'),
  -- Deadringer Shallaos: Impetuous Rend; Retreat, Sonic Barrier, Reverberation, Percussion, Dissonant Chord.
  (28600, 42008, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (28600, 42116, 'special', 0, 0, 30000, 0, 75, 'server_choice'),
  (28600, 42345, 'special', 1, 2000, 30000, 0, 75, 'server_choice'),
  (28600, 42043, 'special', 2, 7000, 7000, 0, 75, 'server_choice'),
  (28600, 42039, 'special', 3, 12000, 20000, 0, 100, 'server_choice'),
  (28600, 42095, 'special', 4, 30000, 40000, 0, 100, 'server_choice'),
  -- Ondu Lifeweaver: Swipe; Plague Smash, Plague Splatter.
  (28721, 34235, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (28721, 34236, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (28721, 42420, 'special', 0, 9000, 24000, 0, 100, 'server_choice'),
  (28721, 43316, 'special', 1, 15000, 30000, 0, 100, 'server_choice'),
  -- Moldwood Overlord Skash: Smash, Crush; Death Gaze, Corrupting Revolver.
  (28727, 42063, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (28727, 42064, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (28727, 42056, 'special', 0, 10000, 20000, 0, 100, 'server_choice'),
  (28727, 63469, 'special', 1, 14000, 40000, 0, 100, 'server_choice'),
  -- Rayna Darkspeaker: Fireball; Raging Lava, Smoldering.
  (28733, 42051, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (28733, 42059, 'special', 0, 12000, 26000, 0, 100, 'server_choice'),
  (28733, 75935, 'special', 1, 16000, 30000, 0, 100, 'server_choice'),
  -- Spiritmother Selene: Malevolent Slash, Vicious Rend; Intro Knockdown, Hack and Slash, Creeping Shadows, Whirlwind, Lights Out!, Moment of Opportunity.
  (28735, 42378, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (28735, 42379, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (28735, 64823, 'special', 0, 0, 600000, 0, 100, 'server_choice'),
  (28735, 42472, 'special', 1, 14000, 28000, 0, 100, 'server_choice'),
  (28735, 42434, 'special', 2, 20000, 30000, 0, 100, 'server_choice'),
  (28735, 42478, 'special', 3, 30000, 60000, 0, 100, 'server_choice'),
  (28735, 42675, 'special', 4, 40000, 60000, 0, 100, 'server_choice'),
  (28735, 42494, 'special', 5, 45000, 45000, 0, 100, 'server_choice');
