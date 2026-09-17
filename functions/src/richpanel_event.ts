// Turns one Richpanel HTTP Target call into the notification the app shows.
//
// Pure: no Firebase imports, so it can be checked with plain Node. Richpanel's
// form has no "event" variable, so each target names its event in the URL
// (?event=created); the body carries whichever variables the target ticks.
// Every field is optional here — a missing one degrades the wording, never the
// delivery.

export interface RichpanelNotification {
    title: string;
    body: string;
    /** Notification-settings key on the device; the historical "gorgias_*" names. */
    prefKey: string;
    /** Push `type`, routed by the app to the Support tab. */
    type: string;
    ticketId: string;
    ticketNo: string;
    status: string;
}

function clip(text: string, max: number): string {
    const flat = text.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
    return flat.length > max ? `${flat.slice(0, max - 1)}…` : flat;
}

function str(value: unknown): string {
    if (value === null || value === undefined) return "";
    if (typeof value === "object") return "";
    return String(value);
}

/** "Ticket messages" may arrive as one string or as a list; the newest matters. */
function lastMessage(raw: unknown): string {
    const last = Array.isArray(raw) ? raw[raw.length - 1] : raw;
    if (last && typeof last === "object") {
        const m = last as Record<string, unknown>;
        return str(m.body ?? m.text ?? m.message ?? "");
    }
    return str(last);
}

export function describeRichpanelEvent(
    query: Record<string, unknown>,
    body: Record<string, unknown>,
): RichpanelNotification {
    const event = str(query.event || body.event).toLowerCase();
    const ticketId = str(body.ticket_id || body.conversation_id || body.id);
    // Richpanel's form calls both the UUID and the number "Ticket ID"; a bare
    // number is the one people recognise, so it can stand in for the label.
    const ticketNo = str(body.conversation_no || body.ticket_no || body.number) ||
        (/^\d+$/.test(ticketId) ? ticketId : "");
    const customerName = clip(str(body.customer_name), 40) || "Customer";
    const subject = clip(str(body.subject), 80);
    const status = str(body.status);
    const message = clip(lastMessage(body.message ?? body.last_message ?? body.messages), 110);
    const assignee = clip(str(body.assignee || body.assigned_agent), 40);
    const label = ticketNo ? `#${ticketNo}` : "Ticket";

    let title = "Ticket updated";
    let text = subject ? `${label} · ${subject}` : `${label} from ${customerName}`;
    let prefKey = "gorgias_update";
    let type = "ticket_updated";

    if (event.includes("creat") || event.includes("new")) {
        title = "New ticket";
        text = `${label} from ${customerName}${subject ? ` — ${subject}` : ""}`;
        prefKey = "gorgias_create";
        type = "ticket_created";
    } else if (event.includes("message") || event.includes("repl")) {
        title = `${customerName} replied`;
        text = message ? `${label}: ${message}` : `New message on ${label}`;
        prefKey = "gorgias_message";
        type = "message_created";
    } else if (event.includes("clos") || event.includes("resolv")) {
        title = "Ticket closed";
        text = `${label} · ${customerName}${subject ? ` — ${subject}` : ""}`;
        type = "ticket_closed";
    } else if (event.includes("assign")) {
        title = "Ticket assigned";
        text = assignee ? `${label} assigned to ${assignee}` : `${label} assigned`;
        type = "ticket_assigned";
    } else if (event.includes("status")) {
        title = "Ticket status changed";
        text = status ? `${label} is now ${status.toLowerCase()}` : `${label} status changed`;
        type = "ticket_status";
    } else if (event.includes("tag")) {
        title = "Ticket tagged";
        text = `${label} · ${customerName}`;
        type = "ticket_tagged";
    }

    return { title, body: text, prefKey, type, ticketId, ticketNo, status };
}
