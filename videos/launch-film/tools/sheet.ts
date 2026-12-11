// Lists this video's renders in the ThoughtBubble Social Posts sheet, one row per
// file, after confirming each file is in Google Drive at apps/<product>/<video>/.
//
//   bun tools/sheet.ts                      this cut's newest render of each format, and its master
//   bun tools/sheet.ts <file.mp4> …         these files instead (any project with media.json)
//   bun tools/sheet.ts --dry                look everything up and print the rows; change nothing
//   bun tools/sheet.ts --new-tab "Name"     a product's first video: add its tab, copied from another app tab
//   bun tools/sheet.ts --wait 900           seconds to wait for Drive to finish uploading (default 600)
//
// `bun run deliver` runs verify, then media, then this with --verified.
//
// Rows are only ever added. A file whose Drive ID is already in the tab is skipped, and no
// existing row is changed; post URLs and publication dates stay the user's to fill in. "Post
// type" is Video, and the tab must have that column. The tab is film.json "sheet.tab", or the
// tab named like the product. The sheet, the gws account and the Drive lookups are in
// sheet-lib.ts, shared with the social-post skill.
//
// Config: film.json (or media.json):
//   { "product": "tracer", "video": "launch-film", "sheet": { "purpose": "Announcement", "tab": "", "title": "" } }
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, realpathSync } from "node:fs";
import { basename, dirname, join } from "node:path";
import { appendRows, drivePath, link, openTab, text, todayHst, uploaded } from "./sheet-lib.ts";
import { brainrot, film, latestRenders, masterFor, outputs, takeNumber } from "./takes.ts";

const PURPOSES = ["Announcement", "Feature or how-to", "Store preview", "Fun or brand", "Informational"];

const argv = process.argv.slice(2);
const flag = (f: string) => argv.includes(f);
const option = (f: string) => { const i = argv.indexOf(f); return i >= 0 ? argv[i + 1] : undefined; };
const dry = flag("--dry");
const verified = flag("--verified");
const newTab = option("--new-tab");
const waitSeconds = Number(option("--wait") ?? 600);
const files = argv.filter((a, i) => !a.startsWith("--") && !["--new-tab", "--wait"].includes(argv[i - 1]));

const config = JSON.parse(readFileSync(existsSync("media.json") ? "media.json" : "film.json", "utf8")) as {
	product: string; video?: string; type?: string; name?: string; cut?: string; formats?: Record<string, unknown>;
	sheet?: { tab?: string; title?: string; purpose?: string };
};
const video = config.video ?? config.type;
if (!config.product || !video) throw new Error('media.json / film.json needs "product" and "video"');
const purpose = config.sheet?.purpose ?? "";
if (!PURPOSES.includes(purpose)) throw new Error(`set "sheet": { "purpose": … } in ${existsSync("media.json") ? "media.json" : "film.json"} to one of: ${PURPOSES.join(", ")}`);
const cut = config.cut ?? "main";

// --- the files -------------------------------------------------------------

type Render = { path: string; format?: string };
const formats = brainrot || (film.name && film.formats) ? outputs() : [];
function explicitRender(path: string): Render {
	const leaf = basename(path).replace(/(?:-web|\.master)\.mp4$/, ".mp4");
	return { path, format: formats.find(output => takeNumber(output.stem, leaf))?.format };
}
const renders: Render[] = files.length ? files.map(explicitRender) : latestRenders().flatMap(({ path, format }) => {
	const master = masterFor(path);
	return existsSync(master) ? [{ path, format }, { path: master, format }] : [{ path, format }];
});

// --- each file in Drive -------------------------------------------------------

function probe(path: string) {
	const r = spawnSync("ffprobe", ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height:format=duration", "-of", "json", path], { encoding: "utf8" });
	const j = JSON.parse(r.stdout);
	return { w: j.streams[0].width as number, h: j.streams[0].height as number, seconds: Number(j.format.duration) };
}

type Found = Render & { id?: string; driveDir: string; videoDir: string; w: number; h: number; seconds: number };
const found: Found[] = [];
for (const r of renders) {
	const inDrive = drivePath(r.path);
	if (!inDrive) throw new Error(`${r.path} is not in Google Drive: run bun run media from the project root first`);
	const driveDir = dirname(inDrive);
	const home = `/apps/${config.product}/${video}/`;
	if (!`/${driveDir}/`.includes(home)) throw new Error(`${r.path} is in Drive at ${driveDir}, not under apps/${config.product}/${video}/: check film.json product and video, then bun run media`);
	const videoDir = `${config.product}/${video}/${`/${driveDir}/`.split(home)[1].replace(/\/$/, "")}`.replace(/\/$/, "");
	const [id] = await uploaded([r.path], waitSeconds, dry, r.path);
	found.push({ ...r, id, driveDir, videoDir, ...probe(realpathSync(r.path)) });
}

// --- the rows -----------------------------------------------------------------

const tab = openTab({ product: config.product, tab: config.sheet?.tab, newTab, dry, filesFolder: `${found[0].driveDir.split(`/apps/${config.product}/`)[0]}/apps/${config.product}`, require: ["Post type"] });
const post = existsSync("POST.md") ? (readFileSync("POST.md", "utf8").match(/<!--\s*post\s*-->([\s\S]*?)<!--\s*\/post\s*-->/)?.[1] ?? "").trim() : "";
// The post's first link, as check-post.ts finds them (naked domains for common TLDs too).
const TLDS = "com|net|org|io|ai|app|dev|co|me|so|sh|xyz|gg|tv|fm|us|uk|ca|de|page|site|store|shop|link|to|ly";
const postLink = post.match(new RegExp(`(?:https?://\\S+|\\b(?:[a-z0-9-]+\\.)+(?:${TLDS})\\b(?:/\\S*)?)`, "i"))?.[0]?.replace(/[).,!?:;]+$/, "") ?? "";
const cta = postLink && !/^https?:\/\//i.test(postLink) ? `https://${postLink}` : postLink;
const words = (s: string) => s.replace(/[-_]+/g, " ").replace(/^./, (c) => c.toUpperCase());

const add: { cells: Record<string, string>; label: string }[] = [];
for (const f of found) {
	if (f.id && tab.listed.has(f.id)) { console.log(`  already listed: ${f.path} (${f.id})`); continue; }
	const take = Number(basename(f.path).match(/-take(\d+)(?:-web|\.master)?\.mp4$/)?.[1] ?? 1);
	const master = f.path.endsWith(".master.mp4");
	const web = f.path.endsWith("-web.mp4"); // a smaller upload encode made beside the deliverable
	const shape = f.w > f.h ? "Landscape" : f.w < f.h ? "Portrait" : "Square";
	const title = `${config.sheet?.title || words(video) + (cut === "main" ? "" : ` ${cut}`)} ${f.format ?? shape.toLowerCase()}${take > 1 ? ` take${take}` : ""}${web ? " web" : ""}${master ? " master" : ""}`;
	const url = `https://drive.google.com/file/d/${f.id ?? "<pending>"}/view?usp=drivesdk`;
	const role = [cut === "main" ? "Base / unnumbered" : `Cut ${cut}`, take > 1 ? `take ${take}` : "", web ? "web encode" : "", master ? "master encode" : ""].filter(Boolean).join("; ");
	const notes = `${f.seconds.toFixed(1)} s${verified && !master ? "; bun run verify passed" : ""}; listed ${todayHst()} HST. Source folder: ${f.videoDir}`;
	add.push({
		label: f.path,
		cells: {
			"Asset or post ID": text(f.id ?? "<pending upload>"),
			Title: link(url, title),
			"Post type": "Video",
			Purpose: purpose,
			Orientation: shape,
			Dimensions: `${f.w} × ${f.h}`,
			"Version and role": role,
			"Asset state": "File present",
			"Drive asset URL": link(url, "Open video"),
			"Source Page URL": tab.source ? link(tab.source, "Source") : "",
			"Caption or copy": master ? "" : text(post),
			"CTA link": master ? "" : cta,
			Notes: notes,
		},
	});
}
if (!add.length) { console.log(`nothing to add: every file is already in ${tab.title}`); process.exit(0); }
appendRows(tab, add, dry);
