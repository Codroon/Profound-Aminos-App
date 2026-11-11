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

/**
 * The request body as a flat object, however it arrived.
 *
 * Richpanel's HTTP Target body is a template typed by hand. The live one has
 * no commas between its lines, so it is not valid JSON and the body parser
 * hands over a string (or nothing). Rather than make an admin debug JSON, the
 * `"key": "value"` pairs are pulled out of the raw text.
 */
export function looseBody(parsed: unknown, raw?: string): Record<string, unknown> {
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed) &&
        Object.keys(parsed as object).length > 0) {
        return parsed as Record<string, unknown>;
    }
    const text = typeof parsed === "string" && parsed.trim() ? parsed : (raw || "");
    if (!text.trim()) return {};
    try {
        const j = JSON.parse(text);
        if (j && typeof j === "object" && !Array.isArray(j)) return j as Record<string, unknown>;
    } catch {
        // fall through to the pair scan
    }
    const out: Record<string, unknown> = {};
    const pair = /"([A-Za-z0-9_]+)"\s*:\s*"((?:[^"\\]|\\.)*)"/g;
    let m: RegExpExecArray | null;
    while ((m = pair.exec(text)) !== null) {
        out[m[1]] = m[2].replace(/\\n/g, " ").replace(/\\"/g, '"').trim();
    }
    return out;
}

/**
 * The first non-empty field among several spellings. Richpanel's HTTP Target
 * body is a template the admin types by hand, so the same value can arrive
 * under whatever key they chose; the app accepts the likely ones.
 */
function pick(body: Record<string, unknown>, keys: string[]): unknown {
    for (const k of keys) {
        const v = body[k];
        if (v !== undefined && v !== null && v !== "" && !unfilled(v)) return v;
    }
    return undefined;
}

/**
 * True for a template variable Richpanel left as typed, like "{{ticket.id}}":
 * the target named a variable Richpanel does not know. Such a value is
 * treated as missing rather than shown to anyone as a ticket id.
 */
function unfilled(value: unknown): boolean {
    return typeof value === "string" && /\{\{[^}]*\}\}/.test(value);
}

/**
 * What the target sent, for the log: each key with whether it carried a
 * value, was empty, or still held an unfilled {{variable}}. Names only,
 * never values, so a customer's message is never written to a log.
 */
export function fieldReport(body: Record<string, unknown>): string {
    return Object.entries(body)
        .map(([k, v]) => {
            const state = unfilled(v) ? "unfilled"
                : (v === undefined || v === null || v === "") ? "empty"
                : "ok";
            return `${k}:${state}`;
        })
        .join(",");
}

export function describeRichpanelEvent(
    query: Record<string, unknown>,
    body: Record<string, unknown>,
): RichpanelNotification {
    const event = str(query.event || body.event).toLowerCase();
    const ticketId = str(pick(body, [
        "ticket_id", "ticketId", "ticketsId", "conversation_id", "conversationId", "id",
    ]));
    // Richpanel's form calls both the UUID and the number "Ticket ID"; a bare
    // number is the one people recognise, so it can stand in for the label.
    const ticketNo = str(pick(body, ["conversation_no", "conversationNo", "ticket_no", "ticketNo", "number"])) ||
        (/^\d+$/.test(ticketId) ? ticketId : "");
    const customerName = clip(str(pick(body, ["customer_name", "customerName", "customer"])), 40) || "Customer";
    const subject = clip(str(pick(body, ["subject", "ticketSubject", "ticket_subject"])), 80);
    const status = str(pick(body, ["status", "ticketConversationStatus", "ticketStatus", "ticket_status"]));
    const message = clip(lastMessage(pick(body, [
        "message", "ticketMessage", "last_message", "lastMessage", "lastMessageText", "messages",
    ])), 110);
    const assignee = clip(str(pick(body, ["assignee", "assigned_agent", "assignedAgent"])), 40);
    const label = ticketNo ? `#${ticketNo}` : "Ticket";

    let title = "Ticket updated";
    let text = subject ? `${label} · ${subject}` : `${label} from ${customerName}`;
    let prefKey = "gorgias_update";
    let type = "ticket_updated";

    if (event.includes("creat") || event.includes("new")) {
        title = "New ticket";
        text = `${label} from ${customerName}${subject ? `: ${subject}` : ""}`;
        prefKey = "gorgias_create";
        type = "ticket_created";
    } else if (event.includes("message") || event.includes("repl")) {
        title = `${customerName} replied`;
        text = message ? `${label}: ${message}` : `New message on ${label}`;
        prefKey = "gorgias_message";
        type = "message_created";
    } else if (event.includes("clos") || event.includes("resolv")) {
        title = "Ticket closed";
        text = `${label} · ${customerName}${subject ? `: ${subject}` : ""}`;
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
