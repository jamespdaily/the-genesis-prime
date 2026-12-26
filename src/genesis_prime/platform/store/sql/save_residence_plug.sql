-- Stores the plug $7 for plot $5 of the residence $4, only while the residence is the character
-- $1's of the account $2, the login of the epoch $3 is its current one and the plot holds the
-- plug $6, the one that login knows (0 is no row). Answers the residence id when it wrote.
with owned as (
  select r.residence_id
  from residence r
  join character c on c.character_id = r.character_id
  where c.character_id = $1
    and c.account_id = $2
    and c.session_epoch = $3
    and r.residence_id = $4
)
insert into residence_plug (residence_id, plot_index, housing_plug_item_id)
select owned.residence_id, $5::int, $7::int
from owned
where $6::int = 0
  or exists (
    select 1
    from residence_plug p
    where p.residence_id = owned.residence_id
      and p.plot_index = $5
      and p.housing_plug_item_id = $6
  )
on conflict (residence_id, plot_index) do update
  set housing_plug_item_id = excluded.housing_plug_item_id
  where residence_plug.housing_plug_item_id = $6
returning residence_id;
