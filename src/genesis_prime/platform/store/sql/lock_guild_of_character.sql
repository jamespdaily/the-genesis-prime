-- Takes the row lock of the guild the character `$1` of the account `$2` is in, until the
-- transaction ends, so no change of the guild's members runs beside its delete.
select guild.guild_id, member.rank_index
from "character".guild_member as member
join "character".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
where member.character_id = $1 and character.account_id = $2
for update of guild;
