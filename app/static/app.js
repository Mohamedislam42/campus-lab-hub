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
