-- How each open-world public event starts and rests, in event order.
select
  public_event_id, start_kind, world_zone_id, x, z, radius, first_after_ms,
  every_ms, rest_ms, reward_type
from content.public_event_run
order by public_event_id;
