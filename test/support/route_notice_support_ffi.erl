-module(route_notice_support_ffi).
-export([monotonic_microseconds/0]).

%% The monotonic clock in microseconds, for the cost measure.
monotonic_microseconds() ->
    erlang:monotonic_time(microsecond).
