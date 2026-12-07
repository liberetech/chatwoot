# Libere Chatwoot Fork

Fork of [Chatwoot](https://github.com/chatwoot/chatwoot) with Libere-specific patches. We maintain a `libere-v<version>` branch that rebases our patches on top of each upstream release.

The image is the official `chatwoot/chatwoot` image with our `app/` directory, `config/application.rb` and `Gemfile`/`Gemfile.lock` copied on top (see patch 4). Anything outside those paths (frontend sources, locales, other config) does not reach production, so patches must stay server-side under `app/`.

It runs from `liberetech/spaceport`: the image tag is pinned in `applications/chatwoot/environments/<env>/version.yaml` and `applications/chatwoot-sidekiq/environments/<env>/version.yaml`, and the env vars below go in `applications/chatwoot/environments/<env>/env.txt` (the `chatwoot` ConfigMap; Reloader restarts the pods when it changes).

## Patches

### 1. Per-inbox email domain and sender (mailer customization)

**Env vars**: `MAILER_INBOUND_INBOX_PREFERENCE`, `MAILER_SENDER_INBOX_PREFERENCE`

Allows configuring different inbound/sender email domains per inbox instead of using a single account-wide domain. When `MAILER_INBOUND_INBOX_PREFERENCE=true`, the inbox channel's email domain takes priority over `MAILER_INBOUND_EMAIL_DOMAIN`. When `MAILER_SENDER_INBOX_PREFERENCE=true`, the inbox email address is used as the sender instead of the account `support_email`.

**Files modified**:
- `app/mailers/conversation_reply_mailer.rb`
- `app/mailers/conversation_reply_mailer_helper.rb`
- `app/models/channel/email.rb`
- `.env.example`
- `spec/mailers/conversation_reply_mailer_spec.rb`

### 2. Booking.com chat grouping

Groups incoming Booking.com chat emails into the same conversation by extracting a reservation ID from the sender address pattern `<id>-*@mchat.booking.com`.

**Files modified**:
- `app/services/mailbox/conversation_finder_strategies/new_conversation_strategy.rb`

### 3. Airbnb chat grouping

Groups incoming Airbnb messages into the same conversation by combining the sender name and subject, since Airbnb rotates the reply-to email address on each message.

**Files modified**:
- `app/services/mailbox/conversation_finder_strategies/new_conversation_strategy.rb`

### 4. Dockerfile for building from public image

Builds a custom image on top of the official `chatwoot/chatwoot` image, copying only the patched `app/` directory, `config/application.rb`, and `Gemfile`/`Gemfile.lock`.

**Files modified**:
- `Dockerfile`

### 5. Geoffrey widget script injection

**Env var**: `GEOFFREY_WIDGET_URL`

Loads the [Geoffrey widget](https://github.com/liberetech/chatwoot-geoffrey-widget) directly from the dashboard HTML layout instead of injecting it at the ingress with an nginx `sub_filter`. The widget renders the reservation/issue panel in the conversation sidebar and hooks the "AI Assist" button. Removing the proxy-side rewrite unblocks the migration to Traefik, which has no `sub_filter` equivalent.

The script URL is read from `GEOFFREY_WIDGET_URL`; if the var is unset, no script is rendered (widget disabled). Keeping the URL in config means bumping the widget version is just an env var change in the deployment, no fork rebuild needed.

**Files modified**:
- `app/views/layouts/vueapp.html.erb`
- `.env.example`

### 6. Read-only inboxes (migration to Hi!)

**Env var**: `READ_ONLY_INBOX_IDS` (comma-separated Chatwoot inbox ids; unset or empty means none)

When an inbox moves to Hi!, its agents keep reading and searching its conversations in Chatwoot, but nothing can be written there any more: a reply sent from Chatwoot would reach the guest and never reach Hi!. For the listed inboxes, requests from the dashboard (agents and administrators alike) are rejected with `422` and a message telling the agent to reply from Hi!. The dashboard shows it on the failed message. Blocked:

- new messages and private notes (`POST .../conversations/:id/messages`) and retrying a failed message (`.../messages/:id/retry`);
- new conversations (`POST .../conversations`);
- running a macro on any of their conversations (`POST .../macros/:id/execute`).

Requests authenticated with an API access token (integrations, Hi!'s mirror user, agent bots) are not blocked. The list is meant to be edited by Hi!'s native cutover when it locks a group's inboxes (`hi/tools/cutover/40-lock-chatwoot.sh`); a rollback takes them out again.

**Files modified**:
- `app/controllers/concerns/read_only_inbox_guard.rb` (new)
- `app/controllers/api/v1/accounts/base_controller.rb`
- `app/controllers/api/v1/accounts/conversations_controller.rb`
- `app/controllers/api/v1/accounts/conversations/messages_controller.rb`
- `app/controllers/api/v1/accounts/macros_controller.rb`
- `spec/controllers/api/v1/accounts/read_only_inboxes_spec.rb` (new)
- `.env.example`

## Update Procedure

### Prerequisites

```bash
git clone https://github.com/liberetech/chatwoot.git
cd chatwoot
git remote add upstream https://github.com/chatwoot/chatwoot.git
```

### Steps

1. **Sync master and tags**

    ```bash
    git checkout master
    git pull upstream master
    git fetch upstream --tags
    git push origin master --tags --no-verify
    ```

2. **Create new libere branch by rebasing patches onto the new version**

    ```bash
    git checkout libere-v<current>    # e.g. libere-v4.11.1
    git checkout -b libere-v<new>     # e.g. libere-v4.12.1
    git rebase upstream/v<new>        # e.g. upstream/v4.12.1
    ```

    Resolve any conflicts during rebase. The patches are small so conflicts are typically straightforward.

3. **Update Dockerfile base image**

    ```bash
    # Edit Dockerfile: update FROM tag to the new version
    git add Dockerfile
    git commit -m "Updated dockerfile from version"
    ```

4. **Push and build**

    ```bash
    git push origin libere-v<new>
    docker build . --tag eu.gcr.io/air-build/chatwoot:v<new>-libere.1
    docker push eu.gcr.io/air-build/chatwoot:v<new>-libere.1
    ```

    Push requires `air-build/roles/artifactregistry.writer` permission.

### Shipping a new patch on the current version

Branch from `libere-v<current>`, open the PR against it, and once it is merged build the next suffix of the same version (`v4.15.1-libere.1` → `v4.15.1-libere.2`) with the `docker build`/`docker push` of step 4. Then bump the tag in both `version.yaml` files in spaceport, staging first. Document the patch in this file in the same PR.