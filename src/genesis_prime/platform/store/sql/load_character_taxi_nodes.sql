-- The flight path nodes a character has unlocked, in id order, as the load hands them to world
-- entry.
select taxi_node_id
from character_taxi_node
where character_id = $1
order by taxi_node_id;
