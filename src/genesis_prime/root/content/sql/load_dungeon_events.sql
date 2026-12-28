-- Every dungeon event, in event order.
select
  event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver,
  medal_gold
from content.dungeon_event
order by event_id;
