-- The characters of the accounts with these login names, in the order of their
-- ids, with every column the fixture of a recorded session keeps
-- (genesis_prime/platform/recording/fixture): the id, the account it belongs to, the
-- session epoch that fences a stale save and the number of the last save of that
-- login, what the character list shows, where it stands and which way it faces,
-- its look and bones, its rename mark, the health and the experience it was
-- saved with (NULL when none was), its bind point (0 when it never bound), its
-- rested experience pool, the mask of the paths it has unlocked, the time of its
-- last path change (NULL when it never changed its path, in Unix milliseconds as
-- the column holds it), the title it shows (0 for none), the action set it plays and the
-- time of its last save, with the place it left for a plot (all eight columns
-- NULL when it has left for none), the dungeon copy its place lies in (NULL for none),
-- the costume it wears (NULL for none)
-- (`last_saved_at_unix_ms`,
-- in whole Unix milliseconds, the precision load_character.sql answers it at: a
-- replay applies the fixture later than the recording, and the entry counts the
-- time away from the recorded clock and this saved time, so the fixture keeps the
-- time and not the moment of the apply).
-- `created_at` is left out: it is the time a row was made, which no flow reads.
select
  character_id,
  account_id,
  session_epoch,
  save_sequence,
  name,
  gender::int as gender,
  race_id::int as race_id,
  class_id::int as class_id,
  faction_id,
  level,
  path::int as path,
  world_id,
  world_zone_id,
  position_x,
  position_y,
  position_z,
  rotation_yaw,
  rotation_pitch,
  rotation_roll,
  look_labels,
  look_values,
  bones,
  needs_rename,
  health,
  experience,
  bind_point_id,
  rest_experience,
  soldier_experience,
  settler_experience,
  scientist_experience,
  explorer_experience,
  unlocked_paths,
  path_changed_at,
  shown_title_id,
  input_key_set,
  active_action_set::int as active_action_set,
  return_world_id,
  return_world_zone_id,
  return_position_x,
  return_position_y,
  return_position_z,
  return_rotation_yaw,
  return_rotation_pitch,
  return_rotation_roll,
  copy_instance,
  friend_requests_blocked,
  holomark,
  nameplate_guild_id,
  costume_index,
  floor(extract(epoch from last_saved_at) * 1000)::bigint
    as last_saved_at_unix_ms
from character
where account_id in (
  select account_id from account where login_name = any($1)
)
order by character_id;
