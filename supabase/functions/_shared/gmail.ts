// Only Gmail is allowed. This kills disposable-email domains at once, and by
// removing dots and +tags, one Gmail address can never be used as 1000 accounts.

const GMAIL_DOMAINS = ["gmail.com", "googlemail.com"];

/** Defence in depth: even if the rule above changes, these are always refused. */
const DISPOSABLE_DOMAINS = new Set([
  "mailinator.com", "guerrillamail.com", "guerrillamail.net", "10minutemail.com", "10minutemail.net",
  "tempmail.com", "temp-mail.org", "temp-mail.io", "trashmail.com", "yopmail.com", "yopmail.net",
  "getnada.com", "nada.email", "sharklasers.com", "grr.la", "dispostable.com", "maildrop.cc",
  "throwawaymail.com", "fakeinbox.com", "mintemail.com", "mohmal.com", "emailondeck.com",
  "mytemp.email", "tempail.com", "burnermail.io", "spamgourmet.com", "moakt.com", "tmpmail.org",
]);

/**
 * "John.Doe+spam@googlemail.com" -> "johndoe@gmail.com"
 * Returns null if the address is not an acceptable Gmail address.
 */
export function normalizeGmail(input: string): string | null {
  const text = String(input ?? "").trim().toLowerCase();
  const at = text.lastIndexOf("@");
  if (at <= 0 || at === text.length - 1) return null;
  let local = text.slice(0, at);
  const domain = text.slice(at + 1);
  if (DISPOSABLE_DOMAINS.has(domain)) return null;
  if (!GMAIL_DOMAINS.includes(domain)) return null;
  local = local.split("+")[0].replaceAll(".", "");
  if (!/^[a-z0-9]{6,30}$/.test(local)) return null;
  return `${local}@gmail.com`;
}
