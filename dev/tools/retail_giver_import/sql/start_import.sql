-- Records a run of the quest giver import with the counts the run will make and the SHA-256 of
-- its input, and gives the run's id: `$1` the digest, then the added, retired and kept rows.
insert into retail_giver_import (input_sha256, rows_added, rows_retired, rows_kept)
values ($1, $2, $3, $4)
returning id;
