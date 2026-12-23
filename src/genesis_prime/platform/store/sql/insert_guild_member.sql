-- The character `$2` as a member of rank `$3` of the guild `$1`.
insert into "character".guild_member (character_id, guild_type, guild_id, rank_index)
values ($2, 1, $1, $3);
