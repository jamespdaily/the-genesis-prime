-- Adds decor to a residence, one row for each element of the arrays in the order given, only
-- while the residence is the character's and the login of the epoch is its current one. A parent
-- of 0 is none. Answers the ids of the rows added; none when the fence does not hold.
insert into residence_decor (residence_id, housing_decor_info_id, color_shift_id, decor_type,
  mannequin_word, plot_index, scale, position_x, position_y, position_z, rotation_x, rotation_y,
  rotation_z, rotation_w, parent_decor_id)
select r.residence_id, added.info_id, added.colour, added.decor_type, added.mannequin_word,
  added.plot_index, added.scale, added.position_x, added.position_y, added.position_z,
  added.rotation_x, added.rotation_y, added.rotation_z, added.rotation_w,
  nullif(added.parent, 0)
from residence r
join character c on c.character_id = r.character_id
cross join unnest($5::int[], $6::int[], $7::int[], $8::bigint[], $9::int[], $10::real[],
  $11::real[], $12::real[], $13::real[], $14::real[], $15::real[], $16::real[], $17::real[],
  $18::bigint[]) with ordinality as added(info_id, colour, decor_type, mannequin_word,
  plot_index, scale, position_x, position_y, position_z, rotation_x, rotation_y, rotation_z,
  rotation_w, parent, place)
where c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
order by added.place
returning decor_id;
