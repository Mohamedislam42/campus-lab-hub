const message = document.getElementById("message");
const token = document.getElementById("token");

function show(text) {
  message.textContent = text;
  message.hidden = false;
  message.scrollIntoView({ block: "nearest" });
}

async function call(url, options) {
  const res = await fetch(url, options);
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const d = data.detail;
    throw new Error(Array.isArray(d) ? d.map((e) => `${e.loc.at(-1)}: ${e.msg}`).join("; ") : d || `HTTP ${res.status}`);
  }
  return data;
}

if (token) {
  token.value = sessionStorage.getItem("staffToken") || "";
  token.addEventListener("input", () => sessionStorage.setItem("staffToken", token.value));
}

document.querySelectorAll("form.api").forEach((form) =>
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const { method, url, format, goto } = form.dataset;
    const headers = { "X-Staff-Token": token.value };
    let body = new FormData(form);
    if (format === "json") {
      headers["Content-Type"] = "application/json";
      body = JSON.stringify(Object.fromEntries(body));
    } else if (body.get("file")?.size === 0) {
      body.delete("file");
    }
    try {
      const data = await call(url, { method, headers, body });
      if (goto) location.href = goto + data.id;
      else location.reload();
    } catch (err) {
      show(err.message);
    }
  })
);

async function openCertificate(id, versionId) {
  try {
    const query = versionId ? `?version_id=${encodeURIComponent(versionId)}` : "";
    location.href = (await call(`/logs/${id}/certificate${query}`)).url;
  } catch (err) {
    show(err.message);
  }
}

document.querySelectorAll("[data-cert]").forEach((button) =>
  button.addEventListener("click", () => openCertificate(button.dataset.cert))
);

document.querySelectorAll("[data-versions]").forEach((button) =>
  button.addEventListener("click", async () => {
    const id = button.dataset.versions;
    try {
      const { versions } = await call(`/logs/${id}/certificate/versions`);
      document.getElementById(`versions-${id}`).replaceChildren(
        ...versions.map((v) => {
          const li = document.createElement("li");
          const open = document.createElement("button");
          open.type = "button";
          open.textContent = `${v.last_modified} (${v.size} bytes)${v.is_latest ? " latest" : ""}`;
          open.onclick = () => openCertificate(id, v.version_id);
          li.append(open);
          return li;
        })
      );
    } catch (err) {
      show(err.message);
    }
  })
);

// ---------- AI agent page ----------
const agentForm = document.getElementById("agent-form");
if (agentForm) {
  const tokenInput = document.getElementById("agent-token");
  tokenInput.value = sessionStorage.getItem("agentToken") || "";
  tokenInput.addEventListener("input", () => sessionStorage.setItem("agentToken", tokenInput.value));
  agentForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const button = document.getElementById("agent-run");
    button.disabled = true;
    button.textContent = "Running…";
    try {
      const data = await call("/agent/run", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${tokenInput.value.trim()}` },
        body: JSON.stringify({
          prompt: document.getElementById("agent-prompt").value,
          allow_writes: document.getElementById("agent-writes").checked,
        }),
      });
      document.getElementById("agent-meta").textContent =
        `Signed in as ${data.user} (${data.role}). Tools discovered from MCP: ${data.tools_discovered.join(", ")}. ` +
        `Offered to the model: ${data.tools_offered.join(", ")}. ${data.steps.length} tool call(s), ${data.seconds}s.`;
      document.getElementById("agent-steps").replaceChildren(
        ...data.steps.map((s) => {
          const li = document.createElement("li");
          const head = document.createElement("div");
          head.textContent = `${s.tool}(${JSON.stringify(s.args)}) ${s.ok ? "✓" : "✗ failed"}`;
          if (!s.ok) head.className = "fail";
          const pre = document.createElement("pre");
          pre.textContent = s.result;
          li.append(head, pre);
          return li;
        })
      );
      document.getElementById("agent-answer").textContent = data.answer;
      document.getElementById("agent-out").hidden = false;
    } catch (err) {
      show(err.message);
    } finally {
      button.disabled = false;
      button.textContent = "Run agent";
    }
  });
}
