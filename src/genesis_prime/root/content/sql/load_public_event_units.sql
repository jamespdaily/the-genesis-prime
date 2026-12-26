-- Every creature a public event brings or uses, in event and unit order.
select
  public_event_id, unit_number, objective_id, creature2_id, origin, x, y, z, facing,
  faction_id
from content.public_event_unit
order by public_event_id, unit_number;
