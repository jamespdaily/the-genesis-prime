-- Raises the writer epoch of the service `$1` and returns it. A write that was asked before
-- this and names the older epoch changes nothing, and this statement waits for one that holds
-- the row.
update "character".service_writer
set epoch = epoch + 1
where service = $1
returning epoch;
