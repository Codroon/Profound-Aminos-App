import * as functions from "firebase-functions";
import * as admin from "firebase-admin";
import { defineSecret } from "firebase-functions/params";
import { createHmac, timingSafeEqual } from "crypto";
import { describeRichpanelEvent, looseBody } from "./richpanel_event.js";

admin.initializeApp();

async function sendToAdmins(payload: { title: string, body: string, data: any, prefKey?: string }) {
    const db = admin.firestore();
    try {
        const RETENTION_DAYS = 365; 
        const expireAt = admin.firestore.Timestamp.fromMillis(
            Date.now() + RETENTION_DAYS * 24 * 60 * 60 * 1000
        );
        await db.collection("notifications").add({
            title: payload.title,
            body: payload.body,
            type: (payload.data && payload.data.type) || "",
            prefKey: payload.prefKey || "",
            data: payload.data || {},
            timestamp: admin.firestore.FieldValue.serverTimestamp(),
            expireAt: expireAt,
        });
    } catch (err) {
        console.error("Failed to persist notification history:", err);
        // Don't block the push if history write fails.
    }

    const devicesRef = db.collection("admin_devices");
    const snapshot = await devicesRef.get();

    const notifications = snapshot.docs.map(async doc => {
        const token = doc.data().token;
        const preferences = doc.data().preferences || {};

        if (payload.prefKey && preferences[payload.prefKey] === false) {
            console.log(`Push disabled by user preference '${payload.prefKey}' for token: ${token}`);
            return;
        }

        if (token) {
            try {
                await admin.messaging().send({
                    token: token,
                    notification: {
                        title: payload.title,
                        body: payload.body,
                    },
                    data: {
                        ...payload.data,
                        click_action: "FLUTTER_NOTIFICATION_CLICK",
                    },
                    android: {
                        priority: "high",
                        notification: {
                            channelId: payload.data.channelId || "orders_channel",
                        }
                    }
                });
            } catch (err: any) {
                console.error(`Error sending push to token: ${token}`, err);
                // Clean up/delete the token if it is no longer registered/valid
                if (
                    err.code === "messaging/registration-token-not-registered" ||
                    err.code === "messaging/invalid-argument" ||
                    (err.message && err.message.includes("registration token is not registered"))
                ) {
                    await doc.ref.delete();
                    console.log(`Deleted stale/unregistered token from DB: ${token}`);
                }
            }
        }
    });

    await Promise.all(notifications);
}

// 1. WooCommerce webhook
//
// Two webhooks on the store call this, topics order.created and order.updated
// (WooCommerce > Settings > Advanced > Webhooks). WooCommerce signs each call
// with the webhook's Secret field: x-wc-webhook-signature is the base64
// HMAC-SHA256 of the raw body. When WC_WEBHOOK_SECRET is set, only signed
// calls get through; until it is, calls are accepted and a warning is logged,
// so creating the webhooks before the deploy still works.
const wcWebhookSecret = defineSecret("WC_WEBHOOK_SECRET");

function wcSignatureValid(req: functions.https.Request, secret: string): boolean {
    const given = (req.headers["x-wc-webhook-signature"] || "").toString();
    const raw = req.rawBody ?? Buffer.from("");
    const expected = createHmac("sha256", secret).update(raw).digest("base64");
    return given.length === expected.length &&
        timingSafeEqual(Buffer.from(given), Buffer.from(expected));
}

export const wcWebhook = functions.https.onRequest({ secrets: [wcWebhookSecret] }, async (req, res) => {
    try {
        const secret = wcWebhookSecret.value();
        if (secret) {
            if (!wcSignatureValid(req, secret)) {
                console.warn("wcWebhook: rejected a call with a missing or wrong signature");
                res.status(401).send("Unauthorized");
                return;
            }
        } else {
            console.warn("wcWebhook: WC_WEBHOOK_SECRET is not set, accepting unsigned calls");
        }

        const event = req.headers["x-wc-webhook-topic"]?.toString() || "order.updated";
        const body = req.body;
        // WooCommerce pings a new or re-enabled webhook with a body that has
        // no order in it. Answer OK and send nothing.
        if (!body || typeof body !== "object" || body.id === undefined) {
            console.log("wcWebhook: ignored a call without an order (ping)");
            res.status(200).send("OK");
            return;
        }
        const orderId = body.id || "N/A";
        const firstName = body.billing?.first_name || "";
        const lastName = body.billing?.last_name || "";
        const customerName = `${firstName} ${lastName}`.trim() || "Customer";
        const total = body.total || "0.00";
        const currency = body.currency || "USD";
        const status = body.status || "updated";
        let title = "Order Update";
        let message = `Order #${orderId} updated.`;
        let channelId = "orders_channel";
        let hasTracking = false;
        let trackingNumber = "";
        let trackingProvider = "";
        if (body.meta_data && Array.isArray(body.meta_data)) {
            for (const meta of body.meta_data) {
                if (meta.key === "_wc_shipment_tracking_items") {
                    const trackingItems = meta.value;
                    if (Array.isArray(trackingItems) && trackingItems.length > 0) {
                        hasTracking = true;
                        trackingNumber = trackingItems[0].tracking_number || "";
                        trackingProvider = trackingItems[0].tracking_provider || "";
                    }
                }
            }
        }

        let prefKey = "orders_update";

        if (event === "order.created") {
            title = "New Order!";
            message = `New order #${orderId} by ${customerName} for ${total} ${currency}.`;
            channelId = "orders_channel";
            prefKey = "orders_create";
        } else if (event === "order.refunded" || status === "refunded") {
            title = "Order Refunded";
            message = `Order #${orderId} refunded.`;
            channelId = "orders_channel";
            prefKey = "orders_refund";
        } else if (event === "order.updated") {
            if (status === "completed") {
                // If order status is completed, the shipment is Delivered!
                title = "Shipment Delivered";
                message = `Order #${orderId} delivered to the customer.`;
                channelId = "shipping_channel";
                prefKey = "shipment_delivered";
            } else if (status === "cancelled") {
                title = "Order Cancelled";
                message = `Order #${orderId} cancelled.`;
                channelId = "orders_channel";
                prefKey = "orders_refund";
            } else if (hasTracking) {
                // If the order is updated and tracking is attached, we treat it as Shipment Created / Transit
                title = "Shipment Created";
                message = `Shipment created for Order #${orderId}.`;
                channelId = "shipping_channel";
                prefKey = "shipment_create";
            } else {
                title = "Order Updated";
                message = `Order #${orderId} status updated to ${status}.`;
                channelId = "orders_channel";
                prefKey = "orders_update";
            }
        }

        await sendToAdmins({
            title: title,
            body: message,
            prefKey: prefKey,
            data: {
                type: channelId === "shipping_channel" ? "shipment" : event,
                order_id: orderId.toString(),
                status: status,
                tracking_number: trackingNumber,
                carrier: trackingProvider,
                channelId: channelId
            }
        });

        res.status(200).send("OK");
    } catch (error) {
        // WooCommerce disables a webhook after five non-2xx answers in a row.
        // A push that could not be sent is our problem, not the store's, so
        // log it and still answer OK; the order itself was received fine.
        console.error("WooCommerce Webhook error:", error);
        res.status(200).send("OK");
    }
});

// 2. Richpanel webhook
//
// Richpanel calls this from an "HTTP Target" (Settings → Integrations → HTTP
// Target). It doesn't sign its requests, so the target URL carries a shared
// secret as ?key=… which must match the RICHPANEL_WEBHOOK_KEY secret. The body
// is whatever the target was configured to send — docs/richpanel-http-target.md
// has the templates. Every field is optional here: a missing one degrades the
// wording, never the delivery.
//
// The pref keys are still the "gorgias_*" ones on purpose. They're stored on
// every registered device and in the app's notification settings; renaming
// them would silently switch everyone's support notifications back on.
const richpanelWebhookKey = defineSecret("RICHPANEL_WEBHOOK_KEY");

export const richpanelWebhook = functions.https.onRequest(
    { secrets: [richpanelWebhookKey] },
    async (req, res) => {
        try {
            const expected = richpanelWebhookKey.value();
            const provided = (req.query.key || req.headers["x-webhook-key"] || "").toString();
            if (!expected || provided !== expected) {
                console.warn("richpanelWebhook: rejected a call with a missing or wrong key");
                res.status(401).send("Unauthorized");
                return;
            }

            const body = looseBody(req.body, req.rawBody?.toString("utf8"));
            const n = describeRichpanelEvent(req.query as Record<string, unknown>, body);
            // Field names only, never values: enough to see a template that
            // sends nothing without logging a customer's message.
            console.log(
                `richpanelWebhook: accepted event=${req.query.event ?? "-"} ` +
                `fields=[${Object.keys(body).join(",")}] ticket=${n.ticketNo || (n.ticketId ? "id" : "none")}`,
            );

            // Answer before the fan-out: Richpanel wants its 200 quickly, and
            // a slow push to one stale device must not make it retry us.
            res.status(200).send("OK");

            await sendToAdmins({
                title: n.title,
                body: n.body,
                prefKey: n.prefKey,
                data: {
                    type: n.type,
                    ticket_id: n.ticketId,
                    ticket_no: n.ticketNo,
                    status: n.status,
                    channelId: "support_channel",
                },
            });
        } catch (error) {
            console.error("Richpanel webhook error:", error);
            if (!res.headersSent) res.status(500).send("Internal Server Error");
        }
    },
);

// 3. Shipping API Webhook (Standalone fallback)
export const shippingWebhook = functions.https.onRequest(async (req, res) => {
    try {
        const body = req.body;
        const event = (body.event || "tracking.updated").toString();
        const orderId = body.order_id || "N/A";
        const trackingStatus = body.tracking_status || "in transit";

        let title = "Shipping Update";
        let message = `Shipping update for Order #${orderId}.`;
        let prefKey = "shipment_update";

        if (event === "shipment.created") {
            title = "Shipment Created";
            message = `Shipment created for Order #${orderId}.`;
            prefKey = "shipment_create";
        } else if (event === "tracking.updated") {
            title = "Shipment Update";
            message = `Order #${orderId} is now ${trackingStatus}.`;
            prefKey = "shipment_update";
        } else if (event === "tracking.delivered") {
            title = "Shipment Delivered";
            message = `Order #${orderId} delivered to the customer.`;
            prefKey = "shipment_delivered";
        }

        await sendToAdmins({
            title: title,
            body: message,
            prefKey: prefKey,
            data: {
                type: "shipping",
                order_id: orderId.toString(),
                tracking_status: trackingStatus,
                channelId: "shipping_channel"
            }
        });

        res.status(200).send("OK");
    } catch (error) {
        console.error("Shipping Webhook error:", error);
        res.status(500).send("Internal Server Error");
    }
});
