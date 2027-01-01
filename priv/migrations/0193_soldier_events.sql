-- The Soldier events the server runs, the holdouts. The client's rows give an event's times
-- (PathSoldierEvent) and waves (PathSoldierEventWave); these tables give what no client row
-- does: the creature whose press starts it, the pause after a dead wave and who attacks in
-- each wave. Their rows are a place's (priv/places), so `place` names the file.

create table content.soldier_event (
  event_id integer not null,
  starter_creature_id integer not null,
  pause_ms integer not null,
  source text not null,
  place text not null default coalesce(current_setting('content.place', true), ''),
  constraint soldier_event_pkey primary key (event_id),
  constraint soldier_event_one_event_a_starter unique (starter_creature_id),
  constraint soldier_event_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint soldier_event_event_id_is_positive check (event_id > 0),
  constraint soldier_event_starter_is_positive check (starter_creature_id > 0),
  constraint soldier_event_pause_is_not_negative check (pause_ms >= 0)
);
comment on table content.soldier_event is 'One Soldier holdout event the server runs.';
comment on column content.soldier_event.event_id is 'The PathSoldierEvent id.';
comment on column content.soldier_event.starter_creature_id is 'The Creature2 id whose press starts the event.';
comment on column content.soldier_event.pause_ms is 'From a dead wave to the next one.';
comment on column content.soldier_event.source is 'Where the row comes from (content.content_source).';
comment on column content.soldier_event.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration.';

create table content.soldier_event_attacker (
  event_id integer not null,
  wave_index integer not null,
  creature_id integer not null,
  level integer not null,
  world_id integer not null,
  world_zone_id integer not null,
  x double precision not null,
  y double precision not null,
  z double precision not null,
  boss boolean not null,
  source text not null,
  place text not null default coalesce(current_setting('content.place', true), ''),
  constraint soldier_event_attacker_pkey primary key (event_id, wave_index, x, z),
  constraint soldier_event_attacker_event_is_stored
    foreign key (event_id) references content.soldier_event (event_id) on delete cascade,
  constraint soldier_event_attacker_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint soldier_event_attacker_wave_index_is_not_negative check (wave_index >= 0),
  constraint soldier_event_attacker_level_is_positive check (level > 0),
  constraint soldier_event_attacker_world_is_positive check (world_id > 0)
);
comment on table content.soldier_event_attacker is 'One creature a wave of a Soldier holdout brings.';
comment on column content.soldier_event_attacker.event_id is 'The PathSoldierEvent id.';
comment on column content.soldier_event_attacker.wave_index is 'The waveIndex of the event''s PathSoldierEventWave rows.';
comment on column content.soldier_event_attacker.creature_id is 'The Creature2 id.';
comment on column content.soldier_event_attacker.level is 'The level it is made at.';
comment on column content.soldier_event_attacker.world_id is 'The World id.';
comment on column content.soldier_event_attacker.world_zone_id is 'The WorldZone id.';
comment on column content.soldier_event_attacker.x is 'Its place, west to east.';
comment on column content.soldier_event_attacker.y is 'Its place, up.';
comment on column content.soldier_event_attacker.z is 'Its place, north to south.';
comment on column content.soldier_event_attacker.boss is 'Whether the wave is announced as the boss''s.';
comment on column content.soldier_event_attacker.source is 'Where the row comes from (content.content_source).';
comment on column content.soldier_event_attacker.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration.';
