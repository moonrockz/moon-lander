# authorization Specification

## Purpose

Let applications check access to a resource with the same rules at each entry point.
For example, a report manager for North can read reports in a project of North if
the grant includes descendants and the policy states that management implies reading.

## Requirements

### Requirement: Distinct provider results

The application SHALL be able to supply providers for OAuth 2.0 access and OpenID
Connect sign-in independently. Only verified access evidence for the configured
issuer and audience can supply delegated access. A sign-in result MUST NOT satisfy
an access token requirement. Missing credentials, rejected credentials, and an
unavailable provider MUST be distinct outcomes. None permits protected work.

#### Scenario: Equivalent verified access

- **WHEN** one provider verifies a JWT and another verifies an active opaque token with the same authorization facts
- **THEN** the same policy, resource, and time give the same decision

#### Scenario: Sign-in only

- **WHEN** the caller has a valid ID token for a client and the operation requires API access
- **THEN** the operation is refused even if the ID token contains a matching role

#### Scenario: Incorrect target

- **WHEN** the issuer or audience differs from the configured access profile
- **THEN** the provider rejects the evidence before the application maps grants

#### Scenario: Provider failure

- **WHEN** the configured provider cannot determine whether a token is active
- **THEN** the application gets an unavailable result and the protected operation does not run

### Requirement: Host-backed sign-in and API authorization on all four targets

Applications on `wasm`, `wasm-gc`, `js` and `native` SHALL support OpenID Connect
sign-in through a host provider and separate OAuth 2.0 API authorization.
Each target MUST accept host-supplied secure randomness, HTTP and time. With
equivalent inputs, all four targets MUST return the same identity, access
decision and failure outcome. An invalid sign-in response or missing required
capability MUST NOT establish an identity or authorize protected work.

#### Scenario: Complete sign-in and API access on wasm

- **WHEN** a `wasm` application completes an authorization code flow with PKCE against a test issuer and receives a valid ID token and an access token for the Reports API
- **THEN** the sign-in provider identifies the caller, and the API permits a read in Atlas only after separate access verification and a matching grant

#### Scenario: Complete sign-in and API access on wasm-gc

- **WHEN** a `wasm-gc` application completes an authorization code flow with PKCE against a test issuer and receives a valid ID token and an access token for the Reports API
- **THEN** the sign-in provider identifies the caller, and the API permits a read in Atlas only after separate access verification and a matching grant

#### Scenario: Complete sign-in and API access on js

- **WHEN** a `js` application completes an authorization code flow with PKCE against a test issuer and receives a valid ID token and an access token for the Reports API
- **THEN** the sign-in provider identifies the caller, and the API permits a read in Atlas only after separate access verification and a matching grant

#### Scenario: Complete sign-in and API access on native

- **WHEN** a `native` application completes an authorization code flow with PKCE against a test issuer and receives a valid ID token and an access token for the Reports API
- **THEN** the sign-in provider identifies the caller, and the API permits a read in Atlas only after separate access verification and a matching grant

#### Scenario: Reject an invalid sign-in response on each of the four targets

- **WHEN** the callback state differs from the transaction state, or the ID token has an invalid signature, issuer, audience, nonce or expiry
- **THEN** the provider rejects sign-in, returns no identity and starts no protected operation

#### Scenario: Keep sign-in separate from API permission on each of the four targets

- **WHEN** sign-in succeeds but the access token targets another API or the caller lacks a grant for Atlas
- **THEN** the Reports API refuses the read and the protected handler does not run

#### Scenario: Required host capability unavailable on each of the four targets

- **WHEN** sign-in requires secure randomness, HTTP or time and the host cannot supply that capability
- **THEN** the provider reports unavailable, returns no identity and stops the flow without a fallback or protected effect

### Requirement: Evidence for delegated access

An access provider MUST verify a JWT signature with a trusted key and an algorithm
permitted by the selected profile. It MUST enforce the profile's token purpose,
required claims, validity interval, issuer and audience. For opaque tokens the
provider MUST require an active result from a trusted authority for the resource.
Decoding alone MUST NOT produce verified evidence.

#### Scenario: Signature cannot be established

- **WHEN** a token has matching claims but its signature cannot be verified
- **THEN** the application receives no verified access facts

#### Scenario: Inactive opaque token

- **WHEN** the trusted authority reports an inactive token
- **THEN** the provider rejects it and the operation does not run

#### Scenario: Start of validity

- **WHEN** the host presents otherwise valid evidence just before its start time and again at its start time
- **THEN** the first check refuses it and the second accepts it

### Requirement: Caller identity and grant mapping

A verified caller SHALL have an issuer, a subject, and a kind that distinguishes a
person, service, or agent. The application MUST map verified roles, groups, scopes and
entitlements separately for the issuer and audience. Only an explicit mapping can
supply a direct or role grant for a trusted resource. A malformed configured claim
MUST cause a typed refusal. An unmapped value MUST give no grant.

#### Scenario: Same subject at two issuers

- **WHEN** two issuers supply the same subject and role and only the first profile maps the role
- **THEN** the two callers are distinct and only the first receives the grant

#### Scenario: Separate kinds of caller

- **WHEN** a service, an agent and a person have the same issuer and subject text
- **THEN** a grant for the person gives the service and the agent no access

#### Scenario: Scope and entitlement share a name

- **WHEN** a scope has the name of a required entitlement and the caller has no grant for it
- **THEN** the scope alone gives no access

#### Scenario: Invalid claim shape

- **WHEN** the profile requires a list of role names and the provider supplies a number
- **THEN** mapping fails without returning a partial set of grants

### Requirement: Authority for unattended work

An application SHALL be able to check a verified service or agent without an
interactive session. The acting principal MUST be distinct in the model from
the grantor. A delegated grant MUST name the actor, grantor, entitlement, and
resource extent. A workflow, event, queued request or grantor identity alone
MUST NOT authorize the actor.

#### Scenario: Delegated work without a session

- **WHEN** a person grants an agent permission to run an operation on Atlas and signs out
- **THEN** the verified agent can perform that operation while the grant remains current, without acquiring the person's other grants

#### Scenario: An event has no authority

- **WHEN** a workflow receives a file event and its worker has no matching grant
- **THEN** the operation is refused even if the workflow author has the entitlement

#### Scenario: Operations are independent

- **WHEN** the only grant permits editing a definition in Atlas and the policy has no implication edges
- **THEN** it gives no right to activate it on a run, grant access, approve an action, read audit data, pause or resume work, or edit a sibling project

#### Scenario: Observation is separate from disclosure

- **WHEN** a worker can observe an external folder but has no grant to send its contents to an agent
- **THEN** the send is refused before any contents leave the application

### Requirement: Entitlement implications

A policy SHALL support explicit, directed implications between known entitlements.
A grant includes its own entitlement and every entitlement it implies transitively.
Implication MUST NOT run in reverse or follow name prefixes. The policy constructor
MUST reject unknown endpoints and cycles with typed errors.

#### Scenario: Multiple paths

- **WHEN** manage implies edit and export, and each implies read
- **THEN** a grant of manage satisfies read and a grant of read does not satisfy manage

#### Scenario: No implicit wildcard

- **WHEN** the caller holds reports and no edge leads to reports.read
- **THEN** a check for reports.read fails

#### Scenario: Invalid implication graph

- **WHEN** an edge refers to an unknown entitlement or closes a cycle, including a self edge
- **THEN** the application gets a typed error and no usable policy from that input

### Requirement: Resource inheritance

Each resource SHALL have a tenant, kind, and identifier. A resource can have one
parent in the same tenant. A grant SHALL apply to its named resource only unless
it explicitly includes descendants. Inheritance MUST follow trusted parent links
only. The resource model MUST reject duplicate definitions, missing parents,
multiple parents, cycles, and links between tenants.

#### Scenario: Local grant

- **WHEN** a grant names North without descendants and Atlas belongs to North
- **THEN** the grant applies to North and gives no access to Atlas

#### Scenario: Inheritance and implication together

- **WHEN** a manager grant includes North and its descendants, Atlas is below North, and manage implies read
- **THEN** the caller can read in Atlas and cannot use that grant to read in South

#### Scenario: No upward or lateral access

- **WHEN** the caller holds a grant on Atlas that includes descendants
- **THEN** the grant gives no access to North or to a sibling of Atlas

#### Scenario: Invalid resource links

- **WHEN** the input repeats a resource, gives it two parents, names an absent parent, forms a cycle, or crosses a tenant boundary
- **THEN** construction fails with a typed error and returns no partial hierarchy

### Requirement: Access decision

A protected operation SHALL require a current caller, all required scopes and one
grant that covers both the requested entitlement and target resource. The decision
MUST use the supplied time and immutable inputs. At or after expiry, or with an
unknown target or missing policy, it MUST refuse access. Decisions SHALL give a
typed reason. Credentials and raw claim data MUST stay out of diagnostics.

#### Scenario: No combination of unrelated grants

- **WHEN** a caller can manage reports in North and read reports in South
- **THEN** the caller cannot manage reports in South

#### Scenario: Scope restriction

- **WHEN** the resource grant covers the request but a required delegated scope is absent
- **THEN** access is refused for insufficient scope

#### Scenario: Expiry on an open connection

- **WHEN** a caller with a matching grant makes one call just before expiry and another at expiry
- **THEN** the first call is permitted and the second is refused

#### Scenario: Grant reference

- **WHEN** access is permitted by an inherited grant
- **THEN** the decision identifies a single source grant that covers both the entitlement and the resource

#### Scenario: No information disclosure

- **WHEN** the caller has an unknown resource or no policy for the operation
- **THEN** the application gets a typed refusal and no token or raw claim appears in logs, errors, or debug output

### Requirement: Safe decision evidence

Each decision SHALL give a stable outcome and reason code, the operation and
resource references, and the available actor, grantor, grant and policy revision
references. Evidence MUST exclude raw credentials, claims and resource contents.
An indeterminate decision MUST be distinct from a policy refusal. Only an
explicit allow can authorize work.

#### Scenario: Audit of delegated access

- **WHEN** a worker uses a delegated grant
- **THEN** the evidence identifies the worker and grantor separately and gives the matching grant reference and current policy revision

#### Scenario: Current authority unavailable

- **WHEN** the worker cannot obtain current grants after restart
- **THEN** the outcome is indeterminate with a stable reason code and no protected effect occurs

### Requirement: Reuse at application boundaries

Applications SHALL be able to use the same decision for UI and CLI commands, unattended
workers, synchronous and asynchronous
mediator requests, hub calls and streams, host commands, and actor messages. An
enforced refusal MUST stop the protected work before its first effect. Existing
applications without an installed check MUST retain their behavior.

#### Scenario: One rule at multiple entry points

- **WHEN** the same refused request enters through each protected entry point
- **THEN** no protected handler runs, no stream item is sent, and no state change is committed

#### Scenario: Resource supplied by a request

- **WHEN** a connection passes admission but its call names a project outside the caller's grant
- **THEN** the application refuses the operation before it reads or changes project data

#### Scenario: New policy for queued work

- **WHEN** the application grants access, queues work, revokes the grant and dispatches the work after a restart with an older pinned workflow
- **THEN** the check uses the current policy and refuses the operation before its first effect

#### Scenario: Stream loses access

- **WHEN** the caller loses access between two protected stream items
- **THEN** the application stops the stream before it sends the next item

#### Scenario: No policy installed on an existing application

- **WHEN** an existing application makes no use of the authorization package
- **THEN** its existing authentication and dispatch rules still apply
