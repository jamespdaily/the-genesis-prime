-- A spawn's route: the client spline it walks and how. A spawn has at most one route, and the
-- route goes with its spawn.
create table spawn_route (
  spawn_id integer primary key references spawn (id) on delete cascade,
  spline_id integer not null,
  mode smallint not null,
  speed real not null,
  offset_x real not null,
  offset_y real not null,
  offset_z real not null,
  constraint spawn_route_spline_is_positive check (spline_id > 0),
  constraint spawn_route_mode_is_4_bits check (mode between 0 and 15),
  constraint spawn_route_speed_is_walkable
    check (speed = -1 or (speed > 0.00001 and speed <= 3.4028235e38)),
  constraint spawn_route_offset_is_a_half_float
    check (offset_x between -65504 and 65504 and offset_y between -65504 and 65504
           and offset_z between -65504 and 65504)
);
comment on table spawn_route is 'The route a spawn walks: a spline of the client and the way it is walked. A spawn has at most one.';
comment on column spawn_route.spline_id is 'The client''s spline, by its id.';
comment on column spawn_route.mode is 'How the route is walked: once, back and forth or round, in 4 bits as the client''s movement command carries it.';
comment on column spawn_route.speed is 'Units a second; -1 means the spline''s own timing.';
comment on column spawn_route.offset_x is 'Sideways shift from the route, in world units.';
comment on column spawn_route.offset_y is 'Upward shift from the route, in world units.';
comment on column spawn_route.offset_z is 'Backward shift from the route, in world units.';
