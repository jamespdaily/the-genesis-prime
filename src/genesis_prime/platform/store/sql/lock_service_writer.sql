-- The writer row of the service `$1` while its epoch is `$2`, held until the transaction ends
-- so that no settle raises the epoch under the write. No row means a settle came first.
select epoch
from "character".service_writer
where service = $1 and epoch = $2
for share;
