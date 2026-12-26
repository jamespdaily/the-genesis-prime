-- What the bosses of a dungeon cast (content.boss_ability), the first kits, those of the
-- Ruins of Kel Voreth (world 1336), and Darkwitch Gurka's spawn there.
--
-- A creature with a row here strikes and casts from this table alone: its `creature_special`
-- and `creature_auto_attack` rows are loaded and checked and not used
-- (genesis_prime/shared/creature/boss_ability).
--
-- The client names no spell for a creature and no time a cast is made at. A spell is the
-- boss's by the encounter tag of its `Spell4.description` (e444 Grond, e446 Drokk, e449
-- Trogun, e453 Gurka), except Spell4 51965, whose tag is an Osun's and which Gurka's retail
-- page lists. Guesses, every one of them: `first_ms` and `every_ms` of the specials,
-- and the health window of Spell4 39201, are another server's (bezgelor); those of Spell4
-- 51965, which bezgelor does not cast, and the order of two specials of one boss are this
-- server's.
--
-- Gap: the kits leave out each spell that needs a child cast (Grond's Bellow 37585, Thrash
-- 37315 and Mutilate 37223, Drokk's Suppression Wave 59041, Trogun's Forgemaster's Call 52512
-- and Volcanic Strike 51970, Gurka's Blinding Flash 44315), periodic damage (Drokk's 39293,
-- 63131 and 63143, Trogun's Exanite Shards 51860), a summon (Grond's Scratch Itch 58769), an
-- unbuilt target gate (Trogun's 52521 and 38802) or an area the client's tables do not hold
-- (Grond's Headbutt 40117). Trogun so has no special.
create table content.boss_ability (
  creature_id integer not null,
  spell4_id integer not null,
  slot text not null,
  order_index smallint not null,
  first_ms integer not null,
  every_ms integer not null,
  health_above smallint not null,
  health_at_most smallint not null,
  source text not null,
  constraint boss_ability_pkey primary key (creature_id, spell4_id),
  constraint boss_ability_order_index_is_unique
    unique (creature_id, slot, order_index),
  constraint boss_ability_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint boss_ability_creature_id_is_in_18_bits
    check (creature_id between 1 and 262143),
  constraint boss_ability_spell4_id_is_positive check (spell4_id > 0),
  constraint boss_ability_slot_is_known check (slot in ('auto', 'special')),
  constraint boss_ability_order_index_is_not_negative check (order_index >= 0),
  constraint boss_ability_first_ms_is_not_negative check (first_ms >= 0),
  constraint boss_ability_health_window_holds_a_health
    check (health_above >= 0 and health_above < health_at_most and health_at_most <= 100),
  constraint boss_ability_auto_has_no_timing
    check (slot = 'special'
      or (first_ms = 0 and every_ms = 0 and health_above = 0 and health_at_most = 100)),
  constraint boss_ability_special_has_a_cooldown
    check (slot = 'auto' or every_ms > 0)
);
comment on table content.boss_ability is 'One spell a boss strikes with or casts; a boss with a row takes its attacks from this table alone.';
comment on column content.boss_ability.creature_id is 'The Creature2 id of the boss.';
comment on column content.boss_ability.spell4_id is 'The Spell4 it casts.';
comment on column content.boss_ability.slot is 'auto for an auto-attack struck in turn, special for a spell cast on a timetable.';
comment on column content.boss_ability.order_index is 'The place among the boss''s spells of the same slot: of two specials due at once the lower is cast.';
comment on column content.boss_ability.first_ms is 'For a special, the milliseconds from a fight''s start before it may first be cast.';
comment on column content.boss_ability.every_ms is 'For a special, the milliseconds from a cast''s start until it may be cast again.';
comment on column content.boss_ability.health_above is 'The special is cast only while the boss''s health is above this percent.';
comment on column content.boss_ability.health_at_most is 'The special is cast only while the boss''s health is at most this percent.';

insert into content.boss_ability
  (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  -- Grond the Corpsemaker: Buck.
  (32534, 37281, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32534, 37282, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (32534, 40118, 'special', 0, 9000, 22000, 0, 100, 'server_choice'),
  -- Slavemaster Drokk: Tether and Homing Barrage.
  (32536, 39183, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32536, 39184, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  (32536, 39201, 'special', 0, 12000, 70000, 50, 80, 'server_choice'),
  (32536, 39342, 'special', 1, 5000, 5000, 0, 100, 'server_choice'),
  -- Forgemaster Trogun.
  (32531, 38793, 'auto', 0, 0, 0, 0, 100, 'server_choice'),
  (32531, 38794, 'auto', 1, 0, 0, 0, 100, 'server_choice'),
  -- Darkwitch Gurka: Deadly Defilement and Arcane Bolt; her punch is the default attack.
  (33049, 44304, 'special', 0, 14000, 17500, 0, 100, 'server_choice'),
  (33049, 51965, 'special', 1, 3000, 6000, 0, 100, 'server_choice');

-- Darkwitch Gurka (Creature2 33049), the optional boss, on WorldLocation2 25403. Faction and
-- display are its Creature2 row's, with no outfit (its outfit group is 0). Guesses: she
-- stands at the x and z of the anchor of her kill marker, 38 units wide, and faces rotation
-- 0. y is the client's ground there: the anchor's own, -858.71, is 3.75 above it.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 33049, 1336, 1660, 718.45, -862.46, 719.6, 0, 0, 0, 23352, 0, 691, 691, 0, 0, null, null, false);
