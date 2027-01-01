-- Every row of the place_goal_marker table, in the order of the goal and then the place: the
-- one query the load makes of the table at start (genesis_prime/root/content/place_goal_marker).
select
  place_goal_marker.objective_id,
  place_goal_marker.world_location2_id,
  place_goal_marker.reach
from place_goal_marker
order by place_goal_marker.objective_id, place_goal_marker.world_location2_id;
