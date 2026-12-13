---
title: OAuth 2.0 and OpenID Connect
summary: Follow sign-in and API access through two independent provider checks.
order: 7
---
# OAuth 2.0 and OpenID Connect

Ana signs in to the Reports client. When she opens Atlas, the Reports API
must still verify access for its own audience and check the current grant.
The client and the API ask different questions.

## Separate the two results

| Question | Input | Result in Moon-Lander |
| --- | --- | --- |
| Who signed in to this client? | OpenID Connect ID token | `Verification[Identity]` |
| What evidence did the Reports API accept? | OAuth access token or introspection result | `Verification[Access]` |
| May this caller read Atlas now? | Verified access, request, current authority and time | `Decision` |

A JSON Web Token (JWT) can encode either kind of token. Its format does
not tell the API that it was issued for Reports. An opaque access token
can instead be checked by a host that supports introspection.

## Follow the authorization code flow

```mermaid
sequenceDiagram
  participant C as Reports client
  participant I as Issuer
  participant A as Reports API
  C->>I: Request sign-in with state, nonce and PKCE challenge
  I-->>C: Return code and state to the callback
  C->>C: Check callback and state
  C->>I: Exchange code with the PKCE verifier
  I-->>C: Return ID token and access token
  C->>C: Verify ID token for this client and check nonce
  C->>A: Request Atlas with the access token
  A->>A: Verify access for Reports and check the current grant
```

Proof Key for Code Exchange (PKCE) binds the code exchange to the
client transaction. The test host keeps the verifier and sends its S256
challenge in the initial request.

> [!IMPORTANT]
> Never pass a sign-in result as API access. The API checks its own
> audience. Even a valid Reports token can produce `NoCoveringGrant`.

## Next steps

[Run the provider walkthrough](providers.md). For protocol details, see
[OpenID Connect Core](https://openid.net/specs/openid-connect-core-1_0.html#CodeFlowAuth),
[OAuth security guidance](https://www.rfc-editor.org/rfc/rfc9700.html#section-2.1.1)
and [JWT access token validation](https://www.rfc-editor.org/rfc/rfc9068.html#section-4).
