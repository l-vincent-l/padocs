# CSP and authentication rate limiting

## Content-Security-Policy

Add a `Content-Security-Policy` header to `put_secure_browser_headers` in
`lib/padocs_web/router.ex`.

## Authentication rate limiting

Rate-limit:
- `/sign-in`
- `/register`
- `/magic-link` (note: `POST /magic-link` currently creates an unconfirmed
  user and sends an email for any address)
