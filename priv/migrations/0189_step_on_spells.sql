-- Content table `step_on_spell`: a creature that throws a player who steps on it, the spell it
-- throws with and the sphere the player steps into, loaded once at start
-- (genesis_prime/root/content/cave_entrance). The load checks the creature and the spell
-- against the client's tables and reads the spell's rows (genesis_prime/unit/movement/pad).
-- The sphere's centre is `height` metres above the unit and `radius` metres across it to the
-- edge.
--
-- The four rows are Jumpshrooms, and all of each row is bezgelor's (derived there): that the
-- creature takes the spell, since the client's names for the two share one tag and the unit has
-- no activate spell, and the sphere, read from two recordings of the live game of the same
-- mushroom under another creature (28047), 0.9 of it for 37681, whose modelScale is 0.9.
create table content.step_on_spell (
  creature_id integer not null,
  spell4_id integer not null,
  height double precision not null,
  radius double precision not null,
  source text not null,
  constraint step_on_spell_pkey primary key (creature_id),
  constraint step_on_spell_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint step_on_spell_creature_is_positive check (creature_id > 0),
  constraint step_on_spell_spell_is_positive check (spell4_id > 0),
  constraint step_on_spell_height_is_finite check (height >= 0 and height < 'infinity'),
  constraint step_on_spell_radius_is_positive check (radius > 0 and radius < 'infinity')
);
comment on table content.step_on_spell is 'A creature that throws a player who steps on it.';
comment on column content.step_on_spell.creature_id is 'The Creature2 row of the unit a player steps on.';
comment on column content.step_on_spell.spell4_id is 'The Spell4 row the unit throws the player with.';
comment on column content.step_on_spell.height is 'The height of the sphere''s centre above the unit, in metres.';
comment on column content.step_on_spell.radius is 'The sphere''s radius, in metres.';

insert into content.step_on_spell (creature_id, spell4_id, height, radius, source)
values
  (37681, 40649, 2.6, 2.1, 'bezgelor'),
  (37703, 40649, 2.9, 2.3, 'bezgelor'),
  (51462, 52236, 2.9, 2.3, 'bezgelor'),
  (70184, 79488, 2.9, 2.3, 'bezgelor');
