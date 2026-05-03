import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { promises as fs } from "node:fs";
import { execFile } from "node:child_process";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const defaultRepoRoot = path.resolve(__dirname, "..", "..");

export const ruleDefinitions = [
  {
    key: "proxyDomains",
    title: "Proxy Domains",
    description: "Sites that should always go through the VPN.",
    fileName: "proxy-domains.txt",
    seedFileName: "proxy-domains.example.txt",
    renderArg: "ProxyDomainsPath"
  },
  {
    key: "directDomains",
    title: "Direct Domains",
    description: "Sites that must stay direct, even when VPN is on.",
    fileName: "direct-domains.txt",
    seedFileName: "direct-domains.example.txt",
    renderArg: "DirectDomainsPath"
  },
  {
    key: "windowsApps",
    title: "Windows Apps",
    description: "Windows process names that should use the VPN in smart mode.",
    fileName: "windows-app-rules.txt",
    seedFileName: "windows-app-rules.example.txt",
    renderArg: "WindowsAppsPath"
  },
  {
    key: "androidPackages",
    title: "Android Packages",
    description: "Android package names that should use the VPN in smart mode.",
    fileName: "android-app-rules.txt",
    seedFileName: "android-app-rules.example.txt",
    renderArg: "AndroidPackagesPath"
  }
];

function getDefaultWorkspace() {
  return {
    outputDir: "rendered",
    nodes: [
      {
        name: "edge-a",
        domain: "edge-a.example.com",
        baseConfigPath: "exports/edge-a-base.json"
      },
      {
        name: "edge-b",
        domain: "edge-b.example.com",
        baseConfigPath: "exports/edge-b-base.json"
      }
    ]
  };
}

function normalizeEntry(value) {
  return String(value ?? "").trim();
}

function normalizeList(values) {
  const seen = new Set();
  const normalized = [];

  for (const value of values ?? []) {
    const entry = normalizeEntry(value);
    if (!entry || entry.startsWith("#")) {
      continue;
    }
    if (seen.has(entry)) {
      continue;
    }
    seen.add(entry);
    normalized.push(entry);
  }

  return normalized;
}

function safeJsonParse(body) {
  try {
    return JSON.parse(body);
  } catch {
    return null;
  }
}

function toRelative(repoRoot, targetPath) {
  return path.relative(repoRoot, targetPath).replaceAll("\\", "/");
}

async function pathExists(targetPath) {
  try {
    await fs.access(targetPath);
    return true;
  } catch {
    return false;
  }
}

async function ensureParentDirectory(targetPath) {
  await fs.mkdir(path.dirname(targetPath), { recursive: true });
}

async function readRuleFile(filePath) {
  const content = await fs.readFile(filePath, "utf8");
  return content
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith("#"));
}

async function loadWorkspace({ workspaceFile }) {
  if (await pathExists(workspaceFile)) {
    const body = await fs.readFile(workspaceFile, "utf8");
    const parsed = safeJsonParse(body);
    if (parsed && Array.isArray(parsed.nodes)) {
      return {
        outputDir: normalizeEntry(parsed.outputDir || "rendered") || "rendered",
        nodes: parsed.nodes.map((node) => ({
          name: normalizeEntry(node.name),
          domain: normalizeEntry(node.domain),
          baseConfigPath: normalizeEntry(node.baseConfigPath)
        }))
      };
    }
  }

  return getDefaultWorkspace();
}

async function saveWorkspace({ workspaceFile, workspace }) {
  const normalizedNodes = (workspace.nodes ?? [])
    .map((node) => ({
      name: normalizeEntry(node.name),
      domain: normalizeEntry(node.domain),
      baseConfigPath: normalizeEntry(node.baseConfigPath)
    }))
    .filter((node) => node.name && node.baseConfigPath);

  if (normalizedNodes.length === 0) {
    throw new Error("At least one node with name and base config path is required.");
  }

  const normalizedWorkspace = {
    outputDir: normalizeEntry(workspace.outputDir || "rendered") || "rendered",
    nodes: normalizedNodes
  };

  await ensureParentDirectory(workspaceFile);
  await fs.writeFile(workspaceFile, `${JSON.stringify(normalizedWorkspace, null, 2)}\n`, "utf8");
  return normalizedWorkspace;
}

async function loadRules({ repoRoot, rulesDir }) {
  const result = {};

  for (const definition of ruleDefinitions) {
    const managedPath = path.join(rulesDir, definition.fileName);
    const seedPath = path.join(repoRoot, "rules", definition.seedFileName);
    const sourcePath = (await pathExists(managedPath)) ? managedPath : seedPath;
    result[definition.key] = normalizeList(await readRuleFile(sourcePath));
  }

  return result;
}

async function saveRules({ rulesDir, rules }) {
  await fs.mkdir(rulesDir, { recursive: true });

  for (const definition of ruleDefinitions) {
    const list = normalizeList(rules[definition.key]);
    const targetPath = path.join(rulesDir, definition.fileName);
    const header = `# Managed by orbnpv rules admin\n# ${definition.description}\n\n`;
    const content = list.length > 0 ? `${header}${list.join("\n")}\n` : header;
    await fs.writeFile(targetPath, content, "utf8");
  }
}

async function listRenderedFiles({ repoRoot, workspace }) {
  const outputDir = path.join(repoRoot, workspace.outputDir);
  if (!(await pathExists(outputDir))) {
    return [];
  }

  const entries = await fs.readdir(outputDir, { withFileTypes: true });
  return entries
    .filter((entry) => entry.isFile() && entry.name.toLowerCase().endsWith(".json"))
    .map((entry) => ({
      name: entry.name,
      relativePath: toRelative(repoRoot, path.join(outputDir, entry.name))
    }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

async function loadState(options) {
  const workspace = await loadWorkspace(options);
  const rules = await loadRules(options);
  const renderedFiles = await listRenderedFiles({ repoRoot: options.repoRoot, workspace });

  return {
    workspace,
    rules,
    renderedFiles,
    metadata: {
      repoRoot: options.repoRoot,
      rulesDir: toRelative(options.repoRoot, options.rulesDir),
      workspaceFile: toRelative(options.repoRoot, options.workspaceFile),
      buildScript: toRelative(options.repoRoot, options.buildScriptPath),
      ruleDefinitions
    }
  };
}

function buildPowerShellArgs({
  buildScriptPath,
  platform,
  mode,
  inputPath,
  outputPath,
  rulesDir
}) {
  const args = [
    "-NoProfile",
    "-ExecutionPolicy",
    "Bypass",
    "-File",
    buildScriptPath,
    "-Platform",
    platform,
    "-Mode",
    mode,
    "-InputPath",
    inputPath,
    "-OutputPath",
    outputPath
  ];

  for (const definition of ruleDefinitions) {
    args.push(`-${definition.renderArg}`, path.join(rulesDir, definition.fileName));
  }

  return args;
}

async function renderProfiles({
  repoRoot,
  workspace,
  rulesDir,
  buildScriptPath,
  nodes,
  platforms,
  modes
}) {
  if (!(await pathExists(buildScriptPath))) {
    throw new Error(`Build script not found: ${buildScriptPath}`);
  }

  const outputDir = path.join(repoRoot, workspace.outputDir);
  await fs.mkdir(outputDir, { recursive: true });

  const selectedNodes = workspace.nodes.filter((node) => nodes.includes(node.name));
  if (selectedNodes.length === 0) {
    throw new Error("No nodes selected for rendering.");
  }

  const results = [];

  for (const node of selectedNodes) {
    const inputPath = path.join(repoRoot, node.baseConfigPath);
    if (!(await pathExists(inputPath))) {
      throw new Error(`Base config not found for ${node.name}: ${node.baseConfigPath}`);
    }

    for (const platform of platforms) {
      for (const mode of modes) {
        const outputFileName = `${node.name}-${platform}-${mode}.json`;
        const outputPath = path.join(outputDir, outputFileName);
        const args = buildPowerShellArgs({
          buildScriptPath,
          platform,
          mode,
          inputPath,
          outputPath,
          rulesDir
        });

        const { stdout, stderr } = await execFileAsync("powershell", args, {
          cwd: repoRoot,
          windowsHide: true
        });

        results.push({
          node: node.name,
          platform,
          mode,
          outputPath: toRelative(repoRoot, outputPath),
          stdout: stdout.trim(),
          stderr: stderr.trim()
        });
      }
    }
  }

  return results;
}

function sendJson(response, statusCode, payload) {
  response.writeHead(statusCode, { "content-type": "application/json; charset=utf-8" });
  response.end(`${JSON.stringify(payload, null, 2)}\n`);
}

async function readRequestBody(request) {
  const chunks = [];
  for await (const chunk of request) {
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
}

function getContentType(filePath) {
  if (filePath.endsWith(".html")) return "text/html; charset=utf-8";
  if (filePath.endsWith(".js")) return "text/javascript; charset=utf-8";
  if (filePath.endsWith(".css")) return "text/css; charset=utf-8";
  if (filePath.endsWith(".json")) return "application/json; charset=utf-8";
  return "text/plain; charset=utf-8";
}

async function serveStaticFile({ publicDir, requestPath, response }) {
  const normalizedPath = requestPath === "/" ? "/index.html" : requestPath;
  const filePath = path.normalize(path.join(publicDir, normalizedPath));

  if (!filePath.startsWith(publicDir)) {
    response.writeHead(403);
    response.end("Forbidden");
    return;
  }

  try {
    const content = await fs.readFile(filePath);
    response.writeHead(200, { "content-type": getContentType(filePath) });
    response.end(content);
  } catch {
    response.writeHead(404);
    response.end("Not found");
  }
}

export function createHttpServer(customOptions = {}) {
  const repoRoot = customOptions.repoRoot || defaultRepoRoot;
  const rulesDir = customOptions.rulesDir || path.join(repoRoot, "rules", "managed");
  const publicDir = customOptions.publicDir || path.join(repoRoot, "admin", "public");
  const workspaceFile = customOptions.workspaceFile || path.join(repoRoot, "admin", "workspace.json");
  const buildScriptPath =
    customOptions.buildScriptPath || path.join(repoRoot, "scripts", "Build-SingBoxClientConfig.ps1");
  const renderProfilesFn = customOptions.renderProfilesFn || renderProfiles;

  const options = {
    repoRoot,
    rulesDir,
    publicDir,
    workspaceFile,
    buildScriptPath
  };

  return http.createServer(async (request, response) => {
    try {
      const url = new URL(request.url, "http://127.0.0.1");

      if (request.method === "GET" && url.pathname === "/api/state") {
        sendJson(response, 200, await loadState(options));
        return;
      }

      if (request.method === "POST" && url.pathname === "/api/workspace") {
        const body = safeJsonParse(await readRequestBody(request));
        if (!body || typeof body !== "object") {
          sendJson(response, 400, { error: "Invalid JSON body." });
          return;
        }

        await saveWorkspace({ workspaceFile, workspace: body.workspace || body });
        sendJson(response, 200, await loadState(options));
        return;
      }

      if (request.method === "POST" && url.pathname === "/api/rules") {
        const body = safeJsonParse(await readRequestBody(request));
        if (!body || typeof body !== "object") {
          sendJson(response, 400, { error: "Invalid JSON body." });
          return;
        }

        await saveRules({ rulesDir, rules: body.rules || body });
        sendJson(response, 200, await loadState(options));
        return;
      }

      if (request.method === "POST" && url.pathname === "/api/render") {
        const body = safeJsonParse(await readRequestBody(request));
        if (!body || typeof body !== "object") {
          sendJson(response, 400, { error: "Invalid JSON body." });
          return;
        }

        const workspace = await loadWorkspace({ workspaceFile });
        const selectedNodes = Array.isArray(body.nodes) ? body.nodes : workspace.nodes.map((node) => node.name);
        const platforms = Array.isArray(body.platforms) ? body.platforms : ["windows", "android", "ios"];
        const modes = Array.isArray(body.modes) ? body.modes : ["smart", "global", "direct"];

        const renderResults = await renderProfilesFn({
          repoRoot,
          workspace,
          rulesDir,
          buildScriptPath,
          nodes: selectedNodes,
          platforms,
          modes
        });

        sendJson(response, 200, {
          results: renderResults,
          state: await loadState(options)
        });
        return;
      }

      await serveStaticFile({
        publicDir,
        requestPath: url.pathname,
        response
      });
    } catch (error) {
      sendJson(response, 500, {
        error: error instanceof Error ? error.message : String(error)
      });
    }
  });
}

