# Security and maintenance

## Dedicated specs

- [CSP and authentication rate limiting](csp-and-rate-limiting.md)
- [Layer boundaries and API cleanup](layer-boundaries-and-cleanup.md)

## Smaller items

### Purge expired `users_tokens`

Expired session and email tokens stay in the database forever: clean them up
in a periodic sweeper job.

### Production email adapter

Configure a real Swoosh SMTP/API adapter in `config/runtime.exs` to replace
`Swoosh.Adapters.Logger` in `config/prod.exs` when deploying beyond a test
instance.

### Multi-node `:syn` conflict handler

Before running multiple nodes, add a custom `:syn` event handler for
`:doc_servers` so a netsplit does not `:kill` the losing `DocServer` bypassing
`trap_exit` and `terminate/2`.

### Auth HTTP test coverage

Add end-to-end HTTP tests for `OAuthController` (`authorize`/`callback`) and
`UserAuth` (`remember_me` cookie lifecycle and 7-day session token reissue).
