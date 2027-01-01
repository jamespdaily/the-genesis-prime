-- The Soldier events of the kind Defend: whom an event's attackers go for first, and the
-- units its participants defend. Their rows are a place's (priv/places), as the other two
-- tables' are.

alter table content.soldier_event
  add column attacks text not null default 'players',
  add constraint soldier_event_attacks_is_known
    check (attacks in ('players', 'one_defended', 'each_defended'));
comment on table content.soldier_event is 'One Soldier event the server runs: a holdout or a defence.';
comment on table content.soldier_event_attacker is 'One creature a wave of a Soldier event brings.';
comment on column content.soldier_event.attacks is
  'Whom the event''s attackers go for first: the players, the first defended unit, or one each.';

create table content.soldier_event_defended (
  event_id integer not null,
  position integer not null,
  creature_id integer not null,
  level integer not null,
  world_id integer not null,
  world_zone_id integer not null,
  x double precision not null,
  y double precision not null,
  z double precision not null,
  health_share double precision not null default 1,
  source text not null,
  place text not null default coalesce(current_setting('content.place', true), ''),
  constraint soldier_event_defended_pkey primary key (event_id, position),
  constraint soldier_event_defended_event_is_stored
    foreign key (event_id) references content.soldier_event (event_id) on delete cascade,
  constraint soldier_event_defended_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint soldier_event_defended_position_is_positive check (position > 0),
  constraint soldier_event_defended_level_is_positive check (level > 0),
  constraint soldier_event_defended_world_is_positive check (world_id > 0),
  constraint soldier_event_defended_health_is_a_share
    check (health_share > 0 and health_share <= 1)
);
comment on table content.soldier_event_defended is 'One unit the players of a Soldier event defend.';
comment on column content.soldier_event_defended.event_id is 'The PathSoldierEvent id.';
comment on column content.soldier_event_defended.position is 'Its order among the event''s defended units: the first is the first target.';
comment on column content.soldier_event_defended.creature_id is 'The Creature2 id.';
comment on column content.soldier_event_defended.level is 'The level it is made at.';
comment on column content.soldier_event_defended.world_id is 'The World id.';
comment on column content.soldier_event_defended.world_zone_id is 'The WorldZone id.';
comment on column content.soldier_event_defended.x is 'Its place, west to east.';
comment on column content.soldier_event_defended.y is 'Its place, up.';
comment on column content.soldier_event_defended.z is 'Its place, north to south.';
comment on column content.soldier_event_defended.health_share is 'The share of its health it starts with.';
comment on column content.soldier_event_defended.source is 'Where the row comes from (content.content_source).';
comment on column content.soldier_event_defended.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration.';
