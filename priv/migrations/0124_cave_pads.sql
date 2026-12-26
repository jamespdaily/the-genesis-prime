-- The pads that carry a player into and out of the hidden caves of the open-world events: at
-- each cave one pad on the ground above and one pad in the cave, both Creature2 37865, a
-- simple collidable the client offers no use of, so a player only steps on it.
--
-- - The pad in the cave stands at the cave's exit marker (WorldLocation2), and a player who
--   steps on the pad above arrives at its arrival marker, 2 to 5 above the exit marker. The
--   markers are the client's, so these spawns have the source `client`.
-- - The pad above is this server's own guess, its reason 'ground above the cave': no source
--   names a surface entrance. It is the nearest flat ground to the point above the cave, with
--   the height the client's ground has there and the zone the client's area files give the
--   square. A player who steps on the pad in the cave arrives there. These spawns have the
--   source `server_choice`.
-- - Brought creatures that stood within 12 units of an arrival place are moved (below).

create table content.cave_entrance (
  public_event_id integer not null,
  surface_spawn_id integer not null,
  cave_spawn_id integer not null,
  arrival_world_location2_id integer not null,
  source text not null,
  constraint cave_entrance_pkey primary key (public_event_id),
  constraint cave_entrance_surface_spawn_is_unique unique (surface_spawn_id),
  constraint cave_entrance_cave_spawn_is_unique unique (cave_spawn_id),
  constraint cave_entrance_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint cave_entrance_surface_spawn_is_a_spawn
    foreign key (surface_spawn_id) references content.spawn (id)
    on delete cascade,
  constraint cave_entrance_cave_spawn_is_a_spawn
    foreign key (cave_spawn_id) references content.spawn (id)
    on delete cascade,
  constraint cave_entrance_public_event_id_is_positive check (public_event_id > 0),
  constraint cave_entrance_arrival_is_positive
    check (arrival_world_location2_id > 0)
);
comment on table content.cave_entrance is 'The two pads of one hidden cave.';
comment on column content.cave_entrance.public_event_id is 'The PublicEvent id of the cave''s event.';
comment on column content.cave_entrance.surface_spawn_id is 'The pad above the cave. Its place is a guess, ground above the cave.';
comment on column content.cave_entrance.cave_spawn_id is 'The pad in the cave, at the cave''s exit marker.';
comment on column content.cave_entrance.arrival_world_location2_id is 'The WorldLocation2 row a player arrives at from the pad above.';

create temporary table cave_pad_place (
  public_event_id integer not null,
  world_id integer not null,
  surface_zone_id integer not null,
  surface_x real not null,
  surface_y real not null,
  surface_z real not null,
  cave_zone_id integer not null,
  cave_x real not null,
  cave_y real not null,
  cave_z real not null,
  arrival_world_location2_id integer not null
) on commit drop;

insert into cave_pad_place values
  (262, 51, 694, 3290.48, -1018.72, -3900.7, 1980, 3316.885, -1482.5262, -3868.0349, 44765),
  (263, 51, 322, 4067.74, -1054.07, -3876.49, 1981, 4067.7429, -1482.5352, -3868.4907, 44766),
  (264, 51, 786, 4588.05, -1098.97, -4142.06, 1982, 4588.0532, -1416.3384, -4124.0552, 44767),
  (265, 51, 1054, 4880.68, -870.674, -2175.07, 1983, 4882.6802, -980.2112, -2171.6108, 44768),
  (266, 51, 1012, 5087.62, -881.128, -3136.23, 1984, 5093.2622, -1062.6855, -3134.1814, 44769),
  (267, 51, 937, 5592.78, -1012.817, -2380.6, 1985, 5586.7773, -1169.849, -2380.6011, 44770),
  (268, 51, 973, 6156.0, -890.267, -2365.71, 1986, 6151.4038, -1043.5095, -2369.5657, 44771),
  (532, 51, 1316, 3427.61, -1017.736, 1121.06, 4103, 3424.657, -1186.5, 1142.8635, 44772),
  (534, 1061, 4192, 862.84, -889.96, -4547.71, 4163, 837.4127, -1323.2041, -4575.9448, 44820),
  (535, 1061, 4746, 2073.32, -898.788, -5788.15, 4164, 2086.7827, -1151.7555, -5784.2222, 44821),
  (537, 22, 42, -1193.24, -873.84, -2276.41, 4048, -1201.0493, -1142.9655, -2260.1877, 44780),
  (538, 22, 1547, -1174.74, -928.132, -1320.04, 4057, -1172.7449, -1317.9639, -1316.5734, 44779),
  (539, 22, 1402, 1093.58, -656.556, -2466.96, 4111, 1090.6373, -906.3871, -2478.5903, 44812),
  (540, 22, 2071, 3116.53, -802.59, -4210.32, 4108, 3116.5344, -1061.29, -4210.3232, 44813),
  (542, 1061, 1943, 2803.87, -851.34, 3410.1, 4085, 2803.8662, -1043.5125, 3410.0967, 44818),
  (546, 22, 1959, -1506.62, -736.284, -3710.39, 4137, -1498.6168, -978.8651, -3710.386, 44802),
  (547, 51, 1245, 3825.78, -959.61, -676.35, 4081, 3831.4211, -1112.5492, -678.3991, 44775),
  (548, 22, 1752, -4733.31, -955.34, -164.83, 4119, -4733.312, -1227.0972, -164.832, 44776),
  (549, 22, 1706, -4869.14, -945.97, -779.57, 4128, -4858.5815, -1230.62, -785.2851, 44777),
  (551, 1421, 2032, 4836.85, -977.84, -1496.54, 4100, 4836.8457, -1266.8479, -1496.5402, 44814),
  (553, 22, 850, -657.85, -807.71, -280.29, 4116, -654.0242, -1189.4407, -271.0516, 44782),
  (569, 51, 306, 2006.93, -926.34, -2722.51, 4062, 2004.968, -1103.6185, -2725.9253, 44763);

-- Display 27559 is the one entry of the pad's display group (Creature2DisplayGroupEntry
-- 28846) and 219 is Creature2.factionId. The rows hold no stats, so the load gives each
-- the creature's own level and health.
with pad as (
  select public_event_id, world_id, surface_zone_id as zone_id,
    surface_x as x, surface_y as y, surface_z as z, 0 as inner_pad
  from cave_pad_place
  union all
  select public_event_id, world_id, cave_zone_id, cave_x, cave_y, cave_z, 1
  from cave_pad_place
),
spawned as (
  insert into content.spawn (
    source, entity_type, creature_id, world_id, area_id, x, y, z,
    rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
    faction_id, base_faction_id, active_prop_id, world_socket_id
  )
  select case inner_pad when 1 then 'client' else 'server_choice' end,
    32, 37865, world_id, zone_id, x, y, z, 0, 0, 0, 27559, 0, 219, 219, 0, 0
  from pad
  order by public_event_id, inner_pad
  returning id, world_id, x, y, z
)
insert into content.cave_entrance (
  public_event_id, surface_spawn_id, cave_spawn_id, arrival_world_location2_id, source
)
select place.public_event_id, above.id, below.id,
  place.arrival_world_location2_id, 'server_choice'
from cave_pad_place as place
join spawned as above
  on above.world_id = place.world_id and above.x = place.surface_x
  and above.y = place.surface_y and above.z = place.surface_z
join spawned as below
  on below.world_id = place.world_id and below.x = place.cave_x
  and below.y = place.cave_y and below.z = place.cave_z;

-- Each moved creature goes to a retail sighting of its name (the retail record's npc page)
-- more than 12 units from the arrival place, the nearest first and 4 units clear of the
-- event's other creatures. A sighting counts within 110 units of the arrival place, and
-- where a player of the event can meet the creature: within 40 units on the ground, and
-- 15 in height, of a client WorldLocation2 row of the event's zone. The height is the floor
-- of the client's model of the cave there (the .i3 rooms of the layout that the area file
-- places); the props that dress a cave are not in it.
update content.public_event_unit as unit
set x = moved.x, y = moved.y, z = moved.z, source = 'retail_record'
from (values
  (534, 5, 837.0, -1323.2, -4563.0),
  (539, 6, 1102.0, -906.28, -2472.0),
  (539, 7, 1101.0, -906.31, -2466.0),
  (542, 6, 2813.0, -1041.84, 3425.0),
  (546, 1, -1497.0, -978.87, -3675.0),
  (551, 1, 4820.0, -1278.5, -1460.0)
) as moved (public_event_id, unit_number, x, y, z)
where unit.public_event_id = moved.public_event_id
  and unit.unit_number = moved.unit_number;

-- These have no sighting that counts, so each moves straight away from the arrival place
-- to 13 units from it, a guess, onto the floor of the same model. Straight away from it lies
-- a wall for unit 1 of event 267 and rock for unit 1 of event 535, so these two stand on
-- open floor 13 and 14 units from it.
update content.public_event_unit as unit
set x = moved.x, y = moved.y, z = moved.z
from (values
  (267, 1, 5575.52, -1168.93, -2387.13),
  (267, 2, 5574.3111, -1168.55, -2376.9431),
  (534, 6, 849.584, -1323.37, -4580.4693),
  (535, 1, 2086.75, -1158.39, -5770.21),
  (538, 1, -1167.1598, -1317.97, -1304.849),
  (546, 2, -1492.1217, -978.87, -3699.1707),
  (546, 3, -1505.071, -978.88, -3699.1094),
  (546, 4, -1511.6495, -979.03, -3710.3544),
  (546, 5, -1505.1212, -979.03, -3721.6876),
  (546, 6, -1492.0712, -979.03, -3721.6255),
  (546, 10, -1485.7471, -979.03, -3712.0014),
  (553, 1, -664.7692, -1189.41, -263.7649)
) as moved (public_event_id, unit_number, x, y, z)
where unit.public_event_id = moved.public_event_id
  and unit.unit_number = moved.unit_number;
