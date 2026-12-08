-- The residence of one character as the load hands it to world entry: no row when the character
-- holds none, the one row otherwise (a character holds at most one residence).
select residence_id, housing_property_info_id
from residence
where character_id = $1;
