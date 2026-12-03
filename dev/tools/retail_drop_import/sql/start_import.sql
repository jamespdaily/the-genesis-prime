-- Records a run of the drop import with the counts the run will make and the SHA-256 of its
-- input, and gives the run's id: `$1` the digest, then the added, retired and kept lists.
insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept)
values ($1, $2, $3, $4)
returning id;
