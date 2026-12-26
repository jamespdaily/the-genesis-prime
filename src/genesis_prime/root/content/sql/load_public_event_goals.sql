-- Every goal a public event runs, in event and objective order.
select public_event_id, objective_id, step, needed, may_fail
from content.public_event_goal
order by public_event_id, objective_id;
