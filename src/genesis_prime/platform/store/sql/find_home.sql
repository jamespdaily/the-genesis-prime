-- Whose home is named: by the owner's folded name ($1, '' for none), by the owner's character
-- id ($2, 0 for none) or by the residence id ($3, 0 for none). One row for the character, with
-- its residence and the house plot's plug (0 for no residence and for no plug), who may enter the
-- home (0 for no residence), whether the character holds an ignore entry (friendship_type 1) for
-- the character $4 who reads and the level $4 has as a neighbour of the home (-1 for no
-- neighbour). No row means nobody is named. The name is compared by the expression of the unique index (migration 0005), and each
-- other key has its own index. It changes nothing and takes no lock.
select
  character.character_id,
  character.name,
  coalesce(residence.residence_id, 0) as residence_id,
  coalesce(residence.housing_property_info_id, 0) as housing_property_info_id,
  coalesce(residence_plug.housing_plug_item_id, 0)::int as house_plug_item_id,
  coalesce(residence.privacy, 0)::int as privacy,
  coalesce(
    (
      select residence_neighbour.permission
      from residence_neighbour
      where residence_neighbour.residence_id = residence.residence_id
        and residence_neighbour.character_id = $4
    ),
    -1
  )::int as link,
  exists (
    select 1
    from character_friendship
    where character_friendship.character_id = character.character_id
      and character_friendship.other_character_id = $4
      and character_friendship.friendship_type = 1
  ) as ignored
from character
left join residence on residence.character_id = character.character_id
left join residence_plug
  on residence_plug.residence_id = residence.residence_id
  and residence_plug.plot_index = 0
where lower(character.name collate "und-x-icu") = $1
  or character.character_id = $2
  or character.character_id =
    (select owned.character_id from residence as owned where owned.residence_id = $3);
