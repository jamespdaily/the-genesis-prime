-- The kits of the bosses of Skullcano (content.boss_ability): Thunderfoot's Pulverize and
-- Thunder Pound, Bosun Octog's Harpoon and Scab Stab, Mordechai's Pin and Vicious Barrage, and
-- a first kit for Tugga and Gruh'ar. They replace the rows of migration 0130. A spell is the
-- boss's by its `Spell4.description`, as there, but for Gruh'ar's Dead Eye (41899) and Kneecap
-- (41901): theirs are the dungeon's trash descriptions ("[SK] Trash - Dead Eye (Pistols)",
-- "[SK] Trash - Kneecap"), and they are Gruh'ar's by Jabbithole's Normal pages of Gruh'ar,
-- which list 41901 (both pages) and 41899 (one). The Kneecap whose description names Gruh is
-- 80251. A spell another of these spells starts is no row: Seismic Tremor (36437), Big Bang
-- (39491) and Vicious Barrage's proxy (38461).
--
-- The client names no time a cast is made at, so every time, health window and order is a
-- server choice:
-- - another server's (bezgelor) Normal times: Pulverize, Thunder Pound, Harpoon, Scab Stab,
--   Pin, Vicious Barrage, Blast Force, Molten Rain, Fire Bolt, Debilitating Barrage, Dead Eye
--   and Kneecap (the time of its Spell4 80251), and Blast Force's and Fire Bolt's health
--   windows.
-- - guesses: every other time, and the order of a boss's specials.
-- `first_ms` counts from the start of the fight, also for a special with a health window.
--
-- Gap: the kits leave out Thunderfoot's second Thunder Pound (40909), Octog's Ink (36613,
-- 36614) and Monkey Drop Pod (41455), Mordechai's Molten Gold (38567), Tugga's Magma Totems,
-- Into the Stew, Meat Wave and Devour Flesh, and Gruh'ar's Roundhouse (63673) and Fatal Shot
-- (63677).
delete from content.boss_ability where creature_id in (24475, 24486, 24489, 24490, 24493);

insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  -- Thunderfoot: the guessed attack; Pulverize, Thunder Pound, Auto-Attack #1 and #2.
  (24475, 5649, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24475, 36283, 'special', 0, 17000, 30000, 0, 100, 'server_choice'),
  (24475, 36341, 'special', 1, 8000, 17000, 0, 100, 'server_choice'),
  (24475, 36309, 'special', 2, 4000, 12000, 0, 100, 'server_choice'),
  (24475, 36310, 'special', 3, 8000, 12000, 0, 100, 'server_choice'),
  -- Bosun Octog: Auto-Attack #1 and #2; Harpoon, Scab Stab, Melee Progressive.
  (24486, 36628, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24486, 36650, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (24486, 31283, 'special', 0, 12000, 32000, 0, 100, 'server_choice'),
  (24486, 41443, 'special', 1, 20000, 26000, 0, 100, 'server_choice'),
  (24486, 41850, 'special', 2, 10000, 20000, 0, 100, 'server_choice'),
  -- Mordechai Redmoon: Auto Attack #1 and #2; Pin, Vicious Barrage, Turret Grenade.
  (24489, 38458, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24489, 38459, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (24489, 39481, 'special', 0, 16000, 30000, 0, 100, 'server_choice'),
  (24489, 38465, 'special', 1, 22000, 38000, 0, 100, 'server_choice'),
  (24489, 39493, 'special', 2, 30000, 45000, 0, 100, 'server_choice'),
  -- Quartermaster Gruh'ar: the pistols, Auto-Attack #1 and #2; Debilitating Barrage, Dead Eye,
  -- Kneecap.
  (24490, 70211, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (24490, 70210, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (24490, 70217, 'special', 0, 14000, 26000, 0, 100, 'server_choice'),
  (24490, 41899, 'special', 1, 9000, 22000, 0, 100, 'server_choice'),
  (24490, 41901, 'special', 2, 6000, 22000, 0, 100, 'server_choice'),
  -- Tugga: Blast Force, Molten Rain, Fire Bolt; the punch is the default attack.
  (24493, 36172, 'special', 0, 7000, 24000, 0, 75, 'server_choice'),
  (24493, 41016, 'special', 1, 9000, 26000, 0, 100, 'server_choice'),
  (24493, 36097, 'special', 2, 3000, 4500, 75, 100, 'server_choice');
