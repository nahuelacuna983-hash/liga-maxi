const { test, expect } = require("@playwright/test");

const isolatedUrl = process.env.APDB_ISOLATED_BROWSER_URL;
const anonKey = process.env.SUPABASE_ANON_KEY;
const credentialsFile = process.env.APDB_BROWSER_CREDENTIALS_FILE;

test.beforeEach(async ({ page }) => {
  if (!isolatedUrl || !anonKey || !credentialsFile) {
    throw new Error("APDB isolated browser requires the isolated URL, anon key and a temporary credentials file");
  }
  await page.addInitScript(({ url, key }) => {
    window.APDB_SUPABASE_URL = url;
    window.APDB_SUPABASE_ANON_KEY = key;
  }, { url: isolatedUrl, key: anonKey });
});

async function loginAssociation(page, credentials) {
  await page.locator("#tab-acceso").evaluate((element) => { element.hidden = false; element.removeAttribute("aria-hidden"); element.click(); });
  await page.locator("#auth-login").waitFor({ state: "visible", timeout: 10000 });
  await page.locator("#auth-email").fill(credentials.email);
  await page.locator("#auth-password").fill(credentials.password);
  await page.locator("#auth-login").click();
  await expect.poll(() => page.locator("#auth-status").innerText(), { timeout: 20000 }).toMatch(/Ingreso correcto|No se pudo ingresar|Autenticación requerida|Identidad revocada/);
  await expect(page.locator("#auth-status")).toContainText("Ingreso correcto");
  await page.locator("#tab-asociacion").click();
  await page.locator('.assoc-nav-btn[data-asociacion-panel="operacion"]').click();
}

async function savePendingPlayoffRows(page, phase) {
  console.log(`APDB_BROWSER_PLAYOFF_PHASE_START ${phase}`);
  while (true) {
    const pending = page.locator(`.assoc-playoff-row:has(.playoff-save-btn[data-fase="${phase}"])`).filter({ has: page.locator("input.playoff-puntos-local") });
    const rows = await pending.all();
    let target = null;
    for (const row of rows) {
      const localScore = await row.locator(".playoff-puntos-local").inputValue();
      const visitorScore = await row.locator(".playoff-puntos-visitante").inputValue();
      if (localScore === "" || visitorScore === "") { target = row; break; }
    }
    if (!target) {
      console.log(`APDB_BROWSER_PLAYOFF_PHASE_DONE ${phase}`);
      return;
    }
    const local = await target.locator(".playoff-local").inputValue();
    const visitor = await target.locator(".playoff-visitante").inputValue();
    expect(local).not.toMatch(/Ganador|Peor|Mejor/);
    expect(visitor).not.toMatch(/Ganador|Peor|Mejor/);
    await target.locator(".playoff-puntos-local").fill("80");
    await target.locator(".playoff-puntos-visitante").fill("70");
    const response = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_upsert_playoff_match") && item.request().method() === "POST");
    await target.locator(".playoff-save-btn").click();
    expect((await response).status()).toBe(200);
  }
}

async function clickLiveControl(page, selector, label) {
  const control = page.locator(selector);
  await control.waitFor({ state: "visible", timeout: 20000 });
  await expect(control).toBeEnabled({ timeout: 20000 });
  console.log(`APDB_BROWSER_CLICK ${label} options=${await page.locator(".assoc-playoff-row").count()}`);
  // The association panel can refresh after the category data settles. Resolve the
  // current node at click time so a stale Playwright handle cannot wait forever.
  await control.evaluate((element) => element.click());
}

async function completeVisualPlayoff(page, format, categoryName, credentials) {
  await loginAssociation(page, credentials);
  await page.locator("#asociacion-categoria").selectOption({ label: categoryName });
  await expect.poll(() => page.locator("#asociacion-categoria").inputValue(), { timeout: 20000 }).toBe(categoryName);
  await expect.poll(() => page.locator("#asociacion-playoffs").getAttribute("data-category-name"), { timeout: 20000 }).toBe(categoryName);
  await expect(page.locator('#asociacion-playoffs[data-category-render-state="ready"] .playoff-generate-btn')).toBeVisible({ timeout: 20000 });
  console.log(`APDB_BROWSER_PLAYOFF_PANEL ${JSON.stringify(await page.locator("#asociacion-playoffs").evaluate((panel) => ({ state: panel.dataset.categoryRenderState || "", category: panel.dataset.categoryName || "", buttons: panel.querySelectorAll(".playoff-generate-btn").length, rows: panel.querySelectorAll(".assoc-playoff-row").length, text: panel.innerText.slice(0, 180) })))}`);
  const generateResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_upsert_playoff_match") && item.request().method() === "POST");
  await clickLiveControl(page, ".playoff-generate-btn", `generate-top-${format}`);
  expect((await generateResponse).status()).toBe(200);
  await expect.poll(() => page.locator(".assoc-playoff-row").count(), { timeout: 20000 }).toBeGreaterThan(0);
  if (format === 4) {
    await expect(page.locator('.assoc-playoff-row .assoc-playoff-title span').filter({ hasText: /^semifinales(?:\s|$)/i })).toHaveCount(2);
    await expect(page.locator('.assoc-playoff-row .assoc-playoff-title span').filter({ hasText: /^final(?:\s|$)/i })).toHaveCount(1);
  }
  const firstPhase = format === 8 ? "cuartos" : format === 6 ? "repechaje" : "semifinales";
  await savePendingPlayoffRows(page, firstPhase);
  const phases = format === 8 ? ["cuartos", "semifinales", "final"] : format === 6 ? ["repechaje", "semifinales", "final"] : ["semifinales", "final"];
  for (const phase of phases) {
    if (phase !== firstPhase) {
      const advanceResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_upsert_playoff_match") && item.request().method() === "POST");
      console.log(`APDB_BROWSER_PLAYOFF_ADVANCE ${format} after=${phases[phases.indexOf(phase) - 1]}`);
      await page.locator(".playoff-advance-btn").click();
      expect((await advanceResponse).status()).toBe(200);
    }
    await savePendingPlayoffRows(page, phase);
  }
  const championStatus = page.locator(".playoff-operation-status");
  await expect(championStatus).toContainText("Campeon:", { timeout: 20000 });
  const champion = (await championStatus.innerText()).match(/Campe[oó]n:\s*(.+)/i)?.[1]?.trim();
  expect(champion).toBeTruthy();
  await expect(page.locator("#asociacion-status")).toContainText("Resultado guardado", { timeout: 20000 });
  await page.reload({ waitUntil: "domcontentloaded", timeout: 20000 });
  await loginAssociation(page, credentials);
  await page.locator("#asociacion-categoria").selectOption({ label: categoryName });
  await expect(page.locator(".assoc-playoff-row")).not.toHaveCount(0, { timeout: 20000 });
  await expect(page.locator(".playoff-operation-status")).toContainText(`Campeon: ${champion}`, { timeout: 20000 });
  console.log(`APDB_BROWSER_PLAYOFF_TOP${format}_RECOVERED true`);
}

test("index_online usa Supabase aislado y conserva la sesión autorizada", async ({ page }) => {
  test.setTimeout(60000);
  page.on("pageerror", (error) => console.log(`APDB_BROWSER_PAGE_ERROR ${error.message}`));
  page.on("console", (message) => console.log(`APDB_BROWSER_CONSOLE ${message.type()} ${message.text()}`));
  page.on("request", (request) => {
    if (request.url().includes("/auth/v1/token")) console.log(`APDB_BROWSER_AUTH_REQUEST ${request.method()} ${request.url()}`);
  });
  page.on("response", async (response) => {
    if (response.url().includes("/auth/v1/token")) console.log(`APDB_BROWSER_AUTH_RESPONSE ${response.status()}`);
  });
  page.on("requestfailed", (request) => console.log(`APDB_BROWSER_REQUEST_FAILED ${request.url()} ${request.failure()?.errorText || "unknown"}`));
  const response = await page.goto("/index_online.html?secureResults=1", { waitUntil: "domcontentloaded", timeout: 15000 });
  console.log(`APDB_BROWSER_PAGE_STATE status=${response?.status() || "none"} url=${page.url()} title=${await page.title()} html=${(await page.content()).length}`);
  await page.locator("#tab-acceso").evaluate((element) => { element.hidden = false; element.removeAttribute("aria-hidden"); element.click(); });
  await page.locator("#auth-login").waitFor({ state: "visible", timeout: 10000 });
  const credentials = require("node:fs").readFileSync(credentialsFile, "utf8");
  const credentialsData = JSON.parse(credentials);
  const { email, password } = credentialsData.association;
  await page.locator("#auth-email").fill(email);
  await page.locator("#auth-password").fill(password);
  await page.locator("#auth-login").click();
  await expect.poll(() => page.locator("#auth-status").innerText(), {
    timeout: 20000,
    message: "La autenticación no alcanzó un estado terminal"
  }).toMatch(/Ingreso correcto|No se pudo ingresar|Autenticación requerida|Identidad revocada/);
  const authStatus = await page.locator("#auth-status").innerText();
  console.log(`APDB_BROWSER_AUTH_STATUS ${authStatus}`);
  expect(authStatus).toContain("Ingreso correcto");
  await expect(page.locator("#auth-session-bar")).toContainText("Rol:");
  const originalTournamentId = await page.evaluate(() => estado.torneoActivo?.id);
  expect(originalTournamentId).toMatch(/^[0-9a-f-]{36}$/i);
  await page.locator("#tab-asociacion").click();
  await page.locator('.assoc-nav-btn[data-asociacion-panel="torneo"]').click();
  await page.locator("#admin-torneo-nombre").fill("Chromium Alta Administrativa");
  await page.locator("#admin-torneo-temporada").fill("2027");
  await page.locator("#admin-categoria-nombre").fill("Chromium Categoria Administrativa");
  await page.locator("#admin-equipos").fill("Chromium Equipo Norte\nChromium Equipo Sur\nChromium Equipo Este\nChromium Equipo Oeste");
  const onboardingResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_ensure_tournament_category_teams") && item.request().method() === "POST");
  await page.locator("#admin-alta-torneo").click();
  expect((await onboardingResponse).status()).toBe(200);
  await expect(page.locator("#admin-alta-status")).toContainText("Alta administrativa guardada.");
  await expect(page.locator("#admin-alta-resumen")).toContainText("Persistido:");
  await page.locator("#admin-delegado-categoria").selectOption({ index: 0 });
  await expect(page.locator("#admin-delegado-equipo option")).not.toHaveCount(0, { timeout: 20000 });
  await page.locator("#admin-delegado-auth-id").fill(credentialsData.delegate.authUserId);
  await page.locator("#admin-delegado-equipo").selectOption({ index: 0 });
  const scopeResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_set_delegate_scope") && item.request().method() === "POST");
  await page.locator("#admin-delegado-asignar").click();
  expect((await scopeResponse).status()).toBe(200);
  await expect(page.locator("#admin-delegado-status")).toContainText("Alcance asignado.");
  const permissionId = await page.locator("#admin-delegado-permission-id").inputValue();
  expect(permissionId).toMatch(/^[0-9a-f-]{36}$/i);
  const revokeResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_revoke_delegate_scope") && item.request().method() === "POST");
  await page.locator("#admin-delegado-revocar").click();
  expect((await revokeResponse).status()).toBe(200);
  await expect(page.locator("#admin-delegado-status")).toContainText("Alcance revocado correctamente.");
  console.log("APDB_BROWSER_ADMIN_ONBOARDING_ASSIGN_REVOKE_OK true");
  // Onboarding switches the current tournament by design. Restore the
  // pre-existing synthetic tournament before checking its sports fixture.
  // Reconciliation uses actual authenticated permissions and persisted ID.
  await page.evaluate(async (tournamentId) => {
    const permisos = await cargarPermisosUsuarioActual();
    await aplicarPermisosAutenticados(permisos, tournamentId);
  }, originalTournamentId);
  await expect.poll(() => page.evaluate(() => estado.torneoActivo?.id), {timeout:20000}).toBe(originalTournamentId);
  await page.locator("#tab-asociacion").click();
  await page.locator('.assoc-nav-btn[data-asociacion-panel="operacion"]').click();
  console.log(`APDB_BROWSER_ASSOCIATION_OPTIONS ${JSON.stringify(await page.locator("#asociacion-categoria option").allTextContents())}`);
  console.log(`APDB_BROWSER_PUBLIC_OPTIONS ${JSON.stringify(await page.locator("#publico-categoria option").allTextContents())}`);
  await expect(page.locator("#asociacion-categoria option")).not.toHaveCount(0, { timeout: 20000 });
  await page.locator("#asociacion-categoria").selectOption({ label: "Categoría sintética A" });
  await page.locator('.assoc-nav-btn[data-asociacion-panel="programacion"]').click();
  await expect.poll(() => page.locator(".programacion-row").count(), {
    timeout: 20000,
    message: "La programación no se reconstruyó para la categoría seleccionada"
  }).toBeGreaterThan(0);
  console.log(`APDB_BROWSER_SCHEDULE_ROWS ${JSON.stringify(await page.locator(".programacion-row").evaluateAll((rows) => rows.map((row) => row.dataset.partidoId)))}`);
  const matchId = await page.locator(".programacion-row").first().getAttribute("data-partido-id");
  console.log(`APDB_BROWSER_MATCH_ID ${matchId}`);
  expect(matchId).toMatch(/^[0-9a-f-]{36}$/i);
  const scheduleRow = page.locator(`.programacion-row[data-partido-id="${matchId}"]`);
  await expect.poll(() => page.locator(".programacion-row").evaluateAll((rows) => rows.map((row) => row.dataset.partidoId).filter(Boolean)), {
    timeout: 20000,
    message: `La programación no conservó el partido seleccionado ${matchId}`
  }).toContain(matchId);
  await expect(scheduleRow).toHaveCount(1, { timeout: 5000 });
  await scheduleRow.locator(".programacion-fecha").fill("2027-08-21");
  await scheduleRow.locator(".programacion-hora").fill("21:30");
  await scheduleRow.locator(".programacion-cancha").fill("Gimnasio Sintético");
  const scheduleResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_upsert_match_schedule") && item.request().method() === "POST");
  await scheduleRow.locator(".programacion-save-btn").click();
  expect((await scheduleResponse).status()).toBe(200);
  await expect(scheduleRow).toContainText("Listo para informar");
  console.log("APDB_BROWSER_SCHEDULE_PERSISTED true");
  await page.locator('.assoc-nav-btn[data-asociacion-panel="operacion"]').click();
  await expect(page.locator(`#asociacion-partido option[value="${matchId}"]`)).toHaveCount(1, { timeout: 20000 });
  await page.locator("#asociacion-partido").evaluate((select, id) => { select.value = id; }, matchId);
  await page.locator("#asociacion-puntos-local").fill("80");
  await page.locator("#asociacion-puntos-visitante").fill("70");
  page.once("dialog", (dialog) => dialog.accept());
  const saveResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_association_update_result") && item.request().method() === "POST");
  await page.locator("#asociacion-guardar").click();
  expect((await saveResponse).status()).toBe(200);
  await expect(page.locator("#asociacion-status")).toContainText("Corrección guardada correctamente.");
  await page.locator("#asociacion-partido").selectOption(matchId);
  await expect(page.locator("#asociacion-puntos-local")).toHaveValue("80");
  await expect(page.locator("#asociacion-puntos-visitante")).toHaveValue("70");
  console.log("APDB_BROWSER_ASSOCIATION_RESULT_PERSISTED true");
  await page.locator("#tab-acceso").evaluate((element) => { element.hidden = false; element.removeAttribute("aria-hidden"); element.click(); });
  await page.locator("#auth-logout").waitFor({ state: "visible", timeout: 10000 });
  await page.locator("#auth-logout").click();
  await expect(page.locator("#auth-status")).toContainText("Sesion cerrada.");
  await page.locator("#tab-acceso").evaluate((element) => { element.hidden = false; element.removeAttribute("aria-hidden"); element.click(); });
  await page.locator("#auth-login").waitFor({ state: "visible", timeout: 10000 });
  await page.locator("#auth-email").fill(credentialsData.delegate.email);
  await page.locator("#auth-password").fill(credentialsData.delegate.password);
  await page.locator("#auth-login").click();
  await expect.poll(() => page.locator("#auth-status").innerText(), {
    timeout: 20000,
    message: "El delegado no alcanzó un estado terminal de autenticación"
  }).toMatch(/Ingreso correcto|No se pudo ingresar|Autenticación requerida|Identidad revocada/);
  expect(await page.locator("#auth-status").innerText()).toContain("Ingreso correcto");
  await page.locator("#tab-delegados").click();
  await expect(page.locator("#delegado-categoria option")).not.toHaveCount(0, { timeout: 20000 });
  await page.locator("#delegado-categoria").selectOption({ label: "Categoría sintética A" });
  await expect(page.locator("#delegado-partido option")).not.toHaveCount(0, { timeout: 20000 });
  const delegateMatchId = "50000000-0000-0000-0000-000000000002";
  await expect(page.locator(`#delegado-partido option[value="${delegateMatchId}"]`)).toHaveCount(1, { timeout: 20000 });
  await page.locator("#delegado-partido").selectOption(delegateMatchId);
  await page.locator("#delegado-puntos-local").fill("75");
  await page.locator("#delegado-puntos-visitante").fill("68");
  page.once("dialog", (dialog) => dialog.accept());
  const delegateResponse = page.waitForResponse((item) => item.url().includes("/rest/v1/rpc/apdb_save_result") && item.request().method() === "POST");
  await page.locator("#delegado-guardar").click();
  const delegateHttpResponse = await delegateResponse;
  const delegateBody = await delegateHttpResponse.text();
  console.log(`APDB_BROWSER_DELEGATE_RESPONSE status=${delegateHttpResponse.status()} body=${delegateBody.slice(0, 240)}`);
  expect(delegateHttpResponse.status()).toBe(200);
  await expect(page.locator("#delegado-status")).toContainText("Resultado guardado correctamente.");
  console.log("APDB_BROWSER_DELEGATE_RESULT_PERSISTED true");
  await page.reload({ waitUntil: "domcontentloaded", timeout: 20000 });
  await page.locator("#tab-acceso").evaluate((element) => { element.hidden = false; element.removeAttribute("aria-hidden"); element.click(); });
  await page.locator("#auth-login").waitFor({ state: "visible", timeout: 10000 });
  await page.locator("#auth-email").fill(email);
  await page.locator("#auth-password").fill(password);
  await page.locator("#auth-login").click();
  await expect.poll(() => page.locator("#auth-status").innerText(), {
    timeout: 20000,
    message: "La autenticación posterior a la recarga no alcanzó un estado terminal"
  }).toMatch(/Ingreso correcto|No se pudo ingresar|Autenticación requerida|Identidad revocada/);
  const restoredStatus = await page.locator("#auth-status").innerText();
  console.log(`APDB_BROWSER_RESTORED_AUTH_STATUS ${restoredStatus}`);
  expect(restoredStatus).toContain("Ingreso correcto");
  await expect(page.locator("#auth-session-bar")).toContainText("Rol:", { timeout: 20000 });
  await page.locator("#tab-asociacion").click();
  await page.locator('.assoc-nav-btn[data-asociacion-panel="operacion"]').click();
  await expect(page.locator("#asociacion-categoria option")).not.toHaveCount(0, { timeout: 20000 });
  await page.locator("#asociacion-categoria").selectOption({ label: "Categoría sintética A" });
  await expect(page.locator("#asociacion-partido option").first()).toHaveCount(1, { timeout: 20000 });
  await page.locator("#asociacion-partido").selectOption(matchId);
  await expect(page.locator("#asociacion-puntos-local")).toHaveValue("80", { timeout: 20000 });
  await expect(page.locator("#asociacion-puntos-visitante")).toHaveValue("70", { timeout: 20000 });
  console.log("APDB_BROWSER_RESULT_RECOVERED_AFTER_RELOAD true");
  console.log("APDB_BROWSER_SESSION_REAUTHENTICATED_AFTER_RELOAD true");
});

async function runVisualPlayoffFormat(page, format) {
  const navigation = await page.goto("/index_online.html?secureResults=1", { waitUntil: "domcontentloaded", timeout: 20000 });
  expect(navigation?.status()).toBe(200);
  await expect(page.locator("#tab-acceso")).toHaveCount(1, { timeout: 10000 });
  const categories = JSON.parse(Buffer.from(process.env.APDB_BROWSER_PLAYOFF_CATEGORIES || "", "base64").toString("utf8"));
  const credentialsData = JSON.parse(require("node:fs").readFileSync(credentialsFile, "utf8"));
  const item = categories.find((candidate) => candidate.format === format);
  if (!item) throw new Error(`No existe categoría sintética Top ${format} para Chromium`);
  await completeVisualPlayoff(page, format, item.name, credentialsData.association);
}

test("index_online genera, avanza y recupera playoffs Top 4", async ({ page }) => {
  test.setTimeout(90000);
  await runVisualPlayoffFormat(page, 4);
});

test("index_online genera, avanza y recupera playoffs Top 6", async ({ page }) => {
  test.setTimeout(90000);
  await runVisualPlayoffFormat(page, 6);
});

test("index_online genera, avanza y recupera playoffs Top 8", async ({ page }) => {
  test.setTimeout(90000);
  await runVisualPlayoffFormat(page, 8);
});
