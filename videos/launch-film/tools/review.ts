// Select once so delivery registers the files that actually passed this run.
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, realpathSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { brainrot, cutName, film, latestRenders, masterFor } from "./takes.ts";

const [action = "verify", ...options] = process.argv.slice(2);
if (!["verify", "gate", "deliver"].includes(action)) throw new Error("expected verify, gate, or deliver");
if (action === "deliver") {
	for (let i = 0; i < options.length; i++) {
		const opt = options[i];
		if (opt === "--" || opt === "--dry") continue;
		if (["--wait", "--new-tab"].includes(opt) && options[i + 1] && !options[i + 1].startsWith("--")) {
			i++;
			continue;
		}
		throw new Error(`unknown or incomplete delivery option: ${opt}`);
	}
}
const renders = latestRenders();
const vo = existsSync("vo-lines.txt") ? readFileSync("vo-lines.txt", "utf8") : "";
let expected = vo.split(/\r?\n/).filter(line => line.trim() && !line.trim().startsWith("#")).join("\n");
// A brainrot project keeps its spoken script directly in film.ts.
if (!expected && brainrot) {
	const { FILM } = await import(resolve("film.ts"));
	expected = FILM.phrases.map((phrase: { text: string }) => phrase.text).join("\n");
}
const files: string[] = [];
for (const { path, size } of renders) {
	execFileSync("uv", ["run", "--quiet", "tools/check-film.py", path, "--size", ...size.map(String), "--lufs", String(film.lufs ?? -14), ...(expected ? ["--expect", "-"] : [])], { input: expected, stdio: ["pipe", "inherit", "inherit"] });
	if (brainrot && action !== "gate") execFileSync("sh", ["tools/verify.sh", path, ...(action === "verify" ? options : [])], { stdio: "inherit" });
	files.push(path);
	const master = masterFor(path);
	if (existsSync(master)) files.push(master);
}
if (action === "gate") process.exit(0);
if (!brainrot) execFileSync("bun", ["tools/check-post.ts", "POST.md", `renders/${cutName}.post.txt`], { stdio: "inherit" });
console.log("Verified deliverables:", renders.map(r => r.path).join(", "));
if (action === "deliver") {
	const dry = options.includes("--dry");
	execFileSync("bun", ["tools/media.ts", ...(dry ? ["--dry"] : [])], { cwd: dirname(realpathSync("tools")), stdio: "inherit" });
	execFileSync("bun", ["tools/sheet.ts", "--verified", ...options, ...files], { stdio: "inherit" });
}
