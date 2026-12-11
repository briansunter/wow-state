import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { join, resolve } from "node:path";
import { brainrot, film, latestNumber, masterFor, outputs, takeName } from "./takes.ts";

mkdirSync("renders", { recursive: true });
if (!brainrot) mkdirSync("renders/master", { recursive: true });

for (const { stem, format } of outputs()) {
	// Reserve names across simultaneous renders. Only completed encodes become selectable.
	for (let n = latestNumber(stem) + 1; ; n++) {
		const name = takeName(stem, n);
		const final = join("renders", name + ".mp4");
		const master = masterFor(final);
		const work = resolve("renders", "work-" + name);
		try {
			mkdirSync(work);
		} catch (error) {
			if ((error as NodeJS.ErrnoException).code === "EEXIST") continue;
			throw error;
		}
		try {
			if (existsSync(final) || existsSync(master)) continue;
			const encode = join(work, "final.mp4");
			if (brainrot) {
				execFileSync("npx", ["--yes", "hyperframes@0.8.116", "render", "--quality", "high", "--fps", "30", "--video-frame-format", "png", "--output", encode], { stdio: "inherit" });
			} else {
				const raw = join(work, "master.mp4");
				execFileSync("npx", ["--yes", "hyperframes@0.8.121", "render", "--fps", String(film.fps ?? 30), "--quality", "high", "--quiet", "--output", raw], { cwd: join("build", format), stdio: "inherit" });
				const audio = execFileSync("ffprobe", ["-v", "error", "-select_streams", "a", "-show_entries", "stream=codec_type", "-of", "csv=p=0", raw], { encoding: "utf8" }).trim();
				const codecs = audio ? ["-c:v", "copy", "-af", `loudnorm=I=${film.lufs ?? -14}:TP=-1.5:LRA=11`, "-ar", "48000", "-c:a", "aac", "-b:a", "256k"] : ["-c", "copy"];
				execFileSync("ffmpeg", ["-v", "error", "-i", raw, ...codecs, "-movflags", "+faststart", encode], { stdio: "inherit" });
				renameSync(raw, master);
			}
			renameSync(encode, final);
			console.log(`rendered ${final}`);
			break;
		} finally {
			rmSync(work, { recursive: true, force: true });
		}
	}
}
