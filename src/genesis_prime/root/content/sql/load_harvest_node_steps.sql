-- Every node's health step, in creature and level order.
select creature_id, level, health_step
from content.harvest_node_step
order by creature_id, level;
