%% The map's time meter (stub: not built).
-module(load_work_ffi).
-export([start/2, stop/1, counting/1]).

start(_Targets, _Find) -> error(not_built).
stop(_Meter) -> error(not_built).
counting(_Target) -> error(not_built).
