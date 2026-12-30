-- The character `$2` as a member of rank `$3` of the guild `$1`, under the guild's type.
insert into "character".guild_member (character_id, guild_type, guild_id, rank_index)
select $2, guild_type, guild_id, $3
from "character".guild
where guild_id = $1;
