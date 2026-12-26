-- Destroys decor of a residence, in the crate or placed, only while the residence is the
-- character's and the login of the epoch is its current one. Answers the ids destroyed.
delete from residence_decor d
using residence r, character c
where d.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and d.decor_id = any($5::bigint[])
returning d.decor_id;
