-- The spawn rows the server reads at start, in the order it reads them: by world, then by id,
-- the rows a quest giver import retired left out. The load reads the table in pages that each
-- continue after the key of the page before, so a page is a walk of this index from that key
-- with no sort.
create index spawn_page on spawn (world_id, id) where retired_by_import is null;
