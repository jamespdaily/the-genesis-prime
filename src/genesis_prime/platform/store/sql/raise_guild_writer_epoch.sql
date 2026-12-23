-- Raises the guild writer's epoch and returns it. A write that was asked before this and names
-- the older epoch changes nothing, and this statement waits for one that holds the row.
update "character".guild_writer
set epoch = epoch + 1
returning epoch;
