import * as functions from "firebase-functions";
import * as admin from "firebase-admin";
import { defineSecret } from "firebase-functions/params";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { createHmac, timingSafeEqual } from "crypto";
import { describeRichpanelEvent, fieldReport, looseBody } from "./richpanel_event.js";

admin.initializeApp();

type PushPayload = { title: string, body: string, data: any, prefKey?: string };

/**
 * One push to one registered phone, honouring its preferences. A token the
 * messaging service no longer knows is removed. Resolves true when a push
 * went out.
 */
async function pushToDevice(doc: admin.firestore.QueryDocumentSnapshot, payload: PushPayload): Promise<boolean> {
    const token = doc.data().token;
    const preferences = doc.data().preferences || {};

    if (payload.prefKey && preferences[payload.prefKey] === false) {
        console.log(`Push disabled by user preference '${payload.prefKey}' for token: ${token}`);
        return false;
    }
    if (!token) return false;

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
        return true;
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
        return false;
    }
}

async function sendToAdmins(payload: PushPayload) {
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

    await Promise.all(snapshot.docs.map((doc) => pushToDevice(doc, payload)));
}

// What was last announced for an order. WooCommerce fires order.updated on
// every save, and a pending order at checkout is saved many times a minute by
// the payment plugins, so without this one order produced eight identical
// pushes. The state lives in Firestore so every instance of the function
// sees the same history.
type OrderState = { status: string; tracking: string; refunds: number };
type OrderChange = { previous: OrderState | null; current: OrderState };

// Statuses nobody needs a push about: a checkout still in progress, a failed
// payment attempt, a draft, or a trashed order.
const QUIET_STATUSES = new Set(["", "pending", "checkout-draft", "auto-draft", "failed", "trash"]);

async function rememberOrderState(orderId: string, current: OrderState): Promise<OrderChange> {
    const ref = admin.firestore().collection("order_push_state").doc(orderId);
    return admin.firestore().runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const d = snap.data();
        const previous: OrderState | null = snap.exists && d
            ? { status: String(d.status ?? ""), tracking: String(d.tracking ?? ""), refunds: Number(d.refunds ?? 0) }
            : null;
        tx.set(ref, { ...current, at: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
        return { previous, current };
    });
}

type OrderPush = { title: string; message: string; prefKey: string; channelId: string; type: string };

/** The one push a change deserves, or null when there is nothing new to say. */
function describeOrderChange(
    change: OrderChange,
    o: { orderId: string; customerName: string; total: string; currency: string; carrier: string; fresh: boolean },
): OrderPush | null {
    const prev = change.previous;
    const { status, tracking, refunds } = change.current;
    const statusChanged = !prev || prev.status !== status;
    const trackingChanged = tracking !== "" && (prev?.tracking || "") !== tracking;
    const refundsAdded = refunds > (prev?.refunds || 0);
    const orders = "orders_channel";
    const shipping = "shipping_channel";

    if (refundsAdded || (statusChanged && status === "refunded")) {
        return {
            title: "Order refunded",
            message: status === "refunded"
                ? `Order #${o.orderId} fully refunded.`
                : `Order #${o.orderId} partly refunded.`,
            prefKey: "orders_refund", channelId: orders, type: "order.refunded",
        };
    }
    if (trackingChanged) {
        const first = !(prev?.tracking);
        return first
            ? {
                title: "Shipment created",
                message: `Order #${o.orderId} shipped${o.carrier ? ` with ${o.carrier}` : ""}.`,
                prefKey: "shipment_create", channelId: shipping, type: "shipment",
            }
            : {
                title: "Tracking updated",
                message: `Tracking changed on order #${o.orderId}.`,
                prefKey: "shipment_update", channelId: shipping, type: "shipment",
            };
    }
    if (!statusChanged) return null; // the same state saved again
    if (QUIET_STATUSES.has(status)) return null; // checkout in progress, or a dead order

    const wasLive = prev !== null && !QUIET_STATUSES.has(prev.status);
    if (!wasLive && (status === "processing" || status === "on-hold")) {
        // First sighting of an order that was already weeks old is an edit,
        // not a new order; just remember it.
        if (!prev && !o.fresh) return null;
        return {
            title: "New order",
            message: status === "on-hold"
                ? `Order #${o.orderId} placed by ${o.customerName} for ${o.total} ${o.currency}, awaiting payment.`
                : `New order #${o.orderId} by ${o.customerName} for ${o.total} ${o.currency}.`,
            prefKey: "orders_create", channelId: orders, type: "order.created",
        };
    }
    if (prev?.status === "on-hold" && status === "processing") {
        return {
            title: "Payment received",
            message: `Order #${o.orderId} is paid and ready to ship.`,
            prefKey: "orders_update", channelId: orders, type: "order.updated",
        };
    }
    if (status === "completed") {
        return {
            title: "Shipment delivered",
            message: `Order #${o.orderId} delivered to the customer.`,
            prefKey: "shipment_delivered", channelId: shipping, type: "shipment",
        };
    }
    if (status === "cancelled") {
        return {
            title: "Order cancelled",
            message: `Order #${o.orderId} cancelled.`,
            prefKey: "orders_refund", channelId: orders, type: "order.updated",
        };
    }
    return {
        title: "Order updated",
        message: `Order #${o.orderId} is now ${status.replace(/-/g, " ")}.`,
        prefKey: "orders_update", channelId: orders, type: "order.updated",
    };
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
        const orderId = String(body.id);
        const firstName = body.billing?.first_name || "";
        const lastName = body.billing?.last_name || "";
        const customerName = `${firstName} ${lastName}`.trim() || "Customer";
        const total = body.total || "0.00";
        const currency = body.currency || "USD";
        const status = String(body.status || "");
        const refunds = Array.isArray(body.refunds) ? body.refunds.length : 0;
        const createdMs = Date.parse(`${body.date_created_gmt || ""}Z`);
        const fresh = Number.isNaN(createdMs) || Date.now() - createdMs < 60 * 60 * 1000;

        let trackingNumber = "";
        let trackingProvider = "";
        const trackingKeys: string[] = [];
        if (Array.isArray(body.meta_data)) {
            for (const meta of body.meta_data) {
                if (meta.key === "_wc_shipment_tracking_items" && Array.isArray(meta.value)) {
                    for (const item of meta.value) {
                        trackingKeys.push(`${item.tracking_provider || ""}:${item.tracking_number || ""}`);
                    }
                    if (meta.value.length > 0) {
                        trackingNumber = meta.value[0].tracking_number || "";
                        trackingProvider = meta.value[0].tracking_provider || "";
                    }
                }
            }
        }
        const tracking = trackingKeys.sort().join("|");

        const change = await rememberOrderState(orderId, { status, tracking, refunds });
        const push = describeOrderChange(change, {
            orderId, customerName, total, currency, carrier: trackingProvider, fresh,
        });
        if (!push) {
            console.log(`wcWebhook: order #${orderId} ${event} status=${status}: nothing new to announce`);
            res.status(200).send("OK");
            return;
        }
        console.log(`wcWebhook: order #${orderId} ${event}: ${push.title}`);

        await sendToAdmins({
            title: push.title,
            body: push.message,
            prefKey: push.prefKey,
            data: {
                type: push.type,
                order_id: orderId,
                status: status,
                tracking_number: trackingNumber,
                carrier: trackingProvider,
                channelId: push.channelId,
            },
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
                `fields=[${fieldReport(body)}] ticket=${n.ticketNo || (n.ticketId ? "id" : "none")}`,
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
                    // Older builds open whatever ticket_id says and stop at
                    // an empty one, so the number stands in when that is all
                    // the target sent. The app accepts either.
                    ticket_id: n.ticketId || n.ticketNo,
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

// 3. A teammate tagged in a private note
//
// Richpanel's own "you were mentioned" alert only fires for notes written in
// its web app; a note posted through the API shows the mention but tells
// nobody. So the app writes one row per tagged person to `mentions`, and
// this sends that person's phones a push that opens the conversation. Phones
// are matched by the email the person signs into the app with, which has to
// be their Richpanel address too. Only the phone's master switch is
// honoured: a mention is addressed to one person, not a category.
export const onMentionCreated = onDocumentCreated("mentions/{mentionId}", async (event) => {
    const snap = event.data;
    if (!snap) return;
    const d = snap.data();
    const toEmail = String(d.toEmail || "").trim().toLowerCase();
    const ticketNo = String(d.ticketNo || "");
    const ticketId = String(d.ticketId || "") || ticketNo;
    const label = ticketNo ? `#${ticketNo}` : "a ticket";
    const excerpt = String(d.excerpt || "").trim();
    const payload: PushPayload = {
        title: `${d.fromName || "A teammate"} mentioned you`,
        body: excerpt ? `${label}: ${excerpt}` : `On ${label}`,
        prefKey: "all",
        data: {
            type: "ticket_mention",
            ticket_id: ticketId,
            ticket_no: ticketNo,
            channelId: "support_channel",
        },
    };

    if (!toEmail) {
        console.log(`onMentionCreated: ${label}: the tagged agent has no email in Richpanel; nothing to send`);
        await snap.ref.set({ sentTo: 0, phones: 0, handledAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
        return;
    }
    const devices = await admin.firestore().collection("admin_devices").where("email", "==", toEmail).get();
    let sent = 0;
    for (const doc of devices.docs) {
        if (await pushToDevice(doc, payload)) sent++;
    }
    // Counts only: who was tagged is in the audit log, not in this log.
    console.log(`onMentionCreated: ${label}: ${devices.size} phone(s) registered to the tagged person, ${sent} push(es) sent`);
    await snap.ref.set({ sentTo: sent, phones: devices.size, handledAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
});

// 4. Shipping API Webhook (Standalone fallback)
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
