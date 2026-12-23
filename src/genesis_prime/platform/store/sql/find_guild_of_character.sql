-- The guild the character `$1` of the account `$2` is in and its rank there.
select member.guild_id, member.rank_index
from "character".guild_member as member
join character on character.character_id = member.character_id
where member.character_id = $1 and character.account_id = $2;
