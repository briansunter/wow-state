// Starts a new cut (variant) without touching the one it comes from.
//
//   bun run cut <name>          from the project root or from another cut
//
// Creates cuts/<name>/ with its own index.html, film.json, vo-lines.txt,
// STORYBOARD.md and POST.md. assets/, tools/, renders/ and stills/ are links to the project
// root, so every cut renders into the one renders/ folder under its own name.
// The source cut and its renders stay exactly as they are.
import { cpSync, existsSync, mkdirSync, readFileSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";

const name = process.argv[2];
if (!name || !/^[a-z0-9][a-z0-9-]*$/.test(name)) {
	console.error("usage: bun run cut <name>   (lowercase letters, digits, dashes)");
	process.exit(2);
}
if (name === "main") throw new Error('"main" is the root cut');
const root = dirname(realpathSync("tools")); // tools/ is a link inside a cut
const dir = join(root, "cuts", name);
if (existsSync(dir)) throw new Error(`cuts/${name} already exists: pick another name`);
mkdirSync(dir, { recursive: true });
for (const f of ["index.html", "vo-lines.txt", "STORYBOARD.md", "POST.md", "package.json", "hyperframes.json", ".gitignore"]) if (existsSync(f)) cpSync(f, join(dir, f));
const film = JSON.parse(readFileSync("film.json", "utf8"));
const from = film.cut;
film.cut = name;
writeFileSync(join(dir, "film.json"), `${JSON.stringify(film, null, "\t")}\n`);
writeFileSync(join(dir, "meta.json"), `${JSON.stringify({ id: `${film.name}-${name}`, name: `${film.name}-${name}` }, null, "\t")}\n`);
for (const d of ["assets", "tools", "renders", "stills", "vendor", "placeholder"]) if (existsSync(join(root, d))) symlinkSync(`../../${d}`, join(dir, d));
writeFileSync(join(dir, "CUT.md"), `# Cut: ${name}\n\nStarted from \`${from}\`. What changes in this cut and why:\n\n- \n`);
console.log(`created cuts/${name} from "${from}". Next: cd cuts/${name} && bun run build; rewrite POST.md for this cut`);
