# Checking access before an effect

Run `moon test tests/authorization-acceptance --target wasm` and repeat with
`wasm-gc`, `js` and `native` in the pinned workspace. The embedded host and
virtual actor driver cover Wasm GC. The other targets run the async scenarios
on the event loop. The tests use the public [authorization package](../../pkgs/core/authorization/README.mbt.md).

## Where to install each check

| Boundary | Installation | Rollback |
| --- | --- | --- |
| UI action and CLI command | Resolve both paths to the same typed request. Install a synchronous or asynchronous mediator `before` hook that calls `require()`. | Rebuild the sender without the hook. |
| Host command | Call `require()` at the start of the command passed to `run` or `run_embedded`, before loading data or writing state. | Restore the previous command callback. |
| Actor or unattended worker | Authenticate the worker and load current grants inside the receive handler. Dispatch only if `allowed()`. | Stop accepting work, drain the actor and restore the prior handler. |
| SignalR connection | Verify the credential in the server authentication callback. Use the authorization callback for admission. Preserve the server’s existing 401 for invalid credentials and 403 for refused identities. | Restore both callbacks and recreate connections. |
| Hub method | Bind the connection identity to verified access on the server. Use the hub policy for coarse admission. Resolve the decoded project in the caller's tenant and check it before the first read. | Restore the previous binding. |
| Stream | Recheck the caller, time, policy and target before each protected read and emission. Stop on refusal or an indeterminate result. | Stop active streams before restoring the previous binding. |

Keep protected operations disabled during rollback unless another enforcement
point covers them. No default middleware or transport changes are installed.

## JOB-1

The worker fixture queues the operation and target with a workflow revision,
then starts a new actor after revocation. Both the revoked and unavailable
cases must complete with zero effects. A separate positive case proves that
the worker runs with a current delegated grant. Its audit evidence distinguishes
the worker, the grantor and the current revision.

A workflow, file event or prior successful check grants no authority. The
application chooses distinct permissions for editing, activation, delegation,
approval, audit access, pause, resume, folder observation and disclosure.
It owns workflow pinning, scheduling, pause state, approvals, pre-authorization,
resource lookup and audit storage. Recheck after any delay before committing
a protected effect. If the operation and grant update must be atomic, the
application must coordinate that transaction with its authority store.

The tests simulate the queue and restart in memory. They exercise real
mediator, actor, host and hub APIs. On native, the admission test binds
a loopback SignalR server and verifies 401 for missing identity, 403 for
missing grants or unavailable authority and 200 after a grant. The separate
SignalR server suite also checks credential redaction and WebSocket upgrades.
