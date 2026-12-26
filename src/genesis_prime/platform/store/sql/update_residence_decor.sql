-- Stores decor of a residence as given, one element of the arrays for each, only while the
-- residence is the character's and the login of the epoch is its current one. A parent of 0 is
-- none. Answers the ids stored, fewer than asked when a decor is not the residence's.
update residence_decor d
set color_shift_id = changed.colour, decor_type = changed.decor_type,
  mannequin_word = changed.mannequin_word, plot_index = changed.plot_index, scale = changed.scale,
  position_x = changed.position_x, position_y = changed.position_y,
  position_z = changed.position_z, rotation_x = changed.rotation_x,
  rotation_y = changed.rotation_y, rotation_z = changed.rotation_z,
  rotation_w = changed.rotation_w, parent_decor_id = nullif(changed.parent, 0)
from residence r, character c,
  unnest($5::bigint[], $6::int[], $7::int[], $8::bigint[], $9::int[], $10::real[], $11::real[],
  $12::real[], $13::real[], $14::real[], $15::real[], $16::real[], $17::real[], $18::bigint[])
  as changed(decor_id, colour, decor_type, mannequin_word, plot_index, scale, position_x,
  position_y, position_z, rotation_x, rotation_y, rotation_z, rotation_w, parent)
where d.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and d.decor_id = changed.decor_id
returning d.decor_id;
