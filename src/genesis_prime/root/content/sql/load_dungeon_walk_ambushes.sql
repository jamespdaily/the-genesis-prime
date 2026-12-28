-- Every ambush of the walks, in the order of its part's nodes.
select event_id, creature_id, position, node_event_id, ambusher_ids, at_most_ms
from content.dungeon_walk_ambush
order by event_id, creature_id, position, node_event_id;
