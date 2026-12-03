-- What session.sh does to the run's database before the server starts: the world content the
-- recording runs over is none. The committed recording replays with no spawns (a replay whose
-- game header holds no `content` stands none), so the run stands none either.
--
-- The spawn rows go, their stats with them (on delete cascade), and so does the import record of
-- the spawn file: the load makes a content manifest only where that record exists, and a manifest
-- over no spawns would name 77,794 rows beside the digest of an empty set. With no record the
-- recording's game header holds no `content` and the replay takes the path that stands no spawns
-- and checks no manifest. The content load test applies this same file.
DELETE FROM spawn;
DELETE FROM content_import WHERE file = 'spawn.tsv';
