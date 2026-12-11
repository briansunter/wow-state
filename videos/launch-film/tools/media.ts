// Media lives in Google Drive; code and anything git tracks stay in the repo.
//
//   bun tools/media.ts          move this video's media into Drive and link it here
//   bun tools/media.ts --dry    show what would happen, change nothing
//
// Drive folder: <root>/apps/<product>/<video>/<dir>. "video" is any name you like, so
// a product can have as many videos as it needs side by side, each with its own
// assets and outputs: "launch-film", "launch-film-funny", "store-preview/ios",
// "halloween-one-off". <root> is $LAUNCH_MEDIA_ROOT, or the first
// ~/Library/CloudStorage/GoogleDrive-*/My Drive/Documents/thoughtbubble.
// The apps/ subdirectory is appended to either root, including LAUNCH_MEDIA_ROOT.
//
// Config: film.json (or media.json for a project not on the template):
//   { "product": "sreader", "video": "launch-film", "mediaDirs": ["assets", "renders", "stills"] }
// ("type" is accepted as an older name for "video".)
//
// A folder that holds only media becomes one link. A folder that also holds
// code (scripts, HTML, CSS) or git-tracked files stays a real folder: those
// files stay in the repo and only the media inside is linked, item by item.
// Nothing is lost: a Drive file with different content is kept under
// _previous/, and local media goes to the Trash only after it is confirmed in
// Drive. On a fresh checkout the same command restores every link.
import { spawnSync } from "node:child_process";
import { cpSync, existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, readlinkSync, realpathSync, renameSync, statSync, symlinkSync, unlinkSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, extname, isAbsolute, join, relative, resolve } from "node:path";

const dry = process.argv.includes("--dry");
const config = JSON.parse(readFileSync(existsSync("media.json") ? "media.json" : "film.json", "utf8")) as { product: string; video?: string; type?: string; mediaDirs?: string[] };
const video = config.video ?? config.type;
if (!config.product || !video) throw new Error('media.json / film.json needs "product" and "video"');
if (video.startsWith("/") || video.split("/").includes("..")) throw new Error(`"video" must be a plain name or sub-path, not ${video}`);
const dirs = config.mediaDirs ?? ["assets", "renders", "stills"];

function driveRoot(): string {
	if (process.env.LAUNCH_MEDIA_ROOT) return process.env.LAUNCH_MEDIA_ROOT;
	const cloud = join(homedir(), "Library/CloudStorage");
	for (const d of existsSync(cloud) ? readdirSync(cloud) : []) {
		const p = join(cloud, d, "My Drive/Documents/thoughtbubble");
		if (d.startsWith("GoogleDrive-") && existsSync(p)) return p;
	}
	throw new Error("no media root: set LAUNCH_MEDIA_ROOT, or sign in to Google Drive for desktop (expects My Drive/Documents/thoughtbubble)");
}

const CODE = new Set([".ts", ".tsx", ".js", ".mjs", ".cjs", ".py", ".sh", ".swift", ".kt", ".html", ".css"]);
const tracked = new Set(spawnSync("git", ["ls-files", "--", ...dirs]).stdout.toString().split("\n").filter(Boolean));
// Code and tracked files belong to the repo; vendored libraries count as media.
const isSource = (rel: string) => tracked.has(rel) || (CODE.has(extname(rel).toLowerCase()) && !/(^|\/)(vendor|node_modules)\//.test(rel) && !rel.endsWith(".min.js"));
const skip = (name: string) => name === ".DS_Store" || name === "_previous" || name.startsWith("work-"); // work-*: HyperFrames render scratch
const kind = (p: string) => { const s = lstatSync(p, { throwIfNoEntry: false }); return !s ? "none" : s.isSymbolicLink() ? "link" : s.isDirectory() ? "dir" : "file"; };
const children = (p: string) => (kind(p) === "dir" ? readdirSync(p).filter((n) => !skip(n)) : []);
function hasSource(abs: string, rel: string): boolean {
	return children(abs).some((n) => { const k = kind(join(abs, n)); return k === "dir" ? hasSource(join(abs, n), join(rel, n)) : k === "file" ? isSource(join(rel, n)) : tracked.has(join(rel, n)); });
}
const same = (a: string, b: string) => statSync(a).size === statSync(b).size && spawnSync("cmp", ["-s", a, b]).status === 0;
const trash = (p: string) => { if (spawnSync("trash", [p]).status !== 0) renameSync(p, `${p}.removed-${Date.now()}`); };

const links: string[] = [];
const count = { moved: 0, already: 0, differing: 0, restored: 0, linked: 0 };

// Put one media file in Drive without replacing anything there.
function toDrive(local: string, remote: string, rel: string) {
	if (kind(remote) === "none") {
		if (!dry) { mkdirSync(dirname(remote), { recursive: true }); cpSync(local, remote, { preserveTimestamps: true }); }
		count.moved++;
	} else if (same(local, remote)) count.already++;
	else {
		const prev = join(dirname(remote), "_previous", rel.split("/").pop() as string);
		if (existsSync(prev)) throw new Error(`${prev} already exists: resolve ${rel} by hand, nothing was changed for it`);
		if (!dry) { mkdirSync(dirname(prev), { recursive: true }); renameSync(remote, prev); cpSync(local, remote, { preserveTimestamps: true }); }
		count.differing++;
		console.log(`    differs: ${rel} (Drive's version kept in _previous/)`);
	}
}
function link(local: string, remote: string, rel: string) {
	if (!dry) symlinkSync(remote, local);
	links.push(rel);
	count.linked++;
}

// A media-only folder: copy everything, confirm, trash the local folder, link it.
function moveWhole(local: string, remote: string, rel: string) {
	const walk = (d: string): string[] => children(d).flatMap((n) => (kind(join(d, n)) === "dir" ? [join(d, n), ...walk(join(d, n))] : [join(d, n)]));
	const entries = walk(local);
	if (!dry) mkdirSync(remote, { recursive: true });
	for (const e of entries) {
		const target = join(remote, relative(local, e));
		const k = kind(e);
		if (k === "dir") { if (!dry) mkdirSync(target, { recursive: true }); }
		else if (k === "link") {
			// Keep links as links, pointing at the same place from their new home.
			const to = readlinkSync(e);
			const abs = isAbsolute(to) ? to : resolve(dirname(e), to);
			if (kind(target) === "none" && !dry) { mkdirSync(dirname(target), { recursive: true }); symlinkSync(abs.startsWith(resolve(local)) ? to : abs, target); }
		} else toDrive(e, target, join(rel, relative(local, e)));
	}
	if (!dry) {
		for (const e of entries) if (kind(e) === "file" && !same(e, join(remote, relative(local, e)))) throw new Error(`${e} did not copy correctly: local folder left untouched`);
		trash(local);
	}
	link(local, remote, rel);
}

function place(local: string, remote: string, rel: string) {
	const l = kind(local);
	const r = kind(remote);
	if (l === "link" && tracked.has(rel)) return; // a link git tracks is source
	if (l === "link") {
		// Repair links left behind when the app archive moved into apps/.
		if (resolve(dirname(local), readlinkSync(local)) === resolve(legacyDrive, rel)) {
			if (r === "none") throw new Error(`Missing app archive: ${remote}`);
			if (!dry) {
				unlinkSync(local);
				symlinkSync(remote, local);
			}
			console.log(`    ${dry ? "would update" : "updated"} media link: ${rel}`);
		}

		// A whole-folder link whose Drive folder holds code: bring the code back to the repo.
		if (r === "dir" && hasSource(remote, rel) && existsSync(local) && realpathSync(local) === realpathSync(remote)) {
			if (dry) { console.log(`    would turn ${rel} into a real folder and return its code from Drive to the repo`); links.push(rel); return; }
			unlinkSync(local);
			mkdirSync(local);
			for (const n of children(remote)) place(join(local, n), join(remote, n), join(rel, n));
		} else links.push(rel);
	} else if (l === "none") {
		if (r === "none") return;
		if (r === "file" && isSource(rel)) {
			if (!dry) { mkdirSync(dirname(local), { recursive: true }); cpSync(remote, local, { preserveTimestamps: true }); if (!same(local, remote)) throw new Error(`${rel} did not copy back correctly`); trash(remote); }
			count.restored++;
		} else if (r === "dir" && hasSource(remote, rel)) {
			if (!dry) mkdirSync(local, { recursive: true });
			for (const n of children(remote)) place(join(local, n), join(remote, n), join(rel, n));
		} else link(local, remote, rel);
	} else if (l === "file") {
		if (isSource(rel)) return;
		toDrive(local, remote, rel);
		if (!dry) { if (!same(local, remote)) throw new Error(`${rel} did not copy correctly: left in place`); trash(local); }
		link(local, remote, rel);
	} else if (hasSource(local, rel) || (r === "dir" && hasSource(remote, rel))) {
		if (!dry) mkdirSync(remote, { recursive: true });
		for (const n of new Set([...children(local), ...children(remote)])) place(join(local, n), join(remote, n), join(rel, n));
	} else moveWhole(local, remote, rel);
}

const mediaRoot = driveRoot();
const legacyDrive = join(mediaRoot, config.product, video);
const drive = join(mediaRoot, "apps", config.product, video);
console.log(`${dry ? "[dry run] " : ""}${config.product}/${video} -> ${drive}`);
for (const d of dirs) {
	const before = { ...count };
	if (kind(d) === "none" && kind(join(drive, d)) === "none" && !dry) mkdirSync(join(drive, d), { recursive: true });
	place(d, join(drive, d), d);
	console.log(`  ${d}: ${count.moved - before.moved} moved to Drive, ${count.already - before.already} already there, ${count.differing - before.differing} differing, ${count.restored - before.restored} code file(s) returned to the repo, ${count.linked - before.linked} new link(s)`);
}

// Links carry an absolute path, so git must never pick them up.
if (!dry) {
	const START = "# media links (managed by tools/media.ts)";
	const END = "# end media links";
	const current = existsSync(".gitignore") ? readFileSync(".gitignore", "utf8") : "";
	const rest = current.replace(new RegExp(`\\n?${START}[\\s\\S]*?${END}\\n?`), "").replace(/\s+$/, "");
	writeFileSync(".gitignore", `${rest ? `${rest}\n\n` : ""}${START}\n${[...new Set(links)].sort().map((p) => `/${p}`).join("\n")}\n${END}\n`);
}
