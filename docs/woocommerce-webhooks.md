# WooCommerce webhooks for order pushes

Order and shipment push notifications start at two WooCommerce webhooks that
call the `wcWebhook` Cloud Function. Shipment pushes ride on `order.updated`
(the function reads the Advanced Shipment Tracking meta on the order), so
nothing else is needed on the store.

WooCommerce > Settings > Advanced > Webhooks > Add webhook, twice:

| Field        | Webhook 1                                   | Webhook 2                                   |
|--------------|---------------------------------------------|---------------------------------------------|
| Name         | Profound Aminos app: order created          | Profound Aminos app: order updated          |
| Status       | Active                                      | Active                                      |
| Topic        | Order created                               | Order updated                               |
| Delivery URL | `https://us-central1-profound-aminos-866c8.cloudfunctions.net/wcWebhook` | same |
| Secret       | the shared secret (see below)               | the same secret                             |
| API version  | WP REST API Integration v3                  | WP REST API Integration v3                  |

WooCommerce sends a ping when a webhook is saved as Active; the function
answers OK and sends no push for it.

## The secret

WooCommerce signs every delivery with the Secret field
(`x-wc-webhook-signature`, base64 HMAC-SHA256 of the body). The function
checks it once the `WC_WEBHOOK_SECRET` secret exists on Firebase; until then
it accepts unsigned calls and logs a warning, so the webhooks can be created
first and secured after.

Generate the secret locally, never in a chat or in this repo, and set it:

```
firebase.cmd functions:secrets:set WC_WEBHOOK_SECRET --data-file <path to the secret file>
firebase.cmd deploy --only functions
```

Paste the same value into both webhooks' Secret field.

## Why a webhook stops

WooCommerce disables a webhook on its own after repeated failed deliveries
and marks it Disabled in the list. The edit page's Webhook logs section shows
the last responses. If the function is healthy again, set Status back to
Active and save.
