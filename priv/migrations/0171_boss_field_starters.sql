-- Three bosses cast the spell that starts their ground field (content.boss_ability,
-- genesis_prime/shared/creature/boss_ability). Ondu casts his Plague Splatter 42424, the burst
-- that leaves the field 43316, in place of the field's own row, and Stormtalon his storm 39825,
-- which starts 39826, in place of its row, each at the times of the row it replaces. Bosun
-- Octog takes his Ink Bomb 36613, which starts 36614, as his fourth special.
--
-- The client names no time a cast is made at. The 12000 ms between two bombs is the pace at
-- which Spell4 52790 throws the bomb, though nothing shows that Octog casts that spell, and the
-- 14000 ms before the first is another server's (bezgelor): guesses, as is the health window.
update content.boss_ability set spell4_id = 42424
where creature_id = 28721 and spell4_id = 43316;

update content.boss_ability set spell4_id = 39825
where creature_id = 17163 and spell4_id = 39826;

insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  (24486, 36613, 'special', 3, 14000, 12000, 0, 100, 'server_choice');
