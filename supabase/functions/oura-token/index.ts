const jsonHeaders = { "Content-Type": "application/json" };
const redirectURI = "pulsehealth://oura-auth";

function respond(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: jsonHeaders });
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return respond(405, { error: "Method not allowed." });

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return respond(400, { error: "Invalid Oura authorization request." });
  }
  if (!isRecord(input)) return respond(400, { error: "Invalid Oura authorization request." });

  const code = input.code;
  const codeVerifier = input.code_verifier;
  if (
    typeof code !== "string" || code.length < 1 || code.length > 2_048 ||
    typeof codeVerifier !== "string" || !/^[A-Za-z0-9._~-]{43,128}$/.test(codeVerifier)
  ) {
    return respond(400, { error: "Invalid Oura authorization request." });
  }

  const clientID = Deno.env.get("OURA_CLIENT_ID");
  const clientSecret = Deno.env.get("OURA_CLIENT_SECRET");
  if (!clientID || !clientSecret) {
    console.error("Oura authorization is missing server configuration.");
    return respond(503, { error: "Oura sign-in is temporarily unavailable." });
  }

  let tokenResponse: Response;
  try {
    tokenResponse = await fetch("https://api.ouraring.com/oauth/token", {
      method: "POST",
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: new URLSearchParams({
        grant_type: "authorization_code",
        code,
        redirect_uri: redirectURI,
        client_id: clientID,
        client_secret: clientSecret,
        code_verifier: codeVerifier,
      }),
    });
  } catch (error) {
    console.error("Oura token exchange request failed.", error);
    return respond(502, { error: "Oura sign-in could not be completed. Please try again." });
  }

  let token: unknown;
  try {
    token = await tokenResponse.json();
  } catch {
    return respond(502, { error: "Oura returned an invalid authorization response." });
  }
  if (
    !tokenResponse.ok || !isRecord(token) ||
    typeof token.access_token !== "string" || token.access_token.length === 0 ||
    typeof token.expires_in !== "number" || !Number.isFinite(token.expires_in) || token.expires_in <= 0
  ) {
    return respond(502, { error: "Oura authorization failed. Check the app configuration and try again." });
  }

  return respond(200, {
    access_token: token.access_token,
    expires_in: token.expires_in,
  });
});
