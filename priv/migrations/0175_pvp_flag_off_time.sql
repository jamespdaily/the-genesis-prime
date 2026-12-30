-- How long a PvP flag turned off stays on. The client counts down the time message 0x13e
-- gives it and holds no length of its own, so 5 minutes is the server's marked guess, which
-- Jim chose on 2026-12-28. The name and its unit go into `game_number_name` first, which the
-- row's unit is checked against (migration 0014).

insert into game_number_name (name, unit) values
  ('pvp_flag_off_ms', 'ms');

insert into game_number (name, value, unit, source) values
  ('pvp_flag_off_ms', 300000, 'ms', 'server_choice');

alter table game_number
  add constraint game_number_pvp_flag_off_ms_is_a_whole_positive_ms
    check (name <> 'pvp_flag_off_ms' or (value > 0 and value = trunc(value)));
