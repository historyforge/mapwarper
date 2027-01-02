# Optional features

This example keeps groups enabled and disables public signup, comments and the v1 API.

```yaml
production:
  public_signup_enabled: false
  groups_enabled: true
  comments_enabled: false
  api_enabled: false
```

* Set `public_signup_enabled` to `false` to hide registration and block new
  accounts. Existing users can still sign in and recover passwords.
  First-time OAuth callbacks return HTTP 403.
* Set `groups_enabled` to `false` to hide groups and disable group and
  membership routes.
* Set `comments_enabled` to `false` to hide comments on maps and mosaics
  and disable submission and moderation.
* Set `api_enabled` to `false` to close all `/api/v1` routes, including the
  guide and token endpoints. This also hides the guide links and disables
  OAuth token delivery to external windows. Browser sign-in, the editor,
  WMS, XYZ tiles and exports remain available. Existing tokens are retained.

Disabled pages and write routes return HTTP 404. Existing data is preserved.
Use unquoted YAML booleans. Each setting defaults to `true` if omitted.

For a local source build, edit the existing `production` section in
[docker/application.yml](../docker/application.yml), then run
`docker compose up -d --build --wait web`. The image includes this file as
`config/application.yml`. For [prebuilt images](Production.md) mount a reviewed
configuration file read-only at `/app/config/application.yml` and recreate
web with the same image pin. HistoryForge uses a runtime mount.

### OAuth sign-in

If you supply provider credentials and a custom sign-in page, set `BASE_URL`
to the public hostname with an optional port, such as `maps.example.org`.
OmniAuth checks the request host against that hostname. With OmniAuth 2,
start sign-in with a form that posts to `/u/auth/<provider>` and includes
the Rails authenticity token. Replace any older GET links. The provider
callback remains at `/u/auth/<provider>/callback`.
