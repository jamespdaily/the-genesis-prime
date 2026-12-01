%% A clock a test sets, read by a service shell as the node's time for an input
%% (service_ask_support `on_the_set_clock`): an atomic cell holding a signed integer.
-module(service_ask_support_ffi).
-export([new_clock/1, set_clock/2, read_clock/1]).

new_clock(Value) ->
    Cell = atomics:new(1, [{signed, true}]),
    atomics:put(Cell, 1, Value),
    Cell.

set_clock(Cell, Value) ->
    atomics:put(Cell, 1, Value),
    nil.

read_clock(Cell) ->
    atomics:get(Cell, 1).
