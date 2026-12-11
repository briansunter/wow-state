// Both templates keep completed takes in renders/, including cuts that share this directory.
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { basename, join } from "node:path";

type Film = {
	name?: string;
	cut?: string;
	formats?: Record<string, [number, number]>;
	lufs?: number;
	fps?: number;
};
export type Output = { stem: string; format: string; size: [number, number] };
export const brainrot = existsSync("film.ts") && !existsSync("film.json");
const configPath = existsSync("film.json") ? "film.json" : "media.json";
export const film: Film = existsSync(configPath) ? JSON.parse(readFileSync(configPath, "utf8")) : {};
export const cutName = film.cut && film.cut !== "main" ? `${film.name}-${film.cut}` : film.name;

export function outputs(): Output[] {
	if (brainrot) return [{ stem: "film-9x16", format: "9x16", size: [1080, 1920] }];
	if (!film.name || !film.formats || !Object.keys(film.formats).length) throw new Error("film.json needs a name and at least one format");
	return Object.entries(film.formats).map(([format, size]) => ({ stem: `${cutName}-${format}`, format, size }));
}

export function takeNumber(stem: string, filename: string): number {
	if (filename === stem + ".mp4") return 1;
	if (!filename.startsWith(stem + "-take")) return 0;
	const suffix = filename.slice(stem.length + 5).match(/^([1-9]\d*)\.mp4$/);
	const n = suffix ? Number(suffix[1]) : 0;
	return Number.isSafeInteger(n) && n >= 2 ? n : 0;
}

export function latestNumber(stem: string): number {
	const names = existsSync("renders") ? readdirSync("renders") : [];
	return names.reduce((latest, name) => Math.max(latest, takeNumber(stem, name)), 0);
}

export function takeName(stem: string, n: number): string {
	return n === 1 ? stem : `${stem}-take${n}`;
}

export function latestRenders() {
	return outputs().map(output => {
		const n = latestNumber(output.stem);
		if (!n) throw new Error(`missing ${output.format} render for ${output.stem}: run bun run render`);
		return { ...output, path: join("renders", takeName(output.stem, n) + ".mp4") };
	});
}

export function masterFor(path: string): string {
	return join("renders", "master", basename(path, ".mp4") + ".master.mp4");
}
