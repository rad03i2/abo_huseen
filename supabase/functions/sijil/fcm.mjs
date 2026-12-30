import { Buffer } from "node:buffer";
import { sign } from "node:crypto";

const tokenUrl = "https://oauth2.googleapis.com/token";
const encode = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");

// HTTP v1 service-account exchange. Only the edge runtime has the credential.
// Never trust URLs from the credential or send application data to OAuth.
export function makeSender(json, http = fetch, expectedProject = "") {
  const account = JSON.parse(json);
  if (
    account.type !== "service_account" ||
    (expectedProject && account.project_id !== expectedProject) ||
    !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(account.project_id) ||
    !account.client_email?.endsWith(".gserviceaccount.com") ||
    !account.private_key
  ) {
    throw Error("Invalid FCM configuration");
  }
  const endpoint =
    "https://fcm.googleapis.com/v1/projects/" +
    account.project_id +
    "/messages:send";
  let bearer,
    expires = 0,
    refreshing;
  async function exchange() {
    const iat = Math.floor(Date.now() / 1000);
    const assertion =
      encode({ alg: "RS256", typ: "JWT" }) +
      "." +
      encode({
        iss: account.client_email,
        scope: "https://www.googleapis.com/auth/firebase.messaging",
        aud: tokenUrl,
        iat,
        exp: iat + 3600,
      });
    const signature = sign(
      "RSA-SHA256",
      Buffer.from(assertion),
      account.private_key,
    ).toString("base64url");
    const result = await http(tokenUrl, {
      method: "POST",
      redirect: "error",
      signal: AbortSignal.timeout(6000),
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion: assertion + "." + signature,
      }),
    });
    const token = await result.json();
    if (!result.ok || !token.access_token)
      throw Error("FCM authorization unavailable");
    expires =
      Date.now() +
      (Math.min(Number(token.expires_in) || 3600, 3600) - 120) * 1000;
    bearer = token.access_token;
    return bearer;
  }
  return async (payload) => {
    const auth =
      bearer && expires > Date.now()
        ? bearer
        : await (refreshing ??= exchange().finally(() => {
            refreshing = undefined;
          }));
    const result = await http(endpoint, {
      method: "POST",
      redirect: "error",
      signal: AbortSignal.timeout(7000),
      headers: {
        Authorization: "Bearer " + auth,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(payload),
    });
    const response = await result.json().catch(() => null);
    if (result.ok && payload.validate_only === true) return "validated";
    if (result.ok && response?.name) return "sent";
    if (result.status === 401 && auth === bearer) expires = 0;
    if (
      result.status === 404 &&
      response?.error?.details?.some((d) => d.errorCode === "UNREGISTERED")
    )
      return "unregistered";
    console.warn("FCM send pending", result.status);
    if (result.status === 429 || result.headers?.get?.("Retry-After")) return "backoff";
    return "retry";
  };
}
