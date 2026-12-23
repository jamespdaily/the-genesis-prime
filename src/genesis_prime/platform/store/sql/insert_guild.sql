-- A guild of the guild type with the name `$1`.
insert into "character".guild (guild_type, name)
values (1, $1)
returning guild_id;
