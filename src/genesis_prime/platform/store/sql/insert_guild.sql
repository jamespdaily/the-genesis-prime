-- A guild of the guild type `$1` with the name `$2` and the banner `$3`.
insert into "character".guild (guild_type, name, banner)
values ($1, $2, $3)
returning guild_id;
