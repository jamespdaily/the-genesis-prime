-- Writes one row that the run `import_id` stands, with no source row; the page's address and
-- capture stamp are the retail page's, `facing_guess` says whether the facing is the import's
-- own and `location_guess_of` is how many locations the page lists when the row stands at the
-- first of several (`$22` is 0 for a page of one, which the row stores as none). The table's
-- checks refuse a source other than `retail_record` for a row of a run.
insert into spawn (
  source, import_id, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id,
  base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess,
  location_guess_of
)
values (
  $1, $2, $3, $4, $5, $6, $7, $8, $9,
  $10, $11, $12, $13, $14, $15,
  $16, $17, $18, $19, $20, $21,
  nullif($22, 0)
);
