// Run: bun test
// install.sh always runs with ABABILX_DRY_RUN=1 against a local server, so
// nothing is ever installed. install.ps1 needs Windows; only its text is checked.

import { afterAll, beforeEach, describe, expect, test } from "bun:test";
import { createHash } from "node:crypto";
import { chmodSync, copyFileSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const INSTALLER = "installer bytes";
const GOOD_SHA = createHash("sha256").update(INSTALLER).digest("hex");
const WRONG_SHA = "0".repeat(64);

let releaseJson = "";
let requests: string[] = [];
const server = Bun.serve({
  port: 0,
  hostname: "127.0.0.1",
  fetch(request) {
    const { pathname } = new URL(request.url);
    requests.push(pathname);
    if (pathname === "/desktop/release.json" && releaseJson) return new Response(releaseJson);
    if (pathname.startsWith("/desktop/v9.9.9/AbabilX_")) return new Response(INSTALLER);
    return new Response("not found", { status: 404 });
  },
});
const base = `http://127.0.0.1:${server.port}`;
const sandbox = mkdtempSync(join(tmpdir(), "install-test-"));

afterAll(() => {
  server.stop(true);
  rmSync(sandbox, { recursive: true, force: true });
});

beforeEach(() => {
  releaseJson = "";
  requests = [];
});

type Asset = { name: string; sha256?: string; url?: string };

function publish(...assets: Asset[]) {
  const full = assets.map((asset) => ({ url: `${base}/desktop/v9.9.9/${asset.name}`, ...asset }));
  releaseJson = JSON.stringify({ version: "9.9.9", notes: "", assets: full }, null, 2);
}

/** Runs install.sh as if on the given computer, with its own HOME and temp folder. */
async function dryRun(system = "Darwin", machine = "arm64", r2Base = base, localFile = "") {
  const home = mkdtempSync(join(sandbox, "home-"));
  const bin = join(home, "fake-bin");
  const temp = join(home, "temp");
  mkdirSync(bin);
  mkdirSync(temp);
  writeFileSync(join(bin, "uname"), `#!/bin/sh\n[ "$1" = "-m" ] && echo ${machine} || echo ${system}\n`);
  chmodSync(join(bin, "uname"), 0o755);

  let script = join(import.meta.dir, "install.sh");
  if (localFile) {
    // ABABILX_LOCAL=1 takes the installer from desktopapp/ beside the script.
    mkdirSync(join(home, "clone/desktopapp"), { recursive: true });
    writeFileSync(join(home, "clone/desktopapp", localFile), INSTALLER);
    copyFileSync(script, join(home, "clone/install.sh"));
    script = join(home, "clone/install.sh");
  }

  const run = Bun.spawn(["/bin/bash", script], {
    env: {
      PATH: `${bin}:/usr/bin:/bin:/usr/sbin:/sbin`, HOME: home, TMPDIR: temp,
      ABABILX_DRY_RUN: "1", ABABILX_R2_BASE: r2Base, ABABILX_LOCAL: localFile ? "1" : "0",
    },
    stdout: "pipe",
    stderr: "pipe",
  });
  const output = (await new Response(run.stdout).text()) + (await new Response(run.stderr).text());
  return { code: await run.exited, output, home, leftInTemp: readdirSync(temp) };
}

describe("install.sh without a usable release", () => {
  test("release.json missing: stops, says try again, never offers an old build", async () => {
    const { code, output } = await dryRun();
    expect(code).toBe(1);
    expect(output).toContain("try again");
    expect(output).not.toContain("Would install");
  });

  test("server cannot be reached: stops", async () => {
    const { code, output } = await dryRun("Darwin", "arm64", "http://127.0.0.1:1");
    expect(code).toBe(1);
    expect(output).toContain("try again");
  });

  test("answer is not a release (a Wi-Fi login page): stops", async () => {
    releaseJson = "<html>Sign in to the Wi-Fi</html>";
    const { code, output } = await dryRun();
    expect(code).toBe(1);
    expect(output).toContain("try again");
  });

  test("no installer for this computer: stops", async () => {
    publish({ name: "AbabilX_aarch64.dmg", sha256: GOOD_SHA });
    const { code, output } = await dryRun("Linux", "x86_64");
    expect(code).toBe(1);
    expect(output).toContain("Linux");
    expect(output).not.toContain("Would install");
  });

  test("installer on another host: stops and never asks that host", async () => {
    publish({ name: "AbabilX_aarch64.dmg", sha256: GOOD_SHA, url: `http://localhost:${server.port}/desktop/v9.9.9/AbabilX_aarch64.dmg` });
    const { code } = await dryRun();
    expect(code).toBe(1);
    expect(requests).toEqual(["/desktop/release.json"]);
  });
});

describe("install.sh sha256 check", () => {
  const computers = [
    { system: "Darwin", machine: "arm64", name: "AbabilX_aarch64.dmg" },
    { system: "Linux", machine: "x86_64", name: "AbabilX_amd64.AppImage" },
    { system: "MINGW64_NT", machine: "x86_64", name: "AbabilX_setup.exe" },
  ];

  for (const { system, machine, name } of computers) {
    test(`${system}: right sha256 passes without a warning`, async () => {
      publish({ name, sha256: GOOD_SHA });
      const { code, output } = await dryRun(system, machine);
      expect(output).toContain(`${base}/desktop/v9.9.9/${name}`);
      expect(output).toContain("Would install");
      expect(output).not.toContain("not checked");
      expect(code).toBe(0);
    });

    test(`${system}: wrong sha256 is refused`, async () => {
      publish({ name, sha256: WRONG_SHA });
      const { code, output } = await dryRun(system, machine);
      expect(code).toBe(1);
      expect(output).toContain("sha256");
      expect(output).not.toContain("Would install");
    });
  }

  test("no sha256 (releases published before the check): warns and goes on", async () => {
    publish({ name: "AbabilX_aarch64.dmg" });
    const { code, output } = await dryRun();
    expect(output).toContain("not checked");
    expect(output).toContain("Would install");
    expect(code).toBe(0);
  });

  test("never uses the sha256 of another file", async () => {
    publish({ name: "AbabilX_setup.exe", sha256: GOOD_SHA }, { name: "AbabilX_aarch64.dmg", sha256: WRONG_SHA });
    expect((await dryRun()).code).toBe(1);

    publish({ name: "AbabilX_aarch64.dmg" }, { name: "AbabilX_setup.exe", sha256: WRONG_SHA });
    const { code, output } = await dryRun();
    expect(output).toContain("not checked");
    expect(code).toBe(0);
  });

  test("reads release.json written on a single line too", async () => {
    publish({ name: "AbabilX_setup.exe", sha256: GOOD_SHA }, { name: "AbabilX_aarch64.dmg", sha256: WRONG_SHA });
    releaseJson = JSON.stringify(JSON.parse(releaseJson));
    expect((await dryRun()).code).toBe(1);
  });
});

describe("install.sh dry run", () => {
  test("leaves no file behind in the temp folder or the home folder", async () => {
    publish({ name: "AbabilX_amd64.AppImage", sha256: GOOD_SHA });
    const { home, leftInTemp } = await dryRun("Linux", "x86_64");
    expect(leftInTemp).toEqual([]);
    expect(readdirSync(home).sort()).toEqual(["fake-bin", "temp"]);
  });

  test("with a local installer: names it, downloads nothing, installs nothing", async () => {
    const { code, output, home } = await dryRun("Linux", "x86_64", base, "AbabilX.AppImage");
    expect(code).toBe(0);
    expect(output).toContain("Would install");
    expect(output).toContain("desktopapp/AbabilX.AppImage");
    expect(requests).toEqual([]);
    expect(readdirSync(home).sort()).toEqual(["clone", "fake-bin", "temp"]);
  });
});

describe("install.ps1 (text only, not run)", () => {
  const script = readFileSync(join(import.meta.dir, "install.ps1"), "utf8");

  test("has no fallback to old GitHub releases", () => {
    expect(script).not.toContain("api.github.com");
    expect(script).not.toContain("releases/latest");
  });

  test("checks the sha256 before it removes or installs anything", () => {
    const check = script.indexOf("Get-FileHash");
    expect(check).toBeGreaterThan(0);
    expect(check).toBeLessThan(script.indexOf("$oldNames"));
    expect(check).toBeLessThan(script.indexOf('"/S", "/R"'));
  });

  // Uninstalling first loses "open at login" and the taskbar pin. The setup
  // closes the running app and replaces it in the same folder by itself.
  test("updates over the installed app: only the old names are uninstalled", () => {
    const names = script.match(/\$oldNames = @\((.*)\)/)?.[1];
    expect(names).toBe('"Ababil Talk", "AbabilX", "ababilxdesktop"');
    expect(script).not.toContain("Stop-Process");
  });

  test("never matches other AbabilX apps by a part of the name", () => {
    expect(script).not.toContain("-like");
    expect(script).not.toContain("*AbabilX");
  });

  test("never deletes a folder with its content", () => {
    expect(script).not.toContain("-Recurse");
  });

  test("the setup opens the app, so it never runs as administrator", () => {
    expect(script).toContain('"/S", "/R"');
    expect(script).not.toContain("RunAs");
    expect(script.match(/Start-Process/g)).toHaveLength(2); // old uninstaller, new setup
  });

  test("says so when the setup failed", () => {
    expect(script).toContain("$setup.ExitCode -ne 0");
  });
});
