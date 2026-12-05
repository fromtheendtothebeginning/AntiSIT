import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const windows = process.platform === "win32";

function run(command, args) {
  const invocation = windows ? ["cmd.exe", ["/d", "/c", command, ...args]] : [command, args];
  const result = spawnSync(...invocation, { cwd: root, stdio: "inherit" });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}

const excludedPlugins = [
  "CAMERA", "SCAN", "EVALUATE",
  "REMINDER", "FLUID_CLOUD", "COURSE_CLOUD", "HOME_WIDGET",
  "RISK",
];

// Resolve Dart packages without asking Flutter to create desktop plugin symlinks.
run("dart", ["pub", "get"]);
run("flutter", [
  "build", "web", "--no-pub", "--release",
  "--target", "lib/site_demo.dart",
  "--no-web-resources-cdn",
  "--pwa-strategy=none",
  "--output", "site/public/app-demo",
  "--dart-define=ANTISIT_SITE_DEMO=true",
  ...excludedPlugins.map((name) => `--dart-define=EXCLUDE_${name}=true`),
]);
