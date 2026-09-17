# Support notifications from Richpanel

The app gets a push notification when a conversation is created, a customer
replies, or a conversation is closed. Richpanel sends these through an **HTTP
Target**, which is Richpanel's name for a webhook, to the `richpanelWebhook`
Cloud Function. That function turns each call into a push for every registered
admin device and a row in the app's notification history.

Richpanel does not sign its requests, so the target URL carries a shared secret.
Anything without the right `key` is rejected with `401`.

## One-time setup (developer)

1. Choose a long random secret and store it in Google Secret Manager:

   ```
   firebase functions:secrets:set RICHPANEL_WEBHOOK_KEY
   ```

2. Deploy the function:

   ```
   firebase deploy --only functions:richpanelWebhook
   ```

   The deploy output prints the function's URL. It looks like
   `https://richpanelwebhook-xxxxxxxx-uc.a.run.app` — copy it exactly; that is
   the `…` in the tables below. (It is also shown in Firebase → Functions.)

## Creating the targets (Richpanel admin)

Richpanel's form has no "which event was this" field, so create one target per
event and put the event name in the URL. In **Richpanel → Settings →
Integrations → HTTP Target**, add three targets:

| When (trigger)              | URL                                                   |
|-----------------------------|-------------------------------------------------------|
| A conversation is created   | `…/richpanelWebhook?key=SECRET&event=created`         |
| A new message is received   | `…/richpanelWebhook?key=SECRET&event=message`         |
| A conversation is closed    | `…/richpanelWebhook?key=SECRET&event=closed`          |

Optional extras, if the team wants them:

| When                        | URL                                                   |
|-----------------------------|-------------------------------------------------------|
| A conversation is assigned  | `…/richpanelWebhook?key=SECRET&event=assigned`        |
| Status changes              | `…/richpanelWebhook?key=SECRET&event=status`          |

For each target:

- **Method:** `POST`, body as JSON.
- **Variables:** tick at least *Ticket ID*, *Customer name*, *Subject*,
  *Ticket messages* and *Status*. Anything else is ignored.
- **Headers:** none needed (the key is in the URL). If Richpanel offers a
  custom header instead of query parameters, `x-webhook-key: SECRET` also works.

Richpanel expects a `200` back quickly; the function answers before fan-out
finishes, so it always will.

## What the app does with it

| Event     | Notification                                   | Notification setting it obeys |
|-----------|------------------------------------------------|-------------------------------|
| created   | "New ticket — #7757 from Harold — Subject"      | Support · New tickets         |
| message   | "Harold replied — #7757: first line of the reply" | Support · Messages          |
| closed    | "Ticket closed — #7757 · Harold"                | Support · Updates             |
| assigned / status / other | "Ticket assigned / status changed…" | Support · Updates          |

Tapping a notification opens the Support tab with that conversation on top.
The identifier Richpanel sends as *Ticket ID* may be the conversation's UUID
or its number; the app accepts either.

## Checking it works

1. Send a message to support from a personal address.
2. Within a few seconds a "New ticket" push should arrive on every admin phone.
3. Firebase → Functions → Logs shows each call; a `401` there means the `key`
   in the target URL doesn't match the secret.
