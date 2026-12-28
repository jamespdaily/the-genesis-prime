-- The account's character with this id, as the world's entry needs it: the
-- same columns as the list, with the saved place, the place it left for a plot
-- (all eight columns NULL for a character that has left for none), the instance of the dungeon copy the saved place lies in (`copy_instance`, NULL for none, migration 0118) and the saved health and
-- experience (NULL when none was saved) and the bind point (0 when none was set, migration
-- 0061), the rested pool, the experience on each of the four paths (migration 0076), the unlocked paths (migration 0077), the time of the last path change in Unix milliseconds
-- (`path_changed_at`, NULL for a character that never changed its path, migration 0078), the title it shows (`shown_title_id`, 0 for none, migration 0085), the key set it uses (`input_key_set`, 3 or 4, migration 0095), the index of the costume it wears (`costume_index`, -1 for none, migration 0163) and the time of the last save in Unix milliseconds
-- (`saved_at_unix_ms`, the whole milliseconds of `last_saved_at`, which the create
-- and a save write from the time they are given: the entry works out the time away
-- from its own recorded clock and this time, so the database's clock enters it only
-- for a character that existed before migration 0071; the load does not move
-- `last_saved_at`), and the character taken by
-- this login: `session_epoch` is raised by one in the same statement, with
-- `save_sequence` back to 0 for the new login, and the new epoch returned, so
-- the login that read the character is the one that holds that epoch, and a
-- save made under an earlier epoch (an older login's) finds no row to change
-- (save_place.sql). The account's id is in the
-- statement, so another account's character, which a modified client could
-- name, is never taken. No row means the account has no such character.
update character
set session_epoch = session_epoch + 1, save_sequence = 0
where character_id = $1 and account_id = $2
returning
  character_id,
  session_epoch,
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
  active_action_set,
  coalesce(costume_index::int, -1) as costume_index,
  return_world_id,
  return_world_zone_id,
  return_position_x,
  return_position_y,
  return_position_z,
  return_rotation_yaw,
  return_rotation_pitch,
  return_rotation_roll,
  copy_instance,
  floor(extract(epoch from last_saved_at) * 1000)::bigint as saved_at_unix_ms;
