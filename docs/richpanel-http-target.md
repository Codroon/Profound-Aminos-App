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
   `https://richpanelwebhook-xxxxxxxx-uc.a.run.app`. Copy it exactly; that is
   the `…` in the tables below. (It is also shown in Firebase → Functions. The
   older `https://us-central1-profound-aminos-866c8.cloudfunctions.net/richpanelWebhook`
   address reaches the same function.)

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

- **HTTP Method:** `POST`.
- **Request content type:** `JSON Template`.
- **Body:** the template below, the same for all three. The event is already
  in the URL, so the body only has to say which ticket it is about.
- **Headers:** none needed (the key is in the URL). If Richpanel offers a
  custom header instead of query parameters, `x-webhook-key: SECRET` also works.

### The body template

```json
{
  "ticket_id": "{{ticket.id}}",
  "ticket_no": "{{ticket.conversationNo}}",
  "customer_name": "{{ticket.customer.name}}",
  "customer_email": "{{ticket.customer.email}}",
  "subject": "{{ticket.subject}}",
  "status": "{{ticket.status}}",
  "message": "{{ticket.lastMessage}}"
}
```

The left-hand names are what the function reads; keep them. The right-hand
`{{…}}` names are Richpanel's variables, and Richpanel's editor has a "See
full list of variables" link next to the body with the exact spellings. If one
of the names above is not in that list, swap in the right one. The function
needs at least one of `ticket_id` (the conversation's UUID) or `ticket_no` (its
number); everything else only improves the wording.

A variable Richpanel does not know arrives as the literal text, for example
`{{ticket.id}}`. The function treats that as missing, so a wrong name never
reaches a phone as a ticket id; it only costs the detail that field would have
added.

Richpanel expects a `200` back quickly; the function answers before fan-out
finishes, so it always will.

## What the app does with it

| Event     | Notification                                   | Notification setting it obeys |
|-----------|------------------------------------------------|-------------------------------|
| created   | "New ticket #7757 from Harold: Subject"      | Support · New tickets         |
| message   | "Harold replied on #7757: first line of the reply" | Support · Messages          |
| closed    | "Ticket closed: #7757, Harold"                | Support · Updates             |
| assigned / status / other | "Ticket assigned / status changed…" | Support · Updates          |

Tapping a notification opens that conversation, with the inbox underneath it.
The identifier Richpanel sends may be the conversation's UUID or its number;
the app accepts either. Without one, the tap opens the inbox.

## Checking it works

1. Send a message to support from a personal address, or reply to a test
   ticket.
2. Within a few seconds a push should arrive on every admin phone.
3. Firebase → Functions → Logs shows each call as one line, for example:

   ```
   richpanelWebhook: accepted event=message fields=[ticket_id:ok,ticket_no:ok,customer_name:ok,subject:empty,message:unfilled] ticket=10536
   ```

   `ok` means the variable carried a value, `empty` that Richpanel sent
   nothing for it, and `unfilled` that Richpanel did not recognise the
   variable name in the template. Only names are logged, never values.
   A `401` means the `key` in the target URL doesn't match the secret.
