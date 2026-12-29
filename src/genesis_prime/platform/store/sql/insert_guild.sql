-- A guild of the guild type with the name `$1` and the banner `$2`.
insert into "character".guild (guild_type, name, banner)
values (1, $1, $2)
returning guild_id;
