// On native, js and wasm, the contract is `moonbitlang/core/async` itself.
// The package gives the core functions and types again, with no wrapper, so a
// contract value is a core value (design add-runtime-scheduler, API-1).

///|
pub using @aio {type TaskGroup, with_task_group, pause, sleep, now}
