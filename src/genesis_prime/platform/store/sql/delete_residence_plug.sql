-- Takes the stored plug of plot $5 of the residence $4 away, only while the residence is the
-- character $1's of the account $2, the login of the epoch $3 is its current one and the plot
-- holds the plug $6, the one that login knows. Answers the residence id when it wrote.
delete from residence_plug p
using residence r, character c
where p.residence_id = r.residence_id
  and r.character_id = c.character_id
  and c.character_id = $1
  and c.account_id = $2
  and c.session_epoch = $3
  and r.residence_id = $4
  and p.plot_index = $5
  and p.housing_plug_item_id = $6
returning p.residence_id;
