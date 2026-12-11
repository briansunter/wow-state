// The ThoughtBubble Social Posts sheet and the Google Drive files it lists, through the gws CLI.
// Shared by the launch-video and social-post skills: every copy of this file is identical, and
// the skills repository's lint compares them. Change one, then copy it over the others.
//
// The account is $LAUNCH_GWS_ACCOUNT, or the first signed-in gws account (the default first)
// that can edit the sheet. The sheet is $LAUNCH_SHEET_ID, or ThoughtBubble Social Posts.
// Rows are only ever appended; no existing row is changed.
import { spawnSync } from "node:child_process";
import { realpathSync } from "node:fs";
import { basename, dirname } from "node:path";

export const SHEET = process.env.LAUNCH_SHEET_ID ?? "12uZHeEYib4qRcyqGB6H1ook6hKsQ26hekSqpTD-Uzps";
export const SHEET_URL = `https://docs.google.com/spreadsheets/d/${SHEET}/edit`;
const GWS = process.env.GWS_BIN ?? "gws";
export const HEADER = "Asset or post ID";
// Drive folder names that differ from their tab names.
export const TABS: Record<string, string> = { swishkey: "Swipe Keyboard", tracer: "TraceOverlay", "thoughtbubble-company": "ThoughtBubble" };
// Destination columns hold post URLs; Posting status counts them.
const DESTINATION = /^(ThoughtBubble|Tallpine|Personal) .+ URL$/;

// --- gws -------------------------------------------------------------------

const LOGIN = "gws auth login --account <the sheet owner's Google account>";
function call(account: string, cmd: string, params: object, body?: object): any {
	const args = [...cmd.split(" "), "--params", JSON.stringify(params), ...(body ? ["--json", JSON.stringify(body)] : [])];
	const r = spawnSync(GWS, args, { encoding: "utf8", maxBuffer: 64 << 20, env: { ...process.env, GOOGLE_WORKSPACE_CLI_ACCOUNT: account } });
	if (r.error) throw new Error(`cannot run ${GWS} (${r.error.message}): install the Google Workspace CLI and run ${LOGIN}`);
	let out: any;
	try { out = JSON.parse(r.stdout); } catch { throw new Error(`gws ${cmd}: ${(r.stderr || r.stdout).trim()}`); }
	if (out?.error) throw new Error(out.error.code === 401 ? `gws is not signed in as ${account} (${out.error.message}): run gws auth login --account ${account}, then run this again` : `gws ${cmd}: ${out.error.message}`);
	return out;
}

let chosen: string | undefined;
// The account every call uses: $LAUNCH_GWS_ACCOUNT, else the first signed-in account that can
// edit the sheet, the default account first.
export function account(): string {
	if (chosen) return chosen;
	if (process.env.LAUNCH_GWS_ACCOUNT) return (chosen = process.env.LAUNCH_GWS_ACCOUNT);
	const r = spawnSync(GWS, ["auth", "list"], { encoding: "utf8" });
	if (r.error) throw new Error(`cannot run ${GWS} (${r.error.message}): install the Google Workspace CLI and run ${LOGIN}`);
	let list: { email: string; is_default?: boolean }[] = [];
	try { list = JSON.parse(r.stdout).accounts ?? []; } catch { /* no accounts */ }
	list.sort((a, b) => Number(!!b.is_default) - Number(!!a.is_default));
	for (const a of list) {
		try {
			if (call(a.email, "drive files get", { fileId: SHEET, fields: "capabilities(canEdit)" }).capabilities?.canEdit) return (chosen = a.email);
		} catch { /* signed out, or no access to the sheet: try the next account */ }
	}
	throw new Error(`no signed-in gws account can edit the posts sheet (${list.map((a) => a.email).join(", ") || "none signed in"}): run ${LOGIN}, or set LAUNCH_GWS_ACCOUNT`);
}
export const gws = (cmd: string, params: object, body?: object) => call(account(), cmd, params, body);

// --- Drive ----------------------------------------------------------------------

const quote = (s: string) => s.replace(/\\/g, "\\\\").replace(/'/g, "\\'");
const FOLDER = "application/vnd.google-apps.folder";
const folders = new Map<string, string>();
export function child(parent: string, name: string, folder: boolean) {
	const q = `'${parent}' in parents and name = '${quote(name)}' and trashed = false and mimeType ${folder ? "=" : "!="} '${FOLDER}'`;
	const found = gws("drive files list", { q, fields: "files(id,name,md5Checksum,size)", pageSize: 10 }).files ?? [];
	if (found.length > 1) throw new Error(`Drive has ${found.length} items named ${name} in one folder: remove the duplicate first`);
	return found[0] as { id: string; md5Checksum?: string } | undefined;
}
// The ID of a folder given by its path under My Drive, or undefined while it doesn't exist.
export function folderId(path: string): string | undefined {
	let id = "root";
	let walked = "";
	for (const seg of path.split("/").filter(Boolean)) {
		walked += `/${seg}`;
		const known = folders.get(walked);
		if (known) { id = known; continue; }
		const f = child(id, seg, true);
		if (!f) return undefined;
		folders.set(walked, (id = f.id));
	}
	return id;
}

// Where a local file, or a link into Drive, sits under My Drive; undefined outside Drive.
export function drivePath(local: string): string | undefined {
	const real = realpathSync(local);
	const at = real.indexOf("/My Drive/");
	return at < 0 ? undefined : real.slice(at + "/My Drive/".length);
}

export async function md5(path: string) {
	const h = new Bun.CryptoHasher("md5");
	for await (const chunk of Bun.file(path).stream()) h.update(chunk);
	return h.digest("hex");
}

// Waits until Google Drive for desktop has uploaded every file (matching MD5) and returns their
// Drive IDs. With dry, looks once and returns what it found. Throws after waitSeconds.
export async function uploaded(files: string[], waitSeconds: number, dry: boolean, label: string): Promise<(string | undefined)[]> {
	const sums = await Promise.all(files.map(md5));
	for (const deadline = Date.now() + waitSeconds * 1000; ; ) {
		const ids = files.map((f, i) => {
			const p = drivePath(f);
			if (!p) throw new Error(`${f} is not in Google Drive`);
			const dir = folderId(dirname(p));
			const hit = dir ? child(dir, basename(p), false) : undefined;
			return hit?.md5Checksum === sums[i] ? hit.id : undefined;
		});
		if (dry || ids.every(Boolean)) return ids;
		if (Date.now() > deadline) throw new Error(`${label} has not finished uploading to Drive after ${waitSeconds} s: check Google Drive for desktop, then run this again`);
		console.log(`  waiting for Drive to upload ${label} …`);
		await new Promise((r) => setTimeout(r, 15_000));
	}
}

// --- the tab -----------------------------------------------------------------------

export const range = (tab: string, a1: string) => `'${tab.replace(/'/g, "''")}'!${a1}`;
export const colName = (i: number): string => (i < 26 ? String.fromCharCode(65 + i) : colName(Math.floor(i / 26) - 1) + String.fromCharCode(65 + (i % 26)));
const norm = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, "");
const values = (t: string) => (gws("sheets spreadsheets values get", { spreadsheetId: SHEET, range: range(t, "A1:AZ"), valueRenderOption: "FORMULA" }).values ?? []) as string[][];
const headerAt = (rows: string[][]) => rows.findIndex((row) => row[0] === HEADER);

export type Tab = { title: string; rows: string[][]; header: string[]; at: number; listed: Set<string>; source: string };

// The product's tab: o.tab, the tab TABS names, or the one named like the product. A product's
// first item adds its tab with newTab, copied from another app tab, its Files cell linked to the
// Drive folder at filesFolder (apps/<product> under My Drive). Fails when a required column is missing.
export function openTab(o: { product: string; tab?: string; newTab?: string; filesFolder?: string; dry: boolean; require?: string[] }): Tab {
	const tabs = (gws("sheets spreadsheets get", { spreadsheetId: SHEET, fields: "sheets.properties(sheetId,title,index)" }).sheets ?? []).map((s: any) => s.properties) as { sheetId: number; title: string; index: number }[];
	const want = o.tab || o.newTab || TABS[o.product];
	let title = tabs.find((t) => (want ? t.title === want : norm(t.title) === norm(o.product)))?.title;
	let rows: string[][] = [];
	const isNew = !title;
	if (title) rows = values(title);
	else {
		if (!o.newTab) throw new Error(`no tab for ${o.product} in the sheet (tabs: ${tabs.map((t) => t.title).join(", ")}). Name it in the config's "sheet.tab", or add the product's first tab with --new-tab "<Name>"`);
		let source: { sheetId: number; title: string } | undefined;
		for (const t of [...tabs].sort((a, b) => a.index - b.index)) {
			const v = values(t.title);
			if (headerAt(v) >= 0) { source = t; rows = v.slice(0, headerAt(v) + 1); break; }
		}
		if (!source) throw new Error(`no app tab with a "${HEADER}" header row to copy`);
		const before = tabs.find((t) => t.title === "Destinations")?.index ?? tabs.length;
		console.log(`${o.dry ? "[dry run] would add" : "adding"} tab "${o.newTab}", copied from "${source.title}"`);
		if (!o.dry) {
			gws("sheets spreadsheets batchUpdate", { spreadsheetId: SHEET }, { requests: [{ duplicateSheet: { sourceSheetId: source.sheetId, insertSheetIndex: before, newSheetName: o.newTab } }] });
			gws("sheets spreadsheets values clear", { spreadsheetId: SHEET, range: range(o.newTab, `A${headerAt(rows) + 2}:AZ`) }, {});
			const folder = o.filesFolder ? folderId(o.filesFolder) : undefined;
			const files = folder ? `=HYPERLINK("https://drive.google.com/drive/folders/${folder}","Files")` : "";
			// The product record link belongs to the copied product: leave B2 for the user.
			gws("sheets spreadsheets values update", { spreadsheetId: SHEET, range: range(o.newTab, "A1:E2"), valueInputOption: "USER_ENTERED" }, { values: [[o.newTab, o.newTab, "", "", ""], ["Product record", "", "", files, files]] });
			console.log(`  add the product record link to ${o.newTab}!B2`);
			rows = values(o.newTab);
		}
		title = o.newTab;
	}
	const at = headerAt(rows);
	if (at < 0) throw new Error(`tab ${title} has no "${HEADER}" header row`);
	const header = rows[at];
	for (const c of o.require ?? []) if (!header.includes(c)) throw new Error(`tab ${title} has no "${c}" column: add it to the header row (row ${at + 1}) before listing anything`);
	// The product record linked in B2 is each row's source page.
	const b2 = isNew ? {} : gws("sheets spreadsheets get", { spreadsheetId: SHEET, ranges: range(title!, "B2"), fields: "sheets.data.rowData.values(hyperlink)" });
	const source: string = b2.sheets?.[0]?.data?.[0]?.rowData?.[0]?.values?.[0]?.hyperlink ?? "";
	return { title: title!, rows, header, at, listed: new Set(rows.slice(at + 1).map((r) => r[0]).filter(Boolean)), source };
}

// --- cells and rows ------------------------------------------------------------------

// Text that would read as a formula is stored as text.
export const text = (s: string) => (/^[=+\-@]/.test(s) ? `'${s}` : s);
export const link = (url: string, label: string) => `=HYPERLINK("${url}","${label.replace(/"/g, '""')}")`;
export const todayHst = () => new Date().toLocaleDateString("en-CA", { timeZone: "Pacific/Honolulu" });

// Appends one row per item, given as { column name: value }; names the tab lacks are dropped.
// Posting status: the formula the tab already uses, moved to the new row; else counted over the
// destination URL columns.
export function appendRows(tab: Tab, items: { cells: Record<string, string>; label: string }[], dry: boolean) {
	if (!items.length) return;
	const rows = items.map((i) => tab.header.map((h) => i.cells[h] ?? ""));
	if (dry) {
		console.log(`[dry run] would add ${rows.length} row(s) to ${tab.title}:`);
		items.forEach((item, n) => console.log(`  ${item.label}\n${tab.header.map((h, i) => (rows[n][i] ? `    ${h}: ${rows[n][i]}` : "")).filter(Boolean).join("\n")}`));
		return;
	}
	const status = tab.header.indexOf("Posting status");
	const last = tab.rows.length - 1 > tab.at ? tab.rows.length : 0;
	const statusAt = (row: number) => {
		const prev = last ? tab.rows[last - 1][status] : "";
		if (prev?.startsWith("=")) return prev.replace(new RegExp(`([A-Z]{1,3})${last}(?![0-9])`, "g"), `$1${row}`);
		const runs: [number, number][] = [];
		tab.header.forEach((h, i) => { if (!DESTINATION.test(h)) return; const r = runs[runs.length - 1]; if (r && r[1] === i - 1) r[1] = i; else runs.push([i, i]); });
		const cells = runs.map(([a, b]) => (a === b ? `${colName(a)}${row}` : `${colName(a)}${row}:${colName(b)}${row}`));
		return `=IF(COUNTA(${cells.join(",")})>0,"Posted","No recorded post")`;
	};
	const lastCol = colName(tab.header.length - 1);
	const res = gws("sheets spreadsheets values append", { spreadsheetId: SHEET, range: range(tab.title, `A${tab.at + 1}:${lastCol}${tab.at + 1}`), valueInputOption: "USER_ENTERED", insertDataOption: "INSERT_ROWS" }, { values: rows });
	const first = Number(String(res.updates?.updatedRange ?? "").match(/![A-Z]+(\d+)/)?.[1]);
	if (!first) throw new Error(`appended, but could not read the new rows' position from ${JSON.stringify(res.updates)}: fill ${tab.title} "Posting status" by hand`);
	if (status >= 0) {
		const c = colName(status);
		gws("sheets spreadsheets values update", { spreadsheetId: SHEET, range: range(tab.title, `${c}${first}:${c}${first + rows.length - 1}`), valueInputOption: "USER_ENTERED" }, { values: rows.map((_, i) => [statusAt(first + i)]) });
	}
	console.log(`added ${rows.length} row(s) to ${tab.title} (rows ${first}–${first + rows.length - 1}): ${SHEET_URL}`);
	for (const item of items) console.log(`  ${item.label}`);
}
