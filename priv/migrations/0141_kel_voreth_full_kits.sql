-- The full kits of the bosses of the Ruins of Kel Voreth (content.boss_ability): the casts that
-- start follow-up casts (Thrash, Bellow, Suppression Wave, Volcanic Strike, Blinding Flash),
-- Forgemaster's Call and Headbutt. They replace the rows of migration 0115 for these four
-- bosses. A spell is the boss's by the encounter tag of its `Spell4.description`, as there.
--
-- The client names no time a cast is made at, so every time, health window and order is a
-- server choice:
-- - another server's (bezgelor) times: Buck, Thrash, Bellow, Tether, Suppression Wave, Homing
--   Barrage, Forgemaster's Call, Volcanic Strike, Blinding Flash, Deadly Defilement and
--   Headbutt.
-- - guesses: Arcane Bolt's times, the order of two specials of one boss.
-- `first_ms` counts from the start of the fight, also for a special with a health window.
--
-- Gap: the kits leave out each spell that needs periodic damage (Drokk's 39293, 63131 and
-- 63143, Trogun's Exanite Shards 51860), a summon (Grond's Scratch Itch 58769), an unbuilt
-- target gate (Trogun's 52521), a buff no cast puts on anyone (Trogun's Flame Sphere Explosion
-- 58767), an area of
-- telegraphs on two units, which the server does not read (Grond's Mutilate 37223), and
-- Gurka's second Arcane Bolt (63505).
delete from content.boss_ability where creature_id in (32531, 32534, 32536, 33049);

insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  -- Grond the Corpsemaker: Bite, Chomp; Thrash, Bellow, Buck, Headbutt.
  (32534, 37281, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32534, 37282, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (32534, 37315, 'special', 0, 12000, 30000, 0, 100, 'server_choice'),
  (32534, 37585, 'special', 1, 64000, 30000, 0, 100, 'server_choice'),
  (32534, 40118, 'special', 2, 9000, 22000, 0, 100, 'server_choice'),
  (32534, 40117, 'special', 3, 21000, 34000, 0, 100, 'server_choice'),
  -- Slavemaster Drokk: Tether, Suppression Wave, Homing Barrage.
  (32536, 39183, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32536, 39184, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (32536, 39201, 'special', 0, 12000, 70000, 50, 80, 'server_choice'),
  (32536, 59041, 'special', 1, 13000, 25000, 0, 80, 'server_choice'),
  (32536, 39342, 'special', 2, 5000, 5000, 0, 100, 'server_choice'),
  -- Forgemaster Trogun: Forgemaster's Call, Volcanic Strike.
  (32531, 38793, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32531, 38794, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (32531, 52512, 'special', 0, 22000, 33000, 0, 100, 'server_choice'),
  (32531, 51970, 'special', 1, 12000, 17000, 0, 100, 'server_choice'),
  -- Darkwitch Gurka: Blinding Flash, Deadly Defilement, Arcane Bolt; her punch is the default
  -- attack.
  (33049, 44315, 'special', 0, 60000, 60000, 0, 100, 'server_choice'),
  (33049, 44304, 'special', 1, 14000, 17500, 0, 100, 'server_choice'),
  (33049, 51965, 'special', 2, 3000, 6000, 0, 100, 'server_choice');
