-- What the bosses of Skullcano (world 1263) strike with and cast (content.boss_ability,
-- genesis_prime/shared/creature/boss_ability).
--
-- The client names no spell for a creature and no time a cast is made at. A spell is the
-- boss's by its `Spell4.description`: the encounter tag (e322 Thunderfoot, e323 Bosun
-- Octog, e324 Mordechai) and the boss's name. Thunderfoot's own two auto-attacks, 36309 and
-- 36310, have a cast time, which the load refuses for an auto-attack, so they are cast as
-- specials and the creatures' guessed attack, 5649, is its auto. Guesses, every one of
-- them: `first_ms` and `every_ms` of the specials, every health window and the order of a
-- boss's rows.
--
-- Gap: the kits leave out each spell with an effect a creature's special does not apply
-- (type 26), Thunderfoot's Pulverize (36283) and Thunder Pound (36341, 40909), Octog's
-- Harpoon (31283) and Mordechai's Pin (39481) among them; 36339, a helper's; and Tugga and
-- Gruh'ar have no kit. Octog's Harpoon Stun (63298) is no row of his: the client's one row
-- that names it, Spell4Effects 158852 of Harpoon, asks for a Veteran world (Prerequisite
-- 14893, type 143, value 1).
insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  -- Thunderfoot: the guessed attack; Auto-Attack #1 and #2, Seismic Tremor.
  (24475, 5649, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24475, 36309, 'special', 0, 4000, 12000, 0, 100, 'server_choice'),
  (24475, 36310, 'special', 1, 8000, 12000, 0, 100, 'server_choice'),
  (24475, 36437, 'special', 2, 20000, 30000, 0, 100, 'server_choice'),
  -- Bosun Octog: Auto-Attack #1 and #2; Melee Progressive.
  (24486, 36628, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24486, 36650, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (24486, 41850, 'special', 0, 10000, 20000, 0, 100, 'server_choice'),
  -- Mordechai Redmoon: Auto Attack #1 and #2; Vicious Barrage, Big Bang, Turret Grenade.
  (24489, 38458, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24489, 38459, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (24489, 38461, 'special', 0, 8000, 15000, 0, 100, 'server_choice'),
  (24489, 39491, 'special', 1, 20000, 30000, 0, 100, 'server_choice'),
  (24489, 39493, 'special', 2, 30000, 45000, 0, 100, 'server_choice');
