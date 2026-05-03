const state = {
  workspace: null,
  rules: {},
  metadata: null,
  renderedFiles: []
};

const ruleOrder = ["proxyDomains", "directDomains", "windowsApps", "androidPackages"];
const platformOptions = ["windows", "android", "ios"];
const modeOptions = ["smart", "global", "direct"];

const nodeTemplate = document.querySelector("#nodeTemplate");
const ruleTemplate = document.querySelector("#ruleTemplate");
const ruleRowTemplate = document.querySelector("#ruleRowTemplate");

const nodesContainer = document.querySelector("#nodesContainer");
const outputDirInput = document.querySelector("#outputDirInput");
const rulesContainer = document.querySelector("#rulesContainer");
const outputsContainer = document.querySelector("#outputsContainer");
const renderNodes = document.querySelector("#renderNodes");
const renderPlatforms = document.querySelector("#renderPlatforms");
const renderModes = document.querySelector("#renderModes");
const renderLog = document.querySelector("#renderLog");
const connectionStatus = document.querySelector("#connectionStatus");
const workspacePath = document.querySelector("#workspacePath");

function setStatus(message, tone = "neutral") {
  connectionStatus.textContent = message;
  connectionStatus.style.background =
    tone === "error" ? "rgba(164, 59, 47, 0.14)" : tone === "success" ? "rgba(31, 93, 75, 0.14)" : "rgba(31, 93, 75, 0.12)";
  connectionStatus.style.color = tone === "error" ? "#a43b2f" : "#1f5d4b";
}

function normalizeList(values) {
  const seen = new Set();
  const result = [];

  for (const value of values) {
    const item = String(value || "").trim();
    if (!item || item.startsWith("#") || seen.has(item)) {
      continue;
    }
    seen.add(item);
    result.push(item);
  }

  return result;
}

function renderNodeInputs() {
  nodesContainer.innerHTML = "";
  outputDirInput.value = state.workspace.outputDir || "rendered";

  state.workspace.nodes.forEach((node, index) => {
    const fragment = nodeTemplate.content.cloneNode(true);
    const card = fragment.querySelector(".node-card");
    card.querySelector(".node-label").textContent = `Узел ${index + 1}`;

    for (const fieldName of ["name", "domain", "baseConfigPath"]) {
      const input = card.querySelector(`[data-field="${fieldName}"]`);
      input.value = node[fieldName] || "";
      input.addEventListener("input", (event) => {
        state.workspace.nodes[index][fieldName] = event.target.value;
        renderNodeChoices();
      });
    }

    card.querySelector(".remove-node-button").addEventListener("click", () => {
      state.workspace.nodes.splice(index, 1);
      renderNodeInputs();
      renderNodeChoices();
    });

    nodesContainer.appendChild(fragment);
  });
}

function createChoiceList(container, items, type) {
  container.innerHTML = "";
  container.className = "choice-list";

  items.forEach((item) => {
    const label = document.createElement("label");
    label.className = "choice";

    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.dataset.type = type;
    checkbox.value = item.value;
    checkbox.checked = item.checked;

    const span = document.createElement("span");
    span.textContent = item.label;

    label.append(checkbox, span);
    container.appendChild(label);
  });
}

function renderNodeChoices() {
  createChoiceList(
    renderNodes,
    state.workspace.nodes.map((node) => ({
      value: node.name,
      label: node.name || "(без имени)",
      checked: true
    })),
    "node"
  );
}

function renderStaticChoices() {
  createChoiceList(
    renderPlatforms,
    platformOptions.map((platform) => ({
      value: platform,
      label: platform,
      checked: true
    })),
    "platform"
  );

  createChoiceList(
    renderModes,
    modeOptions.map((mode) => ({
      value: mode,
      label: mode,
      checked: mode !== "direct"
    })),
    "mode"
  );
}

function renderRuleRows(container, ruleKey) {
  container.innerHTML = "";
  const items = state.rules[ruleKey] || [];

  items.forEach((value, index) => {
    const fragment = ruleRowTemplate.content.cloneNode(true);
    const rowInput = fragment.querySelector(".rule-row-input");
    rowInput.value = value;
    rowInput.addEventListener("input", (event) => {
      state.rules[ruleKey][index] = event.target.value;
    });

    fragment.querySelector(".remove-rule-row").addEventListener("click", () => {
      state.rules[ruleKey].splice(index, 1);
      renderRules();
    });

    container.appendChild(fragment);
  });
}

function renderRules() {
  rulesContainer.innerHTML = "";

  const definitions = state.metadata.ruleDefinitions.filter((definition) => ruleOrder.includes(definition.key));

  definitions.forEach((definition) => {
    const fragment = ruleTemplate.content.cloneNode(true);
    const card = fragment.querySelector(".rule-card");
    const rows = card.querySelector(".rule-rows");
    const bulkInput = card.querySelector(".bulk-input");
    const count = normalizeList(state.rules[definition.key] || []).length;

    card.querySelector(".rule-title").textContent = definition.title;
    card.querySelector(".rule-description").textContent = definition.description;
    card.querySelector(".pill-count").textContent = `${count} записей`;

    renderRuleRows(rows, definition.key);

    card.querySelector(".add-empty-row").addEventListener("click", () => {
      state.rules[definition.key].push("");
      renderRules();
    });

    card.querySelector(".dedupe-button").addEventListener("click", () => {
      state.rules[definition.key] = normalizeList(state.rules[definition.key] || []);
      renderRules();
    });

    card.querySelector(".import-bulk-button").addEventListener("click", () => {
      const extraLines = bulkInput.value
        .split(/\r?\n/)
        .map((line) => line.trim())
        .filter(Boolean);

      state.rules[definition.key] = normalizeList([...(state.rules[definition.key] || []), ...extraLines]);
      renderRules();
    });

    rulesContainer.appendChild(fragment);
  });
}

function renderOutputs() {
  outputsContainer.innerHTML = "";

  if (!state.renderedFiles.length) {
    const empty = document.createElement("div");
    empty.className = "output-item";
    empty.textContent = "Пока ничего не сгенерировано.";
    outputsContainer.appendChild(empty);
    return;
  }

  state.renderedFiles.forEach((file) => {
    const item = document.createElement("div");
    item.className = "output-item";
    item.innerHTML = `<div class="output-name">${file.name}</div><div class="output-path">${file.relativePath}</div>`;
    outputsContainer.appendChild(item);
  });
}

function collectWorkspaceFromUi() {
  return {
    outputDir: outputDirInput.value.trim() || "rendered",
    nodes: state.workspace.nodes
      .map((node) => ({
        name: String(node.name || "").trim(),
        domain: String(node.domain || "").trim(),
        baseConfigPath: String(node.baseConfigPath || "").trim()
      }))
      .filter((node) => node.name || node.baseConfigPath || node.domain)
  };
}

function collectRulesFromState() {
  const payload = {};
  for (const key of ruleOrder) {
    payload[key] = normalizeList(state.rules[key] || []);
  }
  return payload;
}

function collectCheckedValues(type) {
  return Array.from(document.querySelectorAll(`input[data-type="${type}"]:checked`)).map((element) => element.value);
}

async function apiRequest(url, payload) {
  const response = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload)
  });

  const data = await response.json();
  if (!response.ok) {
    throw new Error(data.error || "Request failed.");
  }
  return data;
}

function applyState(payload) {
  state.workspace = payload.workspace;
  state.rules = payload.rules;
  state.metadata = payload.metadata;
  state.renderedFiles = payload.renderedFiles || [];

  workspacePath.textContent = `workspace: ${payload.metadata.workspaceFile} | rules: ${payload.metadata.rulesDir}`;
  renderNodeInputs();
  renderNodeChoices();
  renderRules();
  renderOutputs();
}

async function loadState() {
  setStatus("Читаю текущие настройки...");
  const response = await fetch("/api/state");
  const payload = await response.json();
  applyState(payload);
  setStatus("Админка готова", "success");
}

async function saveWorkspace() {
  setStatus("Сохраняю узлы...");
  const payload = await apiRequest("/api/workspace", { workspace: collectWorkspaceFromUi() });
  applyState(payload);
  setStatus("Узлы сохранены", "success");
}

async function saveRules() {
  setStatus("Сохраняю правила...");
  const payload = await apiRequest("/api/rules", { rules: collectRulesFromState() });
  applyState(payload);
  setStatus("Правила сохранены", "success");
}

async function saveAll() {
  await saveWorkspace();
  await saveRules();
}

async function renderProfiles() {
  setStatus("Собираю профили...");
  renderLog.textContent = "Рендер запущен...";

  const payload = await apiRequest("/api/render", {
    nodes: collectCheckedValues("node"),
    platforms: collectCheckedValues("platform"),
    modes: collectCheckedValues("mode")
  });

  applyState(payload.state);
  renderLog.textContent = payload.results
    .map((item) => `${item.node} | ${item.platform} | ${item.mode}\n${item.outputPath}\n${item.stdout}`.trim())
    .join("\n\n");

  setStatus("Профили собраны", "success");
}

document.querySelector("#addNodeButton").addEventListener("click", () => {
  state.workspace.nodes.push({ name: "", domain: "", baseConfigPath: "" });
  renderNodeInputs();
  renderNodeChoices();
});

document.querySelector("#saveWorkspaceButton").addEventListener("click", async () => {
  try {
    await saveWorkspace();
  } catch (error) {
    setStatus(error.message, "error");
  }
});

document.querySelector("#saveRulesButton").addEventListener("click", async () => {
  try {
    await saveRules();
  } catch (error) {
    setStatus(error.message, "error");
  }
});

document.querySelector("#saveAllButton").addEventListener("click", async () => {
  try {
    await saveAll();
  } catch (error) {
    setStatus(error.message, "error");
  }
});

document.querySelector("#renderButton").addEventListener("click", async () => {
  try {
    await saveAll();
    await renderProfiles();
  } catch (error) {
    setStatus(error.message, "error");
    renderLog.textContent = error.message;
  }
});

renderStaticChoices();
loadState().catch((error) => {
  setStatus(error.message, "error");
});
