import { requireAuth } from "../../js/auth.js";
import { wireLogout } from "../../js/logout.js";
import { invokeFunction, supabase } from "../../js/supabase.js";
import { $, esc, fmtDate, toast, confirmBox, busy } from "../../js/utils.js";
import { parseScriptureBulk, parseScripturePdfPageText } from "./scripture-import.js";
import { youtubeEmbedUrl } from "../../js/live-stream.js";
import { getDocument, GlobalWorkerOptions } from "pdfjs-dist/legacy/build/pdf.mjs";
import pdfWorker from "pdfjs-dist/legacy/build/pdf.worker.min.mjs?url";

GlobalWorkerOptions.workerSrc = pdfWorker;

export async function guard() {
  const profile = await requireAuth("admin", "login.html", "../home.html");
  if (!profile) return null;
  $(".burger")?.addEventListener("click", () => $(".side").classList.toggle("open"));
  // On phones the menu slides over the page: tapping anywhere else closes it again.
  document.addEventListener("click", event => {
    if (!event.target.closest(".side, .burger")) $(".side")?.classList.remove("open");
  });
  wireLogout("login.html");
  void signupBadge();
  return profile;
}

/**
 * The scriptures an administrator uploaded. Verses that "Assign verses" copied from the Bible are kept out of the
 * Library. A database that has not had the latest update has no "origin" column; then everything is listed, so the
 * admin pages keep working until `npm run setup:db` is run.
 */
async function libraryScriptures(columns) {
  const build = filtered => {
    const query = supabase.from("scriptures").select(columns).order("created_at", { ascending: false });
    return filtered ? query.eq("origin", "library") : query;
  };
  const result = await build(true);
  if (result.error && (result.error.code === "42703" || /origin/.test(result.error.message || ""))) return build(false);
  return result;
}

async function activeLibraryCount() {
  const build = filtered => {
    const query = supabase.from("scriptures").select("id", { count: "exact", head: true }).eq("active", true);
    return filtered ? query.eq("origin", "library") : query;
  };
  const result = await build(true);
  if (result.error && (result.error.code === "42703" || /origin/.test(result.error.message || ""))) return build(false);
  return result;
}

const toolsMissing = error => ["PGRST202", "42883"].includes(error?.code) || /could not find the function|schema cache/i.test(error?.message || "");
const BIBLE_HELP = "In the project folder on your computer run <code>npm run bible:import</code>. It installs the database update, the Bible text (KJV, ASV, BSB) and the prayer topics, and is safe to repeat.";

// Shows how many new members are still waiting for their scripture next to the Signups link.
export async function signupBadge() {
  const link = $("#nav-signups");
  if (!link) return;
  try {
    const { data, error } = await supabase.rpc("admin_signup_summary");
    if (error) throw error;
    link.querySelector(".badge")?.remove();
    if (data.awaiting > 0) link.insertAdjacentHTML("beforeend", `<span class="badge">${data.awaiting}</span>`);
  } catch {
    // The badge is a convenience; ignore failures.
  }
}

export async function dashboard() {
  const adminProfile = await guard();
  if (!adminProfile) return;
  void wireLiveStreamSettings(adminProfile.user_id);

  try {
    const count = async query => {
      const { count: total, error } = await query;
      if (error) throw error;
      return total || 0;
    };
    const utcDayStart = new Date();
    utcDayStart.setUTCHours(0, 0, 0, 0);
    const [members, activeScriptures, deliveries, feedbackCount, summary, feedbackResult] = await Promise.all([
      count(supabase.from("profiles").select("user_id", { count: "exact", head: true }).eq("role", "member").eq("registration_status", "APPROVED")),
      count(activeLibraryCount()),
      count(supabase.from("deliveries").select("id", { count: "exact", head: true }).gte("delivered_at", utcDayStart.toISOString())),
      count(supabase.from("feedback").select("id", { count: "exact", head: true })),
      supabase.rpc("admin_signup_summary"),
      supabase.from("feedback").select("message,created_at,deliveries(scriptures(reference))").order("created_at", { ascending: false }).limit(15),
    ]);
    if (summary.error) throw summary.error;
    if (feedbackResult.error) throw feedbackResult.error;
    const counts = [members, activeScriptures, deliveries, feedbackCount, summary.data.awaiting];
    const feedback = feedbackResult.data.map(item => ({ ...item, reference: item.deliveries?.scriptures?.reference || "Scripture" }));
    counts.forEach((count, index) => { $("#s" + (index + 1)).textContent = count; });
    $("#fb").innerHTML = feedback.length
      ? feedback.map(item => `<div class="item"><div>${esc(item.message)}<small>${esc(item.reference)} · ${fmtDate(item.created_at)}</small></div></div>`).join("")
      : `<div class="empty">No feedback yet.</div>`;
  } catch (error) {
    $("#fb").innerHTML = `<div class="empty">Could not load dashboard information.</div>`;
    toast(error.message, "error");
  }

  async function wireLiveStreamSettings(adminId) {
    const form = $("#live-stream-form");
    if (!form) return;
    const title = $("#live-title");
    const url = $("#live-url");
    const active = $("#live-active");
    const status = $("#live-stream-status");

    try {
      const { data, error } = await supabase.from("live_stream_settings")
        .select("title,youtube_url,is_live").eq("singleton", true).maybeSingle();
      if (error) throw error;
      if (data) {
        title.value = data.title;
        url.value = data.youtube_url;
        active.checked = data.is_live;
      }
      status.textContent = data?.is_live ? "Live stream is currently visible to members." : "Stream is hidden from members.";
    } catch (error) {
      status.textContent = `Could not load live stream settings: ${error.message}. Run the updated sql/setup_project.sql first.`;
    }

    form.addEventListener("submit", async event => {
      event.preventDefault();
      const embedUrl = youtubeEmbedUrl(url.value);
      if (!embedUrl) return toast("Enter a valid HTTPS YouTube Live, watch, or youtu.be link.", "error");
      const button = form.querySelector('button[type="submit"]');
      busy(button, true, "Saving…");
      try {
        const { error } = await supabase.from("live_stream_settings").upsert({
          singleton: true,
          title: title.value.trim(),
          youtube_url: url.value.trim(),
          is_live: active.checked,
          updated_at: new Date().toISOString(),
          updated_by: adminId,
        }, { onConflict: "singleton" });
        if (error) throw error;
        status.textContent = active.checked ? "Live stream is now visible to members on Home." : "Stream saved and hidden from members.";
        toast("Live stream settings saved.", "success");
      } catch (error) {
        status.textContent = `Could not save live stream settings: ${error.message}`;
        toast(error.message, "error");
      } finally {
        busy(button, false);
      }
    });
  }

  const loadUsers = async () => {
    const list = $("#admin-user-list");
    list.innerHTML = `<div class="empty">Loading approved accounts…</div>`;
    try {
      const { data: allUsers, error } = await supabase.from("profiles").select("user_id,full_name,email,role,registration_status").order("full_name");
      if (error) throw error;
      const users = allUsers.filter(item => item.registration_status === "APPROVED");
      const adminCount = users.filter(item => item.role === "admin").length;
      $("#admin-role-count").textContent = `${adminCount} approved admin${adminCount === 1 ? "" : "s"} · ${users.length} approved account${users.length === 1 ? "" : "s"}`;
      list.innerHTML = users.length ? users.map(item => {
        const isAdmin = item.role === "admin";
        const isSelf = item.user_id === adminProfile.user_id;
        const action = isSelf && isAdmin
          ? `<span class="hint">You</span>`
          : `<button class="btn sm ${isAdmin ? "red" : "ghost"}" type="button" data-admin-role="${isAdmin ? "remove" : "add"}" data-user-id="${esc(item.user_id)}">${isAdmin ? "Remove admin" : "Make admin"}</button>`;
        return `<div class="item"><div><b>${esc(item.full_name || item.email || "Unnamed account")}</b><small>${esc(item.email || "")} · ${isAdmin ? "Admin" : "Member"}</small></div>${action}</div>`;
      }).join("") : `<div class="empty">No approved accounts found.</div>`;
    } catch (error) {
      list.innerHTML = `<div class="empty">Could not load approved accounts.</div>`;
      toast(error.message, "error");
    }
  };

  $("#admin-user-list").addEventListener("click", async event => {
    const button = event.target.closest("[data-admin-role]");
    if (!button) return;
    const makeAdmin = button.dataset.adminRole === "add";
    if (!(await confirmBox(`Are you sure you want to ${makeAdmin ? "grant" : "remove"} admin access ${makeAdmin ? "to" : "from"} this account?`))) return;
    button.disabled = true;
    try {
      const { error } = await supabase.rpc("manage_admin_role", { target_user_id: button.dataset.userId, make_admin: makeAdmin });
      if (error) throw error;
      toast(makeAdmin ? "Admin access granted" : "Admin access removed", "success");
      await loadUsers();
    } catch (error) {
      button.disabled = false;
      toast(error.message, "error");
    }
  });
  await loadUsers();

  $("#invite-member")?.addEventListener("submit", async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const button = form.querySelector('button[type="submit"]');
    button.disabled = true;
    try {
      const { message } = await invokeFunction("invite-member", {
          full_name: $("#invite-name").value.trim(),
          email: $("#invite-email").value.trim(),
          nationality: $("#invite-nationality").value.trim(),
          occupation: $("#invite-occupation").value.trim(),
      });
      form.reset();
      toast(message || "Invitation sent.", "success");
    } catch (error) {
      toast(error.message, "error");
    } finally {
      button.disabled = false;
    }
  });

  const accountForm = $("#wire-account-form");
  if (!accountForm) return;
  const accountFields = {
    currency: $("#wire-currency"),
    beneficiary_name: $("#wire-beneficiary"),
    bank_name: $("#wire-bank"),
    account_number: $("#wire-account-number"),
    iban: $("#wire-iban"),
    swift_bic: $("#wire-swift"),
    routing_number: $("#wire-routing"),
    bank_address: $("#wire-address"),
    payment_instructions: $("#wire-instructions"),
  };

  const loadBankAccounts = async () => {
    try {
      const { data: accounts, error } = await supabase.from("donation_bank_accounts").select("*").order("currency");
      if (error) throw error;
      $("#wire-account-list").innerHTML = accounts.length
        ? accounts.map(account => `<div class="item"><div><b>${esc(account.currency)} · ${esc(account.bank_name)}</b><small>${esc(account.beneficiary_name)} · ${account.is_active ? "Shown to donors" : "Hidden"}</small></div><button class="btn sm ghost" type="button" data-wire-edit="${esc(account.currency)}">Edit</button></div>`).join("")
        : `<div class="empty">No foreign-currency accounts configured.</div>`;
      $("#wire-account-list").onclick = event => {
        const currency = event.target.closest("[data-wire-edit]")?.dataset.wireEdit;
        const account = accounts.find(item => item.currency === currency);
        if (!account) return;
        Object.entries(accountFields).forEach(([key, field]) => { field.value = account[key] || ""; });
        $("#wire-active").checked = Boolean(account.is_active);
        accountForm.scrollIntoView({ behavior: "smooth", block: "center" });
      };
    } catch (error) {
      toast(error.message, "error");
    }
  };

  accountForm.addEventListener("submit", async event => {
    event.preventDefault();
    const submit = accountForm.querySelector('button[type="submit"]');
    submit.disabled = true;
    const row = Object.fromEntries(Object.entries(accountFields).map(([key, field]) => [key, field.value.trim() || null]));
    row.is_active = $("#wire-active").checked;
    try {
      const { error } = await supabase.from("donation_bank_accounts").upsert(row, { onConflict: "currency" });
      if (error) throw error;
      toast("Bank instructions saved", "success");
      accountForm.reset();
      $("#wire-active").checked = true;
      await loadBankAccounts();
    } catch (error) {
      toast(error.message, "error");
    } finally {
      submit.disabled = false;
    }
  });

  const loadWireTransfers = async () => {
    try {
      const { transfers } = await invokeFunction("admin-review-wires", { action: "list" });
      $("#wire-transfer-list").innerHTML = transfers.length
        ? transfers.map(item => `<div class="item wire-transfer"><div><b>${esc(item.donor_name || "Donor")} · ${esc(item.currency)} ${(item.amount_minor / 100).toFixed(2)}</b><small>${esc(item.donor_email)} · Ref ${esc(item.transfer_reference)} · ${fmtDate(item.created_at)}</small><small>Donation ${esc(item.reference)}</small></div><button class="btn sm" type="button" data-wire-review="confirm" data-id="${esc(item.id)}">Confirm received</button><button class="btn sm red" type="button" data-wire-review="reject" data-id="${esc(item.id)}">Reject</button></div>`).join("")
        : `<div class="empty">No transfers awaiting review.</div>`;
    } catch (error) {
      $("#wire-transfer-list").innerHTML = `<div class="empty">Could not load pending transfers.</div>`;
      toast(error.message, "error");
    }
  };

  $("#wire-transfer-list").onclick = async event => {
    const button = event.target.closest("[data-wire-review]");
    if (!button) return;
    const confirm = button.dataset.wireReview === "confirm";
    if (!(await confirmBox(confirm ? "Confirm that this bank transfer has arrived in your account?" : "Reject this reported bank transfer?"))) return;
    button.disabled = true;
    try {
      await invokeFunction("admin-review-wires", { action: button.dataset.wireReview, id: button.dataset.id });
      toast(confirm ? "Donation confirmed" : "Transfer rejected", "success");
      await loadWireTransfers();
    } catch (error) {
      button.disabled = false;
      toast(error.message, "error");
    }
  };

  await Promise.all([loadBankAccounts(), loadWireTransfers()]);
}

/**
 * "Add a passage from the Bible" on the Scriptures page: finds the text of a reference such as John 3:16 in the Bible
 * installed in the database and copies it into the Upload form, so nothing has to be retyped.
 */
async function wireBibleLookup() {
  const form = $("#lookup");
  if (!form) return;
  const help = $("#lookup-help");
  const output = $("#lookup-result");
  let ready = [];
  try {
    const { data, error } = await supabase.rpc("admin_bible_status");
    if (error) throw error;
    ready = (data.versions || []).filter(version => version.ready);
  } catch (error) {
    if (!toolsMissing(error)) console.warn("Could not check the installed Bible versions.", error);
  }
  if (!ready.length) {
    help.hidden = false;
    help.innerHTML = `The Bible text is not installed yet. ${BIBLE_HELP}`;
    form.querySelectorAll("input,select,button").forEach(control => { control.disabled = true; });
    return;
  }
  $("#lookup-version").innerHTML = ready.map(version => `<option value="${esc(version.code)}">${esc(version.code)}</option>`).join("");

  form.addEventListener("submit", async event => {
    event.preventDefault();
    const reference = $("#lookup-ref").value.trim();
    if (!reference) return toast("Type a reference such as John 3:16.", "error");
    const button = form.querySelector("button");
    busy(button, true, "Looking up…");
    try {
      const { data, error } = await supabase.rpc("admin_bible_passage", { reference_text: reference, version_code: $("#lookup-version").value });
      if (error) throw error;
      const label = `${data.reference} (${data.version})`;
      output.innerHTML = `<div class="result"><b>${esc(label)}</b><q>${esc(data.body)}</q><div style="margin-top:10px"><button class="btn sm" type="button" id="lookup-use">Use this text</button></div></div>`;
      $("#lookup-use").onclick = () => {
        $("#ref").value = label;
        $("#body").value = data.body;
        $("#bulk").value = "";
        toast("Copied into the Upload form", "success");
        $("#upload-panel").scrollIntoView({ behavior: "smooth", block: "start" });
      };
    } catch (error) {
      output.innerHTML = "";
      toast(toolsMissing(error) ? "The Bible tools are not in your database yet. Run npm run bible:import." : error.message, "error");
    } finally {
      busy(button, false);
    }
  });
}

export async function scriptures() {
  if (!(await guard())) return;

  const selectedForDistribution = new Set();
  const selectedForBroadcast = new Set();
  const updateDistributionControls = () => {
    const count = selectedForDistribution.size;
    $("#distribute-scriptures").disabled = count === 0;
    $("#distribution-count").textContent = count
      ? `${plural(count, "scripture")} selected.`
      : "No scriptures selected.";
  };

  const loadBroadcast = async () => {
    const { data: broadcast, error } = await supabase.from("scripture_broadcast").select("scripture_id,broadcast_at,scriptures(reference)").eq("singleton", true).maybeSingle();
    if (error) throw error;
    const { data: items, error: itemsError } = await supabase.from("scripture_broadcast_items").select("position,scriptures(reference)").eq("singleton", true).order("position");
    if (itemsError && itemsError.code !== "42P01") throw itemsError;
    const references = (items || []).map(item => item.scriptures?.reference).filter(Boolean);
    $("#current-broadcast").textContent = references.length
      ? `Current broadcast: ${references.join(" · ")} · ${fmtDate(broadcast?.broadcast_at)}`
      : broadcast?.scripture_id
        ? `Current broadcast: ${broadcast.scriptures?.reference || "Scripture"} · ${fmtDate(broadcast.broadcast_at)}`
        : "No scripture has been broadcast yet.";
    return broadcast?.scripture_id || null;
  };

  const load = async () => {
    try {
      const currentBroadcastId = await loadBroadcast();
      const { data, error } = await libraryScriptures("id,reference,body,note,active,created_at,delivery_count:deliveries(count)");
      if (error) throw error;
      const rows = data.map(item => ({ ...item, deliveries_count: item.delivery_count?.[0]?.count || 0 }));
      for (const id of [...selectedForDistribution]) {
        const scripture = rows.find(item => item.id === id);
        if (!scripture || !scripture.active || scripture.deliveries_count > 0 || scripture.id === currentBroadcastId) selectedForDistribution.delete(id);
      }
      const broadcastRows = rows.filter(item => item.active);
      const broadcastSearch = ($("#broadcast-search")?.value || "").trim().toLowerCase();
      const shownBroadcastRows = broadcastRows.filter(item =>
        !broadcastSearch || `${item.reference} ${item.body}`.toLowerCase().includes(broadcastSearch),
      );
      $("#broadcast-scriptures").innerHTML = shownBroadcastRows.length
        ? shownBroadcastRows.map(item => `<label class="item signup"><input type="checkbox" data-broadcast="${esc(item.id)}" ${selectedForBroadcast.has(item.id) ? "checked" : ""}><div><b>${esc(item.reference)}</b><small>${esc(item.body.slice(0, 140))}</small></div></label>`).join("")
        : `<div class="empty">No active scriptures match.</div>`;
      $("#broadcast-button").disabled = selectedForBroadcast.size === 0;
      $("#list").innerHTML = rows.length ? rows.map(item => {
        const currentBroadcast = item.id === currentBroadcastId;
        const used = item.deliveries_count > 0 || currentBroadcast;
        const sentLabel = used
          ? currentBroadcast && !item.deliveries_count
            ? "Current broadcast · unavailable for individual assignment"
            : `Already sent · ${plural(item.deliveries_count, "delivery")}`
          : item.active ? "Not sent yet" : "Paused";
        return `<div class="item library-scripture${used ? " scripture-used" : ""}">
          <label class="scripture-choice"><input type="checkbox" data-distribute="${esc(item.id)}" aria-label="Select ${esc(item.reference)} for one-time assignment" ${selectedForDistribution.has(item.id) ? "checked" : ""} ${used || !item.active ? "disabled" : ""}></label>
          <div><b>${esc(item.reference)}</b><small>${esc(item.body.slice(0, 90))} · ${esc(sentLabel)}</small></div>
          <button class="btn sm ghost" type="button" data-t="${esc(item.id)}" data-a="${Boolean(item.active)}">${item.active ? "Pause" : "Resume"}</button>
          <button class="btn sm red" type="button" data-d="${esc(item.id)}">Delete</button>
        </div>`;
      }).join("") : `<div class="empty">No scriptures uploaded yet.</div>`;
      updateDistributionControls();
    } catch (error) {
      toast(error.message, "error");
    }
  };

  $("#list").addEventListener("change", event => {
    const checkbox = event.target.closest("[data-distribute]");
    if (!checkbox) return;
    if (checkbox.checked) selectedForDistribution.add(checkbox.dataset.distribute);
    else selectedForDistribution.delete(checkbox.dataset.distribute);
    updateDistributionControls();
  });

  $("#distribute-scriptures").addEventListener("click", async event => {
    const button = event.currentTarget;
    const scriptureIds = [...selectedForDistribution];
    if (!scriptureIds.length || button.disabled) return;
    if (!(await confirmBox(
      `Assign the ${plural(scriptureIds.length, "selected scripture")} to different randomly chosen approved members? Each scripture can only be sent once, and it replaces that member's current scripture.`,
    ))) return;

    busy(button, true, "Assigning…");
    try {
      const { data, error } = await supabase.rpc("admin_distribute_scriptures", {
        p_scripture_ids: scriptureIds,
      });
      if (error) throw error;

      const assigned = Number(data?.assigned) || 0;
      const available = Number(data?.available) || 0;
      const members = Number(data?.members) || 0;
      const notes = [];
      if (available < scriptureIds.length) notes.push(`${scriptureIds.length - available} already-sent or unavailable scripture${scriptureIds.length - available === 1 ? " was" : "s were"} skipped`);
      if (assigned < available) notes.push(`${available - assigned} scripture${available - assigned === 1 ? " was" : "s were"} left unused because there were fewer approved members`);
      $("#distribution-result").textContent = assigned
        ? `Assigned ${plural(assigned, "scripture")} to ${plural(assigned, "member")}.${notes.length ? ` ${notes.join(". ")}.` : ""}`
        : members === 0
          ? "No approved members are available to receive scriptures."
          : "No unused selected scriptures were available.";
      if (assigned) toast(`Assigned ${plural(assigned, "scripture")} to different members`, "success");
      else toast($("#distribution-result").textContent, "error");
      selectedForDistribution.clear();
      await load();
    } catch (error) {
      toast(toolsMissing(error)
        ? "Your database needs the latest update. Run npm run setup:db."
        : error.message, "error");
    } finally {
      busy(button, false);
      updateDistributionControls();
    }
  });

  $("#broadcast-search").addEventListener("input", () => { void load(); });
  $("#broadcast-scriptures").addEventListener("change", event => {
    const checkbox = event.target.closest("[data-broadcast]");
    if (!checkbox) return;
    if (checkbox.checked) selectedForBroadcast.add(checkbox.dataset.broadcast);
    else selectedForBroadcast.delete(checkbox.dataset.broadcast);
    $("#broadcast-button").disabled = selectedForBroadcast.size === 0;
  });

  $("#broadcast").onsubmit = async event => {
    event.preventDefault();
    if (!selectedForBroadcast.size) return toast("Choose at least one scripture to broadcast.", "error");
    const audience = $("#broadcast-audience").value;
    if (!(await confirmBox(`Broadcast ${plural(selectedForBroadcast.size, "selected scripture")} to ${audience === "all" ? "all approved members" : "members awaiting a scripture"}?`))) return;
    busy($("#broadcast-button"), true, "Broadcasting…");
    try {
      const { data, error } = await supabase.rpc("admin_broadcast_scriptures", {
        p_scripture_ids: [...selectedForBroadcast],
        p_audience: audience,
      });
      if (error) throw error;
      toast(`${plural(data.broadcast, "scripture")} broadcast to ${plural(data.members, "member")}`, "success");
      selectedForBroadcast.clear();
      await load();
      event.target.reset();
    } catch (error) {
      toast(error.message, "error");
    } finally {
      busy($("#broadcast-button"), false);
    }
  };

  $("#pdf-file").onchange = async event => {
    const file = event.target.files?.[0];
    if (!file) return;
    const status = $("#pdf-status");
    status.textContent = `Reading ${file.name}…`;
    try {
      const pdf = await getDocument({ data: new Uint8Array(await file.arrayBuffer()) }).promise;
      const rows = [];
      const seen = new Set();
      for (let pageNumber = 1; pageNumber <= pdf.numPages; pageNumber += 1) {
        const page = await pdf.getPage(pageNumber);
        const content = await page.getTextContent();
        const text = content.items.map(item => item.str).join(" ");
        const row = parseScripturePdfPageText(text);
        if (!row) continue;
        const key = `${row.reference.toLowerCase()}|${row.body.toLowerCase()}`;
        if (seen.has(key)) continue;
        seen.add(key);
        rows.push(row);
      }
      if (!rows.length) {
        status.textContent = "No scripture/reference pairs were found in this PDF.";
        return toast("The PDF did not contain recognizable Bible scripture slides.", "error");
      }
      $("#bulk").value = rows.map(row => `${row.reference} | ${row.body}`).join("\n");
      $("#ref").value = "";
      $("#body").value = "";
      $("#note").value = "";
      status.textContent = `Found ${plural(rows.length, "scripture")} from ${file.name}. Review the preview, then press Upload.`;
      $("#bulk").scrollIntoView({ behavior: "smooth", block: "center" });
    } catch (error) {
      status.textContent = "";
      toast(error.message || "Could not read this PDF.", "error");
    }
  };

  $("#add").onsubmit = async event => {
    event.preventDefault();
    const rows = $("#bulk").value.trim()
      ? parseScriptureBulk($("#bulk").value)
      : [{ reference: $("#ref").value.trim(), body: $("#body").value.trim(), note: $("#note").value.trim() || null }];
    if (!rows.length || rows.some(row => !row.reference || !row.body)) return toast("Every scripture needs a reference and text.", "error");
    try {
      const { error } = await supabase.from("scriptures").insert(rows);
      if (error) throw error;
      toast(rows.length + " uploaded", "success");
      event.target.reset();
      await load();
    } catch (error) {
      toast(error.message, "error");
    }
  };

  $("#list").onclick = async event => {
    const data = event.target.closest("button")?.dataset;
    if (!data) return;
    if (data.d && !(await confirmBox("Delete this scripture?"))) return;
    try {
      if (data.t) {
        const { error } = await supabase.from("scriptures").update({ active: data.a !== "true" }).eq("id", data.t);
        if (error) throw error;
      } else if (data.d) {
        const { error } = await supabase.from("scriptures").delete().eq("id", data.d);
        if (error) throw error;
      }
      else return;
      await load();
    } catch (error) {
      toast(error.message, "error");
    }
  };

  void wireBibleLookup();
  await load();
}

export async function signups() {
  if (!(await guard())) return;

  let filter = "awaiting";
  let rows = [];
  let busyNow = false;
  const selected = new Set();

  const channelLabel = row => row.delivery_channel === "phone" ? "Phone (SMS)" : "Email";
  const destination = row => row.delivery_channel === "phone" ? (row.phone || "No phone number") : row.email;
  const status = row => {
    const unconfirmed = row.confirmed === false
      ? `<span class="pill warn" title="This person has not confirmed their email or phone yet">Unconfirmed</span>`
      : "";
    if (row.has_sent) return `${unconfirmed}<span class="pill ok">Sent</span>`;
    if (row.last_status === "failed") return `${unconfirmed}<span class="pill bad">Failed</span><small>${esc(row.last_error || "Could not send.")}</small>`;
    return `${unconfirmed}<span class="pill new">New</span>`;
  };

  const render = () => {
    $("#list").innerHTML = rows.length
      ? rows.map(row => `<div class="item signup"><input type="checkbox" data-pick="${esc(row.user_id)}" aria-label="Select ${esc(row.full_name)}" ${selected.has(row.user_id) ? "checked" : ""}><div><b>${esc(row.full_name)}</b><small>${esc(channelLabel(row))} · ${esc(destination(row))}</small><small>${[row.nationality, row.occupation].filter(Boolean).map(esc).join(" · ")}${row.nationality || row.occupation ? " · " : ""}Joined ${fmtDate(row.created_at)}</small></div><div style="flex:none;text-align:right">${status(row)}</div><button class="btn sm" type="button" data-send="${esc(row.user_id)}">${row.has_sent ? "Resend" : "Send"}</button></div>`).join("")
      : `<div class="empty">${filter === "awaiting" ? "No new members are waiting for a scripture." : "No members yet."}</div>`;
    $("#send-selected").textContent = selected.size ? `Send to selected (${selected.size})` : "Send to selected";
    $("#send-selected").disabled = !selected.size || busyNow;
    document.querySelectorAll("[data-filter]").forEach(button => button.classList.toggle("on", button.dataset.filter === filter));
  };

  const load = async () => {
    try {
      const { data, error } = await supabase.rpc("admin_signups", { only_awaiting: filter === "awaiting" });
      if (error) throw error;
      rows = data.signups;
      for (const id of [...selected]) if (!rows.some(row => row.user_id === id)) selected.delete(id);
      $("#s-awaiting").textContent = data.awaiting;
      $("#s-total").textContent = data.total;
      render();
      void signupBadge();
    } catch (error) {
      $("#list").innerHTML = `<div class="empty">Could not load signups.</div>`;
      toast(error.message, "error");
    }
  };

  const loadScriptures = async () => {
    try {
      const [scripturesResult, broadcastResult] = await Promise.all([
        libraryScriptures("id,reference,active"),
        supabase.from("scripture_broadcast").select("scripture_id,scriptures(reference)").eq("singleton", true).maybeSingle(),
      ]);
      if (scripturesResult.error) throw scripturesResult.error;
      if (broadcastResult.error) throw broadcastResult.error;
      const all = scripturesResult.data;
      const broadcast = broadcastResult.data || {};
      $("#scripture").innerHTML = `<option value="">${broadcast.scripture_id ? `Current broadcast: ${esc(broadcast.scriptures?.reference || "Scripture")}` : "No broadcast yet — choose a scripture"}</option>` +
        all.filter(item => item.active).map(item => `<option value="${esc(item.id)}">${esc(item.reference)}</option>`).join("");
    } catch (error) {
      toast(error.message, "error");
    }
  };

  const sendTo = async ids => {
    if (busyNow || !ids.length) return;
    busyNow = true;
    render();
    let sent = 0;
    const failures = [];
    try {
      for (let i = 0; i < ids.length; i += 25) {
        const { results } = await invokeFunction("send-scriptures", {
          user_ids: ids.slice(i, i + 25),
          scripture_id: $("#scripture").value || undefined,
        });
        for (const result of results) {
          if (result.ok) { sent++; selected.delete(result.user_id); }
          else failures.push(result.error);
        }
      }
    } catch (error) {
      toast(error.message, "error");
    }
    busyNow = false;
    if (sent) toast(`Scripture sent to ${sent} member${sent === 1 ? "" : "s"}`, "success");
    if (failures.length) toast(`${failures.length} could not be sent: ${failures[0]}`, "error");
    await load();
  };

  $("#list").addEventListener("change", event => {
    const id = event.target.dataset.pick;
    if (!id) return;
    if (event.target.checked) selected.add(id); else selected.delete(id);
    render();
  });
  $("#list").addEventListener("click", async event => {
    const id = event.target.closest("[data-send]")?.dataset.send;
    if (!id) return;
    const row = rows.find(item => item.user_id === id);
    if (row?.has_sent && !(await confirmBox(`${row.full_name} already received a scripture. Send another?`))) return;
    await sendTo([id]);
  });
  $("#send-selected").addEventListener("click", async () => {
    const ids = [...selected];
    if (!(await confirmBox(`Send the scripture to ${ids.length} member${ids.length === 1 ? "" : "s"} by their chosen email or phone?`))) return;
    await sendTo(ids);
  });
  $("#select-all").addEventListener("click", () => {
    const all = rows.every(row => selected.has(row.user_id));
    rows.forEach(row => all ? selected.delete(row.user_id) : selected.add(row.user_id));
    render();
  });
  document.querySelectorAll("[data-filter]").forEach(button => button.addEventListener("click", () => {
    filter = button.dataset.filter;
    selected.clear();
    load();
  }));

  await Promise.all([load(), loadScriptures()]);
  // Pick up new signups without a manual refresh.
  setInterval(() => { if (!busyNow && !document.hidden) load(); }, 30_000);
}

const fmtWhen = value => value
  ? new Date(value).toLocaleString(undefined, { day: "numeric", month: "short", hour: "numeric", minute: "2-digit" })
  : "";
const plural = (count, word) => `${count} ${word}${Number(count) === 1 ? "" : "s"}`;

/** Sends each member the verse they were just assigned. Members who share a verse are sent together (25 at a time). */
async function sendAssigned(assignments, onProgress) {
  const groups = new Map();
  for (const item of assignments) {
    if (!groups.has(item.scripture_id)) groups.set(item.scripture_id, []);
    groups.get(item.scripture_id).push(item.user_id);
  }
  const jobs = [];
  for (const [scriptureId, ids] of groups) {
    for (let i = 0; i < ids.length; i += 25) jobs.push({ scriptureId, ids: ids.slice(i, i + 25) });
  }
  let sent = 0;
  let finished = 0;
  const failures = [];
  const queue = [...jobs];
  const worker = async () => {
    for (let job = queue.shift(); job; job = queue.shift()) {
      try {
        const { results } = await invokeFunction("send-scriptures", { user_ids: job.ids, scripture_id: job.scriptureId });
        for (const result of results) {
          if (result.ok) sent += 1; else failures.push(result.error || "Could not send.");
        }
      } catch (error) {
        failures.push(error.message);
        job.ids.slice(1).forEach(() => failures.push(error.message));
      }
      finished += 1;
      onProgress?.(finished, jobs.length);
    }
  };
  await Promise.all(Array.from({ length: Math.min(4, jobs.length) }, worker));
  return { sent, failures };
}

export async function assign() {
  if (!(await guard())) return;

  const form = $("#assign-form");
  const output = $("#result");
  const state = { members: null, picked: new Set(), topics: [], working: false };

  const setReady = ready => {
    form.querySelectorAll("input,select,button").forEach(control => { control.disabled = !ready; });
  };
  const note = (kind, html) => {
    const box = $("#bible-status");
    box.hidden = false;
    box.className = kind ? `callout ${kind}` : "callout";
    box.innerHTML = html;
  };
  const cleanTopic = () => $("#topic").value.replace(/^[#\s]+/, "").trim();

  const renderRecent = rows => {
    $("#recent").innerHTML = rows.length
      ? rows.map(row => `<div class="item"><div><b>#${esc(String(row.topic || "verse").replace(/\s+/g, ""))}</b><small>${esc(plural(row.members, "member"))} · ${esc(fmtWhen(row.assigned_at))}</small></div></div>`).join("")
      : `<div class="empty">No verses have been assigned yet.</div>`;
  };

  const loadStatus = async () => {
    try {
      const { data, error } = await supabase.rpc("admin_bible_status");
      if (error) throw error;
      renderRecent(data.recent || []);
      const ready = (data.versions || []).filter(version => version.ready);
      state.topics = data.topics || [];
      if (!ready.length) {
        note("bad", `The Bible text is not installed yet. ${BIBLE_HELP}`);
        setReady(false);
        return false;
      }
      $("#version").innerHTML = `<option value="">${ready.length === 1 ? "The installed version" : `Random mix of all ${ready.length} versions`}</option>` +
        ready.map(version => `<option value="${esc(version.code)}">${esc(version.code)} · ${esc(version.name)}</option>`).join("");
      $("#chips").innerHTML = state.topics.map(topic => `<button class="chip" type="button" data-topic="${esc(topic.slug)}">#${esc(topic.slug)}</button>`).join("");
      $("#chips-hint").hidden = !state.topics.length;
      note("ok", `Bible text ready: ${ready.map(version => `${esc(version.code)} (${Number(version.verse_count).toLocaleString("en-US")} verses)`).join(", ")} · ${plural(state.topics.length, "prayer topic")}.`);
      setReady(true);
      return true;
    } catch (error) {
      note("bad", toolsMissing(error)
        ? `Your database has not been updated for this feature yet. ${BIBLE_HELP}`
        : `Could not check the Bible text: ${esc(error.message)}`);
      setReady(false);
      return false;
    }
  };

  // --- choosing members ------------------------------------------------------------------------------------
  const shownMembers = () => {
    const needle = $("#pick-search").value.trim().toLowerCase();
    return (state.members || []).filter(member => !needle || `${member.full_name || ""} ${member.email || ""} ${member.phone || ""}`.toLowerCase().includes(needle));
  };
  const showPickCount = () => {
    const count = state.picked.size;
    $("#pick-count").textContent = count ? `${plural(count, "member")} chosen.` : "No members chosen.";
  };
  const renderPicker = () => {
    const rows = shownMembers();
    $("#pick-list").innerHTML = rows.length
      ? rows.map(member => `<label class="item signup"><input type="checkbox" data-pick="${esc(member.user_id)}" ${state.picked.has(member.user_id) ? "checked" : ""}><div><b>${esc(member.full_name || member.email || "Member")}</b><small>${esc(member.email || member.phone || "")}</small></div></label>`).join("")
      : `<div class="empty">No approved members found.</div>`;
    showPickCount();
  };
  const loadMembers = async () => {
    if (state.members) return;
    try {
      const { data, error } = await supabase.from("profiles").select("user_id,full_name,email,phone")
        .eq("role", "member").eq("registration_status", "APPROVED").order("full_name").limit(1000);
      if (error) throw error;
      state.members = data;
    } catch (error) {
      $("#pick-list").innerHTML = `<div class="empty">Could not load members.</div>`;
      toast(error.message, "error");
      return;
    }
    renderPicker();
  };

  // --- the assignment itself -------------------------------------------------------------------------------
  const readForm = () => {
    const topic = cleanTopic();
    const audience = $("#audience").value;
    if (topic.replace(/[^a-z0-9]/gi, "").length < 3) throw new Error("Type a prayer topic such as #healing, #peace or #provision.");
    if (audience === "pick" && !state.picked.size) throw new Error("Choose at least one member, or change who receives verses.");
    return {
      topic,
      alsoSend: $("#also-send").checked,
      args: {
        topic_text: topic,
        target_users: audience === "pick" ? [...state.picked] : null,
        version_code: $("#version").value || null,
        audience: audience === "awaiting" ? "awaiting" : "all",
      },
    };
  };
  const callAssign = async (args, dryRun) => {
    const { data, error } = await supabase.rpc("admin_assign_topic_verses", { ...args, dry_run: dryRun });
    if (error) throw error;
    return data;
  };
  const setWorking = on => {
    state.working = on;
    busy($("#assign"), on, "Working…");
    $("#preview").disabled = on;
  };

  const renderNone = (data, topic) => {
    output.innerHTML = `<div class="result"><b>No verses matched #${esc(topic)}</b><small>${esc(data.message || "Try a word such as healing, peace, provision or protection.")}</small></div>`;
  };
  const renderPreview = (data, topic) => {
    const how = data.mode === "curated" ? "from the prepared prayer-topic list" : "found by searching the Bible text";
    const samples = data.samples || [];
    output.innerHTML = `<div class="result"><b>Preview for #${esc(topic)}</b>
      <small>${esc(plural(data.pool, "verse"))} to choose from, ${esc(how)} · ${esc(plural(data.members, "member"))} would receive one each · ${esc((data.versions || []).join(", "))}</small>
      <ul>${samples.map(item => `<li><b>${esc(item.reference)}</b><q>${esc(item.body)}</q></li>`).join("")}</ul>
      <small style="margin-top:8px">These are only examples. Each member gets a different random verse when you press Assign verses.</small></div>`;
  };

  $("#preview").addEventListener("click", async () => {
    if (state.working) return;
    let input;
    try { input = readForm(); } catch (error) { return toast(error.message, "error"); }
    busy($("#preview"), true, "Checking…");
    try {
      const data = await callAssign(input.args, true);
      if (data.mode === "none") renderNone(data, input.topic);
      else renderPreview(data, input.topic);
    } catch (error) {
      toast(error.message, "error");
    } finally {
      busy($("#preview"), false);
    }
  });

  form.addEventListener("submit", async event => {
    event.preventDefault();
    if (state.working) return;
    let input;
    try { input = readForm(); } catch (error) { return toast(error.message, "error"); }

    setWorking(true);
    try {
      const preview = await callAssign(input.args, true);
      if (preview.mode === "none") return renderNone(preview, input.topic);
      if (!preview.members) return toast("There are no members to assign verses to.", "error");

      const sentence = `Give ${plural(preview.members, "member")} a different random verse about #${input.topic}? It replaces the scripture they currently see${input.alsoSend ? ", and each verse is also sent by email or SMS" : ""}.`;
      if (!(await confirmBox(sentence))) return;

      const done = await callAssign(input.args, false);
      const assignments = done.assignments || [];
      const who = id => (state.members || []).find(member => member.user_id === id)?.full_name;
      const how = done.mode === "curated" ? "from the prepared prayer-topic list" : "found by searching the Bible text";
      const examples = assignments.slice(0, 5)
        .map(item => `<li><b>${esc(item.reference)}</b>${who(item.user_id) ? `<small>${esc(who(item.user_id))}</small>` : ""}</li>`).join("");
      output.innerHTML = `<div class="result"><b>✓ ${esc(plural(done.assigned, "member"))} now ${done.assigned === 1 ? "has" : "have"} a verse about #${esc(done.topic || input.topic)}</b>
        <small>${esc(plural(done.pool, "verse"))} to choose from, ${esc(how)}${done.skipped ? ` · ${esc(plural(done.skipped, "chosen account"))} skipped (not approved)` : ""}</small>
        <div id="send-note"></div>
        <ul>${examples}</ul>
        ${assignments.length > 5 ? `<small style="margin-top:6px">…and ${assignments.length - 5} more.</small>` : ""}
        <small style="margin-top:8px">Members see their verse the next time they open the app.</small></div>`;
      toast(`Verses assigned to ${plural(done.assigned, "member")}`, "success");

      if (input.alsoSend && assignments.length) {
        const noteBox = $("#send-note");
        noteBox.innerHTML = `<small>Sending by email and SMS…</small>`;
        const outcome = await sendAssigned(assignments, (finished, total) => { noteBox.innerHTML = `<small>Sending by email and SMS… ${finished}/${total}</small>`; });
        noteBox.innerHTML = `<small><b style="display:inline">${esc(plural(outcome.sent, "message"))} sent.</b>${outcome.failures.length ? ` ${esc(plural(outcome.failures.length, "could not be sent"))}: ${esc(outcome.failures[0])}` : ""}</small>`;
      }
      await loadStatus();
    } catch (error) {
      toast(toolsMissing(error) ? "Your database needs the latest update. Run npm run bible:import." : error.message, "error");
    } finally {
      setWorking(false);
    }
  });

  $("#topic").addEventListener("input", () => {
    const value = $("#topic").value;
    if (/^[#\s]/.test(value)) $("#topic").value = value.replace(/^[#\s]+/, "");
    document.querySelectorAll(".chip").forEach(chip => chip.classList.toggle("on", chip.dataset.topic === $("#topic").value.toLowerCase()));
  });
  $("#chips").addEventListener("click", event => {
    const chip = event.target.closest("[data-topic]");
    if (!chip) return;
    $("#topic").value = chip.dataset.topic;
    $("#topic").dispatchEvent(new Event("input"));
    output.innerHTML = "";
  });
  $("#audience").addEventListener("change", () => {
    const picking = $("#audience").value === "pick";
    $("#pick-box").hidden = !picking;
    if (picking) void loadMembers();
  });
  $("#pick-search").addEventListener("input", renderPicker);
  $("#pick-all").addEventListener("click", () => {
    const rows = shownMembers();
    const everyone = rows.length > 0 && rows.every(member => state.picked.has(member.user_id));
    rows.forEach(member => (everyone ? state.picked.delete(member.user_id) : state.picked.add(member.user_id)));
    renderPicker();
  });
  $("#pick-list").addEventListener("change", event => {
    const id = event.target.dataset.pick;
    if (!id) return;
    if (event.target.checked) state.picked.add(id); else state.picked.delete(id);
    showPickCount();
  });

  setReady(false);
  await loadStatus();
}

export async function assignUploaded() {
  if (!(await guard())) return;

  const state = {
    members: [],
    scriptures: [],
    pickedMembers: new Set(),
    pickedScriptures: new Set(),
  };

  const shownMembers = () => {
    const needle = $("#pick-search").value.trim().toLowerCase();
    return state.members.filter(member =>
      !needle || `${member.full_name || ""} ${member.email || ""} ${member.phone || ""}`.toLowerCase().includes(needle),
    );
  };
  const shownScriptures = () => {
    const needle = $("#scripture-search").value.trim().toLowerCase();
    return state.scriptures.filter(item =>
      !needle || `${item.reference} ${item.body}`.toLowerCase().includes(needle),
    );
  };

  const renderMembers = () => {
    const rows = shownMembers();
    $("#pick-list").innerHTML = rows.length
      ? rows.map(member => `<label class="item signup"><input type="checkbox" data-pick="${esc(member.user_id)}" ${state.pickedMembers.has(member.user_id) ? "checked" : ""}><div><b>${esc(member.full_name || member.email || "Member")}</b><small>${esc(member.email || member.phone || "")}</small></div></label>`).join("")
      : `<div class="empty">No approved members found.</div>`;
    $("#pick-count").textContent = state.pickedMembers.size
      ? `${plural(state.pickedMembers.size, "member")} chosen.`
      : "No members chosen.";
  };

  const renderScriptures = () => {
    const rows = shownScriptures();
    $("#scripture-list").innerHTML = rows.length
      ? rows.map(item => `<label class="item signup"><input type="checkbox" data-scripture="${esc(item.id)}" ${state.pickedScriptures.has(item.id) ? "checked" : ""}><div><b>${esc(item.reference)}</b><small>${esc(item.body.slice(0, 140))}</small></div></label>`).join("")
      : `<div class="empty">No matching scriptures found.</div>`;
    $("#scripture-count").textContent = state.pickedScriptures.size
      ? `${plural(state.pickedScriptures.size, "scripture")} selected.`
      : "No scriptures selected.";
  };

  try {
    const [membersResult, scripturesResult] = await Promise.all([
      supabase.from("profiles").select("user_id,full_name,email,phone")
        .eq("role", "member").eq("registration_status", "APPROVED").order("full_name").limit(1000),
      libraryScriptures("id,reference,body,active"),
    ]);
    if (membersResult.error) throw membersResult.error;
    if (scripturesResult.error) throw scripturesResult.error;
    state.members = membersResult.data || [];
    state.scriptures = (scripturesResult.data || []).filter(item => item.active);
    renderMembers();
    renderScriptures();
    $("#bible-status").textContent = `${plural(state.scriptures.length, "uploaded scripture")} available.`;
  } catch (error) {
    $("#bible-status").textContent = `Could not load the scripture library: ${error.message}`;
  }

  $("#audience").addEventListener("change", () => {
    const picking = $("#audience").value === "pick";
    $("#pick-box").hidden = !picking;
  });
  $("#pick-search").addEventListener("input", renderMembers);
  $("#scripture-search").addEventListener("input", renderScriptures);

  $("#pick-all").addEventListener("click", () => {
    const rows = shownMembers();
    const everyone = rows.length > 0 && rows.every(member => state.pickedMembers.has(member.user_id));
    rows.forEach(member => (everyone ? state.pickedMembers.delete(member.user_id) : state.pickedMembers.add(member.user_id)));
    renderMembers();
  });
  $("#pick-list").addEventListener("change", event => {
    const id = event.target.dataset.pick;
    if (!id) return;
    if (event.target.checked) state.pickedMembers.add(id);
    else state.pickedMembers.delete(id);
    renderMembers();
  });

  $("#scripture-select-all").addEventListener("click", () => {
    const rows = shownScriptures();
    const everyone = rows.length > 0 && rows.every(item => state.pickedScriptures.has(item.id));
    rows.forEach(item => (everyone ? state.pickedScriptures.delete(item.id) : state.pickedScriptures.add(item.id)));
    renderScriptures();
  });
  $("#scripture-list").addEventListener("change", event => {
    const id = event.target.dataset.scripture;
    if (!id) return;
    if (event.target.checked) state.pickedScriptures.add(id);
    else state.pickedScriptures.delete(id);
    renderScriptures();
  });

  $("#assign-form").addEventListener("submit", async event => {
    event.preventDefault();
    if (!state.pickedScriptures.size) return toast("Select at least one uploaded scripture.", "error");
    const audience = $("#audience").value;
    if (audience === "pick" && !state.pickedMembers.size) return toast("Choose at least one member.", "error");
    const targetUsers = audience === "pick" ? [...state.pickedMembers] : null;
    if (!(await confirmBox(`Assign ${plural(state.pickedScriptures.size, "selected scripture")} to ${audience === "all" ? "all approved members" : audience === "awaiting" ? "members awaiting a scripture" : plural(state.pickedMembers.size, "selected member")}?`))) return;

    const button = $("#assign");
    busy(button, true, "Assigning…");
    try {
      const { data, error } = await supabase.rpc("admin_assign_selected_scriptures", {
        p_scripture_ids: [...state.pickedScriptures],
        p_target_users: targetUsers,
        p_audience: audience,
      });
      if (error) throw error;
      $("#result").innerHTML = `<div class="result"><b>✓ ${esc(plural(data.members, "member"))} received ${esc(plural(data.scriptures, "scripture"))}</b><small>${esc(plural(data.assignments, "scripture delivery"))} created.</small></div>`;
      toast(`Assigned ${plural(data.members, "member")}`, "success");
      state.pickedScriptures.clear();
      renderScriptures();
    } catch (error) {
      toast(toolsMissing(error) ? "Your database needs the latest update. Run npm run setup:db." : error.message, "error");
    } finally {
      busy(button, false);
    }
  });

  try {
    const { data, error } = await supabase.rpc("admin_bible_status");
    if (!error) {
      $("#recent").innerHTML = (data.recent || []).length
        ? data.recent.map(row => `<div class="item"><div><b>${esc(row.topic ? `#${row.topic}` : "Selected scriptures")}</b><small>${esc(plural(row.members, "member"))} · ${esc(fmtWhen(row.assigned_at))}</small></div></div>`).join("")
        : `<div class="empty">No verses have been assigned yet.</div>`;
    }
  } catch {
    $("#recent").innerHTML = `<div class="empty">Recent assignments could not be loaded.</div>`;
  }
}
