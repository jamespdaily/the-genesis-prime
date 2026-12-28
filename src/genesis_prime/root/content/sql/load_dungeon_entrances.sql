-- Every entrance, in the order of its dungeon's entrances.
select creature_id, world_id, position, return_location_id, faction_id
from content.dungeon_entrance
order by world_id, position;
