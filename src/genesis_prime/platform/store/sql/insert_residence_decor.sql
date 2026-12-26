-- Adds decor to the crate of a residence, one row for each info id and colour in the order given,
-- only while the residence is the character's and the login of the epoch is its current one.
-- Answers the rows added; none when the fence does not hold.
insert into residence_decor (residence_id, housing_decor_info_id, color_shift_id)
select r.residence_id, added.info_id, added.colour
from residence r
join character c on c.character_id = r.character_id
cross join unnest($5::int[], $6::int[]) with ordinality as added(info_id, colour, place)
where c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
order by added.place
returning decor_id, housing_decor_info_id, color_shift_id;
