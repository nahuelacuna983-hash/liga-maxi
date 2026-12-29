import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const baseCorsHeaders = { "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const allowedOrigins = new Set((Deno.env.get("APDB_ALLOWED_ORIGINS") || "").split(",").map((value) => value.trim()).filter(Boolean));
const corsHeadersFor = (request: Request) => {
  const origin = request.headers.get("Origin");
  return origin && allowedOrigins.has(origin) ? { ...baseCorsHeaders, "Access-Control-Allow-Origin": origin, Vary: "Origin" } : baseCorsHeaders;
};
const response = (request: Request, body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...corsHeadersFor(request), "Content-Type": "application/json" } });
const readKeyMap = (name: string) => {
  try {
    const raw = Deno.env.get(name);
    return raw ? JSON.parse(raw) as Record<string, string> : {};
  } catch {
    return {};
  }
};
const publishableKeys = readKeyMap("SUPABASE_PUBLISHABLE_KEYS");
const secretKeys = readKeyMap("SUPABASE_SECRET_KEYS");

Deno.serve(async (request) => {
  const origin = request.headers.get("Origin");
  if (origin && !allowedOrigins.has(origin)) return response(request, { error: "origin_not_allowed" }, 403);
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeadersFor(request) });
  if (request.method !== "POST") return response(request, { error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("Authorization") || "";
  if (!authorization.startsWith("Bearer ")) return response(request, { error: "authentication_required" }, 401);
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = publishableKeys.default || Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = secretKeys.default || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceRoleKey) return response(request, { error: "function_not_configured" }, 503);
  const userClient = createClient(url, anonKey, { global: { headers: { Authorization: authorization } } });
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) return response(request, { error: "authentication_required" }, 401);
  const adminClient = createClient(url, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: actor, error: actorError } = await adminClient.from("app_users").select("id, organizacion_id, role, active").eq("auth_user_id", userData.user.id).eq("active", true).in("role", ["asociacion", "admin_general"]).maybeSingle();
  if (actorError || !actor) return response(request, { error: "not_authorized" }, 403);
  const { data: management, error: managementError } = await adminClient.from("app_user_permissions").select("id").eq("user_id", actor.id).eq("organizacion_id", actor.organizacion_id).eq("can_manage_users", true).limit(1);
  if (managementError || !management?.length) return response(request, { error: "not_authorized" }, 403);
  const body = await request.json().catch(() => null);
  const email = typeof body?.email === "string" ? body.email.trim().toLowerCase() : "";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return response(request, { error: "invalid_email" }, 400);
  const requestOrigin = request.headers.get("Origin");
  let redirectTo: string | undefined;
  if (typeof body?.redirectTo === "string" && body.redirectTo.trim()) {
    try {
      const candidate = new URL(body.redirectTo);
      if (candidate.protocol !== "https:" || !requestOrigin || candidate.origin !== requestOrigin) {
        return response(request, { error: "invalid_redirect" }, 400);
      }
      redirectTo = candidate.toString();
    } catch {
      return response(request, { error: "invalid_redirect" }, 400);
    }
  }
  const { data: invited, error: inviteError } = await adminClient.auth.admin.inviteUserByEmail(email, redirectTo ? { redirectTo } : undefined);
  if (inviteError) return response(request, { error: "invite_failed" }, 400);
  return response(request, { auth_user_id: invited.user.id, email: invited.user.email });
});
