import path from "node:path";
import { promises as fs } from "node:fs";
import { fileURLToPath } from "node:url";
import { createHttpServer } from "../admin/lib/rules-admin.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const repoRoot = path.resolve(__dirname, "..");
const tempRoot = path.join(repoRoot, "tmp", "rules-admin-api");
const tempRulesDir = path.join(tempRoot, "rules-managed");
const tempWorkspaceFile = path.join(tempRoot, "workspace.json");
const tempOutputDir = path.join(tempRoot, "rendered");
const baseConfigPath = path.join(repoRoot, "tests", "base-sing-box-config.json");

await fs.rm(tempRoot, { recursive: true, force: true });
await fs.mkdir(tempRulesDir, { recursive: true });

const workspace = {
  outputDir: path.relative(repoRoot, tempOutputDir).replaceAll("\\", "/"),
  nodes: [
    {
      name: "edge-a",
      domain: "edge-a.example.com",
      baseConfigPath: path.relative(repoRoot, baseConfigPath).replaceAll("\\", "/")
    }
  ]
};

await fs.writeFile(tempWorkspaceFile, `${JSON.stringify(workspace, null, 2)}\n`, "utf8");

const server = createHttpServer({
  repoRoot,
  rulesDir: tempRulesDir,
  workspaceFile: tempWorkspaceFile,
  renderProfilesFn: async ({ repoRoot, workspace, nodes, platforms, modes }) => {
    const results = [];
    const outputDir = path.join(repoRoot, workspace.outputDir);
    await fs.mkdir(outputDir, { recursive: true });

    for (const node of nodes) {
      for (const platform of platforms) {
        for (const mode of modes) {
          const fileName = `${node}-${platform}-${mode}.json`;
          const outputPath = path.join(outputDir, fileName);
          await fs.writeFile(outputPath, JSON.stringify({ node, platform, mode }, null, 2), "utf8");
          results.push({ node, platform, mode, outputPath: path.relative(repoRoot, outputPath).replaceAll("\\", "/"), stdout: "ok", stderr: "" });
        }
      }
    }

    return results;
  }
});

await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const address = server.address();
const baseUrl = `http://127.0.0.1:${address.port}`;

async function request(pathName, options = {}) {
  const response = await fetch(`${baseUrl}${pathName}`, options);
  const data = await response.json();
  if (!response.ok) {
    throw new Error(data.error || `Request failed for ${pathName}`);
  }
  return data;
}

try {
  const state = await request("/api/state");
  if (!state.workspace || !state.rules) {
    throw new Error("State endpoint did not return workspace and rules.");
  }

  await request("/api/rules", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      rules: {
        proxyDomains: ["youtube.com", "chatgpt.com"],
        directDomains: ["gosuslugi.ru"],
        windowsApps: ["firefox.exe"],
        androidPackages: ["org.mozilla.firefox"]
      }
    })
  });

  const renderResult = await request("/api/render", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      nodes: ["edge-a"],
      platforms: ["windows", "ios"],
      modes: ["smart"]
    })
  });

  if (!Array.isArray(renderResult.results) || renderResult.results.length !== 2) {
    throw new Error("Render endpoint did not return expected results.");
  }

  const windowsOutput = path.join(tempOutputDir, "edge-a-windows-smart.json");
  const iosOutput = path.join(tempOutputDir, "edge-a-ios-smart.json");

  await fs.access(windowsOutput);
  await fs.access(iosOutput);

  console.log("Rules admin API smoke test passed.");
} finally {
  server.close();
}
