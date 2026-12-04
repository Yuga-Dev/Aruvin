# Deploy Aurvin on Render

Aurvin runs on Render as **one Docker web service** defined in [`render.yaml`](../../render.yaml). nginx listens on Render's `$PORT`, serves the built frontend and proxies `/api` to the NestJS backend on `127.0.0.1:3000`. The frontend and API share one origin, so the browser needs only `VITE_API_BASE=/api` and no CORS setup.

Why one service: the backend binds loopback by design and its auth/admin checks only trust a loopback proxy that sends `X-Forwarded-Proto: https`. A separate public backend service would refuse sign-in and admin requests.

| File | Role |
| --- | --- |
| `render.yaml` | Blueprint: service, health check, env var names |
| `deployment/render/Dockerfile` | Builds frontend + backend into one image (context: repo root) |
| `deployment/render/entrypoint.sh` | Starts nginx on `$PORT`, then the backend on port 3000 as the main process |
| `deployment/render/nginx.conf.template` | SPA, `/api` proxy, SSE and WebSocket settings |

## Before you start

1. **MongoDB.** Create a MongoDB Atlas cluster (the free M0 tier works; it is a native replica set). Add a database user and, under Network Access, allow Render's outbound IPs (shown on the service's **Connect → Outbound** tab) or `0.0.0.0/0`. Copy the `mongodb+srv://...` connection string.
2. **Encryption key.** Generate once and keep a private backup; losing it makes stored provider keys unusable:
   ```sh
   node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
   ```
3. **WorkOS** (for sign-in). Production requires real login. Prepare `WORKOS_API_KEY`, `WORKOS_CLIENT_ID` and a `WORKOS_COOKIE_PASSWORD` of at least 32 characters, as in [WorkOS operations](../../docs/workos-authentication/operations.md). With all three blank the service starts in diagnostic-only mode.

## Create the service

1. In Render: **New → Blueprint**, pick this repository and the `main` branch (see [CI/CD](#cicd)). Render reads `render.yaml`.
2. Fill in the secret values it asks for: `MONGODB_URI`, `AURVIN_CONFIG_ENCRYPTION_KEY`, `WORKOS_API_KEY`, `WORKOS_CLIENT_ID`, `WORKOS_COOKIE_PASSWORD`. Leave `FRONTEND_ORIGIN` blank to use the `https://<service>.onrender.com` URL automatically; set it only for a custom domain (exact origin, no trailing slash).
3. Deploy. The health check is `/api/operations/live`. Do not use `/api/operations/ready` as a health check: it returns 503 during provider outages.
4. Create the first Super Admin with `auth:bootstrap` as described in the WorkOS runbook. It needs the app stopped: suspend the Render service, run the command from your own checkout of `backend/` with the same `MONGODB_URI`, `WORKOS_*`, `AURVIN_USER_ID` and encryption key in `backend/.env`, then resume the service. If it refuses the topology with a `mongodb+srv` URI, add `&replicaSet=<your Atlas replica set name>` to that local URI.
5. Sign in, then add the OpenRouter key and model under **Super admin → Manage Aurvin**. Chat stays unavailable until that is saved.

## Environment variables

| Name | Value |
| --- | --- |
| `NODE_ENV` | `production` (set by the blueprint) |
| `FRONTEND_ORIGIN` | Optional; defaults to `RENDER_EXTERNAL_URL` |
| `PERSISTENCE_PROFILE` | `native-mongodb` |
| `MONGODB_URI` | Secret: Atlas connection string |
| `MONGODB_DB_NAME` | `aurvin` |
| `AURVIN_CONFIG_ENCRYPTION_KEY` | Secret: base64 of 32 random bytes |
| `WORKOS_API_KEY`, `WORKOS_CLIENT_ID`, `WORKOS_COOKIE_PASSWORD` | Secrets: all three or none |
| `AURVIN_USER_ID` | `aurvin-dev-user` (legacy owner for bootstrap) |
| `AURVIN_EXECUTOR_TOPOLOGY` | `single-process` |
| `AURVIN_LOCAL_CRASH_RECOVERY` | `false` |
| `AURVIN_DEV_SKIP_LOGIN` | `false` (dev-skip login is refused in production) |

Optional: `LIVEKIT_*` for live voice, `AURVIN_GOOGLE_CALENDAR_*` for Calendar, `AURVIN_LOG_LEVEL=debug`. Never put any of these in `VITE_*`.

## Limits to know

- **One instance only.** Keep `numInstances: 1`. Two backends must never run against the same database.
- **Deploy overlap.** Render starts the new instance before stopping the old one, so for a few seconds two backends share the database. The new one takes over the executor sentinel; chats in flight on the old one may end as interrupted. Attaching a persistent disk (paid plans) makes Render stop the old instance first.
- **Free plan.** The service sleeps after 15 minutes idle and the first request then waits for a cold start; streaming replies and voice drop when it sleeps. Use a paid plan for always-on use.
- Voice modes stay off unless enabled in Manage Aurvin; read [live voice operations](../../docs/live-voice-webrtc/operations.md) before exposing them publicly.

## Check the image locally

```sh
docker build -f deployment/render/Dockerfile -t aurvin-render .
docker run --rm -p 10000:10000 -e PORT=10000 -e FRONTEND_ORIGIN=https://localhost aurvin-render
curl http://127.0.0.1:10000/api/operations/live
```

`FRONTEND_ORIGIN` is required here: the image runs with `NODE_ENV=production`, which refuses the backend's `http://localhost:5173` default, and outside Render there is no `RENDER_EXTERNAL_URL` to fall back on. With no database configured the backend then starts in diagnostic mode: `/live` answers and the SPA loads, but chat is unavailable. Sign-in will not work over plain `http://127.0.0.1`; this check covers startup and routing only.

## CI/CD

[`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) runs on every pull request and every push to `main`. Its check jobs use no secrets. They run the backend build, lint, unit and e2e tests, then the frontend build, lint and tests. They also build this image and run the check above in a container.

On a push to `main`, once every check job passes, the `deploy` job calls the service's deploy hook with `ref` set to that commit. Render then deploys exactly the commit that was tested. Pull requests never deploy.

One-time setup:

1. In Render, copy the **Deploy Hook** URL from the service's **Settings** page. Treat it as a secret; **Regenerate hook** there replaces a leaked one.
2. In GitHub, go to **Settings → Secrets and variables → Actions** and add a repository secret named `RENDER_DEPLOY_HOOK_URL` holding that URL. Until it exists, the `deploy` job fails with a message naming the secret.
3. In Render, set the service's branch to `main` and turn auto-deploy off, so that only the `deploy` job starts deploys. A Blueprint gets this from `autoDeployTrigger: "off"` in `render.yaml`. A service added by public repository URL never auto-deploys on push.

The `deploy` job runs in a GitHub environment named `render`. To approve each deploy by hand, add required reviewers to it under **Settings → Environments**; GitHub offers this for public repositories, and for private ones only on paid plans. **Manual Deploy** in the Render dashboard still deploys on demand.

A green run is not deployment evidence. Native MongoDB e2e suites skip without `AURVIN_TEST_MONGODB_URI`, and the image check never connects to a database. The `deploy` job only asks Render to deploy; it does not wait for the result, so check the deploy in the Render dashboard.
