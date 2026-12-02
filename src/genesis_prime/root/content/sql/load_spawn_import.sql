-- The import record of the spawn file: its SHA-256 and row count, when the
-- import tool has run on this database. The load reads it before and after its
-- query of the spawn rows (genesis_prime/root/content/spawn), so an import that
-- ran between the two is seen.
select
  sha256,
  rows
from content_import
where file = 'spawn.tsv';
