-- Every quest objective that gives a gathering tool, in objective order.
select quest_objective_id, item2_id
from content.harvest_tool_grant
order by quest_objective_id;
