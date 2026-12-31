-- Takes the row locks of the guilds and circles the character `$1` of the account `$2` is in,
-- until the transaction ends, so no change of their members runs beside its delete. In the
-- order of their ids, so that two deletions of characters who share two cannot wait for each
-- other.
select guild.guild_id
from "character".guild_member as member
join "character".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
where member.character_id = $1 and character.account_id = $2
order by guild.guild_id
for update of guild;
